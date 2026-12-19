"""Set the current Codex conversation's display name using the local app server.
The conversation's own assistant supplies its summary. No extra model call, log,
or background process is needed. Only CODEX_THREAD_ID is accepted as a target.
"""
import argparse
import base64
import contextlib
import hashlib
import json
import os
from pathlib import Path
import queue
import re
import shutil
import struct
import subprocess
import sys
import threading
import unicodedata
import uuid

HOME = Path.home() / '.codex'


def checked_title(text):
    name = unicodedata.normalize('NFC', text).strip()
    if not 1 <= len(name) <= 15 or any(unicodedata.category(c).startswith('C') for c in name):
        raise ValueError('标题须为单行且不超过十五字')
    if not any(c.isalnum() for c in name) or name == '拟定标题':
        raise ValueError('请提供真实的概括性标题')
    if re.search(r'(?i)https?://|sk-[a-z0-9_-]+|[\w.+-]+@[\w.-]+\.\w+|\d{11,}', name):
        raise ValueError('请去除敏感标识')
    return name


def current_id():
    target = os.environ.get('CODEX_THREAD_ID') or os.environ.get('CODEX_SESSION_ID')
    if not target or str(uuid.UUID(target)) != target.lower():
        raise ValueError('缺少当前会话标识')
    if os.environ.get('CODEX_HOME') and Path(os.environ['CODEX_HOME']).resolve() != HOME.resolve():
        raise ValueError('当前会话来自其他数据目录')
    return target


def executable():
    packages = HOME / 'packages' / 'app-server-daemon' / 'releases'
    bins = list(packages.glob('*/bin/codex.exe'))
    if bins:
        return str(max(bins, key=lambda p: p.stat().st_mtime_ns))
    app = shutil.which('codex.exe')
    if not app:
        raise OSError('Codex application server not installed')
    return app


class AppServer:
    """Use the running local app via its stdio proxy, or a private stdio client."""
    def __init__(self, proxy):
        self.proxy = proxy
        self.lock = threading.Lock()
        self.box = queue.Queue()
        self.seq = 0
        self.cmd = [executable(), 'app-server', 'proxy' if proxy else '--stdio']

    def __enter__(self):
        self.proc = subprocess.Popen(self.cmd, cwd=HOME, stdin=subprocess.PIPE,
                                     stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                     creationflags=subprocess.CREATE_NO_WINDOW)
        try:
            threading.Thread(target=self.reader, daemon=True).start()
            if self.box.get(timeout=4) is not True:
                raise ConnectionError('Handshake failed')
            result = self.call('initialize', {'clientInfo': {'name': 'local_title_organizer', 'version': '1.0.0'},
                                             'capabilities': {'experimentalApi': True}})
            if Path(result.get('codexHome', '')).resolve() != HOME.resolve():
                raise ValueError('Codex 数据目录不一致')
            self.send({'method': 'initialized'})
            return self
        except BaseException:
            self.close()
            raise

    def __exit__(self, *unused):
        self.close()

    def close(self):
        with contextlib.suppress(OSError, ValueError):
            if self.proxy:
                self.frame(b'', 8)
            self.proc.stdin.close()
        try:
            self.proc.wait(timeout=1)
        except subprocess.TimeoutExpired:
            self.proc.terminate()
            self.proc.wait(timeout=2)
        self.proc.stdout.close()

    def connect_proxy(self):
        key = base64.b64encode(os.urandom(16)).decode()
        request = ('GET / HTTP/1.1\r\nHost: localhost\r\nConnection: Upgrade\r\n'
                   f'Upgrade: websocket\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: {key}\r\n\r\n')
        self.write(request.encode('ascii'))
        reader = self.proc.stdout
        if not reader.readline().startswith(b'HTTP/1.1 101 '):
            raise ConnectionError()
        headers = {}
        while line := reader.readline().strip():
            k, v = line.decode().split(':', 1)
            headers[k.lower()] = v.strip()
        expected = hashlib.sha1((key + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').encode()).digest()
        if headers.get('sec-websocket-accept') != base64.b64encode(expected).decode():
            raise ConnectionError()

    def write(self, data):
        with self.lock:
            self.proc.stdin.write(data)
            self.proc.stdin.flush()

    def frame(self, body, op=1):
        n = len(body)
        size = bytes([128+n]) if n < 126 else b'\xfe' + struct.pack('>H', n)
        key = os.urandom(4)
        data = bytes(x ^ key[i%4] for i, x in enumerate(body))
        self.write(bytes([128+op]) + size + key + data)

    def messages(self):
        source = self.proc.stdout
        if not self.proxy:
            yield from source
            return
        parts = []
        while header := source.read(2):
            a, b = header
            op, n = a & 15, b & 127
            if n >= 126:
                n = int.from_bytes(source.read(2 if n == 126 else 8), 'big')
            if op == 8 or b & 128 or n > 2**25:
                return
            body = source.read(n)
            if op == 9:
                self.frame(body, 10)
            elif op in (0, 1, 2):
                parts.append(body)
                if a & 128:
                    yield b''.join(parts)
                    parts.clear()

    def reader(self):
        try:
            if self.proxy:
                self.connect_proxy()
            self.box.put(True)
            for line in self.messages():
                response = json.loads(line)
                if 'id' in response and 'method' not in response:
                    self.box.put(response)
        except (OSError, ValueError):
            pass
        finally:
            self.box.put(None)

    def send(self, data):
        raw = json.dumps(data, ensure_ascii=False).encode('utf-8')
        if self.proxy:
            self.frame(raw)
        else:
            self.write(raw + b'\n')

    def call(self, method, params):
        self.seq += 1
        self.send({'method': method, 'id': self.seq, 'params': params})
        res = self.box.get(timeout=8)
        if not res or res.get('id') != self.seq or 'result' not in res:
            raise RuntimeError(method)
        return res['result']


def operate(client, target, name):
    def read():
        obj = client.call('thread/read', {'threadId': target, 'includeTurns': False})['thread']
        if obj['id'] != target:
            raise RuntimeError('thread id mismatch')
        return obj
    obj = read()
    if (obj.get('ephemeral') or obj.get('parentThreadId')
            or obj.get('threadSource') in ('subagent', 'guardian_review')
            or isinstance(obj.get('source'), dict) and 'subagent' in obj['source']):
        return 'skipped'
    if name is None:
        return 'readable'
    if obj.get('name') == name:
        return 'unchanged'
    client.call('thread/name/set', {'threadId': target, 'name': name})
    if read().get('name') != name:
        raise RuntimeError('name verification failed')
    return 'updated'


def main():
    parser = argparse.ArgumentParser()
    arg = parser.add_mutually_exclusive_group(required=True)
    arg.add_argument('title', nargs='?')
    arg.add_argument('--check', action='store_true')
    args = parser.parse_args()
    name = None if args.check else checked_title(args.title)
    target = current_id()
    # Fall back only on connection failures. Never retry an uncertain write.
    with contextlib.ExitStack() as resources:
        try:
            client = resources.enter_context(AppServer(True))
        except (OSError, queue.Empty, RuntimeError):
            client = resources.enter_context(AppServer(False))
        print(operate(client, target, name))


if __name__ == '__main__':
    try:
        main()
    except Exception as err:
        print('Title update not verified: ' + type(err).__name__, file=sys.stderr)
        sys.exit(1)


"""Offline regression suite; no account data, network, or real tdl execution."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import tkinter as tk
from unittest.mock import patch

PROJECT_ROOT = Path(__file__).resolve().parent
if PROJECT_ROOT.name == 'tests':
    PROJECT_ROOT = PROJECT_ROOT.parent
sys.path.insert(0, str(PROJECT_ROOT / 'src'))
from linkscribe import telegram_download as tg
from linkscribe.telegram_panel import TelegramPanel


class RepairTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(dir=Path(__file__).parent)
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.task = tg.TelegramTask('https://t.me/example', '旅行', self.root / '下载 中文',
                                    executable=Path(sys.executable))

    def test_blank_path_uses_downloads(self):
        from dataclasses import replace
        with patch.object(tg, 'downloads_folder', return_value=self.root):
            self.assertEqual(replace(self.task, output='   ').validated().output, self.root)

    def test_quoted_absolute_path(self):
        from dataclasses import replace
        self.assertEqual(replace(self.task, output=f' "{self.root}" ').validated().output, self.root)

    def test_quote_only_and_relative_paths_rejected(self):
        from dataclasses import replace
        for value in ['""', "''", 'relative', '.']:
            with self.subTest(value=value), self.assertRaises(tg.TelegramError):
                replace(self.task, output=value).validated()

    def test_file_output_rejected_before_scan(self):
        from dataclasses import replace
        target = self.root / 'file'
        target.write_text('keep')
        with self.assertRaises(tg.TelegramError):
            replace(self.task, output=target).validated()
        self.assertEqual(target.read_text(), 'keep')

    @unittest.skipUnless(os.name == 'nt', 'Windows path rules')
    def test_reserved_and_control_paths_rejected(self):
        from dataclasses import replace
        for name in ['CON', 'aux.txt', 'a\nb', 'NUL', 'a.', 'a?']:
            with self.subTest(name=name), self.assertRaises(tg.TelegramError):
                replace(self.task, output=self.root / name).validated()

    def test_existing_command_contract(self):
        task = self.task.validated()
        manifest = self.root / '中文.json'
        args = task.download_args(manifest)
        self.assertEqual(args[args.index('-t')+1], '6')
        self.assertEqual(args[args.index('-l')+1], '3')
        self.assertIn('--continue', args)
        self.assertIn('--skip-same', args)
        self.assertEqual(task.tag, '#旅行')
        self.assertEqual(task.channel, 'example')
        self.assertIn('Media.Size <= 500*1024*1024', task.scan_args(manifest)[-4])

    def test_proxy_whitespace_means_direct(self):
        from dataclasses import replace
        self.assertEqual(replace(self.task, proxy=' ').validated().proxy, '')

    def runner(self, cls=tg.TelegramDownloader):
        runner = cls(lambda _s: None, lambda _s: None)
        runner.lock_path = self.root / 'coordination.lock'
        return runner

    def test_sequential_batches_and_media_filter(self):
        calls = []
        class Fake(tg.TelegramDownloader):
            def _execute(inner, args, phase):
                calls.append(args)
                if 'export' in args:
                    Path(args[-1]).write_text(json.dumps({'messages': [
                        {'file': '旅行.mp4'}, {'file': 'photo.jpg'}, None]}), encoding='utf-8')
        runner = self.runner(Fake)
        result = runner.run(self.task, self.root / 'cache')
        self.assertEqual(result.matched, 1)
        self.assertEqual(len(calls), 2)
        self.assertEqual(calls[1][calls[1].index('-l')+1], '3')

    def test_two_runners_never_overlap(self):
        guard, active = threading.Lock(), [0, 0]
        errors = []
        class Fake(tg.TelegramDownloader):
            def _execute(inner, args, phase):
                with guard:
                    active[0] += 1
                    active[1] = max(active)
                time.sleep(0.15)
                if 'export' in args:
                    Path(args[-1]).write_text('{"messages": []}', encoding='utf-8')
                with guard:
                    active[0] -= 1
        def work():
            try:
                self.runner(Fake).run(self.task, self.root / 'cache')
            except Exception as exc:
                errors.append(exc)
        threads = [threading.Thread(target=work) for _ in range(2)]
        for thread in threads: thread.start()
        for thread in threads: thread.join(5)
        self.assertFalse(errors)
        self.assertFalse(any(t.is_alive() for t in threads))
        self.assertEqual(active[1], 1)

    def test_cancel_never_terminates_child(self):
        runner = self.runner()
        errors = []
        started = threading.Event()
        runner.log = lambda _s: started.set()
        def run():
            try:
                runner._execute([sys.executable, '-u', '-c',
                    'import time; print("ready",flush=True); time.sleep(0.4)'], '模拟')
            except tg.TelegramCancelled:
                errors.append('cancelled')
        with patch.object(subprocess.Popen, 'terminate', return_value=None) as terminate, \
             patch.object(subprocess.Popen, 'kill', return_value=None) as kill:
            thread = threading.Thread(target=run)
            thread.start()
            self.assertTrue(started.wait(5))
            process = runner.process
            runner.cancel()
            thread.join(5)
            terminate.assert_not_called()
            kill.assert_not_called()
        self.assertFalse(thread.is_alive())
        self.assertEqual(errors, ['cancelled'])
        self.assertEqual(process.returncode, 0)
        self.assertIsNone(runner.process)

    def test_external_busy_error_identified(self):
        runner = self.runner()
        with self.assertRaises(tg.TelegramBusy):
            runner._execute([sys.executable, '-c',
                'import sys; print("database is locked"); sys.exit(1)'], '模拟')

    def test_busy_retry_then_success(self):
        runner = self.runner()
        runner.retry_delays = (0.01, 0.01)
        with patch.object(runner, '_execute', side_effect=[tg.TelegramBusy('占用'), None]) as call:
            runner._execute_with_retry(['fake'], '模拟')
        self.assertEqual(call.call_count, 2)

    def test_other_errors_are_not_retried(self):
        runner = self.runner()
        with patch.object(runner, '_execute', side_effect=tg.TelegramError('auth')) as call:
            with self.assertRaises(tg.TelegramError): runner._execute_with_retry(['fake'], '模拟')
        self.assertEqual(call.call_count, 1)

    def test_busy_retries_bounded_and_cancel_interrupts_wait(self):
        runner = self.runner()
        runner.retry_delays = (0.01, 0.01)
        with patch.object(runner, '_execute', side_effect=tg.TelegramBusy('busy')) as call:
            with self.assertRaises(tg.TelegramBusy): runner._execute_with_retry(['fake'], '模拟')
            self.assertEqual(call.call_count, 3)
            runner.cancel()
            with self.assertRaises(tg.TelegramCancelled):
                runner._execute_with_retry(['fake'], '模拟')

    def test_failed_scan_releases_slot(self):
        runner = self.runner()
        with patch.object(runner, '_execute', side_effect=tg.TelegramError('network')):
            with self.assertRaises(tg.TelegramError):
                runner.run(self.task, self.root / 'cache')
        with self.runner()._slot(): pass

    def test_invalid_manifest_and_empty_scan(self):
        for content, valid in [('not json', False), ('{}', False), ('{"messages":[]}', True)]:
            runner = self.runner()
            def execute(args, phase):
                self.assertIn('export', args)
                Path(args[-1]).write_text(content, encoding='utf-8')
            with patch.object(runner, '_execute', side_effect=execute) as call:
                if valid:
                    self.assertEqual(runner.run(self.task, self.root / 'cache').matched, 0)
                else:
                    with self.assertRaises(tg.TelegramError):
                        runner.run(self.task, self.root / 'cache')
                self.assertEqual(call.call_count, 1)

    def test_cross_process_lock_and_cancel_waiter(self):
        runner = self.runner()
        ready = self.root / 'ready'
        release = self.root / 'release'
        script = ('import sys,time; from pathlib import Path; '
                  'from linkscribe.telegram_download import TelegramDownloader; '
                  'r=TelegramDownloader(print,print); r.lock_path=Path(sys.argv[1]); '
                  'ctx=r._slot(); ctx.__enter__(); Path(sys.argv[2]).touch();\n'
                  'while not Path(sys.argv[3]).exists(): time.sleep(0.02)\n'
                  'ctx.__exit__(None,None,None)')
        env = dict(os.environ, PYTHONPATH=str(PROJECT_ROOT / 'src'))
        child = subprocess.Popen([sys.executable, '-c', script, str(runner.lock_path),
                                  str(ready), str(release)], env=env,
                                 creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))
        try:
            deadline = time.monotonic() + 5
            while not ready.exists() and child.poll() is None and time.monotonic() < deadline:
                time.sleep(0.02)
            self.assertTrue(ready.exists())
            waiting = threading.Event()
            runner.stage = lambda _s: waiting.set()
            result = []
            def wait():
                try:
                    with runner._slot(): result.append('entered')
                except tg.TelegramCancelled: result.append('cancelled')
            thread = threading.Thread(target=wait)
            thread.start()
            self.assertTrue(waiting.wait(3))
            runner.cancel()
            thread.join(3)
            self.assertEqual(result, ['cancelled'])
        finally:
            release.touch()
            child.wait(timeout=5)
        with self.runner()._slot(): pass


class PanelTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(dir=Path(__file__).parent)
        self.folder = Path(self.temp.name)
        self.root = tk.Tk()
        self.root.withdraw()
        class App:
            BG = PANEL = '#ffffff'
            FONT = 'Arial'
            TEXT = MUTED = LINE = ACCENT = '#333333'
            running = False
            s = staticmethod(lambda value: value)
            def _label(inner, parent, text, size, color=None, bold=False, **kw):
                return tk.Label(parent, text=text, **kw)
            def _button(inner, parent, text, command, primary=False, **kw):
                return tk.Button(parent, text=text, command=command, **kw)
        self.app = App()
        self.app.root = self.root
        self.app.settings_path = self.folder / 'settings.json'
        self.panel = TelegramPanel(self.app, self.root)
        self.panel.channel_var.set('@example')
        self.panel.tag_var.set('first')
        self.panel.tdl_var.set(sys.executable)
        self.panel.output_var.set(str(self.folder / '下载 文件夹'))
        self.calls = []
        self.gate = threading.Event()
        owner = self
        class FakeRunner:
            def __init__(inner, log, stage):
                inner.cancelled = False
            def cancel(inner): inner.cancelled = True
            def run(inner, task):
                owner.calls.append(task)
                if task.tag == '#first': owner.gate.wait(3)
                if inner.cancelled: raise tg.TelegramCancelled('cancelled')
                if task.tag == '#fail': raise tg.TelegramError('模拟网络失败')
                return tg.TelegramResult(task.output, 1)
        self.patcher = patch('linkscribe.telegram_panel.TelegramDownloader', FakeRunner)
        self.patcher.start()

    def tearDown(self):
        self.gate.set()
        self.pump(lambda: not self.panel.running)
        self.patcher.stop()
        self.root.destroy()
        self.temp.cleanup()

    def pump(self, predicate, timeout=5):
        deadline = time.monotonic() + timeout
        while not predicate() and time.monotonic() < deadline:
            self.root.update()
            time.sleep(0.01)
        self.assertTrue(predicate())

    def test_fifo_snapshots_duplicate_guard_and_failure_recovery(self):
        self.panel.start()
        self.pump(lambda: len(self.calls) == 1)
        self.panel.add_task()  # exact active duplicate
        self.assertEqual(len(self.panel.pending_tasks), 0)
        self.panel.tag_var.set('fail')
        self.panel.add_task()
        self.panel.tag_var.set('third')
        self.panel.media_var.set('image')
        self.panel.add_task()
        self.panel.add_task()  # queued duplicate
        self.assertEqual(len(self.panel.pending_tasks), 2)
        self.gate.set()
        self.pump(lambda: not self.panel.running)
        self.assertEqual([t.tag for t in self.calls], ['#first', '#fail', '#third'])
        self.assertEqual([t.media_type for t in self.calls], ['video', 'video', 'image'])
        self.assertEqual(len(self.panel.failed_tasks), 1)
        self.panel.retry_failed()
        self.pump(lambda: not self.panel.running)
        self.assertEqual([t.tag for t in self.calls][-1], '#fail')
        self.assertEqual(len(self.panel.failed_tasks), 1)

    def test_safe_pause_keeps_pending_then_resume(self):
        self.panel.start()
        self.pump(lambda: len(self.calls) == 1)
        self.panel.tag_var.set('later')
        self.panel.add_task()
        self.panel.stop()
        self.assertTrue(self.panel.running)
        self.assertEqual(len(self.panel.pending_tasks), 1)
        self.gate.set()
        self.pump(lambda: not self.panel.running)
        self.assertEqual(len(self.calls), 1)
        self.assertIn('继续', self.panel.start_button.cget('text'))
        self.panel.start()
        self.pump(lambda: not self.panel.running)
        self.assertEqual([t.tag for t in self.calls], ['#first', '#later'])

    def test_blank_output_ui_defaults_and_no_tag_saved(self):
        self.panel.output_var.set(' ')
        with patch.object(tg, 'downloads_folder', return_value=self.folder):
            self.panel.start()
        self.gate.set()
        self.pump(lambda: not self.panel.running)
        self.assertEqual(self.calls[0].output, self.folder)
        settings = json.loads(self.panel.settings_path.read_text(encoding='utf-8'))
        self.assertNotIn('tag', settings)
        self.assertEqual(settings['output'], str(self.folder))

    def test_queue_limit_and_clear_do_not_cancel_active(self):
        self.panel.start()
        self.pump(lambda: len(self.calls) == 1)
        for i in range(22):
            self.panel.tag_var.set(f'task{i}')
            self.panel.add_task()
        self.assertEqual(len(self.panel.pending_tasks), 20)
        self.panel.clear_pending()
        self.assertEqual(len(self.panel.pending_tasks), 0)
        self.assertFalse(self.panel.runner.cancelled)

    def test_other_platform_still_blocks_start_and_enqueue(self):
        self.app.running = True
        self.panel.start()
        self.panel.add_task()
        self.assertFalse(self.panel.running)
        self.assertFalse(self.panel.pending_tasks)
        self.assertIn('抖音', self.panel.status_var.get())


if __name__ == '__main__':
    unittest.main(verbosity=2)

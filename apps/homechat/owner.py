import hashlib, secrets, webbrowser
from pathlib import Path
raw=secrets.token_urlsafe(32)
Path(__file__).with_name('private').joinpath('ticket').write_text(hashlib.sha256(raw.encode()).hexdigest())
webbrowser.open('http://127.0.0.1:18746/#'+raw)

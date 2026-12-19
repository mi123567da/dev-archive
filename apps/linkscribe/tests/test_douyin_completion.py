"""Offline regressions for complete albums and transcription of recorded files."""
from dataclasses import replace
from pathlib import Path
from threading import Event
from types import SimpleNamespace
import tempfile
import unittest
from unittest.mock import patch

from linkscribe import core
from linkscribe import douyin_author as author


def incomplete_album(missing):
    raw = {
        'aweme_id': '123', 'aweme_type': 68,
        'author': {'sec_uid': 'owner', 'nickname': '作者'},
        'images': [{'url_list': ['https://cdn.test/first.jpg']}, missing],
    }
    assert author._work_from_aweme(raw) is None


def photo_post_without_image_urls():
    raw = {
        'aweme_id': '123', 'aweme_type': 68,
        'author': {'sec_uid': 'owner', 'nickname': '作者'},
        'images': [{'url_list': []}],
        'video': {'play_addr': {'url_list': ['https://cdn.test/background-music']}},
    }
    assert author._work_from_aweme(raw) is None


def missing_transcript(tmp_path):
    store = author.AuthorStore(tmp_path / 'author.db')
    original = author.Work('123', 'owner', '原作者', '原标题', 1700000000,
                           'video', '', (), ('https://cdn.test/video',), 1)
    root = tmp_path / 'out'
    saved = author._work_folder(root, original) / '视频' / f'{author._date_title_id(original)}.mp4'
    saved.parent.mkdir(parents=True)
    saved.write_bytes(b'local video fixture')
    store.upsert([original])
    store.record_download(original.aweme_id, root, [saved])
    changed = replace(original, title='更新标题', author_name='更新昵称')
    store.upsert([changed])
    assert store.downloaded(changed.aweme_id, root)
    seen = []

    def transcribe(video, folder, log, *, stop):
        assert video.is_file(), 'Must use the existing file from the download record'
        seen.append(video.resolve())
        txt, srt = folder / 'text.txt', folder / 'subtitle.srt'
        txt.write_text('模拟文字', encoding='utf-8')
        srt.write_text('1\n00:00:00,000 --> 00:00:01,000\n模拟文字\n', encoding='utf-8')
        return txt, srt

    def forbidden(*args, **kwargs):
        raise AssertionError('Existing downloaded video must not be downloaded again')

    with patch.object(core, 'transcribe_video', transcribe), patch.object(author, '_download', forbidden):
        result = author.BatchDownloader(store, SimpleNamespace(refresh=forbidden), root,
                                        Event(), lambda *args: None, auto_transcribe=True).run(['123'])
    assert result == author.BatchSummary(1, 1, 0, 0, 0)
    assert seen == [saved.resolve()]
    assert store.transcribed('123', root)


class CompletionTests(unittest.TestCase):
    def test_missing_image_object(self):
        incomplete_album(None)

    def test_empty_image_object(self):
        incomplete_album({})

    def test_empty_image_urls(self):
        incomplete_album({'url_list': []})

    def test_photo_post_without_image_urls(self):
        photo_post_without_image_urls()

    def test_recorded_video_after_metadata_changes(self):
        with tempfile.TemporaryDirectory() as temporary:
            missing_transcript(Path(temporary))

"""Offline behavior checks, using generated media and an isolated hidden Tk root."""
import gc
import tempfile
import threading
import time
import tkinter as tk
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

from PIL import Image

from linkscribe import core, native_author
from linkscribe.app import LinkScribeApp
from linkscribe.douyin_author import AuthorStore, BatchDownloader, BatchSummary, FetchResult, Work


def work(index=1, kind='image'):
    return Work(str(index), 'offline-owner', '模拟作者', f'作品{index}', 1700000000 + index,
                kind, '', (('https://cdn.test/image',),) if kind == 'image' else (),
                ('https://cdn.test/video',) if kind == 'video' else (), 0)


def media_download(url, target, stop, progress):
    target.parent.mkdir(parents=True, exist_ok=True)
    if 'image' in url:
        Image.new('RGB', (16, 16), 'blue').save(target, format='PNG')
    else:
        # PyAV creates a tiny CPU-encoded video; this never invokes an ML model.
        import av
        with av.open(str(target), mode='w') as container:
            stream = container.add_stream('mpeg4', rate=10)
            stream.width = stream.height = 16
            stream.pix_fmt = 'yuv420p'
            for _ in range(10):
                frame = av.VideoFrame.from_image(Image.new('RGB', (16, 16), 'red'))
                for packet in stream.encode(frame):
                    container.mux(packet)
            for packet in stream.encode():
                container.mux(packet)
    progress(100)


class FlowTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.store = AuthorStore(self.root / 'author.db')
        self.addCleanup(self.temp.cleanup)

    def run_batch(self, ids, **kwargs):
        return BatchDownloader(self.store, SimpleNamespace(refresh=lambda *a: work(1)),
                               self.root / 'out', threading.Event(), lambda *a: None,
                               **kwargs).run(ids)

    def test_mixed_media_validate_deduplicate_and_preserve_album_layout(self):
        self.store.upsert([work(1), work(2, 'video')])
        with patch('linkscribe.douyin_author._download', side_effect=media_download) as download:
            self.assertEqual(self.run_batch(['1', '2', '1']), BatchSummary(2, 2, 0, 0, 0))
            self.assertEqual(download.call_count, 2)
            self.assertEqual(self.run_batch(['1', '2']), BatchSummary(2, 0, 2, 0, 0))
            self.assertEqual(download.call_count, 2)
        image = self.store.downloaded_files('1', self.root / 'out')[0]
        video = self.store.downloaded_files('2', self.root / 'out')[0]
        self.assertEqual(image.parent.name, '图片')
        self.assertEqual(image.suffix, '.png')
        self.assertEqual(video.parent.name, '视频')
        self.assertFalse(self.store.downloaded('1', self.root / 'different-output'))
        self.assertFalse(self.store.transcribed('2', self.root / 'out'))
        video.unlink()  # Generated fixture only.
        self.assertFalse(self.store.downloaded('2', self.root / 'out'))

    def test_failed_item_keeps_other_downloads_running(self):
        self.store.upsert([work(1), work(2)])
        with patch('linkscribe.douyin_author._download', side_effect=media_download):
            result = self.run_batch(['missing', '1', '2'])
        self.assertEqual(result, BatchSummary(3, 2, 0, 1, 0))

    def test_cancel_before_start_never_downloads(self):
        stop = threading.Event()
        stop.set()
        with patch('linkscribe.douyin_author._download') as download:
            result = BatchDownloader(self.store, None, self.root / 'out', stop,
                                     lambda *a: None).run(['1', '2'])
        self.assertEqual(result, BatchSummary(2, 0, 0, 0, 2))
        download.assert_not_called()

    def test_sqlite_read_releases_file_without_garbage_collection(self):
        self.store.upsert([work()])
        enabled = gc.isenabled()
        gc.disable()
        try:
            self.assertEqual(self.store.get('1'), work())
            moved = self.root / 'renamed.db'
            self.store.db_path.rename(moved)
            moved.rename(self.store.db_path)
        finally:
            if enabled:
                gc.enable()

    def test_missing_author_dependency_has_actionable_error(self):
        import sys
        with patch.dict(sys.modules, {'uiautomation': None}):
            with self.assertRaisesRegex(RuntimeError, '安装并启动.cmd'):
                native_author._automation()

    def test_single_link_pipeline_keeps_video_and_text_outputs(self):
        def download(url, folder, log):
            target = folder / '视频.mp4'
            target.write_bytes(b'single-link fixture')
            return target

        def transcribe(video, folder, log):
            self.assertTrue(video.is_file())
            return core.write_transcript_files([core.TranscriptSegment(0, 1, '模拟文字')], folder)

        with patch.object(core, 'download_video', download), patch.object(core, 'transcribe_video', transcribe):
            result = core.run_pipeline('https://v.douyin.com/offline/', self.root / 'single')
        self.assertTrue(all(p.is_file() for p in (result.video, result.transcript, result.subtitles)))


class PanelTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        temporary = Path(self.temp.name)
        class App(LinkScribeApp):
            @property
            def settings_path(self):
                return temporary / 'settings.json'
        self.root = tk.Tk()
        self.root.withdraw()
        self.app = App(self.root)
        self.panel = self.app.author_panel
        self.panel.output_var.set(str(temporary / 'out'))

    def tearDown(self):
        self.panel.stop()
        if self.panel.worker:
            self.panel.worker.join(5)
        self.panel.close()
        for timer in self.root.tk.call('after', 'info'):
            self.root.after_cancel(timer)
        self.root.destroy()
        self.temp.cleanup()

    def drain(self):
        deadline = time.monotonic() + 5
        while self.panel.running and time.monotonic() < deadline:
            self.root.update()
            time.sleep(0.01)
        self.assertFalse(self.panel.running)

    def fill(self):
        self.panel.author_id = 'offline-owner'
        self.panel.store.upsert([work(i) for i in range(1, 66)] + [work(i, 'video') for i in range(100, 141)])
        self.panel._render()

    def test_tabs_left_images_right_video_and_cross_page_selection(self):
        self.app.input_box.insert('1.0', '保留单链接')
        self.app._switch_platform('author')
        self.fill()
        self.assertEqual(self.panel.columns['image'][0].master.master.grid_info()['column'], 0)
        self.assertEqual(self.panel.columns['video'][0].master.master.grid_info()['column'], 1)
        self.assertEqual(len(self.panel.cards), 60)
        self.panel.select_column('image', 'all')
        self.assertEqual(len(self.panel.selected), 65)
        self.panel.turn_page('image', 1)
        self.panel.cards['31'][2].invoke()
        self.assertNotIn('31', self.panel.selected)
        self.panel.select_column('video', 'all')
        self.assertEqual(len(self.panel.selected), 105)
        self.app._switch_platform('telegram')
        self.app._switch_platform('douyin')
        self.assertEqual(self.app.input_box.get('1.0', 'end').strip(), '保留单链接')

    def test_fetch_background_continuation_and_selection(self):
        calls = []
        def fetch(url, limit, store, stop, log):
            calls.append((threading.get_ident(), limit))
            store.upsert([work()])
            return FetchResult('offline-owner', '模拟作者', 1, True, 'offline', '')
        self.panel.url_var.set('https://www.douyin.com/user/offline-owner')
        with patch.object(self.panel.source, 'fetch', fetch):
            self.panel.fetch()
            self.drain()
            self.panel.cards['1'][2].invoke()
            self.panel.fetch(more=True)
            self.drain()
        self.assertNotEqual(calls[0][0], threading.get_ident())
        self.assertEqual([call[1] for call in calls], [20, 21])
        self.assertEqual(self.panel.selected, {'1': 'image'})

    def test_download_options_and_error_restore_controls(self):
        self.fill()
        self.panel.cards['65'][2].invoke()
        self.panel.cards['140'][2].invoke()
        self.assertFalse(self.panel.auto_var.get())
        calls = []
        class Downloader:
            def __init__(inner, store, source, output, stop, event, **options):
                calls.append(options)
            def run(inner, ids):
                calls.append(ids)
                return BatchSummary(2, 1, 0, 1, 0)
        with patch('linkscribe.author_panel.BatchDownloader', Downloader):
            self.panel.download()
            self.drain()
        self.assertFalse(calls[0]['auto_transcribe'])
        self.assertEqual(set(calls[1]), {'65', '140'})
        self.assertIn('失败 1', self.panel.status_var.get())
        self.assertEqual(self.panel.download_button.cget('state'), 'normal')

    def test_stop_fetch_restores_controls_without_touching_single_link(self):
        started = threading.Event()
        def fetch(url, limit, store, stop, log):
            started.set()
            stop.wait(5)
            raise InterruptedError('已停止')
        self.panel.url_var.set('https://www.douyin.com/user/offline-owner')
        with patch.object(self.panel.source, 'fetch', fetch):
            self.panel.fetch()
            self.assertTrue(started.wait(2))
            self.panel.stop()
            self.drain()
        self.assertEqual(self.panel.status_var.get(), '已停止')
        self.assertEqual(self.app.start_button.cget('state'), 'normal')

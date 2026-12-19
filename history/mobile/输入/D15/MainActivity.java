package app.digitduel.offline;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;
import android.webkit.JavascriptInterface;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Toast;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;

public class MainActivity extends Activity {
    private static final int SAVE_LOG = 101;
    private static final String GAME_ORIGIN = "https://digit-duel.invalid/";
    private WebView game;
    private boolean exportInProgress;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        exportInProgress = state != null && state.getBoolean("exportInProgress");
        game = new WebView(this);
        WebSettings settings = game.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        settings.setBlockNetworkLoads(true);
        settings.setUseWideViewPort(true);
        game.setWebViewClient(new WebViewClient() {
            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                return true;
            }

            @Override
            public boolean shouldOverrideUrlLoading(WebView view, String url) {
                return true;
            }
        });
        game.addJavascriptInterface(new LogExport(), "AndroidExport");
        setContentView(game);
        try (InputStream input = getAssets().open("index.html")) {
            ByteArrayOutputStream html = new ByteArrayOutputStream();
            copy(input, html);
            game.loadDataWithBaseURL(GAME_ORIGIN,
                    new String(html.toByteArray(), StandardCharsets.UTF_8),
                    "text/html", "UTF-8", null);
        } catch (IOException error) {
            toast("游戏页面加载失败。");
        }
    }

    private static void copy(InputStream input, OutputStream output) throws IOException {
        byte[] buffer = new byte[8192];
        int read;
        while ((read = input.read(buffer)) != -1) output.write(buffer, 0, read);
    }

    private File pendingLog() {
        return new File(getCacheDir(), "pending-game-log");
    }

    public final class LogExport {
        @JavascriptInterface
        public void save(String filename, String mime, String content) {
            if (filename == null || mime == null || content == null) return;
            if (!filename.matches("digit-duel-[A-Za-z0-9-]+\\.(json|csv|txt)")) return;
            if (!mime.equals("application/json") && !mime.equals("text/csv")
                    && !mime.equals("text/plain")) return;
            runOnUiThread(() -> {
                if (exportInProgress || isFinishing()) return;
                exportInProgress = true;
                try (OutputStream output = new FileOutputStream(pendingLog())) {
                    output.write(content.getBytes(StandardCharsets.UTF_8));
                } catch (IOException error) {
                    exportInProgress = false;
                    pendingLog().delete();
                    toast("无法准备导出文件。");
                    return;
                }
                Intent picker = new Intent(Intent.ACTION_CREATE_DOCUMENT);
                picker.addCategory(Intent.CATEGORY_OPENABLE);
                picker.setType(mime);
                picker.putExtra(Intent.EXTRA_TITLE, filename);
                try {
                    startActivityForResult(picker, SAVE_LOG);
                } catch (android.content.ActivityNotFoundException error) {
                    exportInProgress = false;
                    pendingLog().delete();
                    toast("找不到可用的文件保存界面。");
                }
            });
        }
    }

    @Override
    protected void onSaveInstanceState(Bundle state) {
        state.putBoolean("exportInProgress", exportInProgress);
        super.onSaveInstanceState(state);
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode != SAVE_LOG) return;
        exportInProgress = false;
        try {
            if (resultCode == RESULT_OK && data != null && data.getData() != null) {
                try (InputStream input = new FileInputStream(pendingLog());
                     OutputStream output = getContentResolver().openOutputStream(data.getData())) {
                    if (output == null) throw new IOException("File could not be opened");
                    copy(input, output);
                }
                toast("日志已保存。");
            }
        } catch (IOException | SecurityException error) {
            toast("日志保存失败，请重新导出。");
        } finally {
            pendingLog().delete();
        }
    }

    private void toast(String message) {
        Toast.makeText(this, message, Toast.LENGTH_SHORT).show();
    }

    @Override
    protected void onDestroy() {
        if (game != null) {
            game.removeJavascriptInterface("AndroidExport");
            game.destroy();
        }
        super.onDestroy();
    }
}
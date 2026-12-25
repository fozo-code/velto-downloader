package cyou.velto.downloader;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.DownloadManager;
import android.content.BroadcastReceiver;
import android.content.ContentValues;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.os.Handler;
import android.os.Looper;
import android.provider.MediaStore;
import android.provider.Settings;
import android.text.TextUtils;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.ProgressBar;
import android.widget.RadioButton;
import android.widget.TextView;
import android.widget.Toast;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public class MainActivity extends Activity {

    public static final String API = "https://dl.velto.cyou";
    private static final String UA = "VeltoDownloader/" + BuildConfig.VERSION_NAME + " (Android)";

    private EditText urlInput;
    private RadioButton rVideo, rMp3;
    private Button goBtn, openBtn, updateBtn;
    private ProgressBar bar;
    private TextView status;

    private final ExecutorService pool = Executors.newSingleThreadExecutor();
    private final Handler ui = new Handler(Looper.getMainLooper());
    private volatile boolean running = false;

    private String lastUri = null;
    private String lastMime = "video/mp4";
    private long pendingUpdateId = -1;

    private final BroadcastReceiver updateReceiver = new BroadcastReceiver() {
        @Override public void onReceive(Context ctx, Intent intent) {
            long id = intent.getLongExtra(DownloadManager.EXTRA_DOWNLOAD_ID, -1);
            if (pendingUpdateId < 0 || id != pendingUpdateId) return;
            pendingUpdateId = -1;
            DownloadManager dm = (DownloadManager) getSystemService(Context.DOWNLOAD_SERVICE);
            Uri uri = null;
            try { uri = dm.getUriForDownloadedFile(id); } catch (Exception e) { }
            if (uri == null) { toast("فشل تنزيل التحديث"); return; }
            installApk(uri);
        }
    };

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        setContentView(R.layout.activity_main);

        urlInput = findViewById(R.id.url);
        rVideo = findViewById(R.id.rVideo);
        rMp3 = findViewById(R.id.rMp3);
        goBtn = findViewById(R.id.go);
        openBtn = findViewById(R.id.open);
        updateBtn = findViewById(R.id.checkUpdate);
        bar = findViewById(R.id.bar);
        status = findViewById(R.id.status);

        goBtn.setOnClickListener(v -> startDownload());
        openBtn.setOnClickListener(v -> openLast());
        updateBtn.setOnClickListener(v -> checkUpdate(true));

        handleShare(getIntent());

        if (Build.VERSION.SDK_INT < 29
                && checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE)
                != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[]{android.Manifest.permission.WRITE_EXTERNAL_STORAGE}, 7);
        }

        IntentFilter f = new IntentFilter(DownloadManager.ACTION_DOWNLOAD_COMPLETE);
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(updateReceiver, f, Context.RECEIVER_NOT_EXPORTED);
        else registerReceiver(updateReceiver, f);

        checkUpdate(false);
    }

    @Override protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        handleShare(intent);
    }

    private void handleShare(Intent intent) {
        if (intent == null) return;
        if (Intent.ACTION_SEND.equals(intent.getAction()) && "text/plain".equals(intent.getType())) {
            String t = intent.getStringExtra(Intent.EXTRA_TEXT);
            if (t != null && urlInput != null) {
                urlInput.setText(t.trim());
                urlInput.setSelection(urlInput.getText().length());
            }
        }
    }

    @Override protected void onDestroy() {
        super.onDestroy();
        try { unregisterReceiver(updateReceiver); } catch (Exception e) { }
        pool.shutdownNow();
    }

    private void toast(String s) { ui.post(() -> Toast.makeText(this, s, Toast.LENGTH_LONG).show()); }

    // ---------------- download flow ----------------

    private void startDownload() {
        final String url = urlInput.getText().toString().trim();
        if (TextUtils.isEmpty(url)) { toast("حط لينك الأول"); return; }
        final String format = rMp3.isChecked() ? "mp3" : "video";

        running = true;
        goBtn.setEnabled(false);
        openBtn.setVisibility(View.GONE);
        bar.setVisibility(View.VISIBLE);
        bar.setProgress(0);
        status.setTextColor(0xFF9AA0AA);
        status.setText("جاري التجهيز...");

        pool.execute(() -> {
            try {
                JSONObject body = new JSONObject();
                body.put("url", url);
                body.put("format", format);
                String resp = http("POST", API + "/api/jobs", body.toString());
                JSONObject job = new JSONObject(resp);
                String id = job.optString("id", "");
                if (id.isEmpty()) { fail(job.optString("error", "تعذر بدء التحميل")); return; }

                JSONObject st = job;
                for (int i = 0; i < 500 && running; i++) {
                    Thread.sleep(1200);
                    st = new JSONObject(http("GET", API + "/api/jobs/" + id, null));
                    String s = st.optString("status");
                    int p = st.optInt("progress", 0);
                    String title = st.optString("title", "");
                    if ("downloading".equals(s) || "probing".equals(s)) {
                        final String msg = (title.isEmpty() ? "" : "«" + title + "» — ") + "جاري التحميل " + p + "%";
                        final int prog = p;
                        ui.post(() -> { bar.setProgress(prog); status.setText(msg); });
                    } else if ("queued".equals(s)) {
                        ui.post(() -> status.setText("في الطابور..."));
                    } else if ("done".equals(s)) {
                        fetchFile(st);
                        return;
                    } else if ("error".equals(s)) {
                        fail(st.optString("error", "فشل التحميل"));
                        return;
                    }
                }
                fail("انتهى الوقت من غير نتيجة");
            } catch (Exception e) {
                fail(shortErr(e));
            }
        });
    }

    private void fetchFile(JSONObject st) {
        try {
            String dl = st.optString("download_url", "");
            String name = st.optString("filename", "velto-file");
            if (dl.isEmpty()) { fail("الملف مش موجود"); return; }
            final String mime = name.toLowerCase().endsWith(".mp3") ? "audio/mpeg" : "video/mp4";
            HttpURLConnection c = (HttpURLConnection) new URL(dl).openConnection();
            c.setConnectTimeout(20000);
            c.setReadTimeout(120000);
            c.setRequestProperty("User-Agent", UA);
            c.connect();
            long total = c.getContentLengthLong();
            InputStream in = c.getInputStream();
            String saved = saveToDownloads(in, name, mime, total);
            in.close();
            lastUri = saved;
            lastMime = mime;
            final String msg = "تم الحفظ في التنزيلات: " + name;
            ui.post(() -> {
                bar.setProgress(100);
                status.setText(msg);
                openBtn.setVisibility(View.VISIBLE);
                goBtn.setEnabled(true);
            });
        } catch (Exception e) {
            fail(shortErr(e));
        }
    }

    private String saveToDownloads(InputStream in, String name, String mime, long total) throws IOException {
        if (Build.VERSION.SDK_INT >= 29) {
            ContentValues cv = new ContentValues();
            cv.put(MediaStore.MediaColumns.DISPLAY_NAME, name);
            cv.put(MediaStore.MediaColumns.MIME_TYPE, mime);
            cv.put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/Velto");
            Uri uri = getContentResolver().insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, cv);
            if (uri == null) throw new IOException("تعذر إنشاء الملف");
            OutputStream os = getContentResolver().openOutputStream(uri);
            copy(in, os, total);
            return uri.toString();
        } else {
            File dir = new File(Environment.getExternalStoragePublicDirectory(
                    Environment.DIRECTORY_DOWNLOADS), "Velto");
            if (!dir.exists() && !dir.mkdirs()) throw new IOException("تعذر إنشاء المجلد");
            File f = new File(dir, name);
            OutputStream os = new FileOutputStream(f);
            copy(in, os, total);
            return Uri.fromFile(f).toString();
        }
    }

    private void copy(InputStream in, OutputStream os, long total) throws IOException {
        byte[] buf = new byte[64 * 1024];
        int n;
        long done = 0, lastPct = -1;
        try {
            while ((n = in.read(buf)) > 0) {
                os.write(buf, 0, n);
                done += n;
                if (total > 0) {
                    final int pct = (int) (done * 100 / total);
                    if (pct != lastPct) {
                        lastPct = pct;
                        ui.post(() -> { bar.setProgress(pct); status.setText("جاري الحفظ " + pct + "%"); });
                    }
                }
            }
        } finally {
            try { os.flush(); } catch (Exception e) { }
            try { os.close(); } catch (Exception e) { }
        }
    }

    private void openLast() {
        if (lastUri == null) return;
        try {
            Intent i = new Intent(Intent.ACTION_VIEW);
            i.setDataAndType(Uri.parse(lastUri), lastMime);
            i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK);
            startActivity(i);
        } catch (Exception e) {
            toast("مفيش تطبيق يفتح الملف ده");
        }
    }

    private void fail(String msg) {
        running = false;
        ui.post(() -> {
            bar.setVisibility(View.GONE);
            status.setTextColor(0xFFFF7B72);
            status.setText(msg);
            goBtn.setEnabled(true);
        });
    }

    private String shortErr(Exception e) {
        String m = e.getMessage();
        if (m == null) m = e.getClass().getSimpleName();
        return m.length() > 160 ? m.substring(0, 160) : m;
    }

    // ---------------- http helpers ----------------

    private String http(String method, String urlStr, String body) throws IOException {
        HttpURLConnection c = (HttpURLConnection) new URL(urlStr).openConnection();
        c.setRequestMethod(method);
        c.setConnectTimeout(20000);
        c.setReadTimeout(30000);
        c.setRequestProperty("User-Agent", UA);
        c.setRequestProperty("Accept", "application/json");
        if (body != null) {
            c.setDoOutput(true);
            c.setRequestProperty("Content-Type", "application/json; charset=utf-8");
            OutputStream os = c.getOutputStream();
            os.write(body.getBytes("UTF-8"));
            os.close();
        }
        int code = c.getResponseCode();
        InputStream is = code >= 400 ? c.getErrorStream() : c.getInputStream();
        String text = readAll(is);
        if (code >= 400) {
            try {
                JSONObject o = new JSONObject(text);
                String err = o.optString("error", "");
                if (!err.isEmpty()) throw new IOException(err);
            } catch (org.json.JSONException ignored) { }
            throw new IOException("HTTP " + code);
        }
        return text;
    }

    private static String readAll(InputStream is) throws IOException {
        if (is == null) return "";
        BufferedReader r = new BufferedReader(new InputStreamReader(is, "UTF-8"));
        StringBuilder sb = new StringBuilder();
        String line;
        while ((line = r.readLine()) != null) sb.append(line);
        r.close();
        return sb.toString();
    }

    // ---------------- updater ----------------

    private void checkUpdate(boolean manual) {
        pool.execute(() -> {
            try {
                String json = http("GET",
                        "https://api.github.com/repos/FOZO-code/velto-downloader/releases/latest", null);
                JSONObject o = new JSONObject(json);
                String tag = o.optString("tag_name", "").replaceFirst("^v", "");
                if (tag.isEmpty() || !isNewer(tag, BuildConfig.VERSION_NAME)) {
                    if (manual) toast("أنت على أحدث إصدار (" + BuildConfig.VERSION_NAME + ")");
                    return;
                }
                String apk = null;
                long size = 0;
                JSONArray assets = o.optJSONArray("assets");
                for (int i = 0; assets != null && i < assets.length(); i++) {
                    JSONObject a = assets.getJSONObject(i);
                    if (a.optString("name", "").toLowerCase().endsWith(".apk")) {
                        apk = a.optString("browser_download_url", "");
                        size = a.optLong("size", 0);
                        break;
                    }
                }
                if (apk == null || apk.isEmpty()) return;
                final String url = apk;
                final long sz = size;
                final String ver = tag;
                ui.post(() -> showUpdateDialog(ver, sz, url));
            } catch (Exception e) {
                if (manual) toast("تعذر التحقق من التحديث");
            }
        });
    }

    private void showUpdateDialog(String version, long size, String url) {
        if (isFinishing()) return;
        String mb = String.format("%.1f", size / 1048576.0);
        new AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
                .setTitle("تحديث متاح — " + version)
                .setMessage("حجم التحديث " + mb + " ميجا. التحميل هيتم جوه التطبيق.")
                .setPositiveButton("حدث الآن", (d, w) -> downloadUpdate(version, url))
                .setNegativeButton("لاحقًا", null)
                .show();
    }

    private void downloadUpdate(String version, String url) {
        try {
            if (Build.VERSION.SDK_INT >= 26 && !getPackageManager().canRequestPackageInstalls()) {
                toast("اسمح بتثبيت التطبيقات من Velto Downloader الأول");
                startActivity(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:" + getPackageName())));
                return;
            }
            DownloadManager dm = (DownloadManager) getSystemService(Context.DOWNLOAD_SERVICE);
            DownloadManager.Request req = new DownloadManager.Request(Uri.parse(url));
            req.setTitle("Velto Downloader " + version);
            req.setMimeType("application/vnd.android.package-archive");
            req.setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED);
            req.setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS,
                    "VeltoDownloader-" + version + ".apk");
            pendingUpdateId = dm.enqueue(req);
            toast("جاري تنزيل التحديث...");
        } catch (Exception e) {
            toast("تعذر بدء التحديث");
        }
    }

    private void installApk(Uri uri) {
        try {
            Intent i = new Intent(Intent.ACTION_VIEW);
            i.setDataAndType(uri, "application/vnd.android.package-archive");
            i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK);
            startActivity(i);
        } catch (Exception e) {
            toast("افتح الملف من التنزيلات عشان تثبته");
        }
    }

    private static boolean isNewer(String a, String b) {
        String[] x = a.split("\\."), y = b.split("\\.");
        int n = Math.max(x.length, y.length);
        for (int i = 0; i < n; i++) {
            int xi = i < x.length ? parseInt(x[i]) : 0;
            int yi = i < y.length ? parseInt(y[i]) : 0;
            if (xi != yi) return xi > yi;
        }
        return false;
    }

    private static int parseInt(String s) {
        try { return Integer.parseInt(s.replaceAll("[^0-9].*$", "")); } catch (Exception e) { return 0; }
    }
}

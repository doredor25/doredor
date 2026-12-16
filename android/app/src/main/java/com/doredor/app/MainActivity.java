package com.doredor.app;

import android.Manifest;
import android.annotation.SuppressLint;
import android.content.pm.PackageManager;
import android.os.Build;
import android.provider.Settings;
import androidx.core.app.NotificationManagerCompat;
import android.app.DownloadManager;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.os.Environment;
import android.webkit.URLUtil;
import android.widget.Toast;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.graphics.Color;
import android.net.Uri;
import android.os.Bundle;
import android.view.View;
import android.webkit.CookieManager;
import android.webkit.JavascriptInterface;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.PermissionRequest;
import android.webkit.GeolocationPermissions;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.RenderProcessGoneDetail;
import android.os.SystemClock;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.view.Gravity;
import android.util.TypedValue;
import java.util.Locale;

import androidx.activity.ComponentActivity;
import androidx.activity.OnBackPressedCallback;
import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.contract.ActivityResultContracts;
import androidx.core.content.ContextCompat;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowInsetsCompat;

import org.json.JSONObject;

/**
 * Doredor web uygulamasını tam ekran bir WebView içinde açar.
 * Site her açılışta canlı adresten yüklenir; sitedeki güncellemeler APK'yı yeniden kurmadan gelir.
 */
public class MainActivity extends ComponentActivity {

    private static final String HOME = "https://doredor25.github.io/doredor/";
    private static final String HOST = "doredor25.github.io";
    private static final int BG = Color.parseColor("#0c1518");

    private static final String OFFLINE =
            "<!DOCTYPE html><html><head><meta name='viewport' content='width=device-width,initial-scale=1'>"
            + "<style>body{margin:0;height:100vh;display:grid;place-items:center;background:#0c1518;color:#e6f2f2;"
            + "font-family:sans-serif;text-align:center;padding:24px;box-sizing:border-box}"
            + "p{color:#aaa}button{margin-top:16px;padding:12px 24px;border:0;border-radius:99px;background:#fff;"
            + "color:#000;font-weight:700;font-size:16px}</style></head><body><div>"
            + "<h2>İnternet bağlantısı yok</h2><p>Bağlantını kontrol edip tekrar dene.<br>No internet connection.</p>"
            + "<button onclick=\"location.href='" + HOME + "'\">Tekrar dene / Retry</button></div></body></html>";

    private WebView web;
    private FrameLayout root;
    private WebChromeClient chrome;
    private View fullView;
    private WebChromeClient.CustomViewCallback fullCallback;
    private ValueCallback<Uri[]> fileCallback;
    private ActivityResultLauncher<Intent> filePicker;
    private ActivityResultLauncher<String> notifPerm, mediaPerm, micPerm, permLauncher;
    /** Tanıtım ekranından istenen izin (notif / mic / media / location) ve bekleyen konum isteği. */
    private String permPending;
    private GeolocationPermissions.Callback geoCb;
    private String geoOrigin;
    private PermissionRequest micRequest;
    /** Yalnızca kendi sitemiz açıkken bildirim köprüsü çalışır (ödeme sayfaları kullanamaz). */
    private volatile boolean onOwnSite;
    /** Site kendi açılış ekranını gösterene kadar görünen yerel açılış ekranı. */
    private View splash;
    private View cover;
    private long stoppedAt = 0;
    /** Tam ekran reklamlar (AdMob); sıklık kuralları Ads sınıfında. */
    private Ads ads;
    /** Google Play satın alma (jeton, premium, oda paketleri). */
    private Billing billing;

    @SuppressLint("SetJavaScriptEnabled")
    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        filePicker = registerForActivityResult(new ActivityResultContracts.StartActivityForResult(), result -> {
            if (fileCallback == null) return;
            fileCallback.onReceiveValue(
                    WebChromeClient.FileChooserParams.parseResult(result.getResultCode(), result.getData()));
            fileCallback = null;
        });

        // Bildirim izni sonucu siteye bildirilir.
        notifPerm = registerForActivityResult(new ActivityResultContracts.RequestPermission(), granted -> {
            NotifWorker.prefs(this).edit().putBoolean("notif_asked", true).apply();
            js("window.drNotifPerm&&window.drNotifPerm('" + notifState() + "')");
        });
        // Dosya seçmek için gerekli değil; eski telefonlarda bazı dosya yöneticileri için istenir.
        mediaPerm = registerForActivityResult(new ActivityResultContracts.RequestPermission(), granted -> { });
        // Sesli odalar: site mikrofon isteyince önce telefonun izni sorulur, sonra siteye verilir.
        micPerm = registerForActivityResult(new ActivityResultContracts.RequestPermission(), granted -> {
            PermissionRequest r = micRequest; micRequest = null;
            if (r == null) return;
            if (granted) r.grant(new String[]{PermissionRequest.RESOURCE_AUDIO_CAPTURE}); else r.deny();
        });
        // Siteden tek tek istenen izinler: sonuç siteye drPerm(ad, durum) ile bildirilir.
        permLauncher = registerForActivityResult(new ActivityResultContracts.RequestPermission(), granted -> {
            String n = permPending; permPending = null;
            if (n == null) return;
            NotifWorker.prefs(this).edit().putBoolean("perm_asked_" + n, true).apply();
            if ("notif".equals(n)) NotifWorker.prefs(this).edit().putBoolean("notif_asked", true).apply();
            if ("location".equals(n) && geoCb != null) { geoCb.invoke(geoOrigin, granted, false); geoCb = null; }
            js("window.drPerm&&drPerm('" + n + "','" + permState(n) + "')");
        });
        NotifWorker.channel(this);
        NotifWorker.schedule(this);
        Push.init(this);
        ads = new Ads(this);
        billing = new Billing(this);

        root = new FrameLayout(this);
        root.setBackgroundColor(BG);
        web = new WebView(this);
        web.setBackgroundColor(BG);
        // Uygulama arka plandayken Android sayfayı çizen süreci önemsiz sayıp kapatabiliyor;
        // geri dönünce birkaç saniye siyah ekran oluyordu. Süreci önemli tutuyoruz.
        if (Build.VERSION.SDK_INT >= 26)
            web.setRendererPriorityPolicy(WebView.RENDERER_PRIORITY_IMPORTANT, false);
        root.addView(web, new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
        setContentView(root);
        // Android 15+ uygulamayı kenardan kenara çizer: durum çubuğu, gezinme çubuğu ve klavye kadar boşluk bırakılır.
        ViewCompat.setOnApplyWindowInsetsListener(root, (v, insets) -> {
            Insets b = insets.getInsets(WindowInsetsCompat.Type.systemBars() | WindowInsetsCompat.Type.displayCutout());
            Insets ime = insets.getInsets(WindowInsetsCompat.Type.ime());
            v.setPadding(b.left, b.top, b.right, Math.max(b.bottom, ime.bottom));
            return WindowInsetsCompat.CONSUMED;
        });
        showSplash();

        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setGeolocationEnabled(true);
        s.setDomStorageEnabled(true);
        s.setDatabaseEnabled(true);
        s.setMediaPlaybackRequiresUserGesture(false);
        s.setAllowFileAccess(false);
        s.setAllowContentAccess(true);
        s.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        s.setUserAgentString(s.getUserAgentString() + " DoredorApp/1");
        CookieManager.getInstance().setAcceptCookie(true);
        CookieManager.getInstance().setAcceptThirdPartyCookies(web, true);

        web.setWebViewClient(new WebViewClient() {
            @Override
            public boolean onRenderProcessGone(WebView view, RenderProcessGoneDetail detail) {
                // Sayfa süreci yine de kapatıldıysa uygulama çökmeden yeniden kurulur.
                if (view != web) return true;
                root.removeView(web);
                web.destroy();
                web = null;
                recreate();
                return true;
            }

            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                Uri u = request.getUrl();
                String scheme = u.getScheme();
                // Site, Supabase, iyzico ve bankaların 3D Secure sayfaları uygulama içinde açılır.
                if ("https".equals(scheme) || "http".equals(scheme)) return false;
                openExternal(u);
                return true;
            }

            @Override
            public void onPageStarted(WebView view, String url, android.graphics.Bitmap favicon) {
                Uri u = Uri.parse(url);
                onOwnSite = "https".equals(u.getScheme()) && HOST.equals(u.getHost());
            }

            @Override
            public void onPageFinished(WebView view, String url) {
                hideSplash();
            }

            @Override
            public void onReceivedError(WebView view, WebResourceRequest request, WebResourceError error) {
                if (request.isForMainFrame()) {
                    view.loadDataWithBaseURL(null, OFFLINE, "text/html", "utf-8", null);
                }
            }
        });

        chrome = new WebChromeClient() {
            @Override
            public void onPermissionRequest(PermissionRequest request) {
                boolean ours = request.getOrigin() != null && HOST.equals(request.getOrigin().getHost());
                boolean audio = false;
                for (String r : request.getResources()) if (PermissionRequest.RESOURCE_AUDIO_CAPTURE.equals(r)) audio = true;
                if (!ours || !audio) { request.deny(); return; }
                runOnUiThread(() -> {
                    if (ContextCompat.checkSelfPermission(MainActivity.this, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
                        request.grant(new String[]{PermissionRequest.RESOURCE_AUDIO_CAPTURE});
                    } else {
                        if (micRequest != null) micRequest.deny();
                        micRequest = request;
                        micPerm.launch(Manifest.permission.RECORD_AUDIO);
                    }
                });
            }

            @Override
            public void onGeolocationPermissionsShowPrompt(String origin, GeolocationPermissions.Callback callback) {
                boolean ours = origin != null && origin.contains(HOST);
                if (!ours) { callback.invoke(origin, false, false); return; }
                runOnUiThread(() -> {
                    if (ContextCompat.checkSelfPermission(MainActivity.this, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED) {
                        callback.invoke(origin, true, false);
                    } else if (permPending == null) {
                        geoCb = callback; geoOrigin = origin; permPending = "location";
                        permLauncher.launch(Manifest.permission.ACCESS_COARSE_LOCATION);
                    } else callback.invoke(origin, false, false);
                });
            }

            @Override
            public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> callback, FileChooserParams params) {
                if (fileCallback != null) fileCallback.onReceiveValue(null);
                fileCallback = callback;
                try {
                    filePicker.launch(params.createIntent());
                    return true;
                } catch (ActivityNotFoundException e) {
                    fileCallback = null;
                    return false;
                }
            }

            @Override
            public void onShowCustomView(View view, CustomViewCallback callback) {
                if (fullView != null) {
                    callback.onCustomViewHidden();
                    return;
                }
                fullView = view;
                fullCallback = callback;
                root.addView(view, new FrameLayout.LayoutParams(
                        FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
                web.setVisibility(View.GONE);
            }

            @Override
            public void onHideCustomView() {
                if (fullView == null) return;
                root.removeView(fullView);
                fullView = null;
                web.setVisibility(View.VISIBLE);
                if (fullCallback != null) fullCallback.onCustomViewHidden();
                fullCallback = null;
            }
        };
        web.setWebChromeClient(chrome);

        // İndirme: şarkı ve klipler Android'in indirme yöneticisiyle "İndirilenler/Doredor" klasörüne kaydedilir.
        web.setDownloadListener((url, userAgent, contentDisposition, mimeType, length) ->
                download(url, userAgent, contentDisposition, mimeType));

        // Oynatma bildirimi: site çalan şarkıyı bildirir, bildirim düğmeleri siteye geri döner.
        web.addJavascriptInterface(new MediaBridge(), "DoredorNative");
        PlaybackService.sink = (cmd, value) -> runOnUiThread(() -> {
            if (web != null) web.evaluateJavascript(
                    "window.drMedia&&window.drMedia(" + JSONObject.quote(cmd) + "," + value + ")", null);
        });

        getOnBackPressedDispatcher().addCallback(this, new OnBackPressedCallback(true) {
            @Override
            public void handleOnBackPressed() {
                if (fullView != null) {
                    chrome.onHideCustomView();
                    return;
                }
                if (web == null) return;
                // Önce sitedeki açık pencere, oynatıcı veya sekme kapatılır.
                web.evaluateJavascript("(window.drBack&&window.drBack())?1:0", r -> {
                    if ("1".equals(r)) return;
                    if (web.canGoBack()) web.goBack();
                    else moveTaskToBack(true); // Müzik arka planda çalmaya devam eder.
                });
            }
        });

        if (savedInstanceState != null) web.restoreState(savedInstanceState);
        else web.loadUrl(startUrl(getIntent()));
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        Uri u = intent.getData();
        if (u != null && HOST.equals(u.getHost()) && web != null) web.loadUrl(u.toString());
    }

    @Override
    protected void onSaveInstanceState(Bundle outState) {
        super.onSaveInstanceState(outState);
        if (web != null) web.saveState(outState);
    }

    @Override
    protected void onResume() {
        super.onResume();
        NotifWorker.foreground = true;
        live = this;
        // Arka plandan dönünce bildirimleri hemen yenile.
        js("window.drNotifNow&&drNotifNow()");
        repaint();
    }

    @Override
    public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus) repaint();
    }

    // Son uygulamalar ekranından dönünce bazı cihazlarda WebView, ekrana dokunulana kadar
    // yeni kare çizmiyor ve ekran siyah kalıyordu. Görünümü ve sayfayı birkaç kez yeniden
    // çizdirerek ilk kareyi dokunmaya gerek kalmadan üretiyoruz.
    private void repaint() {
        if (web == null) return;
        web.setVisibility(View.VISIBLE);
        web.onResume();
        web.resumeTimers();
        web.invalidate();
        web.requestLayout();
        root.invalidate();
        for (int d : new int[]{16, 120, 400, 1000}) {
            root.postDelayed(() -> {
                if (web == null) return;
                web.invalidate();
                web.evaluateJavascript("window.drRepaint&&drRepaint()", null);
            }, d);
        }
    }

    @Override
    protected void onPause() {
        super.onPause();
        NotifWorker.foreground = false;
        if (live == this) live = null;
        CookieManager.getInstance().flush();
    }

    private void showSplash() {
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setGravity(Gravity.CENTER);
        box.setBackgroundColor(BG);
        ImageView logo = new ImageView(this);
        logo.setImageResource(R.drawable.splash_logo);
        logo.setAdjustViewBounds(true);
        int w = (int) TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, 240, getResources().getDisplayMetrics());
        box.addView(logo, new LinearLayout.LayoutParams(Math.min(w, (int) (getResources().getDisplayMetrics().widthPixels * 0.62)), LinearLayout.LayoutParams.WRAP_CONTENT));
        TextView slogan = new TextView(this);
        boolean tr = Locale.getDefault().getLanguage().equals("tr");
        slogan.setText(tr ? "Yapay zekâ müziklerinin yeni evreni." : "The new universe of AI music.");
        slogan.setTextColor(Color.parseColor("#B9BAC6"));
        slogan.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        slogan.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.topMargin = (int) TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, 14, getResources().getDisplayMetrics());
        box.addView(slogan, lp);
        splash = box;
        root.addView(box, new FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
        // Sayfa hiç yüklenemese bile en geç 8 saniyede kalkar.
        root.postDelayed(this::hideSplash, 8000);
    }

    private void hideSplash() {
        runOnUiThread(() -> {
            View s = splash;
            if (s == null) return;
            splash = null;
            s.animate().alpha(0f).setDuration(250).withEndAction(() -> root.removeView(s)).start();
        });
    }

    /** Ekrandaki etkinlik; uygulama açıkken gelen anlık bildirim sayacı hemen yenilesin diye. */
    static volatile MainActivity live;

    static void notifyNow() {
        MainActivity a = live;
        if (a != null) a.runOnUiThread(() -> a.js("window.drNotifNow&&drNotifNow()"));
    }

    void js(String code) {
        runOnUiThread(() -> { if (web != null) web.evaluateJavascript(code, null); });
    }

    private String permName(String n) {
        switch (n) {
            case "mic": return Manifest.permission.RECORD_AUDIO;
            case "location": return Manifest.permission.ACCESS_COARSE_LOCATION;
            case "media": return Build.VERSION.SDK_INT >= 33 ? Manifest.permission.READ_MEDIA_AUDIO : Manifest.permission.READ_EXTERNAL_STORAGE;
            case "notif": return Build.VERSION.SDK_INT >= 33 ? Manifest.permission.POST_NOTIFICATIONS : null;
            default: return null;
        }
    }

    /** İzin durumu: "granted", "default" (sorulabilir) ya da "denied" (ayarlardan açılmalı). */
    String permState(String n) {
        if ("notif".equals(n)) return notifState();
        String p = permName(n);
        if (p == null) return "denied";
        if (ContextCompat.checkSelfPermission(this, p) == PackageManager.PERMISSION_GRANTED) return "granted";
        boolean asked = NotifWorker.prefs(this).getBoolean("perm_asked_" + n, false);
        if (!asked || shouldShowRequestPermissionRationale(p)) return "default";
        return "denied";
    }

    private void openAppSettings() {
        try {
            startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + getPackageName())));
        } catch (Exception ignored) { }
    }

    /** "granted", "default" (henüz sorulmadı / tekrar sorulabilir) ya da "denied" (ayarlardan açılmalı). */
    private String notifState() {
        if (NotificationManagerCompat.from(this).areNotificationsEnabled()
                && (Build.VERSION.SDK_INT < 33 || ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED))
            return "granted";
        if (Build.VERSION.SDK_INT < 33) return "denied";
        boolean asked = NotifWorker.prefs(this).getBoolean("notif_asked", false);
        if (!asked || shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)) return "default";
        return "denied";
    }

    private void openNotifSettings() {
        try {
            startActivity(new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, getPackageName()));
        } catch (Exception e) {
            startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + getPackageName())));
        }
    }

    @Override
    protected void onStart() {
        super.onStart();
        // Uzun süre arka planda kaldıysa sayfa yeniden çizilene kadar siyah yerine uygulamanın
        // kendi rengi gösterilir; ilk kare hazır olunca kalkar.
        if (web == null || splash != null || cover != null) return;
        if (stoppedAt == 0 || SystemClock.elapsedRealtime() - stoppedAt < 20000) return;
        View c = new View(this);
        c.setBackgroundColor(BG);
        cover = c;
        root.addView(c, new FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
        Runnable off = () -> {
            if (cover != c) return;
            cover = null;
            c.animate().alpha(0f).setDuration(120).withEndAction(() -> root.removeView(c)).start();
        };
        if (Build.VERSION.SDK_INT >= 23) web.postVisualStateCallback(1, new WebView.VisualStateCallback() {
            @Override public void onComplete(long id) { root.post(off); }
        });
        root.postDelayed(off, 2500);
    }

    @Override
    protected void onStop() {
        super.onStop();
        stoppedAt = SystemClock.elapsedRealtime();
        // "Arka planda çal" kapalıysa site müziği duraklatır.
        if (web != null && !isChangingConfigurations())
            web.evaluateJavascript("window.drHidden&&window.drHidden()", null);
    }

    @Override
    protected void onDestroy() {
        if (!isChangingConfigurations()) {
            PlaybackService.sink = null;
            PlaybackService.stopAll(this);
        }
        if (web != null) {
            web.destroy();
            web = null;
        }
        if (billing != null) billing.close();
        super.onDestroy();
    }

    private String startUrl(Intent intent) {
        Uri u = intent == null ? null : intent.getData();
        if (u != null && HOST.equals(u.getHost())) return u.toString();
        return HOME;
    }

    private void openExternal(Uri u) {
        try {
            Intent i = "intent".equals(u.getScheme())
                    ? Intent.parseUri(u.toString(), Intent.URI_INTENT_SCHEME)
                    : new Intent(Intent.ACTION_VIEW, u);
            i.addCategory(Intent.CATEGORY_BROWSABLE);
            i.setComponent(null);
            startActivity(i);
        } catch (Exception ignored) {
            // Açabilecek uygulama yoksa bağlantı yok sayılır.
        }
    }


    private void download(String url, String userAgent, String contentDisposition, String mimeType) {
        Uri u = Uri.parse(url);
        if (!"https".equals(u.getScheme())) {
            Toast.makeText(this, "Bu dosya indirilemiyor.", Toast.LENGTH_SHORT).show();
            return;
        }
        String name = u.getQueryParameter("download");
        if (name == null || name.trim().isEmpty()) name = URLUtil.guessFileName(url, contentDisposition, mimeType);
        name = name.replaceAll("[\\\\/:*?\"<>|]", "").trim();
        if (name.isEmpty()) name = "doredor";
        try {
            DownloadManager.Request r = new DownloadManager.Request(u)
                    .setTitle(name)
                    .setDescription("Doredor")
                    .setMimeType(mimeType)
                    .addRequestHeader("User-Agent", userAgent)
                    .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                    .setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, "Doredor/" + name);
            ((DownloadManager) getSystemService(Context.DOWNLOAD_SERVICE)).enqueue(r);
            Toast.makeText(this, "İndiriliyor: " + name, Toast.LENGTH_SHORT).show();
        } catch (Exception e) {
            // Eski Android sürümlerinde depolama izni yoksa tarayıcıyla indir.
            openExternal(u);
        }
    }

    private class MediaBridge {
        /** Site açılış ekranını gösterdi: yerel açılış ekranı yerini ona bırakır (ikisi aynı görünümde). */
        @JavascriptInterface
        public void splashShown() { hideSplash(); }

        @JavascriptInterface
        public String notifState() { return MainActivity.this.notifState(); }

        @JavascriptInterface
        public void requestNotifications() {
            if (!onOwnSite) return;
            runOnUiThread(() -> {
                String st = MainActivity.this.notifState();
                if ("granted".equals(st)) { js("window.drNotifPerm&&window.drNotifPerm('granted')"); return; }
                if (Build.VERSION.SDK_INT >= 33 && "default".equals(st)) notifPerm.launch(Manifest.permission.POST_NOTIFICATIONS);
                else openNotifSettings(); // kalıcı olarak reddedildiyse veya eski Android'de kapatıldıysa
            });
        }

        @JavascriptInterface
        public String permState(String n) { return n == null ? "denied" : MainActivity.this.permState(n); }

        /** Telefonun gerçek izin penceresini açar; kalıcı reddedildiyse uygulama ayarlarını açar. Sonuç drPerm ile gelir. */
        @JavascriptInterface
        public void requestPerm(String n) {
            if (!onOwnSite || n == null) return;
            runOnUiThread(() -> {
                String st = MainActivity.this.permState(n);
                if ("granted".equals(st)) { js("window.drPerm&&drPerm('" + n + "','granted')"); return; }
                String p = permName(n);
                if ("default".equals(st) && p != null && permPending == null) { permPending = n; permLauncher.launch(p); return; }
                if ("notif".equals(n)) openNotifSettings(); else openAppSettings();
                js("window.drPerm&&drPerm('" + n + "','settings')");
            });
        }

        @JavascriptInterface
        public void requestMedia() {
            if (!onOwnSite) return;
            String perm = Build.VERSION.SDK_INT >= 33 ? Manifest.permission.READ_MEDIA_AUDIO : Manifest.permission.READ_EXTERNAL_STORAGE;
            if (ContextCompat.checkSelfPermission(MainActivity.this, perm) == PackageManager.PERMISSION_GRANTED) return;
            if (NotifWorker.prefs(MainActivity.this).getBoolean("media_asked", false)) return; // yalnızca bir kez sor
            NotifWorker.prefs(MainActivity.this).edit().putBoolean("media_asked", true).apply();
            runOnUiThread(() -> mediaPerm.launch(perm));
        }

        @JavascriptInterface
        public void setDevice(String secret) {
            if (!onOwnSite || secret == null || !secret.matches("[0-9a-f]{64}")) return;
            NotifWorker.prefs(MainActivity.this).edit().putString("device", secret).apply();
            NotifWorker.schedule(MainActivity.this);
            Push.init(MainActivity.this);
            Push.register(MainActivity.this);
        }

        @JavascriptInterface
        public String getDevice() {
            if (!onOwnSite) return "";
            return NotifWorker.prefs(MainActivity.this).getString("device", "");
        }

        @JavascriptInterface
        public void clearDevice() {
            if (!onOwnSite) return;
            NotifWorker.prefs(MainActivity.this).edit().remove("device").remove("fcm_sent").apply();
            NotifWorker.cancel(MainActivity.this);
        }

        @JavascriptInterface
        public void share(String title, String text, String url) {
            if (!onOwnSite) return;
            runOnUiThread(() -> {
                Intent send = new Intent(Intent.ACTION_SEND)
                        .setType("text/plain")
                        .putExtra(Intent.EXTRA_SUBJECT, title)
                        .putExtra(Intent.EXTRA_TEXT, text + "\n" + url);
                try {
                    startActivity(Intent.createChooser(send, "Paylaş"));
                } catch (ActivityNotFoundException ignored) {
                }
            });
        }

        @JavascriptInterface
        public void shareImage(String b64, String text) {
            if (!onOwnSite || b64 == null) return;
            try {
                String data = b64.contains(",") ? b64.substring(b64.indexOf(',') + 1) : b64;
                byte[] bytes = android.util.Base64.decode(data, android.util.Base64.DEFAULT);
                if (bytes.length > 12 * 1024 * 1024) return;
                java.io.File dir = new java.io.File(getCacheDir(), "share");
                if (!dir.exists()) dir.mkdirs();
                java.io.File f = new java.io.File(dir, "doredor.png");
                try (java.io.FileOutputStream o = new java.io.FileOutputStream(f)) { o.write(bytes); }
                Uri uri = androidx.core.content.FileProvider.getUriForFile(MainActivity.this, getPackageName() + ".share", f);
                runOnUiThread(() -> {
                    Intent send = new Intent(Intent.ACTION_SEND)
                            .setType("image/png")
                            .putExtra(Intent.EXTRA_STREAM, uri)
                            .putExtra(Intent.EXTRA_TEXT, text == null ? "" : text)
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                    try {
                        startActivity(Intent.createChooser(send, "Paylaş"));
                    } catch (ActivityNotFoundException ignored) {
                    }
                });
            } catch (Exception ignored) {
            }
        }

        @JavascriptInterface
        public void open(String url) {
            if (!onOwnSite) return;
            Uri u = Uri.parse(url);
            String sc = u.getScheme();
            if (!"https".equals(sc) && !"mailto".equals(sc)) return;
            runOnUiThread(() -> openExternal(u));
        }

        @JavascriptInterface
        public void copy(String text) {
            if (!onOwnSite) return;
            runOnUiThread(() -> {
                ClipboardManager cb = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
                cb.setPrimaryClip(ClipData.newPlainText("Doredor", text));
            });
        }

        @JavascriptInterface
        public void media(String json) {
            if (!onOwnSite) return;
            try {
                JSONObject o = new JSONObject(json);
                boolean playing = o.optBoolean("playing");
                Intent i = new Intent(MainActivity.this, PlaybackService.class)
                        .setAction(PlaybackService.ACTION_UPDATE)
                        .putExtra("title", o.optString("title"))
                        .putExtra("artist", o.optString("artist"))
                        .putExtra("art", o.optString("art"))
                        .putExtra("playing", playing)
                        .putExtra("pos", o.optLong("pos"))
                        .putExtra("dur", o.optLong("dur"));
                if (playing) ContextCompat.startForegroundService(MainActivity.this, i);
                else if (PlaybackService.running) startService(i);
            } catch (Exception ignored) {
                // Bildirim gösterilemese de müzik çalmaya devam eder.
            }
        }

        /** Site "şarkı değişti" ("song") ya da "klip değişti" ("clip") der; reklam gösterilip gösterilmeyeceğine uygulama karar verir. */
        @JavascriptInterface
        public void adEvent(String kind) {
            if (!onOwnSite || kind == null) return;
            runOnUiThread(() -> { if (ads != null) ads.event(kind); });
        }

        /** Reklam teşhisi: son yükleme durumu (ayarlar ekranında gösterilir). */
        @JavascriptInterface
        public String adStatus() { return ads == null ? "kapalı" : ads.status(); }

        /** Google Play satın alma hazır mı (Play Store'dan kurulmuş ve Play hizmetleri çalışıyor). */
        @JavascriptInterface
        public boolean playReady() { return onOwnSite && billing != null && billing.ready(); }

        @JavascriptInterface
        public String playPrices() { return billing == null ? "{}" : billing.prices(); }

        @JavascriptInterface
        public String playBuy(String productId, String accountId) {
            if (!onOwnSite || billing == null || productId == null || !Billing.PRODUCTS.contains(productId)) return "unavailable";
            final String[] out = {"error"};
            final java.util.concurrent.CountDownLatch l = new java.util.concurrent.CountDownLatch(1);
            runOnUiThread(() -> { try { out[0] = billing.buy(productId, accountId); } finally { l.countDown(); } });
            try { l.await(3, java.util.concurrent.TimeUnit.SECONDS); } catch (InterruptedException ignored) { }
            return out[0];
        }

        /** Sunucu satın almayı doğrulayıp yükledikten sonra: ürünü tüket. */
        @JavascriptInterface
        public void playFinish(String token) {
            if (!onOwnSite || billing == null) return;
            runOnUiThread(() -> billing.finish(token));
        }

        @JavascriptInterface
        public void playRestore() {
            if (!onOwnSite || billing == null) return;
            runOnUiThread(() -> billing.restore());
        }

        @JavascriptInterface
        public void mediaStop() {
            if (!onOwnSite) return;
            runOnUiThread(() -> PlaybackService.stopAll(MainActivity.this));
        }
    }
}

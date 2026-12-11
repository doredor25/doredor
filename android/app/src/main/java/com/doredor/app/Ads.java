package com.doredor.app;

import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;

import androidx.annotation.NonNull;
import androidx.lifecycle.Lifecycle;

import com.google.android.gms.ads.AdError;
import com.google.android.gms.ads.AdRequest;
import com.google.android.gms.ads.FullScreenContentCallback;
import com.google.android.gms.ads.LoadAdError;
import com.google.android.gms.ads.MobileAds;
import com.google.android.gms.ads.interstitial.InterstitialAd;
import com.google.android.gms.ads.interstitial.InterstitialAdLoadCallback;

/**
 * Tam ekran (interstitial) reklamlar. Site, şarkı ya da klip değiştiğinde {@link #event} ile haber verir;
 * ne zaman reklam çıkacağına burada karar verilir.
 *
 * Kurallar (aşağıdaki sabitlerden ayarlanır):
 *  - Uygulama açılışından sonra ilk {@link #WARMUP_MS} boyunca reklam yok.
 *  - İki reklam arası en az {@link #MIN_GAP_MS}.
 *  - Her {@link #SONG_EVERY}. şarkı değişiminde ya da her {@link #CLIP_EVERY}. klip değişiminde bir reklam.
 *  - Uygulama ekranda değilken (arka planda müzik çalarken) reklam gösterilmez ve sayaç ilerlemez.
 *  - Premium (reklamsız) üyeler için site hiç haber vermez.
 * Reklam sırasında şarkı/klip duraklatılır, reklam kapanınca kaldığı yerden devam eder.
 */
final class Ads {

    static final int SONG_EVERY = 5;
    static final int CLIP_EVERY = 6;
    static final long WARMUP_MS = 3 * 60_000L;
    static final long MIN_GAP_MS = 3 * 60_000L;

    private final MainActivity a;
    private final Handler h = new Handler(Looper.getMainLooper());
    private final long startedAt = SystemClock.elapsedRealtime();
    private InterstitialAd ad;
    private boolean loading, showing;
    private int songs, clips, fails;
    private long lastShown;

    Ads(MainActivity activity) {
        a = activity;
        // SDK başlatma ana iş parçacığını yormasın diye arka planda yapılır.
        new Thread(() -> {
            try {
                MobileAds.initialize(a);
            } catch (Throwable ignored) {
                return; // Reklam kurulamazsa uygulama reklamsız çalışmaya devam eder.
            }
            a.runOnUiThread(this::load);
        }).start();
    }

    private boolean resumed() {
        return a.getLifecycle().getCurrentState().isAtLeast(Lifecycle.State.RESUMED);
    }

    private void load() {
        if (ad != null || loading || a.isFinishing() || a.isDestroyed()) return;
        loading = true;
        InterstitialAd.load(a, BuildConfig.ADMOB_INTERSTITIAL, new AdRequest.Builder().build(),
                new InterstitialAdLoadCallback() {
                    @Override
                    public void onAdLoaded(@NonNull InterstitialAd i) {
                        ad = i;
                        loading = false;
                        fails = 0;
                    }

                    @Override
                    public void onAdFailedToLoad(@NonNull LoadAdError e) {
                        ad = null;
                        loading = false;
                        // Art arda başarısız olursa bekleme süresi uzar (en fazla 5 dakika).
                        long wait = Math.min(300_000L, 30_000L * (1L << Math.min(fails++, 4)));
                        h.postDelayed(Ads.this::load, wait);
                    }
                });
    }

    /** Siteden gelen olay: kind = "song" ya da "clip". Ana iş parçacığında çağrılır. */
    void event(String kind) {
        boolean song = "song".equals(kind);
        if (!song && !"clip".equals(kind)) return;
        if (showing || !resumed()) return;
        if (song) songs++;
        else clips++;
        if (songs < SONG_EVERY && clips < CLIP_EVERY) return;

        long now = SystemClock.elapsedRealtime();
        if (now - startedAt < WARMUP_MS) return;
        if (lastShown != 0 && now - lastShown < MIN_GAP_MS) return;
        if (ad == null) {
            load();
            return; // Hazır reklam yok; sayaç eşikte kalır, sonraki değişimde tekrar denenir.
        }

        InterstitialAd i = ad;
        ad = null;
        showing = true;
        songs = 0;
        clips = 0;
        i.setFullScreenContentCallback(new FullScreenContentCallback() {
            @Override
            public void onAdDismissedFullScreenContent() {
                done();
            }

            @Override
            public void onAdFailedToShowFullScreenContent(@NonNull AdError e) {
                done();
            }
        });
        a.js("window.drAd&&drAd('start')");
        i.show(a);
    }

    private void done() {
        showing = false;
        lastShown = SystemClock.elapsedRealtime();
        a.js("window.drAd&&drAd('end')");
        load();
    }
}

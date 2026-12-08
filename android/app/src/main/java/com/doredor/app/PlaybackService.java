package com.doredor.app;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.support.v4.media.MediaMetadataCompat;
import android.support.v4.media.session.MediaSessionCompat;
import android.support.v4.media.session.PlaybackStateCompat;

import androidx.annotation.Nullable;
import androidx.core.app.NotificationCompat;
import androidx.core.app.ServiceCompat;

import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Şarkı çalarken bildirim alanında ve kilit ekranında kapak, başlık ve
 * önceki / oynat-duraklat / sonraki düğmelerini gösterir. Çalma sürdükçe ön planda
 * kalır; böylece Android uygulamayı arka planda kapatmaz ve müzik kesilmez.
 * Asıl oynatma sitedeki ses öğesinde yapılır; bu servis yalnızca durumu yansıtır
 * ve düğmeleri siteye iletir.
 */
public class PlaybackService extends Service {

    static final String ACTION_UPDATE = "com.doredor.app.UPDATE";
    static final String ACTION_CMD = "com.doredor.app.CMD";
    static final String EXTRA_CMD = "cmd";

    private static final String CHANNEL = "playback";
    private static final int NOTIFICATION_ID = 1;

    /** Bildirim düğmeleri bu dinleyiciye gider (MainActivity siteye iletir). */
    interface Sink { void send(String cmd, long value); }
    static volatile Sink sink;
    static volatile boolean running;

    private MediaSessionCompat session;
    private NotificationManager nm;
    private final ExecutorService io = Executors.newSingleThreadExecutor();
    private final Handler main = new Handler(Looper.getMainLooper());

    private String title = "", artist = "", artUrl = "";
    private Bitmap art;
    private boolean playing;
    private long pos, dur;
    private boolean foreground;

    @Override
    public void onCreate() {
        super.onCreate();
        running = true;
        nm = (NotificationManager) getSystemService(Context.NOTIFICATION_SERVICE);
        if (Build.VERSION.SDK_INT >= 26) {
            NotificationChannel ch = new NotificationChannel(CHANNEL, "Oynatma", NotificationManager.IMPORTANCE_LOW);
            ch.setDescription("Çalan şarkı ve oynatma düğmeleri");
            ch.setShowBadge(false);
            ch.setSound(null, null);
            nm.createNotificationChannel(ch);
        }
        session = new MediaSessionCompat(this, "Doredor");
        session.setCallback(new MediaSessionCompat.Callback() {
            @Override public void onPlay() { forward("play", 0); }
            @Override public void onPause() { forward("pause", 0); }
            @Override public void onSkipToNext() { forward("next", 0); }
            @Override public void onSkipToPrevious() { forward("prev", 0); }
            @Override public void onSeekTo(long ms) { forward("seek", ms); }
            @Override public void onStop() { forward("pause", 0); }
        });
        session.setSessionActivity(openAppIntent());
        session.setActive(true);
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        String action = intent == null ? null : intent.getAction();
        if (ACTION_CMD.equals(action)) {
            String cmd = intent.getStringExtra(EXTRA_CMD);
            if ("dismiss".equals(cmd)) {
                forward("pause", 0);
                shutdown();
                return START_NOT_STICKY;
            }
            forward(cmd, 0);
            // Düğmeye basılınca bildirim hemen güncellensin (site birazdan kesin durumu gönderir).
            if ("toggle".equals(cmd)) { playing = !playing; publish(); }
            return START_NOT_STICKY;
        }
        if (ACTION_UPDATE.equals(action)) {
            title = nz(intent.getStringExtra("title"));
            artist = nz(intent.getStringExtra("artist"));
            playing = intent.getBooleanExtra("playing", false);
            pos = intent.getLongExtra("pos", 0);
            dur = intent.getLongExtra("dur", 0);
            String a = nz(intent.getStringExtra("art"));
            if (!a.equals(artUrl)) { artUrl = a; art = null; loadArt(a); }
            publish();
        }
        return START_NOT_STICKY;
    }

    private void forward(String cmd, long value) {
        Sink s = sink;
        if (s != null && cmd != null) s.send(cmd, value);
    }

    private void publish() {
        MediaMetadataCompat.Builder md = new MediaMetadataCompat.Builder()
                .putString(MediaMetadataCompat.METADATA_KEY_TITLE, title)
                .putString(MediaMetadataCompat.METADATA_KEY_ARTIST, artist)
                .putString(MediaMetadataCompat.METADATA_KEY_ALBUM, "Doredor");
        if (dur > 0) md.putLong(MediaMetadataCompat.METADATA_KEY_DURATION, dur);
        if (art != null) md.putBitmap(MediaMetadataCompat.METADATA_KEY_ALBUM_ART, art);
        session.setMetadata(md.build());
        session.setPlaybackState(new PlaybackStateCompat.Builder()
                .setActions(PlaybackStateCompat.ACTION_PLAY | PlaybackStateCompat.ACTION_PAUSE
                        | PlaybackStateCompat.ACTION_PLAY_PAUSE | PlaybackStateCompat.ACTION_SKIP_TO_NEXT
                        | PlaybackStateCompat.ACTION_SKIP_TO_PREVIOUS | PlaybackStateCompat.ACTION_SEEK_TO
                        | PlaybackStateCompat.ACTION_STOP)
                .setState(playing ? PlaybackStateCompat.STATE_PLAYING : PlaybackStateCompat.STATE_PAUSED,
                        pos, playing ? 1f : 0f)
                .build());

        NotificationCompat.Builder b = new NotificationCompat.Builder(this, CHANNEL)
                .setSmallIcon(R.drawable.ic_stat_note)
                .setContentTitle(title)
                .setContentText(artist)
                .setLargeIcon(art)
                .setContentIntent(openAppIntent())
                .setDeleteIntent(cmdIntent("dismiss", 4))
                .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                .setCategory(NotificationCompat.CATEGORY_TRANSPORT)
                .setOnlyAlertOnce(true)
                .setShowWhen(false)
                .setSilent(true)
                .setOngoing(playing)
                .addAction(R.drawable.ic_n_prev, "Önceki", cmdIntent("prev", 1))
                .addAction(playing ? R.drawable.ic_n_pause : R.drawable.ic_n_play,
                        playing ? "Duraklat" : "Oynat", cmdIntent("toggle", 2))
                .addAction(R.drawable.ic_n_next, "Sonraki", cmdIntent("next", 3))
                .setStyle(new androidx.media.app.NotificationCompat.MediaStyle()
                        .setMediaSession(session.getSessionToken())
                        .setShowActionsInCompactView(0, 1, 2));
        Notification n = b.build();

        if (playing) {
            try {
                ServiceCompat.startForeground(this, NOTIFICATION_ID, n,
                        Build.VERSION.SDK_INT >= 29 ? ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK : 0);
                foreground = true;
            } catch (Exception e) {
                // Ön plana geçilemediyse (sistem izin vermediyse) en azından bildirimi göster.
                nm.notify(NOTIFICATION_ID, n);
            }
        } else {
            if (foreground) {
                // Duraklatınca bildirim kalır ama kaydırılarak kapatılabilir.
                ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_DETACH);
                foreground = false;
            }
            nm.notify(NOTIFICATION_ID, n);
        }
    }

    private void loadArt(String u) {
        if (u.isEmpty() || !u.startsWith("https://")) return;
        io.execute(() -> {
            Bitmap bmp = download(u);
            main.post(() -> {
                if (!u.equals(artUrl) || !running) return;
                art = bmp;
                publish();
            });
        });
    }

    private static Bitmap download(String u) {
        HttpURLConnection c = null;
        try {
            c = (HttpURLConnection) new URL(u).openConnection();
            c.setConnectTimeout(8000);
            c.setReadTimeout(8000);
            byte[] data;
            try (InputStream in = c.getInputStream()) {
                java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
                byte[] buf = new byte[16384];
                int r, total = 0;
                while ((r = in.read(buf)) > 0) {
                    total += r;
                    if (total > 8 * 1024 * 1024) return null;
                    out.write(buf, 0, r);
                }
                data = out.toByteArray();
            }
            BitmapFactory.Options o = new BitmapFactory.Options();
            o.inJustDecodeBounds = true;
            BitmapFactory.decodeByteArray(data, 0, data.length, o);
            int s = 1;
            while (Math.max(o.outWidth, o.outHeight) / s > 512) s *= 2;
            o = new BitmapFactory.Options();
            o.inSampleSize = s;
            return BitmapFactory.decodeByteArray(data, 0, data.length, o);
        } catch (Exception e) {
            return null;
        } finally {
            if (c != null) c.disconnect();
        }
    }

    private PendingIntent openAppIntent() {
        Intent i = new Intent(this, MainActivity.class)
                .setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_REORDER_TO_FRONT);
        return PendingIntent.getActivity(this, 0, i,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    private PendingIntent cmdIntent(String cmd, int req) {
        Intent i = new Intent(this, PlaybackService.class).setAction(ACTION_CMD).putExtra(EXTRA_CMD, cmd);
        return PendingIntent.getService(this, req, i,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    private void shutdown() {
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE);
        foreground = false;
        nm.cancel(NOTIFICATION_ID);
        stopSelf();
    }

    /** Uygulama tamamen kapanınca bildirimi ve servisi kaldırır. */
    static void stopAll(Context c) {
        c.stopService(new Intent(c, PlaybackService.class));
        ((NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE)).cancel(NOTIFICATION_ID);
    }

    private static String nz(String s) { return s == null ? "" : s; }

    @Override
    public void onDestroy() {
        running = false;
        foreground = false;
        // Bildirim bilerek bırakılır: duraklatılmışken servis kapansa bile düğmeler servisi yeniden başlatır.
        session.setActive(false);
        session.release();
        io.shutdownNow();
        super.onDestroy();
    }

    @Nullable
    @Override
    public IBinder onBind(Intent intent) { return null; }
}

package com.doredor.app;

import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.os.Build;

import androidx.annotation.NonNull;
import androidx.core.app.NotificationCompat;
import androidx.core.app.NotificationManagerCompat;
import androidx.work.Constraints;
import androidx.work.ExistingPeriodicWorkPolicy;
import androidx.work.NetworkType;
import androidx.work.PeriodicWorkRequest;
import androidx.work.WorkManager;
import androidx.work.Worker;
import androidx.work.WorkerParameters;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.TimeUnit;

/**
 * Uygulama kapalıyken yeni bildirimleri (yorum yanıtı, yorum beğenisi, mesaj, takip) yaklaşık
 * 15 dakikada bir sunucudan çeker ve telefon bildirimi olarak gösterir. Sunucuya giriş bilgisi değil,
 * yalnızca bu telefona özel gizli bir anahtar gönderilir.
 */
public class NotifWorker extends Worker {

    static final String SUPABASE = "https://kuprruzewqrptrxbfnbs.supabase.co";
    // Herkese açık (publishable) anahtar; sitede de aynısı kullanılıyor.
    static final String KEY = "sb_publishable_SMKkfOgozhI3JcHYSQrtsQ_ive7LRen";
    static final String HOME = "https://doredor25.github.io/doredor/";
    static final String CHANNEL = "social";
    static final String PREFS = "doredor";
    private static final String WORK = "doredor-notifications";

    /** Uygulama ekrandayken site bildirimleri kendisi gösterir; çift bildirim olmasın. */
    static volatile boolean foreground;

    public NotifWorker(@NonNull Context c, @NonNull WorkerParameters p) { super(c, p); }

    static SharedPreferences prefs(Context c) { return c.getSharedPreferences(PREFS, Context.MODE_PRIVATE); }

    static void schedule(Context c) {
        if (prefs(c).getString("device", "").isEmpty()) return;
        PeriodicWorkRequest req = new PeriodicWorkRequest.Builder(NotifWorker.class, 15, TimeUnit.MINUTES)
                .setConstraints(new Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .build();
        WorkManager.getInstance(c).enqueueUniquePeriodicWork(WORK, ExistingPeriodicWorkPolicy.KEEP, req);
    }

    static void cancel(Context c) { WorkManager.getInstance(c).cancelUniqueWork(WORK); }

    static void channel(Context c) {
        if (Build.VERSION.SDK_INT < 26) return;
        NotificationManager nm = (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE);
        NotificationChannel ch = new NotificationChannel(CHANNEL, "Yanıtlar, beğeniler ve mesajlar", NotificationManager.IMPORTANCE_DEFAULT);
        ch.setDescription("Yorumuna yanıt, yorum beğenisi, özel mesaj ve yeni takipçi");
        nm.createNotificationChannel(ch);
    }

    @NonNull
    @Override
    public Result doWork() {
        Context c = getApplicationContext();
        String secret = prefs(c).getString("device", "");
        if (secret.isEmpty()) return Result.success();
        if (foreground) return Result.success();
        HttpURLConnection h = null;
        try {
            h = (HttpURLConnection) new URL(SUPABASE + "/rest/v1/rpc/doredor_device_pull").openConnection();
            h.setRequestMethod("POST");
            h.setConnectTimeout(15000);
            h.setReadTimeout(15000);
            h.setDoOutput(true);
            h.setRequestProperty("apikey", KEY);
            h.setRequestProperty("Content-Type", "application/json");
            byte[] body = new JSONObject().put("p_secret", secret).toString().getBytes(StandardCharsets.UTF_8);
            try (OutputStream o = h.getOutputStream()) { o.write(body); }
            int code = h.getResponseCode();
            if (code == 404) return Result.success(); // sunucuda bildirim özelliği henüz yok
            if (code >= 500) return Result.retry();
            if (code >= 400) return Result.success();
            String text;
            try (InputStream in = h.getInputStream()) {
                ByteArrayOutputStream out = new ByteArrayOutputStream();
                byte[] buf = new byte[8192];
                int r;
                while ((r = in.read(buf)) > 0) out.write(buf, 0, r);
                text = out.toString("UTF-8");
            }
            JSONObject res = new JSONObject(text);
            if (!res.optBoolean("ok")) {
                // Kayıt silinmiş (ör. çıkış yapıldı): bir daha deneme.
                prefs(c).edit().remove("device").apply();
                cancel(c);
                return Result.success();
            }
            show(c, res.optJSONArray("items"));
            return Result.success();
        } catch (Exception e) {
            return Result.retry();
        } finally {
            if (h != null) h.disconnect();
        }
    }

    static void show(Context c, JSONArray items) {
        if (items == null || items.length() == 0) return;
        NotificationManagerCompat nm = NotificationManagerCompat.from(c);
        if (!nm.areNotificationsEnabled()) return;
        channel(c);
        for (int i = 0; i < items.length(); i++) {
            JSONObject n = items.optJSONObject(i);
            if (n == null) continue;
            String type = n.optString("type"), who = "@" + n.optString("actor_name", "biri"), body = n.optString("body", "");
            if ("null".equals(body)) body = "";
            if (body.matches("^\\[\\[st:[a-z]+\\]\\]$")) body = "Çıkartma gönderdi 🎨";
            if (body.startsWith("[[vm:")) body = "🎤 Sesli mesaj";
            String track = n.optString("track_title", "");
            if ("null".equals(track)) track = "";
            String title;
            String link;
            switch (type) {
                case "reply": title = who + " yorumuna yanıt verdi"; link = HOME + "?s=" + n.optString("track_id") + "&cm=1"; break;
                case "comment": title = who + " şarkına yorum yaptı" + (track.isEmpty() ? "" : " · " + track); link = HOME + "?s=" + n.optString("track_id") + "&cm=1"; break;
                case "comment_like": title = who + " yorumunu beğendi"; link = HOME + "?s=" + n.optString("track_id") + "&cm=1"; break;
                case "dm": title = who + " sana mesaj gönderdi"; link = HOME + "?dm=" + n.optString("actor"); break;
                case "follow": title = who + " seni takip etmeye başladı"; link = HOME + "?u=" + Uri.encode(n.optString("actor_name")); break;
                case "anon": title = "Sana gizli bir mesaj geldi 🎭"; body = ""; link = HOME + "?an=1"; break;
                case "donate": title = who + " sana jeton gönderdi 🎁"; link = HOME + "?n=1"; break;
                case "remix": title = who + " şarkını remixledi 🔁" + (track.isEmpty() ? "" : " · " + track); link = HOME + "?s=" + n.optString("track_id"); break;
                case "mention": { String tid = n.optString("track_id", ""); title = who + " senden bahsetti"; link = (tid.isEmpty() || "null".equals(tid)) ? HOME + "?n=1" : HOME + "?s=" + tid + "&cm=1"; break; }
                default: title = "Doredor"; link = HOME + "?n=1";
            }
            Intent open = new Intent(Intent.ACTION_VIEW, Uri.parse(link), c, MainActivity.class)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
            int id = (int) (n.optLong("id") % Integer.MAX_VALUE);
            PendingIntent pi = PendingIntent.getActivity(c, id, open,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            NotificationCompat.Builder b = new NotificationCompat.Builder(c, CHANNEL)
                    .setSmallIcon(R.drawable.ic_stat_note)
                    .setContentTitle(title)
                    .setContentText(body)
                    .setStyle(new NotificationCompat.BigTextStyle().bigText(body))
                    .setContentIntent(pi)
                    .setAutoCancel(true)
                    .setCategory("dm".equals(type) ? NotificationCompat.CATEGORY_MESSAGE : NotificationCompat.CATEGORY_SOCIAL)
                    .setGroup("doredor-social");
            try { nm.notify(id, b.build()); } catch (SecurityException ignored) { }
        }
        if (items.length() > 1) {
            Intent open = new Intent(Intent.ACTION_VIEW, Uri.parse(HOME + "?n=1"), c, MainActivity.class)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
            PendingIntent pi = PendingIntent.getActivity(c, 0, open, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            try {
                nm.notify(0, new NotificationCompat.Builder(c, CHANNEL)
                        .setSmallIcon(R.drawable.ic_stat_note)
                        .setContentTitle(items.length() + " yeni bildirim")
                        .setContentIntent(pi).setAutoCancel(true)
                        .setGroup("doredor-social").setGroupSummary(true).build());
            } catch (SecurityException ignored) { }
        }
    }
}

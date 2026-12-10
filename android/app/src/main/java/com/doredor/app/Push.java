package com.doredor.app;

import android.content.Context;
import android.content.SharedPreferences;

import com.google.firebase.FirebaseApp;
import com.google.firebase.FirebaseOptions;
import com.google.firebase.messaging.FirebaseMessaging;

import org.json.JSONObject;

import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.Executors;

/**
 * Firebase Cloud Messaging: telefonun Firebase jetonunu alır ve sunucuya (yalnızca bu telefona ait
 * gizli anahtarla) kaydeder. Firebase yalnızca bildirim için kullanılır; giriş ve veriler Supabase'de.
 * google-services.json yoksa (BuildConfig alanları boşsa) hiçbir şey yapmaz.
 */
final class Push {
    private Push() { }

    static boolean configured() {
        return !BuildConfig.FB_APP_ID.isEmpty() && !BuildConfig.FB_API_KEY.isEmpty() && !BuildConfig.FB_PROJECT_ID.isEmpty();
    }

    /** Uygulama açılışında ve telefon kaydı yapıldığında çağrılır. */
    static void init(Context c) {
        if (!configured()) return;
        try {
            if (FirebaseApp.getApps(c).isEmpty()) {
                FirebaseApp.initializeApp(c, new FirebaseOptions.Builder()
                        .setApplicationId(BuildConfig.FB_APP_ID)
                        .setApiKey(BuildConfig.FB_API_KEY)
                        .setProjectId(BuildConfig.FB_PROJECT_ID)
                        .setGcmSenderId(BuildConfig.FB_SENDER_ID)
                        .build());
            }
            FirebaseMessaging.getInstance().getToken().addOnSuccessListener(t -> saveToken(c, t));
        } catch (Exception ignored) {
            // Firebase başlatılamazsa 15 dakikalık yedek kontrol çalışmaya devam eder.
        }
    }

    static void saveToken(Context c, String token) {
        if (token == null || token.isEmpty()) return;
        SharedPreferences p = NotifWorker.prefs(c);
        p.edit().putString("fcm", token).apply();
        register(c);
    }

    /** Jeton ve telefon kaydı varsa ve jeton bu kayda henüz gönderilmediyse sunucuya bildirir. */
    static void register(Context c) {
        SharedPreferences p = NotifWorker.prefs(c);
        String secret = p.getString("device", ""), token = p.getString("fcm", "");
        if (secret.isEmpty() || token.isEmpty()) return;
        String sent = p.getString("fcm_sent", "");
        if (sent.equals(secret.substring(0, 12) + token)) return;
        Executors.newSingleThreadExecutor().execute(() -> {
            HttpURLConnection h = null;
            try {
                h = (HttpURLConnection) new URL(NotifWorker.SUPABASE + "/rest/v1/rpc/doredor_device_set_token").openConnection();
                h.setRequestMethod("POST");
                h.setConnectTimeout(15000);
                h.setReadTimeout(15000);
                h.setDoOutput(true);
                h.setRequestProperty("apikey", NotifWorker.KEY);
                h.setRequestProperty("Content-Type", "application/json");
                byte[] body = new JSONObject().put("p_secret", secret).put("p_token", token).toString().getBytes(StandardCharsets.UTF_8);
                try (OutputStream o = h.getOutputStream()) { o.write(body); }
                if (h.getResponseCode() / 100 == 2) p.edit().putString("fcm_sent", secret.substring(0, 12) + token).apply();
            } catch (Exception ignored) {
                // Bir sonraki açılışta tekrar denenir.
            } finally {
                if (h != null) h.disconnect();
            }
        });
    }
}

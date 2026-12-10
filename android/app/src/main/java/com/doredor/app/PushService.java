package com.doredor.app;

import androidx.annotation.NonNull;

import com.google.firebase.messaging.FirebaseMessagingService;
import com.google.firebase.messaging.RemoteMessage;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.Map;

/** Firebase'den gelen anlık bildirimi telefon bildirimi olarak gösterir. */
public class PushService extends FirebaseMessagingService {

    @Override
    public void onNewToken(@NonNull String token) {
        Push.saveToken(getApplicationContext(), token);
    }

    @Override
    public void onMessageReceived(@NonNull RemoteMessage msg) {
        // Uygulama ekrandayken site bildirimi kendisi gösterir; çift bildirim olmasın.
        if (NotifWorker.foreground) { MainActivity.notifyNow(); return; }
        // Çıkış yapıldıysa gösterme.
        if (NotifWorker.prefs(this).getString("device", "").isEmpty()) return;
        Map<String, String> d = msg.getData();
        if (d.isEmpty()) return;
        try {
            JSONObject n = new JSONObject();
            for (Map.Entry<String, String> e : d.entrySet()) n.put(e.getKey(), e.getValue());
            n.put("id", Long.parseLong(d.containsKey("id") ? d.get("id") : "0"));
            NotifWorker.show(getApplicationContext(), new JSONArray().put(n));
        } catch (Exception ignored) {
        }
    }
}

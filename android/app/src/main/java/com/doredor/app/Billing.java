package com.doredor.app;

import androidx.annotation.NonNull;

import com.android.billingclient.api.AcknowledgePurchaseParams;
import com.android.billingclient.api.BillingClient;
import com.android.billingclient.api.BillingClientStateListener;
import com.android.billingclient.api.BillingFlowParams;
import com.android.billingclient.api.BillingResult;
import com.android.billingclient.api.ConsumeParams;
import com.android.billingclient.api.PendingPurchasesParams;
import com.android.billingclient.api.ProductDetails;
import com.android.billingclient.api.Purchase;
import com.android.billingclient.api.PurchasesUpdatedListener;
import com.android.billingclient.api.QueryProductDetailsParams;
import com.android.billingclient.api.QueryPurchasesParams;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Google Play Faturalandırma. Jeton paketleri, premium ve oda paketleri Play Console'da
 * "tek seferlik ürün" olarak tanımlanır; ürün kimlikleri sitedeki katalogla aynıdır (c100, premium, room6 …).
 *
 * Akış: site {@link #buy} çağırır → Play satın alma penceresi → satın alma bilgisi siteye verilir
 * (window.drPlayPurchase) → site bunu sunucuya (play-billing fonksiyonu) doğrulatır; sunucu Google'a sorar,
 * jetonu/paketi yükler ve ürünü tüketir → site {@link #finish} ile buradaki kaydı da kapatır.
 * Doğrulanmadan kalan satın almalar uygulama her açıldığında yeniden siteye bildirilir; böylece bağlantı
 * kopsa da ödeme kaybolmaz. Google, 3 gün içinde onaylanmayan satın almaları iade eder.
 */
final class Billing implements PurchasesUpdatedListener {

    static final List<String> PRODUCTS = java.util.Arrays.asList(
            "c100", "c250", "c600", "c1500", "premium", "room6", "room10");

    private final MainActivity a;
    private final BillingClient client;
    private final Map<String, ProductDetails> details = new HashMap<>();
    private boolean ready;

    Billing(MainActivity activity) {
        a = activity;
        client = BillingClient.newBuilder(a)
                .setListener(this)
                .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
                .enableAutoServiceReconnection()
                .build();
        connect();
    }

    private void connect() {
        client.startConnection(new BillingClientStateListener() {
            @Override
            public void onBillingSetupFinished(@NonNull BillingResult r) {
                ready = r.getResponseCode() == BillingClient.BillingResponseCode.OK;
                if (ready) { loadDetails(); restore(); }
                notifyState();
            }

            @Override
            public void onBillingServiceDisconnected() {
                ready = false;
                notifyState();
            }
        });
    }

    boolean ready() { return ready; }

    private void notifyState() {
        a.runOnUiThread(() -> a.js("window.drPlayState&&drPlayState(" + (ready ? "true" : "false") + ")"));
    }

    private void loadDetails() {
        List<QueryProductDetailsParams.Product> list = new ArrayList<>();
        for (String id : PRODUCTS)
            list.add(QueryProductDetailsParams.Product.newBuilder()
                    .setProductId(id).setProductType(BillingClient.ProductType.INAPP).build());
        client.queryProductDetailsAsync(QueryProductDetailsParams.newBuilder().setProductList(list).build(),
                (r, result) -> {
                    if (r.getResponseCode() != BillingClient.BillingResponseCode.OK || result == null) return;
                    synchronized (details) {
                        for (ProductDetails d : result.getProductDetailsList()) details.put(d.getProductId(), d);
                    }
                    a.runOnUiThread(() -> a.js("window.drPlayPrices&&drPlayPrices(" + JSONObject.quote(prices()) + ")"));
                });
    }

    /** {"c100":"₺49,99", …} — Play'in gösterdiği yerel fiyatlar. */
    String prices() {
        JSONObject o = new JSONObject();
        synchronized (details) {
            for (ProductDetails d : details.values()) {
                ProductDetails.OneTimePurchaseOfferDetails off = d.getOneTimePurchaseOfferDetails();
                try { if (off != null) o.put(d.getProductId(), off.getFormattedPrice()); } catch (Exception ignored) { }
            }
        }
        return o.toString();
    }

    /** Satın alma penceresini açar. accountId: kullanıcının Doredor kimliği (sunucu eşleştirmesi için). */
    String buy(String productId, String accountId) {
        if (!ready) return "unavailable";
        ProductDetails d;
        synchronized (details) { d = details.get(productId); }
        if (d == null) { loadDetails(); return "unknown_product"; }
        BillingFlowParams.Builder p = BillingFlowParams.newBuilder()
                .setProductDetailsParamsList(Collections.singletonList(
                        BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(d).build()));
        if (accountId != null && !accountId.isEmpty()) p.setObfuscatedAccountId(accountId);
        BillingResult r = client.launchBillingFlow(a, p.build());
        return r.getResponseCode() == BillingClient.BillingResponseCode.OK ? "ok" : "error_" + r.getResponseCode();
    }

    @Override
    public void onPurchasesUpdated(@NonNull BillingResult r, List<Purchase> purchases) {
        int c = r.getResponseCode();
        if (c == BillingClient.BillingResponseCode.OK && purchases != null) {
            for (Purchase p : purchases) report(p);
        } else if (c == BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED) {
            restore(); // önceki satın alma doğrulanmadan kalmış: önce onu tamamla
        } else {
            String why = c == BillingClient.BillingResponseCode.USER_CANCELED ? "cancel" : "error_" + c;
            a.runOnUiThread(() -> a.js("window.drPlayPurchase&&drPlayPurchase(" + JSONObject.quote("{\"status\":\"" + why + "\"}") + ")"));
        }
    }

    /** Tamamlanmamış satın almaları yeniden bildirir (uygulama açılışında ve site istediğinde). */
    void restore() {
        if (!ready) return;
        client.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(BillingClient.ProductType.INAPP).build(),
                (r, list) -> { if (r.getResponseCode() == BillingClient.BillingResponseCode.OK && list != null) for (Purchase p : list) report(p); });
    }

    private void report(Purchase p) {
        try {
            JSONObject o = new JSONObject();
            o.put("status", p.getPurchaseState() == Purchase.PurchaseState.PURCHASED ? "purchased"
                    : p.getPurchaseState() == Purchase.PurchaseState.PENDING ? "pending" : "unknown");
            o.put("token", p.getPurchaseToken());
            o.put("order", p.getOrderId() == null ? "" : p.getOrderId());
            o.put("products", new JSONArray(p.getProducts()));
            String s = o.toString();
            a.runOnUiThread(() -> a.js("window.drPlayPurchase&&drPlayPurchase(" + JSONObject.quote(s) + ")"));
        } catch (Exception ignored) { }
    }

    /** Sunucu yükledikten sonra çağrılır: ürün tüketilir, aynı paket yeniden alınabilir. */
    void finish(String token) {
        if (!ready || token == null || token.isEmpty()) return;
        client.consumeAsync(ConsumeParams.newBuilder().setPurchaseToken(token).build(), (r, t) -> {
            if (r.getResponseCode() != BillingClient.BillingResponseCode.OK
                    && r.getResponseCode() != BillingClient.BillingResponseCode.ITEM_NOT_OWNED) {
                // Tüketilemezse en azından onayla ki Google iade etmesin.
                client.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(token).build(), x -> { });
            }
        });
    }

    void close() { try { client.endConnection(); } catch (Exception ignored) { } }
}

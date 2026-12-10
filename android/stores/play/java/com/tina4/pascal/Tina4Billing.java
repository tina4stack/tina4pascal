package com.tina4.pascal;

import android.app.Activity;

import com.android.billingclient.api.AcknowledgePurchaseParams;
import com.android.billingclient.api.BillingClient;
import com.android.billingclient.api.BillingClientStateListener;
import com.android.billingclient.api.BillingFlowParams;
import com.android.billingclient.api.BillingResult;
import com.android.billingclient.api.PendingPurchasesParams;
import com.android.billingclient.api.ProductDetails;
import com.android.billingclient.api.Purchase;
import com.android.billingclient.api.QueryProductDetailsParams;
import com.android.billingclient.api.QueryPurchasesParams;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Google Play in-app purchases for the Tina4Purchases contract (ADR-0017).
 *
 * Only compiled into an APK/AAB whose tina4.json sells products and targets
 * Play — the build adds this file and the pinned Billing closure together
 * (ADR-0018). The Amazon bridge (android/stores/amazon) has the same class
 * name and methods, so the native adapter is shared. Native code reaches it through Tina4PurchasesAndroid (JNI static
 * calls); results go back through the three native methods below, always on
 * the main thread (Billing delivers its listeners there).
 *
 * Wire numbers match the Pascal enums' ordinals:
 *   event  : products=0 purchase=1 restore=2 revoke=3
 *   status : success=0 unavailable=5 cancelled=6 failed=7 pending=8
 */
public final class Tina4Billing {
    private static final int EV_PRODUCTS = 0, EV_PURCHASE = 1, EV_RESTORE = 2;
    private static final int ST_SUCCESS = 0, ST_UNAVAILABLE = 5, ST_CANCELLED = 6,
        ST_FAILED = 7, ST_PENDING = 8;

    private static BillingClient client;
    private static boolean ready;
    private static final List<Runnable> waiting = new ArrayList<>();
    private static final Map<String, ProductDetails> products = new HashMap<>();
    private static String[] wanted = new String[0];
    private static boolean restoring;
    private static String buying = "";    // id of the flow in progress (cancel/fail carry it)

    private Tina4Billing() {}

    // a purchase on its way (0 = none): a second tap must not open a second
    // dialog. Cleared by any purchase result; 60 s safety in case none comes.
    private static long buyingSince = 0;

    private static boolean startBuying() {
        long now = android.os.SystemClock.elapsedRealtime();
        if (buyingSince != 0 && now - buyingSince < 60_000) return false;
        buyingSince = now;
        return true;
    }

    static native void nativeProduct(String id, String title, String price);
    static native void nativeResult(int event, int status, String id, String error);
    static native void nativeOwned(String ids);   // one product id per line

    private static void result(int event, int status, String id, String error) {
        if (event == EV_PURCHASE) buyingSince = 0;
        nativeResult(event, status, id == null ? "" : id, error == null ? "" : error);
        redraw();
    }

    private static void redraw() {
        Tina4View v = MainActivity.currentView();
        if (v != null) v.postInvalidate();
    }

    private static void onMain(Runnable r) {
        Activity a = MainActivity.current();
        if (a != null) a.runOnUiThread(r);
    }

    /** Run once the Play connection is up (connecting on first use). */
    private static void whenReady(Runnable r) {
        if (client != null && ready) { r.run(); return; }
        waiting.add(r);
        if (client != null) return;
        Activity a = MainActivity.current();
        if (a == null) { waiting.clear(); return; }
        client = BillingClient.newBuilder(a.getApplicationContext())
            .setListener(Tina4Billing::onPurchasesUpdated)
            .enablePendingPurchases(PendingPurchasesParams.newBuilder()
                .enableOneTimeProducts().build())
            .enableAutoServiceReconnection()
            .build();
        client.startConnection(new BillingClientStateListener() {
            @Override public void onBillingSetupFinished(BillingResult r) {
                if (r.getResponseCode() == BillingClient.BillingResponseCode.OK) {
                    ready = true;
                    List<Runnable> run = new ArrayList<>(waiting);
                    waiting.clear();
                    for (Runnable w : run) w.run();
                } else {
                    waiting.clear();
                    client = null;
                    result(EV_PRODUCTS, ST_UNAVAILABLE, "",
                        "Google Play billing unavailable: " + r.getDebugMessage());
                }
            }
            @Override public void onBillingServiceDisconnected() {
                ready = false;   // enableAutoServiceReconnection reconnects on the next call
            }
        });
    }

    // ---- called from native (any thread) ----------------------------------

    /** Load product details for these ids (newline-separated) and send the
     *  owned list. */
    public static void start(final String ids) {
        onMain(() -> {
            wanted = ids.isEmpty() ? new String[0] : ids.split("\n");
            whenReady(Tina4Billing::queryProducts);
        });
    }

    public static void buy(final String id) {
        onMain(() -> { if (startBuying()) whenReady(() -> launch(id)); });
    }

    /** Play has no restore dialog: owned purchases are simply queried again. */
    public static void restore() {
        onMain(() -> whenReady(() -> { restoring = true; syncOwned(); }));
    }

    // ---- store work (main thread) ------------------------------------------

    private static void queryProducts() {
        List<QueryProductDetailsParams.Product> list = new ArrayList<>();
        for (String id : wanted) {
            list.add(QueryProductDetailsParams.Product.newBuilder()
                .setProductId(id).setProductType(BillingClient.ProductType.INAPP).build());
        }
        if (list.isEmpty()) { syncOwned(); return; }
        client.queryProductDetailsAsync(
            QueryProductDetailsParams.newBuilder().setProductList(list).build(),
            (r, res) -> onMain(() -> {
                List<ProductDetails> found = res == null ? null : res.getProductDetailsList();
                if (r.getResponseCode() != BillingClient.BillingResponseCode.OK
                        || found == null || found.isEmpty()) {
                    result(EV_PRODUCTS, ST_UNAVAILABLE, "",
                        "no products found in Google Play: " + r.getDebugMessage());
                } else {
                    for (ProductDetails d : found) {
                        products.put(d.getProductId(), d);
                        ProductDetails.OneTimePurchaseOfferDetails o =
                            d.getOneTimePurchaseOfferDetails();
                        nativeProduct(d.getProductId(), d.getName(),
                            o == null ? "" : o.getFormattedPrice());
                    }
                    redraw();
                }
                syncOwned();
            }));
    }

    private static void launch(String id) {
        if (!products.containsKey(id)) {
            // The launch-time query failed (offline, or not published yet): ask
            // Play once more for this product instead of failing until restart.
            List<QueryProductDetailsParams.Product> one = new ArrayList<>();
            one.add(QueryProductDetailsParams.Product.newBuilder()
                .setProductId(id).setProductType(BillingClient.ProductType.INAPP).build());
            client.queryProductDetailsAsync(
                QueryProductDetailsParams.newBuilder().setProductList(one).build(),
                (r, res) -> onMain(() -> {
                    List<ProductDetails> found = res == null ? null : res.getProductDetailsList();
                    if (r.getResponseCode() == BillingClient.BillingResponseCode.OK
                            && found != null && !found.isEmpty()) {
                        ProductDetails d = found.get(0);
                        products.put(d.getProductId(), d);
                        ProductDetails.OneTimePurchaseOfferDetails o = d.getOneTimePurchaseOfferDetails();
                        nativeProduct(d.getProductId(), d.getName(), o == null ? "" : o.getFormattedPrice());
                    }
                    launchLoaded(id);
                }));
            return;
        }
        launchLoaded(id);
    }

    private static void launchLoaded(String id) {
        ProductDetails d = products.get(id);
        Activity a = MainActivity.current();
        if (d == null || a == null) {
            result(EV_PURCHASE, ST_UNAVAILABLE, id, "product not loaded from Google Play");
            return;
        }
        buying = id;
        List<BillingFlowParams.ProductDetailsParams> p = new ArrayList<>();
        p.add(BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(d).build());
        BillingResult r = client.launchBillingFlow(a,
            BillingFlowParams.newBuilder().setProductDetailsParamsList(p).build());
        if (r.getResponseCode() == BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED) {
            result(EV_PURCHASE, ST_SUCCESS, id, "");
        } else if (r.getResponseCode() != BillingClient.BillingResponseCode.OK) {
            result(EV_PURCHASE, ST_FAILED, id, r.getDebugMessage());
        }
        // OK: the outcome arrives in onPurchasesUpdated
    }

    private static void onPurchasesUpdated(BillingResult r, List<Purchase> list) {
        onMain(() -> {
            int code = r.getResponseCode();
            if (code == BillingClient.BillingResponseCode.OK && list != null) {
                for (Purchase p : list) handle(p, EV_PURCHASE);
            } else if (code == BillingClient.BillingResponseCode.USER_CANCELED) {
                result(EV_PURCHASE, ST_CANCELLED, buying, "");
            } else if (code == BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED) {
                syncOwned();
            } else {
                result(EV_PURCHASE, ST_FAILED, buying, r.getDebugMessage());
            }
        });
    }

    /** A purchase is only granted once Play says PURCHASED; it must also be
     *  acknowledged within three days or Play refunds it. */
    private static void handle(final Purchase p, int event) {
        if (p.getPurchaseState() == Purchase.PurchaseState.PENDING) {
            for (String id : p.getProducts()) result(event, ST_PENDING, id, "");
            return;
        }
        if (p.getPurchaseState() != Purchase.PurchaseState.PURCHASED) return;
        for (String id : p.getProducts()) result(event, ST_SUCCESS, id, "");
        if (!p.isAcknowledged()) {
            client.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder()
                .setPurchaseToken(p.getPurchaseToken()).build(), ack -> {});
        }
    }

    /** Send the complete owned list (refunded purchases drop out of it). */
    private static void syncOwned() {
        client.queryPurchasesAsync(QueryPurchasesParams.newBuilder()
                .setProductType(BillingClient.ProductType.INAPP).build(),
            (r, list) -> onMain(() -> {
                boolean restore = restoring;
                restoring = false;
                if (r.getResponseCode() != BillingClient.BillingResponseCode.OK) {
                    if (restore) result(EV_RESTORE, ST_FAILED, "", r.getDebugMessage());
                    return;
                }
                StringBuilder owned = new StringBuilder();
                for (Purchase p : list) {
                    if (p.getPurchaseState() != Purchase.PurchaseState.PURCHASED) continue;
                    for (String id : p.getProducts()) owned.append(id).append('\n');
                    if (!p.isAcknowledged()) handle(p, EV_PURCHASE);
                }
                nativeOwned(owned.toString());
                redraw();
                if (restore) {
                    if (owned.length() == 0) result(EV_RESTORE, ST_SUCCESS, "", "");
                    else for (String id : owned.toString().split("\n"))
                        result(EV_RESTORE, ST_SUCCESS, id, "");
                }
            }));
    }
}

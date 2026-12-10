package com.tina4.pascal;

import android.app.Activity;

import com.amazon.device.iap.PurchasingListener;
import com.amazon.device.iap.PurchasingService;
import com.amazon.device.iap.model.FulfillmentResult;
import com.amazon.device.iap.model.Product;
import com.amazon.device.iap.model.ProductDataResponse;
import com.amazon.device.iap.model.PurchaseResponse;
import com.amazon.device.iap.model.PurchaseUpdatesResponse;
import com.amazon.device.iap.model.Receipt;
import com.amazon.device.iap.model.UserDataResponse;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;

/**
 * Amazon Appstore in-app purchases (Fire tablets) for the Tina4Purchases
 * contract (ADR-0017). Same class name and native methods as the Play bridge
 * in android/stores/play, so the native adapter (Tina4PurchasesAndroid) is
 * shared; the build compiles exactly one of them (ADR-0018).
 *
 * Appstore SDK IAP v3: PurchasingService with one PurchasingListener. Results
 * arrive on the main thread. Every receipt the app is given must be answered
 * with notifyFulfillment, or the Appstore offers it again.
 *
 * Wire numbers match the Pascal enums' ordinals:
 *   event  : products=0 purchase=1 restore=2 revoke=3
 *   status : success=0 unavailable=5 cancelled=6 failed=7 pending=8
 */
public final class Tina4Billing {
    private static final int EV_PRODUCTS = 0, EV_PURCHASE = 1, EV_RESTORE = 2;
    private static final int ST_SUCCESS = 0, ST_UNAVAILABLE = 5, ST_CANCELLED = 6,
        ST_FAILED = 7, ST_PENDING = 8;

    private static boolean registered;
    private static boolean restoring;
    private static boolean syncing;
    private static final Set<String> wanted = new HashSet<>();
    private static final Set<String> owned = new LinkedHashSet<>();   // accumulates across hasMore pages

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

    private static boolean ensureRegistered() {
        if (registered) return true;
        Activity a = MainActivity.current();
        if (a == null) return false;
        PurchasingService.enablePendingPurchases();   // Ask-to-buy style deferred receipts
        PurchasingService.registerListener(a.getApplicationContext(), LISTENER);
        registered = true;
        return true;
    }

    // ---- called from native (any thread) ----------------------------------

    /** Load product data for these ids (newline-separated), then sync owned. */
    public static void start(final String ids) {
        onMain(() -> {
            if (!ensureRegistered()) return;
            wanted.clear();
            for (String id : ids.split("\n")) if (!id.isEmpty()) wanted.add(id);
            if (wanted.isEmpty()) syncOwned();
            else PurchasingService.getProductData(new HashSet<>(wanted));
        });
    }

    public static void buy(final String id) {
        onMain(() -> {
            if (!startBuying()) return;
            if (!ensureRegistered()) {
                result(EV_PURCHASE, ST_UNAVAILABLE, id, "Amazon Appstore not ready");
                return;
            }
            PurchasingService.purchase(id);
        });
    }

    /** The Appstore keeps entitlements per Amazon account: query them again. */
    public static void restore() {
        onMain(() -> {
            if (!ensureRegistered()) return;
            restoring = true;
            syncOwned();
        });
    }

    // ---- store work (main thread) ------------------------------------------

    private static void syncOwned() {
        if (syncing) return;
        syncing = true;
        owned.clear();
        PurchasingService.getPurchaseUpdates(true);   // true: the full history, not a delta
    }

    /** Granted only when the receipt is neither cancelled (refunded) nor deferred. */
    private static boolean grants(Receipt r) {
        return r != null && !r.isCanceled() && !r.isDeferred();
    }

    private static final PurchasingListener LISTENER = new PurchasingListener() {
        @Override public void onUserDataResponse(UserDataResponse r) {}

        @Override public void onProductDataResponse(final ProductDataResponse r) {
            onMain(() -> {
                if (r.getRequestStatus() != ProductDataResponse.RequestStatus.SUCCESSFUL
                        || r.getProductData() == null || r.getProductData().isEmpty()) {
                    result(EV_PRODUCTS, ST_UNAVAILABLE, "",
                        "no products found in the Amazon Appstore (" + r.getRequestStatus() + ")");
                } else {
                    for (Product p : r.getProductData().values()) {
                        nativeProduct(p.getSku(), p.getTitle(),
                            p.getPrice() == null ? "" : p.getPrice());
                    }
                    redraw();
                }
                syncOwned();
            });
        }

        @Override public void onPurchaseResponse(final PurchaseResponse r) {
            onMain(() -> {
                Receipt rc = r.getReceipt();
                String id = rc != null ? rc.getSku() : "";
                switch (r.getRequestStatus()) {
                    case SUCCESSFUL:
                        if (rc != null && rc.isDeferred()) {
                            result(EV_PURCHASE, ST_PENDING, id, "");
                        } else if (grants(rc)) {
                            result(EV_PURCHASE, ST_SUCCESS, id, "");
                            PurchasingService.notifyFulfillment(rc.getReceiptId(),
                                FulfillmentResult.FULFILLED);
                        }
                        break;
                    case PENDING:
                        result(EV_PURCHASE, ST_PENDING, id, "");
                        break;
                    case ALREADY_PURCHASED:
                        buyingSince = 0;
                        syncOwned();   // the owned list carries the id
                        break;
                    case INVALID_SKU:
                    case NOT_SUPPORTED:
                        result(EV_PURCHASE, ST_UNAVAILABLE, id, r.getRequestStatus().toString());
                        break;
                    default:
                        // FAILED is also what the Appstore reports when the user
                        // closes the purchase dialog; it shows its own error UI.
                        result(EV_PURCHASE, ST_CANCELLED, id, "");
                }
            });
        }

        @Override public void onPurchaseUpdatesResponse(final PurchaseUpdatesResponse r) {
            onMain(() -> {
                if (r.getRequestStatus() != PurchaseUpdatesResponse.RequestStatus.SUCCESSFUL) {
                    syncing = false;
                    if (restoring) {
                        restoring = false;
                        result(EV_RESTORE, ST_FAILED, "", r.getRequestStatus().toString());
                    }
                    return;
                }
                List<Receipt> list = r.getReceipts() == null ? new ArrayList<>() : r.getReceipts();
                for (Receipt rc : list) {
                    if (grants(rc)) {
                        owned.add(rc.getSku());
                        PurchasingService.notifyFulfillment(rc.getReceiptId(),
                            FulfillmentResult.FULFILLED);
                    }
                }
                if (r.hasMore()) {
                    PurchasingService.getPurchaseUpdates(false);   // next page
                    return;
                }
                syncing = false;
                StringBuilder ids = new StringBuilder();
                for (String id : owned) ids.append(id).append('\n');
                nativeOwned(ids.toString());
                redraw();
                if (restoring) {
                    restoring = false;
                    if (owned.isEmpty()) result(EV_RESTORE, ST_SUCCESS, "", "");
                    else for (String id : owned) result(EV_RESTORE, ST_SUCCESS, id, "");
                }
            });
        }
    };
}

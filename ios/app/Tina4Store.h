// C callbacks into the Pascal engine for App Store purchases
// (implemented in src/Tina4PurchasesIOS.pas, called from Tina4Store.swift).
// Used as the Swift bridging header of the device app; the Simulator app's
// header (ios/sim/App/tina4iossim.h) includes it too.
#ifndef TINA4_STORE_H
#define TINA4_STORE_H

#include <stdint.h>

void tina4_purchase_product(const char *id, const char *title, const char *price);
void tina4_purchase_result(int32_t event, int32_t status, const char *id, const char *error);
void tina4_purchase_owned(const char *ids);

#endif

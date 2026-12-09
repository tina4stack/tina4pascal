program test_purchases;

{ Tina4Purchases: the shared contract (entitlement cache, status mapping,
  delivery from adapters) and the local-file adapter that desktop and
  headless builds ship with. Real files in a temp folder; no stand-ins. }

{$mode delphi}{$H+}

uses SysUtils, Tina4Capabilities, Tina4Services, Tina4Purchases,
  Tina4PurchasesLocal;

var
  Passed, Failed, Calls: Integer;
  SeenEvent: TTina4PurchaseEvent;
  SeenStatus: TTina4CapabilityStatus;
  SeenId, SeenError, Dir: string;

procedure Check(Cond: Boolean; const Name: string);
begin
  if Cond then Inc(Passed)
  else begin Inc(Failed); Writeln('FAIL: ', Name); end;
end;

procedure Seen(Event: TTina4PurchaseEvent; Status: TTina4CapabilityStatus;
  const ProductId, Error: string);
begin
  Inc(Calls);
  SeenEvent := Event; SeenStatus := Status; SeenId := ProductId; SeenError := Error;
end;

procedure FreshDir;
begin
  Dir := IncludeTrailingPathDelimiter(GetTempDir(False)) +
    'tina4-purchases-' + IntToStr(Random(1000000));
  ForceDirectories(Dir);
  StoreInit(Dir);
  StoreClear;
end;

begin
  Randomize;
  Passed := 0; Failed := 0; Calls := 0;
  FreshDir;

  { ---- contract with no adapter installed ---- }
  Check(Tina4PurchasesStart(['unlock_all']) = tcsUnsupported, 'start without adapter is unsupported');
  Check(Tina4PurchaseProduct('unlock_all') = tcsUnsupported, 'buy without adapter is unsupported');
  Check(Tina4RestorePurchases = tcsUnsupported, 'restore without adapter is unsupported');
  Check(not Tina4Owns('unlock_all'), 'nothing owned at first');

  { delivery with no callback set must not crash, and still updates the cache }
  Tina4PurchaseDeliver(tpePurchase, tcsSuccess, 'not_sold', '');
  Check(not Tina4Owns('not_sold'), 'an unregistered product id is ignored');

  Tina4SetPurchaseCallback(@Seen);
  Tina4PurchasesRegister(['unlock_all']);
  Tina4PurchaseDeliver(tpePurchase, tcsCancelled, 'unlock_all', '');
  Check(not Tina4Owns('unlock_all'), 'cancel leaves the product not owned');
  Check((Calls = 1) and (SeenEvent = tpePurchase) and (SeenStatus = tcsCancelled), 'cancel reaches the callback');

  Tina4PurchaseDeliver(tpePurchase, tcsPending, 'unlock_all', '');
  Check(not Tina4Owns('unlock_all'), 'pending is not owned yet');
  Check(Tina4CapabilityStatusName(tcsPending) = 'pending', 'pending has a status name');

  Tina4PurchaseDeliver(tpePurchase, tcsSuccess, 'unlock_all', '');
  Check(Tina4Owns('unlock_all'), 'success makes it owned');
  Check(StoreGetDef('tina4.purchase.unlock_all', '') = '1', 'owned is written to the persistent store');

  { the cache survives a restart: reload the store from disk }
  StoreInit(Dir);
  Check(Tina4Owns('unlock_all'), 'owned survives a reload (works offline)');

  Tina4PurchaseDeliver(tpeRevoke, tcsSuccess, 'unlock_all', '');
  Check(not Tina4Owns('unlock_all'), 'revoke clears ownership');
  Check(not StoreHas('tina4.purchase.unlock_all'), 'revoke clears the persistent store');

  { the store's full owned list is authoritative: listed → owned, others cleared }
  Tina4PurchasesRegister(['unlock_all', 'tip_jar']);
  Tina4PurchaseDeliver(tpePurchase, tcsSuccess, 'tip_jar', '');
  Calls := 0;
  Tina4PurchaseDeliverOwned(['unlock_all']);
  Check((Calls = 1) and (SeenEvent = tpeOwned), 'an owned-list sync reaches the callback');
  Check(Tina4Owns('unlock_all'), 'owned list grants a listed product');
  Check(not Tina4Owns('tip_jar'), 'owned list clears a product the store no longer lists');

  Tina4PurchaseDeliverProduct('unlock_all', 'Unlock everything', 'R 89,99');
  Check(Tina4ProductPrice('unlock_all') = 'R 89,99', 'price from the store');
  Check(Tina4ProductTitle('unlock_all') = 'Unlock everything', 'title from the store');
  Check(Tina4ProductPrice('nope') = '', 'unknown product has no price');

  Check(Tina4PurchaseProduct('') = tcsInvalidArgument, 'empty product id is refused');

  { ---- local-file adapter ---- }
  FreshDir;
  Tina4PurchasesRegister([]);
  InstallLocalPurchases;
  Calls := 0;
  Check(Tina4PurchasesStart(['unlock_all']) = tcsSuccess, 'local start succeeds');
  Check(Tina4ProductTitle('unlock_all') <> '', 'local start reports the product');
  Check(not Tina4Owns('unlock_all'), 'local: not owned before buying');
  Check(Tina4PurchaseProduct('other') = tcsInvalidArgument, 'local: an unregistered id is refused');

  Check(Tina4PurchaseProduct('unlock_all') = tcsSuccess, 'local buy succeeds');
  Check(Tina4Owns('unlock_all'), 'local buy makes it owned');
  Check((SeenEvent = tpePurchase) and (SeenStatus = tcsSuccess) and (SeenId = 'unlock_all'), 'local buy reaches the callback');
  Check(FileExists(IncludeTrailingPathDelimiter(Dir) + 'tina4purchases.local'), 'local ledger file written');

  { lose the cache (reinstall), then restore from the ledger }
  StoreClear;
  Check(not Tina4Owns('unlock_all'), 'cache cleared');
  Check(Tina4RestorePurchases = tcsSuccess, 'local restore succeeds');
  Check(Tina4Owns('unlock_all'), 'restore brings ownership back from the ledger');
  Check(SeenEvent = tpeRestore, 'restore reaches the callback');

  { start re-syncs: a refund in the ledger shows up on the next launch }
  LocalPurchasesRevoke('unlock_all');
  Check(not Tina4Owns('unlock_all'), 'local revoke clears ownership now');
  Tina4PurchaseDeliver(tpePurchase, tcsSuccess, 'unlock_all', '');   // stale cache
  Check(Tina4PurchasesStart(['unlock_all']) = tcsSuccess, 'local start again');
  Check(not Tina4Owns('unlock_all'), 'start re-syncs from the ledger (refund seen)');

  { memory-only store (headless runs): the ledger lives in memory, so a buy
    survives the start/restore re-sync instead of being wiped }
  StoreInit('');
  StoreClear;
  Check(LocalPurchasesLedgerPath = '', 'memory-only store has no ledger file');
  Check(Tina4PurchasesStart(['unlock_all']) = tcsSuccess, 'memory: start');
  Check(Tina4PurchaseProduct('unlock_all') = tcsSuccess, 'memory: buy');
  Check(Tina4PurchasesStart(['unlock_all']) = tcsSuccess, 'memory: start again');
  Check(Tina4Owns('unlock_all'), 'memory: buy survives the re-sync');
  Check(Tina4RestorePurchases = tcsSuccess, 'memory: restore');
  Check(Tina4Owns('unlock_all'), 'memory: owned after restore');

  // A store's answer arrives later, off any input event (StoreKit on the Mac).
  // Each delivery raises a one-shot repaint flag the desktop shell's timer takes.
  Tina4PurchaseTakeRepaint;                       // clear whatever came before
  Check(not Tina4PurchaseTakeRepaint, 'repaint flag is clear after taking it');
  Tina4PurchaseDeliver(tpeProducts, tcsSuccess, 'unlock_all', '');
  Check(Tina4PurchaseTakeRepaint, 'a delivered result asks for a repaint');
  Check(not Tina4PurchaseTakeRepaint, 'the repaint flag is taken once');
  Tina4PurchaseDeliverProduct('unlock_all', 'Unlock', '$1.99');
  Check(Tina4PurchaseTakeRepaint, 'delivered product details ask for a repaint');
  Tina4PurchaseDeliverOwned(['unlock_all']);
  Check(Tina4PurchaseTakeRepaint, 'a delivered owned list asks for a repaint');

  Writeln(Passed, ' assertions passed, ', Failed, ' failed.');
  if Failed = 0 then begin Writeln('ALL TESTS PASS'); Halt(0); end
  else Halt(1);
end.

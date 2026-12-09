unit Tina4Purchases;

{ Cross-platform in-app purchases for one-off (non-consumable) products, such
  as an "unlock everything" purchase.

  The shared unit owns the entitlement cache and the callback; a store adapter
  (App Store, Google Play, Amazon, or the local-file adapter for desktop and
  headless builds) owns the native store. Adapters report back through the
  Tina4PurchaseDeliver* procedures, from the UI thread.

  Ownership is cached in the persistent store (Tina4Services StoreSet) under
  'tina4.purchase.<id>', so an app opens unlocked without a network. Every
  Tina4PurchasesStart asks the store again; the store's answer replaces the
  cache, so refunds and revokes are seen on the next launch. }

{$mode delphi}{$H+}

interface

uses SysUtils, Tina4Capabilities;

type
  TTina4PurchaseEvent = (
    tpeProducts,   // product details loaded (title/price)
    tpePurchase,   // a buy finished (success, cancelled, pending, failed)
    tpeRestore,    // restore finished
    tpeRevoke,     // the store took a purchase back (refund, revoke)
    tpeOwned       // the store's owned list was synced (start, restore); check Tina4Owns
  );

  TTina4PurchaseProc = procedure(Event: TTina4PurchaseEvent;
    Status: TTina4CapabilityStatus; const ProductId, Error: string);

  { What a store adapter implements. Each returns tcsStarted when the result
    will arrive later through Tina4PurchaseDeliver*, or a final status. }
  TTina4PurchaseStartProc = function(const Ids: TArray<string>): TTina4CapabilityStatus;
  TTina4PurchaseBuyProc = function(const Id: string): TTina4CapabilityStatus;
  TTina4PurchaseRestoreProc = function: TTina4CapabilityStatus;

procedure Tina4SetPurchaseAdapter(Start: TTina4PurchaseStartProc;
  Buy: TTina4PurchaseBuyProc; Restore: TTina4PurchaseRestoreProc);
function Tina4HasPurchaseAdapter: Boolean;
procedure Tina4SetPurchaseCallback(P: TTina4PurchaseProc);

{ The product ids this app sells. Tina4PurchasesStart registers them too. }
procedure Tina4PurchasesRegister(const Ids: array of string);
function Tina4PurchaseIds: TArray<string>;
function Tina4IsProduct(const Id: string): Boolean;

{ App-facing calls. }
function Tina4PurchasesStart(const Ids: array of string): TTina4CapabilityStatus;
function Tina4PurchaseProduct(const Id: string): TTina4CapabilityStatus;
function Tina4RestorePurchases: TTina4CapabilityStatus;
function Tina4Owns(const Id: string): Boolean;
function Tina4ProductPrice(const Id: string): string;
function Tina4ProductTitle(const Id: string): string;

{ Adapter-facing: report results. }
procedure Tina4PurchaseDeliver(Event: TTina4PurchaseEvent;
  Status: TTina4CapabilityStatus; const Id, Error: string);
procedure Tina4PurchaseDeliverProduct(const Id, Title, Price: string);
{ The store's complete list of owned products: listed ids become owned, every
  other registered id is cleared. }
procedure Tina4PurchaseDeliverOwned(const OwnedIds: array of string);
{ True once after any purchase news reached the app (then False until the
  next). A store answers later, off any input event; a desktop shell's timer
  takes this and repaints, the way the iOS view repaints on Tina4Redraw. }
function Tina4PurchaseTakeRepaint: Boolean;

implementation

uses Tina4Services;

type
  TProductInfo = record
    Id, Title, Price: string;
  end;

var
  GStart: TTina4PurchaseStartProc = nil;
  GBuy: TTina4PurchaseBuyProc = nil;
  GRestore: TTina4PurchaseRestoreProc = nil;
  GCallback: TTina4PurchaseProc = nil;
  GProducts: array of TProductInfo;
  GRepaint: Boolean = False;

const
  KeyPrefix = 'tina4.purchase.';

procedure Tina4SetPurchaseAdapter(Start: TTina4PurchaseStartProc;
  Buy: TTina4PurchaseBuyProc; Restore: TTina4PurchaseRestoreProc);
begin
  GStart := Start; GBuy := Buy; GRestore := Restore;
end;

function Tina4HasPurchaseAdapter: Boolean;
begin
  Result := Assigned(GStart) and Assigned(GBuy) and Assigned(GRestore);
end;

procedure Tina4SetPurchaseCallback(P: TTina4PurchaseProc);
begin
  GCallback := P;
end;

function IndexOfProduct(const Id: string): Integer;
var I: Integer;
begin
  for I := 0 to High(GProducts) do
    if GProducts[I].Id = Id then Exit(I);
  Result := -1;
end;

procedure Tina4PurchasesRegister(const Ids: array of string);
var I: Integer;
begin
  SetLength(GProducts, 0);
  for I := 0 to High(Ids) do
    if (Ids[I] <> '') and (IndexOfProduct(Ids[I]) < 0) then
    begin
      SetLength(GProducts, Length(GProducts) + 1);
      GProducts[High(GProducts)].Id := Ids[I];
    end;
end;

function Tina4PurchaseIds: TArray<string>;
var I: Integer;
begin
  SetLength(Result, Length(GProducts));
  for I := 0 to High(GProducts) do Result[I] := GProducts[I].Id;
end;

function Tina4IsProduct(const Id: string): Boolean;
begin
  Result := IndexOfProduct(Id) >= 0;
end;

function Tina4PurchasesStart(const Ids: array of string): TTina4CapabilityStatus;
begin
  Tina4PurchasesRegister(Ids);
  if not Tina4HasPurchaseAdapter then Exit(tcsUnsupported);
  if Length(GProducts) = 0 then Exit(tcsInvalidArgument);
  Result := GStart(Tina4PurchaseIds);
end;

function Tina4PurchaseProduct(const Id: string): TTina4CapabilityStatus;
begin
  if Id = '' then Exit(tcsInvalidArgument);
  if not Tina4HasPurchaseAdapter then Exit(tcsUnsupported);
  if not Tina4IsProduct(Id) then Exit(tcsInvalidArgument);
  Result := GBuy(Id);
end;

function Tina4RestorePurchases: TTina4CapabilityStatus;
begin
  if not Tina4HasPurchaseAdapter then Exit(tcsUnsupported);
  Result := GRestore();
end;

function Tina4Owns(const Id: string): Boolean;
begin
  Result := (Id <> '') and (StoreGetDef(KeyPrefix + Id, '') = '1');
end;

function Tina4ProductPrice(const Id: string): string;
var I: Integer;
begin
  I := IndexOfProduct(Id);
  if I < 0 then Result := '' else Result := GProducts[I].Price;
end;

function Tina4ProductTitle(const Id: string): string;
var I: Integer;
begin
  I := IndexOfProduct(Id);
  if I < 0 then Result := '' else Result := GProducts[I].Title;
end;

procedure SetOwned(const Id: string; Owned: Boolean);
begin
  if Owned then
  begin
    if not Tina4Owns(Id) then StoreSet(KeyPrefix + Id, '1');
  end
  else if StoreHas(KeyPrefix + Id) then
    StoreDelete(KeyPrefix + Id);
end;

procedure Notify(Event: TTina4PurchaseEvent; Status: TTina4CapabilityStatus;
  const Id, Error: string);
begin
  GRepaint := True;
  if Assigned(GCallback) then GCallback(Event, Status, Id, Error);
end;

function Tina4PurchaseTakeRepaint: Boolean;
begin
  Result := GRepaint;
  GRepaint := False;
end;

procedure Tina4PurchaseDeliver(Event: TTina4PurchaseEvent;
  Status: TTina4CapabilityStatus; const Id, Error: string);
begin
  // an id this app does not sell never changes ownership (a restore with no
  // id is fine: it only reports)
  if (Id <> '') and not Tina4IsProduct(Id) then Exit;
  if Id <> '' then
    case Event of
      tpePurchase, tpeRestore:
        if Status = tcsSuccess then SetOwned(Id, True);
      tpeRevoke:
        SetOwned(Id, False);
    end;
  Notify(Event, Status, Id, Error);
end;

procedure Tina4PurchaseDeliverProduct(const Id, Title, Price: string);
var I: Integer;
begin
  I := IndexOfProduct(Id);
  if I < 0 then Exit;
  GProducts[I].Title := Title;
  GProducts[I].Price := Price;
  Notify(tpeProducts, tcsSuccess, Id, '');
end;

procedure Tina4PurchaseDeliverOwned(const OwnedIds: array of string);
var I, J: Integer; Found: Boolean;
begin
  for I := 0 to High(GProducts) do
  begin
    Found := False;
    for J := 0 to High(OwnedIds) do
      if OwnedIds[J] = GProducts[I].Id then begin Found := True; Break; end;
    SetOwned(GProducts[I].Id, Found);
  end;
  // a refund seen at start arrives this way, so the app must hear about it
  Notify(tpeOwned, tcsSuccess, '', '');
end;

end.

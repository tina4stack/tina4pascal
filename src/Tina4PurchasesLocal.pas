unit Tina4PurchasesLocal;

{ The local-file purchase adapter for desktop and headless builds. It plays
  the store's part with a ledger file (tina4purchases.local, one owned product
  id per line) next to the app's persistent store, so the full app flow (buy,
  restart, restore after a reinstall, refund) runs without a real store.

  Buying is instant and always succeeds; there is no payment. Ship it only on
  platforms with no store (desktop), or for development. }

{$mode delphi}{$H+}

interface

procedure InstallLocalPurchases;
{ Take a product back, as a store refund would. }
procedure LocalPurchasesRevoke(const Id: string);
function LocalPurchasesLedgerPath: string;

implementation

uses SysUtils, Classes, Tina4Capabilities, Tina4Services, Tina4Purchases;

function LocalPurchasesLedgerPath: string;
begin
  if StorePath = '' then Result := ''
  else Result := IncludeTrailingPathDelimiter(ExtractFileDir(StorePath)) +
    'tina4purchases.local';
end;

var
  { the ledger while the store is memory-only (headless runs): lives as long
    as the process, like the store itself }
  GMemLedger: string = '';

function LoadLedger: TStringList;
var P: string;
begin
  Result := TStringList.Create;
  P := LocalPurchasesLedgerPath;
  if P = '' then Result.Text := GMemLedger
  else if FileExists(P) then Result.LoadFromFile(P);
end;

procedure SaveLedger(L: TStringList);
var P: string;
begin
  P := LocalPurchasesLedgerPath;
  if P = '' then GMemLedger := L.Text else L.SaveToFile(P);
end;

procedure SyncOwned;
var L: TStringList; Owned: TArray<string>; I: Integer;
begin
  L := LoadLedger;
  try
    SetLength(Owned, L.Count);
    for I := 0 to L.Count - 1 do Owned[I] := Trim(L[I]);
    Tina4PurchaseDeliverOwned(Owned);
  finally
    L.Free;
  end;
end;

function LocalStart(const Ids: TArray<string>): TTina4CapabilityStatus;
var I: Integer;
begin
  for I := 0 to High(Ids) do
    Tina4PurchaseDeliverProduct(Ids[I], Ids[I], '');
  SyncOwned;
  Result := tcsSuccess;
end;

function LocalBuy(const Id: string): TTina4CapabilityStatus;
var L: TStringList;
begin
  L := LoadLedger;
  try
    if L.IndexOf(Id) < 0 then L.Add(Id);
    SaveLedger(L);
  finally
    L.Free;
  end;
  Tina4PurchaseDeliver(tpePurchase, tcsSuccess, Id, '');
  Result := tcsSuccess;
end;

function LocalRestore: TTina4CapabilityStatus;
var L: TStringList; I: Integer;
begin
  SyncOwned;
  L := LoadLedger;
  try
    for I := 0 to L.Count - 1 do
      Tina4PurchaseDeliver(tpeRestore, tcsSuccess, Trim(L[I]), '');
    if L.Count = 0 then Tina4PurchaseDeliver(tpeRestore, tcsSuccess, '', '');
  finally
    L.Free;
  end;
  Result := tcsSuccess;
end;

procedure LocalPurchasesRevoke(const Id: string);
var L: TStringList; I: Integer;
begin
  L := LoadLedger;
  try
    I := L.IndexOf(Id);
    if I >= 0 then begin L.Delete(I); SaveLedger(L); end;
  finally
    L.Free;
  end;
  Tina4PurchaseDeliver(tpeRevoke, tcsSuccess, Id, '');
end;

procedure InstallLocalPurchases;
begin
  Tina4SetPurchaseAdapter(@LocalStart, @LocalBuy, @LocalRestore);
end;

end.

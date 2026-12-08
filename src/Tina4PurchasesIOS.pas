unit Tina4PurchasesIOS;

{ App Store purchases on iOS and iPadOS (device and Simulator). The store work
  is StoreKit 2 in ios/app/Tina4Store.swift, which exports the three
  tina4_ios_purchase_* C functions and reports back through the
  tina4_purchase_* callbacks below, always on the main thread.

  Enum numbers on the wire match the Pascal enums' ordinals:
    event  : products=0 purchase=1 restore=2 revoke=3
    status : TTina4CapabilityStatus (success=0 … cancelled=6 failed=7 pending=8) }

{$mode delphi}{$H+}

interface

procedure InstallIOSPurchases;

implementation

uses ctypes, SysUtils, Classes, Tina4Capabilities, Tina4Purchases;

procedure tina4_ios_purchase_start(Ids: PAnsiChar); cdecl;
  external name 'tina4_ios_purchase_start';
procedure tina4_ios_purchase_buy(Id: PAnsiChar); cdecl;
  external name 'tina4_ios_purchase_buy';
procedure tina4_ios_purchase_restore; cdecl;
  external name 'tina4_ios_purchase_restore';

function Str(P: PAnsiChar): string;
begin
  if P = nil then Result := '' else Result := string(AnsiString(P));
end;

procedure tina4_purchase_product(Id, Title, Price: PAnsiChar); cdecl;
  public name '_tina4_purchase_product';
begin
  Tina4PurchaseDeliverProduct(Str(Id), Str(Title), Str(Price));
end;

procedure tina4_purchase_result(Event, Status: cint; Id, Error: PAnsiChar); cdecl;
  public name '_tina4_purchase_result';
begin
  if (Event < Ord(Low(TTina4PurchaseEvent))) or (Event > Ord(High(TTina4PurchaseEvent))) or
     (Status < Ord(Low(TTina4CapabilityStatus))) or (Status > Ord(High(TTina4CapabilityStatus))) then
    Exit;
  Tina4PurchaseDeliver(TTina4PurchaseEvent(Event), TTina4CapabilityStatus(Status),
    Str(Id), Str(Error));
end;

{ The store's full owned list, one product id per line. }
procedure tina4_purchase_owned(Ids: PAnsiChar); cdecl;
  public name '_tina4_purchase_owned';
var L: TStringList; A: TArray<string>; I: Integer;
begin
  L := TStringList.Create;
  try
    L.Text := Str(Ids);
    SetLength(A, L.Count);
    for I := 0 to L.Count - 1 do A[I] := Trim(L[I]);
    Tina4PurchaseDeliverOwned(A);
  finally
    L.Free;
  end;
end;

function IOSStart(const Ids: TArray<string>): TTina4CapabilityStatus;
var S: AnsiString; I: Integer;
begin
  S := '';
  for I := 0 to High(Ids) do
  begin
    if I > 0 then S := S + #10;
    S := S + AnsiString(Ids[I]);
  end;
  tina4_ios_purchase_start(PAnsiChar(S));
  Result := tcsStarted;
end;

function IOSBuy(const Id: string): TTina4CapabilityStatus;
var S: AnsiString;
begin
  S := AnsiString(Id);
  tina4_ios_purchase_buy(PAnsiChar(S));
  Result := tcsStarted;
end;

function IOSRestore: TTina4CapabilityStatus;
begin
  tina4_ios_purchase_restore;
  Result := tcsStarted;
end;

procedure InstallIOSPurchases;
begin
  Tina4SetPurchaseAdapter(@IOSStart, @IOSBuy, @IOSRestore);
end;

initialization
  InstallIOSPurchases;

end.

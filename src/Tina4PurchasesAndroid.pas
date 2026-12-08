unit Tina4PurchasesAndroid;

{ Store purchases on Android: Google Play, or the Amazon Appstore on Fire
  tablets. Each store has its own com.tina4.pascal.Tina4Billing class in
  android/stores/<store>/java (same name, same static methods start/buy/
  restore, same native callbacks), and a build compiles exactly one of them,
  so this adapter is shared. Native calls it through JNI static methods; it
  reports back through the Tina4Billing natives below (exported by the
  library file through app_exports.inc).

  Pay-for-what-you-use: the android build splices this unit into libtina4.so
  (via app_units.inc) ONLY when tina4.json sells products, together with the
  chosen store's bridge and pinned SDK (ADR-0018). An app that sells nothing
  carries none of it. Installs itself in initialization; the JavaVM comes from
  Tina4ShellAndroid (set by JNI_OnLoad).

  Wire numbers match the Pascal enums' ordinals (see Tina4PurchasesIOS). }

{$mode delphi}{$H+}

interface

uses jni;

procedure InstallAndroidPurchases;

{ JNI natives of Tina4Billing. They are exported by the library file
  (tina4jni.pas) through app_exports.inc, which the build fills when it
  splices this unit in. }
procedure Java_com_tina4_pascal_Tina4Billing_nativeProduct(Env: PJNIEnv; This: jobject;
  Id, Title, Price: jstring); cdecl;
procedure Java_com_tina4_pascal_Tina4Billing_nativeResult(Env: PJNIEnv; This: jobject;
  Event, Status: jint; Id, Error: jstring); cdecl;
procedure Java_com_tina4_pascal_Tina4Billing_nativeOwned(Env: PJNIEnv; This: jobject;
  Ids: jstring); cdecl;

implementation

uses SysUtils, Classes, Tina4Capabilities, Tina4Purchases, Tina4ShellAndroid;

{ Call a static Tina4Billing method taking one String (Arg <> #0) or none. }
function BillingCall(const Name: string; const Arg: string; HasArg: Boolean): Boolean;
var GVM: PJavaVM; Env: PJNIEnv; Cls: jclass; Mid: jmethodID; JS: jstring; A: array[0..0] of jvalue;
begin
  Result := False;
  GVM := Tina4AndroidVM;
  if GVM = nil then Exit;
  Env := nil;
  if GVM^^.GetEnv(GVM, @Env, JNI_VERSION_1_6) <> JNI_OK then
    if GVM^^.AttachCurrentThread(GVM, @Env, nil) <> JNI_OK then Exit;
  Cls := Env^.FindClass(Env, 'com/tina4/pascal/Tina4Billing');
  if Cls = nil then
  begin
    Env^.ExceptionClear(Env);    // NoClassDefFoundError: bridge missing from this APK
    Exit;
  end;
  if HasArg then
    Mid := Env^.GetStaticMethodID(Env, Cls, PAnsiChar(AnsiString(Name)), '(Ljava/lang/String;)V')
  else
    Mid := Env^.GetStaticMethodID(Env, Cls, PAnsiChar(AnsiString(Name)), '()V');
  if Mid = nil then
  begin
    Env^.ExceptionClear(Env);
    Env^.DeleteLocalRef(Env, Cls);
    Exit;
  end;
  if HasArg then
  begin
    JS := Env^.NewStringUTF(Env, PAnsiChar(AnsiString(Arg)));
    A[0].l := JS;
    Env^.CallStaticVoidMethodA(Env, Cls, Mid, @A[0]);
    Env^.DeleteLocalRef(Env, JS);
  end
  else
    Env^.CallStaticVoidMethodA(Env, Cls, Mid, nil);
  if Env^.ExceptionCheck(Env) <> 0 then Env^.ExceptionClear(Env)
  else Result := True;
  Env^.DeleteLocalRef(Env, Cls);
end;

function AndroidStart(const Ids: TArray<string>): TTina4CapabilityStatus;
var S: string; I: Integer;
begin
  S := '';
  for I := 0 to High(Ids) do
  begin
    if I > 0 then S := S + #10;
    S := S + Ids[I];
  end;
  if BillingCall('start', S, True) then Result := tcsStarted
  else Result := tcsUnavailable;
end;

function AndroidBuy(const Id: string): TTina4CapabilityStatus;
begin
  if BillingCall('buy', Id, True) then Result := tcsStarted
  else Result := tcsUnavailable;
end;

function AndroidRestore: TTina4CapabilityStatus;
begin
  if BillingCall('restore', '', False) then Result := tcsStarted
  else Result := tcsUnavailable;
end;

function JStr(Env: PJNIEnv; S: jstring): string;
var P: PAnsiChar;
begin
  Result := '';
  if S = nil then Exit;
  P := Env^.GetStringUTFChars(Env, S, nil);
  try Result := string(P);
  finally Env^.ReleaseStringUTFChars(Env, S, P); end;
end;

{ ---- Java Tina4Billing -> native (main thread) ---- }

procedure Java_com_tina4_pascal_Tina4Billing_nativeProduct(Env: PJNIEnv; This: jobject;
  Id, Title, Price: jstring); cdecl;
begin
  Tina4PurchaseDeliverProduct(JStr(Env, Id), JStr(Env, Title), JStr(Env, Price));
end;

procedure Java_com_tina4_pascal_Tina4Billing_nativeResult(Env: PJNIEnv; This: jobject;
  Event, Status: jint; Id, Error: jstring); cdecl;
begin
  if (Event < Ord(Low(TTina4PurchaseEvent))) or (Event > Ord(High(TTina4PurchaseEvent))) or
     (Status < Ord(Low(TTina4CapabilityStatus))) or (Status > Ord(High(TTina4CapabilityStatus))) then
    Exit;
  Tina4PurchaseDeliver(TTina4PurchaseEvent(Event), TTina4CapabilityStatus(Status),
    JStr(Env, Id), JStr(Env, Error));
end;

{ The store's full owned list, one product id per line. }
procedure Java_com_tina4_pascal_Tina4Billing_nativeOwned(Env: PJNIEnv; This: jobject;
  Ids: jstring); cdecl;
var L: TStringList; A: TArray<string>; I, N: Integer;
begin
  L := TStringList.Create;
  try
    L.Text := JStr(Env, Ids);
    SetLength(A, L.Count); N := 0;
    for I := 0 to L.Count - 1 do
      if Trim(L[I]) <> '' then begin A[N] := Trim(L[I]); Inc(N); end;
    SetLength(A, N);
    Tina4PurchaseDeliverOwned(A);
  finally
    L.Free;
  end;
end;

procedure InstallAndroidPurchases;
begin
  Tina4SetPurchaseAdapter(@AndroidStart, @AndroidBuy, @AndroidRestore);
end;

initialization
  InstallAndroidPurchases;

end.

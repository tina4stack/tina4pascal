unit Tina4ShellAndroid;

{ Android shell for the Tina4 native renderer.

  The core layout/paint code talks only to TTina4Canvas; here that contract is
  implemented on top of android.graphics.Canvas via JNI — the same idea as the
  Cocoa shell using AppKit. The Java side (Tina4View.onDraw) hands us a Canvas
  object per frame; we drive it with a single reused Paint plus a Path for
  polygon fills. Android does the text shaping and anti-aliasing, so glyphs and
  edges match a normal Android app.

  Coordinates are CSS pixels top-left (Android's native origin), colours are
  $AARRGGBB which is exactly android.graphics.Color's packed int. }

{$mode delphi}{$H+}

interface

uses
  Classes, jni, Tina4RenderBackend;

{ Write a line to Android logcat (tag "tina4"). Handy for the on-device
  debug loop; cheap enough to leave in. }
procedure AndroidLog(const Msg: string);

var
  { The process JavaVM, set by JNI_OnLoad (tina4jni.pas). Optional adapters
    spliced in only when an app needs them (Tina4PurchasesAndroid) read it
    lazily, so the shell needs no knowledge of them. }
  Tina4AndroidVM: PJavaVM = nil;

type
  TAndroidCanvas = class(TTina4Canvas)
  private
    FEnv: PJNIEnv;
    FCanvas: jobject;          // android.graphics.Canvas for the current frame
    FPaint: jobject;           // reused Paint (global ref)
    // cached classes (global refs)
    clsCanvas, clsPaint, clsPath: jclass;
    // Paint.Style + Path.FillType enum values (global refs)
    styleFill, styleStroke, fillWinding, fillEvenOdd, strokeRoundJoin, strokeRoundCap: jobject;
    // Canvas methods
    mDrawRect, mDrawLine, mDrawText, mDrawPath, mDrawRoundRect,
    mSave, mRestore, mClipRect, mScale: jmethodID;
    // Paint methods
    mPaintInit, mSetColor, mSetStyle, mSetStrokeWidth, mSetAntiAlias,
    mSetStrokeJoin, mSetStrokeCap,
    mSetTextSize, mMeasureText, mAscent, mDescent, mSetFakeBold,
    mSetSkewX, mSetUnderline, mSetStrike, mSetFillType: jmethodID;
    // Typeface / font-family
    clsTypeface: jclass;
    mSetTypeface, mTypefaceFromFile: jmethodID;
    tfSerif, tfMono, tfSans: jobject;        // static generic typefaces (global refs)
    // bundled fonts (assets/fonts/*.ttf, extracted under FAssetBase): a shipped
    // DejaVu generic backs the CSS generic. nil = not shipped. See docs/BUNDLED-FONTS.md.
    tfBundledSans, tfBundledSerif, tfBundledMono: jobject;
    FBundledScanned: Boolean;
    FRegFonts: TStringList;                  // @font-face: family(lower) → Typeface global ref
    // text paint-config cache — skip redundant JNI setX calls between runs that
    // share a font (the common case), and reuse ascent/descent instead of re-querying
    FCfgValid: Boolean;
    FLastTf: jobject; FLastSize, FLastSkew, FLastAscent, FLastDescent: Single;
    FLastBold, FLastUnder, FLastStrike: Boolean;
    // Path methods
    mPathInit, mMoveTo, mLineTo, mClose: jmethodID;
    // image decode/draw
    clsBmpFactory, clsBitmap, clsRectF: jclass;
    mDecodeFile: jmethodID;                 // BitmapFactory.decodeFile (static)
    mBmpWidth, mBmpHeight: jmethodID;       // Bitmap.getWidth/getHeight
    mRectFInit, mDrawBitmap: jmethodID;
    clsImageLoader: jclass;                 // com.tina4.pascal.ImageLoader
    mImgCached: jmethodID;                  // ImageLoader.cached(url) → local path/""
    FImgSrcs: TStringList;                   // src → index into FImgs
    FImgs: array of record Bmp: jobject; W, H: Single; end;
    FAssetBase: string;                      // dir a relative <img src> resolves against
    // raw $AARRGGBB blit (Tina4RasterCanvas → one drawBitmap): lazy-init + reused
    clsBitmapConfig: jclass;
    cfgARGB8888: jobject;                   // Bitmap.Config.ARGB_8888 (global ref)
    mCreateBitmap: jmethodID;               // static Bitmap.createBitmap(int,int,Config)
    mSetPixels, mBmpRecycle: jmethodID;
    FRgbaBmp: jobject;                       // cached Bitmap sized FRgbaW×FRgbaH (global)
    FRgbaArr: jintArray;                     // cached int[] (global ref)
    FRgbaW, FRgbaH: Integer;
    // native soft shadow via BlurMaskFilter (hardware-accelerated blur) — avoids the
    // software gaussian + per-card RGBA upload that dominated scroll paint time
    clsBlur: jclass;
    mBlurInit, mSetMaskFilter: jmethodID;
    blurNormal: jobject;                     // BlurMaskFilter.Blur.NORMAL (global)
    FBlurPaint, FBlurObj: jobject;           // dedicated shadow Paint + current filter
    FBlurR: Single;                          // radius of FBlurObj (reused across cards)
    FBlurReady: Integer;                     // 0 unknown · 1 ok · -1 unavailable
    // native linear/radial gradient shaders (hardware) — replaces the per-scanline
    // FillRect fill that made a full-width gradient (e.g. the header) thousands of
    // JNI calls per frame
    clsLinGrad, clsRadGrad: jclass;
    mLinGradInit, mRadGradInit, mSetShader: jmethodID;
    tileClamp: jobject;                      // Shader.TileMode.CLAMP (global)
    FGradPaint: jobject;                     // dedicated gradient Paint
    FGradReady: Integer;                     // 0 unknown · 1 ok · -1 unavailable
    procedure EnsureImageMethods;
    procedure EnsureRGBA;
    procedure EnsureBlur;
    procedure EnsureGrad;
    function JIntArr(const V: array of Cardinal): jintArray;
    function JFloatArr(const V: array of Single): jfloatArray;
    function MID(cls: jclass; const name, sig: string): jmethodID;
    function EnumVal(const clsName, field, sig: string): jobject;
    function JStr(const S: string): jstring;
    function JResultStr(S: jobject): string;
    procedure EnsureBundledFonts;
    function TypefaceFor(const Family: string): jobject;
    procedure ConfigurePaintText(FontSize: Single; Styles: TTina4FontStyles;
      Color: TTina4Color);
  public
    constructor Create(Env: PJNIEnv);
    procedure BeginFrame(Env: PJNIEnv; Canvas: jobject);
    procedure SetAssetBase(const Dir: string);   // where filesDir/assets was extracted
    function ReadLocalFile(const Src: string; out Text: string): Boolean; override;
    procedure FillRect(X, Y, W, H: Single; Color: TTina4Color); override;
    procedure StrokeRect(X, Y, W, H, Thickness: Single; Color: TTina4Color); override;
    procedure FillRoundRect(X, Y, W, H, Radius: Single; Color: TTina4Color); override;
    procedure FillSoftShadow(X, Y, W, H, Radius, Blur: Single; Color: TTina4Color); override;
    procedure FillLinearGradient(X, Y, W, H, Radius, AngleDeg: Single;
      const Colors: array of TTina4Color; const Positions: array of Single); override;
    procedure FillRadialGradient(X, Y, W, H, Radius: Single;
      const Colors: array of TTina4Color; const Positions: array of Single); override;
    procedure StrokeRoundRect(X, Y, W, H, Radius, Thickness: Single; Color: TTina4Color); override;
    procedure DrawLine(X1, Y1, X2, Y2, Thickness: Single; Color: TTina4Color); override;
    procedure StrokePolyline(const Pts: TTina4PointArray; Width: Single;
      Color: TTina4Color; Closed: Boolean); override;
    procedure FillPolygon(const Contours: array of TTina4PointArray;
      Color: TTina4Color; EvenOdd: Boolean = False); override;
    procedure DrawText(X, Y: Single; const Text: string; FontSize: Single;
      Styles: TTina4FontStyles; Color: TTina4Color); override;
    function MeasureText(const Text: string; FontSize: Single;
      Styles: TTina4FontStyles): TTina4TextMetrics; override;
    procedure SetClip(X, Y, W, H: Single); override;
    procedure ClearClip; override;
    procedure SaveState; override;
    procedure RestoreState; override;
    procedure Scale(SX, SY: Single); override;
    function SupportsRGBA: Boolean; override;
    procedure DrawRGBA(Buf: Pointer; BW, BH: Integer; DX, DY, DW, DH: Single); override;
    function LoadImage(const Src: string): Integer; override;
    function ImageSize(Handle: Integer; out W, H: Single): Boolean; override;
    procedure DrawImage(Handle: Integer; X, Y, W, H: Single); override;
    function RegisterFont(const Family, Src: string): Boolean; override;
    destructor Destroy; override;
  end;

  { Minimal shell: the Java View owns the window/run loop, so most of the
    contract is a no-op here. It exists so app code can hold event callbacks
    and a measuring canvas, exactly like the Cocoa shell. }
  TAndroidShell = class(TTina4Shell)
  private
    FCanvas: TAndroidCanvas;
  public
    constructor Create(ACanvas: TAndroidCanvas);
    procedure Initialize(Width, Height: Integer; const Title: string); override;
    procedure Invalidate; override;
    procedure Run; override;
    procedure Quit; override;
    function GetMeasuringCanvas: TTina4Canvas; override;
  end;

implementation

uses SysUtils;

function __android_log_write(prio: Integer; tag, text: PAnsiChar): Integer;
  cdecl; external 'log';

procedure AndroidLog(const Msg: string);
begin
  __android_log_write(4 { INFO }, 'tina4', PAnsiChar(Msg));
end;

const
  // android.graphics.Paint.Style.FILL / STROKE ordinals aren't used; we fetch
  // the enum objects by name. Style constants for setStyle are enum objects.
  PAINT_STYLE_SIG = 'Landroid/graphics/Paint$Style;';
  PATH_FILLTYPE_SIG = 'Landroid/graphics/Path$FillType;';

{ ---- JNI helpers ------------------------------------------------------- }

function TAndroidCanvas.MID(cls: jclass; const name, sig: string): jmethodID;
begin
  Result := FEnv^.GetMethodID(FEnv, cls, PAnsiChar(name), PAnsiChar(sig));
end;

function TAndroidCanvas.EnumVal(const clsName, field, sig: string): jobject;
var c: jclass; fid: jfieldID; o: jobject;
begin
  c := FEnv^.FindClass(FEnv, PAnsiChar(clsName));
  fid := FEnv^.GetStaticFieldID(FEnv, c, PAnsiChar(field), PAnsiChar(sig));
  o := FEnv^.GetStaticObjectField(FEnv, c, fid);
  Result := FEnv^.NewGlobalRef(FEnv, o);
end;

function TAndroidCanvas.JStr(const S: string): jstring;
begin
  Result := FEnv^.NewStringUTF(FEnv, PAnsiChar(S));
end;

{ Read a Java String (jstring) into a Pascal string. }
function TAndroidCanvas.JResultStr(S: jobject): string;
var p: PAnsiChar;
begin
  Result := '';
  if S = nil then Exit;
  p := FEnv^.GetStringUTFChars(FEnv, S, nil);
  try Result := string(p);
  finally FEnv^.ReleaseStringUTFChars(FEnv, S, p); end;
end;

constructor TAndroidCanvas.Create(Env: PJNIEnv);
var
  lc: jclass;
  paintObj: jobject;
  a: array[0..0] of jvalue;
begin
  inherited Create;
  FEnv := Env;
  // classes (as global refs so they survive across frames)
  lc := FEnv^.FindClass(FEnv, 'android/graphics/Canvas');
  clsCanvas := FEnv^.NewGlobalRef(FEnv, lc);
  lc := FEnv^.FindClass(FEnv, 'android/graphics/Paint');
  clsPaint := FEnv^.NewGlobalRef(FEnv, lc);
  lc := FEnv^.FindClass(FEnv, 'android/graphics/Path');
  clsPath := FEnv^.NewGlobalRef(FEnv, lc);

  // Canvas methods
  mDrawRect := MID(clsCanvas, 'drawRect', '(FFFFLandroid/graphics/Paint;)V');
  mDrawLine := MID(clsCanvas, 'drawLine', '(FFFFLandroid/graphics/Paint;)V');
  mDrawText := MID(clsCanvas, 'drawText', '(Ljava/lang/String;FFLandroid/graphics/Paint;)V');
  mDrawPath := MID(clsCanvas, 'drawPath', '(Landroid/graphics/Path;Landroid/graphics/Paint;)V');
  mDrawRoundRect := MID(clsCanvas, 'drawRoundRect', '(FFFFFFLandroid/graphics/Paint;)V');
  mSave := MID(clsCanvas, 'save', '()I');
  mRestore := MID(clsCanvas, 'restore', '()V');
  mClipRect := MID(clsCanvas, 'clipRect', '(FFFF)Z');
  mScale := MID(clsCanvas, 'scale', '(FF)V');

  // Paint
  mPaintInit := MID(clsPaint, '<init>', '()V');
  mSetColor := MID(clsPaint, 'setColor', '(I)V');
  mSetStyle := MID(clsPaint, 'setStyle', '(' + PAINT_STYLE_SIG + ')V');
  mSetStrokeWidth := MID(clsPaint, 'setStrokeWidth', '(F)V');
  mSetStrokeJoin := MID(clsPaint, 'setStrokeJoin', '(Landroid/graphics/Paint$Join;)V');
  mSetStrokeCap := MID(clsPaint, 'setStrokeCap', '(Landroid/graphics/Paint$Cap;)V');
  mSetAntiAlias := MID(clsPaint, 'setAntiAlias', '(Z)V');
  mSetTextSize := MID(clsPaint, 'setTextSize', '(F)V');
  mMeasureText := MID(clsPaint, 'measureText', '(Ljava/lang/String;)F');
  mAscent := MID(clsPaint, 'ascent', '()F');
  mDescent := MID(clsPaint, 'descent', '()F');
  mSetFakeBold := MID(clsPaint, 'setFakeBoldText', '(Z)V');
  mSetSkewX := MID(clsPaint, 'setTextSkewX', '(F)V');
  mSetUnderline := MID(clsPaint, 'setUnderlineText', '(Z)V');
  mSetStrike := MID(clsPaint, 'setStrikeThruText', '(Z)V');
  mSetFillType := MID(clsPath, 'setFillType', '(' + PATH_FILLTYPE_SIG + ')V');

  // Typeface — for font-family (generic families + @font-face registered fonts)
  lc := FEnv^.FindClass(FEnv, 'android/graphics/Typeface');
  clsTypeface := FEnv^.NewGlobalRef(FEnv, lc);
  mSetTypeface := MID(clsPaint, 'setTypeface',
    '(Landroid/graphics/Typeface;)Landroid/graphics/Typeface;');
  mTypefaceFromFile := FEnv^.GetStaticMethodID(FEnv, clsTypeface, 'createFromFile',
    '(Ljava/lang/String;)Landroid/graphics/Typeface;');
  tfSerif := FEnv^.NewGlobalRef(FEnv, FEnv^.GetStaticObjectField(FEnv, clsTypeface,
    FEnv^.GetStaticFieldID(FEnv, clsTypeface, 'SERIF', 'Landroid/graphics/Typeface;')));
  tfMono := FEnv^.NewGlobalRef(FEnv, FEnv^.GetStaticObjectField(FEnv, clsTypeface,
    FEnv^.GetStaticFieldID(FEnv, clsTypeface, 'MONOSPACE', 'Landroid/graphics/Typeface;')));
  tfSans := FEnv^.NewGlobalRef(FEnv, FEnv^.GetStaticObjectField(FEnv, clsTypeface,
    FEnv^.GetStaticFieldID(FEnv, clsTypeface, 'SANS_SERIF', 'Landroid/graphics/Typeface;')));
  FRegFonts := TStringList.Create;
  FRegFonts.CaseSensitive := False;
  FRegFonts.Sorted := True;   // enables Find()
  FCfgValid := False;         // text paint-config cache starts cold

  // Path
  mPathInit := MID(clsPath, '<init>', '()V');
  mMoveTo := MID(clsPath, 'moveTo', '(FF)V');
  mLineTo := MID(clsPath, 'lineTo', '(FF)V');
  mClose := MID(clsPath, 'close', '()V');

  // enum values
  styleFill := EnumVal('android/graphics/Paint$Style', 'FILL', PAINT_STYLE_SIG);
  styleStroke := EnumVal('android/graphics/Paint$Style', 'STROKE', PAINT_STYLE_SIG);
  strokeRoundJoin := EnumVal('android/graphics/Paint$Join', 'ROUND', 'Landroid/graphics/Paint$Join;');
  strokeRoundCap := EnumVal('android/graphics/Paint$Cap', 'ROUND', 'Landroid/graphics/Paint$Cap;');
  fillWinding := EnumVal('android/graphics/Path$FillType', 'WINDING', PATH_FILLTYPE_SIG);
  fillEvenOdd := EnumVal('android/graphics/Path$FillType', 'EVEN_ODD', PATH_FILLTYPE_SIG);

  // a single reused, anti-aliased Paint
  paintObj := FEnv^.NewObject(FEnv, clsPaint, mPaintInit);
  FPaint := FEnv^.NewGlobalRef(FEnv, paintObj);
  a[0].z := 1;
  FEnv^.CallVoidMethodA(FEnv, FPaint, mSetAntiAlias, @a[0]);
end;

procedure TAndroidCanvas.BeginFrame(Env: PJNIEnv; Canvas: jobject);
begin
  FEnv := Env;
  FCanvas := Canvas;
end;

procedure TAndroidCanvas.SetAssetBase(const Dir: string);
begin
  FAssetBase := Dir;
end;

{ Resolve a local <include src>/.lang path the same way a relative <img src> is:
  absolute → as-is, else against the extracted APK asset base. }
function TAndroidCanvas.ReadLocalFile(const Src: string; out Text: string): Boolean;
var path: string;
begin
  if (Length(Src) > 0) and (Src[1] = '/') then
    path := Src
  else if FAssetBase <> '' then
    path := FAssetBase + '/' + Src
  else
    path := Src;
  Result := inherited ReadLocalFile(path, Text);
end;

{ ---- paint config ------------------------------------------------------ }

{ Resolve the CSS font-family stack to an android.graphics.Typeface (or nil for
  the default). Registered @font-face faces win; then serif/monospace/sans-serif
  generics; a named face falls through to the default. }
{ Load each bundled assets/fonts/*.ttf (extracted under FAssetBase) as a Typeface
  and record which DejaVu generic it is, so TypefaceFor can back the CSS generics
  with them. Mirrors EnsureBundledWinFonts / EnsureBundledCocoaFonts. }
procedure TAndroidCanvas.EnsureBundledFonts;
var
  dir, full, ln: string; sr: TSearchRec; a: array[0..0] of jvalue;
  s, tf, gtf: jobject;
begin
  if FBundledScanned then Exit;
  if (FAssetBase = '') or (clsTypeface = nil) then Exit;   // retry once assets are extracted
  FBundledScanned := True;
  // FAssetBase is filesDir; MainActivity extracts APK assets to filesDir/assets/,
  // so bundled fonts land at <base>/assets/fonts (relative <img src> resolves the
  // same way). Also accept a bare <base>/fonts for a flat layout.
  dir := FAssetBase + '/assets/fonts';
  if not DirectoryExists(dir) then dir := FAssetBase + '/fonts';
  if not DirectoryExists(dir) then Exit;
  if FindFirst(IncludeTrailingPathDelimiter(dir) + '*.ttf', faAnyFile, sr) <> 0 then Exit;
  try
    repeat
      full := IncludeTrailingPathDelimiter(dir) + sr.Name;
      s := JStr(full); a[0].l := s;
      tf := FEnv^.CallStaticObjectMethodA(FEnv, clsTypeface, mTypefaceFromFile, @a[0]);
      FEnv^.DeleteLocalRef(FEnv, s);
      if tf = nil then Continue;
      gtf := FEnv^.NewGlobalRef(FEnv, tf);
      FEnv^.DeleteLocalRef(FEnv, tf);
      ln := LowerCase(sr.Name);
      if Pos('dejavusansmono', ln) = 1 then tfBundledMono := gtf
      else if Pos('dejavusans', ln) = 1 then tfBundledSans := gtf
      else if Pos('dejavuserif', ln) = 1 then tfBundledSerif := gtf
      else FEnv^.DeleteGlobalRef(FEnv, gtf);   // not a mapped generic; drop it
    until FindNext(sr) <> 0;
  finally
    FindClose(sr);
  end;
end;

function TAndroidCanvas.TypefaceFor(const Family: string): jobject;
var cand: string; parts: TStringArray; k, idx: Integer;
begin
  Result := nil;
  EnsureBundledFonts;   // register any bundled assets/fonts/*.ttf (once assets exist)
  if Trim(Family) = '' then Exit;
  parts := Family.Split([',']);
  for k := 0 to High(parts) do
  begin
    cand := Trim(parts[k]).DeQuotedString('"').DeQuotedString('''');
    cand := Trim(cand);
    if cand = '' then Continue;
    if (FRegFonts <> nil) and FRegFonts.Find(cand, idx) then
      Exit(FRegFonts.Objects[idx]);                       // @font-face registered
    // a shipped DejaVu backs the CSS generic, else the platform generic typeface
    if SameText(cand, 'serif') then
    begin if tfBundledSerif <> nil then Exit(tfBundledSerif) else Exit(tfSerif); end
    else if SameText(cand, 'monospace') then
    begin if tfBundledMono <> nil then Exit(tfBundledMono) else Exit(tfMono); end
    else if SameText(cand, 'sans-serif') or SameText(cand, 'system-ui')
         or SameText(cand, '-apple-system') then
    begin if tfBundledSans <> nil then Exit(tfBundledSans) else Exit(tfSans); end;
    // a named face we don't have registered — keep looking down the stack
  end;
end;

procedure TAndroidCanvas.ConfigurePaintText(FontSize: Single;
  Styles: TTina4FontStyles; Color: TTina4Color);
var
  a: array[0..0] of jvalue; tf: jobject;
  bold, under, strike, needAsc: Boolean; skew: Single;
begin
  tf := TypefaceFor(FontFamily);
  bold := tfsBold in Styles;
  under := tfsUnderline in Styles;
  strike := tfsStrike in Styles;
  if tfsItalic in Styles then skew := -0.25 else skew := 0;
  // ascent/descent depend only on typeface+size+bold+skew — decide up front,
  // before the cache fields are updated below.
  needAsc := (not FCfgValid) or (tf <> FLastTf) or (FontSize <> FLastSize)
             or (bold <> FLastBold) or (skew <> FLastSkew);
  // typeface (nil => default). TypefaceFor returns stable global refs, so a
  // pointer compare is a valid "unchanged" test.
  if (not FCfgValid) or (tf <> FLastTf) then
  begin
    a[0].l := tf; FEnv^.CallObjectMethodA(FEnv, FPaint, mSetTypeface, @a[0]);
    FLastTf := tf;
  end;
  // colour + style are clobbered by FillRect/StrokeRect between runs, so always set
  a[0].i := jint(Color); FEnv^.CallVoidMethodA(FEnv, FPaint, mSetColor, @a[0]);
  a[0].l := styleFill;   FEnv^.CallVoidMethodA(FEnv, FPaint, mSetStyle, @a[0]);
  if (not FCfgValid) or (FontSize <> FLastSize) then
  begin a[0].f := FontSize; FEnv^.CallVoidMethodA(FEnv, FPaint, mSetTextSize, @a[0]); FLastSize := FontSize; end;
  if (not FCfgValid) or (bold <> FLastBold) then
  begin a[0].z := Ord(bold); FEnv^.CallVoidMethodA(FEnv, FPaint, mSetFakeBold, @a[0]); FLastBold := bold; end;
  if (not FCfgValid) or (skew <> FLastSkew) then
  begin a[0].f := skew; FEnv^.CallVoidMethodA(FEnv, FPaint, mSetSkewX, @a[0]); FLastSkew := skew; end;
  if (not FCfgValid) or (under <> FLastUnder) then
  begin a[0].z := Ord(under); FEnv^.CallVoidMethodA(FEnv, FPaint, mSetUnderline, @a[0]); FLastUnder := under; end;
  if (not FCfgValid) or (strike <> FLastStrike) then
  begin a[0].z := Ord(strike); FEnv^.CallVoidMethodA(FEnv, FPaint, mSetStrike, @a[0]); FLastStrike := strike; end;
  if needAsc then
  begin
    FLastAscent := FEnv^.CallFloatMethodA(FEnv, FPaint, mAscent, nil);
    FLastDescent := FEnv^.CallFloatMethodA(FEnv, FPaint, mDescent, nil);
  end;
  FCfgValid := True;
end;

{ ---- shapes ------------------------------------------------------------ }

procedure TAndroidCanvas.FillRect(X, Y, W, H: Single; Color: TTina4Color);
var a: array[0..4] of jvalue;
begin
  a[0].i := jint(Color); FEnv^.CallVoidMethodA(FEnv, FPaint, mSetColor, @a[0]);
  a[0].l := styleFill;   FEnv^.CallVoidMethodA(FEnv, FPaint, mSetStyle, @a[0]);
  a[0].f := X; a[1].f := Y; a[2].f := X + W; a[3].f := Y + H; a[4].l := FPaint;
  FEnv^.CallVoidMethodA(FEnv, FCanvas, mDrawRect, @a[0]);
end;

procedure TAndroidCanvas.StrokeRect(X, Y, W, H, Thickness: Single; Color: TTina4Color);
var a: array[0..4] of jvalue;
begin
  a[0].i := jint(Color);  FEnv^.CallVoidMethodA(FEnv, FPaint, mSetColor, @a[0]);
  a[0].l := styleStroke;  FEnv^.CallVoidMethodA(FEnv, FPaint, mSetStyle, @a[0]);
  a[0].f := Thickness;    FEnv^.CallVoidMethodA(FEnv, FPaint, mSetStrokeWidth, @a[0]);
  a[0].f := X + Thickness / 2; a[1].f := Y + Thickness / 2;
  a[2].f := X + W - Thickness / 2; a[3].f := Y + H - Thickness / 2; a[4].l := FPaint;
  FEnv^.CallVoidMethodA(FEnv, FCanvas, mDrawRect, @a[0]);
end;

procedure TAndroidCanvas.FillRoundRect(X, Y, W, H, Radius: Single; Color: TTina4Color);
var a: array[0..6] of jvalue;
begin
  a[0].i := jint(Color); FEnv^.CallVoidMethodA(FEnv, FPaint, mSetColor, @a[0]);
  a[0].l := styleFill;   FEnv^.CallVoidMethodA(FEnv, FPaint, mSetStyle, @a[0]);
  a[0].f := X; a[1].f := Y; a[2].f := X + W; a[3].f := Y + H;
  a[4].f := Radius; a[5].f := Radius; a[6].l := FPaint;
  FEnv^.CallVoidMethodA(FEnv, FCanvas, mDrawRoundRect, @a[0]);
end;

{ Lazily wire android.graphics.BlurMaskFilter (constructor + Blur.NORMAL) and a
  dedicated shadow Paint. Any missing piece leaves FBlurReady = -1 so FillSoftShadow
  falls back to the (cached) software path — never a crash on an odd device. }
procedure TAndroidCanvas.EnsureBlur;
var lc: jclass; fid: jfieldID; a: array[0..0] of jvalue; p: jobject;
begin
  if FBlurReady <> 0 then Exit;
  FBlurReady := -1;                                  // pessimistic until fully wired
  lc := FEnv^.FindClass(FEnv, 'android/graphics/BlurMaskFilter');
  if lc = nil then begin FEnv^.ExceptionClear(FEnv); Exit; end;
  clsBlur := FEnv^.NewGlobalRef(FEnv, lc);
  mBlurInit := FEnv^.GetMethodID(FEnv, clsBlur, '<init>',
    '(FLandroid/graphics/BlurMaskFilter$Blur;)V');
  lc := FEnv^.FindClass(FEnv, 'android/graphics/BlurMaskFilter$Blur');
  if lc = nil then begin FEnv^.ExceptionClear(FEnv); Exit; end;
  fid := FEnv^.GetStaticFieldID(FEnv, lc, 'NORMAL', 'Landroid/graphics/BlurMaskFilter$Blur;');
  if fid = nil then begin FEnv^.ExceptionClear(FEnv); Exit; end;
  blurNormal := FEnv^.NewGlobalRef(FEnv, FEnv^.GetStaticObjectField(FEnv, lc, fid));
  mSetMaskFilter := FEnv^.GetMethodID(FEnv, clsPaint, 'setMaskFilter',
    '(Landroid/graphics/MaskFilter;)Landroid/graphics/MaskFilter;');
  p := FEnv^.NewObject(FEnv, clsPaint, mPaintInit);
  if p = nil then begin FEnv^.ExceptionClear(FEnv); Exit; end;
  FBlurPaint := FEnv^.NewGlobalRef(FEnv, p);
  a[0].z := 1; FEnv^.CallVoidMethodA(FEnv, FBlurPaint, mSetAntiAlias, @a[0]);   // AA on
  if (mBlurInit <> nil) and (mSetMaskFilter <> nil) and (blurNormal <> nil) then
    FBlurReady := 1;
end;

{ Native soft drop shadow: draw the rounded rect through a Paint carrying a
  BlurMaskFilter, so Android's own (hardware) blur produces the softness. Replaces
  the base software gaussian + per-card pixel upload — the single biggest scroll cost. }
procedure TAndroidCanvas.FillSoftShadow(X, Y, W, H, Radius, Blur: Single; Color: TTina4Color);
var a: array[0..6] of jvalue; r: Single;
begin
  if Blur <= 0 then begin FillRoundRect(X, Y, W, H, Radius, Color); Exit; end;
  EnsureBlur;
  if FBlurReady <> 1 then begin inherited FillSoftShadow(X, Y, W, H, Radius, Blur, Color); Exit; end;
  r := Blur * 0.5; if r < 1 then r := 1;             // CSS blur ≈ 2× the mask radius
  // rebuild the BlurMaskFilter only when the radius changes (cards share one radius)
  if (FBlurObj = nil) or (Abs(r - FBlurR) > 0.01) then
  begin
    if FBlurObj <> nil then FEnv^.DeleteGlobalRef(FEnv, FBlurObj);
    a[0].f := r; a[1].l := blurNormal;
    FBlurObj := FEnv^.NewGlobalRef(FEnv, FEnv^.NewObjectA(FEnv, clsBlur, mBlurInit, @a[0]));
    FBlurR := r;
    a[0].l := FBlurObj; FEnv^.CallObjectMethodA(FEnv, FBlurPaint, mSetMaskFilter, @a[0]);
  end;
  a[0].i := jint(Color); FEnv^.CallVoidMethodA(FEnv, FBlurPaint, mSetColor, @a[0]);
  a[0].l := styleFill;   FEnv^.CallVoidMethodA(FEnv, FBlurPaint, mSetStyle, @a[0]);
  a[0].f := X; a[1].f := Y; a[2].f := X + W; a[3].f := Y + H;
  a[4].f := Radius; a[5].f := Radius; a[6].l := FBlurPaint;
  FEnv^.CallVoidMethodA(FEnv, FCanvas, mDrawRoundRect, @a[0]);
end;

{ Lazily wire LinearGradient/RadialGradient + Shader.TileMode.CLAMP + a dedicated
  gradient Paint. Any gap → FGradReady = -1 and the base per-scanline fill is used. }
procedure TAndroidCanvas.EnsureGrad;
var lc: jclass; fid: jfieldID; p: jobject; a: array[0..0] of jvalue;
begin
  if FGradReady <> 0 then Exit;
  FGradReady := -1;
  lc := FEnv^.FindClass(FEnv, 'android/graphics/LinearGradient');
  if lc = nil then begin FEnv^.ExceptionClear(FEnv); Exit; end;
  clsLinGrad := FEnv^.NewGlobalRef(FEnv, lc);
  mLinGradInit := FEnv^.GetMethodID(FEnv, clsLinGrad, '<init>',
    '(FFFF[I[FLandroid/graphics/Shader$TileMode;)V');
  lc := FEnv^.FindClass(FEnv, 'android/graphics/RadialGradient');
  if lc = nil then begin FEnv^.ExceptionClear(FEnv); Exit; end;
  clsRadGrad := FEnv^.NewGlobalRef(FEnv, lc);
  mRadGradInit := FEnv^.GetMethodID(FEnv, clsRadGrad, '<init>',
    '(FFF[I[FLandroid/graphics/Shader$TileMode;)V');
  lc := FEnv^.FindClass(FEnv, 'android/graphics/Shader$TileMode');
  if lc = nil then begin FEnv^.ExceptionClear(FEnv); Exit; end;
  fid := FEnv^.GetStaticFieldID(FEnv, lc, 'CLAMP', 'Landroid/graphics/Shader$TileMode;');
  if fid = nil then begin FEnv^.ExceptionClear(FEnv); Exit; end;
  tileClamp := FEnv^.NewGlobalRef(FEnv, FEnv^.GetStaticObjectField(FEnv, lc, fid));
  mSetShader := FEnv^.GetMethodID(FEnv, clsPaint, 'setShader',
    '(Landroid/graphics/Shader;)Landroid/graphics/Shader;');
  p := FEnv^.NewObject(FEnv, clsPaint, mPaintInit);
  if p = nil then begin FEnv^.ExceptionClear(FEnv); Exit; end;
  FGradPaint := FEnv^.NewGlobalRef(FEnv, p);
  a[0].z := 1; FEnv^.CallVoidMethodA(FEnv, FGradPaint, mSetAntiAlias, @a[0]);
  if (mLinGradInit <> nil) and (mRadGradInit <> nil) and (mSetShader <> nil)
     and (tileClamp <> nil) then FGradReady := 1;
end;

function TAndroidCanvas.JIntArr(const V: array of Cardinal): jintArray;
begin
  Result := FEnv^.NewIntArray(FEnv, Length(V));
  if Length(V) > 0 then FEnv^.SetIntArrayRegion(FEnv, Result, 0, Length(V), PJInt(@V[0]));
end;

function TAndroidCanvas.JFloatArr(const V: array of Single): jfloatArray;
begin
  Result := FEnv^.NewFloatArray(FEnv, Length(V));
  if Length(V) > 0 then FEnv^.SetFloatArrayRegion(FEnv, Result, 0, Length(V), PJFloat(@V[0]));
end;

{ Build the colour int[] and a sanitised (clamped, monotonic) position float[] a
  Shader constructor needs — shared by the linear and radial paths. }
procedure BuildGradArrays(const Colors: array of TTina4Color; const Positions: array of Single;
  var ci: array of Cardinal; var pos: array of Single);
var n, i: Integer;
begin
  n := Length(Colors);
  for i := 0 to n - 1 do
  begin
    ci[i] := Colors[i];
    if (i < Length(Positions)) and (Positions[i] >= 0) then pos[i] := Positions[i]
    else if n > 1 then pos[i] := i / (n - 1) else pos[i] := 0;
    if pos[i] < 0 then pos[i] := 0; if pos[i] > 1 then pos[i] := 1;
  end;
  for i := 1 to n - 1 do if pos[i] < pos[i - 1] then pos[i] := pos[i - 1];   // Shader wants ↑
end;

{ Native linear gradient: one drawRoundRect through a LinearGradient shader.
  Endpoints match the base SoftGradientFill (angle across the box centre). }
procedure TAndroidCanvas.FillLinearGradient(X, Y, W, H, Radius, AngleDeg: Single;
  const Colors: array of TTina4Color; const Positions: array of Single);
var
  n: Integer; ci: array of Cardinal; pos: array of Single;
  ang, dxu, dyu, gl, cx, cy, r: Single;
  jcol: jintArray; jpos: jfloatArray; shader: jobject; a: array[0..6] of jvalue;
begin
  n := Length(Colors);
  if n = 0 then Exit;
  if n = 1 then begin FillRoundRect(X, Y, W, H, Radius, Colors[0]); Exit; end;
  EnsureGrad;
  if FGradReady <> 1 then begin inherited FillLinearGradient(X, Y, W, H, Radius, AngleDeg, Colors, Positions); Exit; end;
  ang := AngleDeg * Pi / 180; dxu := Sin(ang); dyu := -Cos(ang);
  gl := Abs(W * Sin(ang)) + Abs(H * Cos(ang)); if gl <= 0 then gl := 1;
  cx := X + W / 2; cy := Y + H / 2;
  SetLength(ci, n); SetLength(pos, n);
  BuildGradArrays(Colors, Positions, ci, pos);
  jcol := JIntArr(ci); jpos := JFloatArr(pos);
  a[0].f := cx - dxu * gl / 2; a[1].f := cy - dyu * gl / 2;
  a[2].f := cx + dxu * gl / 2; a[3].f := cy + dyu * gl / 2;
  a[4].l := jcol; a[5].l := jpos; a[6].l := tileClamp;
  shader := FEnv^.NewObjectA(FEnv, clsLinGrad, mLinGradInit, @a[0]);
  a[0].l := shader; FEnv^.CallObjectMethodA(FEnv, FGradPaint, mSetShader, @a[0]);
  r := Radius; if r > W / 2 then r := W / 2; if r > H / 2 then r := H / 2; if r < 0 then r := 0;
  a[0].f := X; a[1].f := Y; a[2].f := X + W; a[3].f := Y + H; a[4].f := r; a[5].f := r; a[6].l := FGradPaint;
  FEnv^.CallVoidMethodA(FEnv, FCanvas, mDrawRoundRect, @a[0]);
  a[0].l := nil; FEnv^.CallObjectMethodA(FEnv, FGradPaint, mSetShader, @a[0]);   // release
  FEnv^.DeleteLocalRef(FEnv, shader); FEnv^.DeleteLocalRef(FEnv, jcol); FEnv^.DeleteLocalRef(FEnv, jpos);
end;

{ Native radial gradient: RadialGradient shader (radius = box half-diagonal, to
  match the base fill), drawn into the rounded rect. }
procedure TAndroidCanvas.FillRadialGradient(X, Y, W, H, Radius: Single;
  const Colors: array of TTina4Color; const Positions: array of Single);
var
  n: Integer; ci: array of Cardinal; pos: array of Single; cx, cy, rad, r: Single;
  jcol: jintArray; jpos: jfloatArray; shader: jobject; a: array[0..6] of jvalue;
begin
  n := Length(Colors);
  if n = 0 then Exit;
  if n = 1 then begin FillRoundRect(X, Y, W, H, Radius, Colors[0]); Exit; end;
  EnsureGrad;
  if FGradReady <> 1 then begin inherited FillRadialGradient(X, Y, W, H, Radius, Colors, Positions); Exit; end;
  cx := X + W / 2; cy := Y + H / 2;
  rad := Sqrt((W / 2) * (W / 2) + (H / 2) * (H / 2)); if rad <= 0 then rad := 1;
  SetLength(ci, n); SetLength(pos, n);
  BuildGradArrays(Colors, Positions, ci, pos);
  jcol := JIntArr(ci); jpos := JFloatArr(pos);
  a[0].f := cx; a[1].f := cy; a[2].f := rad; a[3].l := jcol; a[4].l := jpos; a[5].l := tileClamp;
  shader := FEnv^.NewObjectA(FEnv, clsRadGrad, mRadGradInit, @a[0]);
  a[0].l := shader; FEnv^.CallObjectMethodA(FEnv, FGradPaint, mSetShader, @a[0]);
  r := Radius; if r > W / 2 then r := W / 2; if r > H / 2 then r := H / 2; if r < 0 then r := 0;
  a[0].f := X; a[1].f := Y; a[2].f := X + W; a[3].f := Y + H; a[4].f := r; a[5].f := r; a[6].l := FGradPaint;
  FEnv^.CallVoidMethodA(FEnv, FCanvas, mDrawRoundRect, @a[0]);
  a[0].l := nil; FEnv^.CallObjectMethodA(FEnv, FGradPaint, mSetShader, @a[0]);
  FEnv^.DeleteLocalRef(FEnv, shader); FEnv^.DeleteLocalRef(FEnv, jcol); FEnv^.DeleteLocalRef(FEnv, jpos);
end;

procedure TAndroidCanvas.StrokeRoundRect(X, Y, W, H, Radius, Thickness: Single; Color: TTina4Color);
var a: array[0..6] of jvalue;
begin
  a[0].i := jint(Color); FEnv^.CallVoidMethodA(FEnv, FPaint, mSetColor, @a[0]);
  a[0].l := styleStroke; FEnv^.CallVoidMethodA(FEnv, FPaint, mSetStyle, @a[0]);
  a[0].f := Thickness;   FEnv^.CallVoidMethodA(FEnv, FPaint, mSetStrokeWidth, @a[0]);
  a[0].f := X + Thickness / 2; a[1].f := Y + Thickness / 2;
  a[2].f := X + W - Thickness / 2; a[3].f := Y + H - Thickness / 2;
  a[4].f := Radius; a[5].f := Radius; a[6].l := FPaint;
  FEnv^.CallVoidMethodA(FEnv, FCanvas, mDrawRoundRect, @a[0]);
end;

procedure TAndroidCanvas.DrawLine(X1, Y1, X2, Y2, Thickness: Single; Color: TTina4Color);
var a: array[0..4] of jvalue;
begin
  a[0].i := jint(Color); FEnv^.CallVoidMethodA(FEnv, FPaint, mSetColor, @a[0]);
  a[0].l := styleStroke; FEnv^.CallVoidMethodA(FEnv, FPaint, mSetStyle, @a[0]);
  a[0].f := Thickness;   FEnv^.CallVoidMethodA(FEnv, FPaint, mSetStrokeWidth, @a[0]);
  a[0].f := X1; a[1].f := Y1; a[2].f := X2; a[3].f := Y2; a[4].l := FPaint;
  FEnv^.CallVoidMethodA(FEnv, FCanvas, mDrawLine, @a[0]);
end;

procedure TAndroidCanvas.StrokePolyline(const Pts: TTina4PointArray; Width: Single;
  Color: TTina4Color; Closed: Boolean);
var pathObj: jobject; a: array[0..1] of jvalue; i: Integer;
begin
  if Length(Pts) < 2 then Exit;
  if Width <= 0 then Width := 1;
  pathObj := FEnv^.NewObject(FEnv, clsPath, mPathInit);
  a[0].f := Pts[0].X; a[1].f := Pts[0].Y;
  FEnv^.CallVoidMethodA(FEnv, pathObj, mMoveTo, @a[0]);
  for i := 1 to High(Pts) do
  begin
    a[0].f := Pts[i].X; a[1].f := Pts[i].Y;
    FEnv^.CallVoidMethodA(FEnv, pathObj, mLineTo, @a[0]);
  end;
  if Closed then FEnv^.CallVoidMethodA(FEnv, pathObj, mClose, nil);
  a[0].i := jint(Color); FEnv^.CallVoidMethodA(FEnv, FPaint, mSetColor, @a[0]);
  a[0].l := styleStroke; FEnv^.CallVoidMethodA(FEnv, FPaint, mSetStyle, @a[0]);
  a[0].f := Width; FEnv^.CallVoidMethodA(FEnv, FPaint, mSetStrokeWidth, @a[0]);
  a[0].l := strokeRoundJoin; FEnv^.CallVoidMethodA(FEnv, FPaint, mSetStrokeJoin, @a[0]);
  a[0].l := strokeRoundCap; FEnv^.CallVoidMethodA(FEnv, FPaint, mSetStrokeCap, @a[0]);
  a[0].l := pathObj; a[1].l := FPaint;
  FEnv^.CallVoidMethodA(FEnv, FCanvas, mDrawPath, @a[0]);
  FEnv^.DeleteLocalRef(FEnv, pathObj);
end;

procedure TAndroidCanvas.FillPolygon(const Contours: array of TTina4PointArray;
  Color: TTina4Color; EvenOdd: Boolean);
var
  pathObj: jobject;
  a: array[0..1] of jvalue;
  i, j: Integer;
begin
  pathObj := FEnv^.NewObject(FEnv, clsPath, mPathInit);
  if EvenOdd then a[0].l := fillEvenOdd else a[0].l := fillWinding;
  FEnv^.CallVoidMethodA(FEnv, pathObj, mSetFillType, @a[0]);
  for i := 0 to High(Contours) do
  begin
    if Length(Contours[i]) < 2 then Continue;
    a[0].f := Contours[i][0].X; a[1].f := Contours[i][0].Y;
    FEnv^.CallVoidMethodA(FEnv, pathObj, mMoveTo, @a[0]);
    for j := 1 to High(Contours[i]) do
    begin
      a[0].f := Contours[i][j].X; a[1].f := Contours[i][j].Y;
      FEnv^.CallVoidMethodA(FEnv, pathObj, mLineTo, @a[0]);
    end;
    FEnv^.CallVoidMethodA(FEnv, pathObj, mClose, nil);
  end;
  a[0].i := jint(Color); FEnv^.CallVoidMethodA(FEnv, FPaint, mSetColor, @a[0]);
  a[0].l := styleFill;   FEnv^.CallVoidMethodA(FEnv, FPaint, mSetStyle, @a[0]);
  a[0].l := pathObj; a[1].l := FPaint;
  FEnv^.CallVoidMethodA(FEnv, FCanvas, mDrawPath, @a[0]);
  FEnv^.DeleteLocalRef(FEnv, pathObj);
end;

{ ---- text -------------------------------------------------------------- }

procedure TAndroidCanvas.DrawText(X, Y: Single; const Text: string; FontSize: Single;
  Styles: TTina4FontStyles; Color: TTina4Color);
var
  a: array[0..3] of jvalue;
  s: jstring;
begin
  if Text = '' then Exit;
  ConfigurePaintText(FontSize, Styles, Color);
  s := JStr(Text);
  a[0].l := s; a[1].f := X; a[2].f := Y - FLastAscent; a[3].l := FPaint;  // Y=top → baseline (cached ascent, negative)
  FEnv^.CallVoidMethodA(FEnv, FCanvas, mDrawText, @a[0]);
  FEnv^.DeleteLocalRef(FEnv, s);
end;

function TAndroidCanvas.MeasureText(const Text: string; FontSize: Single;
  Styles: TTina4FontStyles): TTina4TextMetrics;
var
  a: array[0..0] of jvalue;
  s: jstring;
begin
  ConfigurePaintText(FontSize, Styles, $FF000000);
  if Text = '' then Result.Width := 0
  else
  begin
    s := JStr(Text);
    a[0].l := s;
    Result.Width := FEnv^.CallFloatMethodA(FEnv, FPaint, mMeasureText, @a[0]);
    FEnv^.DeleteLocalRef(FEnv, s);
  end;
  Result.Ascent := -FLastAscent;               // cached (ascent is negative)
  Result.Descent := FLastDescent;              // cached
  Result.LineHeight := FLastDescent - FLastAscent;
end;

{ ---- clip / state ------------------------------------------------------ }

procedure TAndroidCanvas.SetClip(X, Y, W, H: Single);
var a: array[0..3] of jvalue;
begin
  FEnv^.CallIntMethodA(FEnv, FCanvas, mSave, nil);
  a[0].f := X; a[1].f := Y; a[2].f := X + W; a[3].f := Y + H;
  FEnv^.CallBooleanMethodA(FEnv, FCanvas, mClipRect, @a[0]);
end;

procedure TAndroidCanvas.ClearClip;
begin
  FEnv^.CallVoidMethodA(FEnv, FCanvas, mRestore, nil);
end;

procedure TAndroidCanvas.SaveState;
begin
  FEnv^.CallIntMethodA(FEnv, FCanvas, mSave, nil);
end;

procedure TAndroidCanvas.RestoreState;
begin
  FEnv^.CallVoidMethodA(FEnv, FCanvas, mRestore, nil);
end;

procedure TAndroidCanvas.Scale(SX, SY: Single);
var a: array[0..1] of jvalue;
begin
  a[0].f := SX; a[1].f := SY;
  FEnv^.CallVoidMethodA(FEnv, FCanvas, mScale, @a[0]);
end;

{ ---- raw ARGB blit (pure-Pascal raster → one drawBitmap) --------------- }

function TAndroidCanvas.SupportsRGBA: Boolean;
begin
  Result := True;
end;

procedure TAndroidCanvas.EnsureRGBA;
var lc: jclass; fid: jfieldID;
begin
  if mCreateBitmap <> nil then Exit;
  EnsureImageMethods;                    // clsBitmap, clsRectF, mRectFInit, mDrawBitmap
  lc := FEnv^.FindClass(FEnv, 'android/graphics/Bitmap$Config');
  clsBitmapConfig := FEnv^.NewGlobalRef(FEnv, lc);
  fid := FEnv^.GetStaticFieldID(FEnv, clsBitmapConfig, 'ARGB_8888',
    'Landroid/graphics/Bitmap$Config;');
  cfgARGB8888 := FEnv^.NewGlobalRef(FEnv,
    FEnv^.GetStaticObjectField(FEnv, clsBitmapConfig, fid));
  mCreateBitmap := FEnv^.GetStaticMethodID(FEnv, clsBitmap, 'createBitmap',
    '(IILandroid/graphics/Bitmap$Config;)Landroid/graphics/Bitmap;');
  mSetPixels := MID(clsBitmap, 'setPixels', '([IIIIIII)V');
  mBmpRecycle := MID(clsBitmap, 'recycle', '()V');
end;

{ Blit a straight-$AARRGGBB buffer: copy into a reused java int[] (identical
  layout), setPixels into a reused ARGB_8888 Bitmap, then one drawBitmap scaled to
  the dest rect. Bitmap + array are cached and only reallocated when the size
  changes, so a steady <lottie> allocates nothing per frame. }
procedure TAndroidCanvas.DrawRGBA(Buf: Pointer; BW, BH: Integer; DX, DY, DW, DH: Single);
var a: array[0..6] of jvalue; dst, bmp: jobject;
begin
  if (Buf = nil) or (BW <= 0) or (BH <= 0) then Exit;
  EnsureRGBA;
  if (FRgbaBmp = nil) or (BW <> FRgbaW) or (BH <> FRgbaH) then
  begin
    if FRgbaBmp <> nil then
    begin
      FEnv^.CallVoidMethodA(FEnv, FRgbaBmp, mBmpRecycle, nil);
      FEnv^.DeleteGlobalRef(FEnv, FRgbaBmp); FRgbaBmp := nil;
    end;
    if FRgbaArr <> nil then begin FEnv^.DeleteGlobalRef(FEnv, FRgbaArr); FRgbaArr := nil; end;
    a[0].i := BW; a[1].i := BH; a[2].l := cfgARGB8888;
    bmp := FEnv^.CallStaticObjectMethodA(FEnv, clsBitmap, mCreateBitmap, @a[0]);
    if bmp = nil then Exit;
    FRgbaBmp := FEnv^.NewGlobalRef(FEnv, bmp); FEnv^.DeleteLocalRef(FEnv, bmp);
    FRgbaArr := FEnv^.NewGlobalRef(FEnv, FEnv^.NewIntArray(FEnv, BW * BH));
    FRgbaW := BW; FRgbaH := BH;
  end;
  if FRgbaArr = nil then Exit;
  FEnv^.SetIntArrayRegion(FEnv, FRgbaArr, 0, BW * BH, PJInt(Buf));
  a[0].l := FRgbaArr; a[1].i := 0; a[2].i := BW;    // pixels, offset, stride
  a[3].i := 0; a[4].i := 0; a[5].i := BW; a[6].i := BH;  // x, y, width, height
  FEnv^.CallVoidMethodA(FEnv, FRgbaBmp, mSetPixels, @a[0]);
  a[0].f := DX; a[1].f := DY; a[2].f := DX + DW; a[3].f := DY + DH;
  dst := FEnv^.NewObjectA(FEnv, clsRectF, mRectFInit, @a[0]);
  a[0].l := FRgbaBmp; a[1].l := nil; a[2].l := dst; a[3].l := FPaint;
  FEnv^.CallVoidMethodA(FEnv, FCanvas, mDrawBitmap, @a[0]);
  FEnv^.DeleteLocalRef(FEnv, dst);
end;

{ ---- images ------------------------------------------------------------ }

{ Resolve the JNI handles for BitmapFactory/Bitmap/RectF the first time an
  image is actually used (keeps the constructor lean and avoids the cost when
  a document has no images). }
procedure TAndroidCanvas.EnsureImageMethods;
var lc: jclass;
begin
  if clsBmpFactory <> nil then Exit;
  lc := FEnv^.FindClass(FEnv, 'android/graphics/BitmapFactory');
  clsBmpFactory := FEnv^.NewGlobalRef(FEnv, lc);
  lc := FEnv^.FindClass(FEnv, 'android/graphics/Bitmap');
  clsBitmap := FEnv^.NewGlobalRef(FEnv, lc);
  lc := FEnv^.FindClass(FEnv, 'android/graphics/RectF');
  clsRectF := FEnv^.NewGlobalRef(FEnv, lc);
  mDecodeFile := FEnv^.GetStaticMethodID(FEnv, clsBmpFactory, 'decodeFile',
    '(Ljava/lang/String;)Landroid/graphics/Bitmap;');
  mBmpWidth  := MID(clsBitmap, 'getWidth',  '()I');
  mBmpHeight := MID(clsBitmap, 'getHeight', '()I');
  mRectFInit := MID(clsRectF, '<init>', '(FFFF)V');
  mDrawBitmap := MID(clsCanvas, 'drawBitmap',
    '(Landroid/graphics/Bitmap;Landroid/graphics/Rect;Landroid/graphics/RectF;Landroid/graphics/Paint;)V');
  lc := FEnv^.FindClass(FEnv, 'com/tina4/pascal/ImageLoader');
  if lc <> nil then
  begin
    clsImageLoader := FEnv^.NewGlobalRef(FEnv, lc);
    mImgCached := FEnv^.GetStaticMethodID(FEnv, clsImageLoader, 'cached',
      '(Ljava/lang/String;)Ljava/lang/String;');
  end;
  FImgSrcs := TStringList.Create;
end;

function TAndroidCanvas.LoadImage(const Src: string): Integer;
var
  a: array[0..0] of jvalue;
  s, js, bmp, gbmp: jobject;
  n: Integer;
  lower, local: string;
begin
  Result := -1;
  if Src = '' then Exit;
  EnsureImageMethods;
  n := FImgSrcs.IndexOf(Src);
  if n >= 0 then Exit(PtrInt(FImgSrcs.Objects[n]));   // decoded, in-memory cache
  // http(s): ImageLoader.cached returns the local cache path if downloaded, or
  // "" while it fetches async on a worker thread (native TLS). We decode the
  // cached FILE; a not-yet-ready image returns -1 (not cached as a failure) and
  // reappears after nativeImageReady triggers a relayout.
  lower := LowerCase(Src);
  if (Pos('http://', lower) = 1) or (Pos('https://', lower) = 1) then
  begin
    if clsImageLoader = nil then Exit;
    s := JStr(Src);
    a[0].l := s;
    js := FEnv^.CallStaticObjectMethodA(FEnv, clsImageLoader, mImgCached, @a[0]);
    FEnv^.DeleteLocalRef(FEnv, s);
    local := JResultStr(js);
    if js <> nil then FEnv^.DeleteLocalRef(FEnv, js);
    if local = '' then Exit;                          // still downloading
  end
  else if (Length(Src) > 0) and (Src[1] = '/') then
    local := Src                                      // absolute file path
  else if FAssetBase <> '' then
    local := FAssetBase + '/' + Src                   // relative → extracted APK asset
  else
    local := Src;                                     // local file path (best effort)
  s := JStr(local);
  a[0].l := s;
  bmp := FEnv^.CallStaticObjectMethodA(FEnv, clsBmpFactory, mDecodeFile, @a[0]);
  FEnv^.DeleteLocalRef(FEnv, s);
  if bmp = nil then Exit;
  gbmp := FEnv^.NewGlobalRef(FEnv, bmp);
  FEnv^.DeleteLocalRef(FEnv, bmp);
  n := Length(FImgs);
  SetLength(FImgs, n + 1);
  FImgs[n].Bmp := gbmp;
  FImgs[n].W := FEnv^.CallIntMethodA(FEnv, gbmp, mBmpWidth, nil);
  FImgs[n].H := FEnv^.CallIntMethodA(FEnv, gbmp, mBmpHeight, nil);
  FImgSrcs.AddObject(Src, TObject(PtrInt(n)));
  Result := n;
end;

function TAndroidCanvas.ImageSize(Handle: Integer; out W, H: Single): Boolean;
begin
  Result := (Handle >= 0) and (Handle < Length(FImgs));
  if Result then begin W := FImgs[Handle].W; H := FImgs[Handle].H; end
  else begin W := 0; H := 0; end;
end;

procedure TAndroidCanvas.DrawImage(Handle: Integer; X, Y, W, H: Single);
var a: array[0..3] of jvalue; dst: jobject;
begin
  if (Handle < 0) or (Handle >= Length(FImgs)) then Exit;
  a[0].f := X; a[1].f := Y; a[2].f := X + W; a[3].f := Y + H;
  dst := FEnv^.NewObjectA(FEnv, clsRectF, mRectFInit, @a[0]);
  a[0].l := FImgs[Handle].Bmp; a[1].l := nil; a[2].l := dst; a[3].l := FPaint;
  FEnv^.CallVoidMethodA(FEnv, FCanvas, mDrawBitmap, @a[0]);
  FEnv^.DeleteLocalRef(FEnv, dst);
end;

function TAndroidCanvas.RegisterFont(const Family, Src: string): Boolean;
var a: array[0..0] of jvalue; s, js, tf, gtf: jobject; idx: Integer;
    local, lower: string;
begin
  Result := False;
  if (Trim(Family) = '') or (Trim(Src) = '') or (clsTypeface = nil)
     or (FRegFonts = nil) then Exit;
  // http(s): reuse the async ImageLoader (native-TLS worker + disk cache). It
  // returns the local path once fetched, or "" while downloading — in which
  // case we bail and the post-fetch relayout re-runs this with the file present.
  lower := LowerCase(Src);
  if (Pos('http://', lower) = 1) or (Pos('https://', lower) = 1) then
  begin
    EnsureImageMethods;
    if clsImageLoader = nil then Exit;
    s := JStr(Src);
    a[0].l := s;
    js := FEnv^.CallStaticObjectMethodA(FEnv, clsImageLoader, mImgCached, @a[0]);
    FEnv^.DeleteLocalRef(FEnv, s);
    local := JResultStr(js);
    if js <> nil then FEnv^.DeleteLocalRef(FEnv, js);
    if local = '' then Exit;                  // still downloading — retry later
  end
  else if (Length(Src) > 0) and (Src[1] = '/') then
    local := Src                             // absolute file path
  else if FAssetBase <> '' then
    local := FAssetBase + '/' + Src           // relative → extracted APK asset
  else
    local := Src;                             // local file path
  s := JStr(local);
  a[0].l := s;
  tf := FEnv^.CallStaticObjectMethodA(FEnv, clsTypeface, mTypefaceFromFile, @a[0]);
  FEnv^.DeleteLocalRef(FEnv, s);
  if tf = nil then Exit;                    // unreadable / bad font file
  gtf := FEnv^.NewGlobalRef(FEnv, tf);
  FEnv^.DeleteLocalRef(FEnv, tf);
  if FRegFonts.Find(Family, idx) then FRegFonts.Objects[idx] := gtf
  else FRegFonts.AddObject(Family, gtf);
  Result := True;
end;

destructor TAndroidCanvas.Destroy;
var i: Integer;
begin
  for i := 0 to High(FImgs) do
    if FImgs[i].Bmp <> nil then FEnv^.DeleteGlobalRef(FEnv, FImgs[i].Bmp);
  if FRgbaBmp <> nil then
  begin
    FEnv^.CallVoidMethodA(FEnv, FRgbaBmp, mBmpRecycle, nil);
    FEnv^.DeleteGlobalRef(FEnv, FRgbaBmp);
  end;
  if FRgbaArr <> nil then FEnv^.DeleteGlobalRef(FEnv, FRgbaArr);
  FImgSrcs.Free;
  if FRegFonts <> nil then
  begin
    for i := 0 to FRegFonts.Count - 1 do
      if FRegFonts.Objects[i] <> nil then
        FEnv^.DeleteGlobalRef(FEnv, jobject(FRegFonts.Objects[i]));
    FRegFonts.Free;
  end;
  inherited Destroy;
end;

{ ---- shell ------------------------------------------------------------- }

constructor TAndroidShell.Create(ACanvas: TAndroidCanvas);
begin
  inherited Create;
  FCanvas := ACanvas;
end;

procedure TAndroidShell.Initialize(Width, Height: Integer; const Title: string);
begin
  // the Java Activity/View owns the window
end;

procedure TAndroidShell.Invalidate;
begin
  // Java side calls View.invalidate() after handling an event
end;

procedure TAndroidShell.Run;
begin
  // no native run loop; Android drives onDraw
end;

procedure TAndroidShell.Quit;
begin
end;

function TAndroidShell.GetMeasuringCanvas: TTina4Canvas;
begin
  Result := FCanvas;
end;

end.

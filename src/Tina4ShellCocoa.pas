unit Tina4ShellCocoa;

{ macOS shell for the Tina4 native renderer: NSWindow + flipped NSView,
  text via AppKit string drawing. Pure FPC Objective-Pascal (CocoaAll),
  no Lazarus/LCL. See ARCHITECTURE.md. }

{$mode delphi}{$H+}
{$modeswitch objectivec1}
{$modeswitch cvar}   // external variables (the main dispatch queue)

interface

uses
  { NOTE: do not instantiate generics (TList<>/TDictionary<>) with objcclass
    types — FPC 3.2.2/aarch64 dies with Internal error 2009092303. Plain
    TList/TStringList are used for the image store instead. }
  SysUtils, Classes, MD5, CocoaAll, MacOSAll, AVKit, AVFoundation, CTFontManager,
  CTFontDescriptor, CFBase, CFURL, CFArray, CFString, CFError, Tina4RenderBackend,
  Tina4Compositor;

type
  TCocoaShell = class;

  { one entry of the offscreen filter/blend layer stack }
  TLayerRec = record
    rep: NSBitmapImageRep;   // pixel buffer being drawn into
    ctx: NSGraphicsContext;  // graphics context wrapping rep (pushed as current)
    ox, oy, w, h: Single;    // doc-space origin + logical size of the buffer
  end;

  TCocoaCanvas = class(TTina4Canvas)
  private
    FImages: TList;                   // handle -> NSImage (retained, as Pointer)
    FImageBySrc: TStringList;         // src -> handle in Objects[] (sorted)
    FLayers: array of TLayerRec;      // offscreen compositing stack
    function FontFor(FontSize: Single; Styles: TTina4FontStyles): NSFont;
    function AttrsFor(FontSize: Single; Styles: TTina4FontStyles;
      Color: TTina4Color): NSDictionary;
  public
    constructor Create;
    destructor Destroy; override;
    function LoadImage(const Src: string): Integer; override;
    procedure ForgetImage(const Src: string); override;
    function DecodeImagePixels(const Src: string; out W, H: Integer;
      out Pix: TTina4Pixels): Boolean; override;
    function RegisterFont(const Family, Src: string): Boolean; override;
    function ImageSize(Handle: Integer; out W, H: Single): Boolean; override;
    procedure DrawImage(Handle: Integer; X, Y, W, H: Single); override;
    procedure FillRect(X, Y, W, H: Single; Color: TTina4Color); override;
    procedure StrokeRect(X, Y, W, H, Thickness: Single; Color: TTina4Color); override;
    procedure FillRoundRect(X, Y, W, H, Radius: Single; Color: TTina4Color); override;
    procedure StrokeRoundRect(X, Y, W, H, Radius, Thickness: Single; Color: TTina4Color); override;
    procedure FillLinearGradient(X, Y, W, H, Radius, AngleDeg: Single;
      const Colors: array of TTina4Color; const Positions: array of Single); override;
    procedure FillRadialGradient(X, Y, W, H, Radius: Single;
      const Colors: array of TTina4Color; const Positions: array of Single); override;
    procedure FillSoftShadow(X, Y, W, H, Radius, Blur: Single; Color: TTina4Color); override;
    procedure FillInsetShadow(X, Y, W, H, Radius, DX, DY, Blur, Spread: Single; Color: TTina4Color); override;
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
    procedure Translate(DX, DY: Single); override;
    procedure Rotate(Degrees: Single); override;
    procedure Scale(SX, SY: Single); override;
    procedure Skew(AngleXDeg, AngleYDeg: Single); override;
    procedure TransformMatrix(A, B, C, D, E, F: Single); override;
    procedure ClipPolygon(const Pts: TTina4PointArray); override;
    procedure ClipRoundRect(X, Y, W, H, Radius: Single); override;
    function BeginLayer(X, Y, W, H, Pad: Single): Integer; override;
    procedure EndLayerFiltered(Handle: Integer; const FilterSpec, BlendMode, MaskSpec: string); override;
    procedure BackdropFilter(X, Y, W, H: Single; const FilterSpec: string); override;
    procedure EndLayer3D(Handle: Integer; const Corners: array of Single); override;
    function SupportsRGBA: Boolean; override;
    procedure DrawRGBA(Buf: Pointer; BW, BH: Integer; DX, DY, DW, DH: Single); override;
  end;

  { NSTimer target bridging into the shell's OnTick }
  TTina4Ticker = objcclass(NSObject)
  public
    shell: TCocoaShell;
    procedure tick(t: NSTimer); message 'tick:';
  end;

  { NSView subclass forwarding everything to the shell }
  TTina4View = objcclass(NSView)
  public
    shell: TCocoaShell;
    function isFlipped: ObjCBOOL; override;
    function acceptsFirstResponder: ObjCBOOL; override;
    procedure drawRect(dirtyRect: NSRect); override;
    procedure mouseDown(event: NSEvent); override;
    procedure mouseUp(event: NSEvent); override;
    procedure mouseMoved(event: NSEvent); override;
    procedure mouseDragged(event: NSEvent); override;
    procedure scrollWheel(event: NSEvent); override;
    procedure keyDown(event: NSEvent); override;
    { NSWindowDelegate: closing the window quits the app (no lingering process). }
    procedure windowWillClose(notification: NSNotification); message 'windowWillClose:';
  end;

  TCocoaShell = class(TTina4Shell)
  private
    FWindow: NSWindow;
    FView: TTina4View;
    FCanvas: TCocoaCanvas;
    FCursor: TTina4Cursor;    // last-set cursor (avoid re-setting every move)
    FCursorHidden: Boolean;   // cursor:none hide/unhide is stacked — track it
    FRecorder: AVAudioRecorder;  // live mic capture, nil when idle
    FRecPath: string;            // temp file the current recording writes to
    FMeter: AVAudioRecorder;     // metering-only mic session, nil when idle
    FMeterPath: string;          // throwaway temp file the meter session writes
    FAudioPlayer: AVAudioPlayer; // <audio controls> playback, nil when none loaded
    FAudioSrc: string;           // src currently loaded (so a re-play resumes)
  public
    { When non-empty, the next completed paint is written to this PNG path
      (then cleared). Seed of the headless render-to-image mode. }
    SnapshotPath: string;
    { Automation mode: no visible window, no Dock icon, no focus steal. Set
      before Initialize by headless callers (--snapshot / --script). }
    Headless: Boolean;
    destructor Destroy; override;
    { Render the current document straight to a PNG off-screen (no window
      shown, no run loop needed). Used by --snapshot and the reftest driver. }
    procedure Snapshot(const Path: string);
    procedure Initialize(Width, Height: Integer; const Title: string); override;
    procedure Invalidate; override;
    procedure Run; override;
    procedure Quit; override;
    procedure InstallMenu(const Title: string);   // About-less app menu: Hide, Quit; Window: Minimise, Close
    procedure SetTitle(const Title: string); override;
    { Set the Dock / app-switcher icon from a PNG (no-op if the file is missing). }
    procedure SetAppIcon(const Path: string);
    procedure SetCursor(C: TTina4Cursor); override;
    procedure Notify(const Title, Body, Tag: string); override;
    function FetchToFile(const Url, DestPath: string): Boolean; override;
    procedure StartTicker(IntervalMs: Integer); override;
    function PickFile: string; override;
    function PickFolder: string; override;
    function CaptureCamera: string; override;
    { The live camera behind a <camera-view> (its preview appears by itself while
      the element is on the page). nil until the camera runs and the person has
      allowed it. }
    function GrabCameraFrame(const ElementId: string): TBytes; override;
    function StartAudioCapture: Boolean; override;
    function StopAudioCapture: string; override;
    function StartAudioMeter: Boolean; override;
    procedure StopAudioMeter; override;
    function AudioLevel: Single; override;
    function AudioPlay(const Src: string): Boolean; override;
    procedure AudioPause; override;
    function AudioProgress(out Playing: Boolean): Single; override;
    function GetMeasuringCanvas: TTina4Canvas; override;
  end;

type
  TTina4PooledProc = procedure;
{ Runs Proc and lets go of what it left to be released later. The event loop does
  this between events; a script has none. }
procedure Tina4Pooled(Proc: TTina4PooledProc);

implementation

uses
  Tina4Interact;   // native embeds (<video>, <iframe>) query — TinaEmbed*

type
  { AVAudioRecorder's metering selectors are absent from the FPC AVFoundation
    binding — expose them so AudioLevel can read the live input power. These are
    real runtime methods (external), we only declare their signatures. }
  AVAudioRecorderMeter = objccategory external (AVAudioRecorder)
    procedure setMeteringEnabled(enabled: Boolean); message 'setMeteringEnabled:';
    procedure updateMeters; message 'updateMeters';
    function averagePowerForChannel(channel: NSUInteger): single; message 'averagePowerForChannel:';
  end;

  { AVPlayerLooper (AVFoundation, 10.12+) isn't in the FPC binding — declare the
    one class method we need. It loops a template item forever on a queue player. }
  AVPlayerLooper = objcclass external (NSObject)
  public
    class function playerLooperWithPlayer_templateItem(player: AVQueuePlayer;
      itemTemplate: AVPlayerItem): AVPlayerLooper; message 'playerLooperWithPlayer:templateItem:';
  end;

  { WKWebView — the OS's own web engine, hosts <iframe> content. FPC 3.2.2's
    WebKit binding gates the WK* classes behind WK_API_ENABLED (it predates
    them), so declare just the selectors we use, like AVPlayerLooper above.
    The framework ships with macOS — nothing is bundled. }
  WKWebViewConfiguration = objcclass external (NSObject)
  end;

  WKWebView = objcclass external (NSView)
  public
    function initWithFrame_configuration(frame: NSRect;
      configuration: WKWebViewConfiguration): id; message 'initWithFrame:configuration:';
    function loadRequest(request: NSURLRequest): id; message 'loadRequest:';
    procedure stopLoading; message 'stopLoading';
  end;

  { a <camera-view>: AVFoundation hands every frame here; the newest is kept, and
    made into a JPEG only when somebody asks for it }
  TCameraEye = objcclass(NSObject)
  public
    Latest: Pointer;        // CVImageBufferRef, retained
    procedure captureOutput_didOutput(output: AVCaptureOutput; buffer: Pointer;
      connection: AVCaptureConnection); message 'captureOutput:didOutputSampleBuffer:fromConnection:';
    procedure dealloc; override;
  end;

  AVCaptureDeviceAsked = objccategory external (AVCaptureDevice)    // 10.14; newer than the binding
    class function authorizationStatusForMediaType(kind: NSString): NSInteger;
      message 'authorizationStatusForMediaType:';
  end;

  { the two selectors that turn a camera frame into a bitmap (CoreImage has no
    compiled FPC unit) }
  TCamImage = objcclass external name 'CIImage' (NSObject)
    class function imageWithCVImageBuffer(buffer: Pointer): id; message 'imageWithCVImageBuffer:';
  end;
  NSBitmapFromCI = objccategory external (NSBitmapImageRep)
    function initWithCamImage(image: TCamImage): id; message 'initWithCIImage:';
  end;

{$linkframework WebKit}
{$linkframework CoreMedia}
{$linkframework CoreVideo}
{$linkframework QuartzCore}

function CMSampleBufferGetImageBuffer(buffer: Pointer): Pointer; cdecl; external name 'CMSampleBufferGetImageBuffer';
function CVBufferRetain(buffer: Pointer): Pointer; cdecl; external name 'CVBufferRetain';
procedure CVBufferRelease(buffer: Pointer); cdecl; external name 'CVBufferRelease';
var _dispatch_main_q: Pointer; external name '__dispatch_main_q';   // the main queue is this symbol's address

var
  { @font-face aliases: CSS family (lowercased) -> the font's real registered
    name. Process-global because CoreText registration is process-wide and the
    measuring + paint canvases are distinct instances. }
  GFontAlias: TStringList = nil;
  { native <video> overlays, keyed by source URL (NSString -> AVPlayerView) }
  GVideoViews: NSMutableDictionary = nil;
  { retained AVPlayerLooper per looping <video> (else it deallocs and stops) }
  GVideoLoopers: NSMutableDictionary = nil;
  { native <iframe> overlays, keyed by TinaEmbedKey (NSString -> WKWebView), and
    the src each one last loaded (NSString -> NSString) so a change reloads it }
  GWebViews: NSMutableDictionary = nil;
  GWebSrcs: NSMutableDictionary = nil;
  { bundled fonts: scanned once, flags say which DejaVu generics shipped so
    FontFor can back the CSS generics with them (see docs/BUNDLED-FONTS.md). }
  GBundledScanned: Boolean = False;
  GBundledSans: Boolean = False;
  GBundledSerif: Boolean = False;
  GBundledMono: Boolean = False;

function FontAliasMap: TStringList;
begin
  if GFontAlias = nil then
  begin
    GFontAlias := TStringList.Create;
    GFontAlias.Sorted := True;
    GFontAlias.Duplicates := dupIgnore;
  end;
  Result := GFontAlias;
end;

{ Register every `fonts/*.ttf` shipped beside the binary (or in the .app's
  Resources/fonts) with CoreText, process-scoped, and note which DejaVu generics
  are present. Mirrors Tina4ShellWin.EnsureBundledWinFonts. }
procedure EnsureBundledCocoaFonts;
  procedure ScanDir(const dir: string);
  var sr: TSearchRec; ln, full: string; url: CFURLRef; err: CFErrorRef;
  begin
    if not DirectoryExists(dir) then Exit;
    if FindFirst(IncludeTrailingPathDelimiter(dir) + '*.ttf', faAnyFile, sr) = 0 then
    begin
      repeat
        full := IncludeTrailingPathDelimiter(dir) + sr.Name;
        url := CFURLCreateWithFileSystemPath(nil, CFStringRef(NSStr(full)),
          kCFURLPOSIXPathStyle, False);
        if url <> nil then
        begin
          err := nil;
          CTFontManagerRegisterFontsForURL(url, kCTFontManagerScopeProcess, err);
          CFRelease(url);
        end;
        ln := LowerCase(sr.Name);
        if Pos('dejavusansmono', ln) = 1 then GBundledMono := True
        else if Pos('dejavusans', ln) = 1 then GBundledSans := True;
        if Pos('dejavuserif', ln) = 1 then GBundledSerif := True;
      until FindNext(sr) <> 0;
      FindClose(sr);
    end;
  end;
var base: string;
begin
  if GBundledScanned then Exit;
  GBundledScanned := True;
  base := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  ScanDir(base + 'fonts');                 // beside the executable (desktop)
  ScanDir(base + '../Resources/fonts');    // inside a .app bundle (Contents/MacOS → Resources)
end;

function NSColorOf(C: TTina4Color): NSColor;
begin
  { sRGB, NOT calibrated/generic RGB — calibrated maps e.g. 128 to ~146 when
    captured into the sRGB snapshot bitmap. sRGB keeps CSS values exact. }
  Result := NSColor.colorWithSRGBRed_green_blue_alpha(
    ((C shr 16) and $FF) / 255.0,
    ((C shr 8) and $FF) / 255.0,
    (C and $FF) / 255.0,
    ((C shr 24) and $FF) / 255.0);
end;

function NSStr(const S: string): NSString;
begin
  { Strings in this stack are already UTF-8 (see Tina4HTMLDom header) —
    do NOT UTF8Encode again or multibyte chars double-encode into mojibake. }
  Result := NSString.stringWithUTF8String(PAnsiChar(S));
end;

procedure Tina4Pooled(Proc: TTina4PooledProc);
var pool: NSAutoreleasePool;
begin
  pool := NSAutoreleasePool.alloc.init;
  try Proc(); finally pool.release; end;
end;

{ TCocoaCanvas }

constructor TCocoaCanvas.Create;
begin
  FImages := TList.Create;
  FImageBySrc := TStringList.Create;
  FImageBySrc.Sorted := True;
end;

destructor TCocoaCanvas.Destroy;
var
  i: Integer;
begin
  for i := 0 to FImages.Count - 1 do
    if FImages[i] <> nil then NSImage(FImages[i]).release;
  FImages.Free;
  FImageBySrc.Free;
  inherited;
end;

{ Register a font for @font-face. Src may be a local path or an http(s) URL
  (fetched + disk-cached exactly like an <img>). After CoreText registers the
  file we read back the font's real family name and alias the CSS `Family` to
  it, since the two frequently differ (e.g. "Inter" vs "Inter 18pt"). }
function TCocoaCanvas.RegisterFont(const Family, Src: string): Boolean;
var
  data: NSData;
  cacheDir, cacheFile, path: string;
  url: CFURLRef;
  err: CFErrorRef;
  descs: CFArrayRef;
  desc: CTFontDescriptorRef;
  nameRef: CFTypeRef;
  actual: string;
begin
  Result := False;
  path := '';
  if (Pos('http://', LowerCase(Src)) = 1) or (Pos('https://', LowerCase(Src)) = 1) then
  begin
    cacheDir := GetEnvironmentVariable('HOME') + '/.cache/tina4render/';
    ForceDirectories(cacheDir);
    cacheFile := cacheDir + MD5Print(MD5String(Src)) + '.font';
    if not FileExists(cacheFile) then
    begin
      data := NSData.dataWithContentsOfURL(NSURL.URLWithString(NSStr(Src)));
      if (data <> nil) and (data.length > 0) then
        data.writeToFile_atomically(NSStr(cacheFile), True);
    end;
    if FileExists(cacheFile) then path := cacheFile;
  end
  else if FileExists(Src) then
    path := Src;
  if path = '' then Exit;

  url := CFURLCreateWithFileSystemPath(nil, CFStringRef(NSStr(path)),
    kCFURLPOSIXPathStyle, False);
  if url = nil then Exit;
  try
    err := nil;
    // Idempotent enough for our use: a re-register of the same URL just fails
    // harmlessly; we still resolve the actual family name below.
    CTFontManagerRegisterFontsForURL(url, kCTFontManagerScopeProcess, err);

    // Read the font's real family name so FontFor can map the CSS name to it.
    actual := '';
    descs := CTFontManagerCreateFontDescriptorsFromURL(url);
    if descs <> nil then
    begin
      if CFArrayGetCount(descs) > 0 then
      begin
        desc := CTFontDescriptorRef(CFArrayGetValueAtIndex(descs, 0));
        nameRef := CTFontDescriptorCopyAttribute(desc, kCTFontFamilyNameAttribute);
        if nameRef <> nil then
        begin
          actual := string(NSString(nameRef).UTF8String);
          CFRelease(nameRef);
        end;
      end;
      CFRelease(descs);
    end;
    if actual <> '' then
    begin
      // Only add a NEW alias — rewriting Values[] for an existing key crashes a
      // sorted TStringList ("Operation not allowed on sorted list"), which is
      // exactly what a multi-weight @font-face (Gabarito 500/700/800) triggers.
      // Extra weights of the same family resolve to the same name, so skipping is safe.
      if FontAliasMap.IndexOfName(LowerCase(Trim(Family))) < 0 then
        FontAliasMap.Values[LowerCase(Trim(Family))] := actual;
      Result := True;
    end;
  finally
    CFRelease(url);
  end;
end;

procedure TCocoaCanvas.ForgetImage(const Src: string);
var i, h: Integer;
begin
  inherited ForgetImage(Src);
  if not FImageBySrc.Find(Src, i) then Exit;
  h := Integer(PtrInt(FImageBySrc.Objects[i]));
  FImageBySrc.Delete(i);
  if (h < 0) or (h >= FImages.Count) or (FImages[h] = nil) then Exit;
  NSImage(FImages[h]).release;
  FImages[h] := nil;
end;

function TCocoaCanvas.LoadImage(const Src: string): Integer;
var
  data: NSData;
  img: NSImage;
  cacheDir, cacheFile: string;
  idx: Integer;
begin
  if FImageBySrc.Find(Src, idx) then
    Exit(Integer(PtrInt(FImageBySrc.Objects[idx])));
  Result := -1;
  data := nil;
  if Pos('data:', LowerCase(Src)) = 1 then
  begin
    // data: URI — decode the base64 payload after the comma (self-contained
    // images, common in CSS background-image and small icons).
    idx := Pos(',', Src);
    if idx > 0 then
      data := NSData.alloc.initWithBase64EncodedString_options(
        NSStr(Copy(Src, idx + 1, MaxInt)),
        NSDataBase64DecodingIgnoreUnknownCharacters).autorelease;
  end
  else if (Pos('http://', LowerCase(Src)) = 1) or (Pos('https://', LowerCase(Src)) = 1) then
  begin
    cacheDir := GetEnvironmentVariable('HOME') + '/.cache/tina4render/';
    ForceDirectories(cacheDir);
    cacheFile := cacheDir + MD5Print(MD5String(Src)) + '.img';
    if FileExists(cacheFile) then
      data := NSData.dataWithContentsOfFile(NSStr(cacheFile))
    else
    begin
      // Foundation handles TLS + redirects; synchronous convenience API.
      data := NSData.dataWithContentsOfURL(NSURL.URLWithString(NSStr(Src)));
      if (data <> nil) and (data.length > 0) then
        data.writeToFile_atomically(NSStr(cacheFile), True);
    end;
  end
  else if FileExists(Src) then
    data := NSData.dataWithContentsOfFile(NSStr(Src));
  if (data = nil) or (data.length = 0) then
  begin
    FImageBySrc.AddObject(Src, TObject(PtrInt(-1))); // cache the failure
    Exit;
  end;
  img := NSImage.alloc.initWithData(data);
  if img = nil then
  begin
    // Native decode failed (e.g. WebP on older macOS) — try the base class's
    // pure-Pascal decoder, which renders via DrawRGBA.
    Result := inherited LoadImage(Src);
    FImageBySrc.AddObject(Src, TObject(PtrInt(Result)));
    Exit;
  end;
  FImages.Add(img);
  Result := FImages.Count - 1;
  FImageBySrc.AddObject(Src, TObject(PtrInt(Result)));
end;

{ Decode an image to straight $AARRGGBB pixels via CoreGraphics, so PNG/JPEG
  work (the base class only decodes WebP). Used for url() masks and blended
  background layers. Falls back to the base class for formats NSImage can't take. }
function TCocoaCanvas.DecodeImagePixels(const Src: string; out W, H: Integer;
  out Pix: TTina4Pixels): Boolean;
var
  hImg, pw, ph, x, y, srcRow, o: Integer;
  img: NSImage; cg: CGImageRef; csp: CGColorSpaceRef; cgctx: CGContextRef;
  buf: PByte;
begin
  Result := False; W := 0; H := 0; Pix := nil;
  if Src = '' then Exit;
  hImg := LoadImage(Src);
  if not ((hImg >= 0) and (hImg < FImages.Count) and (FImages[hImg] <> nil)) then
    Exit(inherited DecodeImagePixels(Src, W, H, Pix));   // WebP / base fallback
  img := NSImage(FImages[hImg]);
  cg := img.CGImageForProposedRect_context_hints(nil, nil, nil);
  if cg = nil then Exit;
  pw := CGImageGetWidth(cg); ph := CGImageGetHeight(cg);
  if (pw <= 0) or (ph <= 0) then Exit;
  buf := GetMem(pw * ph * 4);
  try
    FillChar(buf^, pw * ph * 4, 0);
    csp := CGColorSpaceCreateDeviceRGB;
    // RGBA, premultiplied, big-endian byte order → R,G,B,A in memory
    cgctx := CGBitmapContextCreate(buf, pw, ph, 8, pw * 4, csp,
      CGBitmapInfo(Cardinal(kCGImageAlphaPremultipliedLast) or Cardinal(kCGBitmapByteOrder32Big)));
    if cgctx <> nil then
    begin
      CGContextDrawImage(cgctx, CGRectMake(0, 0, pw, ph), cg);
      W := pw; H := ph; SetLength(Pix, pw * ph);
      // CG's bitmap origin is bottom-left, so buf row 0 is the image's bottom row
      for y := 0 to ph - 1 do
      begin
        srcRow := ph - 1 - y;
        for x := 0 to pw - 1 do
        begin
          o := (srcRow * pw + x) * 4;
          Pix[y * pw + x] := (Cardinal(buf[o+3]) shl 24) or (Cardinal(buf[o]) shl 16)
                          or (Cardinal(buf[o+1]) shl 8) or Cardinal(buf[o+2]);
        end;
      end;
      CGContextRelease(cgctx);
      Result := True;
    end;
    CGColorSpaceRelease(csp);
  finally
    FreeMem(buf);
  end;
end;

function TCocoaCanvas.ImageSize(Handle: Integer; out W, H: Single): Boolean;
var
  sz: NSSize;
begin
  W := 0; H := 0;
  if Handle >= WEBP_HANDLE_BASE then Exit(inherited ImageSize(Handle, W, H));
  Result := (Handle >= 0) and (Handle < FImages.Count) and (FImages[Handle] <> nil);
  if Result then
  begin
    sz := NSImage(FImages[Handle]).size;
    W := sz.width; H := sz.height;
  end;
end;

procedure TCocoaCanvas.DrawImage(Handle: Integer; X, Y, W, H: Single);
begin
  if Handle >= WEBP_HANDLE_BASE then begin inherited DrawImage(Handle, X, Y, W, H); Exit; end;
  if (Handle < 0) or (Handle >= FImages.Count) or (FImages[Handle] = nil) then Exit;
  NSImage(FImages[Handle]).drawInRect_fromRect_operation_fraction_respectFlipped_hints(
    NSMakeRect(X, Y, W, H), NSZeroRect, NSCompositeSourceOver, 1.0, True, nil);
end;

function TCocoaCanvas.SupportsRGBA: Boolean;
begin
  Result := True;
end;

{ Blit a straight-alpha $AARRGGBB buffer via a CGImage wrapped in an NSImage, so
  it inherits the same flipped-coordinate handling as DrawImage. A little-endian
  $AARRGGBB word is A,R,G,B in memory → AlphaFirst | ByteOrder32Little. }
procedure TCocoaCanvas.DrawRGBA(Buf: Pointer; BW, BH: Integer; DX, DY, DW, DH: Single);
var
  cs: CGColorSpaceRef; provider: CGDataProviderRef; cgImg: CGImageRef; nsImg: NSImage;
begin
  if (Buf = nil) or (BW <= 0) or (BH <= 0) then Exit;
  cs := CGColorSpaceCreateDeviceRGB;
  provider := CGDataProviderCreateWithData(nil, Buf, BW * BH * 4, nil);
  cgImg := CGImageCreate(BW, BH, 8, 32, BW * 4, cs,
    CGBitmapInfo(Cardinal(kCGImageAlphaFirst) or Cardinal(kCGBitmapByteOrder32Little)),
    provider, nil, 0, kCGRenderingIntentDefault);
  if cgImg <> nil then
  begin
    nsImg := NSImage.alloc.initWithCGImage_size(cgImg, NSMakeSize(BW, BH));
    nsImg.drawInRect_fromRect_operation_fraction_respectFlipped_hints(
      NSMakeRect(DX, DY, DW, DH), NSZeroRect, NSCompositeSourceOver, 1.0, True, nil);
    nsImg.release;
    CGImageRelease(cgImg);
  end;
  CGDataProviderRelease(provider);
  CGColorSpaceRelease(cs);
end;

{ Map a CSS numeric weight (100..900) to an NSFontManager weight class
  (1=thin … 5=regular … 9=bold … 15=black). }
function CSSWeightToMgr(w: Integer): Integer;
begin
  if w <= 100 then Result := 2
  else if w <= 200 then Result := 3
  else if w <= 300 then Result := 4
  else if w <= 400 then Result := 5
  else if w <= 500 then Result := 6
  else if w <= 600 then Result := 8
  else if w <= 700 then Result := 9
  else if w <= 800 then Result := 11
  else Result := 13;
end;

{ Step a font toward a target NSFontManager weight class via convertWeight. }
function ApplyWeight(f: NSFont; targetMgr: Integer): NSFont;
var fm: NSFontManager; cur, guard: Integer;
begin
  Result := f;
  fm := NSFontManager.sharedFontManager;
  cur := 5;  // system regular ≈ class 5
  guard := 0;
  while (cur < targetMgr) and (guard < 10) do
  begin Result := fm.convertWeight_ofFont(True, Result); Inc(cur); Inc(guard); end;
  while (cur > targetMgr) and (guard < 20) do
  begin Result := fm.convertWeight_ofFont(False, Result); Dec(cur); Inc(guard); end;
end;

function TCocoaCanvas.FontFor(FontSize: Single; Styles: TTina4FontStyles): NSFont;
var
  fm: NSFontManager;
  fam, cand: string; parts: TStringArray; k, w: Integer; f: NSFont;
begin
  Result := nil;
  EnsureBundledCocoaFonts;   // register any fonts/*.ttf shipped with the app
  w := FontWeight; if w = 0 then w := 400;
  if (tfsBold in Styles) and (w < 700) then w := 700;   // bold flag ⇒ ≥700
  // Resolve the CSS font-family stack: first candidate that names a real font
  // (a system generic, or a face installed / registered via @font-face) wins.
  fam := Trim(FontFamily);
  if fam <> '' then
  begin
    parts := fam.Split([',']);
    for k := 0 to High(parts) do
    begin
      cand := Trim(parts[k]).DeQuotedString('"').DeQuotedString('''');
      cand := Trim(cand);
      if cand = '' then Continue;
      // @font-face: map the CSS family to the font's real registered name.
      if FontAliasMap.IndexOfName(LowerCase(cand)) >= 0 then
        cand := FontAliasMap.Values[LowerCase(cand)];
      if SameText(cand, 'system-ui') or SameText(cand, '-apple-system')
         or SameText(cand, 'sans-serif') then
      begin
        // bundled DejaVu Sans backs the generic when shipped, else the system font
        if GBundledSans then f := NSFont.fontWithName_size(NSStr('DejaVu Sans'), FontSize)
        else Break;   // fall through to the system font below
      end
      else if SameText(cand, 'serif') then
      begin
        if GBundledSerif then f := NSFont.fontWithName_size(NSStr('DejaVu Serif'), FontSize)
        else f := NSFont.fontWithName_size(NSStr('Times New Roman'), FontSize);
      end
      else if SameText(cand, 'monospace') then
      begin
        if GBundledMono then f := NSFont.fontWithName_size(NSStr('DejaVu Sans Mono'), FontSize)
        else f := NSFont.fontWithName_size(NSStr('Menlo'), FontSize);
      end
      else
        f := NSFont.fontWithName_size(NSStr(cand), FontSize);   // named/registered
      if f <> nil then begin Result := f; Break; end;
    end;
  end;
  // San Francisco system font — what browsers resolve -apple-system / system-ui
  // to on macOS, so metrics track Chrome closely.
  if Result = nil then
    // system font stepped to the numeric weight (San Francisco covers the range)
    Result := ApplyWeight(NSFont.systemFontOfSize(FontSize), CSSWeightToMgr(w))
  else if w >= 600 then
  begin
    fm := NSFontManager.sharedFontManager;
    Result := fm.convertFont_toHaveTrait(Result, NSBoldFontMask);
  end;
  if tfsItalic in Styles then
  begin
    fm := NSFontManager.sharedFontManager;
    Result := fm.convertFont_toHaveTrait(Result, NSItalicFontMask);
  end;
end;

function TCocoaCanvas.AttrsFor(FontSize: Single; Styles: TTina4FontStyles;
  Color: TTina4Color): NSDictionary;
var
  keys: array[0..4] of Pointer;
  vals: array[0..4] of Pointer;
  n: Integer;
begin
  keys[0] := Pointer(NSFontAttributeName);
  vals[0] := Pointer(FontFor(FontSize, Styles));
  keys[1] := Pointer(NSForegroundColorAttributeName);
  vals[1] := Pointer(NSColorOf(Color));
  n := 2;
  if tfsUnderline in Styles then
  begin
    keys[n] := Pointer(NSUnderlineStyleAttributeName);
    vals[n] := Pointer(NSNumber.numberWithInt(NSUnderlineStyleSingle));
    Inc(n);
  end;
  if tfsStrike in Styles then
  begin
    keys[n] := Pointer(NSStrikethroughStyleAttributeName);
    vals[n] := Pointer(NSNumber.numberWithInt(NSUnderlineStyleSingle));
    Inc(n);
  end;
  if LetterSpacing <> 0 then
  begin
    keys[n] := Pointer(NSKernAttributeName);
    vals[n] := Pointer(NSNumber.numberWithDouble(LetterSpacing));
    Inc(n);
  end;
  Result := NSDictionary.dictionaryWithObjects_forKeys_count(@vals[0], @keys[0], n);
end;

procedure TCocoaCanvas.FillRect(X, Y, W, H: Single; Color: TTina4Color);
begin
  NSColorOf(Color).setFill;
  NSRectFillUsingOperation(NSMakeRect(X, Y, W, H), NSCompositeSourceOver);
end;

procedure TCocoaCanvas.StrokeRect(X, Y, W, H, Thickness: Single; Color: TTina4Color);
var
  p: NSBezierPath;
begin
  NSColorOf(Color).setStroke;
  p := NSBezierPath.bezierPathWithRect(NSMakeRect(X + Thickness / 2, Y + Thickness / 2,
    W - Thickness, H - Thickness));
  p.setLineWidth(Thickness);
  p.stroke;
end;

procedure TCocoaCanvas.FillRoundRect(X, Y, W, H, Radius: Single; Color: TTina4Color);
begin
  // a corner radius can't exceed half the shorter side (pill = radius >= H/2)
  if Radius > W / 2 then Radius := W / 2;
  if Radius > H / 2 then Radius := H / 2;
  NSColorOf(Color).setFill;
  NSBezierPath.bezierPathWithRoundedRect_xRadius_yRadius(
    NSMakeRect(X, Y, W, H), Radius, Radius).fill;
end;

procedure TCocoaCanvas.StrokeRoundRect(X, Y, W, H, Radius, Thickness: Single; Color: TTina4Color);
var
  p: NSBezierPath;
begin
  if Radius > W / 2 then Radius := W / 2;
  if Radius > H / 2 then Radius := H / 2;
  NSColorOf(Color).setStroke;
  p := NSBezierPath.bezierPathWithRoundedRect_xRadius_yRadius(
    NSMakeRect(X + Thickness / 2, Y + Thickness / 2, W - Thickness, H - Thickness),
    Radius, Radius);
  p.setLineWidth(Thickness);
  p.stroke;
end;

function BuildNSGradient(const Colors: array of TTina4Color;
  const Positions: array of Single): NSGradient;
var
  arr: NSMutableArray;
  locs: array of Double;
  i, n: Integer;
begin
  n := Length(Colors);
  arr := NSMutableArray.arrayWithCapacity(n);
  SetLength(locs, n);
  for i := 0 to n - 1 do
  begin
    arr.addObject(NSColorOf(Colors[i]));
    if (i < Length(Positions)) and (Positions[i] >= 0) then locs[i] := Positions[i]
    else if n > 1 then locs[i] := i / (n - 1)
    else locs[i] := 0;
    if (i > 0) and (locs[i] < locs[i - 1]) then locs[i] := locs[i - 1]; // monotonic
  end;
  Result := NSGradient(NSGradient.alloc).initWithColors_atLocations_colorSpace(
    arr, @locs[0], NSColorSpace.sRGBColorSpace);
end;

procedure TCocoaCanvas.FillLinearGradient(X, Y, W, H, Radius, AngleDeg: Single;
  const Colors: array of TTina4Color; const Positions: array of Single);
var
  grad: NSGradient;
  path: NSBezierPath;
  a, dx, dy, gradLen, cx, cy: Double;
begin
  if Length(Colors) = 0 then Exit;
  if Radius > W / 2 then Radius := W / 2;
  if Radius > H / 2 then Radius := H / 2;
  grad := BuildNSGradient(Colors, Positions);
  if grad = nil then Exit;
  NSGraphicsContext.currentContext.saveGraphicsState;
  ClipPolygon(RoundRectPolygon(X, Y, W, H, Radius));   // clip the gradient to the box
  // CSS angle: 0=up, 90=right. Flipped view is y-down, matching CSS.
  a := AngleDeg * Pi / 180;
  dx := Sin(a); dy := -Cos(a);
  gradLen := Abs(W * Sin(a)) + Abs(H * Cos(a));
  cx := X + W / 2; cy := Y + H / 2;
  grad.drawFromPoint_toPoint_options(
    NSMakePoint(cx - dx * gradLen / 2, cy - dy * gradLen / 2),
    NSMakePoint(cx + dx * gradLen / 2, cy + dy * gradLen / 2), 0);
  NSGraphicsContext.currentContext.restoreGraphicsState;
  grad.release;
end;

procedure TCocoaCanvas.FillRadialGradient(X, Y, W, H, Radius: Single;
  const Colors: array of TTina4Color; const Positions: array of Single);
var
  grad: NSGradient;
  path: NSBezierPath;
begin
  if Length(Colors) = 0 then Exit;
  if Radius > W / 2 then Radius := W / 2;
  if Radius > H / 2 then Radius := H / 2;
  grad := BuildNSGradient(Colors, Positions);
  if grad = nil then Exit;
  NSGraphicsContext.currentContext.saveGraphicsState;
  path := NSBezierPath.bezierPathWithRoundedRect_xRadius_yRadius(
    NSMakeRect(X, Y, W, H), Radius, Radius);
  path.addClip;
  grad.drawInBezierPath_relativeCenterPosition(path, NSMakePoint(0, 0));
  NSGraphicsContext.currentContext.restoreGraphicsState;
  grad.release;
end;

procedure TCocoaCanvas.FillSoftShadow(X, Y, W, H, Radius, Blur: Single; Color: TTina4Color);
begin
  // Keep the rounded-rect shadow in the same RGBA compositor as other platforms.
  // The previous AppKit path parked the source shape 100000px offscreen and relied
  // on NSShadow to move its blur back into view. AppKit clips that offscreen source
  // in some window/snapshot contexts, making CSS box-shadow halos disappear (and
  // flicker as animated elements repaint through different clipping regions).
  inherited FillSoftShadow(X, Y, W, H, Radius, Blur, Color);
end;

procedure TCocoaCanvas.FillInsetShadow(X, Y, W, H, Radius, DX, DY, Blur, Spread: Single; Color: TTina4Color);
var clip, frame, hole: NSBezierPath; sh: NSShadow; ir, iw, ih: Single;
begin
  if Radius > W / 2 then Radius := W / 2;
  if Radius > H / 2 then Radius := H / 2;
  iw := W - 2 * Spread; ih := H - 2 * Spread;
  if (iw <= 0) or (ih <= 0) then Exit;   // spread swallows the box → all shadow (rare); skip
  NSGraphicsContext.currentContext.saveGraphicsState;
  // clip to the element's rounded rect — the inset shadow only shows inside it
  clip := NSBezierPath.bezierPathWithRoundedRect_xRadius_yRadius(NSMakeRect(X, Y, W, H), Radius, Radius);
  clip.addClip;
  sh := NSShadow(NSShadow.alloc.init).autorelease;
  sh.setShadowBlurRadius(Blur * 1.6);
  sh.setShadowOffset(NSMakeSize(0, 0));
  sh.setShadowColor(NSColorOf(Color));
  sh.set_;
  NSColorOf(Color).setFill;
  // frame = big outer rect MINUS the box (offset by DX,DY, inset by Spread), even-odd.
  // The solid frame hugs the box edges; its blur bleeds INWARD, and the clip keeps
  // only that inward bleed — a CSS inset shadow.
  frame := NSBezierPath.bezierPath;
  frame.appendBezierPathWithRect(NSMakeRect(X - W, Y - H, W * 3, H * 3));
  ir := Radius - Spread; if ir < 0 then ir := 0;
  hole := NSBezierPath.bezierPathWithRoundedRect_xRadius_yRadius(
    NSMakeRect(X + DX + Spread, Y + DY + Spread, iw, ih), ir, ir);
  frame.appendBezierPath(hole);
  frame.setWindingRule(NSEvenOddWindingRule);
  frame.fill;
  NSGraphicsContext.currentContext.restoreGraphicsState;
end;

procedure TCocoaCanvas.DrawLine(X1, Y1, X2, Y2, Thickness: Single; Color: TTina4Color);
var
  p: NSBezierPath;
begin
  NSColorOf(Color).setStroke;
  p := NSBezierPath.bezierPath;
  p.moveToPoint(NSMakePoint(X1, Y1));
  p.lineToPoint(NSMakePoint(X2, Y2));
  p.setLineWidth(Thickness);
  p.stroke;
end;

procedure TCocoaCanvas.StrokePolyline(const Pts: TTina4PointArray; Width: Single;
  Color: TTina4Color; Closed: Boolean);
var p: NSBezierPath; i: Integer;
begin
  if Length(Pts) < 2 then Exit;
  p := NSBezierPath.bezierPath;
  p.moveToPoint(NSMakePoint(Pts[0].X, Pts[0].Y));
  for i := 1 to High(Pts) do p.lineToPoint(NSMakePoint(Pts[i].X, Pts[i].Y));
  if Closed then p.closePath;
  p.setLineWidth(Width);
  p.setLineJoinStyle(NSRoundLineJoinStyle);
  p.setLineCapStyle(NSRoundLineCapStyle);
  NSColorOf(Color).setStroke;
  p.stroke;
end;

procedure TCocoaCanvas.FillPolygon(const Contours: array of TTina4PointArray;
  Color: TTina4Color; EvenOdd: Boolean);
var
  p: NSBezierPath;
  i, j: Integer;
begin
  p := NSBezierPath.bezierPath;
  for i := 0 to High(Contours) do
  begin
    if Length(Contours[i]) < 2 then Continue;
    p.moveToPoint(NSMakePoint(Contours[i][0].X, Contours[i][0].Y));
    for j := 1 to High(Contours[i]) do
      p.lineToPoint(NSMakePoint(Contours[i][j].X, Contours[i][j].Y));
    p.closePath;
  end;
  if EvenOdd then p.setWindingRule(NSEvenOddWindingRule)
  else p.setWindingRule(NSNonZeroWindingRule);
  NSColorOf(Color).setFill;
  p.fill;
end;

procedure TCocoaCanvas.DrawText(X, Y: Single; const Text: string; FontSize: Single;
  Styles: TTina4FontStyles; Color: TTina4Color);
var f: NSFont; sz: NSSize; extraTop: Single;
begin
  if Text = '' then Exit;
  // Layout places text by its TOP and expects the baseline at Y + ascender (what
  // MeasureText reports). But -drawAtPoint anchors the NSString LAYOUT box, whose
  // line height exceeds ascender+descender and puts that extra leading ABOVE the
  // ascent — so the glyph baseline lands ~leading px too low (a dot centred on the
  // line box then rides above the letters). Lift the draw point by that leading so
  // the painted baseline matches the measured ascender exactly.
  f := FontFor(FontSize, Styles);
  sz := NSStr(Text).sizeWithAttributes(AttrsFor(FontSize, Styles, Color));
  extraTop := sz.height - (f.ascender - f.descender);   // leading added above the ascent
  NSStr(Text).drawAtPoint_withAttributes(NSMakePoint(X, Y - extraTop),
    AttrsFor(FontSize, Styles, Color));
end;

function TCocoaCanvas.MeasureText(const Text: string; FontSize: Single;
  Styles: TTina4FontStyles): TTina4TextMetrics;
var
  sz: NSSize;
  f: NSFont;
begin
  f := FontFor(FontSize, Styles);
  sz := NSStr(Text).sizeWithAttributes(AttrsFor(FontSize, Styles, $FF000000));
  Result.Width := sz.width;
  Result.Ascent := f.ascender;
  Result.Descent := -f.descender;
  // ascent+descent, WITHOUT external leading (sz.height includes it) — so a
  // glyph centres in its line box instead of riding high next to a checkbox.
  Result.LineHeight := f.ascender - f.descender;
end;

procedure TCocoaCanvas.SetClip(X, Y, W, H: Single);
begin
  NSGraphicsContext.currentContext.saveGraphicsState;
  NSBezierPath.bezierPathWithRect(NSMakeRect(X, Y, W, H)).addClip;
end;

procedure TCocoaCanvas.ClearClip;
begin
  NSGraphicsContext.currentContext.restoreGraphicsState;
end;

procedure TCocoaCanvas.SaveState;
begin
  NSGraphicsContext.currentContext.saveGraphicsState;
end;

procedure TCocoaCanvas.RestoreState;
begin
  NSGraphicsContext.currentContext.restoreGraphicsState;
end;

procedure TCocoaCanvas.Translate(DX, DY: Single);
var t: NSAffineTransform;
begin
  t := NSAffineTransform.transform;
  t.translateXBy_yBy(DX, DY);
  t.concat;
end;

procedure TCocoaCanvas.Rotate(Degrees: Single);
var t: NSAffineTransform;
begin
  t := NSAffineTransform.transform;
  t.rotateByDegrees(Degrees);
  t.concat;
end;

procedure TCocoaCanvas.Scale(SX, SY: Single);
var t: NSAffineTransform;
begin
  t := NSAffineTransform.transform;
  t.scaleXBy_yBy(SX, SY);
  t.concat;
end;

procedure TCocoaCanvas.Skew(AngleXDeg, AngleYDeg: Single);
var t: NSAffineTransform; s: NSAffineTransformStruct; ax, ay: Double;
begin
  // CSS skew: x' = x + tan(ax)·y, y' = y + tan(ay)·x
  ax := AngleXDeg * Pi / 180; ay := AngleYDeg * Pi / 180;
  s.m11 := 1; s.m12 := Sin(ay) / Cos(ay);
  s.m21 := Sin(ax) / Cos(ax); s.m22 := 1;
  s.tX := 0; s.tY := 0;
  t := NSAffineTransform.transform;
  t.setTransformStruct(s);
  t.concat;
end;

procedure TCocoaCanvas.TransformMatrix(A, B, C, D, E, F: Single);
var t: NSAffineTransform; s: NSAffineTransformStruct;
begin
  // CSS matrix(a,b,c,d,e,f): [a c e / b d f / 0 0 1]
  s.m11 := A; s.m12 := B;
  s.m21 := C; s.m22 := D;
  s.tX := E;  s.tY := F;
  t := NSAffineTransform.transform;
  t.setTransformStruct(s);
  t.concat;
end;

procedure TCocoaCanvas.ClipPolygon(const Pts: TTina4PointArray);
var p: NSBezierPath; i: Integer;
begin
  if Length(Pts) < 3 then Exit; // degenerate: leave unclipped
  p := NSBezierPath.bezierPath;
  p.moveToPoint(NSMakePoint(Pts[0].X, Pts[0].Y));
  for i := 1 to High(Pts) do p.lineToPoint(NSMakePoint(Pts[i].X, Pts[i].Y));
  p.closePath;
  p.addClip; // intersects with the current clip; undone by RestoreState
end;

{ Rounded-rect clip. Self-saves like SetClip (paired with ClearClip's restore),
  then intersects the current clip with the rounded-rect path. }
procedure TCocoaCanvas.ClipRoundRect(X, Y, W, H, Radius: Single);
begin
  NSGraphicsContext.currentContext.saveGraphicsState;
  ClipPolygon(RoundRectPolygon(X, Y, W, H, Radius));
end;

{ ---- offscreen filter / blend compositing -------------------------------- }
{ The pixel math (filter chain, gradient mask, drop-shadow, 3D warp, half<->float,
  blend-mode mapping) lives in the portable Tina4Compositor unit and is shared
  with the iOS shell. Here we only bridge NSBitmapImageRep <-> a Single buffer. }

function CGBlendOf(const Mode: string): CGBlendMode;
begin
  Result := CGBlendMode(CGBlendForMode(LowerCase(Mode)));
end;

{ Decode a rep (8-bit or 16-bit float, pre-/non-premultiplied RGBA) into a planar
  premultiplied Single buffer, run the shared filter+mask chain, write it back. }
procedure ApplyFilterToRep(rep: NSBitmapImageRep; const Spec, MaskSpec: string; Scale: Single;
  MaskPix: PCardinalBuf = nil; MaskW: Integer = 0; MaskH: Integer = 0;
  DecodeCb: TMaskDecodeCb = nil);
var
  data: PByte; buf: PSingle;
  pw, ph, bpr, bps, n, i, o, so: Integer;
  rO, gO, bO, aO: Integer;                       // per-channel byte offsets in a pixel
  premult, isFloat, alphaFirst: Boolean;

  function ReadSample(byteOff: Integer): Single;
  begin
    if isFloat then Result := Half2Single(PWord(data + byteOff)^)
    else if bps = 2 then Result := PWord(data + byteOff)^ / 65535
    else Result := data[byteOff] / 255;
  end;
  procedure WriteSample(byteOff: Integer; v: Single);
  begin
    if v < 0 then v := 0; if v > 1 then v := 1;
    if isFloat then PWord(data + byteOff)^ := Single2Half(v)
    else if bps = 2 then PWord(data + byteOff)^ := Round(v * 65535)
    else data[byteOff] := Round(v * 255);
  end;

begin
  data := PByte(rep.bitmapData);
  pw := rep.pixelsWide; ph := rep.pixelsHigh; bpr := rep.bytesPerRow;
  if (data = nil) or (pw = 0) or (ph = 0) then Exit;
  isFloat := (rep.bitmapFormat and 4) <> 0;   // NSBitmapFormatFloatingPointSamples
  premult := (rep.bitmapFormat and 2) = 0;     // clear Nonpremultiplied bit
  bps := (rep.bitsPerPixel div 8) div 4;       // bytes per sample (1 or 2)
  // 16-bit samples come in two flavours: half-float (isFloat, from the raw capture) and
  // 16-bit unsigned integer — which is what bitmapImageRepByConvertingToColorSpace hands
  // back when normalising to sRGB (a 64bpp rep with the float flag CLEARED). ReadSample/
  // WriteSample dispatch on bps=2 for the integer case; without it the reads hit only the
  // low byte of each sample and the whole filter chain silently no-ops.
  // NSBitmapFormatAlphaFirst (bit 0): the rep is ARGB, not RGBA — CGImageForProposedRect
  // hands back whichever the display/OS prefers, and it flipped to alpha-first. Read and
  // write each channel at its real offset instead of assuming R,G,B,A order, or filters
  // (grayscale, blend, drop-shadow…) operate on the wrong channels.
  alphaFirst := (rep.bitmapFormat and 1) <> 0;
  if alphaFirst then
  begin aO := 0; rO := bps; gO := bps*2; bO := bps*3; end
  else
  begin rO := 0; gO := bps; bO := bps*2; aO := bps*3; end;
  n := pw * ph;
  GetMem(buf, n * 4 * SizeOf(Single));
  try
    for i := 0 to n - 1 do
    begin
      o := (i div pw) * bpr + (i mod pw) * bps * 4; so := i * 4;
      buf[so]   := ReadSample(o + rO); buf[so+1] := ReadSample(o + gO);
      buf[so+2] := ReadSample(o + bO); buf[so+3] := ReadSample(o + aO);
      if not premult then
      begin buf[so] := buf[so]*buf[so+3]; buf[so+1] := buf[so+1]*buf[so+3]; buf[so+2] := buf[so+2]*buf[so+3]; end;
    end;
    ApplyFilterChainF(PSingleBuf(buf), pw, ph, Spec, MaskSpec, Scale, MaskPix, MaskW, MaskH,
      False, DecodeCb);
    for i := 0 to n - 1 do
    begin
      o := (i div pw) * bpr + (i mod pw) * bps * 4; so := i * 4;
      if premult then
      begin
        WriteSample(o + rO, buf[so]); WriteSample(o + gO, buf[so+1]);
        WriteSample(o + bO, buf[so+2]); WriteSample(o + aO, buf[so+3]);
      end
      else
      begin
        if buf[so+3] > 0 then
        begin
          WriteSample(o + rO, buf[so]/buf[so+3]); WriteSample(o + gO, buf[so+1]/buf[so+3]);
          WriteSample(o + bO, buf[so+2]/buf[so+3]);
        end
        else begin WriteSample(o + rO, 0); WriteSample(o + gO, 0); WriteSample(o + bO, 0); end;
        WriteSample(o + aO, buf[so+3]);
      end;
    end;
  finally
    FreeMem(buf);
  end;
end;
{ mix-blend-mode in software (sRGB). CGContextSetBlendMode blends in the view's
  colour space — Display P3 on a wide-gamut Mac — which gives the wrong result
  (a blue×yellow multiply comes out muddy red, not teal). Both reps must be sRGB
  8-bit RGBA of equal size; `src` is overwritten with `src` blended over `bd`
  (backdrop treated as opaque — the common case). Returns False if it cannot run
  (float samples, size mismatch), so the caller falls back to the OS blend. }
function SoftBlendRepOver(src, bd: NSBitmapImageRep; const Mode: string): Boolean;
var
  sd, dd: PByte; sbpr, dbpr, pw, ph, bpw, bph, x, y, o, oo, sBps, dBps: Integer;
  sOff, dOff: array[0..3] of Integer; sPM, sFloat, dFloat: Boolean;
  sa, sr, sg, sb, br, bg, bb, rr, rg, rb: Single; blended: TTina4Color;

  { Read/write one channel sample at byteOff, honouring 8-bit, 16-bit unsigned
    (what bitmapImageRepByConvertingToColorSpace hands back on a wide-gamut Mac)
    and 16-bit half-float — the same dispatch ApplyFilterToRep uses. Without 16-bit
    support the blend bailed to the OS (P3-space) blend, turning blue×yellow muddy. }
  function RdS(p: PByte; byteOff, bps: Integer; flt: Boolean): Single;
  begin
    if flt then Result := Half2Single(PWord(p + byteOff)^)
    else if bps = 2 then Result := PWord(p + byteOff)^ / 65535
    else Result := p[byteOff] / 255;
  end;
  procedure WrS(p: PByte; byteOff, bps: Integer; flt: Boolean; v: Single);
  begin
    if v < 0 then v := 0; if v > 1 then v := 1;
    if flt then PWord(p + byteOff)^ := Single2Half(v)
    else if bps = 2 then PWord(p + byteOff)^ := Round(v * 65535)
    else p[byteOff] := Round(v * 255);
  end;
begin
  Result := False;
  if (src = nil) or (bd = nil) then Exit;
  sBps := (src.bitsPerPixel div 8) div 4;   // bytes per sample: 1 (8-bit) or 2 (16-bit)
  dBps := (bd.bitsPerPixel div 8) div 4;
  if (sBps < 1) or (dBps < 1) then Exit;     // not 4-channel RGBA — fall back
  pw := src.pixelsWide; ph := src.pixelsHigh;
  bpw := bd.pixelsWide; bph := bd.pixelsHigh;
  if (pw = 0) or (ph = 0) or (bpw = 0) or (bph = 0) then Exit;   // backdrop may be at a different scale
  sd := PByte(src.bitmapData); dd := PByte(bd.bitmapData);
  if (sd = nil) or (dd = nil) then Exit;
  sbpr := src.bytesPerRow; dbpr := bd.bytesPerRow;
  sFloat := (src.bitmapFormat and 4) <> 0;   // NSBitmapFormatFloatingPointSamples
  dFloat := (bd.bitmapFormat and 4) <> 0;
  // channel byte offsets = sample index × bytes-per-sample, honouring alpha-first
  if (src.bitmapFormat and 1) <> 0 then begin sOff[0]:=sBps;sOff[1]:=sBps*2;sOff[2]:=sBps*3;sOff[3]:=0; end
  else begin sOff[0]:=0;sOff[1]:=sBps;sOff[2]:=sBps*2;sOff[3]:=sBps*3; end;
  if (bd.bitmapFormat and 1) <> 0 then begin dOff[0]:=dBps;dOff[1]:=dBps*2;dOff[2]:=dBps*3;dOff[3]:=0; end
  else begin dOff[0]:=0;dOff[1]:=dBps;dOff[2]:=dBps*2;dOff[3]:=dBps*3; end;
  sPM := (src.bitmapFormat and 2) = 0;
  for y := 0 to ph - 1 do
    for x := 0 to pw - 1 do
    begin
      o := y*sbpr + x*4*sBps;
      oo := (y*bph div ph)*dbpr + (x*bpw div pw)*4*dBps;   // sample backdrop at matching position
      sr := RdS(sd,o+sOff[0],sBps,sFloat); sg := RdS(sd,o+sOff[1],sBps,sFloat);
      sb := RdS(sd,o+sOff[2],sBps,sFloat); sa := RdS(sd,o+sOff[3],sBps,sFloat);
      if sPM and (sa > 0) then begin sr:=sr/sa; sg:=sg/sa; sb:=sb/sa; end;
      br := RdS(dd,oo+dOff[0],dBps,dFloat); bg := RdS(dd,oo+dOff[1],dBps,dFloat); bb := RdS(dd,oo+dOff[2],dBps,dFloat);
      blended := BlendRGB(
        $FF000000 or (Round(sr*255) shl 16) or (Round(sg*255) shl 8) or Round(sb*255),
        $FF000000 or (Round(br*255) shl 16) or (Round(bg*255) shl 8) or Round(bb*255), Mode);
      // composite the blended colour over the backdrop by the source's coverage
      rr := sa*(((blended shr 16) and $FF)/255) + (1-sa)*br;
      rg := sa*(((blended shr 8)  and $FF)/255) + (1-sa)*bg;
      rb := sa*(( blended         and $FF)/255) + (1-sa)*bb;
      WrS(sd,o+sOff[0],sBps,sFloat,rr); WrS(sd,o+sOff[1],sBps,sFloat,rg);
      WrS(sd,o+sOff[2],sBps,sFloat,rb); WrS(sd,o+sOff[3],sBps,sFloat,1.0);  // opaque over opaque
    end;
  Result := True;
end;

function TCocoaCanvas.BeginLayer(X, Y, W, H, Pad: Single): Integer;
var img: NSImage; t: NSAffineTransform; ox, oy, bw, bh: Single; n: Integer;
begin
  ox := X - Pad; oy := Y - Pad; bw := W + 2 * Pad; bh := H + 2 * Pad;
  if (bw <= 0) or (bh <= 0) then Exit(-1);
  img := NSImage.alloc.initWithSize(NSMakeSize(bw, bh));
  img.lockFocusFlipped(True);           // top-left origin: text renders upright
  t := NSAffineTransform.transform;
  t.translateXBy_yBy(-ox, -oy);         // doc coords -> buffer coords
  t.concat;
  n := Length(FLayers);
  SetLength(FLayers, n + 1);
  FLayers[n].rep := nil;                 // rasterised on End
  FLayers[n].ctx := NSGraphicsContext(img);   // stash the NSImage in ctx slot
  FLayers[n].ox := ox; FLayers[n].oy := oy; FLayers[n].w := bw; FLayers[n].h := bh;
  Result := n;
end;

procedure TCocoaCanvas.EndLayerFiltered(Handle: Integer; const FilterSpec, BlendMode, MaskSpec: string);
var
  img: NSImage; rep, srgb, bdRep, srgbBd: NSBitmapImageRep;
  ox, oy, bw, bh, sc: Single;
  cg: CGContextRef; blendedOK: Boolean;
  mPix: TTina4Pixels; mW, mH: Integer; mPtr: PCardinalBuf;
begin
  if (Handle < 0) or (Handle > High(FLayers)) then Exit;
  img := NSImage(FLayers[Handle].ctx);
  ox := FLayers[Handle].ox; oy := FLayers[Handle].oy;
  bw := FLayers[Handle].w; bh := FLayers[Handle].h;
  img.unlockFocus;                       // restore the parent context
  // rasterise to an 8-bit pixel buffer via the image's CGImage (TIFFRepresentation
  // hands back 16-bit float samples, which we don't want to touch per-pixel)
  rep := NSBitmapImageRep(NSBitmapImageRep.alloc.initWithCGImage(
    img.CGImageForProposedRect_context_hints(nil, nil, nil)));
  if rep <> nil then
  begin
    // Normalise to sRGB before touching pixels. The CGImage carries the display's
    // colour space (Display P3 on a wide-gamut Mac), so a filter/blend computed on
    // its raw bytes operates on P3-encoded values and comes out wrong (e.g. a
    // grayscale blue lands too dark). Convert to sRGB so the maths matches CSS —
    // the same normalisation TCocoaShell.Snapshot does for the final PNG.
    srgb := NSBitmapImageRep(rep.bitmapImageRepByConvertingToColorSpace_renderingIntent(
      NSColorSpace.sRGBColorSpace, 0));
    if (srgb <> nil) and (srgb <> rep) then
    begin srgb.retain; rep.release; rep := srgb; end;
    if bw > 0 then sc := rep.pixelsWide / bw else sc := 1;
    if (FilterSpec <> '') or (MaskSpec <> '') then
    begin
      mPtr := nil; mW := 0; mH := 0;
      // decode a url() mask once so ApplyFilterToRep can stretch it over the layer
      if (Pos('url(', LowerCase(MaskSpec)) > 0) and
         DecodeMaskImage(MaskSpec, mW, mH, mPix) and (Length(mPix) > 0) then
        mPtr := PCardinalBuf(@mPix[0]);
      ApplyFilterToRep(rep, FilterSpec, MaskSpec, sc, mPtr, mW, mH, DecodeMaskImage);
    end;
    if BlendMode <> '' then
    begin
      // mix-blend-mode in sRGB: grab the backdrop under the layer, blend the
      // (already sRGB) source over it per-pixel via the shared BlendRGB, and draw
      // the result. CGContextSetBlendMode would blend in the view's P3 space and
      // give the wrong colour on a wide-gamut Mac.
      blendedOK := False;
      bdRep := NSBitmapImageRep(NSBitmapImageRep.alloc.initWithFocusedViewRect(NSMakeRect(ox, oy, bw, bh)));
      if bdRep <> nil then
      begin
        srgbBd := NSBitmapImageRep(bdRep.bitmapImageRepByConvertingToColorSpace_renderingIntent(
          NSColorSpace.sRGBColorSpace, 0));
        if (srgbBd <> nil) and (srgbBd <> bdRep) then begin srgbBd.retain; bdRep.release; bdRep := srgbBd; end;
        blendedOK := SoftBlendRepOver(rep, bdRep, LowerCase(BlendMode));
        bdRep.release;
      end;
      if blendedOK then
        rep.drawInRect_fromRect_operation_fraction_respectFlipped_hints(
          NSMakeRect(ox, oy, bw, bh), NSZeroRect, 2 {SourceOver}, 1.0, True, nil)
      else
      begin
        // fallback: the OS blend (P3-space) — the extra translate+scale keeps the
        // image upright in the flipped view context
        cg := CGContextRef(NSGraphicsContext.currentContext.CGContext);
        CGContextSaveGState(cg);
        CGContextSetBlendMode(cg, CGBlendOf(LowerCase(BlendMode)));
        CGContextTranslateCTM(cg, ox, oy + bh);
        CGContextScaleCTM(cg, 1, -1);
        CGContextDrawImage(cg, CGRectMake(0, 0, bw, bh), rep.CGImage);
        CGContextRestoreGState(cg);
      end;
    end
    else
      rep.drawInRect_fromRect_operation_fraction_respectFlipped_hints(
        NSMakeRect(ox, oy, bw, bh), NSZeroRect, 2 {SourceOver}, 1.0, True, nil);
    rep.release;
  end;
  img.release;
  SetLength(FLayers, Handle);            // pop
end;

procedure TCocoaCanvas.EndLayer3D(Handle: Integer; const Corners: array of Single);
var
  img: NSImage; srcRep, srgb: NSBitmapImageRep;
  src: PSingle; dst: PByte;
  pw, ph, bps, i, dpw, dph, sxi: Integer;
  chOff: array[0..3] of Integer;                 // R,G,B,A byte offsets within a pixel
  premult, isFloat, alphaFirst: Boolean; sdata: PByte; sbpr: Integer;
  bw, sc, minx, miny, maxx, maxy, a0: Single;
  o00: Integer;
  quad: array[0..7] of Single;
  cg, bmp: CGContextRef; cs: CGColorSpaceRef; cgimg: CGImageRef;
begin
  if (Handle < 0) or (Handle > High(FLayers)) then Exit;
  img := NSImage(FLayers[Handle].ctx);
  bw := FLayers[Handle].w;
  img.unlockFocus;
  srcRep := NSBitmapImageRep(NSBitmapImageRep.alloc.initWithCGImage(
    img.CGImageForProposedRect_context_hints(nil, nil, nil)));
  if srcRep = nil then begin img.release; SetLength(FLayers, Handle); Exit; end;
  // normalise to sRGB (the CGImage is in the display's space — P3 on wide-gamut)
  srgb := NSBitmapImageRep(srcRep.bitmapImageRepByConvertingToColorSpace_renderingIntent(
    NSColorSpace.sRGBColorSpace, 0));
  if (srgb <> nil) and (srgb <> srcRep) then begin srgb.retain; srcRep.release; srcRep := srgb; end;
  pw := srcRep.pixelsWide; ph := srcRep.pixelsHigh;
  if bw > 0 then sc := pw / bw else sc := 1;
  // decode the element texture into a premultiplied Single buffer
  sdata := PByte(srcRep.bitmapData); sbpr := srcRep.bytesPerRow;
  isFloat := (srcRep.bitmapFormat and 4) <> 0;
  premult := (srcRep.bitmapFormat and 2) = 0;
  alphaFirst := (srcRep.bitmapFormat and 1) <> 0;   // ARGB vs RGBA byte order
  bps := (srcRep.bitsPerPixel div 8) div 4;
  if alphaFirst then
  begin chOff[0] := bps; chOff[1] := bps*2; chOff[2] := bps*3; chOff[3] := 0; end
  else
  begin chOff[0] := 0; chOff[1] := bps; chOff[2] := bps*2; chOff[3] := bps*3; end;
  GetMem(src, pw * ph * 4 * SizeOf(Single));
  for i := 0 to pw * ph - 1 do
  begin
    o00 := (i div pw) * sbpr + (i mod pw) * bps * 4;
    for sxi := 0 to 3 do
      if isFloat then src[i*4+sxi] := Half2Single(PWord(sdata + o00 + chOff[sxi])^)
      else if bps = 2 then src[i*4+sxi] := PWord(sdata + o00 + chOff[sxi])^ / 65535  // 16-bit int (sRGB-converted rep)
      else src[i*4+sxi] := sdata[o00 + chOff[sxi]] / 255;
    if not premult then
    begin
      a0 := src[i*4+3];
      src[i*4] := src[i*4]*a0; src[i*4+1] := src[i*4+1]*a0; src[i*4+2] := src[i*4+2]*a0;
    end;
  end;
  // doc-space AABB of the projected quad
  minx := Corners[0]; maxx := Corners[0]; miny := Corners[1]; maxy := Corners[1];
  for i := 1 to 3 do
  begin
    if Corners[i*2]   < minx then minx := Corners[i*2];
    if Corners[i*2]   > maxx then maxx := Corners[i*2];
    if Corners[i*2+1] < miny then miny := Corners[i*2+1];
    if Corners[i*2+1] > maxy then maxy := Corners[i*2+1];
  end;
  dpw := Round((maxx - minx) * sc); dph := Round((maxy - miny) * sc);
  if (dpw <= 0) or (dph <= 0) then begin FreeMem(src); srcRep.release; img.release; SetLength(FLayers, Handle); Exit; end;
  // quad corners in device pixels relative to the AABB, then shared warp
  for i := 0 to 3 do
  begin quad[i*2] := (Corners[i*2] - minx) * sc; quad[i*2+1] := (Corners[i*2+1] - miny) * sc; end;
  GetMem(dst, dpw * dph * 4);
  FillChar(dst^, dpw * dph * 4, 0);
  WarpQuad(PSingleBuf(src), pw, ph, quad, dst, dpw, dph);
  // wrap dst in a CGImage and blit into the view context at the AABB
  cs := CGColorSpaceCreateDeviceRGB;
  bmp := CGBitmapContextCreate(dst, dpw, dph, 8, dpw*4, cs, kCGImageAlphaPremultipliedLast);
  if bmp <> nil then
  begin
    cgimg := CGBitmapContextCreateImage(bmp);
    cg := CGContextRef(NSGraphicsContext.currentContext.CGContext);
    CGContextSaveGState(cg);
    CGContextTranslateCTM(cg, minx, miny + (maxy - miny));
    CGContextScaleCTM(cg, 1, -1);
    CGContextDrawImage(cg, CGRectMake(0, 0, maxx - minx, maxy - miny), cgimg);
    CGContextRestoreGState(cg);
    CGImageRelease(cgimg);
    CGContextRelease(bmp);
  end;
  CGColorSpaceRelease(cs);
  FreeMem(dst); FreeMem(src);
  srcRep.release; img.release;
  SetLength(FLayers, Handle);
end;

procedure TCocoaCanvas.BackdropFilter(X, Y, W, H: Single; const FilterSpec: string);
var rep, srgb: NSBitmapImageRep; sc: Single;
begin
  if (W <= 0) or (H <= 0) or (FilterSpec = '') then Exit;
  // grab what has already been painted under the element from the focused view
  rep := NSBitmapImageRep(NSBitmapImageRep.alloc.initWithFocusedViewRect(NSMakeRect(X, Y, W, H)));
  if rep <> nil then
  begin
    // normalise to sRGB before filtering — the focused view is in the display's
    // colour space (P3 on wide-gamut), which would skew the filter maths
    srgb := NSBitmapImageRep(rep.bitmapImageRepByConvertingToColorSpace_renderingIntent(
      NSColorSpace.sRGBColorSpace, 0));
    if (srgb <> nil) and (srgb <> rep) then begin srgb.retain; rep.release; rep := srgb; end;
    if W > 0 then sc := rep.pixelsWide / W else sc := 1;
    ApplyFilterToRep(rep, FilterSpec, '', sc);
    rep.drawInRect_fromRect_operation_fraction_respectFlipped_hints(
      NSMakeRect(X, Y, W, H), NSZeroRect, 2 {SourceOver}, 1.0, True, nil);
    rep.release;
  end;
end;

{ TTina4View }

function TTina4View.isFlipped: ObjCBOOL;
begin
  Result := True; // top-left origin, matches HTML coordinates
end;

function TTina4View.acceptsFirstResponder: ObjCBOOL;
begin
  Result := True;
end;

{ Overlay a native AVPlayerView over each <video> box the engine laid out, and
  position it (screen points, scroll already applied). Reused across frames and
  torn down when the box is gone — the macOS twin of the iOS Tina4View path. }
procedure SyncCocoaVideos(host: NSView);
var
  n, i, flags: LongInt; x, y, w, h: Single; src: string;
  key: NSString; url: NSURL; player: AVPlayer; pv: AVPlayerView;
  live: NSMutableSet; keys: NSArray; k: LongWord;
  qp: AVQueuePlayer; item: AVPlayerItem; looper: AVPlayerLooper;
begin
  if GVideoViews = nil then GVideoViews := NSMutableDictionary.alloc.init;
  if GVideoLoopers = nil then GVideoLoopers := NSMutableDictionary.alloc.init;
  n := TinaEmbedCount;
  live := NSMutableSet.setWithCapacity(8);
  for i := 0 to n - 1 do
  begin
    if TinaEmbedKind(i) >= 2 then Continue;   // 0=video 1=audio; skip scanner(2)/3d(3)/camera-view(4)
    TinaEmbedRect(i, x, y, w, h);
    src := TinaEmbedSrc(i);
    if (w <= 0) or (h <= 0) or (src = '') then Continue;
    key := NSString.stringWithUTF8String(PChar(src));
    live.addObject(key);
    pv := AVPlayerView(GVideoViews.objectForKey(key));
    if pv = nil then
    begin
      url := NSURL.URLWithString(key);
      if url = nil then Continue;
      flags := TinaEmbedFlags(i);   // 1 controls·2 autoplay·4 loop·8 muted
      if (flags and 4) <> 0 then
      begin
        // `loop`: an AVQueuePlayer + AVPlayerLooper replays the item forever.
        // The looper must be retained (kept in GVideoLoopers) or it deallocs and
        // playback stops after one pass.
        qp := AVQueuePlayer.alloc.init;
        item := AVPlayerItem.playerItemWithURL(url);
        looper := AVPlayerLooper.playerLooperWithPlayer_templateItem(qp, item);
        GVideoLoopers.setObject_forKey(looper, key);
        player := qp;
      end
      else
        player := AVPlayer.playerWithURL(url);
      player.setMuted((flags and 8) <> 0);                    // `muted`
      pv := AVPlayerView(AVPlayerView.alloc).initWithFrame(NSMakeRect(x, y, w, h));
      pv.setPlayer(player);
      if (flags and 1) <> 0 then                              // `controls`
        pv.setControlsStyle(AVPlayerViewControlsStyleInline)
      else
        pv.setControlsStyle(AVPlayerViewControlsStyleNone);
      pv.setVideoGravity(AVLayerVideoGravityResizeAspect);
      host.addSubview(pv);
      GVideoViews.setObject_forKey(pv, key);
      if (flags and 2) <> 0 then player.play;                 // `autoplay`
    end
    else
      pv.setFrame(NSMakeRect(x, y, w, h));   // track scroll
  end;
  // remove players whose <video> is no longer laid out
  keys := GVideoViews.allKeys;
  if keys.count = 0 then Exit;      // NB: count is unsigned — never do count-1 at 0
  for k := 0 to keys.count - 1 do
  begin
    key := NSString(keys.objectAtIndex(k));
    if not live.containsObject(key) then
    begin
      pv := AVPlayerView(GVideoViews.objectForKey(key));
      if pv <> nil then
      begin
        if pv.player <> nil then pv.player.pause;
        pv.removeFromSuperview;
      end;
      GVideoViews.removeObjectForKey(key);
      if GVideoLoopers <> nil then GVideoLoopers.removeObjectForKey(key);   // drop the looper
    end;
  end;
end;

{ Overlay the OS's own web view (WKWebView — nothing is bundled) on each
  <iframe> content box the engine laid out. One view per element, keyed by
  TinaEmbedKey: it is repositioned every frame (scroll / re-layout), reloaded in
  place when its src changes, and removed when the element leaves the layout.
  The engine never renders web content itself — see plan/adr/0016. }
procedure SyncCocoaWebViews(host: NSView);
var
  n, i: LongInt; x, y, w, h: Single; src: string;
  key, nsrc, loaded: NSString; url: NSURL; wv: WKWebView;
  cfg: WKWebViewConfiguration; live: NSMutableSet; keys: NSArray; k: LongWord;
begin
  if GWebViews = nil then GWebViews := NSMutableDictionary.alloc.init;
  if GWebSrcs = nil then GWebSrcs := NSMutableDictionary.alloc.init;
  n := TinaEmbedCount;
  live := NSMutableSet.setWithCapacity(4);
  for i := 0 to n - 1 do
  begin
    if TinaEmbedKind(i) <> 5 then Continue;   // 5 = <iframe>
    TinaEmbedRect(i, x, y, w, h);
    if (w <= 0) or (h <= 0) then Continue;
    key := NSString.stringWithUTF8String(PChar(TinaEmbedKey(i)));
    live.addObject(key);
    wv := WKWebView(GWebViews.objectForKey(key));
    if wv = nil then
    begin
      cfg := WKWebViewConfiguration.alloc.init;
      wv := WKWebView(WKWebView.alloc).initWithFrame_configuration(NSMakeRect(x, y, w, h), cfg);
      cfg.release;
      host.addSubview(wv);
      GWebViews.setObject_forKey(wv, key);   // the dictionary + superview own it
      wv.release;
    end
    else
      wv.setFrame(NSMakeRect(x, y, w, h));   // track scroll / re-layout
    src := TinaEmbedSrc(i);
    if src = '' then src := 'about:blank';
    nsrc := NSString.stringWithUTF8String(PChar(src));
    loaded := NSString(GWebSrcs.objectForKey(key));
    if (loaded = nil) or not loaded.isEqualToString(nsrc) then
    begin
      GWebSrcs.setObject_forKey(nsrc, key);   // record even a bad URL: no retry loop
      url := NSURL.URLWithString(nsrc);
      if url <> nil then wv.loadRequest(NSURLRequest.requestWithURL(url));
    end;
  end;
  // remove web views whose <iframe> is no longer laid out
  keys := GWebViews.allKeys;
  if keys.count = 0 then Exit;      // NB: count is unsigned — never do count-1 at 0
  for k := 0 to keys.count - 1 do
  begin
    key := NSString(keys.objectAtIndex(k));
    if not live.containsObject(key) then
    begin
      wv := WKWebView(GWebViews.objectForKey(key));
      if wv <> nil then
      begin
        wv.stopLoading;
        wv.removeFromSuperview;
      end;
      GWebViews.removeObjectForKey(key);
      GWebSrcs.removeObjectForKey(key);
    end;
  end;
end;

var
  GCamSession: AVCaptureSession = nil;   // one camera at a time
  GCamEye: TCameraEye = nil;
  GCamView: NSView = nil;
  GCamId: string = '';
  GCamTried: string = '';                // asked and there was none: not again until the element goes

procedure TCameraEye.captureOutput_didOutput(output: AVCaptureOutput; buffer: Pointer;
  connection: AVCaptureConnection);
var img: Pointer;
begin
  img := CMSampleBufferGetImageBuffer(buffer);
  if img = nil then Exit;
  CVBufferRetain(img);
  if Latest <> nil then CVBufferRelease(Latest);
  Latest := img;
end;

procedure TCameraEye.dealloc;
begin
  if Latest <> nil then CVBufferRelease(Latest);
  inherited dealloc;
end;

procedure StopCocoaCamera;
begin
  if GCamSession <> nil then begin GCamSession.stopRunning; GCamSession.release; GCamSession := nil; end;
  if GCamView <> nil then begin GCamView.removeFromSuperview; GCamView.release; GCamView := nil; end;
  if GCamEye <> nil then begin GCamEye.release; GCamEye := nil; end;
  GCamId := '';
end;

{ Start the camera and put its preview over the element's box. The first time,
  macOS asks the person; a bundled app MUST say why in Info.plist
  (NSCameraUsageDescription) or the OS ends it. }
procedure StartCocoaCamera(host: NSView; const Id: string; Box: NSRect);
var dev: AVCaptureDevice; input: AVCaptureDeviceInput; output: AVCaptureVideoDataOutput;
    layer: AVCaptureVideoPreviewLayer; err: NSErrorPtr;
begin
  GCamTried := Id;
  dev := AVCaptureDevice.defaultDeviceWithMediaType(AVMediaTypeVideo);
  if dev = nil then Exit;
  err := nil;
  input := AVCaptureDeviceInput.deviceInputWithDevice_error(dev, err);
  if input = nil then Exit;                          // refused, or in use
  GCamSession := AVCaptureSession.alloc.init;
  if not GCamSession.canAddInput(input) then begin StopCocoaCamera; Exit; end;
  GCamSession.addInput(input);
  GCamEye := TCameraEye.alloc.init;
  output := AVCaptureVideoDataOutput.alloc.init;
  output.setAlwaysDiscardsLateVideoFrames(True);
  output.setSampleBufferDelegate_queue(AVCaptureVideoDataOutputSampleBufferDelegateProtocol(GCamEye), @_dispatch_main_q);
  if GCamSession.canAddOutput(output) then GCamSession.addOutput(output);
  output.release;
  GCamView := NSView(NSView.alloc).initWithFrame(Box);
  layer := AVCaptureVideoPreviewLayer.layerWithSession(GCamSession);
  layer.setVideoGravity(AVLayerVideoGravityResizeAspectFill);
  GCamView.setLayer(layer);
  GCamView.setWantsLayer(True);
  host.addSubview(GCamView);
  GCamId := Id;
  GCamSession.startRunning;
end;

procedure SyncCocoaCamera(host: NSView);
var i: Integer; x, y, w, h: Single; id: string; found: Boolean;
begin
  found := False;
  for i := 0 to TinaEmbedCount - 1 do
  begin
    if TinaEmbedKind(i) <> 4 then Continue;          // 4 = <camera-view>
    TinaEmbedRect(i, x, y, w, h);
    if (w <= 0) or (h <= 0) then Continue;
    found := True;
    id := TinaEmbedSrc(i); if id = '' then id := 'camera';
    if (GCamView <> nil) and (id <> GCamId) then StopCocoaCamera;
    if GCamView <> nil then GCamView.setFrame(NSMakeRect(x, y, w, h))
    else if GCamTried <> id then StartCocoaCamera(host, id, NSMakeRect(x, y, w, h));
    Break;
  end;
  if not found then begin GCamTried := ''; if GCamView <> nil then StopCocoaCamera; end;
end;

function TCocoaShell.GrabCameraFrame(const ElementId: string): TBytes;
var rep: NSBitmapImageRep; data: NSData; pool: NSAutoreleasePool;
begin
  Result := nil;
  if (GCamEye = nil) or (GCamEye.Latest = nil) or (ElementId <> GCamId) then Exit;
  if NSClassFromString(NSSTR('AVCapturePhotoOutput')) <> nil then      // before the person says yes the frames are black
    if AVCaptureDevice.authorizationStatusForMediaType(AVMediaTypeVideo) <> 3 then Exit;
  pool := NSAutoreleasePool.alloc.init;
  rep := NSBitmapImageRep(NSBitmapImageRep.alloc).initWithCamImage(TCamImage.imageWithCVImageBuffer(GCamEye.Latest));
  if rep <> nil then
  begin
    data := rep.representationUsingType_properties(NSJPEGFileType, nil);
    if (data <> nil) and (data.length > 0) then
    begin
      SetLength(Result, data.length);
      Move(data.bytes^, Result[0], data.length);
    end;
    rep.release;
  end;
  pool.drain;
end;

procedure TTina4View.drawRect(dirtyRect: NSRect);
var path: string;
begin
  if (shell <> nil) and Assigned(shell.OnPaint) then
    shell.OnPaint(shell.FCanvas, bounds.size.width, bounds.size.height);
  { A scripted/interactive snapshot request piggybacks on the normal paint.
    Clear the path first so the cacheDisplay re-entry into drawRect is a no-op. }
  if (shell <> nil) and (shell.SnapshotPath <> '') then
  begin
    path := shell.SnapshotPath;
    shell.SnapshotPath := '';
    shell.Snapshot(path);
  end;
  // native <video> overlays — only in a real window (skip headless snapshots)
  if window <> nil then
  begin
    SyncCocoaVideos(self);
    SyncCocoaWebViews(self);   // native <iframe> overlays (the OS web view)
    if (shell <> nil) and not shell.Headless then SyncCocoaCamera(self);   // <camera-view>
  end;
end;

procedure TTina4View.mouseDown(event: NSEvent);
var
  p: NSPoint;
begin
  p := convertPoint_fromView(event.locationInWindow, nil);
  if (shell <> nil) and Assigned(shell.OnMouseDown) then
    shell.OnMouseDown(p.x, p.y);
end;

procedure TTina4View.mouseUp(event: NSEvent);
var
  p: NSPoint;
begin
  p := convertPoint_fromView(event.locationInWindow, nil);
  if (shell <> nil) and Assigned(shell.OnMouseUp) then
    shell.OnMouseUp(p.x, p.y);
end;

procedure TTina4View.mouseMoved(event: NSEvent);
var
  p: NSPoint;
begin
  p := convertPoint_fromView(event.locationInWindow, nil);
  if (shell <> nil) and Assigned(shell.OnMouseMove) then
    shell.OnMouseMove(p.x, p.y);
end;

procedure TTina4View.mouseDragged(event: NSEvent);
var
  p: NSPoint;
begin
  p := convertPoint_fromView(event.locationInWindow, nil);
  if (shell <> nil) and Assigned(shell.OnMouseDrag) then
    shell.OnMouseDrag(p.x, p.y);
end;

procedure TTina4View.keyDown(event: NSEvent);
var
  chars: string;
  code: Integer;
  ns: NSString;
  cmd: Boolean;
begin
  cmd := (event.modifierFlags and NSCommandKeyMask) <> 0;
  // what the keys type (Option makes letters of its own); for Cmd+letter, the letter
  if cmd then ns := event.charactersIgnoringModifiers else ns := event.characters;
  if (ns <> nil) and (ns.length > 0) then chars := string(ns.UTF8String) else chars := '';
  // Cmd+C copies the current text selection to the pasteboard (via the hook)
  if ((event.modifierFlags and NSCommandKeyMask) <> 0) and (LowerCase(chars) = 'c') then
  begin
    TinaCopySelection;
    Exit;
  end;
  // Cmd+A selects all selectable text
  if ((event.modifierFlags and NSCommandKeyMask) <> 0) and (LowerCase(chars) = 'a') then
  begin
    if TinaSelectAll and (shell <> nil) then shell.Invalidate;
    Exit;
  end;
  // Cmd+V types what is on the pasteboard, at the caret
  if cmd and (LowerCase(chars) = 'v') then
  begin
    ns := NSPasteboard.generalPasteboard.stringForType(NSPasteboardTypeString);
    if ns <> nil then TinaInsert(string(ns.UTF8String));
    if shell <> nil then shell.Invalidate;
    Exit;
  end;
  // Shift+Enter is a new line even where Enter sends
  if (event.keyCode in [36, 76]) and ((event.modifierFlags and NSShiftKeyMask) <> 0) then
  begin
    TinaKey(13);
    if shell <> nil then shell.Invalidate;
    Exit;
  end;
  case event.keyCode of
    115:    code := TK_HOME;
    119:    code := TK_END;
    36, 76: code := TK_RETURN;
    51:     code := TK_BACKSPACE;
    48:     code := TK_TAB;
    53:     code := TK_ESCAPE;
    123:    code := TK_LEFT;
    124:    code := TK_RIGHT;
    125:    code := TK_DOWN;
    126:    code := TK_UP;
    117:    code := TK_DELETE;
  else
    code := TK_NONE;
  end;
  if cmd and (code = TK_LEFT) then code := TK_HOME;
  if cmd and (code = TK_RIGHT) then code := TK_END;
  if code <> TK_NONE then chars := ''
  else if cmd or ((chars <> '') and ((chars[1] < ' ') or (Pos(#$EF#$9C, chars) = 1))) then
    Exit;    // an unused shortcut, a control key, or a function key (U+F700..F73F)
  if (shell <> nil) and Assigned(shell.OnKeyDown) then
    shell.OnKeyDown(chars, code);
  // deliberately not calling inherited: avoids the system beep
end;

procedure TTina4View.windowWillClose(notification: NSNotification);
begin
  NSApp.terminate(nil);   // closing the window quits the app
end;

procedure TTina4View.scrollWheel(event: NSEvent);
var
  dx, dy: Single;
  p: NSPoint;
begin
  { Trackpads report pixel-precise deltas (with momentum events for free);
    wheel mice report lines — scale those up. The renderer owns scrolling,
    so all the OS supplies is deltas. }
  if event.hasPreciseScrollingDeltas then
  begin
    dx := event.scrollingDeltaX;
    dy := event.scrollingDeltaY;
  end
  else
  begin
    dx := event.deltaX * 24;
    dy := event.deltaY * 24;
  end;
  p := convertPoint_fromView(event.locationInWindow, nil);
  if (shell <> nil) and Assigned(shell.OnScroll) then
    shell.OnScroll(p.x, p.y, dx, dy);
end;

{ TCocoaShell }

destructor TCocoaShell.Destroy;
begin
  if FMeter <> nil then StopAudioMeter;                 // stop + release + rm temp
  if FRecorder <> nil then begin FRecorder.stop; FRecorder.release; FRecorder := nil; end;
  FCanvas.Free;
  inherited;
end;

procedure TCocoaShell.Initialize(Width, Height: Integer; const Title: string);
var
  rect: NSRect;
  pool: NSAutoreleasePool;
begin
  pool := NSAutoreleasePool.alloc.init;
  NSApplication.sharedApplication;
  NSApp.setActivationPolicy(NSApplicationActivationPolicyRegular);

  rect := NSMakeRect(0, 0, Width, Height);
  FWindow := NSWindow.alloc.initWithContentRect_styleMask_backing_defer(rect,
    NSTitledWindowMask or NSClosableWindowMask or NSMiniaturizableWindowMask or
    NSResizableWindowMask, NSBackingStoreBuffered, False);
  FWindow.setTitle(NSStr(Title));
  FWindow.center;

  FView := TTina4View.alloc.initWithFrame(rect);
  FView.shell := Self;
  FWindow.setContentView(FView);
  FWindow.setDelegate(NSWindowDelegateProtocol(FView));   // windowWillClose → quit
  FWindow.setAcceptsMouseMovedEvents(True);
  FWindow.makeFirstResponder(FView);

  FCanvas := TCocoaCanvas.Create;

  if Headless then
    // no Dock icon, no focus steal, window never ordered on screen
    NSApp.setActivationPolicy(NSApplicationActivationPolicyProhibited)
  else
  begin
    FWindow.makeKeyAndOrderFront(nil);
    NSApp.activateIgnoringOtherApps(True);
  end;
  pool.drain;
end;

procedure TCocoaShell.InstallMenu(const Title: string);
var bar, menu: NSMenu; item: NSMenuItem;

  function Add(Into: NSMenu; const Name, Key: string; Action: SEL): NSMenuItem;
  begin
    Result := NSMenuItem(NSMenuItem.alloc).initWithTitle_action_keyEquivalent(NSStr(Name), Action, NSStr(Key));
    Into.addItem(Result); Result.release;
  end;

begin
  bar := NSMenu(NSMenu.alloc).initWithTitle(NSStr(''));
  item := Add(bar, Title, '', nil);
  menu := NSMenu(NSMenu.alloc).initWithTitle(NSStr(Title));
  Add(menu, 'Hide ' + Title, 'h', objcselector('hide:'));
  Add(menu, 'Quit ' + Title, 'q', objcselector('terminate:'));
  item.setSubmenu(menu); menu.release;
  item := Add(bar, 'Window', '', nil);
  menu := NSMenu(NSMenu.alloc).initWithTitle(NSStr('Window'));
  Add(menu, 'Minimise', 'm', objcselector('performMiniaturize:'));
  Add(menu, 'Close', 'w', objcselector('performClose:'));
  item.setSubmenu(menu); menu.release;
  NSApp.setMainMenu(bar); bar.release;
end;

procedure TCocoaShell.Snapshot(const Path: string);
var
  rep, srgb: NSBitmapImageRep;
  png: NSData;
  pool: NSAutoreleasePool;
  sc: Double;
  pw, ph: Integer;
  csp: CGColorSpaceRef; cg: CGContextRef; cgimg: CGImageRef;
begin
  if FView = nil then Exit;
  pool := NSAutoreleasePool.alloc.init;
  // render the (flipped) view straight into an off-screen bitmap — no window
  // needs to be visible, so this works headless and never steals focus.
  // TINA4_SNAP_SCALE=1..4 sets the pixels per CSS px (store screenshots need
  // 3x for iPhone); unset, the bitmap follows the screen (2x on Retina).
  sc := StrToFloatDef(GetEnvironmentVariable('TINA4_SNAP_SCALE'), 0);
  rep := nil;
  if (sc >= 1) and (sc <= 4) then
  begin
    // draw the view into a bitmap context of the asked pixel size, scaled so
    // one CSS px covers sc pixels, then wrap the result as an image rep
    pw := Round(FView.bounds.size.width * sc); ph := Round(FView.bounds.size.height * sc);
    csp := CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    cg := CGBitmapContextCreate(nil, pw, ph, 8, pw * 4, csp,
      CGBitmapInfo(Cardinal(kCGImageAlphaPremultipliedLast) or Cardinal(kCGBitmapByteOrder32Big)));
    CGColorSpaceRelease(csp);
    if cg <> nil then
    begin
      CGContextScaleCTM(cg, sc, sc);
      FView.displayRectIgnoringOpacity_inContext(FView.bounds,
        NSGraphicsContext.graphicsContextWithGraphicsPort_flipped(cg, False));
      cgimg := CGBitmapContextCreateImage(cg);
      if cgimg <> nil then
      begin
        rep := NSBitmapImageRep(NSBitmapImageRep.alloc.initWithCGImage(cgimg));
        rep.autorelease;
        CGImageRelease(cgimg);
      end;
      CGContextRelease(cg);
    end;
  end;
  if rep = nil then
  begin
    rep := FView.bitmapImageRepForCachingDisplayInRect(FView.bounds);
    FView.cacheDisplayInRect_toBitmapImageRep(FView.bounds, rep);
  end;
  // On a wide-gamut (Display P3) screen the cached bitmap carries the display's
  // colour space, so a saved PNG is P3-tagged and its raw bytes are P3-encoded
  // (sRGB #ff0000 becomes ~#ea3323). Convert to sRGB so the PNG is portable and
  // byte-comparable against sRGB references (headless Chrome, goldens). No-op on
  // an sRGB screen. NSColorRenderingIntentDefault = 0.
  srgb := rep.bitmapImageRepByConvertingToColorSpace_renderingIntent(
    NSColorSpace.sRGBColorSpace, 0);
  if srgb <> nil then rep := srgb;
  png := rep.representationUsingType_properties(NSPNGFileType, nil);
  png.writeToFile_atomically(NSSTR(PAnsiChar(UTF8Encode(Path))), True);
  pool.drain;
end;

procedure TCocoaShell.Invalidate;
begin
  if FView <> nil then FView.setNeedsDisplay_(True);
end;

procedure TCocoaShell.Run;
begin
  NSApp.run;
end;

procedure TCocoaShell.Quit;
begin
  NSApp.terminate(nil);
end;

procedure TCocoaShell.SetTitle(const Title: string);
begin
  if FWindow <> nil then FWindow.setTitle(NSStr(Title));
end;

procedure TCocoaShell.SetAppIcon(const Path: string);
var img: NSImage;
begin
  if (Path = '') or (not FileExists(Path)) then Exit;
  img := NSImage(NSImage.alloc).initWithContentsOfFile(NSStr(Path));
  if img <> nil then
  begin
    NSApplication.sharedApplication.setApplicationIconImage(img);
    img.release;
  end;
end;

procedure TCocoaShell.SetCursor(C: TTina4Cursor);
var cur: NSCursor;
begin
  if C = FCursor then Exit;               // unchanged since last move — skip
  FCursor := C;
  if FCursorHidden and (C <> tcNone) then // leaving cursor:none — show it again
  begin NSCursor.unhide; FCursorHidden := False; end;
  case C of
    tcPointer:    cur := NSCursor.pointingHandCursor;
    tcText:       cur := NSCursor.IBeamCursor;
    tcMove,
    tcGrab:       cur := NSCursor.openHandCursor;
    tcGrabbing:   cur := NSCursor.closedHandCursor;
    tcCrosshair:  cur := NSCursor.crosshairCursor;
    tcNotAllowed: cur := NSCursor.operationNotAllowedCursor;
    tcColResize:  cur := NSCursor.resizeLeftRightCursor;
    tcRowResize:  cur := NSCursor.resizeUpDownCursor;
    tcNone:
      begin
        if not FCursorHidden then begin NSCursor.hide; FCursorHidden := True; end;
        Exit;
      end;
  else
    cur := NSCursor.arrowCursor;          // default / wait / help
  end;
  if cur <> nil then cur.set_;
end;

{ Post a Notification Center banner. AppleScript's `display notification` works
  from any process (a bundled app is not required), so we launch osascript with
  NSTask — non-blocking, no shell quoting (args are passed directly). }
procedure TCocoaShell.Notify(const Title, Body, Tag: string);
  function Esc(const S: string): string;   // escape for an AppleScript string literal
  begin
    Result := StringReplace(S, '\', '\\', [rfReplaceAll]);
    Result := StringReplace(Result, '"', '\"', [rfReplaceAll]);
  end;
var task: NSTask; args: NSMutableArray; script: string;
begin
  script := 'display notification "' + Esc(Body) + '" with title "' + Esc(Title) + '"';
  args := NSMutableArray.arrayWithCapacity(2);
  args.addObject(NSSTR('-e'));
  args.addObject(NSSTR(PAnsiChar(UTF8Encode(script))));
  task := NSTask.alloc.init;
  task.setLaunchPath(NSSTR('/usr/bin/osascript'));
  task.setArguments(args);
  try task.launch; except end;   // best-effort; never block the UI
  task.release;
end;

function TCocoaShell.FetchToFile(const Url, DestPath: string): Boolean;
var data: NSData;
begin
  Result := False;
  // Foundation handles TLS + redirects via its synchronous convenience API.
  data := NSData.dataWithContentsOfURL(NSURL.URLWithString(NSStr(Url)));
  if (data <> nil) and (data.length > 0) then
    Result := data.writeToFile_atomically(NSStr(DestPath), True);
end;

function TCocoaShell.PickFile: string;
var
  panel: NSOpenPanel;
begin
  Result := '';
  panel := NSOpenPanel.openPanel;
  panel.setCanChooseFiles(True);
  panel.setCanChooseDirectories(False);
  panel.setAllowsMultipleSelection(False);
  if panel.runModal = NSModalResponseOK then
    if panel.URLs.count > 0 then
      Result := string(NSURL(panel.URLs.objectAtIndex(0)).path.UTF8String);
end;

function TCocoaShell.PickFolder: string;
var
  panel: NSOpenPanel;
begin
  Result := '';
  panel := NSOpenPanel.openPanel;
  panel.setCanChooseFiles(False);
  panel.setCanChooseDirectories(True);   // the only difference from PickFile
  panel.setAllowsMultipleSelection(False);
  if panel.runModal = NSModalResponseOK then
    if panel.URLs.count > 0 then
      Result := string(NSURL(panel.URLs.objectAtIndex(0)).path.UTF8String);
end;

function TCocoaShell.CaptureCamera: string;
begin
  { A live AVFoundation capture session belongs in a dedicated camera shell
    unit (it needs an AVCaptureSession + preview layer + permission prompt).
    Until that lands, fall back to letting the user pick an image file so the
    <camera> element and its value pipeline work end to end. }
  Result := PickFile;
end;

function TCocoaShell.StartAudioCapture: Boolean;
{ Real mic capture via AVAudioRecorder → an AAC .m4a in the temp dir. macOS
  gates the mic through TCC: the FIRST record triggers the system prompt, and a
  bundled app MUST carry NSMicrophoneUsageDescription in Info.plist or the OS
  terminates it on access. If permission is denied, record_ returns False here
  and the <recorder> simply never arms (StartAudioCapture -> False). }
const
  kFmtAAC   = 1633772320;   // kAudioFormatMPEG4AAC ('aac ')
  kQualHigh = 96;           // AVAudioQualityHigh
var
  dir, fn: string;
  url: NSURL;
  settings: NSMutableDictionary;
  err: NSError;
begin
  Result := False;
  if FRecorder <> nil then Exit;                 // already recording
  dir := string(NSTemporaryDirectory.UTF8String);
  if (dir <> '') and (dir[Length(dir)] <> '/') then dir := dir + '/';
  fn := dir + 'tina4-rec-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '.m4a';
  url := NSURL.fileURLWithPath(NSStr(fn));
  settings := NSMutableDictionary.dictionary;
  settings.setObject_forKey(NSNumber.numberWithInt(kFmtAAC),   AVFormatIDKey);
  settings.setObject_forKey(NSNumber.numberWithDouble(44100),  AVSampleRateKey);
  settings.setObject_forKey(NSNumber.numberWithInt(1),         AVNumberOfChannelsKey);
  settings.setObject_forKey(NSNumber.numberWithInt(kQualHigh), AVEncoderAudioQualityKey);
  err := nil;
  FRecorder := AVAudioRecorder.alloc.initWithURL_settings_error(url, settings, @err);
  if (FRecorder = nil) or (err <> nil) then
  begin
    if FRecorder <> nil then begin FRecorder.release; FRecorder := nil; end;
    Exit;
  end;
  FRecorder.setMeteringEnabled(True);            // so AudioLevel reads during capture
  if not FRecorder.record_ then                  // mic denied / busy
  begin
    FRecorder.release; FRecorder := nil; Exit;
  end;
  FRecPath := fn;
  Result := True;
end;

function TCocoaShell.StartAudioMeter: Boolean;
{ A metering-only mic session: same AVAudioRecorder path as StartAudioCapture but
  with meteringEnabled and a throwaway file, so noise detection can read AudioLevel
  without the caller owning a recording. TCC-gated exactly like capture — the first
  arm triggers the mic prompt; denial returns False and callers read silence. }
const
  kFmtAAC = 1633772320; kQualHigh = 96;
var
  dir, fn: string; url: NSURL; settings: NSMutableDictionary; err: NSError;
begin
  Result := False;
  if FMeter <> nil then Exit(True);              // already armed
  dir := string(NSTemporaryDirectory.UTF8String);
  if (dir <> '') and (dir[Length(dir)] <> '/') then dir := dir + '/';
  fn := dir + 'tina4-meter-' + FormatDateTime('yyyymmdd-hhnnss', Now) + '.m4a';
  url := NSURL.fileURLWithPath(NSStr(fn));
  settings := NSMutableDictionary.dictionary;
  settings.setObject_forKey(NSNumber.numberWithInt(kFmtAAC),   AVFormatIDKey);
  settings.setObject_forKey(NSNumber.numberWithDouble(44100),  AVSampleRateKey);
  settings.setObject_forKey(NSNumber.numberWithInt(1),         AVNumberOfChannelsKey);
  settings.setObject_forKey(NSNumber.numberWithInt(kQualHigh), AVEncoderAudioQualityKey);
  err := nil;
  FMeter := AVAudioRecorder.alloc.initWithURL_settings_error(url, settings, @err);
  if (FMeter = nil) or (err <> nil) then
  begin
    if FMeter <> nil then begin FMeter.release; FMeter := nil; end;
    Exit;
  end;
  FMeter.setMeteringEnabled(True);
  if not FMeter.record_ then                     // mic denied / busy
  begin
    FMeter.release; FMeter := nil; Exit;
  end;
  FMeterPath := fn;
  Result := True;
end;

procedure TCocoaShell.StopAudioMeter;
begin
  if FMeter = nil then Exit;
  FMeter.stop;
  FMeter.release; FMeter := nil;
  if FMeterPath <> '' then
    NSFileManager.defaultManager.removeItemAtPath_error(NSStr(FMeterPath), nil);
  FMeterPath := '';
end;

function TCocoaShell.AudioLevel: Single;
{ Current input as RMS 0..1. averagePowerForChannel returns dBFS (-160..0);
  convert to linear amplitude 10^(dB/20). Reuse an active capture session if the
  caller never armed a separate meter. }
const
  Ln10over20 = 0.1151292546497023;   // ln(10)/20
var
  rec: AVAudioRecorder; p: Single;
begin
  Result := 0.0;
  rec := FMeter;
  if rec = nil then rec := FRecorder;
  if rec = nil then Exit;
  rec.updateMeters;
  p := rec.averagePowerForChannel(0);
  if p <= -60 then Exit;              // floor: treat <= -60 dBFS as silence
  Result := Exp(p * Ln10over20);
  if Result > 1.0 then Result := 1.0;
end;

function TCocoaShell.StopAudioCapture: string;
begin
  Result := '';
  if FRecorder = nil then Exit;
  FRecorder.stop;                                // flushes + closes the file
  Result := FRecPath;
  FRecorder.release; FRecorder := nil; FRecPath := '';
end;

{ <audio controls> playback for the engine-drawn control. AVAudioPlayer is a
  plain file/URL player — no video surface. Reloading only when the src changes
  lets a pause/resume keep its position. }
function TCocoaShell.AudioPlay(const Src: string): Boolean;
var url: NSURL; err: NSError;
begin
  Result := False;
  if Src = '' then Exit;
  if (FAudioPlayer <> nil) and (FAudioSrc = Src) then
  begin
    FAudioPlayer.play; Result := FAudioPlayer.isPlaying; Exit;   // resume in place
  end;
  if FAudioPlayer <> nil then begin FAudioPlayer.stop; FAudioPlayer.release; FAudioPlayer := nil; end;
  FAudioSrc := '';
  if (Length(Src) > 0) and (Src[1] = '/') then url := NSURL.fileURLWithPath(NSStr(Src))
  else url := NSURL.URLWithString(NSStr(Src));
  err := nil;
  FAudioPlayer := AVAudioPlayer.alloc.initWithContentsOfURL_error(url, @err);
  if (FAudioPlayer = nil) or (err <> nil) then
  begin
    if FAudioPlayer <> nil then begin FAudioPlayer.release; FAudioPlayer := nil; end;
    Exit;
  end;
  FAudioSrc := Src;
  FAudioPlayer.prepareToPlay;
  FAudioPlayer.play;
  Result := FAudioPlayer.isPlaying;
end;

procedure TCocoaShell.AudioPause;
begin
  if FAudioPlayer <> nil then FAudioPlayer.pause;
end;

function TCocoaShell.AudioProgress(out Playing: Boolean): Single;
var dur: Double;
begin
  Playing := False;
  Result := 0.0;
  if FAudioPlayer = nil then Exit;
  Playing := FAudioPlayer.isPlaying;
  dur := FAudioPlayer.duration;
  if dur < 0.001 then dur := 0.001;
  Result := FAudioPlayer.currentTime / dur;
  if Result < 0 then Result := 0; if Result > 1 then Result := 1;
end;

procedure TTina4Ticker.tick(t: NSTimer);
begin
  CheckSynchronize(0);
  if (shell <> nil) and Assigned(shell.OnTick) then
    shell.OnTick;
end;

procedure TCocoaShell.StartTicker(IntervalMs: Integer);
var
  ticker: TTina4Ticker;
begin
  ticker := TTina4Ticker.alloc.init;
  ticker.shell := Self;
  NSTimer.scheduledTimerWithTimeInterval_target_selector_userInfo_repeats(
    IntervalMs / 1000.0, ticker, objcselector('tick:'), nil, True);
end;

function TCocoaShell.GetMeasuringCanvas: TTina4Canvas;
begin
  if FCanvas = nil then FCanvas := TCocoaCanvas.Create;
  Result := FCanvas;
end;

finalization
  GFontAlias.Free;
end.

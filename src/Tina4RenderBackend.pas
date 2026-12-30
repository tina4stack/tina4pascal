unit Tina4RenderBackend;

{ Platform contract for the Tina4 native-pascal HTML renderer.
  See ARCHITECTURE.md: the layout/paint core talks ONLY to these
  abstract classes; each OS supplies a small shell implementing them.
  Coordinates are CSS pixels, origin top-left. Colors are $AARRGGBB. }

{$mode delphi}{$H+}

interface

uses SysUtils, Classes, Math, base64, Tina4WebP;

const
  { Handles at/above this are base-class RGBA images (pure-Pascal WebP decode),
    distinguishing them from a shell's native image handles. }
  WEBP_HANDLE_BASE = $40000000;

type
  TTina4Color = Cardinal; // $AARRGGBB
  TTina4Pixels = array of Cardinal;  // straight $AARRGGBB image pixels (mask decode)

  // tfsOverline has no native font attribute — the layer paints it manually,
  // so shells may ignore it in DrawText (they draw underline/strike natively).
  { tfsSmallCaps is a LAYOUT-LEVEL marker (font-variant:small-caps): the layout
    splits such a run into per-case sub-runs before painting, so canvases can
    ignore it — they never receive it on a real DrawText. }
  { tfsStretchC/E are LAYOUT markers (font-stretch condensed/expanded): the layout
    scales the run's advance and wraps its paint in a horizontal scale; canvases
    ignore them. }
  TTina4FontStyle = (tfsBold, tfsItalic, tfsUnderline, tfsStrike, tfsOverline,
                     tfsSmallCaps, tfsStretchC, tfsStretchE);
  TTina4FontStyles = set of TTina4FontStyle;

  TTina4TextMetrics = record
    Width: Single;
    Ascent: Single;   // baseline offset from top
    Descent: Single;
    LineHeight: Single;
  end;

  TTina4Point = record X, Y: Single; end;
  TTina4PointArray = array of TTina4Point;

  TTina4Measure = record
    Known: Boolean;
    Words, Family: string;
    Size, Spacing: Single;
    Styles_: TTina4FontStyles;
    Weight: Integer;
    Got: TTina4TextMetrics;
  end;

  TTina4Canvas = class
  private
    FMeasures: array of TTina4Measure;   // what Measure remembers
  public
    { Extra spacing between characters (CSS letter-spacing), applied by
      DrawText/MeasureText. Set around a run, reset to 0 after. }
    LetterSpacing: Single;
    { CSS font-family for the next DrawText/MeasureText — a family stack like
      "Gabarito, system-ui, sans-serif" or a registered @font-face name. Set
      around a run, reset to '' (system) after. Backends resolve the first
      family they can, incl. fonts registered via RegisterFont. }
    FontFamily: string;
    { CSS font-weight (100..900) for the next DrawText/MeasureText. 0 or 400 =
      normal. Set around a run, reset to 0 after. Backends combine it with the
      tfsBold style flag (bold ⇒ at least 700). }
    FontWeight: Integer;
    procedure FillRect(X, Y, W, H: Single; Color: TTina4Color); virtual; abstract;
    procedure StrokeRect(X, Y, W, H, Thickness: Single; Color: TTina4Color); virtual; abstract;
    { Rounded variants; default falls back to square corners so simple
      backends (headless/null) stay correct. }
    procedure FillRoundRect(X, Y, W, H, Radius: Single; Color: TTina4Color); virtual;
    procedure StrokeRoundRect(X, Y, W, H, Radius, Thickness: Single; Color: TTina4Color); virtual;
    { Gradient fills for CSS linear-/radial-gradient backgrounds. Colors[] +
      Positions[] (0..1, or <0 = auto/evenly-spaced) describe the stops; Radius
      rounds the box corners. AngleDeg is the CSS gradient angle (0=up,90=right).
      The base class approximates with a flat average-colour fill so headless and
      not-yet-updated shells still render something sensible. }
    procedure FillLinearGradient(X, Y, W, H, Radius, AngleDeg: Single;
      const Colors: array of TTina4Color; const Positions: array of Single); virtual;
    procedure FillRadialGradient(X, Y, W, H, Radius: Single;
      const Colors: array of TTina4Color; const Positions: array of Single); virtual;
    { Software gradient (conic sweep, or a repeating linear stripe pattern) rasterised
      per-pixel and blitted via DrawRGBA — for backends that can blit RGBA. Kind: 0
      linear (repeating when PeriodPx>0), 2 conic (AngleDeg = `from` angle). Positions
      are 0..1 (within one period for repeating). Falls back to a flat fill without RGBA. }
    procedure FillGradientSoft(X, Y, W, H, Radius, AngleDeg, PeriodPx: Single; Kind: Integer;
      const Colors: array of TTina4Color; const Positions: array of Single;
      const BlendMode: string = ''; BlendColor: TTina4Color = 0);
    { A soft (blurred) drop shadow for a rounded rect — CSS box-shadow. The base
      class draws a hard-edged rect so simple backends still show a shadow. }
    procedure FillSoftShadow(X, Y, W, H, Radius, Blur: Single; Color: TTina4Color); virtual;
    { CSS box-shadow with `inset`: a shadow cast INWARD from the box edges (offset
      DX,DY; blurred; grown inward by Spread), clipped to the rounded box. Painted
      after the background, under the border. Default: no-op — inset shadows simply
      don't show on backends that can't blur (a safe degrade). }
    procedure FillInsetShadow(X, Y, W, H, Radius, DX, DY, Blur, Spread: Single; Color: TTina4Color); virtual;
    { Pure-Pascal soft shadow (drop/inset) via an alpha box-blur blitted with
      DrawRGBA — the default FillSoftShadow/FillInsetShadow use it when SupportsRGBA. }
    procedure SoftwareShadow(X, Y, W, H, Radius, DX, DY, Blur, Spread: Single; Color: TTina4Color; Inset: Boolean);
    procedure DrawLine(X1, Y1, X2, Y2, Thickness: Single; Color: TTina4Color); virtual; abstract;
    { Stroke a connected polyline (device coords) with ROUND joins + caps — used
      by the canvas/Lottie path stroker so curved outlines are smooth. The base
      class falls back to independent line segments (visible joints); shells
      override with a native round-joined path stroke. }
    procedure StrokePolyline(const Pts: TTina4PointArray; Width: Single;
      Color: TTina4Color; Closed: Boolean); virtual;
    { Fills the area covered by one or more closed contours (device coords),
      used by the SVG painter for circles, polygons and path shapes. EvenOdd
      selects the even-odd rule; otherwise nonzero winding. The base class
      does a portable software scanline fill emitting 1px FillRect spans, so
      every backend works; shells may override for anti-aliasing. }
    procedure FillPolygon(const Contours: array of TTina4PointArray;
      Color: TTina4Color; EvenOdd: Boolean = False); virtual;
    { Draws text with (X,Y) as the TOP-LEFT of the text box. }
    procedure DrawText(X, Y: Single; const Text: string; FontSize: Single;
      Styles: TTina4FontStyles; Color: TTina4Color); virtual; abstract;
    function MeasureText(const Text: string; FontSize: Single;
      Styles: TTina4FontStyles): TTina4TextMetrics; virtual; abstract;
    { MeasureText, remembered: a layout asks for the same words again and again, and
      a system takes its time over each. Depends on FontFamily, FontWeight and LetterSpacing too.
      ForgetMeasures when a font may have changed under its name. }
    function Measure(const Text: string; FontSize: Single; Styles: TTina4FontStyles): TTina4TextMetrics;
    procedure ForgetMeasures;
    { Register a font (ttf/otf) under the CSS `Family` name so FontFamily can
      resolve it (for @font-face). `Src` is either a local file path or an
      http(s) URL — the shell fetches + disk-caches a URL the same way it does
      an <img>. Default: no-op (returns False); shells that can load fonts
      override. }
    function RegisterFont(const Family, Src: string): Boolean; virtual;
    procedure SetClip(X, Y, W, H: Single); virtual; abstract;
    procedure ClearClip; virtual; abstract;
    { Clip subsequent drawing to an arbitrary polygon (CSS clip-path; the core
      tessellates circle/ellipse/inset/polygon to points in box coords). Must be
      balanced by a SaveState/RestoreState pair. Default: no-op (no clipping —
      the element simply paints unclipped, a safe degrade). }
    procedure ClipPolygon(const Pts: TTina4PointArray); virtual;
    { Clip subsequent drawing to a rounded rectangle (border-radius: images, the
      background, and overflow:hidden subtrees). Self-saves like SetClip and is
      balanced by ClearClip. Default: rectangular SetClip (a safe degrade — the
      corners are square but content is still contained); backends that can clip
      to a path override it for true rounded corners. }
    procedure ClipRoundRect(X, Y, W, H, Radius: Single); virtual;
    { Transform stack for CSS transforms (rotate/scale). Default no-ops so
      simple/headless backends ignore them. Always balance Save/Restore. }
    procedure SaveState; virtual;
    procedure RestoreState; virtual;
    procedure Translate(DX, DY: Single); virtual;
    procedure Rotate(Degrees: Single); virtual;
    procedure Scale(SX, SY: Single); virtual;
    { Shear the coordinate system (CSS skew), angles in degrees. Default: no-op. }
    procedure Skew(AngleXDeg, AngleYDeg: Single); virtual;
    { Concatenate a 2D affine matrix (CSS matrix(a,b,c,d,e,f)). Default: no-op. }
    procedure TransformMatrix(A, B, C, D, E, F: Single); virtual;
    { Images: LoadImage fetches (http/https or local path) and decodes,
      returning a handle (-1 on failure) that stays valid until ForgetImage or
      the canvas ends; repeated calls with the same Src are cached. Default
      implementation supports nothing — backends override. }
    function LoadImage(const Src: string): Integer; virtual;
    { Lets go of the memory a loaded image takes. Its handle draws nothing from
      then on; the same Src loads afresh. Unknown ones are ignored. }
    procedure ForgetImage(const Src: string); virtual;
    function ImageSize(Handle: Integer; out W, H: Single): Boolean; virtual;
    procedure DrawImage(Handle: Integer; X, Y, W, H: Single); virtual;
    { Read a local text resource — an HTML partial for `<include src>`, a `.lang`
      file, etc. — resolved the same way a relative `<img src>` is: against the
      shell's bundle/asset base on mobile, else the process working dir. Returns
      False (and Text='') when the file is absent or unreadable. The default
      handles absolute + working-dir-relative paths; mobile shells override to
      prepend their asset base. }
    function ReadLocalFile(const Src: string; out Text: string): Boolean; virtual;
    { Decode an image `Src` (bare url/data:/file) to straight $AARRGGBB pixels.
      The base class handles WebP + data: URIs via DecodeToBaseStore; shells
      override to add their native decoders (PNG/JPEG). False = undecodable. }
    function DecodeImagePixels(const Src: string; out W, H: Integer;
      out Pix: TTina4Pixels): Boolean; virtual;
    { As DecodeImagePixels but takes a `url(...)` mask spec (for the compositor);
      a false return means the mask is skipped (a safe degrade). }
    function DecodeMaskImage(const Src: string; out W, H: Integer;
      out Pix: TTina4Pixels): Boolean; virtual;
    { Offscreen compositing for CSS filter / mix-blend-mode. BeginLayer redirects
      all subsequent drawing into an offscreen buffer covering the doc-space rect
      (X,Y,W,H) grown by Pad on every side (Pad gives blur/shadow room). It
      returns a layer handle, or -1 when the backend has no offscreen support —
      the caller then draws directly and the effect is skipped (a safe degrade).
      EndLayerFiltered pops the buffer, applies the CSS `filter` chain to its
      pixels, and composites it back onto the parent using BlendMode ('' / 'normal'
      = source-over). Nesting is a stack; always balance the Begin/End pair. }
    function BeginLayer(X, Y, W, H, Pad: Single): Integer; virtual;
    procedure EndLayerFiltered(Handle: Integer; const FilterSpec, BlendMode, MaskSpec: string); virtual;
    { CSS backdrop-filter: capture the already-painted pixels under the rect
      (X,Y,W,H), run the filter chain over them, and paint the result back — done
      BEFORE the element itself draws. Default: no-op (backend has no read-back). }
    procedure BackdropFilter(X, Y, W, H: Single; const FilterSpec: string); virtual;
    { Finish a layer begun for a 3D transform: map the captured element texture
      onto the projected quadrilateral. Corners is [x0,y0,x1,y1,x2,y2,x3,y3] in
      doc coords for the texture's TL, TR, BR, BL. Default: no-op (drops the
      layer), so backends without a warp show nothing rather than an unwarped
      copy — callers may prefer to skip the 3D path when BeginLayer returns -1. }
    procedure EndLayer3D(Handle: Integer; const Corners: array of Single); virtual;
    { Blit a raw $AARRGGBB pixel buffer (BW×BH, row-major, top-left origin,
      straight/non-premultiplied alpha) into the doc-space rect (DX,DY,DW,DH),
      scaling as needed. Lets the core render vector-heavy, time-driven content
      (e.g. a <lottie>) into an in-process software buffer (Tina4RasterCanvas) and
      hand the shell ONE composited image per frame instead of hundreds of small
      draw calls — decisive on Android where each call is a JNI round-trip. A
      backend advertises real support via SupportsRGBA; the default is a no-op, so
      the core keeps a direct-draw fallback for backends that don't implement it. }
    function SupportsRGBA: Boolean; virtual;
    procedure DrawRGBA(Buf: Pointer; BW, BH: Integer; DX, DY, DW, DH: Single); virtual;
    destructor Destroy; override;
  protected
    { Base-class pure-Pascal image store: decodes formats the shell's native
      loader can't (currently WebP) from a local file or data: URI, and renders
      them via the DrawRGBA contract. Shells fall back to this from LoadImage and
      delegate WEBP_HANDLE_BASE handles back here in ImageSize/DrawImage. Headless
      canvases (e.g. the PDF exporter) that override neither get WebP for free. }
    FBaseSrc: TStringList;                    // Src -> handle (in Objects)
    FBasePix: array of array of Cardinal;     // per-handle $AARRGGBB pixels
    FBaseW, FBaseH: array of Integer;
    FBaseCount: Integer;
    function DecodeToBaseStore(const Src: string): Integer;
  end;

  TTina4PaintEvent = procedure(Canvas: TTina4Canvas; Width, Height: Single) of object;
  TTina4MouseButtonEvent = procedure(X, Y: Single) of object;
  TTina4MouseMoveEvent = procedure(X, Y: Single) of object;
  { Scroll carries the cursor position so the app can route the delta to an
    inner scrollable box (overflow:auto) under the pointer. }
  TTina4ScrollEvent = procedure(X, Y, DeltaX, DeltaY: Single) of object;
  TTina4ResizeEvent = procedure(Width, Height: Single) of object;
  { Chars = printable text of the keystroke ('' for pure control keys).
    KeyCode = platform-neutral: use the TK_* constants below. }
  TTina4KeyEvent = procedure(const Chars: string; KeyCode: Integer) of object;
  TTina4TickEvent = procedure of object;

const
  TK_NONE = 0; TK_RETURN = 1; TK_BACKSPACE = 2; TK_TAB = 3; TK_ESCAPE = 4;
  TK_LEFT = 5; TK_RIGHT = 6; TK_UP = 7; TK_DOWN = 8; TK_DELETE = 9;
  TK_HOME = 10; TK_END = 11;

type
  { OS pointer shapes a shell can show for the CSS `cursor` property. Desktop
    shells map these to native cursors; touch shells ignore them. }
  TTina4Cursor = (tcDefault, tcPointer, tcText, tcMove, tcGrab, tcGrabbing,
    tcCrosshair, tcNotAllowed, tcColResize, tcRowResize, tcWait, tcHelp, tcNone);

  TTina4Shell = class
  public
    OnPaint: TTina4PaintEvent;
    OnMouseDown: TTina4MouseButtonEvent;
    OnMouseUp: TTina4MouseButtonEvent;
    OnMouseMove: TTina4MouseMoveEvent;
    OnMouseDrag: TTina4MouseMoveEvent;   // move with the primary button held
    OnScroll: TTina4ScrollEvent;
    OnResize: TTina4ResizeEvent;
    OnKeyDown: TTina4KeyEvent;
    OnTick: TTina4TickEvent;
    { Fire OnTick every IntervalMs on the UI thread (scripted drivers,
      caret blink, animations). Default: not supported. }
    procedure StartTicker(IntervalMs: Integer); virtual;
    procedure Initialize(Width, Height: Integer; const Title: string); virtual; abstract;
    procedure Invalidate; virtual; abstract;   // request repaint
    procedure Run; virtual; abstract;          // enter event loop
    procedure Quit; virtual; abstract;
    procedure SetTitle(const Title: string); virtual;
    { Set the OS pointer shape (CSS `cursor`). Default: no-op (touch shells). }
    procedure SetCursor(C: TTina4Cursor); virtual;
    { Post a local OS notification (Notification Center / toast / libnotify).
      Tag lets a later notification replace an earlier one with the same tag.
      Default: no-op; each desktop/mobile shell overrides with the native call. }
    procedure Notify(const Title, Body, Tag: string); virtual;
    { Fetch a URL synchronously and write the bytes to DestPath. Used to pull an
      external <link rel=stylesheet href> before the first layout (same idea as
      the font fetch). Returns True on success. Default: False (no network). }
    function FetchToFile(const Url, DestPath: string): Boolean; virtual;
    { Open the OS file picker; returns the chosen path or '' if cancelled.
      Default '' (no picker); backends override with the native dialog. }
    function PickFile: string; virtual;
    { Open the OS folder picker; returns the chosen directory or '' if cancelled.
      Default '' (no picker); backends override with the native directory dialog. }
    function PickFolder: string; virtual;
    { Capture one still image from the OS camera to a temp file; returns its
      path or '' if unavailable/cancelled. Default ''. }
    function CaptureCamera: string; virtual;
    { Microphone capture — the audio analogue of CaptureCamera, but stateful
      because a recording has a duration. StartAudioCapture begins recording to
      a temp file and returns True if it actually started (mic present +
      permission granted). StopAudioCapture stops and returns the recorded
      file's path (or '' on failure). A <recorder> tap toggles between the two.
      Default: no mic — StartAudioCapture False, StopAudioCapture '' — so a
      shell without audio-in degrades cleanly (the control just never arms). }
    function StartAudioCapture: Boolean; virtual;
    function StopAudioCapture: string; virtual;
    { Continuous microphone metering, decoupled from the record-to-file path
      above so noise detection can run without writing a file. StartAudioMeter
      arms the mic purely for level reads and returns True if it started (mic
      present + permission). StopAudioMeter disarms it. AudioLevel is the current
      input level as RMS 0.0..1.0 (0 = silence, 1 = full-scale), valid only while
      metering (or StartAudioCapture) is armed. Defaults: no mic — StartAudioMeter
      False, AudioLevel 0.0 — so a shell without audio-in reads permanent silence
      and callers degrade cleanly. }
    function StartAudioMeter: Boolean; virtual;
    procedure StopAudioMeter; virtual;
    function AudioLevel: Single; virtual;
    { <audio controls> playback — the engine draws the control (play/pause bar)
      and the host drives sound through these. AudioPlay starts or resumes Src
      (a file path or URL) and returns True if it is sounding; AudioPause pauses
      the current clip keeping its position; AudioProgress reports the elapsed
      fraction 0..1 and sets Playing to whether sound is still coming out (False
      once a clip ends). Defaults: silent — AudioPlay False, AudioProgress 0 /
      Playing False — so a shell with no audio out draws an idle control. }
    function AudioPlay(const Src: string): Boolean; virtual;
    procedure AudioPause; virtual;
    function AudioProgress(out Playing: Boolean): Single; virtual;
    { Live camera preview, the video analogue of the <video> overlay: the shell
      overlays a native preview layer over element ElementId's layout box.
      Facing is 'front' or 'back'. StartCameraPreview returns True if the camera
      started; StopCameraPreview tears it down. GrabCameraFrame returns the most
      recent frame as JPEG bytes (for streaming / motion / detection) or nil if
      none is available; it never blocks. Defaults: no camera — StartCameraPreview
      False, GrabCameraFrame nil — so a shell without a camera degrades cleanly
      (the <camera-view> just shows its placeholder box). }
    function StartCameraPreview(const ElementId, Facing: string): Boolean; virtual;
    procedure StopCameraPreview(const ElementId: string); virtual;
    function GrabCameraFrame(const ElementId: string): TBytes; virtual;
    { Ask the OS to keep audio/camera capture alive while the app is backgrounded
      or the screen is locked (a monitor set face-down). Returns True if granted.
      Reason is a short human string for any OS-required foreground-service
      notification. Default True on desktop (no such restriction); a mobile shell
      overrides to arm the real background mode / foreground service and returns
      whether the OS allowed it. }
    function BeginBackgroundCapture(const Reason: string): Boolean; virtual;
    procedure EndBackgroundCapture; virtual;
    { Text measurement outside a paint cycle (layout needs this). }
    function GetMeasuringCanvas: TTina4Canvas; virtual; abstract;
  end;

  { A decoupled notification hook: the host wires this to its shell's Notify, and
    the core (an HTML `notify.show` action or an SSE/WS handler) calls Tina4Notify
    without a shell reference. No-op until a host registers a handler. }
  TTina4NotifyProc = procedure(const Title, Body, Tag: string);

procedure Tina4SetNotifyHandler(P: TTina4NotifyProc);
procedure Tina4Notify(const Title, Body, Tag: string);

  { A decoupled link hook: the host wires this to its shell's URL opener, and the
    core calls Tina4InvokeLink when an <a href> is activated (tel:/mailto:/sms:/
    http(s):/geo: — the dialer, mail app, browser…). The core never opens a URL
    itself (stays OS-free); Tina4InvokeLink returns True only when a handler ran,
    so an unhandled anchor falls through to the app's own onclick logic. }
type
  TTina4LinkProc = procedure(const Href, Target: string);

procedure Tina4SetLinkHandler(P: TTina4LinkProc);
function Tina4InvokeLink(const Href, Target: string): Boolean;

  { A decoupled clipboard hook: the host wires this to its shell's OS clipboard
    (NSPasteboard, X11 CLIPBOARD, Win32, …) and the core calls Tina4SetClipboard
    to copy the current text selection. The core never touches the OS clipboard
    itself. Returns True only when a handler ran and the text was non-empty. }
type
  TTina4ClipboardProc = procedure(const Text: string);

procedure Tina4SetClipboardHandler(P: TTina4ClipboardProc);
function Tina4SetClipboard(const Text: string): Boolean;

type
  { Hooks to the shell's own dialogs and camera, for app code that has no shell
    reference. Each returns '' / nil when there is none, or it was cancelled. }
  TTina4PickProc  = function: string;
  TTina4FrameProc = function(const ElementId: string): TBytes;

procedure Tina4SetPickFileHandler(P: TTina4PickProc);
function Tina4PickFile: string;                                // the chosen file's whole path
procedure Tina4SetPickFolderHandler(P: TTina4PickProc);
function Tina4PickFolder: string;                              // the chosen folder's whole path
{ The newest picture from a live <camera-view id=ElementId>, as JPEG bytes. }
procedure Tina4SetCameraFrameHandler(P: TTina4FrameProc);
function Tina4CameraFrame(const ElementId: string): TBytes;

{ Remote-push registration: the shell hands the OS device token (APNs on iOS,
  Firebase Cloud Messaging (FCM) on Android) to the core, which forwards it to
  whatever the app wired - typically a POST to the Tina4 backend so the server
  can push to this device. Platform is 'ios' or 'android'. No-op until wired. }
type
  TTina4PushProc = procedure(const Platform, Token: string);

procedure Tina4SetPushTokenHandler(P: TTina4PushProc);
procedure Tina4PushToken(const Platform, Token: string);

{ Tessellate a rounded rectangle (border-box coords, y-down) to a closed polygon —
  the shared builder for ClipRoundRect overrides. Radius is clamped to half the
  shorter side (so 50% / 999px yield a pill or circle). }
function RoundRectPolygon(X, Y, W, H, Radius: Single): TTina4PointArray;
{ Per-corner variant (TL, TR, BR, BL) for asymmetric border-radius. }
function RoundRectPolygon4(X, Y, W, H, R0, R1, R2, R3: Single): TTina4PointArray;

{ Interpolate a multi-stop gradient colour at position t (0..1). Positions <0
  are auto-spread evenly. Shared by the soft-gradient fills and by the layout's
  background-clip:text per-glyph colouring. }
function GradSample(t: Single; const Colors: array of TTina4Color; const Positions: array of Single): TTina4Color;

{ Blend a source colour over an opaque backdrop with a CSS blend mode — separable
  (multiply/screen/overlay/darken/lighten/dodge/burn/hard-/soft-light/difference/
  exclusion) or the four non-separable modes (hue/saturation/color/luminosity).
  Alpha is taken from Src. Shared by background-blend-mode and the raster
  mix-blend-mode compositor. }
function BlendRGB(Src, Dst: TTina4Color; const Mode: string): TTina4Color;

{ Pull the inner URL out of a `url(...)` / `url("...")` mask-image spec ('' if
  none). Exposed so shells can reuse it in their DecodeMaskImage override. }
function ExtractMaskUrl(const Spec: string): string;

implementation

{ Per-corner rounded-rect → polygon. 6 segments per corner reads smooth at UI
  sizes. Each radius is clamped so adjacent corners never overlap a side. }
function RoundRectPolygon4(X, Y, W, H, R0, R1, R2, R3: Single): TTina4PointArray;
{ segments PER CORNER — adaptive: 6 reads smooth for small UI radii, but a full
  circle (large radius) needs more or it looks faceted (visible on the watch). }
var r, n, SEG: Integer; cr: array[0..3] of Single; mx: Single;
  procedure Clamp(var a, b: Single; limit: Single);
  var f: Single;
  begin if (a + b > limit) and (a + b > 0) then begin f := limit / (a + b); a := a * f; b := b * f; end; end;
  procedure Arc(cx, cy, rr, from, upto: Single);
  var j: Integer; ang: Single;
  begin
    for j := 0 to SEG do
    begin
      ang := from + (upto - from) * (j / SEG);
      Result[n].X := cx + rr * Cos(ang); Result[n].Y := cy + rr * Sin(ang); Inc(n);
    end;
  end;
begin
  cr[0] := R0; cr[1] := R1; cr[2] := R2; cr[3] := R3;
  for r := 0 to 3 do if cr[r] < 0 then cr[r] := 0;
  Clamp(cr[0], cr[1], W); Clamp(cr[3], cr[2], W);   // top / bottom edges
  Clamp(cr[0], cr[3], H); Clamp(cr[1], cr[2], H);   // left / right edges
  mx := cr[0];                                      // segments scale with the largest corner
  for r := 1 to 3 do if cr[r] > mx then mx := cr[r];
  SEG := Round(mx / 2.2); if SEG < 6 then SEG := 6; if SEG > 28 then SEG := 28;
  SetLength(Result, 4 * (SEG + 1)); n := 0;         // TL,TR,BR,BL; y-down → +sin downward
  Arc(X + W - cr[1], Y + cr[1],     cr[1], -Pi/2, 0);       // top-right
  Arc(X + W - cr[2], Y + H - cr[2], cr[2],  0,    Pi/2);    // bottom-right
  Arc(X + cr[3],     Y + H - cr[3], cr[3],  Pi/2, Pi);      // bottom-left
  Arc(X + cr[0],     Y + cr[0],     cr[0],  Pi,   3*Pi/2);  // top-left
end;

{ Rounded-rect → polygon (uniform radius). }
function RoundRectPolygon(X, Y, W, H, Radius: Single): TTina4PointArray;
begin
  Result := RoundRectPolygon4(X, Y, W, H, Radius, Radius, Radius, Radius);
end;

var GNotifyHook: TTina4NotifyProc = nil;
    GPushHook: TTina4PushProc = nil;
    GLinkHook: TTina4LinkProc = nil;
    GClipboardHook: TTina4ClipboardProc = nil;

procedure Tina4SetNotifyHandler(P: TTina4NotifyProc);
begin
  GNotifyHook := P;
end;

procedure Tina4Notify(const Title, Body, Tag: string);
begin
  if Assigned(GNotifyHook) then GNotifyHook(Title, Body, Tag);
end;

procedure Tina4SetLinkHandler(P: TTina4LinkProc);
begin
  GLinkHook := P;
end;

function Tina4InvokeLink(const Href, Target: string): Boolean;
begin
  Result := Assigned(GLinkHook) and (Trim(Href) <> '');
  if Result then GLinkHook(Href, Target);
end;

procedure Tina4SetClipboardHandler(P: TTina4ClipboardProc);
begin
  GClipboardHook := P;
end;

function Tina4SetClipboard(const Text: string): Boolean;
begin
  Result := Assigned(GClipboardHook) and (Text <> '');
  if Result then GClipboardHook(Text);
end;

var
  GPickHook: TTina4PickProc = nil;
  GPickFolderHook: TTina4PickProc = nil;
  GFrameHook: TTina4FrameProc = nil;

procedure Tina4SetPickFileHandler(P: TTina4PickProc);
begin
  GPickHook := P;
end;

function Tina4PickFile: string;
begin
  if Assigned(GPickHook) then Result := GPickHook() else Result := '';
end;

procedure Tina4SetPickFolderHandler(P: TTina4PickProc);
begin
  GPickFolderHook := P;
end;

function Tina4PickFolder: string;
begin
  if Assigned(GPickFolderHook) then Result := GPickFolderHook() else Result := '';
end;

procedure Tina4SetCameraFrameHandler(P: TTina4FrameProc);
begin
  GFrameHook := P;
end;

function Tina4CameraFrame(const ElementId: string): TBytes;
begin
  if Assigned(GFrameHook) then Result := GFrameHook(ElementId) else Result := nil;
end;

procedure Tina4SetPushTokenHandler(P: TTina4PushProc);
begin
  GPushHook := P;
end;

procedure Tina4PushToken(const Platform, Token: string);
begin
  if Assigned(GPushHook) then GPushHook(Platform, Token);
end;

procedure TTina4Shell.SetTitle(const Title: string);
begin
  // optional per shell
end;

procedure TTina4Shell.SetCursor(C: TTina4Cursor);
begin
  // optional per shell (desktop shells override with native cursors)
end;

procedure TTina4Shell.Notify(const Title, Body, Tag: string);
begin
  // optional per shell (desktop/mobile shells post a native notification)
end;

function TTina4Shell.FetchToFile(const Url, DestPath: string): Boolean;
begin
  Result := False;   // no network by default; desktop shells override
end;

procedure TTina4Shell.StartTicker(IntervalMs: Integer);
begin
  // optional per shell
end;

function TTina4Shell.PickFile: string;
begin
  Result := '';
end;

function TTina4Shell.PickFolder: string;
begin
  Result := '';
end;

function TTina4Shell.CaptureCamera: string;
begin
  Result := '';
end;

function TTina4Shell.StartAudioCapture: Boolean;
begin
  Result := False;
end;

function TTina4Shell.StopAudioCapture: string;
begin
  Result := '';
end;

function TTina4Shell.StartAudioMeter: Boolean;
begin
  Result := False;
end;

procedure TTina4Shell.StopAudioMeter;
begin
  // optional per shell
end;

function TTina4Shell.AudioLevel: Single;
begin
  Result := 0.0;
end;

function TTina4Shell.AudioPlay(const Src: string): Boolean;
begin
  Result := False;
end;

procedure TTina4Shell.AudioPause;
begin
  // optional per shell
end;

function TTina4Shell.AudioProgress(out Playing: Boolean): Single;
begin
  Playing := False;
  Result := 0.0;
end;

function TTina4Shell.StartCameraPreview(const ElementId, Facing: string): Boolean;
begin
  Result := False;
end;

procedure TTina4Shell.StopCameraPreview(const ElementId: string);
begin
  // optional per shell
end;

function TTina4Shell.GrabCameraFrame(const ElementId: string): TBytes;
begin
  Result := nil;
end;

function TTina4Shell.BeginBackgroundCapture(const Reason: string): Boolean;
begin
  Result := True;   // desktop: nothing to arm
end;

procedure TTina4Shell.EndBackgroundCapture;
begin
  // optional per shell
end;

procedure TTina4Canvas.StrokePolyline(const Pts: TTina4PointArray; Width: Single;
  Color: TTina4Color; Closed: Boolean);
var i: Integer;
begin
  if Length(Pts) < 2 then Exit;
  for i := 0 to High(Pts) - 1 do
    DrawLine(Pts[i].X, Pts[i].Y, Pts[i + 1].X, Pts[i + 1].Y, Width, Color);
  if Closed then
    DrawLine(Pts[High(Pts)].X, Pts[High(Pts)].Y, Pts[0].X, Pts[0].Y, Width, Color);
end;

procedure TTina4Canvas.FillPolygon(const Contours: array of TTina4PointArray;
  Color: TTina4Color; EvenOdd: Boolean);
var
  fMinY, fMaxY, yc, xI, tmpX: Single;
  minY, maxY, y, i, j, n, cnt, wind, tmpW: Integer;
  xs: array of Single;
  ws: array of Integer;   // edge winding: +1 down, -1 up
  a, b: TTina4Point;
begin
  fMinY := 1e30; fMaxY := -1e30;
  for i := 0 to High(Contours) do
    for j := 0 to High(Contours[i]) do
    begin
      if Contours[i][j].Y < fMinY then fMinY := Contours[i][j].Y;
      if Contours[i][j].Y > fMaxY then fMaxY := Contours[i][j].Y;
    end;
  if fMaxY <= fMinY then Exit;
  minY := Trunc(fMinY); maxY := Trunc(fMaxY) + 1;

  for y := minY to maxY do
  begin
    yc := y + 0.5;
    cnt := 0; SetLength(xs, 0); SetLength(ws, 0);
    for i := 0 to High(Contours) do
    begin
      n := Length(Contours[i]);
      if n < 2 then Continue;
      for j := 0 to n - 1 do
      begin
        a := Contours[i][j];
        b := Contours[i][(j + 1) mod n];
        if a.Y = b.Y then Continue;               // horizontal: no crossing
        if (a.Y <= yc) and (b.Y > yc) then
        begin
          xI := a.X + (yc - a.Y) / (b.Y - a.Y) * (b.X - a.X);
          SetLength(xs, cnt + 1); SetLength(ws, cnt + 1);
          xs[cnt] := xI; ws[cnt] := 1; Inc(cnt);
        end
        else if (b.Y <= yc) and (a.Y > yc) then
        begin
          xI := a.X + (yc - a.Y) / (b.Y - a.Y) * (b.X - a.X);
          SetLength(xs, cnt + 1); SetLength(ws, cnt + 1);
          xs[cnt] := xI; ws[cnt] := -1; Inc(cnt);
        end;
      end;
    end;
    if cnt < 2 then Continue;
    // insertion sort intersections (and winding) by x
    for i := 1 to cnt - 1 do
    begin
      tmpX := xs[i]; tmpW := ws[i]; j := i - 1;
      while (j >= 0) and (xs[j] > tmpX) do
      begin
        xs[j + 1] := xs[j]; ws[j + 1] := ws[j]; Dec(j);
      end;
      xs[j + 1] := tmpX; ws[j + 1] := tmpW;
    end;

    if EvenOdd then
    begin
      i := 0;
      while i + 1 < cnt do
      begin
        if xs[i + 1] > xs[i] then
          FillRect(xs[i], y, xs[i + 1] - xs[i], 1, Color);
        Inc(i, 2);
      end;
    end
    else
    begin
      wind := 0;
      for i := 0 to cnt - 2 do
      begin
        wind := wind + ws[i];
        if (wind <> 0) and (xs[i + 1] > xs[i]) then
          FillRect(xs[i], y, xs[i + 1] - xs[i], 1, Color);
      end;
    end;
  end;
end;

procedure TTina4Canvas.FillRoundRect(X, Y, W, H, Radius: Single; Color: TTina4Color);
begin
  FillRect(X, Y, W, H, Color);
end;

procedure TTina4Canvas.StrokeRoundRect(X, Y, W, H, Radius, Thickness: Single; Color: TTina4Color);
begin
  StrokeRect(X, Y, W, H, Thickness, Color);
end;

{ Average a stop list into one colour (per-channel mean over alpha, R, G, B). }
function AvgStops(const Colors: array of TTina4Color): TTina4Color;
var i, n: Integer; a, r, g, b: Integer;
begin
  n := Length(Colors);
  if n = 0 then Exit($00000000);
  a := 0; r := 0; g := 0; b := 0;
  for i := 0 to n - 1 do
  begin
    a := a + Integer((Colors[i] shr 24) and $FF);
    r := r + Integer((Colors[i] shr 16) and $FF);
    g := g + Integer((Colors[i] shr 8) and $FF);
    b := b + Integer(Colors[i] and $FF);
  end;
  Result := (Cardinal(a div n) shl 24) or (Cardinal(r div n) shl 16) or
            (Cardinal(g div n) shl 8) or Cardinal(b div n);
end;

{ Resolve the CSS stop offsets into a monotonic 0..1 location array — the same
  rule the Cocoa/iOS shells use: an explicit Positions[i] >= 0 wins, otherwise
  the stop is spread evenly, and each location is clamped up to its predecessor
  so the list never runs backwards. }
procedure BuildStopLocs(const Colors: array of TTina4Color;
  const Positions: array of Single; out Locs: array of Single);
var i, n: Integer;
begin
  n := Length(Colors);
  for i := 0 to n - 1 do
  begin
    if (i < Length(Positions)) and (Positions[i] >= 0) then Locs[i] := Positions[i]
    else if n > 1 then Locs[i] := i / (n - 1)
    else Locs[i] := 0;
    if (i > 0) and (Locs[i] < Locs[i - 1]) then Locs[i] := Locs[i - 1];
  end;
end;

{ Straight (non-premultiplied) RGBA lerp of the stop list at parameter t (0..1).
  A fully transparent stop (alpha 0, e.g. the CSS `transparent` keyword, which is
  rgba(0,0,0,0)) would otherwise drag the colour toward black across the fade;
  since the portable path paints opaque (see note on FillLinearGradient), we
  borrow the opposite stop's RGB for a zero-alpha endpoint so `pink→transparent`
  fades pink→pink rather than pink→black. }
function SampleStops(t: Single; const Colors: array of TTina4Color;
  const Locs: array of Single): TTina4Color;
var i, n: Integer; f: Single; c0, c1: TTina4Color;
    r0, g0, b0, r1, g1, b1, a0, a1: Integer; r, g, b: Integer;
begin
  n := Length(Colors);
  if n = 0 then Exit($00000000);
  if n = 1 then Exit(Colors[0]);
  if t <= Locs[0] then Exit(Colors[0]);
  if t >= Locs[n - 1] then Exit(Colors[n - 1]);
  i := 0;
  while (i < n - 1) and (t > Locs[i + 1]) do Inc(i);
  c0 := Colors[i]; c1 := Colors[i + 1];
  if Locs[i + 1] > Locs[i] then f := (t - Locs[i]) / (Locs[i + 1] - Locs[i]) else f := 0;
  a0 := (c0 shr 24) and $FF; r0 := (c0 shr 16) and $FF; g0 := (c0 shr 8) and $FF; b0 := c0 and $FF;
  a1 := (c1 shr 24) and $FF; r1 := (c1 shr 16) and $FF; g1 := (c1 shr 8) and $FF; b1 := c1 and $FF;
  if (a0 = 0) and (a1 <> 0) then begin r0 := r1; g0 := g1; b0 := b1; end
  else if (a1 = 0) and (a0 <> 0) then begin r1 := r0; g1 := g0; b1 := b0; end;
  r := r0 + Round((r1 - r0) * f);
  g := g0 + Round((g1 - g0) * f);
  b := b0 + Round((b1 - b0) * f);
  Result := $FF000000 or (Cardinal(r) shl 16) or (Cardinal(g) shl 8) or Cardinal(b);
end;

{ Portable software gradient: rasterises the box scanline by scanline, coalescing
  equal-colour runs into single FillRect spans, so every backend that can fill a
  rect (GDI, headless, Android) gets real linear/radial gradients through the
  contract — Cocoa/iOS still override with the native GPU path. Rounded corners
  are honoured by insetting each scanline to the corner arc. Kind: 0=linear (CSS
  angle 0=up, 90=right), 1=radial (centred, farthest-corner). Opaque in this path
  (GDI has no per-pixel alpha in v1); semi-transparent stops don't blend the
  backdrop. }
procedure SoftGradientFill(C: TTina4Canvas; Kind: Integer;
  X, Y, W, H, Radius, AngleDeg: Single;
  const Colors: array of TTina4Color; const Positions: array of Single);
var
  locs: array of Single;
  n, y0, y1, py, px, x0, x1, runStart: Integer;
  r, cx, cy, dxu, dyu, gradLen, rad, a, yc, dEdge, dTop, dBot, inset, xl, xr, t, proj: Single;
  col, runCol: TTina4Color;
begin
  n := Length(Colors);
  if (n = 0) or (W <= 0) or (H <= 0) then Exit;
  SetLength(locs, n);
  BuildStopLocs(Colors, Positions, locs);

  r := Radius;
  if r > W / 2 then r := W / 2;
  if r > H / 2 then r := H / 2;
  if r < 0 then r := 0;

  cx := X + W / 2; cy := Y + H / 2;
  a := AngleDeg * Pi / 180;
  dxu := Sin(a); dyu := -Cos(a);
  gradLen := Abs(W * Sin(a)) + Abs(H * Cos(a));
  if gradLen <= 0 then gradLen := 1;
  rad := Sqrt((W / 2) * (W / 2) + (H / 2) * (H / 2));
  if rad <= 0 then rad := 1;

  y0 := Round(Y); y1 := Round(Y + H) - 1;
  for py := y0 to y1 do
  begin
    yc := py + 0.5;
    // rounded-corner inset for this scanline
    inset := 0;
    if r > 0 then
    begin
      dTop := yc - Y; dBot := (Y + H) - yc;
      if dTop < dBot then dEdge := dTop else dEdge := dBot;
      if dEdge < r then inset := r - Sqrt(Abs(r * r - (r - dEdge) * (r - dEdge)));
    end;
    xl := X + inset; xr := X + W - inset;
    x0 := Round(xl); x1 := Round(xr) - 1;
    if x1 < x0 then Continue;

    runStart := x0;
    runCol := 0;
    for px := x0 to x1 do
    begin
      if Kind = 0 then
      begin
        proj := (px + 0.5 - cx) * dxu + (yc - cy) * dyu;
        t := (proj + gradLen / 2) / gradLen;
      end
      else
        t := Sqrt((px + 0.5 - cx) * (px + 0.5 - cx) + (yc - cy) * (yc - cy)) / rad;
      if t < 0 then t := 0 else if t > 1 then t := 1;
      col := SampleStops(t, Colors, locs);
      if px = x0 then begin runStart := px; runCol := col; end
      else if col <> runCol then
      begin
        C.FillRect(runStart, py, px - runStart, 1, runCol);
        runStart := px; runCol := col;
      end;
    end;
    C.FillRect(runStart, py, x1 + 1 - runStart, 1, runCol);
  end;
end;

procedure TTina4Canvas.FillLinearGradient(X, Y, W, H, Radius, AngleDeg: Single;
  const Colors: array of TTina4Color; const Positions: array of Single);
begin
  SoftGradientFill(Self, 0, X, Y, W, H, Radius, AngleDeg, Colors, Positions);
end;

procedure TTina4Canvas.FillRadialGradient(X, Y, W, H, Radius: Single;
  const Colors: array of TTina4Color; const Positions: array of Single);
begin
  SoftGradientFill(Self, 1, X, Y, W, H, Radius, 0, Colors, Positions);
end;

{ Signed distance from point (px,py) to a rounded rect centred at (cx,cy) with
  half-extents (hw,hh) and corner radius rad. <0 inside. }
function RRectSDF(px, py, cx, cy, hw, hh, rad: Single): Single;
var qx, qy, ax, ay: Single;
begin
  qx := Abs(px - cx) - (hw - rad); qy := Abs(py - cy) - (hh - rad);
  ax := qx; if ax < 0 then ax := 0; ay := qy; if ay < 0 then ay := 0;
  Result := Sqrt(ax * ax + ay * ay) + Min(Max(qx, qy), 0) - rad;
end;

{ Separable 3-pass box blur of an 8-bit alpha buffer → approximates a Gaussian. }
procedure BoxBlurAlpha(var a: array of Byte; w, h, rad: Integer);
var tmp: array of Byte; pass, x, yy, s, i0, i1, k, den: Integer;
begin
  if (rad < 1) or (w < 1) or (h < 1) then Exit;
  SetLength(tmp, w * h); den := 2 * rad + 1;
  for pass := 1 to 3 do
  begin
    for yy := 0 to h - 1 do                 // horizontal
    begin
      s := 0;
      for k := -rad to rad do begin i0 := k; if i0 < 0 then i0 := 0; if i0 > w - 1 then i0 := w - 1; s := s + a[yy * w + i0]; end;
      for x := 0 to w - 1 do
      begin
        tmp[yy * w + x] := s div den;
        i0 := x - rad; if i0 < 0 then i0 := 0;
        i1 := x + rad + 1; if i1 > w - 1 then i1 := w - 1;
        s := s - a[yy * w + i0] + a[yy * w + i1];
      end;
    end;
    Move(tmp[0], a[0], w * h);
    for x := 0 to w - 1 do                   // vertical
    begin
      s := 0;
      for k := -rad to rad do begin i0 := k; if i0 < 0 then i0 := 0; if i0 > h - 1 then i0 := h - 1; s := s + a[i0 * w + x]; end;
      for yy := 0 to h - 1 do
      begin
        tmp[yy * w + x] := s div den;
        i0 := yy - rad; if i0 < 0 then i0 := 0;
        i1 := yy + rad + 1; if i1 > h - 1 then i1 := h - 1;
        s := s - a[i0 * w + x] + a[i1 * w + x];
      end;
    end;
    Move(tmp[0], a[0], w * h);
  end;
end;

{ Software soft shadow (drop or inset) for backends that can blit an RGBA buffer
  (SupportsRGBA/DrawRGBA) but have no native blur — Android, Windows, the raster
  canvas, etc. Rasterises the shadow shape into an alpha buffer, box-blurs it, and
  blits it in the shadow colour. Cocoa overrides FillSoftShadow with NSShadow, so
  this serves the OTHER backends; where DrawRGBA is unavailable it degrades to a
  hard-edged rect (drop) or nothing (inset). }
const
  SH_CACHE_MAX = 32;   // distinct (size,blur,colour) drop shadows kept blurred
var
  GShN: Integer = 0;                 // entries in use
  GShTick: Cardinal = 0;             // LRU clock
  GShKW, GShKH, GShKR, GShKB, GShKBW, GShKBH: array[0..SH_CACHE_MAX - 1] of Integer;
  GShKCol: array[0..SH_CACHE_MAX - 1] of Cardinal;
  GShUsed: array[0..SH_CACHE_MAX - 1] of Cardinal;
  GShPix: array[0..SH_CACHE_MAX - 1] of array of Cardinal;

procedure TTina4Canvas.SoftwareShadow(X, Y, W, H, Radius, DX, DY, Blur, Spread: Single;
  Color: TTina4Color; Inset: Boolean);
var
  boxR, pad, bw, bh, bx, by, px, py, i: Integer;
  cr, cg, cb, cA: Integer;
  alpha, mask: array of Byte; rgba: array of Cardinal;
  wx, wy, cov, d, av: Single;
  cx, cy, hw, hh, hr: Single;      // shape (drop) / hole (inset)
  kWi, kHi, kRi, kBi, hit, slot: Integer;   // drop-shadow cache key + slot
begin
  cA := (Color shr 24) and $FF; cr := (Color shr 16) and $FF; cg := (Color shr 8) and $FF; cb := Color and $FF;
  if cA = 0 then Exit;
  boxR := Round(Blur * 0.5); if boxR < 1 then boxR := 1;
  pad := boxR * 3 + 2;

  if not Inset then
  begin
    // buffer around the shadow shape (X,Y,W,H already carry offset+spread)
    bx := Floor(X) - pad; by := Floor(Y) - pad;
    bw := Ceil(W) + 2 * pad + 2; bh := Ceil(H) + 2 * pad + 2;
    if (bw < 1) or (bh < 1) then Exit;
    // Drop-shadow cache: the blurred alpha depends ONLY on W,H,Radius,Blur,Color
    // (NOT position), and a page reuses one shadow on dozens of cards. Without this
    // the gaussian blur reran per card per frame — the single biggest scroll cost
    // (measured ~97% of a heavy page's paint). Blit the cached buffer at bx,by.
    kWi := Round(W); kHi := Round(H); kRi := Round(Radius); kBi := boxR;
    hit := -1;
    for i := 0 to GShN - 1 do
      if (GShKW[i] = kWi) and (GShKH[i] = kHi) and (GShKR[i] = kRi)
         and (GShKB[i] = kBi) and (GShKCol[i] = Color) then begin hit := i; Break; end;
    if hit >= 0 then
    begin
      Inc(GShTick); GShUsed[hit] := GShTick;
      DrawRGBA(@GShPix[hit][0], GShKBW[hit], GShKBH[hit], bx, by, GShKBW[hit], GShKBH[hit]);
      Exit;
    end;
    SetLength(alpha, bw * bh);
    cx := X + W / 2; cy := Y + H / 2; hw := W / 2; hh := H / 2; hr := Radius;
    if hr > hw then hr := hw; if hr > hh then hr := hh; if hr < 0 then hr := 0;
    for py := 0 to bh - 1 do
      for px := 0 to bw - 1 do
      begin
        wx := bx + px + 0.5; wy := by + py + 0.5;
        d := RRectSDF(wx, wy, cx, cy, hw, hh, hr);
        cov := 0.5 - d; if cov < 0 then cov := 0; if cov > 1 then cov := 1;
        alpha[py * bw + px] := Round(cov * 255);
      end;
    BoxBlurAlpha(alpha, bw, bh, boxR);
  end
  else
  begin
    // inset: buffer = the box; blur a "frame" (outside the offset+spread hole) and
    // mask it to the box shape so the shadow only shows inside.
    bx := Floor(X); by := Floor(Y); bw := Ceil(W); bh := Ceil(H);
    if (bw < 1) or (bh < 1) then Exit;
    SetLength(alpha, bw * bh); SetLength(mask, bw * bh);
    // hole
    cx := X + DX + W / 2; cy := Y + DY + H / 2; hw := W / 2 - Spread; hh := H / 2 - Spread;
    hr := Radius - Spread; if hr < 0 then hr := 0;
    if (hw <= 0) or (hh <= 0) then Exit;
    for py := 0 to bh - 1 do
      for px := 0 to bw - 1 do
      begin
        wx := bx + px + 0.5; wy := by + py + 0.5;
        d := RRectSDF(wx, wy, cx, cy, hw, hh, hr);      // >0 outside the hole = frame
        cov := 0.5 + d; if cov < 0 then cov := 0; if cov > 1 then cov := 1;
        alpha[py * bw + px] := Round(cov * 255);
        // box mask (clip the shadow to the element's rounded rect)
        d := RRectSDF(wx, wy, X + W / 2, Y + H / 2, W / 2, H / 2,
          Min(Radius, Min(W / 2, H / 2)));
        cov := 0.5 - d; if cov < 0 then cov := 0; if cov > 1 then cov := 1;
        mask[py * bw + px] := Round(cov * 255);
      end;
    BoxBlurAlpha(alpha, bw, bh, boxR);
    for i := 0 to bw * bh - 1 do alpha[i] := (alpha[i] * mask[i]) div 255;
  end;

  // colourise (straight $AARRGGBB) and blit
  SetLength(rgba, bw * bh);
  for i := 0 to bw * bh - 1 do
  begin
    av := alpha[i] * cA / 255;
    rgba[i] := (Cardinal(Round(av)) shl 24) or (Cardinal(cr) shl 16) or (Cardinal(cg) shl 8) or Cardinal(cb);
  end;
  DrawRGBA(@rgba[0], bw, bh, bx, by, bw, bh);
  // Cache the freshly-blurred DROP shadow (position-independent) for reuse next
  // frame / next card. Skip very large buffers (rare, big memory) and inset shadows
  // (position-dependent hole). Evict least-recently-used when the table is full.
  if (not Inset) and (bw * bh <= 512 * 512) then
  begin
    if GShN < SH_CACHE_MAX then begin slot := GShN; Inc(GShN); end
    else begin slot := 0;
      for i := 1 to SH_CACHE_MAX - 1 do if GShUsed[i] < GShUsed[slot] then slot := i;
    end;
    GShKW[slot] := kWi; GShKH[slot] := kHi; GShKR[slot] := kRi; GShKB[slot] := kBi;
    GShKCol[slot] := Color; GShKBW[slot] := bw; GShKBH[slot] := bh;
    SetLength(GShPix[slot], bw * bh);
    Move(rgba[0], GShPix[slot][0], bw * bh * SizeOf(Cardinal));
    Inc(GShTick); GShUsed[slot] := GShTick;
  end;
end;

{ Sample a stop list at parameter t (0..1). Auto positions (-1) are spread evenly. }
function GradSample(t: Single; const Colors: array of TTina4Color; const Positions: array of Single): TTina4Color;
var n, i, k: Integer; rp: array of Single; f: Single; a0,r0,g0,b0,a1,r1,g1,b1: Integer;
begin
  n := Length(Colors);
  if n = 0 then Exit(0);
  if n = 1 then Exit(Colors[0]);
  SetLength(rp, n);
  for i := 0 to n - 1 do
    if (i < Length(Positions)) and (Positions[i] >= 0) then rp[i] := Positions[i]
    else rp[i] := i / (n - 1);
  for i := 1 to n - 1 do if rp[i] < rp[i-1] then rp[i] := rp[i-1];   // keep monotonic
  if t <= rp[0] then Exit(Colors[0]);
  if t >= rp[n-1] then Exit(Colors[n-1]);
  k := 0;
  while (k < n - 2) and (t > rp[k+1]) do Inc(k);
  if rp[k+1] > rp[k] then f := (t - rp[k]) / (rp[k+1] - rp[k]) else f := 0;
  a0:=(Colors[k] shr 24)and$FF; r0:=(Colors[k]shr 16)and$FF; g0:=(Colors[k]shr 8)and$FF; b0:=Colors[k]and$FF;
  a1:=(Colors[k+1]shr 24)and$FF; r1:=(Colors[k+1]shr 16)and$FF; g1:=(Colors[k+1]shr 8)and$FF; b1:=Colors[k+1]and$FF;
  Result := (Cardinal(Round(a0+(a1-a0)*f)) shl 24) or (Cardinal(Round(r0+(r1-r0)*f)) shl 16)
         or (Cardinal(Round(g0+(g1-g0)*f)) shl 8) or Cardinal(Round(b0+(b1-b0)*f));
end;

{ One channel of a separable CSS blend mode. cs = source (top layer), cb =
  backdrop (layer below), both 0..1; result 0..1. Non-separable modes
  (hue/saturation/color/luminosity) fall back to normal (cs). }
function BlendChannel(cs, cb: Single; const Mode: string): Single;
begin
  if Mode = 'multiply' then Result := cs * cb
  else if Mode = 'screen' then Result := cs + cb - cs * cb
  else if Mode = 'darken' then Result := Min(cs, cb)
  else if Mode = 'lighten' then Result := Max(cs, cb)
  else if Mode = 'difference' then Result := Abs(cs - cb)
  else if Mode = 'exclusion' then Result := cs + cb - 2 * cs * cb
  else if Mode = 'overlay' then
  begin if cb <= 0.5 then Result := 2 * cs * cb else Result := 1 - 2 * (1 - cs) * (1 - cb); end
  else if Mode = 'hard-light' then
  begin if cs <= 0.5 then Result := 2 * cs * cb else Result := 1 - 2 * (1 - cs) * (1 - cb); end
  else if Mode = 'color-dodge' then
  begin if cb <= 0 then Result := 0 else if cs >= 1 then Result := 1 else Result := Min(1, cb / (1 - cs)); end
  else if Mode = 'color-burn' then
  begin if cb >= 1 then Result := 1 else if cs <= 0 then Result := 0 else Result := 1 - Min(1, (1 - cb) / cs); end
  else if Mode = 'soft-light' then
  begin
    if cs <= 0.5 then Result := cb - (1 - 2 * cs) * cb * (1 - cb)
    else if cb <= 0.25 then Result := cb + (2 * cs - 1) * (((16 * cb - 12) * cb + 4) * cb - cb)
    else Result := cb + (2 * cs - 1) * (Sqrt(cb) - cb);
  end
  else Result := cs;   // normal + non-separable fallback
  if Result < 0 then Result := 0 else if Result > 1 then Result := 1;
end;

{ The four NON-SEPARABLE CSS blend modes (hue/saturation/color/luminosity) work
  on the whole colour, not per channel — via the CSS spec's Lum/Sat/SetLum/SetSat
  helpers. Cs = source (top), Cb = backdrop; all channels 0..1, in/out by var. }
function ColLum(r, g, b: Single): Single; inline;
begin Result := 0.3 * r + 0.59 * g + 0.11 * b; end;

procedure ClipColor(var r, g, b: Single);
var l, n, x, sc: Single;
begin
  l := ColLum(r, g, b);
  n := Min(r, Min(g, b)); x := Max(r, Max(g, b));
  if n < 0 then
  begin
    sc := l - n; if sc <> 0 then begin
      r := l + (r - l) * l / sc; g := l + (g - l) * l / sc; b := l + (b - l) * l / sc; end;
  end;
  if x > 1 then
  begin
    sc := x - l; if sc <> 0 then begin
      r := l + (r - l) * (1 - l) / sc; g := l + (g - l) * (1 - l) / sc; b := l + (b - l) * (1 - l) / sc; end;
  end;
end;

procedure SetLum(var r, g, b: Single; l: Single);
var d: Single;
begin d := l - ColLum(r, g, b); r := r + d; g := g + d; b := b + d; ClipColor(r, g, b); end;

{ Set the saturation of (r,g,b) to s, preserving which channel is min/mid/max. }
procedure SetSat(var r, g, b: Single; s: Single);
  procedure Apply(var lo, mid, hi: Single);
  begin
    if hi > lo then begin mid := (mid - lo) / (hi - lo) * s; hi := s; end
    else begin mid := 0; hi := 0; end;
    lo := 0;
  end;
begin
  // order the three channels, apply, then the caller's vars are updated in place
  if r <= g then
  begin
    if g <= b then Apply(r, g, b)
    else if r <= b then Apply(r, b, g)
    else Apply(b, r, g);
  end
  else
  begin
    if r <= b then Apply(g, r, b)
    else if g <= b then Apply(g, b, r)
    else Apply(b, g, r);
  end;
end;

function IsNonSepBlend(const Mode: string): Boolean; inline;
begin
  Result := (Mode = 'hue') or (Mode = 'saturation') or (Mode = 'color') or (Mode = 'luminosity');
end;

{ Blend a source colour over an opaque backdrop with a CSS blend mode (separable
  per channel, or the four non-separable modes). Alpha is taken from Src. }
function BlendRGB(Src, Dst: TTina4Color; const Mode: string): TTina4Color;
var sr, sg, sb, dr, dg, db, rr, rg, rb: Single;
begin
  sr := ((Src shr 16) and $FF) / 255; sg := ((Src shr 8) and $FF) / 255; sb := (Src and $FF) / 255;
  dr := ((Dst shr 16) and $FF) / 255; dg := ((Dst shr 8) and $FF) / 255; db := (Dst and $FF) / 255;
  if IsNonSepBlend(Mode) then
  begin
    if Mode = 'hue' then        begin rr := sr; rg := sg; rb := sb; SetSat(rr, rg, rb, Max(dr,Max(dg,db))-Min(dr,Min(dg,db))); SetLum(rr, rg, rb, ColLum(dr, dg, db)); end
    else if Mode = 'saturation' then begin rr := dr; rg := dg; rb := db; SetSat(rr, rg, rb, Max(sr,Max(sg,sb))-Min(sr,Min(sg,sb))); SetLum(rr, rg, rb, ColLum(dr, dg, db)); end
    else if Mode = 'color' then begin rr := sr; rg := sg; rb := sb; SetLum(rr, rg, rb, ColLum(dr, dg, db)); end
    else begin { luminosity } rr := dr; rg := dg; rb := db; SetLum(rr, rg, rb, ColLum(sr, sg, sb)); end;
    Result := (Src and $FF000000)
      or (Cardinal(Round(Min(1,Max(0,rr)) * 255)) shl 16)
      or (Cardinal(Round(Min(1,Max(0,rg)) * 255)) shl 8)
      or  Cardinal(Round(Min(1,Max(0,rb)) * 255));
  end
  else
    Result := (Src and $FF000000)
      or (Cardinal(Round(BlendChannel(sr, dr, Mode) * 255)) shl 16)
      or (Cardinal(Round(BlendChannel(sg, dg, Mode) * 255)) shl 8)
      or  Cardinal(Round(BlendChannel(sb, db, Mode) * 255));
end;

procedure TTina4Canvas.FillGradientSoft(X, Y, W, H, Radius, AngleDeg, PeriodPx: Single; Kind: Integer;
  const Colors: array of TTina4Color; const Positions: array of Single;
  const BlendMode: string; BlendColor: TTina4Color);
var
  iw, ih, px, py, i: Integer; rgba: array of Cardinal;
  a, dx, dy, cx, cy, L, proj, t, ang, cov, sdf: Single; col: TTina4Color;
begin
  if not SupportsRGBA then begin FillRoundRect(X, Y, W, H, Radius, GradSample(0.5, Colors, Positions)); Exit; end;
  iw := Ceil(W); ih := Ceil(H); if (iw < 1) or (ih < 1) then Exit;
  SetLength(rgba, iw * ih);
  a := AngleDeg * Pi / 180;
  dx := Sin(a); dy := -Cos(a);                 // CSS axis (0=up, 90=right), y-down
  cx := W / 2; cy := H / 2;
  L := Abs(W * dx) + Abs(H * dy); if L < 1 then L := 1;
  for py := 0 to ih - 1 do
    for px := 0 to iw - 1 do
    begin
      if Kind = 2 then                          // conic: angle around the centre
      begin
        ang := ArcTan2((px + 0.5) - cx, -((py + 0.5) - cy)) * 180 / Pi;  // 0 at top, CW
        t := ang - AngleDeg; while t < 0 do t := t + 360; while t >= 360 do t := t - 360;
        t := t / 360;
      end
      else                                      // linear (optionally repeating)
      begin
        proj := ((px + 0.5) - cx) * dx + ((py + 0.5) - cy) * dy + L / 2;   // 0..L along axis
        if PeriodPx > 0.5 then t := Frac(proj / PeriodPx)
        else t := proj / L;
        if t < 0 then t := 0; if t > 1 then t := 1;
      end;
      col := GradSample(t, Colors, Positions);
      // background-blend-mode: blend this gradient pixel against the layer below
      // (the background-color), per CSS separable blend modes
      if BlendMode <> '' then col := BlendRGB(col, BlendColor, BlendMode);
      // clip to the rounded box
      sdf := RRectSDF(X + px + 0.5, Y + py + 0.5, X + W/2, Y + H/2, W/2, H/2, Min(Radius, Min(W/2, H/2)));
      cov := 0.5 - sdf; if cov < 0 then cov := 0; if cov > 1 then cov := 1;
      rgba[py * iw + px] := (Cardinal(Round(cov * 255)) shl 24)
        or ((col and $00FFFFFF));
    end;
  DrawRGBA(@rgba[0], iw, ih, X, Y, iw, ih);
end;

procedure TTina4Canvas.FillSoftShadow(X, Y, W, H, Radius, Blur: Single; Color: TTina4Color);
begin
  if (Blur > 0) and SupportsRGBA then
    SoftwareShadow(X, Y, W, H, Radius, 0, 0, Blur, 0, Color, False)
  else
    FillRoundRect(X, Y, W, H, Radius, Color);   // hard-edged fallback (no blur)
end;

procedure TTina4Canvas.FillInsetShadow(X, Y, W, H, Radius, DX, DY, Blur, Spread: Single; Color: TTina4Color);
begin
  if SupportsRGBA then
    SoftwareShadow(X, Y, W, H, Radius, DX, DY, Blur, Spread, Color, True);
  // else: no inset shadow (needs the RGBA blit path)
end;

{ Decode a WebP (local file or data: URI) to the base RGBA store, converting the
  decoder's R,G,B,A bytes to $AARRGGBB Cardinals (endian-safe). Cached by Src. }
function TTina4Canvas.DecodeToBaseStore(const Src: string): Integer;
var
  idx, comma, i, n: Integer;
  raw, rgba: TBytes; dec: RawByteString; ms: TMemoryStream;
  w, h: Integer; px: array of Cardinal;
begin
  Result := -1;
  if FBaseSrc = nil then FBaseSrc := TStringList.Create;
  idx := FBaseSrc.IndexOf(Src);
  if idx >= 0 then Exit(Integer(PtrInt(FBaseSrc.Objects[idx])));
  raw := nil;
  if Copy(LowerCase(Src), 1, 5) = 'data:' then
  begin
    comma := Pos(',', Src);
    if comma > 0 then
    begin
      try dec := DecodeStringBase64(Copy(Src, comma + 1, MaxInt), False); except dec := ''; end;
      SetLength(raw, Length(dec));
      if Length(dec) > 0 then Move(dec[1], raw[0], Length(dec));
    end;
  end
  else if FileExists(Src) then
  begin
    ms := TMemoryStream.Create;
    try
      ms.LoadFromFile(Src);
      SetLength(raw, ms.Size);
      if ms.Size > 0 then Move(ms.Memory^, raw[0], ms.Size);
    finally ms.Free; end;
  end;
  if Length(raw) < 12 then Exit;
  // Sniff the RIFF/WEBP container — only WebP is handled here (the shell owns
  // PNG/JPEG via its native decoder); leave everything else to fail cleanly.
  if not ((raw[0] = Ord('R')) and (raw[1] = Ord('I')) and (raw[2] = Ord('F')) and (raw[3] = Ord('F'))
      and (raw[8] = Ord('W')) and (raw[9] = Ord('E')) and (raw[10] = Ord('B')) and (raw[11] = Ord('P'))) then Exit;
  if not Tina4DecodeWebP(@raw[0], Length(raw), rgba, w, h) then Exit;
  if (w <= 0) or (h <= 0) or (Length(rgba) < w * h * 4) then Exit;
  n := w * h;
  SetLength(px, n);
  for i := 0 to n - 1 do
    px[i] := (Cardinal(rgba[i*4+3]) shl 24) or (Cardinal(rgba[i*4+0]) shl 16)
          or (Cardinal(rgba[i*4+1]) shl 8) or Cardinal(rgba[i*4+2]);
  if FBaseCount = Length(FBasePix) then
  begin
    SetLength(FBasePix, FBaseCount + 8); SetLength(FBaseW, FBaseCount + 8); SetLength(FBaseH, FBaseCount + 8);
  end;
  FBasePix[FBaseCount] := px; FBaseW[FBaseCount] := w; FBaseH[FBaseCount] := h;
  Result := WEBP_HANDLE_BASE + FBaseCount;
  FBaseSrc.AddObject(Src, TObject(PtrInt(Result)));
  Inc(FBaseCount);
end;

{ Pull the inner URL out of a `url(...)` / `url("...")` mask-image spec. }
function ExtractMaskUrl(const Spec: string): string;
var p, q: Integer; s: string;
begin
  Result := '';
  s := Trim(Spec);
  p := Pos('url(', LowerCase(s));
  if p = 0 then Exit;
  q := p + 4;
  Result := Copy(s, q, Length(s));
  p := LastDelimiter(')', Result);
  if p > 0 then Result := Copy(Result, 1, p - 1);
  Result := Trim(Result);
  if (Length(Result) >= 2) and ((Result[1] = '"') or (Result[1] = '''')) then
    Result := Copy(Result, 2, Length(Result) - 2);
end;

function TTina4Canvas.DecodeImagePixels(const Src: string; out W, H: Integer;
  out Pix: TTina4Pixels): Boolean;
var h2, n: Integer;
begin
  Result := False; W := 0; H := 0; Pix := nil;
  if Src = '' then Exit;
  h2 := DecodeToBaseStore(Src);           // base class: WebP + data:/file URIs
  if h2 < WEBP_HANDLE_BASE then Exit;
  h2 := h2 - WEBP_HANDLE_BASE;
  if (h2 < 0) or (h2 >= FBaseCount) then Exit;
  W := FBaseW[h2]; H := FBaseH[h2];
  n := W * H;
  if n <= 0 then Exit;
  SetLength(Pix, n);
  Move(FBasePix[h2][0], Pix[0], n * SizeOf(Cardinal));
  Result := True;
end;

function TTina4Canvas.DecodeMaskImage(const Src: string; out W, H: Integer;
  out Pix: TTina4Pixels): Boolean;
begin
  Result := DecodeImagePixels(ExtractMaskUrl(Src), W, H, Pix);
end;

function TTina4Canvas.LoadImage(const Src: string): Integer;
begin
  // The base class can itself decode WebP (pure Pascal) from a file/data: URI.
  Result := DecodeToBaseStore(Src);
end;

procedure TTina4Canvas.ForgetImage(const Src: string);
var i, h: Integer;
begin
  if FBaseSrc = nil then Exit;
  i := FBaseSrc.IndexOf(Src);
  if i < 0 then Exit;
  h := Integer(PtrInt(FBaseSrc.Objects[i])) - WEBP_HANDLE_BASE;
  if (h >= 0) and (h < FBaseCount) then begin SetLength(FBasePix[h], 0); FBaseW[h] := 0; FBaseH[h] := 0; end;
  FBaseSrc.Delete(i);
end;

function TTina4Canvas.ImageSize(Handle: Integer; out W, H: Single): Boolean;
var i: Integer;
begin
  W := 0; H := 0;
  if Handle >= WEBP_HANDLE_BASE then
  begin
    i := Handle - WEBP_HANDLE_BASE;
    Result := (i >= 0) and (i < FBaseCount) and (Length(FBasePix[i]) > 0);
    if Result then begin W := FBaseW[i]; H := FBaseH[i]; end;
    Exit;
  end;
  Result := False;
end;

destructor TTina4Canvas.Destroy;
begin
  FBaseSrc.Free;
  inherited Destroy;
end;

const
  MEASURES = 4096;                   // places, a power of two; a newcomer takes the place of what was there
  MEASURE_LONGEST = 200;             // longer texts are seldom asked for twice

function TTina4Canvas.Measure(const Text: string; FontSize: Single; Styles: TTina4FontStyles): TTina4TextMetrics;
var h: Cardinal; i, st: Integer;
begin
  if Length(Text) > MEASURE_LONGEST then Exit(MeasureText(Text, FontSize, Styles));
  if FMeasures = nil then SetLength(FMeasures, MEASURES);
  st := 0; Move(Styles, st, Min(SizeOf(Styles), SizeOf(st)));
  h := 2166136261;
  {$push}{$q-}{$r-}
  for i := 1 to Length(Text) do h := (h xor Ord(Text[i])) * 16777619;
  h := (h xor Cardinal(Round(FontSize * 64))) * 16777619;
  h := (h xor Cardinal(st) xor Cardinal(FontWeight shl 8)) * 16777619;
  h := h xor (h shr 15);
  {$pop}
  with FMeasures[h and (MEASURES - 1)] do
  begin
    if Known and (Size = FontSize) and (Styles_ = Styles) and (Weight = FontWeight) and (Spacing = LetterSpacing) and (Words = Text) and (Family = FontFamily) then Exit(Got);
    Result := MeasureText(Text, FontSize, Styles);
    Known := True; Size := FontSize; Styles_ := Styles; Weight := FontWeight; Spacing := LetterSpacing; Words := Text; Family := FontFamily; Got := Result;
  end;
end;

procedure TTina4Canvas.ForgetMeasures;
begin
  FMeasures := nil;
end;

function TTina4Canvas.RegisterFont(const Family, Src: string): Boolean;
begin
  Result := False;   // backends that can load fonts override this
end;

function TTina4Canvas.ReadLocalFile(const Src: string; out Text: string): Boolean;
var sl: TStringList;
begin
  Text := '';
  Result := (Src <> '') and FileExists(Src);
  if not Result then Exit;
  sl := TStringList.Create;
  try
    try sl.LoadFromFile(Src); Text := sl.Text;
    except Result := False; Text := ''; end;
  finally sl.Free; end;
end;

procedure TTina4Canvas.DrawImage(Handle: Integer; X, Y, W, H: Single);
var i: Integer;
begin
  // Base-store (WebP) handles render through the DrawRGBA contract (virtual
  // dispatch → the shell's real blit, or a headless canvas's XObject embed).
  if Handle >= WEBP_HANDLE_BASE then
  begin
    i := Handle - WEBP_HANDLE_BASE;
    if (i >= 0) and (i < FBaseCount) and (Length(FBasePix[i]) > 0) then
      DrawRGBA(@FBasePix[i][0], FBaseW[i], FBaseH[i], X, Y, W, H);
  end;
end;

procedure TTina4Canvas.SaveState; begin end;
procedure TTina4Canvas.RestoreState; begin end;
procedure TTina4Canvas.Translate(DX, DY: Single); begin end;
procedure TTina4Canvas.Rotate(Degrees: Single); begin end;
procedure TTina4Canvas.Scale(SX, SY: Single); begin end;
procedure TTina4Canvas.Skew(AngleXDeg, AngleYDeg: Single); begin end;
procedure TTina4Canvas.TransformMatrix(A, B, C, D, E, F: Single); begin end;
procedure TTina4Canvas.ClipPolygon(const Pts: TTina4PointArray); begin end;

{ Default rounded-rect clip: rectangular SetClip. Content is contained (no escape);
  the corners just aren't rounded on backends that don't override this. }
procedure TTina4Canvas.ClipRoundRect(X, Y, W, H, Radius: Single);
begin
  SetClip(X, Y, W, H);
end;
function TTina4Canvas.BeginLayer(X, Y, W, H, Pad: Single): Integer; begin Result := -1; end;
procedure TTina4Canvas.EndLayerFiltered(Handle: Integer; const FilterSpec, BlendMode, MaskSpec: string); begin end;
procedure TTina4Canvas.BackdropFilter(X, Y, W, H: Single; const FilterSpec: string); begin end;
procedure TTina4Canvas.EndLayer3D(Handle: Integer; const Corners: array of Single); begin end;
function TTina4Canvas.SupportsRGBA: Boolean; begin Result := False; end;
procedure TTina4Canvas.DrawRGBA(Buf: Pointer; BW, BH: Integer; DX, DY, DW, DH: Single); begin end;

end.

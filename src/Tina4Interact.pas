unit Tina4Interact;

{ Platform-neutral interaction engine for the Tina4 native renderer.

  This is the shared brain behind every mobile/desktop shell (Android, iOS,
  Cocoa, Windows, Linux). It owns the live document, layout, scrolling with
  momentum, focus, the text caret, and the <select> dropdown overlay — and it
  talks ONLY to the abstract TTina4Canvas contract, so a shell just has to:

    1. create a canvas (its native TTina4Canvas subclass) and call TinaInit;
    2. per frame: canvas.BeginFrame(...) then TinaFrame(wPx, hPx, density);
    3. forward touches to TinaTouch and typed characters to TinaKey;
    4. act on TinaTouch's return code (show/hide keyboard, fling, pick file,
       capture photo) and feed results back via TinaSetFile / TinaSetPhoto.

  Interaction model: the document is parsed ONCE into a live DOM. A tap or a
  keystroke MUTATES that DOM (a checkbox's `checked`, an input's `value`, a
  select's `value`) and re-runs layout only — the tree is never re-parsed, so
  edits persist. The focused control is GFocusedTag; its text lives in the DOM
  `value` attribute, exactly where the layout and caret code read it.

  Coordinates arrive from the shell in physical device pixels; the engine lays
  out in CSS px (= px / density) and scales the canvas up, so text has a
  sensible physical size and media queries see a phone-width viewport. }

{$mode delphi}{$H+}

interface

uses
  Tina4RenderBackend;

{ Return codes from TinaTouch (a tap/gesture): what the shell should do next. }
const
  TINA_NONE      = 0;   // nothing
  TINA_SHOW_KBD  = 1;   // a text field gained focus — raise the soft keyboard
  TINA_HIDE_KBD  = 2;   // focus left a text field — dismiss the keyboard
  TINA_FLING     = 3;   // begin a momentum fling (drive TinaTick per frame)
  TINA_PICK_FILE = 4;   // an <input type=file> was tapped — open the picker
  TINA_CAPTURE   = 5;   // a <camera> was tapped — open the capture UI
  TINA_RECORD_START = 6; // a <recorder> was tapped idle — start mic capture
  TINA_RECORD_STOP  = 7; // a <recorder> was tapped while armed — stop + get file
  TINA_AUDIO_TOGGLE = 8; // an <audio controls> play/pause button was tapped
  TINA_PICK_FOLDER  = 9; // a file input with `directory` was tapped — open folder picker

{ Wire up the engine to a shell canvas. Call once, before the first frame. }
procedure TinaInit(Canvas: TTina4Canvas);
{ Load a document ("@demo" = the built-in interactive demo). }
procedure TinaSetHtml(const Html: string);
{ ---- Runtime view swapping (multi-screen apps) -------------------------
  Replace the children of the element #ContainerId with a parsed HTML fragment,
  live, without reloading the whole document — the building block for a single
  page that presents many screens. The fragment's own <style> blocks and any
  nested <include src> resolve too. Layout re-runs on the next frame.
    TinaSetViewHtml — splice an in-memory fragment (built in code / templated).
    TinaLoadView    — load the fragment from a local file or an http(s) URL
                      (local reads synchronously; a URL fetches async and swaps
                      in when it arrives, like <include src>).
    TinaShowView    — clone the content of an inline <template id=SourceId> into
                      the container, so every screen can live in ONE self-
                      contained HTML file (no extra files, nothing to bundle).
  All no-op safely when #ContainerId (or the template) is absent.
  From HTML alone — no app code — the same three are the built-in actions
  view.load('container','src') and view.show('container','template-id'). }
procedure TinaSetViewHtml(const ContainerId, Html: string);
procedure TinaLoadView(const ContainerId, Src: string);
procedure TinaShowView(const ContainerId, SourceId: string);
{ ---- Frond templates ---------------------------------------------------
  Render a page from a Frond template + a JSON context (app state) and load it.
  The template is remembered, so on a state change you re-render with just the
  new context via TinaRenderContext — the template-driven app model. }
procedure TinaSetTemplateDir(const Dir: string);   // for {% include %}/{% extends %}
procedure TinaRenderTemplate(const Template, JsonContext: string);
procedure TinaRenderContext(const JsonContext: string);   // reuse last template
{ The HTML the current template rendered to (Twig → HTML). Lets a host dump the
  UI without a window — e.g. to bundle as a mobile asset (`--dump-html`). }
function TinaCurrentHtml: string;
{ Lay out (if needed) and paint one frame. The shell must have already called
  Canvas.BeginFrame for this frame; WPx/HPx are the surface size in physical
  pixels and Density is points-per-pixel (1 on a non-scaled desktop). }
procedure TinaFrame(WPx, HPx: Integer; Density: Single);
{ Parse + lay out at width WPx (no paint) and return the document content height in
  CSS px — used to size a page-oriented target (PDF) to the full content before a
  single paint. Requires a canvas (TinaInit) so text can be measured. }
function TinaLayoutOnly(WPx: Integer; Density: Single): Single;
{ A touch: Action 0=down, 1=up, 2=move; X/Y in physical pixels. Returns one of
  the TINA_* codes. }
function TinaTouch(Action: Integer; X, Y: Single): Integer;
{ Shell-level link probe used by native touch hosts before normal control
  dispatch. Returns 1 when an external anchor under the point was opened. }
function TinaOpenLinkAt(X, Y: Single): Boolean;
{ Wheel/trackpad scroll by (DX,DY) at (X,Y) device px — scrolls the box under
  the cursor, or the page. (Desktop shells deliver deltas; the engine scrolls.) }
procedure TinaScrollBy(X, Y, DX, DY: Single);
{ Cursor moved (desktop mouse, no button) → drives the :hover pseudo-class.
  Pass device px, like TinaTouch. Never called on touch platforms. }
procedure TinaHover(X, Y: Single);
{ Did the last TinaHover fire an onmousemove handler? The host calls this after
  TinaHover and Invalidates on True, so plain hover stays repaint-free while a
  cursor-driven effect repaints each move. }
function TinaTakeMoveRepaint: Boolean;
{ The current layout viewport in CSS px (0 before the first layout). Apps need it
  to turn an onmousemove "x,y" into a cursor-from-centre offset, resolution-free. }
procedure TinaViewport(out W, H: Single);
{ OS pointer shape for the element under (X,Y) in device px — the CSS `cursor`
  of the hovered element, inheriting from its ancestors. Desktop shells feed
  this straight to Shell.SetCursor on mouse move. }
function TinaCursorAt(X, Y: Single): TTina4Cursor;
{ Advance momentum one frame; 0 = idle, 1 = animation only (a host may repaint just
  the animated region), 2 = fling/content moving (needs a full repaint). }
function TinaTick: Integer;
{ 1 if the last paint has live animation (does NOT advance the clock) — a host uses
  this to (re)start a throttled tick loop without double-advancing time. }
function TinaAnimActive: Integer;
{ Retained backing-store: repaint ONLY the last frame's animated region (clipped +
  culled), leaving the rest of the frame to the host's cached bitmap. Falls back to
  a full TinaFrame when there's no confined region. }
procedure TinaFrameRegion(WPx, HPx: Integer; Density: Single);
{ 1 if a confined animated region is available (a region repaint is possible), else
  0 (the host must repaint fully). }
function TinaAnimRegionAvail: Integer;
{ 1 once if the just-loaded document autofocused an input (raise the keyboard). }
function TinaWantsKeyboard: Integer;
{ Drop input focus (e.g. the shell's keyboard was dismissed). }
procedure TinaBlurInput;
{ Toggle the caret blink phase; 1 while a field is focused (keep blinking). }
function TinaBlinkCaret: Integer;
{ A typed character: 8=backspace, 127=delete forward, 10=Enter, 13=a new line in
  a textarea whatever Enter does there (Shift+Enter), >=32 printable. Enter runs
  the focused field's `onenter` when it has one; without it a textarea takes a
  new line and an input ignores it. }
procedure TinaKey(Codepoint: Integer);
{ Text typed or pasted (UTF-8, any length) goes in at the caret as one edit. A
  one-line input keeps pasted line ends as spaces. }
procedure TinaInsert(const Text: string);
type
  TTinaCaretMove = (tcmLeft, tcmRight, tcmUp, tcmDown, tcmHome, tcmEnd);
{ Move the caret in the focused field. }
procedure TinaCaret(Move: TTinaCaretMove);
{ Set a field's value from the program; the caret goes to its end. }
procedure TinaSetValue(const Id, Value: string);
{ Set any attribute of an element from the program ('' is a value too). }
procedure TinaSetAttr(const Id, Name, Value: string);
{ Focus the field with this id from the program (caret at its end). }
procedure TinaFocus(const Id: string);
{ How many lines a textarea's text takes at its width (0: no such field). }
function TinaLinesOf(const Id: string): Integer;
{ A laid-out element's border box on screen, in CSS px. False: not on the page. }
function TinaRectOf(const Id: string; out X, Y, W, H: Single): Boolean;
{ All the text inside an element, or a field's value ('' when it isn't there). }
function TinaTextOf(const Id: string): string;
{ ---- A scroller by id. Its place is kept when the page is laid out again. }
function  TinaScrollTop(const Id: string): Single;
{ Go to the end at the next frame, after what was just added is laid out. }
procedure TinaScrollToEnd(const Id: string);
{ True within a few pixels of the end (a chat follows new text only then). }
function  TinaAtEnd(const Id: string): Boolean;
{ Focused control kind for IME config: 0 none, 1 text, 2 textarea. }
function TinaFocusKind: Integer;
{ Move focus to the next text field; returns the new kind (0 = none/at end). }
function TinaFocusNext: Integer;
{ A filename chosen by the system picker → the pending <input type=file>. }
procedure TinaSetFile(const Name: string);
{ A directory chosen by the system folder picker → the pending file input
  (marked `directory`); sets its value to the full path and fires onchange. }
procedure TinaSetFolder(const Path: string);
{ A captured photo path → <img id="shot"> (and stamps the camera control). }
procedure TinaSetPhoto(const Path: string);
{ A finished recording's file path → the <recorder> that was armed: stamps its
  value (filename shown as the label), clears the 'recording' state, routes the
  file into an <audio id="rec"> player if the page has one, and fires the
  recorder's `onrecord` action. Pass '' if capture failed/produced nothing — the
  control simply disarms. The host calls this after StopAudioCapture returns. }
procedure TinaSetRecording(const Path: string);

{ Live mic input level (RMS 0.0..1.0), pushed by the shell each frame while a mic
  is armed (a <recorder> capture or StartAudioMeter). The engine stores it and
  drives every element carrying a `data-vu` attribute — their `width` is set to
  level% — so a page gets a live VU meter with no app code: just
  `<div data-vu style="height:12px;background:#22c55e"></div>` inside a track.
  The E1 meter made visible on mobile (shells call the C/JNI bridge to this). }
procedure TinaSetAudioLevel(L: Single);

{ <audio controls> playback — the engine draws the control (play/pause + progress)
  and, on a tap, returns TINA_AUDIO_TOGGLE. The shell then reads the source URL to
  play/pause with TinaAudioSrc, checks TinaAudioWantPlay to know which way the tap
  toggled (True = the user just asked it to play), and pushes the elapsed fraction
  and sounding state back with TinaSetAudioProgress each frame so the bar advances
  and the glyph flips. A shell with no audio out simply never calls back — the
  control then paints an idle, ready-to-play bar. }
function TinaAudioSrc: string;
function TinaAudioWantPlay: Boolean;
procedure TinaSetAudioProgress(Fraction: Single; Playing: Boolean);

{ Set a default HTTP header sent on every request — Http:Get, API calls, and
  <include> fetches. Call once after login, e.g.
  TinaSetHeader('Authorization', 'Bearer ' + token). '' value clears it. }
procedure TinaSetHeader(const Name, Value: string);

{ Force a relayout on the next frame — the shells call this when an async
  resource (e.g. a remote image just downloaded to the cache) becomes ready,
  so the layout re-runs LoadImage and the image drops in. }
procedure TinaInvalidateLayout;

{ A picture the app is done with: opened pictures are kept for the next time they
  are drawn, so an app that shows ever new ones hands them back here. One that is
  still on the page is opened again. }
procedure TinaForgetImage(const Src: string);

{ Dark mode: drives the `@media (prefers-color-scheme: dark)` rules (and its
  :root var overrides). The shell sets it from the OS appearance; relayout re-
  cascades. Off by default (light). }
procedure TinaSetColorScheme(Dark: Boolean);
{ Current dark/light state (read it to flip reliably: TinaSetColorScheme(not TinaDarkMode)). }
function TinaDarkMode: Boolean;

{ Capture protection: while ON, every element marked class="sensitive" (or a
  <secure> tag) paints as a solid redaction bar — its content is never drawn.
  The shell calls this the instant the OS reports a screen capture / recording
  starts (SetWindowDisplayAffinity, NSWindowSharingType, FLAG_SECURE), and clears
  it when capture ends. Paint-time only: no reflow, and the live user is
  unaffected. Repaint after calling. }
procedure TinaSetCaptureProtected(Protect: Boolean);

{ ---- Debug / inspection (the "DevTools" surface) ----------------------
  These let an IDE or the MCP see inside a running frame. Call after a TinaFrame
  so layout is current. All coords are CSS px in the current viewport. }
{ The DOM tree as a JSON string (tag, id, class, text, children). }
function TinaDumpDom: string;
{ The layout-box tree as JSON (tag, id, x, y, w, h, margin, border, padding, display, children). }
function TinaBoxTree: string;
{ Inspect the element at (X,Y): JSON with the tag, id/class, its box geometry and
  key computed styles — the equivalent of a browser's "inspect element". }
function TinaHitTestInfo(X, Y: Single): string;
{ The text currently selected by a user-select:text/all drag (gathered on the
  last paint; '' when nothing is selected). The shell uses it for copy. }
function TinaSelectedText: string;
{ Copy the current selection to the OS clipboard via the registered clipboard
  handler (Tina4SetClipboardHandler). The shell calls this on Cmd/Ctrl+C. Returns
  True when there was a selection and a handler ran. }
function TinaCopySelection: Boolean;
{ Select every selectable glyph on the page (Cmd/Ctrl+A). }
function TinaSelectAll: Boolean;
{ Select the whole word under (X,Y) device px — the shell calls this on a
  double-click. Returns True if a word was found and selected. }
function TinaSelectWordAt(X, Y: Single): Boolean;
{ Live DOM attribute of the element with the given id, AFTER interaction has
  mutated it (e.g. a checkbox's 'checked' set/cleared by a tap). Returns '' when
  the element or attribute is absent — use TinaHasAttr to tell an empty-valued
  boolean attribute (checked, selected, open) apart from an absent one. This is
  the read-back surface interaction tests assert on: TinaCurrentHtml returns the
  ORIGINAL source, not the mutated tree. }
function TinaAttr(const Id, Name: string): string;
function TinaHasAttr(const Id, Name: string): Boolean;
{ When on, TinaFrame outlines every layout box (content in blue, padding green,
  margin orange) on top of the paint — so a snapshot shows the layout, like a
  browser's layout highlighter. }
procedure TinaSetDebugOverlay(OverlayOn: Boolean);

{ ---- Native media embeds (shell-owned <video>) ------------------------
  A <video> is laid out by the core as a sized black poster box; the shell
  overlays a native player on top. After painting a frame, the shell calls
  TinaEmbedCount (which snapshots the current layout), then reads each embed's
  screen rect (CSS px = points, scroll already applied) and source URL to
  create/position/reuse a native view. }
function TinaEmbedCount: Integer;
procedure TinaEmbedRect(Index: Integer; out X, Y, W, H: Single);
function TinaEmbedSrc(Index: Integer): string;
{ Boolean <video> attributes as a bitmask: 1 controls, 2 autoplay, 4 loop,
  8 muted. Poster is the poster image URL ('' if none). }
function TinaEmbedFlags(Index: Integer): Integer;
function TinaEmbedPoster(Index: Integer): string;
{ Embed kind: 0 = <video> (picture surface), 1 = <audio> (control bar),
  2 = <barcode-scanner>, 3 = <scene>/<model>, 4 = <camera-view>, 5 = <iframe>.
  Lets a shell pick the right native view for the same rect/src/flags API. }
function TinaEmbedKind(Index: Integer): Integer;
{ A stable identity for the embed across frames, so a shell can keep one native
  view per element and react when its src changes (an <iframe> reloads in place
  rather than being torn down). <iframe>: its id attribute, else "iframe:<n>"
  (n = document order). Other kinds: the src. }
function TinaEmbedKey(Index: Integer): string;
{ Scanner (kind 2) only: the requested symbologies ("qr,ean13,…"). }
function TinaEmbedFormats(Index: Integer): string;
{ The shell reports a decoded barcode for scanner embed Index — the engine fires
  that scanner's `onscan` action with the decoded Value (Format is advisory).
  Returns True if an onscan handler was registered and invoked. }
function TinaScanResult(Index: Integer; const Value, Format: string): Boolean;

implementation

uses
  SysUtils, Classes, Math, DateUtils, Generics.Collections, fpjson, jsonparser,
  Tina4HTMLDom, Tina4HTMLLayout, Tina4Elements, Tina4Events, Tina4Frond, Tina4Http, Tina4Services,
  Tina4Canvas2D, Tina4Builtins, Tina4Pages, Tina4CodeFold;

const
  { How far (CSS px) a finger may roll between down and up and still be a tap.
    UIKit's tap recogniser allows ~10pt and Android's touch slop is 8dp; at 4
    the engine dropped taps the OS had already recognised (a real fingertip
    rolls 4-10pt, the Simulator's mouse never moves). }
  TAP_SLOP = 10;

type
  TEmbedRec = record
    Src, Poster: string;
    X, Y, W, H: Single;
    Flags: Integer;   // video/audio: bit0 controls·1 autoplay·2 loop·3 muted.
                      // scanner: bit0 torch.
    Kind: Integer;    // 0 = video · 1 = audio · 2 = barcode-scanner
    Formats: string;  // scanner: requested symbologies (e.g. "qr,ean13,code128")
    OnScan: string;   // scanner: action to fire with the decoded value
    ResultSel: string;// scanner: `result="#id"` — element to fill with the decoded text
    Key: string;      // stable per-element identity (TinaEmbedKey)
  end;

var
  GEmbeds: array of TEmbedRec; // shell-owned <video> boxes, refreshed by TinaEmbedCount
  GIframeSeq: Integer = 0;      // <iframe> document-order counter for TinaEmbedKey
  GFrond: TFrond = nil;         // the template engine (created on first use)
  GTemplate: string = '';       // last template, for TinaRenderContext
  GCanvas: TTina4Canvas = nil;
  GParser: THTMLParser = nil;
  GSheet: TCSSStyleSheet = nil;
  GEngine: TLayoutEngine = nil;
  GRoot: TLayoutBox = nil;
  GHtml: string = '';
  GFontsDone: TStringList = nil; // @font-face families already registered (this canvas)
  GDocDirty: Boolean = True;     // needs a full re-parse (new document)
  GLayoutDirty: Boolean = False; // DOM mutated → re-run layout only
  GMoveRepaint: Boolean = False; // an onmousemove handler fired → host should repaint
  GLayoutW: Single = -1;
  GLayoutViewH: Single = -1;    // viewport height the current layout was built at
                                // (vh units + position:fixed bottom/top anchor to
                                // GViewH, so a height change must force a relayout)
  GDensity: Single = 1;
  GViewH: Single = 0;           // CSS px
  GScrollY: Single = 0;         // CSS px
  GAudioLevel: Single = 0;      // live mic RMS 0..1, pushed by the shell (data-vu)
  // touch + momentum (all CSS px). A gesture locks onto GDragBox on touch-down
  // (an inner overflow scroller, or nil = the page) and flings on both axes.
  GDownX, GDownY, GLastX, GLastY: Single;
  GVelX, GVelY, GFlingVX, GFlingVY: Single;
  GDragBox: TLayoutBox = nil;
  GMoved: Boolean = False;
  // interaction state
  GAreaTag: THTMLTag = nil;      // the <textarea> scrolled last: only compared, never read
  GAreaRest: Single = 0;         // and the part of a line it has still to go
  GFocusedTag: THTMLTag = nil;   // focused text/textarea control (nil = none)
  GAutoKeyboard: Boolean = False;
  GDemo: Boolean = False;
  GCount: Integer = 0;
  GActionsReady: Boolean = False;
  // open <select> dropdown overlay (nil = closed). Painted on top of the page;
  // rows are hit-tested in screen space.
  GOpenSelect: THTMLTag = nil;
  GRangeDrag: THTMLTag = nil;          // <input type=range> being dragged
  GResizeTag: THTMLTag = nil;          // element whose resize grip is being dragged
  GResizeMode: string = '';            // 'both' | 'horizontal' | 'vertical'
  GResizeStartW: Single = 0; GResizeStartH: Single = 0;
  GResizeDownX: Single = 0; GResizeDownY: Single = 0;
  GSelecting: Boolean = False;         // a user-select:text drag is in progress
  GHasSel: Boolean = False;            // a selection is currently shown
  GSelAnchorX: Single = 0; GSelAnchorY: Single = 0;   // anchor in document CSS px
  GLastDownMs: QWord = 0;              // multi-click detection (double-click = select word)
  GLastDownX: Single = -1e9; GLastDownY: Single = -1e9;
  GClickCount: Integer = 0;
  GFileTag: THTMLTag = nil;            // <input type=file>/<camera> awaiting a result
  GAudioTag: THTMLTag = nil;           // <audio controls> the shell is playing/paused
  GOptCount: Integer = 0;
  GOptTop: array[0..63] of Single;    // screen-y of each option row
  GOptRowH: Single = 44;
  GOverX, GOverY, GOverW: Single;
  GScrollToFocus: Boolean = False;    // bring the focused field on-screen next paint
  GDarkMode: Boolean = False;         // prefers-color-scheme: dark active?
  GDebugOverlay: Boolean = False;     // draw layout-box outlines over the paint
  // open <input type=date> calendar overlay (nil = closed)
  GOpenDate: THTMLTag = nil;
  GCalYear: Integer = 0; GCalMonth: Integer = 1;   // the month on show
  GCalX, GCalW, GCalGridY, GCalCellW, GCalCellH: Single;
  GCalHdrY, GCalHdrH, GCalTodayY, GCalTodayH: Single;
  GCalFirstDow, GCalDays: Integer;    // weekday of the 1st (0=Sun), days in month
  GYearMinusMs, GYearPlusMs: QWord;   // last « / » tap — a quick 2nd tap = ±10 years
  GLastTickMs: QWord = 0;             // wall-clock of the last anim tick (real-time dt)

{ ---- DOM helpers ------------------------------------------------------- }
procedure SetAttr(Tag: THTMLTag; const Name, Value: string);
begin
  if Tag <> nil then Tag.Attributes.AddOrSetValue(LowerCase(Name), Value);
end;

function TinaOpenLinkAt(X, Y: Single): Boolean;
var t, a: THTMLTag; H: string;
begin
  Result := False;
  if GRoot = nil then Exit;
  t := HitTest(GRoot, X, Y + GScrollY, GScrollY);
  a := t;
  while (a <> nil) and
        not (SameText(a.TagName, 'a') and a.HasAttribute('href')) do
    a := a.Parent;
  if a = nil then Exit;
  H := LowerCase(Trim(a.GetAttribute('href')));
  if (Pos('http://', H) <> 1) and (Pos('https://', H) <> 1) then Exit;
  Result := Tina4InvokeLink(a.GetAttribute('href'), a.GetAttribute('target'));
end;

procedure DelAttr(Tag: THTMLTag; const Name: string);
begin
  if Tag <> nil then Tag.Attributes.Remove(LowerCase(Name));
end;

{ First descendant (or self) with id=Id. }
function FindById(Node: THTMLTag; const Id: string): THTMLTag;
var c: THTMLTag;
begin
  Result := nil;
  if Node = nil then Exit;
  if Node.GetAttribute('id') = Id then Exit(Node);
  for c in Node.Children do
  begin
    Result := FindById(c, Id);
    if Result <> nil then Exit;
  end;
end;

{ Replace an element's text with a single #text child. }
procedure SetElemText(Tag: THTMLTag; const S: string);
var t, c: THTMLTag;
begin
  if Tag = nil then Exit;
  for c in Tag.Children do
    if c.TagName = '#text' then begin c.Text := S; Exit; end;
  t := THTMLTag.Create;
  t.TagName := '#text'; t.Text := S; t.Parent := Tag;
  Tag.Children.Add(t);
end;

procedure BlurAll;
begin
  if GFocusedTag <> nil then GFocusedTag.IsFocused := False;
  GFocusedTag := nil;
end;

procedure FocusTag(Tag: THTMLTag);
begin
  BlurAll;
  GFocusedTag := Tag;
  if Tag <> nil then Tag.IsFocused := True;
  Tina4CaretVisible := True;
end;

{ The first element (depth-first) carrying an onscroll handler, else nil — the page
  scroller's handler, usually on <body>. Cached per scroll gesture is unnecessary;
  the tree is small and scrolls are coarse. }
function FindOnScrollTag(Node: THTMLTag): THTMLTag;
var c, r: THTMLTag;
begin
  Result := nil;
  if Node = nil then Exit;
  if Node.HasAttribute('onscroll') then Exit(Node);
  for c in Node.Children do begin r := FindOnScrollTag(c); if r <> nil then Exit(r); end;
end;

{ Fire an element's onscroll handler, passing the current scroll offset (CSS px) as
  the argument so the handler can drive scroll-linked parallax. Mirrors the oninput
  contract added for live fields: a DOM mutation in the handler relayouts next frame. }
procedure FireOnScroll(Tag: THTMLTag; ScrollPx: Single);
var h, nm: string; p: Integer;
begin
  if (Tag = nil) or not Tag.HasAttribute('onscroll') then Exit;
  h := Tag.GetAttribute('onscroll');
  p := Pos('(', h);
  if p > 0 then nm := Trim(Copy(h, 1, p - 1)) else nm := Trim(h);
  DispatchActionArgs(nm, IntToStr(Round(ScrollPx)));
  if BuiltinsDirty then begin BuiltinsDirty := False; GLayoutDirty := True; end;
end;

{ First node in document order carrying an onmousemove handler. A cursor-driven
  effect typically puts one on <body> or the hero container. }
function FindOnMouseMoveTag(Node: THTMLTag): THTMLTag;
var c, r: THTMLTag;
begin
  Result := nil;
  if Node = nil then Exit;
  if Node.HasAttribute('onmousemove') then Exit(Node);
  for c in Node.Children do begin r := FindOnMouseMoveTag(c); if r <> nil then Exit(r); end;
end;

{ Fire an element's onmousemove handler, passing the cursor as "x,y" in CSS px
  (viewport coords) so the handler can drive a parallax/particle effect. Mirrors
  FireOnScroll: a DOM mutation in the handler relayouts next frame, and we flag
  that the host should repaint (TinaHover is otherwise repaint-free). }
procedure FireOnMouseMove(Tag: THTMLTag; MX, MY: Single);
var h, nm: string; p: Integer;
begin
  if (Tag = nil) or not Tag.HasAttribute('onmousemove') then Exit;
  h := Tag.GetAttribute('onmousemove');
  p := Pos('(', h);
  if p > 0 then nm := Trim(Copy(h, 1, p - 1)) else nm := Trim(h);
  DispatchActionArgs(nm, Format('%d,%d', [Round(MX), Round(MY)]));
  if BuiltinsDirty then begin BuiltinsDirty := False; GLayoutDirty := True; end;
  GMoveRepaint := True;
end;

{ Host hook: did the last TinaHover fire an onmousemove handler (so the host
  should Invalidate)? Returns and clears the flag — keeps plain hover repaint-free
  on pages without an onmousemove handler. }
function TinaTakeMoveRepaint: Boolean;
begin
  Result := GMoveRepaint;
  GMoveRepaint := False;
end;

procedure TinaViewport(out W, H: Single);
begin
  if GLayoutW > 0 then W := GLayoutW else W := 0;
  H := GViewH;
end;

{ Control kind of a tag, but ckNone for anything that is NOT a form-control
  element. (Tina4HTMLLayout.ControlKindOf assumes it is only ever called on a
  real control and falls back to ckTextInput otherwise — so a bare tap on a
  <label>/<div>/<span> must be filtered here first, or it would "focus" text.) }
function CtrlKind(Tag: THTMLTag): TControlKind;
begin
  if (Tag <> nil) and IsFormControlTag(Tag.TagName) then Result := ControlKindOf(Tag)
  else Result := ckNone;
end;

{ Collect focusable text/textarea controls (skipping disabled) in doc order. }
procedure CollectInputs(Node: THTMLTag; List: Classes.TList);
var c: THTMLTag;
begin
  if Node = nil then Exit;
  if (CtrlKind(Node) in [ckTextInput, ckTextarea]) and
     not Node.HasAttribute('disabled') then List.Add(Node);
  for c in Node.Children do CollectInputs(c, List);
end;

{ 0 = nothing focused, 1 = text input, 2 = textarea. Drives the IME config. }
function FocusKindOf: Integer;
begin
  if GFocusedTag = nil then Exit(0);
  case CtrlKind(GFocusedTag) of
    ckTextarea:  Result := 2;
    ckTextInput: Result := 1;
  else Result := 0;
  end;
end;

{ First control descendant (or self) of Node, else nil. }
function FindControlIn(Node: THTMLTag): THTMLTag;
var c: THTMLTag;
begin
  Result := nil;
  if Node = nil then Exit;
  if CtrlKind(Node) <> ckNone then Exit(Node);
  for c in Node.Children do
  begin
    Result := FindControlIn(c);
    if Result <> nil then Exit;
  end;
end;

{ If the tap landed on (or inside) a <label>, the control that label activates —
  by `for=id`, by wrapping the control, or (Tina4 convenience) a control sibling
  in the same row. nil if this is not a label. }
function LabelTarget(Node: THTMLTag): THTMLTag;
var lbl, c, ctl: THTMLTag;
begin
  Result := nil;
  lbl := Node;
  while (lbl <> nil) and not SameText(lbl.TagName, 'label') do lbl := lbl.Parent;
  if lbl = nil then Exit;
  if lbl.HasAttribute('for') then
  begin
    ctl := FindById(GParser.Root, lbl.GetAttribute('for'));
    if (ctl <> nil) and (CtrlKind(ctl) <> ckNone) then Exit(ctl);
  end;
  ctl := FindControlIn(lbl);          // control nested in the label
  if ctl <> nil then Exit(ctl);
  if lbl.Parent <> nil then           // a control beside it in the same row
    for c in lbl.Parent.Children do
      if CtrlKind(c) <> ckNone then Exit(c);
end;

{ The actionable element under a point — an onclick target or a button/checkbox/
  radio — for :active-style press feedback. Text inputs are excluded (they get a
  caret, not a press fill). Platform-agnostic: same result on every shell. }
function PressTargetAt(cx, cy: Single): THTMLTag;
var hit, ctrl: THTMLTag; k: TControlKind;
begin
  Result := nil;
  if GRoot = nil then Exit;
  hit := HitTest(GRoot, cx, cy + GScrollY, GScrollY);
  ctrl := LabelTarget(hit);
  if ctrl = nil then
  begin
    ctrl := hit;
    while (ctrl <> nil) and (CtrlKind(ctrl) = ckNone) and
          not ctrl.HasAttribute('onclick') do
      ctrl := ctrl.Parent;
  end;
  if ctrl = nil then Exit;
  k := CtrlKind(ctrl);
  if ctrl.HasAttribute('onclick') or (k = ckButton) or (k = ckCheckbox)
     or (k = ckRadio) or (k = ckFile) then
    Result := ctrl;
end;

{ The <input type=range> under the finger (walking up from the hit), or nil. }
function RangeAt(cx, cy: Single): THTMLTag;
var ctrl: THTMLTag;
begin
  Result := nil;
  if GRoot = nil then Exit;
  ctrl := HitTest(GRoot, cx, cy + GScrollY, GScrollY);
  while (ctrl <> nil) and (CtrlKind(ctrl) <> ckRange) do ctrl := ctrl.Parent;
  Result := ctrl;
end;

{ The element (if any) whose bottom-right resize grip is under the point. Walks
  up from the hit tag so a grip drawn over a child still grabs the resizable box.
  CSS shows the grip only when resize<>none and overflow is not visible. }
function ResizeGripAt(cx, cy: Single): THTMLTag;
var t: THTMLTag; b: TLayoutBox; docY: Single;
begin
  Result := nil;
  if GRoot = nil then Exit;
  docY := cy + GScrollY;
  t := HitTest(GRoot, cx, docY, GScrollY);
  while t <> nil do
  begin
    b := FindBoxForTag(GRoot, t);
    if (b <> nil) and (b.Style.Resize <> '') and (b.Style.Resize <> 'none')
       and (b.Style.Overflow <> '') and (b.Style.Overflow <> 'visible')
       and (cx >= b.X + b.W - 18) and (cx <= b.X + b.W + 2)
       and (docY >= b.Y + b.H - 18) and (docY <= b.Y + b.H + 2) then
    begin Result := t; Exit; end;
    t := t.Parent;
  end;
end;

{ The effective user-select at a point: 'text'/'all' if the element there opts in
  to selection, '' otherwise (including an explicit user-select:none, which stops
  the walk so a selectable ancestor underneath is not reached). }
function TextSelectAt(cx, cy: Single; out box: TLayoutBox): string;
var t: THTMLTag; b: TLayoutBox; docY: Single;
begin
  Result := ''; box := nil;
  if GRoot = nil then Exit;
  docY := cy + GScrollY;
  t := HitTest(GRoot, cx, docY, GScrollY);
  while t <> nil do
  begin
    b := FindBoxForTag(GRoot, t);
    if b <> nil then
    begin
      if b.Style.UserSelect = 'none' then Exit;
      if (b.Style.UserSelect = 'text') or (b.Style.UserSelect = 'all') then
      begin Result := b.Style.UserSelect; box := b; Exit; end;
    end;
    t := t.Parent;
  end;
end;

{ Track the grip drag: grow/shrink from the size captured at press. box-sizing is
  forced to border-box so the CSS width/height we write equal the border box and
  the grip stays under the cursor. Clamped to a sane minimum. }
procedure ApplyResize(cx, cy: Single);
var nw, nh: Single;
begin
  if GResizeTag = nil then Exit;
  nw := GResizeStartW + (cx - GResizeDownX);
  nh := GResizeStartH + (cy - GResizeDownY);
  if nw < 20 then nw := 20;
  if nh < 20 then nh := 20;
  GResizeTag.Style.AddOrSetValue('box-sizing', 'border-box');
  if (GResizeMode = 'both') or (GResizeMode = 'horizontal') then
    GResizeTag.Style.AddOrSetValue('width', IntToStr(Round(nw)) + 'px');
  if (GResizeMode = 'both') or (GResizeMode = 'vertical') then
    GResizeTag.Style.AddOrSetValue('height', IntToStr(Round(nh)) + 'px');
end;

{ Set a range's value from a touch X (snapped to step), so dragging works. }
procedure SetRangeFromX(tag: THTMLTag; screenX: Single);
var box: TLayoutBox; mn, mx, st, frac, val: Single;
begin
  box := FindBoxForTag(GRoot, tag);
  if (box = nil) or (box.W <= 0) then Exit;
  mn := StrToFloatDef(tag.GetAttribute('min'), 0);
  mx := StrToFloatDef(tag.GetAttribute('max'), 100);
  if mx <= mn then mx := mn + 1;
  st := StrToFloatDef(tag.GetAttribute('step'), 1); if st <= 0 then st := 1;
  frac := (screenX - box.X) / box.W;
  if frac < 0 then frac := 0; if frac > 1 then frac := 1;
  val := mn + frac * (mx - mn);
  val := mn + Round((val - mn) / st) * st;      // snap to step
  if val > mx then val := mx; if val < mn then val := mn;
  if Abs(val - Round(val)) < 0.001 then
    tag.Attributes.AddOrSetValue('value', IntToStr(Round(val)))
  else
    tag.Attributes.AddOrSetValue('value', FloatToStrF(val, ffGeneral, 6, 2));
end;

var
  GActiveTag: THTMLTag = nil;    // element with the :active pseudo-class (pressed)
  GHoverTag: THTMLTag = nil;     // element with the :hover pseudo-class (cursor/finger over)
  GHoverElem: THTMLTag = nil;    // the Tier-2 element whose OnHover last saw the pointer

{ Dirty layout so a pseudo-class change re-applies its CSS — but only when the
  sheet actually uses :hover/:active/:focus, so a normal page pays nothing. }
procedure PseudoDirty;
begin
  if (GSheet <> nil) and GSheet.HasInteractiveSelectors then GLayoutDirty := True;
end;

{ Set the :hover element (nil to clear). }
{ :hover applies to the element under the pointer AND all its ancestors (CSS
  Selectors 4). The hit test returns the deepest box — an <svg> icon inside a
  button, a nested block — so marking only that element left `.btn:hover`
  unmatched whenever the pointer was over a child box. Mark / clear the chain. }
procedure MarkHoverChain(T: THTMLTag; V: Boolean);
begin
  while T <> nil do begin T.IsHovered := V; T := T.Parent; end;
end;

procedure SetHoverTag(T: THTMLTag);
begin
  // text straight in a flex row is hit through an element the layout made for it and
  // frees with the next one: point at the row, which stays
  while (T <> nil) and (T.Parent <> nil) and (T.Parent.Children.IndexOf(T) < 0) do T := T.Parent;
  if T = GHoverTag then Exit;
  MarkHoverChain(GHoverTag, False);
  GHoverTag := T;
  MarkHoverChain(GHoverTag, True);
  PseudoDirty;
end;

{ Set the :active element (nil to clear). A press is the touch equivalent of a
  hover, so it drives BOTH :active and :hover — a page styled with either gives
  feedback on touch. On desktop the cursor already set hover; this is a no-op there. }
procedure SetActiveTag(T: THTMLTag);
begin
  if T <> GActiveTag then
  begin
    if GActiveTag <> nil then GActiveTag.IsActive := False;
    GActiveTag := T;
    if GActiveTag <> nil then GActiveTag.IsActive := True;
    PseudoDirty;
  end;
  SetHoverTag(T);
end;

{ All that Tag holds is about to be freed, and Tag as well when Itself. Every reference
  into it is dropped, and so are the boxes it was laid out in: the pointer can move,
  or press, before the next layout. }
procedure LetGoOf(Tag: THTMLTag; Itself: Boolean);

  function Within(T: THTMLTag): Boolean;
  begin
    if (T = Tag) and not Itself then Exit(False);
    while (T <> nil) and (T <> Tag) do T := T.Parent;
    Result := T <> nil;
  end;

  procedure DropBoxes(Box: TLayoutBox);
  var i: Integer;
  begin
    if Box = nil then Exit;
    for i := Box.Children.Count - 1 downto 0 do
      if Within(Box.Children[i].Tag) then Box.Children.Delete(i)      // the list owns its boxes
      else DropBoxes(Box.Children[i]);
  end;

begin
  if Tag = nil then Exit;
  if Within(GHoverTag) then       // what held it is still under the pointer, and marked so
    if Itself then GHoverTag := Tag.Parent else GHoverTag := Tag;
  if Within(GActiveTag) then GActiveTag := nil;
  if Within(GHoverElem) then GHoverElem := nil;
  if Within(GFocusedTag) then GFocusedTag := nil;
  if Within(GOpenSelect) then begin GOpenSelect := nil; GOptCount := 0; end;
  if Within(GOpenDate) then GOpenDate := nil;
  if Within(GRangeDrag) then GRangeDrag := nil;
  if Within(GResizeTag) then GResizeTag := nil;
  if Within(GFileTag) then GFileTag := nil;
  if Within(GAudioTag) then GAudioTag := nil;
  if Within(GAreaTag) then GAreaTag := nil;
  if (GDragBox <> nil) and Within(GDragBox.Tag) then GDragBox := nil;
  DropBoxes(GRoot);
  GLayoutDirty := True;
end;

procedure NodeGoing(Tag: THTMLTag); begin LetGoOf(Tag, True); end;

{ Clear `checked` from every radio in the same name-group as Tag. }
procedure ClearRadioGroup(Node: THTMLTag; const GroupName: string);
var c: THTMLTag;
begin
  if Node = nil then Exit;
  if (CtrlKind(Node) = ckRadio) and
     (Node.GetAttribute('name') = GroupName) then
    DelAttr(Node, 'checked');
  for c in Node.Children do ClearRadioGroup(c, GroupName);
end;

{ ---- interactive demo document (state → HTML) ------------------------- }
function BuildDemo: string;
var i: Integer; list, chips: string; hue: array[0..4] of string;
begin
  list := '';
  for i := 1 to 24 do
    list := list + '<div class="item">Scrollable row ' + IntToStr(i) + '</div>';
  hue[0] := '#4F46E5'; hue[1] := '#ff5aa0'; hue[2] := '#1aa85b';
  hue[3] := '#ffb020'; hue[4] := '#8b5cf6';
  chips := '';
  for i := 1 to 10 do
    chips := chips + '<span class="chip" style="background:' + hue[i mod 5] +
      '">' + IntToStr(i) + '</span>';
  Result :=
    '<!doctype html><html><head><style>' +
    'body{font-family:sans-serif;background:#fbfaf7;color:#15162e;margin:0;padding:16px}' +
    'h1{font-size:22px;margin:0 0 2px}.sub{color:#5b5c78;margin:0 0 16px;font-size:13px}' +
    '.card{background:#fff;border:1px solid #e6e5f0;border-radius:16px;padding:16px;margin-bottom:12px}' +
    '.big{font-size:40px;font-weight:bold;color:#4F46E5}' +
    '.btn{background:#4F46E5;color:#fff;border-radius:11px;padding:12px 18px;font-weight:bold;font-size:18px}' +
    '.btn2{background:#f3f2fb;color:#15162e;border:1px solid #e6e5f0;border-radius:11px;padding:12px 16px}' +
    '.rowc{display:flex;gap:10px;align-items:center}' +
    '.item{padding:12px;border-bottom:1px solid #eee}' +
    'input{border:1px solid #c9c8dd;border-radius:10px;padding:12px;font-size:16px}' +
    '.strip{overflow-x:auto;white-space:nowrap}' +
    '.chip{display:inline-block;vertical-align:middle;width:120px;height:80px;' +
      'border-radius:14px;color:#fff;font-size:28px;font-weight:bold;' +
      'text-align:center;padding-top:24px;margin-right:10px}' +
    '</style></head><body>' +
    '<h1>Interactive demo</h1>' +
    '<p class="sub">Vertical + horizontal scroll · fling · tap · type.</p>' +
    '<div class="card"><div class="rowc">' +
      '<span class="btn2" onclick="Counter:Dec()">' + #$E2#$88#$92 + '</span>' +
      '<span class="big" id="count">' + IntToStr(GCount) + '</span>' +
      '<span class="btn" onclick="Counter:Inc()">+</span>' +
      '<span class="btn2" onclick="Counter:Reset()">reset</span>' +
    '</div></div>' +
    '<div class="card">' +
      '<div class="sub" style="margin-bottom:8px">Autofocused &mdash; just start typing:</div>' +
      '<input type="text" value="" placeholder="Type something' +
        #$E2#$80#$A6 + '" autofocus>' +
    '</div>' +
    '<div class="sub" style="margin:0 0 6px">Swipe sideways ' + #$E2#$86#$94 + '</div>' +
    '<div class="card strip">' + chips + '</div>' +
    '<div class="card" style="padding:0">' + list + '</div>' +
    '</body></html>';
end;

{ ---- registered actions (the app model) ------------------------------- }
procedure SyncCount;
var el: THTMLTag;
begin
  if GParser = nil then Exit;
  el := FindById(GParser.Root, 'count');
  if el <> nil then begin SetElemText(el, IntToStr(GCount)); GLayoutDirty := True; end;
end;

procedure ActInc(const Args: string);   begin Inc(GCount); SyncCount; end;
procedure ActDec(const Args: string);   begin Dec(GCount); SyncCount; end;
procedure ActReset(const Args: string); begin GCount := 0; SyncCount; end;

{ set the text of an element by id and re-lay-out }
procedure SetById(const Id, Text: string);
var el: THTMLTag;
begin
  if GParser = nil then Exit;
  el := FindById(GParser.Root, Id);
  if el <> nil then begin SetElemText(el, Text); GLayoutDirty := True; end;
end;

{ HTTP demo: fetch a URL (arg) and drop the body into #result. The callback runs
  on the main thread via HttpPump, so touching the DOM is safe. }
procedure OnHttpResult(const R: TTina4HttpResponse);
begin
  if R.Ok then SetById('result', Copy(R.Body, 1, 4000))
  else if R.Error <> '' then SetById('result', 'Network error: ' + R.Error)
  else SetById('result', 'HTTP ' + IntToStr(R.Status) + #10 + Copy(R.Body, 1, 4000));
end;

procedure ActHttpGet(const Args: string);
begin
  SetById('result', 'Loading ' + Args + ' …');
  HttpGet(Trim(Args), @OnHttpResult);
end;

{ Split a two-argument action payload "'a', 'b'" into its unquoted parts, and drop
  a leading '#' off an id so both view.load('screen',…) and ('#screen',…) work. }
procedure SplitTwoArgs(const Args: string; out A, B: string);
var p: Integer;
begin
  p := Pos(',', Args);
  if p > 0 then begin A := Unquote(Trim(Copy(Args, 1, p - 1))); B := Unquote(Trim(Copy(Args, p + 1, MaxInt))); end
  else begin A := Unquote(Trim(Args)); B := ''; end;
  if (A <> '') and (A[1] = '#') then Delete(A, 1, 1);
end;

{ Built-in multi-screen navigation, callable straight from HTML with no app code:
    onclick="view.load('screen','views/profile.html')"   // file or URL → container
    onclick="view.show('screen','screen-profile')"        // inline <template> → container }
procedure ActViewLoad(const Args: string);
var a, b: string;
begin
  SplitTwoArgs(Args, a, b);
  if (a <> '') and (b <> '') then TinaLoadView(a, b);
end;

procedure ActViewShow(const Args: string);
var a, b: string;
begin
  SplitTwoArgs(Args, a, b);
  if (a <> '') and (b <> '') then TinaShowView(a, b);
end;

procedure EnsureActions;
begin
  if GActionsReady then Exit;
  RegisterAction('Counter:Inc', @ActInc);
  RegisterAction('Counter:Dec', @ActDec);
  RegisterAction('Counter:Reset', @ActReset);
  RegisterAction('Http:Get', @ActHttpGet);
  RegisterAction('view.load', @ActViewLoad);   // multi-screen: file/URL → container
  RegisterAction('view.show', @ActViewShow);   // multi-screen: <template> → container
  RegisterBuiltinActions;   // dialog.show/showModal/close + output.recalc
  GActionsReady := True;
end;

function BodyBg: TTina4Color; begin Result := $FFFBFAF7; end;

{ Focus the first input[autofocus] in the tree, if any. }
function AutofocusFirst(Node: THTMLTag): Boolean;
var c: THTMLTag;
begin
  Result := False;
  if Node = nil then Exit;
  if (CtrlKind(Node) in [ckTextInput, ckTextarea]) and
     Node.HasAttribute('autofocus') then
  begin FocusTag(Node); Exit(True); end;
  for c in Node.Children do
    if AutofocusFirst(c) then Exit(True);
end;

{ ---- <include src="…"> — fetch an HTML snippet and splice it into the DOM ----

  <include> is replaced (not wrapped) by the fetched fragment, so its content
  joins the parent flow naturally. The fetch is async; a stable marker attribute
  lets the callback re-find the node, so an intervening re-parse can't dangle.
  Auth travels as headers: a global default (HttpSetHeader) OR per-tag
  attributes — authorization="Bearer …" / bearer="…" — which Frond can template
  in. `sandbox` neutralises a remote/untrusted snippet (drops script/iframe/
  object/embed and every on* handler) for adverts and third-party content. }

var
  GIncSeq: Integer = 0;                 // unique marker per include
  GIncPending: TStringList = nil;       // reqId → "marker|src"
  GViewPending: TStringList = nil;      // reqId → "containerId|src" (TinaLoadView)

procedure LoadIncludes(Root: THTMLTag); forward;
procedure InjectInclude(const Marker, Html: string); forward;
procedure OnIncludeResult(const R: TTina4HttpResponse); forward;

{ Strip interactivity from an untrusted subtree: dangerous tags + on* handlers. }
procedure SandboxSubtree(Node: THTMLTag);
var i: Integer; c: THTMLTag; keys: array of string; k: string;
begin
  if Node = nil then Exit;
  for i := Node.Children.Count - 1 downto 0 do
  begin
    c := Node.Children[i];
    if SameText(c.TagName, 'script') or SameText(c.TagName, 'iframe')
       or SameText(c.TagName, 'object') or SameText(c.TagName, 'embed') then
    begin
      Node.Children.Delete(i); c.Parent := nil; c.Free; Continue;
    end;
    SandboxSubtree(c);
  end;
  if Node.Attributes <> nil then
  begin
    SetLength(keys, 0);
    for k in Node.Attributes.Keys do
      if (Length(k) >= 2) and SameText(Copy(k, 1, 2), 'on') then
      begin SetLength(keys, Length(keys) + 1); keys[High(keys)] := k; end;
    for k in keys do Node.Attributes.Remove(k);
  end;
end;

function FindByMarker(Node: THTMLTag; const Marker: string): THTMLTag;
var c: THTMLTag;
begin
  Result := nil;
  if Node = nil then Exit;
  if Node.GetAttribute('data-tina4-inc') = Marker then Exit(Node);
  for c in Node.Children do
  begin
    Result := FindByMarker(c, Marker);
    if Result <> nil then Exit;
  end;
end;

{ A src that goes over the network (fetched async via the HTTP backend). Anything
  else — a relative or absolute disk path — is read straight off local storage. }
function IsHttpUrl(const Src: string): Boolean;
var s: string;
begin
  s := LowerCase(Src);
  Result := (Pos('http://', s) = 1) or (Pos('https://', s) = 1);
end;

{ Per-include auth header, from attributes (Frond can template the value in). }
function IncHeadersOf(Node: THTMLTag): string;
begin
  if Node.HasAttribute('authorization') then
    Result := 'Authorization: ' + Node.GetAttribute('authorization')
  else if Node.HasAttribute('bearer') then
    Result := 'Authorization: Bearer ' + Node.GetAttribute('bearer')
  else
    Result := '';
end;

procedure InjectInclude(const Marker, Html: string);
var
  inc, parent, c: THTMLTag; fragP: THTMLParser; newNodes: TList<THTMLTag>;
  i, idx, k: Integer; sandboxed: Boolean;
begin
  if GParser = nil then Exit;
  inc := FindByMarker(GParser.Root, Marker);
  if inc = nil then Exit;                 // node gone (a re-parse happened)
  parent := inc.Parent;
  if parent = nil then Exit;
  idx := parent.Children.IndexOf(inc);
  if idx < 0 then Exit;
  sandboxed := inc.HasAttribute('sandbox');
  fragP := THTMLParser.Create;
  newNodes := TList<THTMLTag>.Create;
  try
    fragP.Parse(Html);
    for i := 0 to fragP.StyleBlocks.Count - 1 do   // fragment's own <style>
      GSheet.AddCSS(fragP.StyleBlocks[i]);
    while fragP.Root.Children.Count > 0 do          // detach so Free won't take them
    begin
      c := fragP.Root.Children[0];
      fragP.Root.Children.Delete(0);
      c.Parent := nil;
      if sandboxed then SandboxSubtree(c);
      newNodes.Add(c);
    end;
    LetGoOf(inc, True);
    parent.Children.Delete(idx);                    // replace <include> with the nodes
    inc.Parent := nil;
    for k := newNodes.Count - 1 downto 0 do
    begin
      newNodes[k].Parent := parent;
      parent.Children.Insert(idx, newNodes[k]);
    end;
    inc.Free;
    for k := 0 to newNodes.Count - 1 do             // includes nested in the fragment
      LoadIncludes(newNodes[k]);
  finally
    newNodes.Free;
    fragP.Free;
  end;
  GLayoutDirty := True;
end;

procedure OnIncludeResult(const R: TTina4HttpResponse);
var v, marker, src, msg: string; p: Integer;
begin
  if GIncPending = nil then Exit;
  v := GIncPending.Values[IntToStr(R.Id)];
  if v = '' then Exit;
  GIncPending.Values[IntToStr(R.Id)] := '';
  p := Pos('|', v);
  marker := Copy(v, 1, p - 1); src := Copy(v, p + 1, MaxInt);
  if R.Ok then
  begin
    CachePut('inc:' + src, R.Body, 300);            // 5-min cache
    InjectInclude(marker, R.Body);
  end
  else
  begin
    if R.Error <> '' then msg := R.Error else msg := 'HTTP ' + IntToStr(R.Status);
    InjectInclude(marker,
      '<div style="color:#b00020;font-size:12px;padding:6px">include failed: '
      + msg + '</div>');
  end;
end;

procedure CollectIncludes(Node: THTMLTag; List: TList<THTMLTag>);
var c: THTMLTag;
begin
  if Node = nil then Exit;
  if SameText(Node.TagName, 'include') and Node.HasAttribute('src')
     and not Node.HasAttribute('data-tina4-inc') then
  begin
    Inc(GIncSeq);
    Node.Attributes.AddOrSetValue('data-tina4-inc', IntToStr(GIncSeq));
    List.Add(Node);
  end;
  for c in Node.Children do CollectIncludes(c, List);
end;

procedure ProcessInclude(Node: THTMLTag);
var src, hdrs, cached, marker, body: string; reqId: Integer;
begin
  marker := Node.GetAttribute('data-tina4-inc');
  src := Trim(Node.GetAttribute('src'));
  if src = '' then Exit;
  if CacheGet('inc:' + src, cached) then
  begin
    InjectInclude(marker, cached);                  // instant, from cache
    Exit;
  end;
  // Local partial: an embedded page (compiled into the binary) wins over disk, so
  // a single-binary app needs no files; otherwise read off the shell's asset/
  // bundle base. Either way splice synchronously — only an http(s) src is async.
  if not IsHttpUrl(src) then
  begin
    if TryGetEmbeddedPage(src, body) then
      InjectInclude(marker, body)
    else if (GCanvas <> nil) and GCanvas.ReadLocalFile(src, body) then
    begin
      CachePut('inc:' + src, body, 300);
      InjectInclude(marker, body);
    end
    else
      InjectInclude(marker,
        '<div style="color:#b00020;font-size:12px;padding:6px">include not found: '
        + src + '</div>');
    Exit;
  end;
  if GIncPending = nil then GIncPending := TStringList.Create;
  hdrs := IncHeadersOf(Node);
  reqId := HttpGetEx(src, hdrs, @OnIncludeResult);
  GIncPending.Values[IntToStr(reqId)] := marker + '|' + src;
end;

{ Scan the tree, mark every un-loaded <include>, then fetch/inject each. Marking
  before processing keeps the traversal clean of the mutations inject causes. }
procedure LoadIncludes(Root: THTMLTag);
var list: TList<THTMLTag>; i: Integer;
begin
  list := TList<THTMLTag>.Create;
  try
    CollectIncludes(Root, list);
    for i := 0 to list.Count - 1 do ProcessInclude(list[i]);
  finally
    list.Free;
  end;
end;

{ ---- Runtime view swapping (TinaSetViewHtml / TinaLoadView) ---------------
  Replace the children of #ContainerId with a parsed fragment, live. Shares the
  detach-and-splice shape of InjectInclude, but swaps a container's CONTENTS
  rather than replacing a single <include> placeholder. }
{ Deep-copy a source subtree's author fields (tag/text/attributes/inline style +
  children). Pseudo/focus flags and computed style are rebuilt at layout, so they
  are intentionally not copied. Used by TinaShowView to clone an inert <template>. }
function CloneTag(Src: THTMLTag): THTMLTag;
var k: string; i: Integer; cc: THTMLTag;
begin
  Result := THTMLTag.Create;
  Result.TagName := Src.TagName;
  Result.Text := Src.Text;
  for k in Src.Attributes.Keys do Result.Attributes.AddOrSetValue(k, Src.Attributes[k]);
  for k in Src.Style.Keys do Result.Style.AddOrSetValue(k, Src.Style[k]);
  for i := 0 to Src.Children.Count - 1 do
  begin
    cc := CloneTag(Src.Children[i]);
    cc.Parent := Result;
    Result.Children.Add(cc);
  end;
end;

{ Free #host's current children (the outgoing screen), once nothing points into them
  any more. Null each Parent first so the self-detaching destructor doesn't mutate
  the list mid-free (as Parse does). }
procedure ClearHostChildren(host: THTMLTag);
var i: Integer;
begin
  LetGoOf(host, False);
  for i := host.Children.Count - 1 downto 0 do
  begin
    host.Children[i].Parent := nil;
    host.Children[i].Free;
  end;
  host.Children.Clear;
end;

procedure TinaSetViewHtml(const ContainerId, Html: string);
var
  host, c: THTMLTag; fragP: THTMLParser; newNodes: TList<THTMLTag>;
  i, k: Integer;
begin
  if GParser = nil then Exit;
  host := FindById(GParser.Root, ContainerId);
  if host = nil then Exit;                 // unknown container → no-op
  ClearHostChildren(host);
  fragP := THTMLParser.Create;
  newNodes := TList<THTMLTag>.Create;
  try
    fragP.Parse(Html);
    if GSheet <> nil then                   // the view's own <style> blocks
      for i := 0 to fragP.StyleBlocks.Count - 1 do
        GSheet.AddCSS(fragP.StyleBlocks[i]);
    while fragP.Root.Children.Count > 0 do  // detach so Free won't take them
    begin
      c := fragP.Root.Children[0];
      fragP.Root.Children.Delete(0);
      c.Parent := host;
      newNodes.Add(c);
      host.Children.Add(c);
    end;
    for k := 0 to newNodes.Count - 1 do     // any <include src> inside the view
      LoadIncludes(newNodes[k]);
  finally
    newNodes.Free;
    fragP.Free;
  end;
  GLayoutDirty := True;                      // relayout before the next paint
end;

procedure OnViewResult(const R: TTina4HttpResponse);
var v, cid, src, msg: string; p: Integer;
begin
  if GViewPending = nil then Exit;
  v := GViewPending.Values[IntToStr(R.Id)];
  if v = '' then Exit;
  GViewPending.Values[IntToStr(R.Id)] := '';
  p := Pos('|', v);
  cid := Copy(v, 1, p - 1); src := Copy(v, p + 1, MaxInt);
  if R.Ok then
  begin
    CachePut('view:' + src, R.Body, 300);
    TinaSetViewHtml(cid, R.Body);
  end
  else
  begin
    if R.Error <> '' then msg := R.Error else msg := 'HTTP ' + IntToStr(R.Status);
    TinaSetViewHtml(cid,
      '<div style="color:#b00020;font-size:12px;padding:6px">view failed: '
      + msg + '</div>');
  end;
end;

procedure TinaLoadView(const ContainerId, Src: string);
var s, body, cached: string; reqId: Integer;
begin
  if GParser = nil then Exit;
  s := Trim(Src);
  if s = '' then Exit;
  if not IsHttpUrl(s) then                   // embedded page → disk file → swap now
  begin
    if TryGetEmbeddedPage(s, body) then
      TinaSetViewHtml(ContainerId, body)
    else if (GCanvas <> nil) and GCanvas.ReadLocalFile(s, body) then
      TinaSetViewHtml(ContainerId, body)
    else
      TinaSetViewHtml(ContainerId,
        '<div style="color:#b00020;font-size:12px;padding:6px">view not found: '
        + s + '</div>');
    Exit;
  end;
  if CacheGet('view:' + s, cached) then      // http(s), warm cache → instant
  begin
    TinaSetViewHtml(ContainerId, cached);
    Exit;
  end;
  if GViewPending = nil then GViewPending := TStringList.Create;
  reqId := HttpGetEx(s, '', @OnViewResult);  // cold → fetch, swap on arrival
  GViewPending.Values[IntToStr(reqId)] := ContainerId + '|' + s;
end;

procedure TinaShowView(const ContainerId, SourceId: string);
var host, src, cc: THTMLTag; i: Integer; added: TList<THTMLTag>;
begin
  if GParser = nil then Exit;
  host := FindById(GParser.Root, ContainerId);
  src  := FindById(GParser.Root, SourceId);
  if (host = nil) or (src = nil) then Exit;  // unknown container/template → no-op
  ClearHostChildren(host);
  added := TList<THTMLTag>.Create;
  try
    for i := 0 to src.Children.Count - 1 do  // clone (source <template> stays intact)
    begin
      cc := CloneTag(src.Children[i]);
      cc.Parent := host;
      host.Children.Add(cc);
      added.Add(cc);
    end;
    for i := 0 to added.Count - 1 do         // resolve any <include src> in the clone
      LoadIncludes(added[i]);
  finally
    added.Free;
  end;
  GLayoutDirty := True;
end;

{ Full re-parse: build DOM + stylesheet + engine + layout. }
{ @font-face: hand each declared (family, url) to the canvas so the shell can
  fetch + disk-cache it (like an <img>) and make the family name resolvable.
  Registration is idempotent per family — the shell caches the file, and we
  skip families already handed over this session. }
procedure LoadFontFaces;
var
  i: Integer;
  fam, url, key: string;
begin
  if (GSheet = nil) or (GCanvas = nil) then Exit;
  if GFontsDone = nil then
  begin
    GFontsDone := TStringList.Create;
    GFontsDone.Sorted := True;
    GFontsDone.Duplicates := dupIgnore;
  end;
  for i := 0 to GSheet.FontFaceCount - 1 do
  begin
    GSheet.GetFontFace(i, fam, url);
    if (fam = '') or (url = '') then Continue;
    key := LowerCase(fam) + '|' + url;
    if GFontsDone.IndexOf(key) >= 0 then Continue;
    GFontsDone.Add(key);
    GCanvas.RegisterFont(fam, url);   // shell fetches/caches + registers
  end;
end;

{ Fill a `result="#id"` target with a decoded scan value. A form control renders
  its `value` attribute (what the engine also reads back), so set that; any other
  element takes the text as content. }
procedure ApplyResultFill(const Sel, Val: string);
var s: string; el: THTMLTag;
begin
  s := Trim(Sel);
  if s = '' then Exit;
  if (Length(s) > 0) and (s[1] = '#') then Delete(s, 1, 1);
  if GParser = nil then Exit;
  el := FindById(GParser.Root, s);
  if el = nil then Exit;
  if SameText(el.TagName, 'input') or SameText(el.TagName, 'textarea')
     or SameText(el.TagName, 'codearea') or SameText(el.TagName, 'select') then
    SetAttr(el, 'value', Val)
  else
    SetElemText(el, Val);
  GLayoutDirty := True;
end;

procedure ParseDoc(W: Single);
var i: Integer; GImportSL: TStringList; linkHref, linkCss: string;
begin
  BlurAll;
  if GParser <> nil then LetGoOf(GParser.Root, True);       // the old DOM is about to be freed
  GHoverTag := nil;
  if GParser <> nil then FreeAndNil(GParser);
  if GSheet <> nil then FreeAndNil(GSheet);
  if GEngine <> nil then FreeAndNil(GEngine);
  if GRoot <> nil then FreeAndNil(GRoot);
  GParser := THTMLParser.Create;
  GParser.Parse(GHtml);
  GSheet := TCSSStyleSheet.Create;
  // registered custom elements' default CSS goes in FIRST (UA-like) so author
  // rules override it
  if ElementsDefaultCSS <> '' then GSheet.AddCSS(ElementsDefaultCSS);
  // <link rel="stylesheet" href="…">: load each as a BASE sheet (before the page's
  // own <style> so author rules win). Resolved like any other local resource —
  // embedded page store → shell asset/bundle base (ReadLocalFile) → disk — so a
  // default stylesheet (e.g. assets/tina4pascal.css) applies on desktop AND mobile.
  for i := 0 to GParser.LinkHrefs.Count - 1 do
  begin
    linkHref := GParser.LinkHrefs[i]; linkCss := '';
    if TryGetEmbeddedPage(linkHref, linkCss) then
      GSheet.AddCSS(linkCss)
    else if (GCanvas <> nil) and GCanvas.ReadLocalFile(linkHref, linkCss) then
      GSheet.AddCSS(linkCss)
    else if FileExists(linkHref) then
    begin
      GImportSL := TStringList.Create;
      try GImportSL.LoadFromFile(linkHref); GSheet.AddCSS(GImportSL.Text);
      finally GImportSL.Free; end;
    end;
  end;
  for i := 0 to GParser.StyleBlocks.Count - 1 do
    GSheet.AddCSS(GParser.StyleBlocks[i]);
  // @import: best-effort local-file load (drain by index → nested imports too).
  // Remote @import is served by the desktop host that owns the fetch cache.
  i := 0;
  while i < GSheet.ImportHrefs.Count do
  begin
    if FileExists(GSheet.ImportHrefs[i]) then
    begin
      GImportSL := TStringList.Create;
      try GImportSL.LoadFromFile(GSheet.ImportHrefs[i]); GSheet.AddCSS(GImportSL.Text);
      finally GImportSL.Free; end;
    end;
    Inc(i);
  end;
  GSheet.SetMediaContext(W, GViewH, GDarkMode);   // @media: viewport width + dark scheme
  LoadFontFaces;                          // @font-face: register downloadable fonts
  { The page's DOM is ready: let the app put its initial state on it BEFORE the
    first layout, so frame 1 shows the app's state, not the template defaults.
    The build below reads the mutated tree, so their dirty flag is spent. }
  BuiltinsRoot := GParser.Root;
  FireDocumentReady;
  BuiltinsDirty := False;
  GEngine := TLayoutEngine.Create(GCanvas, GSheet);
  GRoot := GEngine.Build(GParser.Root, W, GViewH);
  GLayoutW := W; GLayoutViewH := GViewH;
  GDocDirty := False; GLayoutDirty := False;
  if AutofocusFirst(GParser.Root) then GAutoKeyboard := True;
  LoadIncludes(GParser.Root);            // fetch + splice any <include src="…">
  BuiltinsRoot := GParser.Root;          // built-in dialog.*/output.* act on this DOM
  RecalcOutputs(GParser.Root);           // seed <output> formulas
end;

{ Layout-only rebuild: keep the (mutated) DOM, rebuild boxes from it. }
type
  TScrollKept = record Tag: THTMLTag; Top, Left: Single; end;
var
  GKept: array of TScrollKept;
  GToEnd: string = '';                    // ids of the scrollers to put at their ends, a line each

procedure KeepScroll(Box: TLayoutBox);
var i: Integer;
begin
  if (Box.Tag <> nil) and ((Box.ScrollTop <> 0) or (Box.ScrollLeft <> 0)) then
  begin
    SetLength(GKept, Length(GKept) + 1);
    with GKept[High(GKept)] do begin Tag := Box.Tag; Top := Box.ScrollTop; Left := Box.ScrollLeft; end;
  end;
  for i := 0 to Box.Children.Count - 1 do KeepScroll(Box.Children[i]);
end;

procedure RestoreScroll;
var i: Integer; b: TLayoutBox;
begin
  for i := 0 to High(GKept) do
  begin
    b := FindBoxForTag(GRoot, GKept[i].Tag);
    if b = nil then Continue;
    if b.Scrollable  then b.ScrollTop  := Max(0, Min(b.MaxScroll,  GKept[i].Top));
    if b.ScrollableX then b.ScrollLeft := Max(0, Min(b.MaxScrollX, GKept[i].Left));
  end;
  GKept := nil;
end;

procedure LayoutDoc(W: Single);
var dragged: THTMLTag;
begin
  if GParser = nil then begin ParseDoc(W); Exit; end;
  GKept := nil; dragged := nil;
  if GRoot <> nil then
  begin
    KeepScroll(GRoot);                    // the boxes are made anew; a scroller stays where it was
    if GDragBox <> nil then dragged := GDragBox.Tag;
  end;
  GDragBox := nil;                        // it is freed with the old boxes
  if GEngine <> nil then FreeAndNil(GEngine);
  if GRoot <> nil then FreeAndNil(GRoot);
  GSheet.SetMediaContext(W, GViewH, GDarkMode);   // @media context may have changed
  GEngine := TLayoutEngine.Create(GCanvas, GSheet);
  GRoot := GEngine.Build(GParser.Root, W, GViewH);
  RestoreScroll;
  if dragged <> nil then GDragBox := FindBoxForTag(GRoot, dragged);
  GLayoutW := W; GLayoutViewH := GViewH;
  GLayoutDirty := False;
end;

function MaxScroll: Single;
begin
  if GRoot = nil then Exit(0);
  Result := GRoot.H - GViewH;
  if Result < 0 then Result := 0;
end;

procedure ClampScroll;
begin
  if GScrollY < 0 then GScrollY := 0;
  if GScrollY > MaxScroll then GScrollY := MaxScroll;
end;

{ After a keyboard-driven focus change, nudge the page so the focused field
  sits in the top part of the viewport (above where the keyboard will cover). }
procedure ScrollFocusedIntoView;
var box: TLayoutBox; top, margin: Single;
begin
  if not GScrollToFocus then Exit;
  GScrollToFocus := False;
  if (GFocusedTag = nil) or (GRoot = nil) then Exit;
  box := FindBoxForTag(GRoot, GFocusedTag);
  if box = nil then Exit;
  margin := 24;
  top := box.Y - GScrollY;                       // current screen-y
  if top < margin then
    GScrollY := box.Y - margin
  else if top + box.H > GViewH * 0.45 then        // keep clear of the keyboard
    GScrollY := box.Y - GViewH * 0.45 + box.H;
end;

{ ---- select dropdown overlay ------------------------------------------ }

procedure CloseSelect;
begin
  if GOpenSelect <> nil then GOpenSelect.IsFocused := False;
  GOpenSelect := nil; GOptCount := 0; GLayoutDirty := True;
end;

{ Flatten a <select> into overlay rows in document order: each <optgroup>
  contributes a non-selectable label row followed by its <option> children;
  loose <option>s contribute themselves. The paint and tap handlers walk the
  identical list so row indices line up. }
procedure CollectSelectRows(sel: THTMLTag; list: Classes.TList);
var c, gc: THTMLTag;
begin
  for c in sel.Children do
    if SameText(c.TagName, 'option') then list.Add(c)
    else if SameText(c.TagName, 'optgroup') then
    begin
      list.Add(c);                       // group label row
      for gc in c.Children do
        if SameText(gc.TagName, 'option') then list.Add(gc);
    end;
end;

{ True if this row is a group label (not selectable). }
function IsOptGroupRow(c: THTMLTag): Boolean;
begin
  Result := SameText(c.TagName, 'optgroup');
end;

{ Paint the open <select>'s option list on top of the page. Selected row gets a
  ✓ + indigo label on a tinted panel, matching a native picker. }
procedure PaintSelectOverlay(cssW, cssH: Single);
const
  CHECK = #$E2#$9C#$93;   // ✓
  INK = $FF15162E; BLUE = $FF2B41E6; TINT = $FFEFF1FE; BORDER = $FFE6E5F0;
var
  box: TLayoutBox; opts: Classes.TList; c: THTMLTag; i: Integer;
  bx, by, bw, panelH, rowY, textY, lblX: Single; cur, txt: string; sel: Boolean;
begin
  GOptCount := 0;
  if (GOpenSelect = nil) or (GRoot = nil) then Exit;
  box := FindBoxForTag(GRoot, GOpenSelect);
  if box = nil then begin CloseSelect; Exit; end;
  opts := Classes.TList.Create;
  try
    CollectSelectRows(GOpenSelect, opts);
    if opts.Count = 0 then begin CloseSelect; Exit; end;
    GOptCount := opts.Count;
    bx := box.X; by := box.Y - GScrollY + box.H + 6; bw := box.W;
    panelH := opts.Count * GOptRowH + 12;
    if by + panelH > cssH then by := box.Y - GScrollY - panelH - 6;  // flip above
    if by < 6 then by := 6;
    GOverX := bx; GOverY := by; GOverW := bw;
    cur := GOpenSelect.GetAttribute('value');
    // default = first actual option (skip any leading group label)
    if cur = '' then
      for i := 0 to opts.Count - 1 do
        if not IsOptGroupRow(THTMLTag(opts[i])) then
        begin cur := InnerText(THTMLTag(opts[i])); Break; end;
    lblX := bx + 42;
    // soft drop shadow (a couple of translucent, offset rounded rects)
    GCanvas.FillRoundRect(bx - 1, by + 7, bw + 2, panelH, 16, $14000000);
    GCanvas.FillRoundRect(bx, by + 3, bw, panelH, 16, $10000000);
    GCanvas.FillRoundRect(bx, by, bw, panelH, 16, $FFFFFFFF);
    GCanvas.StrokeRoundRect(bx, by, bw, panelH, 16, 1, BORDER);
    for i := 0 to opts.Count - 1 do
    begin
      c := THTMLTag(opts[i]);
      rowY := by + 6 + i * GOptRowH;
      GOptTop[i] := rowY;
      textY := rowY + (GOptRowH - 17) / 2;
      if IsOptGroupRow(c) then
      begin
        // non-selectable group label: bold, muted, no ✓
        GCanvas.DrawText(bx + 14, textY, c.GetAttribute('label'), 14, [tfsBold], BORDER);
        Continue;
      end;
      txt := InnerText(c);
      sel := (c.GetAttribute('value') = cur) or (txt = cur);
      if sel then
      begin
        GCanvas.FillRoundRect(bx + 6, rowY, bw - 12, GOptRowH, 9, TINT);
        GCanvas.DrawText(bx + 16, textY, CHECK, 16, [tfsBold], BLUE);
        GCanvas.DrawText(lblX, textY, txt, 17, [tfsBold], BLUE);
      end
      else
        // indent options that live inside an <optgroup>
        if (c.Parent <> nil) and SameText(c.Parent.TagName, 'optgroup') then
          GCanvas.DrawText(lblX + 14, textY, txt, 17, [], INK)
        else
          GCanvas.DrawText(lblX, textY, txt, 17, [], INK);
    end;
  finally
    opts.Free;
  end;
end;

{ A tap at (cx,cy) screen px while the dropdown is open: pick a row or dismiss. }
procedure HandleOverlayTap(cx, cy: Single);
var opts: Classes.TList; i: Integer; c: THTMLTag; v: string;
begin
  if (cx >= GOverX) and (cx <= GOverX + GOverW) then
    for i := 0 to GOptCount - 1 do
      if (cy >= GOptTop[i]) and (cy < GOptTop[i] + GOptRowH) then
      begin
        opts := Classes.TList.Create;
        try
          CollectSelectRows(GOpenSelect, opts);
          if i < opts.Count then
          begin
            c := THTMLTag(opts[i]);
            if not IsOptGroupRow(c) then   // group labels are not selectable
            begin
              if c.HasAttribute('value') then v := c.GetAttribute('value')
              else v := InnerText(c);
              SetAttr(GOpenSelect, 'value', v);
            end;
          end;
        finally opts.Free; end;
        Break;
      end;
  CloseSelect;   // any tap closes it
end;

{ ---- <input type=date> calendar overlay ------------------------------- }

function MonName(M: Integer): string;
const N: array[1..12] of string = ('January','February','March','April','May',
  'June','July','August','September','October','November','December');
begin
  if (M >= 1) and (M <= 12) then Result := N[M] else Result := '';
end;

procedure CloseDate;
begin
  if GOpenDate <> nil then GOpenDate.IsFocused := False;
  GOpenDate := nil; GLayoutDirty := True;
end;

{ Open the calendar for a date control, starting on the value's month (or today). }
procedure OpenDate(Ctrl: THTMLTag);
var iso: string; y, mo, d, e: Integer;
begin
  BlurAll;
  GOpenDate := Ctrl; Ctrl.IsFocused := True;
  iso := Trim(Ctrl.GetAttribute('value'));
  if Length(iso) >= 10 then
  begin
    Val(Copy(iso,1,4), y, e); if e <> 0 then y := 0;
    Val(Copy(iso,6,2), mo, e); if (e <> 0) or (mo < 1) or (mo > 12) then mo := 0;
  end
  else begin y := 0; mo := 0; end;
  if (y = 0) or (mo = 0) then begin y := YearOf(Date); mo := MonthOf(Date); end;
  GCalYear := y; GCalMonth := mo;
  GLayoutDirty := True;
end;

{ Paint the month calendar on top of the page. Header ‹ Month YYYY ›, weekday
  row, a 6×7 day grid (today ringed, selected filled), and a Today button. }
procedure PaintDateOverlay(cssW, cssH: Single);
const
  INK=$FF15162E; BLUE=$FF2B41E6; TINT=$FFEFF1FE; BORDER=$FFE6E5F0;
  MUTED=$FF9698B4; PAPER=$FFFFFFFF;
  DOW: array[0..6] of string = ('Su','Mo','Tu','We','Th','Fr','Sa');
var
  box: TLayoutBox; bx, by, pad, w, h, titleY, aY, cx, cy: Single;
  i, col, row, day, selY, selMo, selD, e, tY, tMo, tD: Integer;
  title, iso, cell: string; isToday, isSel: Boolean;
begin
  if (GOpenDate = nil) or (GRoot = nil) then Exit;
  box := FindBoxForTag(GRoot, GOpenDate);
  if box = nil then begin CloseDate; Exit; end;

  pad := 12; GCalCellW := 46; GCalCellH := 44;   // finger-friendly tap targets
  w := 7 * GCalCellW + 2 * pad;                 // 346 (fits a 375px phone)
  GCalHdrH := 52;
  h := GCalHdrH + 26 + 6 * GCalCellH + 48 + pad; // header + dow + 6 rows + footer
  bx := box.X; by := box.Y - GScrollY + box.H + 6;
  if bx + w > cssW then bx := cssW - w - 6;
  if bx < 6 then bx := 6;
  if by + h > cssH then by := box.Y - GScrollY - h - 6;   // flip above
  if by < 6 then by := 6;
  GCalX := bx; GCalW := w;

  GCalDays := DaysInAMonth(GCalYear, GCalMonth);
  GCalFirstDow := DayOfWeek(EncodeDate(GCalYear, GCalMonth, 1)) - 1;  // 0=Sun

  // panel + soft shadow (rounded border to match the rounded fill — no square
  // corners poking out behind it)
  GCanvas.FillRoundRect(bx - 1, by + 8, w + 2, h, 18, $14000000);
  GCanvas.FillRoundRect(bx, by, w, h, 18, PAPER);
  GCanvas.StrokeRoundRect(bx, by, w, h, 18, 1, BORDER);

  // header: « year‹ month  Title  month› year »  (arrows uniform size, all
  // vertically centred on the title's line so they sit level)
  GCalHdrY := by;
  titleY := by + (GCalHdrH - 16) / 2;
  aY := by + (GCalHdrH - 19) / 2;
  GCanvas.DrawText(bx + 14, aY, #$C2#$AB, 19, [tfsBold], BLUE);          // « year prev
  GCanvas.DrawText(bx + 38, aY, #$E2#$80#$B9, 19, [tfsBold], BLUE);      // ‹ month prev
  GCanvas.DrawText(bx + w - 40, aY, #$E2#$80#$BA, 19, [tfsBold], BLUE);  // › month next
  GCanvas.DrawText(bx + w - 26, aY, #$C2#$BB, 19, [tfsBold], BLUE);      // » year next
  title := MonName(GCalMonth) + ' ' + IntToStr(GCalYear);
  GCanvas.DrawText(bx + (w - GCanvas.MeasureText(title, 16, [tfsBold]).Width) / 2,
    titleY, title, 16, [tfsBold], INK);

  // weekday labels
  for i := 0 to 6 do
    GCanvas.DrawText(bx + pad + i * GCalCellW + (GCalCellW - 16) / 2,
      by + GCalHdrH, DOW[i], 12, [tfsBold], MUTED);

  // selected + today
  selY := 0; selMo := 0; selD := 0;
  iso := Trim(GOpenDate.GetAttribute('value'));
  if Length(iso) >= 10 then
  begin
    Val(Copy(iso,1,4), selY, e); Val(Copy(iso,6,2), selMo, e); Val(Copy(iso,9,2), selD, e);
  end;
  tY := YearOf(Date); tMo := MonthOf(Date); tD := DayOf(Date);

  GCalGridY := by + GCalHdrH + 26;
  for day := 1 to GCalDays do
  begin
    i := GCalFirstDow + day - 1;
    col := i mod 7; row := i div 7;
    cx := bx + pad + col * GCalCellW;
    cy := GCalGridY + row * GCalCellH;
    isSel := (selY = GCalYear) and (selMo = GCalMonth) and (selD = day);
    isToday := (tY = GCalYear) and (tMo = GCalMonth) and (tD = day);
    if isSel then
      GCanvas.FillRoundRect(cx + 3, cy + 2, GCalCellW - 6, GCalCellH - 6, 9, BLUE)
    else if isToday then
      GCanvas.StrokeRoundRect(cx + 3, cy + 2, GCalCellW - 6, GCalCellH - 6, 9, 1.5, BLUE);
    cell := IntToStr(day);
    if isSel then
      GCanvas.DrawText(cx + (GCalCellW - GCanvas.MeasureText(cell,15,[tfsBold]).Width)/2,
        cy + 10, cell, 15, [tfsBold], PAPER)
    else
      GCanvas.DrawText(cx + (GCalCellW - GCanvas.MeasureText(cell,15,[]).Width)/2,
        cy + 10, cell, 15, [], INK);
  end;

  // footer: Today
  GCalTodayH := 34;
  GCalTodayY := by + h - GCalTodayH - 8;
  GCanvas.FillRoundRect(bx + pad, GCalTodayY, w - 2 * pad, GCalTodayH, 9, TINT);
  GCanvas.DrawText(bx + (w - GCanvas.MeasureText('Today', 14, [tfsBold]).Width) / 2,
    GCalTodayY + 9, 'Today', 14, [tfsBold], BLUE);
end;

{ A tap while the calendar is open: nav arrows keep it open; a day / Today picks. }
procedure HandleDateOverlayTap(cx, cy: Single);
var i, col, row, day: Integer; iso: string;
begin
  // header arrows: « year- | ‹ month- (left) … month+ › | » year+ (right)
  if (cy >= GCalHdrY) and (cy < GCalHdrY + GCalHdrH) then
  begin
    if (cx >= GCalX) and (cx < GCalX + 28) then
    begin                                                           // « year prev
      if GetTickCount64 - GYearMinusMs < 400 then
        begin GCalYear := GCalYear - 9; GYearMinusMs := 0; end      // 2nd tap → −10 total
      else begin Dec(GCalYear); GYearMinusMs := GetTickCount64; end;
      GLayoutDirty := True; Exit;
    end;
    if (cx >= GCalX + 28) and (cx < GCalX + 56) then
    begin Dec(GCalMonth); if GCalMonth < 1 then begin GCalMonth := 12; Dec(GCalYear); end;
      GLayoutDirty := True; Exit; end;                              // ‹
    if (cx >= GCalX + GCalW - 56) and (cx < GCalX + GCalW - 28) then
    begin Inc(GCalMonth); if GCalMonth > 12 then begin GCalMonth := 1; Inc(GCalYear); end;
      GLayoutDirty := True; Exit; end;                              // ›
    if (cx >= GCalX + GCalW - 28) and (cx < GCalX + GCalW) then
    begin                                                           // » year next
      if GetTickCount64 - GYearPlusMs < 400 then
        begin GCalYear := GCalYear + 9; GYearPlusMs := 0; end       // 2nd tap → +10 total
      else begin Inc(GCalYear); GYearPlusMs := GetTickCount64; end;
      GLayoutDirty := True; Exit;
    end;
  end;
  // Today
  if (cy >= GCalTodayY) and (cy < GCalTodayY + GCalTodayH) and
     (cx >= GCalX) and (cx <= GCalX + GCalW) then
  begin
    SetAttr(GOpenDate, 'value', FormatDateTime('yyyy-mm-dd', Date));
    CloseDate; Exit;
  end;
  // a day cell
  if (cx >= GCalX + 12) and (cx < GCalX + 12 + 7 * GCalCellW) and
     (cy >= GCalGridY) and (cy < GCalGridY + 6 * GCalCellH) then
  begin
    col := Trunc((cx - GCalX - 12) / GCalCellW);
    row := Trunc((cy - GCalGridY) / GCalCellH);
    i := row * 7 + col;
    day := i - GCalFirstDow + 1;
    if (day >= 1) and (day <= GCalDays) then
    begin
      iso := Format('%.4d-%.2d-%.2d', [GCalYear, GCalMonth, day]);
      SetAttr(GOpenDate, 'value', iso);
      CloseDate; Exit;
    end;
  end;
  CloseDate;   // tap elsewhere dismisses
end;

{ ---- public API -------------------------------------------------------- }

procedure TinaInit(Canvas: TTina4Canvas);
begin
  GCanvas := Canvas;
  TagGoing := @NodeGoing;
  Tina4ScrollbarsVisible := False;   // mobile: clean edge-to-edge scrolling
  EnsureActions;
end;

procedure TinaSetHtml(const Html: string);
begin
  EnsureActions;
  GHtml := Html;
  if GHtml = '@demo' then begin GDemo := True; GCount := 0; GHtml := BuildDemo; end;
  GScrollY := 0; GFlingVX := 0; GFlingVY := 0; GDragBox := nil;
  GFocusedTag := nil; GOpenSelect := nil; GDocDirty := True;
end;

procedure TinaSetTemplateDir(const Dir: string);
begin
  FreeAndNil(GFrond);
  GFrond := TFrond.Create(Dir);
end;

procedure TinaRenderTemplate(const Template, JsonContext: string);
var ctx: TJSONData; html: string;
begin
  if GFrond = nil then GFrond := TFrond.Create;
  GTemplate := Template;
  ctx := nil;
  if JsonContext <> '' then
    try ctx := GetJSON(JsonContext); except ctx := nil; end;
  try
    if (ctx <> nil) and (ctx is TJSONObject) then
      html := GFrond.RenderString(Template, TJSONObject(ctx))
    else
      html := GFrond.RenderString(Template, nil);
  finally
    ctx.Free;
  end;
  TinaSetHtml(html);
end;

procedure TinaRenderContext(const JsonContext: string);
begin
  TinaRenderTemplate(GTemplate, JsonContext);
end;

{ ---- Debug / inspection implementation -------------------------------- }

function JEsc(const S: string): string;
var i: Integer; c: Char;
begin
  Result := '';
  for i := 1 to Length(S) do
  begin
    c := S[i];
    case c of
      '"': Result := Result + '\"';
      '\': Result := Result + '\\';
      #8: Result := Result + '\b';
      #9: Result := Result + '\t';
      #10: Result := Result + '\n';
      #13: Result := Result + '\r';
    else
      if c < #32 then Result := Result + '\u' + LowerCase(IntToHex(Ord(c), 4))
      else Result := Result + c;
    end;
  end;
end;

function ColHex(C: TAlphaColor): string;
var a: Cardinal;
begin
  a := (C shr 24) and $FF;
  if (a = $FF) or (a = 0) then Result := Format('#%.6x', [C and $FFFFFF])
  else Result := Format('rgba(%d,%d,%d,%.2f)',
    [(C shr 16) and $FF, (C shr 8) and $FF, C and $FF, a / 255]);
end;

function EdgeJson(const E: TEdgeValues): string;
begin
  Result := Format('[%.0f,%.0f,%.0f,%.0f]', [E.Top, E.Right, E.Bottom, E.Left]);
end;

function TagBrief(T: THTMLTag): string;
begin
  if T = nil then Exit('"#anon"');
  Result := '"' + JEsc(T.TagName) + '"';
end;

function DomJson(T: THTMLTag): string;
var i: Integer; kids, txt: string;
begin
  if T = nil then Exit('null');
  if T.TagName = '#text' then
  begin
    txt := Trim(T.Text);
    if txt = '' then Exit('');
    Exit('{"text":"' + JEsc(txt) + '"}');
  end;
  Result := '{"tag":"' + JEsc(T.TagName) + '"';
  if T.GetAttribute('id') <> '' then Result := Result + ',"id":"' + JEsc(T.GetAttribute('id')) + '"';
  if T.GetAttribute('class') <> '' then Result := Result + ',"class":"' + JEsc(T.GetAttribute('class')) + '"';
  kids := '';
  for i := 0 to T.Children.Count - 1 do
  begin
    txt := DomJson(T.Children[i]);
    if txt <> '' then
    begin
      if kids <> '' then kids := kids + ',';
      kids := kids + txt;
    end;
  end;
  if kids <> '' then Result := Result + ',"children":[' + kids + ']';
  Result := Result + '}';
end;

function BoxJson(B: TLayoutBox): string;
var i: Integer; kids: string;
begin
  if B = nil then Exit('null');
  Result := '{"tag":' + TagBrief(B.Tag);
  if (B.Tag <> nil) and (B.Tag.GetAttribute('id') <> '') then
    Result := Result + ',"id":"' + JEsc(B.Tag.GetAttribute('id')) + '"';
  Result := Result + Format(',"x":%.1f,"y":%.1f,"w":%.1f,"h":%.1f', [B.X, B.Y, B.W, B.H]);
  Result := Result + ',"margin":' + EdgeJson(B.Style.Margin);
  Result := Result + ',"border":' + EdgeJson(B.Style.BorderWidths);
  Result := Result + ',"padding":' + EdgeJson(B.Style.Padding);
  if B.Style.Display <> '' then Result := Result + ',"display":"' + JEsc(B.Style.Display) + '"';
  kids := '';
  for i := 0 to B.Children.Count - 1 do
  begin
    if kids <> '' then kids := kids + ',';
    kids := kids + BoxJson(B.Children[i]);
  end;
  if kids <> '' then Result := Result + ',"children":[' + kids + ']';
  Result := Result + '}';
end;

function TinaDumpDom: string;
begin
  if GParser = nil then Exit('{"error":"no document"}');
  Result := DomJson(GParser.Root);
  if Result = '' then Result := 'null';
end;

function TinaBoxTree: string;
begin
  if GRoot = nil then Exit('{"error":"no layout — call TinaFrame first"}');
  Result := BoxJson(GRoot);
end;

function TinaSelectedText: string;
begin
  Result := SelectedText;
end;

function TinaCopySelection: Boolean;
begin
  Result := Tina4SetClipboard(SelectedText);
end;

function TinaSelectAll: Boolean;
begin
  // a selection region covering the whole document; the paint filter still
  // skips user-select:none subtrees, so only selectable text is gathered
  SetTextSelection(True, -1e9, -1e9, 1e9, 1e9);
  GHasSel := True; GLayoutDirty := True;
  Result := True;
end;

{ Find the run under (cssX, docY); expand the char there to whitespace-delimited
  word boundaries and set the selection to that word's pixel extent. }
function FindWordSel(Box: TLayoutBox; cssX, docY: Single): Boolean;
var i, ci, cl, ws, we: Integer; r: TTextRun; runW, cx0, wx0, wx1: Single; ch: string;
begin
  Result := False;
  if (Box = nil) or (GCanvas = nil) then Exit;
  if Box.Style.UserSelect = 'none' then Exit;
  for i := 0 to Box.Runs.Count - 1 do
  begin
    r := Box.Runs[i];
    runW := GCanvas.MeasureText(r.Text, r.FontSize, r.Styles).Width;
    if (docY >= r.Y - 1) and (docY <= r.Y + r.FontSize * 1.3) and
       (cssX >= r.X - 1) and (cssX <= r.X + runW + 1) and (r.Text <> '') then
    begin
      // locate the char whose x-span contains cssX
      cx0 := r.X; ci := 1;
      we := Length(r.Text) + 1; ws := 1;
      while ci <= Length(r.Text) do
      begin
        cl := 1;
        while (ci + cl <= Length(r.Text)) and ((Ord(r.Text[ci + cl]) and $C0) = $80) do Inc(cl);
        ch := Copy(r.Text, ci, cl);
        if cx0 + GCanvas.MeasureText(ch, r.FontSize, r.Styles).Width >= cssX then
        begin
          // expand left to a space/start
          ws := ci;
          while (ws > 1) and (r.Text[ws - 1] <> ' ') do Dec(ws);
          // expand right to a space/end
          we := ci + cl;
          while (we <= Length(r.Text)) and (r.Text[we] <> ' ') do Inc(we);
          Break;
        end;
        cx0 := cx0 + GCanvas.MeasureText(ch, r.FontSize, r.Styles).Width;
        ci := ci + cl;
      end;
      wx0 := r.X + GCanvas.MeasureText(Copy(r.Text, 1, ws - 1), r.FontSize, r.Styles).Width;
      wx1 := r.X + GCanvas.MeasureText(Copy(r.Text, 1, we - 1), r.FontSize, r.Styles).Width;
      SetTextSelection(True, wx0 + 0.5, r.Y + r.FontSize * 0.5, wx1 - 0.5, r.Y + r.FontSize * 0.5);
      GHasSel := True; GLayoutDirty := True;
      Exit(True);
    end;
  end;
  for i := 0 to Box.Children.Count - 1 do
    if FindWordSel(Box.Children[i], cssX, docY) then Exit(True);
end;

function TinaSelectWordAt(X, Y: Single): Boolean;
begin
  Result := False;
  if GRoot = nil then Exit;
  Result := FindWordSel(GRoot, X / GDensity, Y / GDensity + GScrollY);
end;

function TinaHitTestInfo(X, Y: Single): string;
var t: THTMLTag; b: TLayoutBox; s: TComputedStyle;
begin
  if GRoot = nil then Exit('{"error":"no layout — call TinaFrame first"}');
  t := HitTest(GRoot, X, Y + GScrollY, GScrollY);
  if t = nil then Exit('{"hit":null}');
  b := FindBoxForTag(GRoot, t);
  Result := '{"tag":"' + JEsc(t.TagName) + '"';
  if t.GetAttribute('id') <> '' then Result := Result + ',"id":"' + JEsc(t.GetAttribute('id')) + '"';
  if t.GetAttribute('class') <> '' then Result := Result + ',"class":"' + JEsc(t.GetAttribute('class')) + '"';
  if b <> nil then
  begin
    Result := Result + Format(',"box":{"x":%.1f,"y":%.1f,"w":%.1f,"h":%.1f}', [b.X, b.Y, b.W, b.H]);
    s := b.Style;
    Result := Result + ',"style":{'
      + '"display":"' + JEsc(s.Display) + '"'
      + ',"color":"' + ColHex(s.Color) + '"'
      + ',"background":"' + ColHex(s.BackgroundColor) + '"'
      + Format(',"fontSize":%.1f', [s.FontSize])
      + ',"fontFamily":"' + JEsc(s.FontFamily) + '"'
      + ',"margin":' + EdgeJson(s.Margin)
      + ',"padding":' + EdgeJson(s.Padding)
      + ',"border":' + EdgeJson(s.BorderWidths)
      + Format(',"radius":%.1f', [s.BorderRadius])
      + Format(',"opacity":%.2f', [s.Opacity])
      + ',"position":"' + JEsc(s.CSSPosition) + '"'
      + '}';
  end;
  Result := Result + '}';
end;

function TinaAttr(const Id, Name: string): string;
var t: THTMLTag;
begin
  Result := '';
  if GParser = nil then Exit;
  t := FindById(GParser.Root, Id);
  if t <> nil then Result := t.GetAttribute(Name);
end;

function TinaHasAttr(const Id, Name: string): Boolean;
var t: THTMLTag;
begin
  Result := False;
  if GParser = nil then Exit;
  t := FindById(GParser.Root, Id);
  if t <> nil then Result := t.HasAttribute(Name);
end;

procedure PaintDebugOverlay(B: TLayoutBox; ScrollY: Single);
var i: Integer; x, y: Single;
begin
  if B = nil then Exit;
  x := B.X; y := B.Y - ScrollY;
  // margin (orange), then border box (blue), then content (green)
  if (B.Style.Margin.Top <> 0) or (B.Style.Margin.Left <> 0) or
     (B.Style.Margin.Right <> 0) or (B.Style.Margin.Bottom <> 0) then
    GCanvas.StrokeRect(x - B.Style.Margin.Left, y - B.Style.Margin.Top,
      B.W + B.Style.Margin.Horz, B.H + B.Style.Margin.Vert, 1, $66FF9800);
  GCanvas.StrokeRect(x, y, B.W, B.H, 1, $992B41E6);
  GCanvas.StrokeRect(
    x + B.Style.BorderWidths.Left + B.Style.Padding.Left,
    y + B.Style.BorderWidths.Top + B.Style.Padding.Top,
    B.W - B.Style.BorderWidths.Horz - B.Style.Padding.Horz,
    B.H - B.Style.BorderWidths.Vert - B.Style.Padding.Vert, 1, $6622AA55);
  for i := 0 to B.Children.Count - 1 do PaintDebugOverlay(B.Children[i], ScrollY);
end;

procedure TinaSetDebugOverlay(OverlayOn: Boolean);
begin
  GDebugOverlay := OverlayOn;
end;

function TinaCurrentHtml: string;
begin
  Result := GHtml;
end;

{ First box in the tree whose element is <TagName> (depth-first). }
function FindBoxByTag(Box: TLayoutBox; const TagName: string): TLayoutBox;
var i: Integer;
begin
  Result := nil;
  if Box = nil then Exit;
  if (Box.Tag <> nil) and SameText(Box.Tag.TagName, TagName) then Exit(Box);
  for i := 0 to Box.Children.Count - 1 do
  begin
    Result := FindBoxByTag(Box.Children[i], TagName);
    if Result <> nil then Exit;
  end;
end;

{ The colour that fills the whole viewport behind the page — CSS's "canvas
  background". It comes from the root <html> background if that is painted,
  otherwise it propagates up from <body>. Only when neither paints a background
  do we fall back to the UA default. This is why a page with a dark <body> fills
  the window dark instead of showing the shell's clear colour. Requires the
  document to be laid out first (GRoot valid). }
function DocCanvasBg: TTina4Color;
var hb, bb: TLayoutBox;
begin
  Result := BodyBg;
  if GRoot = nil then Exit;
  hb := FindBoxByTag(GRoot, 'html');
  if (hb <> nil) and ((hb.Style.BackgroundColor shr 24) <> 0) then Exit(hb.Style.BackgroundColor);
  bb := FindBoxByTag(GRoot, 'body');
  if (bb <> nil) and ((bb.Style.BackgroundColor shr 24) <> 0) then Exit(bb.Style.BackgroundColor);
end;

function BoxOfId(const Id: string): TLayoutBox; forward;

procedure TakeDensity(Density: Single);
begin
  if (Density <= 0) or (Density = GDensity) then Exit;
  GDensity := Density;
  if GCanvas <> nil then GCanvas.ForgetMeasures;   // a system may round to its own pixels
end;

procedure TinaFrame(WPx, HPx: Integer; Density: Single);
var cssW, cssH: Single; toEnd: TLayoutBox;
begin
  if GCanvas = nil then Exit;
  TakeDensity(Density);
  cssW := WPx / GDensity; cssH := HPx / GDensity;
  GViewH := cssH;
  PaintDeviceScale := GDensity;               // core rasterizes <lottie> at native res
  GCanvas.Scale(GDensity, GDensity);          // CSS px → physical px
  { lay the document out BEFORE clearing, so the clear can use the page's own
    background (canvas-background propagation) rather than a fixed colour. }
  if GHtml <> '' then
  begin
    { A built-in DOM mutation (SetElementText/AppendChild/…) sets BuiltinsDirty.
      The live loop folds that into GLayoutDirty between frames, but a DIRECT
      TinaFrame caller (a headless --script/--snapshot render right after a
      dispatched action) has no between-frames step — so honour it here too, or
      runtime-added nodes never lay out. }
    if BuiltinsDirty then begin BuiltinsDirty := False; GLayoutDirty := True; end;
    if GDocDirty then
      ParseDoc(cssW)
    else if GLayoutDirty or (Abs(GLayoutW - cssW) > 0.5)
            or (Abs(GLayoutViewH - GViewH) > 0.5) then
      LayoutDoc(cssW);   // width OR viewport-height change RELAYOUTS (keeps the DOM).
                         // Height matters because vh units and position:fixed
                         // bottom/top anchor to GViewH; without this a late client-
                         // size settle (e.g. a height-only WM_SIZE) leaves fixed
                         // bottom bars and 100vh anchored to the stale height.
                         // Re-parsing here would free nodes an app may still
                         // reference (runtime-added children), so relayout, don't reparse.
  end;
  GCanvas.FillRect(0, 0, cssW, cssH, DocCanvasBg);
  if GHtml = '' then Exit;
  while GToEnd <> '' do
  begin
    toEnd := BoxOfId(Copy(GToEnd, 1, Pos(#10, GToEnd) - 1));
    if toEnd <> nil then toEnd.ScrollTop := toEnd.MaxScroll;
    Delete(GToEnd, 1, Pos(#10, GToEnd));
  end;
  ScrollFocusedIntoView;
  ClampScroll;
  AnimResetActive;   // paint re-marks it if animated content (<lottie>) is on screen
  // Cull off-screen boxes this frame — a long page otherwise repaints its whole
  // height (and every off-screen effect tile) each frame. cssH is the full canvas
  // for a --snapshot/PDF (page fits → nothing culled) and the viewport when live.
  Tina4PaintViewH := cssH;
  if GRoot <> nil then PaintBox(GCanvas, GRoot, GScrollY);
  Tina4PaintViewH := 0;
  if GRoot <> nil then PaintModalOverlay(GCanvas, GRoot, cssW, cssH);  // modal <dialog>
  PaintSelectOverlay(cssW, cssH);
  PaintDateOverlay(cssW, cssH);
  if GDebugOverlay and (GRoot <> nil) then PaintDebugOverlay(GRoot, GScrollY);
end;

function TinaLayoutOnly(WPx: Integer; Density: Single): Single;
var cssW: Single;
begin
  Result := 0;
  if GCanvas = nil then Exit;
  TakeDensity(Density);
  cssW := WPx / GDensity;
  if GHtml = '' then Exit;
  if GDocDirty then ParseDoc(cssW)
  else if GLayoutDirty or (Abs(GLayoutW - cssW) > 0.5) then LayoutDoc(cssW);
  if GRoot <> nil then Result := GRoot.H;
end;

procedure TinaFrameRegion(WPx, HPx: Integer; Density: Single);
var rx, ry, rw, rh: Single;
begin
  if GCanvas = nil then Exit;
  // no confined region (nothing animating, or CSS anim needs a full frame) → full
  if not AnimRegion(rx, ry, rw, rh) then begin TinaFrame(WPx, HPx, Density); Exit; end;
  TakeDensity(Density);
  GViewH := HPx / GDensity;
  PaintDeviceScale := GDensity;
  rx := rx - 3; ry := ry - 3; rw := rw + 6; rh := rh + 6;   // pad for AA/shadow bleed
  if rx < 0 then begin rw := rw + rx; rx := 0; end;
  if ry < 0 then begin rh := rh + ry; ry := 0; end;
  GCanvas.Scale(GDensity, GDensity);          // CSS px → physical px
  GCanvas.SetClip(rx, ry, rw, rh);            // nothing paints outside the region
  AnimResetActive;                            // paint re-marks the region this frame
  PaintClipActive := True;                    // cull boxes wholly outside the region
  PaintClipX0 := rx; PaintClipY0 := ry; PaintClipX1 := rx + rw; PaintClipY1 := ry + rh;
  GCanvas.FillRect(rx, ry, rw, rh, DocCanvasBg);   // region ground (clipped)
  try
    if GRoot <> nil then PaintBox(GCanvas, GRoot, GScrollY);
  finally
    PaintClipActive := False;
    GCanvas.ClearClip;
  end;
end;

function TinaAnimRegionAvail: Integer;
var rx, ry, rw, rh: Single;
begin
  if AnimRegion(rx, ry, rw, rh) then Result := 1 else Result := 0;
end;

function TinaWantsKeyboard: Integer;
begin
  if GAutoKeyboard then begin GAutoKeyboard := False; Result := 1; end
  else Result := 0;
end;

{ A tap on a <codearea> fold arrow (doc coords) toggles that block's _folds and
  relayouts — returns True when it consumed the tap, so the editor is not focused.
  Both sides fold through Tina4CodeFold; the renderer left the arrow hit rects on
  the box (box-local), so this just offsets by the box origin. }
function TryToggleFold(Ctrl: THTMLTag; docX, docY: Single): Boolean;
var b: TLayoutBox; i: Integer; lx, ly: Single;
begin
  Result := False;
  if not SameText(Ctrl.TagName, 'codearea') then Exit;
  b := FindBoxForTag(GRoot, Ctrl);
  if (b = nil) or (Length(b.FoldSpots) = 0) then Exit;
  lx := docX - b.X; ly := docY - b.Y;
  for i := 0 to High(b.FoldSpots) do
    with b.FoldSpots[i] do
      if (lx >= Left) and (lx <= Right) and (ly >= Top) and (ly <= Bot) then
      begin
        SetAttr(Ctrl, '_folds',
          FoldsToStr(ToggleFold(ParseFolds(Ctrl.GetAttribute('_folds')), Header)));
        GLayoutDirty := True;
        Exit(True);
      end;
end;

{ A tap landed on Ctrl (already the control ancestor). Mutate the DOM and
  return the TINA_* keyboard/action signal. }
{ ---- the caret --------------------------------------------------------- }

function CaretOf(Tag: THTMLTag): Integer;      // bytes of the value before it
var n: Integer;
begin
  n := Length(Tag.GetAttribute('value'));
  Result := Max(0, Min(StrToIntDef(Tag.GetAttribute('_caret'), n), n));
end;

procedure SetCaret(Tag: THTMLTag; At: Integer);
var box: TLayoutBox;
begin
  SetAttr(Tag, '_caret', IntToStr(At));
  Tina4CaretVisible := True;
  // a long line moves with the caret: the field is laid out again, and the page
  // only when that changes more than the field
  if GLayoutDirty or GDocDirty or (GRoot = nil) or (GEngine = nil) then begin GLayoutDirty := True; Exit; end;
  box := FindBoxForTag(GRoot, Tag);
  if (box = nil) or not GEngine.RefreshField(box) then GLayoutDirty := True;
end;

{ the letter before / after a place in UTF-8 text }
function StepBack(const S: string; At: Integer): Integer;
begin
  Result := At;
  if Result > 0 then Dec(Result);
  while (Result > 0) and ((Ord(S[Result + 1]) and $C0) = $80) do Dec(Result);
end;

function StepOn(const S: string; At: Integer): Integer;
begin
  Result := At;
  if Result < Length(S) then Inc(Result);
  while (Result < Length(S)) and ((Ord(S[Result + 1]) and $C0) = $80) do Inc(Result);
end;

{ How wide the first Bytes of a run are, in its own font. }
function RunWidth(const R: TTextRun; Bytes: Integer): Single;
begin
  GCanvas.FontFamily := R.FontFamily;
  Result := GCanvas.MeasureText(Copy(R.Text, 1, Bytes), R.FontSize, R.Styles).Width;
  GCanvas.FontFamily := '';
end;

{ The place in the value nearest to X on line Line of a laid-out field. }
function CaretNear(Box: TLayoutBox; Line: Integer; X: Single): Integer;
var r: TTextRun; at, next, dots: Integer; left, w: Single;
begin
  r := Box.Runs[Line]; at := 0; left := r.X;
  dots := 1; if SameText(Box.Tag.GetAttribute('type'), 'password') then dots := 3;
  while at < Length(r.Text) do
  begin
    next := StepOn(r.Text, at);
    w := r.X + RunWidth(r, next);
    if X < (left + w) / 2 then Break;
    left := w; at := next;
  end;
  // past the end of a wrapped line is before the space it ends with, or the
  // caret would show on the line below
  if (at = Length(r.Text)) and (at > 0) and (Line < High(Box.EditStarts)) and
     (Box.EditStarts[Line] + at = Box.EditStarts[Line + 1]) then at := StepBack(r.Text, at);
  Result := Box.EditStarts[Line] + at div dots;
end;

procedure CaretToPoint(Tag: THTMLTag; X, DocY: Single);
var box: TLayoutBox; i: Integer;
begin
  if (Tag.GetAttribute('value') = '') or SameText(Tag.TagName, 'codearea') then
  begin DelAttr(Tag, '_caret'); Exit; end;
  if GLayoutDirty then LayoutDoc(GLayoutW);     // the lines as they are now, not before the last letter
  box := FindBoxForTag(GRoot, Tag);
  if (box = nil) or (Length(box.EditStarts) = 0) then Exit;
  i := box.Runs.Count - 1;
  while (i > 0) and (box.Runs[i].Y > DocY) do Dec(i);
  SetCaret(Tag, CaretNear(box, i, X));
end;

procedure TinaCaret(Move: TTinaCaretMove);
var box: TLayoutBox; val: string; at, line: Integer; x: Single; r: TTextRun;
begin
  if GFocusedTag = nil then Exit;
  val := GFocusedTag.GetAttribute('value'); at := CaretOf(GFocusedTag);
  case Move of
    tcmLeft:  begin SetCaret(GFocusedTag, StepBack(val, at)); Exit; end;
    tcmRight: begin SetCaret(GFocusedTag, StepOn(val, at)); Exit; end;
  end;
  // the others go by the lines as they are shown, with the caret's in view
  if GFocusedTag.HasAttribute('_top') then begin DelAttr(GFocusedTag, '_seen'); GLayoutDirty := True; end;
  if GLayoutDirty and (GRoot <> nil) then LayoutDoc(GLayoutW);
  box := FindBoxForTag(GRoot, GFocusedTag);
  if (box = nil) or (Length(box.EditStarts) = 0) or (box.Runs.Count = 0) then Exit;
  line := High(box.EditStarts);
  while (line > 0) and (box.EditStarts[line] > at) do Dec(line);
  r := box.Runs[line];
  case Move of
    tcmHome: SetCaret(GFocusedTag, box.EditStarts[line]);
    tcmEnd:  SetCaret(GFocusedTag, CaretNear(box, line, 1.0e9));
  else
    x := r.X + RunWidth(r, at - box.EditStarts[line]);
    if Move = tcmUp then
    begin
      if line > 0 then SetCaret(GFocusedTag, CaretNear(box, line - 1, x))
      else if box.EditStarts[0] > 0 then SetCaret(GFocusedTag, StepBack(val, box.EditStarts[0]))   // brings the line above into view
      else SetCaret(GFocusedTag, 0);
    end
    else if line < High(box.EditStarts) then SetCaret(GFocusedTag, CaretNear(box, line + 1, x))
    else SetCaret(GFocusedTag, StepOn(val, Min(Length(val), box.EditStarts[line] + Length(r.Text))));
  end;
end;

function HandleControlTap(Ctrl: THTMLTag): Integer;
var kind: TControlKind; wasFocused: Boolean;
begin
  Result := TINA_NONE;
  wasFocused := GFocusedTag <> nil;
  kind := CtrlKind(Ctrl);
  if Ctrl.HasAttribute('disabled') then
  begin // inert: only dismiss a focused text field
    if wasFocused then begin BlurAll; GLayoutDirty := True; Result := TINA_HIDE_KBD; end;
    Exit;
  end;
  case kind of
    ckCheckbox:
      begin
        if Ctrl.HasAttribute('checked') then DelAttr(Ctrl, 'checked')
        else SetAttr(Ctrl, 'checked', '');
        BlurAll; GLayoutDirty := True; Result := TINA_HIDE_KBD;
      end;
    ckRadio:
      begin
        ClearRadioGroup(GParser.Root, Ctrl.GetAttribute('name'));
        SetAttr(Ctrl, 'checked', '');
        BlurAll; GLayoutDirty := True; Result := TINA_HIDE_KBD;
      end;
    ckSelect:
      begin
        BlurAll; GOpenSelect := Ctrl; Ctrl.IsFocused := True;  // ring on the trigger
        GLayoutDirty := True; Result := TINA_HIDE_KBD;         // open dropdown
      end;
    ckDate:
      begin
        OpenDate(Ctrl);                                        // open the calendar
        Result := TINA_HIDE_KBD;
      end;
    ckTextInput, ckTextarea:
      begin
        if Ctrl.HasAttribute('disabled') then Exit;
        FocusTag(Ctrl); CaretToPoint(Ctrl, GDownX, GDownY + GScrollY);
        GLayoutDirty := True; GScrollToFocus := True;
        Result := TINA_SHOW_KBD;
      end;
    ckFile:
      begin
        BlurAll; GFileTag := Ctrl; GLayoutDirty := True;
        if SameText(Ctrl.TagName, 'recorder') then
        begin
          // stateful toggle: arm on the first tap, disarm on the next. The
          // 'recording' attribute both drives the chrome (⏹ Stop) and is how a
          // second tap knows to stop. Optimistic — if the host's start fails it
          // reflects that by NOT calling TinaSetRecording and can clear the attr.
          if Ctrl.HasAttribute('recording') then
          begin DelAttr(Ctrl, 'recording'); Result := TINA_RECORD_STOP; end
          else
          begin SetAttr(Ctrl, 'recording', ''); Result := TINA_RECORD_START; end;
        end
        else if SameText(Ctrl.TagName, 'camera') then Result := TINA_CAPTURE
        // a file input marked `directory` (or webkitdirectory) picks a FOLDER
        else if Ctrl.HasAttribute('directory') or Ctrl.HasAttribute('webkitdirectory') then
          Result := TINA_PICK_FOLDER
        else Result := TINA_PICK_FILE;
      end;
    ckButton:
      begin
        BlurAll; GLayoutDirty := True; Result := TINA_HIDE_KBD;
        { A button may opt into native external-link handling without relying
          on an app action. This is useful for mobile shells, where a styled
          external link is still a real form control for reliable touch hit
          testing. }
        if Ctrl.HasAttribute('data-href') and
           Tina4InvokeLink(Ctrl.GetAttribute('data-href'), Ctrl.GetAttribute('target')) then
          Exit;
        // a <button onclick=…> runs its handler (the generic onclick walk below
        // only fires for non-control tags, so a real <button> would otherwise
        // swallow its own click)
        if Ctrl.HasAttribute('onclick') then DispatchAction(Ctrl.GetAttribute('onclick'));
      end;
    ckAudio:
      begin
        // stateful play/pause toggle. The 'playing' attribute drives the glyph
        // and lets a second tap pause. Optimistic — the shell reads the new state
        // (TinaAudioWantPlay) and either starts playback or pauses; it then pushes
        // progress + the true sounding state back via TinaSetAudioProgress.
        BlurAll;
        if Ctrl.HasAttribute('playing') then DelAttr(Ctrl, 'playing')
        else
        begin
          // only one clip sounds at a time — silence any other playing control
          if (GAudioTag <> nil) and (GAudioTag <> Ctrl) then DelAttr(GAudioTag, 'playing');
          SetAttr(Ctrl, 'playing', '');
        end;
        GAudioTag := Ctrl; GLayoutDirty := True; Result := TINA_AUDIO_TOGGLE;
      end;
  end;
end;

function TinaTouch(Action: Integer; X, Y: Single): Integer;
var
  hit, ctrl, ne, anc: THTMLTag;
  neTap: TElemTapProc;
  sb: TLayoutBox;
  cx, cy, dx, dy: Single;
  selMode: string;
begin
  Result := TINA_NONE;
  if GRoot = nil then Exit;
  cx := X / GDensity; cy := Y / GDensity;    // device px → CSS px
  // an open <select> dropdown eats all touches until a row is chosen / dismissed
  if GOpenSelect <> nil then
  begin
    if Action = 1 then HandleOverlayTap(cx, cy);
    Exit;
  end;
  // an open date calendar eats touches too (arrows re-navigate, a day picks)
  if GOpenDate <> nil then
  begin
    if Action = 1 then HandleDateOverlayTap(cx, cy);
    Exit;
  end;
  case Action of
    0: begin
         GDownX := cx; GDownY := cy; GLastX := cx; GLastY := cy;
         GVelX := 0; GVelY := 0; GFlingVX := 0; GFlingVY := 0; GMoved := False;
         // multi-click: a double-click selects the word under the point (no drag)
         if (GetTickCount64 - GLastDownMs < 400) and
            (Abs(cx - GLastDownX) < 6) and (Abs(cy - GLastDownY) < 6) then
           Inc(GClickCount)
         else GClickCount := 1;
         GLastDownMs := GetTickCount64; GLastDownX := cx; GLastDownY := cy;
         // only over an opted-in (user-select:text/all) element, so a rapid
         // double-tap on a control still just activates it twice
         if GClickCount = 2 then
         begin
           selMode := TextSelectAt(cx, cy, sb);
           if (selMode <> '') and TinaSelectWordAt(X, Y) then
           begin
             GSelecting := False; GDragBox := nil; GRangeDrag := nil;
             Exit;
           end;
         end;
         // a resize grip grabs the gesture before anything else (drag to resize)
         GResizeTag := ResizeGripAt(cx, cy);
         if GResizeTag <> nil then
         begin
           sb := FindBoxForTag(GRoot, GResizeTag);
           GResizeMode := sb.Style.Resize;
           GResizeStartW := sb.W; GResizeStartH := sb.H;
           GResizeDownX := cx; GResizeDownY := cy;
           GDragBox := nil; GRangeDrag := nil;
           Exit;
         end;
         // a user-select:text/all element grabs the gesture to select text
         // (default 'auto' text is left to scroll, so touch pages are unaffected)
         selMode := TextSelectAt(cx, cy, sb);
         if selMode <> '' then
         begin
           if (selMode = 'all') and (sb <> nil) then
           begin
             SetTextSelection(True, sb.X, sb.Y, sb.X + sb.W, sb.Y + sb.H);
             GSelecting := False;
           end
           else
           begin
             GSelAnchorX := cx; GSelAnchorY := cy + GScrollY;
             SetTextSelection(True, GSelAnchorX, GSelAnchorY, GSelAnchorX, GSelAnchorY);
             GSelecting := True;
           end;
           GHasSel := True; GDragBox := nil; GRangeDrag := nil;
           GLayoutDirty := True;
           Exit;
         end
         else if GHasSel then       // a press elsewhere clears the selection
         begin
           SetTextSelection(False, 0, 0, 0, 0); GHasSel := False; GLayoutDirty := True;
         end;
         // a range slider grabs the gesture (drag the thumb, don't scroll)
         GRangeDrag := RangeAt(cx, cy);
         if GRangeDrag <> nil then
         begin
           GDragBox := nil;
           SetRangeFromX(GRangeDrag, cx);
           GLayoutDirty := True;
           Exit;
         end;
         sb := FindScrollBox(GRoot, cx, cy + GScrollY);
         if (sb <> nil) and (sb <> GRoot) and
            ((sb.ScrollableX and (sb.MaxScrollX > 0)) or
             (sb.Scrollable and (sb.MaxScroll > 0))) then
           GDragBox := sb
         else
           GDragBox := nil;
         SetActiveTag(PressTargetAt(cx, cy));    // :active pseudo-class on press
       end;
    2: begin
         // dragging a resize grip resizes the element, never scrolls the page
         if GResizeTag <> nil then
         begin
           GLastX := cx; GLastY := cy;
           ApplyResize(cx, cy);
           GLayoutDirty := True;
           Exit;
         end;
         // extending a text selection tracks the finger, never scrolls. Selection
         // changes pixels, not layout, so DON'T relayout — the shell's post-touch
         // repaint picks up the new highlight (same as the scroll drag below).
         if GSelecting then
         begin
           GLastX := cx; GLastY := cy; GMoved := True;
           SetTextSelection(True, GSelAnchorX, GSelAnchorY, cx, cy + GScrollY);
           Exit;
         end;
         // dragging a range slider tracks the finger, never scrolls the page
         if GRangeDrag <> nil then
         begin
           GLastX := cx; GLastY := cy;
           SetRangeFromX(GRangeDrag, cx);
           GLayoutDirty := True;
           Exit;
         end;
         dx := cx - GLastX; dy := cy - GLastY; GLastX := cx; GLastY := cy;
         if (Abs(cx - GDownX) > TAP_SLOP) or (Abs(cy - GDownY) > TAP_SLOP) then
         begin GMoved := True; SetActiveTag(nil); end;   // a drag cancels :active
         GVelX := GVelX * 0.5 + dx * 0.5;      // responsive velocity
         GVelY := GVelY * 0.5 + dy * 0.5;
         if GDragBox <> nil then
         begin
           if GDragBox.ScrollableX and (GDragBox.MaxScrollX > 0) then
             GDragBox.ScrollLeft := Max(0, Min(GDragBox.MaxScrollX, GDragBox.ScrollLeft - dx));
           if GDragBox.Scrollable and (GDragBox.MaxScroll > 0) then
             GDragBox.ScrollTop := Max(0, Min(GDragBox.MaxScroll, GDragBox.ScrollTop - dy));
           FireOnScroll(GDragBox.Tag, GDragBox.ScrollTop);
         end
         else
         begin
           GScrollY := GScrollY - dy; ClampScroll;
           FireOnScroll(FindOnScrollTag(GParser.Root), GScrollY);
         end;
       end;
    1: begin
         SetActiveTag(nil);               // release: drop :active
         if GSelecting and (Abs(cx - GSelAnchorX) < 4) and (Abs(cy + GScrollY - GSelAnchorY) < 4) then
         begin                            // nothing was dragged over: a tap on what is there, like any other
           GSelecting := False; GHasSel := False; GMoved := False;
           SetTextSelection(False, 0, 0, 0, 0); GLayoutDirty := True;
         end;
         if GSelecting then               // finish a text-selection drag: keep it
         begin
           SetTextSelection(True, GSelAnchorX, GSelAnchorY, cx, cy + GScrollY);
           GSelecting := False; GLayoutDirty := True;
           Exit;
         end;
         if GResizeTag <> nil then        // finish a resize drag: commit + fire onresize
         begin
           ApplyResize(cx, cy);
           if GResizeTag.HasAttribute('onresize') then
             DispatchAction(GResizeTag.GetAttribute('onresize'));
           GResizeTag := nil; GLayoutDirty := True;
           Exit;
         end;
         if GRangeDrag <> nil then        // finish a slider drag: commit + fire handler
         begin
           SetRangeFromX(GRangeDrag, cx);
           if GRangeDrag.HasAttribute('onchange') then
             DispatchAction(GRangeDrag.GetAttribute('onchange'))
           else if GRangeDrag.HasAttribute('oninput') then
             DispatchAction(GRangeDrag.GetAttribute('oninput'));
           BuiltinsDirty := False;   // recalc handled below by the full relayout
           GRangeDrag := nil; GLayoutDirty := True;
           Exit;
         end;
         if GMoved then
         begin
           if (Abs(GVelX) > 1) or (Abs(GVelY) > 1) then
           begin GFlingVX := GVelX; GFlingVY := GVelY; Result := TINA_FLING; end;
           Exit;
         end;
         // a tap: a <label> activates its control; otherwise walk up to the
         // nearest control or onclick handler under the finger
         hit := HitTest(GRoot, cx, cy + GScrollY, GScrollY);
         { onclick is the app's explicit interaction contract. Resolve it from
           the hit node upward before control classification, so text, SVG
           children, and generic clickable wrappers all dispatch identically. }
         anc := hit;
         while (anc <> nil) and not anc.HasAttribute('onclick') do anc := anc.Parent;
         if (anc <> nil) and anc.HasAttribute('onclick') then
         begin
           if GFocusedTag <> nil then begin BlurAll; GLayoutDirty := True; end;
           DispatchAction(anc.GetAttribute('onclick'));
           if BuiltinsDirty then begin BuiltinsDirty := False; GLayoutDirty := True; end;
           Exit;
         end;
         { Promote external anchors before control/custom-element handling.
           A link's text or SVG icon may be the hit node, and a renderer or
           custom element can otherwise consume the tap before the ordinary
           anchor fallback below is reached. In-app anchors such as #! remain
           on the normal action path. }
         anc := hit;
         while (anc <> nil) and
               not (SameText(anc.TagName, 'a') and anc.HasAttribute('href')) do
           anc := anc.Parent;
         if (anc <> nil) and
            ((Pos('http://', LowerCase(Trim(anc.GetAttribute('href')))) = 1) or
             (Pos('https://', LowerCase(Trim(anc.GetAttribute('href')))) = 1)) and
            Tina4InvokeLink(anc.GetAttribute('href'), anc.GetAttribute('target')) then
         begin
           if GFocusedTag <> nil then begin BlurAll; GLayoutDirty := True; end;
           Exit;
         end;
         // Tier-2 custom element: a registered native element with an OnTap hook
         // handles the tap itself (walk up to the nearest one). If it reports
         // handled, relayout and stop — takes precedence over generic onclick.
         ne := hit;
         while ne <> nil do
         begin
           neTap := ElementTapProc(ne.TagName);
           if Assigned(neTap) then
           begin
             // tell the hook where on the element the tap landed (same origin as
             // its Paint hook: the box's document position)
             sb := FindBoxForTag(GRoot, ne);
             if sb <> nil then
             begin
               ElementTapX := cx - sb.X;  ElementTapY := cy + GScrollY - sb.Y;
               ElementTapW := sb.W;       ElementTapH := sb.H;
             end
             else
             begin
               ElementTapX := 0; ElementTapY := 0; ElementTapW := 0; ElementTapH := 0;
             end;
             if neTap(ne) then begin GLayoutDirty := True; Exit; end;
             Break;
           end;
           ne := ne.Parent;
         end;
         // <summary> toggles its parent <details> open/closed
         ctrl := hit;
         while (ctrl <> nil) and not SameText(ctrl.TagName, 'summary') do ctrl := ctrl.Parent;
         if (ctrl <> nil) and (ctrl.Parent <> nil)
            and SameText(ctrl.Parent.TagName, 'details') then
         begin
           if ctrl.Parent.HasAttribute('open') then DelAttr(ctrl.Parent, 'open')
           else SetAttr(ctrl.Parent, 'open', '');
           GLayoutDirty := True; Exit;
         end;
         ctrl := LabelTarget(hit);
         if ctrl = nil then
         begin
           ctrl := hit;
           while (ctrl <> nil) and (CtrlKind(ctrl) = ckNone) and
                 not ctrl.HasAttribute('onclick') do
             ctrl := ctrl.Parent;
         end;
         if ctrl = nil then
         begin
           // no control/onclick under the finger — an <a href> (tel:/mailto:/sms:/
           // http(s):/geo:…) hands off to the OS via the registered link hook (the
           // shell's dialer/mail/browser). The core never opens a URL itself.
           anc := hit;
           while (anc <> nil) and not (SameText(anc.TagName, 'a') and anc.HasAttribute('href')) do
             anc := anc.Parent;
           if (anc <> nil) and Tina4InvokeLink(anc.GetAttribute('href'), anc.GetAttribute('target')) then
           begin
             if GFocusedTag <> nil then begin BlurAll; GLayoutDirty := True; end;
             Exit;
           end;
           if GFocusedTag <> nil then begin BlurAll; GLayoutDirty := True; Result := TINA_HIDE_KBD; end;
           Exit;
         end;
         // a tap on a <codearea> fold arrow toggles the block, not focus the editor
         if TryToggleFold(ctrl, cx, cy + GScrollY) then Exit;
         if CtrlKind(ctrl) <> ckNone then
           Result := HandleControlTap(ctrl)
         else if ctrl.HasAttribute('onclick') then
         begin
           if GFocusedTag <> nil then begin BlurAll; GLayoutDirty := True; Result := TINA_HIDE_KBD; end;
           DispatchAction(ctrl.GetAttribute('onclick'));
           if BuiltinsDirty then begin BuiltinsDirty := False; GLayoutDirty := True; end;
         end;
       end;
  end;
end;

{ Tell Tier-2 elements with a hover hook where the pointer is (and when it
  leaves them); their hooks may ask for a repaint. }
procedure NativeHover(cx, cy: Single);
var hit, ne: THTMLTag; hov: TElemHoverProc; sb: TLayoutBox;
begin
  ne := nil;
  hit := HitTest(GRoot, cx, cy + GScrollY, GScrollY);
  while hit <> nil do
  begin
    if Assigned(ElementHoverProc(hit.TagName)) then begin ne := hit; Break; end;
    hit := hit.Parent;
  end;
  if (GHoverElem <> nil) and (GHoverElem <> ne) then
  begin
    hov := ElementHoverProc(GHoverElem.TagName);
    if Assigned(hov) and hov(GHoverElem, False) then GMoveRepaint := True;
    GHoverElem := nil;
  end;
  if ne = nil then Exit;
  sb := FindBoxForTag(GRoot, ne);
  if sb = nil then Exit;
  ElementHoverX := cx - sb.X;  ElementHoverY := cy + GScrollY - sb.Y;
  ElementHoverW := sb.W;       ElementHoverH := sb.H;
  GHoverElem := ne;
  hov := ElementHoverProc(ne.TagName);
  if hov(ne, True) then GMoveRepaint := True;
end;

procedure TinaHover(X, Y: Single);
var cx, cy: Single;
begin
  if GRoot = nil then Exit;
  cx := X / GDensity; cy := Y / GDensity;
  // onmousemove dispatch runs BEFORE the hover early-out, so a page with no
  // :hover CSS still receives cursor moves (e.g. a parallax/particle handler).
  // Reset the repaint flag so it reflects THIS move, not a stale earlier one.
  GMoveRepaint := False;
  if GParser <> nil then FireOnMouseMove(FindOnMouseMoveTag(GParser.Root), cx, cy);
  if AnyElementHover then NativeHover(cx, cy);
  if (GSheet = nil) or not GSheet.HasInteractiveSelectors then Exit;  // nothing hovers
  SetHoverTag(HitTest(GRoot, cx, cy + GScrollY, GScrollY));
end;

function TinaCursorAt(X, Y: Single): TTina4Cursor;
begin
  Result := tcDefault;
  if GRoot = nil then Exit;
  Result := CursorAt(GRoot, X / GDensity, Y / GDensity + GScrollY);
end;

{ A <textarea> under the pointer with more lines than it shows takes the scroll,
  a whole line at a time, until it is at its end. }
function AreaScroll(cx, cy, DY: Single): Boolean;
var tag: THTMLTag; box: TLayoutBox; top, by: Integer; line: Single;
begin
  Result := False;
  if GLayoutDirty then LayoutDoc(GLayoutW);     // or the caret's last move would undo the scroll
  tag := HitTest(GRoot, cx, cy + GScrollY, GScrollY);
  if (tag = nil) or (CtrlKind(tag) <> ckTextarea) then Exit;
  box := FindBoxForTag(GRoot, tag);
  if (box = nil) or (box.EditLines <= box.EditRows) then Exit;
  if tag <> GAreaTag then begin GAreaTag := tag; GAreaRest := 0; end;
  top := StrToIntDef(tag.GetAttribute('_top'), box.EditTop);
  if ((DY > 0) and (top = 0)) or ((DY < 0) and (top >= box.EditLines - box.EditRows)) then Exit;
  line := box.H / box.EditRows;
  if box.Runs.Count > 1 then line := box.Runs[1].Y - box.Runs[0].Y;
  GAreaRest := GAreaRest - DY / Max(1, line);
  by := Trunc(GAreaRest); GAreaRest := GAreaRest - by;
  SetAttr(tag, '_top', IntToStr(Max(0, Min(box.EditLines - box.EditRows, top + by))));
  if by <> 0 then GLayoutDirty := True;
  Result := True;
end;

procedure TinaScrollBy(X, Y, DX, DY: Single);
var cx, cy: Single; sb: TLayoutBox;
begin
  if GRoot = nil then Exit;
  cx := X / GDensity; cy := Y / GDensity;
  if (DY <> 0) and AreaScroll(cx, cy, DY) then Exit;
  sb := FindScrollBox(GRoot, cx, cy + GScrollY);
  if (sb <> nil) and (sb <> GRoot) and
     ((sb.ScrollableX and (sb.MaxScrollX > 0)) or (sb.Scrollable and (sb.MaxScroll > 0))) then
  begin
    if sb.ScrollableX and (sb.MaxScrollX > 0) then
      sb.ScrollLeft := Max(0, Min(sb.MaxScrollX, sb.ScrollLeft - DX));
    if sb.Scrollable and (sb.MaxScroll > 0) then
      sb.ScrollTop := Max(0, Min(sb.MaxScroll, sb.ScrollTop - DY));
    FireOnScroll(sb.Tag, sb.ScrollTop);
  end
  else
  begin
    GScrollY := GScrollY - DY;
    ClampScroll;
    FireOnScroll(FindOnScrollTag(GParser.Root), GScrollY);
  end;
end;

function TinaAnimActive: Integer;
begin
  if AnimActive then Result := 1 else Result := 0;
end;

function TinaTick: Integer;
const FRICTION = 0.95; STOPV = 0.3;
var nx, ny: Single; nowMs: QWord; dt: Double;
begin
  Result := 0;
  // time-driven canvas content (<lottie>) keeps the repaint loop alive. Advance
  // the clock by REAL elapsed time (clamped) so the animation runs at the correct
  // speed no matter what cadence the host posts frames at — this lets a shell
  // throttle repaints (e.g. Android at 30fps) for performance without slow-mo.
  if AnimActive then
  begin
    nowMs := GetTickCount64;
    if GLastTickMs = 0 then dt := 1.0 / 60.0 else dt := (nowMs - GLastTickMs) / 1000.0;
    GLastTickMs := nowMs;
    if dt < 0 then dt := 0;
    if dt > 0.1 then dt := 0.1;          // a stall shouldn't fast-forward the anim
    AnimAdvance(dt); Result := 1;
  end
  else
    GLastTickMs := 0;                     // reset so the next active run starts fresh
  if (GFlingVX = 0) and (GFlingVY = 0) then Exit;
  if GDragBox <> nil then
  begin
    if (GFlingVX <> 0) and GDragBox.ScrollableX and (GDragBox.MaxScrollX > 0) then
    begin
      nx := GDragBox.ScrollLeft - GFlingVX;
      if (nx <= 0) or (nx >= GDragBox.MaxScrollX) then GFlingVX := 0;
      GDragBox.ScrollLeft := Max(0, Min(GDragBox.MaxScrollX, nx));
    end
    else GFlingVX := 0;
    if (GFlingVY <> 0) and GDragBox.Scrollable and (GDragBox.MaxScroll > 0) then
    begin
      ny := GDragBox.ScrollTop - GFlingVY;
      if (ny <= 0) or (ny >= GDragBox.MaxScroll) then GFlingVY := 0;
      GDragBox.ScrollTop := Max(0, Min(GDragBox.MaxScroll, ny));
    end
    else GFlingVY := 0;
  end
  else
  begin
    GFlingVX := 0;
    GScrollY := GScrollY - GFlingVY;
    if (GScrollY <= 0) or (GScrollY >= MaxScroll) then GFlingVY := 0;
    ClampScroll;
  end;
  GFlingVX := GFlingVX * FRICTION;
  GFlingVY := GFlingVY * FRICTION;
  if Abs(GFlingVX) < STOPV then GFlingVX := 0;
  if Abs(GFlingVY) < STOPV then GFlingVY := 0;
  // a fling moved content this frame → full repaint (2); keep ticking while it runs
  Result := 2;
end;

procedure TinaBlurInput;
begin
  if GFocusedTag <> nil then begin BlurAll; GLayoutDirty := True; end;
end;

function TinaBlinkCaret: Integer;
begin
  if GFocusedTag = nil then begin Tina4CaretVisible := True; Exit(0); end;
  Tina4CaretVisible := not Tina4CaretVisible;
  Result := 1;
end;

{ The focused field has a new value and caret: lay out again and tell the app. }
procedure Edited(const Val: string; Caret: Integer);
begin
  SetAttr(GFocusedTag, 'value', Val);
  SetCaret(GFocusedTag, Caret);
  { Fire oninput so app logic can react to the edit — the same contract the
    range slider uses. This is what makes a live highlighter / editor possible:
    the handler reads value and rebuilds a highlighted view. }
  if GFocusedTag.HasAttribute('oninput') then
    DispatchAction(GFocusedTag.GetAttribute('oninput'));
end;

procedure InsertRaw(const Text: string);
var val: string; at: Integer;
begin
  val := GFocusedTag.GetAttribute('value'); at := CaretOf(GFocusedTag);
  Insert(Text, val, at + 1);
  Edited(val, at + Length(Text));
end;

procedure TinaInsert(const Text: string);
var t: string; i: Integer; area: Boolean;
begin
  if (GFocusedTag = nil) or (Text = '') then Exit;
  area := CtrlKind(GFocusedTag) = ckTextarea;
  t := StringReplace(Text, #13#10, #10, [rfReplaceAll]);
  for i := Length(t) downto 1 do
  begin
    if t[i] = #13 then t[i] := #10;
    if (t[i] in [#9, #10]) and not area then t[i] := ' '
    else if (t[i] < ' ') and not (t[i] in [#9, #10]) or (t[i] = #127) then Delete(t, i, 1);
  end;
  if t <> '' then InsertRaw(t);
end;

procedure TinaKey(Codepoint: Integer);
var val, action: string; at, other: Integer;
begin
  if GFocusedTag = nil then Exit;
  val := GFocusedTag.GetAttribute('value');
  at := CaretOf(GFocusedTag);
  case Codepoint of
    8:   begin
           other := StepBack(val, at);
           if other < at then begin Delete(val, other + 1, at - other); Edited(val, other); end;
         end;
    127: begin
           other := StepOn(val, at);
           if other > at then begin Delete(val, at + 1, other - at); Edited(val, at); end;
         end;
    10, 13:
         begin
           action := GFocusedTag.GetAttribute('onenter');
           if (Codepoint = 10) and (action <> '') then
           begin
             DispatchAction(action);
             if BuiltinsDirty then BuiltinsDirty := False;
             GLayoutDirty := True;
           end
           else if CtrlKind(GFocusedTag) = ckTextarea then InsertRaw(#10);
         end;
  else
    if (Codepoint >= 32) and (Codepoint < 256) then
      InsertRaw(Char(Codepoint))                 // a shell may send UTF-8 a byte at a time
    else if Codepoint >= 256 then
      InsertRaw(UTF8Encode(UnicodeString(WideChar(Codepoint and $FFFF))));
  end;
end;

procedure TinaSetValue(const Id, Value: string);
var t: THTMLTag;
begin
  if GParser = nil then Exit;
  t := FindById(GParser.Root, Id);
  if t = nil then Exit;
  SetAttr(t, 'value', Value);
  DelAttr(t, '_caret'); DelAttr(t, '_top'); DelAttr(t, '_seen');
  GLayoutDirty := True;
end;

procedure TinaSetAttr(const Id, Name, Value: string);
var t: THTMLTag;
begin
  if GParser = nil then Exit;
  t := FindById(GParser.Root, Id);
  if t = nil then Exit;
  if t.HasAttribute(LowerCase(Name)) and (t.GetAttribute(LowerCase(Name)) = Value) then Exit;   // it has it already
  SetAttr(t, Name, Value);
  GLayoutDirty := True;
end;

procedure TinaFocus(const Id: string);
var t: THTMLTag;
begin
  if GParser = nil then Exit;
  t := FindById(GParser.Root, Id);
  if (t = nil) or not (CtrlKind(t) in [ckTextInput, ckTextarea]) then Exit;
  if GFocusedTag <> t then DelAttr(t, '_caret');
  FocusTag(t);
  GLayoutDirty := True;
end;

function BoxOfId(const Id: string): TLayoutBox;
var t: THTMLTag;
begin
  Result := nil;
  if (GParser = nil) or (GRoot = nil) then Exit;
  if GLayoutDirty then LayoutDoc(GLayoutW);
  t := FindById(GParser.Root, Id);
  if t <> nil then Result := FindBoxForTag(GRoot, t);
end;

function TinaLinesOf(const Id: string): Integer;
var b: TLayoutBox;
begin
  b := BoxOfId(Id);
  if (b = nil) or (b.ControlKind <> ckTextarea) then Result := 0
  else Result := GEngine.EditLineCount(b);
end;

function TinaRectOf(const Id: string; out X, Y, W, H: Single): Boolean;
var b, up: TLayoutBox; p: THTMLTag;
begin
  X := 0; Y := 0; W := 0; H := 0;
  b := BoxOfId(Id);
  Result := b <> nil;
  if not Result then Exit;
  X := b.X; Y := b.Y - GScrollY; W := b.W; H := b.H;
  p := b.Tag.Parent;                             // scrollers it sits in
  while p <> nil do
  begin
    up := FindBoxForTag(GRoot, p);
    if up <> nil then begin X := X - up.ScrollLeft; Y := Y - up.ScrollTop; end;
    p := p.Parent;
  end;
end;

function TinaTextOf(const Id: string): string;
var t: THTMLTag;
begin
  Result := '';
  if GParser = nil then Exit;
  t := FindById(GParser.Root, Id);
  if t = nil then Exit;
  if CtrlKind(t) in [ckTextInput, ckTextarea] then Result := t.GetAttribute('value') else Result := InnerText(t);
end;

function TinaScrollTop(const Id: string): Single;
var b: TLayoutBox;
begin
  b := BoxOfId(Id);
  if b = nil then Result := 0 else Result := b.ScrollTop;
end;

procedure TinaScrollToEnd(const Id: string);
begin
  if Pos(#10 + Id + #10, #10 + GToEnd) = 0 then GToEnd := GToEnd + Id + #10;
end;

function TinaAtEnd(const Id: string): Boolean;
var b: TLayoutBox;
begin
  b := BoxOfId(Id);
  Result := (b = nil) or (Pos(#10 + Id + #10, #10 + GToEnd) > 0) or (b.ScrollTop >= b.MaxScroll - 4);
end;

function TinaFocusKind: Integer;
begin
  Result := FocusKindOf;
end;

function TinaFocusNext: Integer;
var list: Classes.TList; idx: Integer;
begin
  Result := 0;
  if GParser = nil then Exit;
  list := Classes.TList.Create;
  try
    CollectInputs(GParser.Root, list);
    idx := list.IndexOf(GFocusedTag);
    if (idx >= 0) and (idx + 1 < list.Count) then
    begin
      FocusTag(THTMLTag(list[idx + 1]));
      GLayoutDirty := True; GScrollToFocus := True;
      Result := FocusKindOf;
    end;
  finally
    list.Free;
  end;
end;

procedure TinaSetFile(const Name: string);
var tag: THTMLTag;
begin
  if (GFileTag = nil) or (Name = '') then Exit;
  tag := GFileTag;
  SetAttr(tag, 'value', Name);
  GFileTag := nil; GLayoutDirty := True;
  if tag.HasAttribute('onchange') then DispatchAction(tag.GetAttribute('onchange'));
end;

{ Deliver a chosen folder path to the file input that opened the folder picker:
  the full directory path becomes the control's `value`, and its `onchange` fires
  so app code reacts — the folder analogue of TinaSetFile. }
procedure TinaSetFolder(const Path: string);
var tag: THTMLTag;
begin
  if (GFileTag = nil) or (Path = '') then Exit;
  tag := GFileTag;
  SetAttr(tag, 'value', Path);
  GFileTag := nil; GLayoutDirty := True;
  if tag.HasAttribute('onchange') then DispatchAction(tag.GetAttribute('onchange'));
end;

procedure TinaSetPhoto(const Path: string);
var img: THTMLTag;
begin
  if (Path = '') or (GParser = nil) then Exit;
  img := FindById(GParser.Root, 'shot');
  if img <> nil then SetAttr(img, 'src', Path);
  if GFileTag <> nil then begin SetAttr(GFileTag, 'value', ExtractFileName(Path)); GFileTag := nil; end;
  GLayoutDirty := True;
end;

procedure TinaSetRecording(const Path: string);
var au: THTMLTag;
begin
  if GParser = nil then Exit;
  if GFileTag <> nil then
  begin
    DelAttr(GFileTag, 'recording');            // disarm regardless of outcome
    if Path <> '' then
    begin
      SetAttr(GFileTag, 'value', ExtractFileName(Path));
      // route the clip into an <audio id="rec" controls> player, like a photo
      // lands in <img id="shot">
      au := FindById(GParser.Root, 'rec');
      if (au <> nil) and SameText(au.TagName, 'audio') then SetAttr(au, 'src', Path);
      if GFileTag.HasAttribute('onrecord') then
        DispatchAction(GFileTag.GetAttribute('onrecord'));
    end;
    GFileTag := nil;
  end;
  GLayoutDirty := True;
end;

{ Recursively set the width of every [data-vu] element to L (0..1) as a percent. }
procedure ApplyVuLevel(Node: THTMLTag; L: Single);
var c: THTMLTag; w: Integer;
begin
  if Node = nil then Exit;
  if Node.HasAttribute('data-vu') then
  begin
    w := Round(L * 100);
    if w < 0 then w := 0 else if w > 100 then w := 100;
    Node.Style.AddOrSetValue('width', IntToStr(w) + '%');
  end;
  for c in Node.Children do ApplyVuLevel(c, L);
end;

procedure TinaSetAudioLevel(L: Single);
begin
  GAudioLevel := L;
  if GParser <> nil then
  begin
    ApplyVuLevel(GParser.Root, L);
    GLayoutDirty := True;
  end;
end;

{ Effective source URL of an <audio> tag: its `src`, else the first <source src>. }
function AudioSrcOf(Tag: THTMLTag): string;
var sc: THTMLTag;
begin
  Result := '';
  if Tag = nil then Exit;
  Result := Tag.GetAttribute('src');
  if Result <> '' then Exit;
  for sc in Tag.Children do
    if SameText(sc.TagName, 'source') then
    begin Result := sc.GetAttribute('src'); if Result <> '' then Exit; end;
end;

function TinaAudioSrc: string;
begin
  Result := AudioSrcOf(GAudioTag);
end;

function TinaAudioWantPlay: Boolean;
begin
  Result := (GAudioTag <> nil) and GAudioTag.HasAttribute('playing');
end;

procedure TinaSetAudioProgress(Fraction: Single; Playing: Boolean);
begin
  if GAudioTag = nil then Exit;
  if Fraction < 0 then Fraction := 0; if Fraction > 1 then Fraction := 1;
  SetAttr(GAudioTag, 'progress', FloatToStr(Fraction));
  // the shell is the source of truth for whether sound is actually coming out —
  // when a clip reaches its end it reports Playing=False so the glyph resets.
  if Playing then
  begin
    if not GAudioTag.HasAttribute('playing') then SetAttr(GAudioTag, 'playing', '');
  end
  else
    if GAudioTag.HasAttribute('playing') then DelAttr(GAudioTag, 'playing');
  GLayoutDirty := True;
end;

procedure TinaSetHeader(const Name, Value: string);
begin
  HttpSetHeader(Name, Value);
end;

procedure TinaInvalidateLayout;
begin
  GLayoutDirty := True;
end;

procedure TinaForgetImage(const Src: string);
begin
  if GCanvas <> nil then GCanvas.ForgetImage(Src);
  GLayoutDirty := True;
end;

procedure TinaSetCaptureProtected(Protect: Boolean);
begin
  SetCaptureProtected(Protect);   // paint-time redaction of class="sensitive"
end;

procedure TinaSetColorScheme(Dark: Boolean);
begin
  if Dark = GDarkMode then Exit;
  GDarkMode := Dark;
  GLayoutDirty := True;   // re-cascade: @media prefers-color-scheme rules change
end;

{ The engine's current dark/light state — so an app can flip it reliably
  (TinaSetColorScheme(not TinaDarkMode)) instead of tracking its own copy, which
  drifts from whatever the host set and makes the first toggle a no-op. }
function TinaDarkMode: Boolean;
begin
  Result := GDarkMode;
end;

{ ---- Native media embeds ---------------------------------------------- }

procedure CollectEmbeds(Box: TLayoutBox);
var c, sc: THTMLTag; b: TLayoutBox; src: string; n: Integer;
begin
  if Box = nil then Exit;
  if (Box.Tag <> nil) and SameText(Box.Tag.TagName, 'iframe') then
  begin
    { External web content: the shell overlays the OS's own web view on the
      CONTENT box (inside the UA frame border and any padding), loads `src`, and
      keeps one view per element (Key) so a src change reloads it in place. The
      engine itself never renders web content — see ADR-0016. }
    c := Box.Tag;
    n := Length(GEmbeds); SetLength(GEmbeds, n + 1);
    GEmbeds[n].Src := Trim(c.GetAttribute('src'));
    GEmbeds[n].Poster := '';
    GEmbeds[n].X := Box.X + Box.Style.BorderWidths.Left + Box.Style.Padding.Left;
    GEmbeds[n].Y := Box.Y + Box.Style.BorderWidths.Top + Box.Style.Padding.Top - GScrollY;
    GEmbeds[n].W := Box.W - Box.Style.BorderWidths.Left - Box.Style.BorderWidths.Right
                          - Box.Style.Padding.Left - Box.Style.Padding.Right;
    GEmbeds[n].H := Box.H - Box.Style.BorderWidths.Top - Box.Style.BorderWidths.Bottom
                          - Box.Style.Padding.Top - Box.Style.Padding.Bottom;
    GEmbeds[n].Kind := 5;
    GEmbeds[n].Key := c.GetAttribute('id');
    if GEmbeds[n].Key = '' then GEmbeds[n].Key := 'iframe:' + IntToStr(GIframeSeq);
    Inc(GIframeSeq);
    GEmbeds[n].Formats := ''; GEmbeds[n].OnScan := ''; GEmbeds[n].ResultSel := '';
    GEmbeds[n].Flags := 0;
  end
  else if (Box.Tag <> nil) and SameText(Box.Tag.TagName, 'video') then
  begin  // <audio> is now an engine-drawn control (ckAudio), not a native overlay
    c := Box.Tag;
    src := c.GetAttribute('src');
    if src = '' then                      // else the first <source src>
      for sc in c.Children do
        if (src = '') and SameText(sc.TagName, 'source') then
          src := sc.GetAttribute('src');
    n := Length(GEmbeds); SetLength(GEmbeds, n + 1);
    GEmbeds[n].Src := src;
    GEmbeds[n].Poster := c.GetAttribute('poster');
    GEmbeds[n].X := Box.X;
    GEmbeds[n].Y := Box.Y - GScrollY;     // content → screen (scroll applied)
    GEmbeds[n].W := Box.W;
    GEmbeds[n].H := Box.H;
    if SameText(c.TagName, 'audio') then GEmbeds[n].Kind := 1 else GEmbeds[n].Kind := 0;
    GEmbeds[n].Flags := 0;                 // presence of each boolean attribute
    if c.HasAttribute('controls') then GEmbeds[n].Flags := GEmbeds[n].Flags or 1;
    if c.HasAttribute('autoplay') then GEmbeds[n].Flags := GEmbeds[n].Flags or 2;
    if c.HasAttribute('loop')     then GEmbeds[n].Flags := GEmbeds[n].Flags or 4;
    if c.HasAttribute('muted')    then GEmbeds[n].Flags := GEmbeds[n].Flags or 8;
    GEmbeds[n].Formats := ''; GEmbeds[n].OnScan := '';
  end
  else if (Box.Tag <> nil) and SameText(Box.Tag.TagName, 'barcode-scanner') then
  begin
    { A live camera scanner: the core lays out the placeholder box; a shell
      overlays a camera preview + decoder over it (like a <video> overlay) and
      calls TinaScanResult on a decode → fires `onscan`. }
    c := Box.Tag;
    n := Length(GEmbeds); SetLength(GEmbeds, n + 1);
    GEmbeds[n].Src := ''; GEmbeds[n].Poster := '';
    GEmbeds[n].X := Box.X;
    GEmbeds[n].Y := Box.Y - GScrollY;
    GEmbeds[n].W := Box.W;
    GEmbeds[n].H := Box.H;
    GEmbeds[n].Kind := 2;
    GEmbeds[n].Formats := c.GetAttribute('formats');   // '' = any supported
    GEmbeds[n].OnScan := c.GetAttribute('onscan');
    GEmbeds[n].ResultSel := c.GetAttribute('result');  // element to fill with the decode
    GEmbeds[n].Flags := 0;
    if c.HasAttribute('torch') then GEmbeds[n].Flags := GEmbeds[n].Flags or 1;
  end
  else if (Box.Tag <> nil) and SameText(Box.Tag.TagName, 'camera-view') then
  begin
    { A live camera preview (no decoder): the core lays out the placeholder box; a
      shell overlays a native camera preview over it (same overlay model as <video>
      and <barcode-scanner>) via StartCameraPreview. Src carries the element id (so
      a shell can key its session + GrabCameraFrame), Formats carries `facing`. }
    c := Box.Tag;
    n := Length(GEmbeds); SetLength(GEmbeds, n + 1);
    GEmbeds[n].Src := c.GetAttribute('id');
    GEmbeds[n].Poster := '';
    GEmbeds[n].X := Box.X;
    GEmbeds[n].Y := Box.Y - GScrollY;
    GEmbeds[n].W := Box.W;
    GEmbeds[n].H := Box.H;
    GEmbeds[n].Kind := 4;
    GEmbeds[n].Formats := c.GetAttribute('facing', 'back');   // 'front' | 'back'
    GEmbeds[n].OnScan := ''; GEmbeds[n].ResultSel := '';
    GEmbeds[n].Flags := 0;
  end
  else if (Box.Tag <> nil) and
          (SameText(Box.Tag.TagName, 'scene') or SameText(Box.Tag.TagName, 'model')) then
  begin
    { A 3D scene: the core only lays out the box and reports it. A shell that has
      the loadable 3D plugin (Tina43DProxy → libtina43d) renders the scene as a
      base layer and composites the HTML overlay on top; without the plugin the
      box is simply empty. `src` = a glTF/scene URL. No engine code is linked
      into the core — this is a placeholder embed, like <barcode-scanner>. }
    c := Box.Tag;
    n := Length(GEmbeds); SetLength(GEmbeds, n + 1);
    GEmbeds[n].Src := c.GetAttribute('src');
    GEmbeds[n].Poster := c.GetAttribute('poster');    // still image before the plugin loads
    GEmbeds[n].X := Box.X;
    GEmbeds[n].Y := Box.Y - GScrollY;
    GEmbeds[n].W := Box.W;
    GEmbeds[n].H := Box.H;
    GEmbeds[n].Kind := 3;
    GEmbeds[n].Formats := ''; GEmbeds[n].OnScan := ''; GEmbeds[n].ResultSel := '';
    GEmbeds[n].Flags := 0;
    if c.HasAttribute('controls') then GEmbeds[n].Flags := GEmbeds[n].Flags or 1;  // walk/orbit input
  end;
  for b in Box.Children do CollectEmbeds(b);
end;

function TinaEmbedCount: Integer;
begin
  SetLength(GEmbeds, 0);
  GIframeSeq := 0;
  CollectEmbeds(GRoot);
  Result := Length(GEmbeds);
end;

procedure TinaEmbedRect(Index: Integer; out X, Y, W, H: Single);
begin
  X := 0; Y := 0; W := 0; H := 0;
  if (Index >= 0) and (Index < Length(GEmbeds)) then
  begin
    X := GEmbeds[Index].X; Y := GEmbeds[Index].Y;
    W := GEmbeds[Index].W; H := GEmbeds[Index].H;
  end;
end;

function TinaEmbedSrc(Index: Integer): string;
begin
  if (Index >= 0) and (Index < Length(GEmbeds)) then Result := GEmbeds[Index].Src
  else Result := '';
end;

function TinaEmbedFlags(Index: Integer): Integer;
begin
  if (Index >= 0) and (Index < Length(GEmbeds)) then Result := GEmbeds[Index].Flags
  else Result := 0;
end;

function TinaEmbedPoster(Index: Integer): string;
begin
  if (Index >= 0) and (Index < Length(GEmbeds)) then Result := GEmbeds[Index].Poster
  else Result := '';
end;

function TinaEmbedKind(Index: Integer): Integer;
begin
  if (Index >= 0) and (Index < Length(GEmbeds)) then Result := GEmbeds[Index].Kind
  else Result := 0;
end;

function TinaEmbedKey(Index: Integer): string;
begin
  Result := '';
  if (Index < 0) or (Index >= Length(GEmbeds)) then Exit;
  Result := GEmbeds[Index].Key;
  if Result = '' then Result := GEmbeds[Index].Src;
end;

function TinaEmbedFormats(Index: Integer): string;
begin
  if (Index >= 0) and (Index < Length(GEmbeds)) then Result := GEmbeds[Index].Formats
  else Result := '';
end;

function TinaScanResult(Index: Integer; const Value, Format: string): Boolean;
var sel: string;
begin
  Result := False;
  if (Index < 0) or (Index >= Length(GEmbeds)) then Exit;
  if GEmbeds[Index].Kind <> 2 then Exit;
  // `result="#id"` — fill the named element with the decoded text (no app code needed)
  sel := Trim(GEmbeds[Index].ResultSel);
  if sel <> '' then
  begin
    ApplyResultFill(sel, Value);
    Result := True;
  end;
  // fire the onscan action too, if any
  if GEmbeds[Index].OnScan <> '' then
    Result := DispatchActionArgs(GEmbeds[Index].OnScan, Value) or Result;
  if BuiltinsDirty then begin BuiltinsDirty := False; GLayoutDirty := True; end;
end;

finalization
  GFrond.Free;
  GIncPending.Free;
  GViewPending.Free;

end.

unit Tina4App;

(*
  Tina4App - one cross-platform native-app host for a Tina4Pascal project.

  A scaffolded project's src/app/main.pas is tiny: it sets mode+H, includes the
  app.rc resource for the exe icon, uses Tina4App, and calls RunApp with the
  window title, the template dir + entry template, a JSON context, the icon PNG,
  and the initial size.

  RunApp opens a native window on the current OS (Win32/GDI, X11, or Cocoa),
  renders the Frond/Twig template through the shared Tina4Interact engine, wears
  the given icon, and runs the event loop - HTML/CSS drives everything, the same
  engine on every platform.
*)

{$mode objfpc}{$H+}

interface

{ Title      window caption
  TemplateDir/Template  Frond/Twig template to render (dir + entry file)
  JsonContext           template variables, e.g. '{"name":"World"}'
  IconPath              PNG for the window/taskbar icon ('' = none)
  W,H        initial window size }
procedure RunApp(const Title, TemplateDir, Template, JsonContext, IconPath: string;
  W, H: Integer);

implementation

uses
  SysUtils, Classes, Tina4CanvasPdf, Tina4Events, Tina4Services, Tina4Http,
  Tina4Purchases, Tina4PurchasesLocal,
{$IFDEF WINDOWS}
  Windows, ShlObj, ActiveX, Tina4RenderBackend, Tina4ShellWin, Tina4ShellWinD2D, Tina4Interact, Tina4LinkOpen;
{$ENDIF}
{$IFDEF LINUX}
  ctypes, BaseUnix, Unix, Tina4RenderBackend, Tina4ShellLinux, Tina4Interact, Tina4LinkOpen;
{$ENDIF}
{$IFDEF DARWIN}
  Tina4RenderBackend, Tina4ShellCocoa, Tina4Interact, Tina4LinkOpen, Tina4LocationMacOS,
  {$IFDEF TINA4_STOREKIT}
  // Mac App Store build (tina4pascal release macos): purchases go through
  // StoreKit 2, the same ios/app/Tina4Store.swift linked into the binary
  Tina4PurchasesIOS,
  {$ENDIF}
  Tina4BundlePaths;
{$ENDIF}

{ Give the key-value store a home the first time a windowed app starts, unless
  the app already chose one: <per-user app data>/<exe name>/tina4store.dat.
  Without this the store lives in memory only and is lost on quit. }
procedure InitAppStore;
begin
  if StorePath = '' then
    StoreInit(AppDataDir(ChangeFileExt(ExtractFileName(ParamStr(0)), '')));
{$IFDEF TINA4_STOREKIT}
  // the Mac App Store build sells through StoreKit, never the local ledger
  if not Tina4HasPurchaseAdapter then InstallIOSPurchases;
{$ENDIF}
  // desktop has no app store: purchases use the local ledger next to the
  // store (Tina4PurchasesLocal), unless the app installed its own adapter
  if not Tina4HasPurchaseAdapter then InstallLocalPurchases;
end;

{ Render the requested template into the engine's DOM. TinaRenderTemplate takes
  the template TEXT (with {% include %}/{% extends %} resolved from the template
  dir), so we load the entry file's contents and hand them over. }
procedure LoadUI(const TemplateDir, Template, JsonContext: string);
var path, body: string; sl: TStringList;
begin
  if TemplateDir <> '' then TinaSetTemplateDir(TemplateDir);
  if Template <> '' then
  begin
    if TemplateDir <> '' then path := IncludeTrailingPathDelimiter(TemplateDir) + Template
    else path := Template;
    if FileExists(path) then
    begin
      sl := TStringList.Create;
      try sl.LoadFromFile(path); body := sl.Text; finally sl.Free; end;
      TinaRenderTemplate(body, JsonContext);
    end
    { Not a file — treat the argument itself as the template/markup. This lets an
      app EMBED its UI (a compiled-in HTML string) and stay a standalone binary,
      with no external asset to ship alongside the exe. }
    else if Pos('<', Template) > 0 then
      TinaRenderTemplate(Template, JsonContext)
    else
      TinaSetHtml('<h1 style="font-family:sans-serif;padding:24px;color:#c0392b">Template not found: ' + Template + '</h1>');
  end
  else
    TinaSetHtml('<h1 style="font-family:sans-serif;padding:24px">Hello World!</h1>');
end;

var
  { Set by `--dump-html <file>`: render the template to HTML and exit (no window),
    so the mobile host build can bundle the exact same UI as a static asset. }
  GDumpHtml: string = '';
  { Set by `--script <file>`: replay a UI script headlessly (click/type/scroll +
    snap between steps) — deterministic repro / automated testing. }
  GScript: string = '';
  { Set by `--pdf <file>`: render the whole document to a PDF and exit (no window).
    The SAME engine paints into a Tina4CanvasPdf — headless HTML→PDF. }
  GPdfOut: string = '';

type
  TRenderProc = procedure;                     // (re)render the current frame headless
  TSaveProc = procedure(const Path: string);   // save the current frame to an image

{ Command-line (headless dev/inspection modes; any combination):
    --snapshot <img>          render one frame to an image and exit
    --overlay                 with --snapshot: draw layout-box outlines
    --dom <file>              write the DOM tree JSON and exit
    --boxes <file>            write the layout-box tree JSON and exit
    --inspect <x> <y> <file>  write the element-at-(x,y) JSON and exit
    --dump-html <file>        render the template to HTML and exit (mobile asset)
    --width N / --height N     viewport size for the above
  Any of these makes the app run headless (no window). }
procedure ParseArgs(out Snap: string; var W, H: Integer; out Overlay: Boolean;
  out DumpKind, DumpOut: string; out IX, IY: Single);
var i: Integer;
begin
  Snap := ''; Overlay := False; DumpKind := ''; DumpOut := ''; IX := 0; IY := 0;
  GDumpHtml := ''; GScript := ''; GPdfOut := ''; i := 1;
  while i <= ParamCount do
  begin
    if (ParamStr(i) = '--snapshot') and (i < ParamCount) then begin Inc(i); Snap := ParamStr(i); end
    else if ParamStr(i) = '--overlay' then Overlay := True
    else if (ParamStr(i) = '--dump-html') and (i < ParamCount) then begin Inc(i); GDumpHtml := ParamStr(i); end
    else if (ParamStr(i) = '--script') and (i < ParamCount) then begin Inc(i); GScript := ParamStr(i); end
    else if (ParamStr(i) = '--pdf') and (i < ParamCount) then begin Inc(i); GPdfOut := ParamStr(i); end
    else if (ParamStr(i) = '--width') and (i < ParamCount) then begin Inc(i); W := StrToIntDef(ParamStr(i), W); end
    else if (ParamStr(i) = '--height') and (i < ParamCount) then begin Inc(i); H := StrToIntDef(ParamStr(i), H); end
    else if (ParamStr(i) = '--dom') and (i < ParamCount) then begin Inc(i); DumpKind := 'dom'; DumpOut := ParamStr(i); end
    else if (ParamStr(i) = '--boxes') and (i < ParamCount) then begin Inc(i); DumpKind := 'boxes'; DumpOut := ParamStr(i); end
    else if (ParamStr(i) = '--inspect') and (i + 2 < ParamCount + 1) then
    begin
      DumpKind := 'inspect';
      IX := StrToFloatDef(ParamStr(i+1), 0); IY := StrToFloatDef(ParamStr(i+2), 0);
      if i + 3 <= ParamCount then DumpOut := ParamStr(i+3);
      Inc(i, 3);
    end;
    Inc(i);
  end;
end;

{ Write a string to a file (the JSON dumps). }
procedure WriteStrFile(const Path, S: string);
var fs: TFileStream;
begin
  if Path = '' then begin Writeln(S); Exit; end;
  fs := TFileStream.Create(Path, fmCreate);
  try if S <> '' then fs.WriteBuffer(S[1], Length(S)); finally fs.Free; end;
end;

{ After a headless frame, emit whichever JSON dump was requested. }
procedure EmitDump(const DumpKind, DumpOut: string; IX, IY: Single);
begin
  if DumpKind = 'dom' then WriteStrFile(DumpOut, TinaDumpDom)
  else if DumpKind = 'boxes' then WriteStrFile(DumpOut, TinaBoxTree)
  else if DumpKind = 'inspect' then WriteStrFile(DumpOut, TinaHitTestInfo(IX, IY));
end;

{ After LoadUI has rendered the template into the engine, write the resulting HTML
  to the --dump-html path and exit. Called by every platform's RunApp so the same
  code renders the asset regardless of which desktop host runs the dump. }
procedure DumpHtmlAndExitIfRequested;
var sl: TStringList;
begin
  if GDumpHtml = '' then Exit;
  sl := TStringList.Create;
  try sl.Text := TinaCurrentHtml; sl.SaveToFile(GDumpHtml);
  finally sl.Free; end;
  Halt(0);
end;

{ --pdf: render the whole document to a PDF and exit, headless — a Tina4CanvasPdf
  is the engine's canvas, laid out at the given page width (points) and sized to
  the full content height. Must run BEFORE any GUI shell is created. }
procedure RenderPdfAndExit(const TemplateDir, Template, JsonContext: string; WPt: Integer);
var pdf: TTina4CanvasPdf; h: Single;
begin
  if GPdfOut = '' then Exit;
  if WPt <= 0 then WPt := 800;
  pdf := TTina4CanvasPdf.Create(WPt, 100);
  TinaInit(pdf);
  LoadUI(TemplateDir, Template, JsonContext);
  h := TinaLayoutOnly(WPt, 1.0);
  if h < 10 then h := 1100;
  pdf.SetPageSize(WPt, h);
  TinaFrame(WPt, Round(h), 1.0);
  pdf.SaveToFile(GPdfOut);
  Halt(0);
end;

{ A line for whoever started the program. A Windows program without a console has no StdErr of its own: writing to it
  puts up a message box, and a script would wait there for a click nobody makes. A pipe it was given still works. }
procedure SayError(const S: string);
var h: THandle; line: string;
begin
  line := S + LineEnding;
  h := {$IFDEF WINDOWS}GetStdHandle(STD_ERROR_HANDLE){$ELSE}StdErrorHandle{$ENDIF};
  if (h <> 0) and (h <> THandle(-1)) then FileWrite(h, line[1], Length(line));
end;

{ Replay a UI script headlessly. One command per line (blank / # lines skipped):
    click X Y | down X Y | up X Y | move X Y | drag X Y | hover X Y
    scroll X Y DX DY | key <text...> | enter | tab | backspace | esc
    dispatch <action> <args...> | snap <file>
    tap <id>              click the middle of an element, wherever it is laid out
    wait <ms>             let the program's own ticks run for that long
    until <id> <text...>  the same until the element holds the text (at most 60 s;
                          then the run ends with exit code 3)
  Render() re-renders the frame after each action; Save(file) writes an image.
  This is deterministic UI automation - the same events, no human. }
{ A script copies into here, so playing one never touches the user's clipboard. }
var GScriptCopied: string = '';
procedure ScriptCopied(const Text: string); begin GScriptCopied := Text; end;
procedure SaveCopied(const Path: string);
var fs: TFileStream;
begin
  fs := TFileStream.Create(Path, fmCreate);
  try if GScriptCopied <> '' then fs.WriteBuffer(GScriptCopied[1], Length(GScriptCopied)); finally fs.Free; end;
end;

procedure RunScript(const Path: string; Render: TRenderProc; Save: TSaveProc);
var sl: TStringList; i, k: Integer; line, cmd, rest: string;
  function Arg(n: Integer): string;
  var p: TStringList; r: string;
  begin
    p := TStringList.Create;
    try p.Delimiter := ' '; p.StrictDelimiter := False; p.DelimitedText := line;
      if n < p.Count then r := p[n] else r := '';
    finally p.Free; end;
    Arg := r;
  end;
  function F(n: Integer): Single; begin F := StrToFloatDef(Arg(n), 0); end;
  procedure Live(ForMs: Integer; const Id, Text: string);     // ticks run; stops early when Id holds Text
  var t0: QWord;
  begin
    t0 := GetTickCount64;
    repeat
      if HttpPump > 0 then Render();
      if FireAppTick then Render();
      if (Id <> '') and (Pos(Text, TinaTextOf(Id)) > 0) then Exit;
      Sleep(10);
    until Integer(GetTickCount64 - t0) >= ForMs;
    if Id <> '' then
    begin
      SayError('script: ' + Id + ' never held "' + Text + '" but "' + TinaTextOf(Id) + '"');
      Halt(3);
    end;
  end;
var tx, ty, tw, th: Single; limit: Integer;
begin
  if not FileExists(Path) then Exit;
  sl := TStringList.Create;
  try
    sl.LoadFromFile(Path);
    limit := 60000;
    Tina4SetClipboardHandler(@ScriptCopied);
    Render();                                   // initial frame
    for i := 0 to sl.Count - 1 do
    begin
      line := Trim(sl[i]);
      if (line = '') or (line[1] = '#') then Continue;
      cmd := LowerCase(Arg(0));
      if cmd = 'click' then begin TinaTouch(0, F(1), F(2)); TinaTouch(1, F(1), F(2)); Render(); end
      else if cmd = 'down' then begin TinaTouch(0, F(1), F(2)); Render(); end
      else if cmd = 'up' then begin TinaTouch(1, F(1), F(2)); Render(); end
      else if (cmd = 'move') or (cmd = 'drag') then begin TinaTouch(2, F(1), F(2)); Render(); end
      else if cmd = 'hover' then begin TinaHover(F(1), F(2)); Render(); end
      else if cmd = 'scroll' then begin TinaScrollBy(F(1), F(2), F(3), F(4)); Render(); end
      else if cmd = 'enter' then begin TinaKey(10); Render(); end
      else if cmd = 'backspace' then begin TinaKey(8); Render(); end
      else if cmd = 'tab' then begin TinaFocusNext; Render(); end
      else if cmd = 'esc' then begin TinaBlurInput; Render(); end
      else if cmd = 'key' then
      begin
        rest := Copy(line, 5, MaxInt);          // text after "key "
        TinaInsert(rest);
        Render();
      end
      else if cmd = 'dispatch' then
      begin
        { dispatch a NAMED action headlessly: `dispatch <action> <args...>`.
          Args are the rest of the line verbatim (no "(...)" parsing), so a
          value may contain spaces/paths. Lets a UI script drive app logic
          directly, not just by coordinate — the headless analogue of an
          onclick. }
        rest := Trim(Copy(line, Length('dispatch') + 2, MaxInt));
        k := Pos(' ', rest);
        if k > 0 then DispatchActionArgs(Copy(rest, 1, k - 1), Trim(Copy(rest, k + 1, MaxInt)))
        else DispatchActionArgs(rest, '');
        Render();
      end
      else if cmd = 'snap' then Save(Arg(1))
      else if cmd = 'copied' then SaveCopied(Trim(Copy(line, 8, MaxInt)))    // what was copied last, into a file
      else if cmd = 'tap' then
      begin
        if not TinaRectOf(Arg(1), tx, ty, tw, th) then
        begin SayError('script: no ' + Arg(1) + ' on the page'); Halt(3); end;
        TinaTouch(0, tx + tw / 2, ty + th / 2); TinaTouch(1, tx + tw / 2, ty + th / 2); Render();
      end
      else if cmd = 'wait' then Live(StrToIntDef(Arg(1), 0), '', '')
      else if cmd = 'limit' then limit := StrToIntDef(Arg(1), limit)   // how long an until waits
      else if cmd = 'until' then
      begin
        rest := Trim(Copy(line, 7, MaxInt)); k := Pos(' ', rest + ' ');
        Live(limit, Copy(rest, 1, k - 1), Trim(Copy(rest, k + 1, MaxInt)));
        Render();
      end;
    end;
  finally sl.Free; end;
end;

{$IFDEF WINDOWS}
{ ---- Windows / Win32 + GDI ---- }
var
  GCanvas: TWinCanvas;
  GD2D: TD2DCanvas = nil;      // GPU Direct2D canvas (nil => GDI+ path)
  GUseD2D: Boolean = False;    // set in RunApp once the D2D target is live
  GShowFrames: Boolean = False; // TINA4_FRAMES=1: show a repaint counter in the title
  GFrameCount: Int64 = 0;
  GAppTitle: UnicodeString = '';
  GHwnd: HWND;
  GW: Integer = 1024;
  GH: Integer = 768;
  GWinScale: Single = 1;       // device-pixels-per-CSS-px (HiDPI). 1.5 at 150% scaling.
  GMouseDown: Boolean = False;

procedure WRepaint; begin InvalidateRect(GHwnd, nil, False); end;


{ The back-buffer (memory DC + 32bpp top-down DIB) is kept across frames and only
  rebuilt when its size changes — recreating a full-screen DIB every frame is a
  large alloc/free + GDI churn that dominates paint at high resolution. GBbW/GBbH
  are the RENDER (back-buffer) dimensions, which may be smaller than the window. }
const
  { Software compositing is pixel-bound, so a large window is rendered at a reduced
    resolution and StretchBlt'd up — keeps a maximised 4K window smooth. Windows up
    to this physical width render 1:1 (crisp); wider ones are scaled. }
  RENDER_MAX_W = 2560;
var
  GBbDC: HDC = 0; GBbDib: HBITMAP = 0; GBbOld: HGDIOBJ = 0;
  GBbBits: PByte = nil; GBbW: Integer = 0; GBbH: Integer = 0;

{ Physical render size for the current window, and the density that keeps the CSS
  viewport at the full window size (so layout is unchanged — only rasterisation
  resolution drops). }
procedure RenderDims(out rw, rh: Integer; out dens: Single);
begin
  if (GW > RENDER_MAX_W) and (GW > 0) then
  begin
    rw := RENDER_MAX_W;
    rh := Round(Int64(GH) * RENDER_MAX_W div GW);
    if rh < 1 then rh := 1;
    dens := (rw / GW) * GWinScale;
  end
  else begin rw := GW; rh := GH; dens := GWinScale; end;
end;

procedure EnsureBackBuffer(dc: HDC; rw, rh: Integer);
var bmi: BITMAPINFO;
begin
  if (GBbDC <> 0) and (GBbW = rw) and (GBbH = rh) then Exit;   // reuse
  if GBbDC <> 0 then
  begin
    SelectObject(GBbDC, GBbOld); DeleteObject(GBbDib); DeleteDC(GBbDC);
    GBbDC := 0; GBbDib := 0; GBbBits := nil;
  end;
  GBbDC := CreateCompatibleDC(dc);
  FillChar(bmi, SizeOf(bmi), 0);
  bmi.bmiHeader.biSize := SizeOf(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth := rw; bmi.bmiHeader.biHeight := -rh;
  bmi.bmiHeader.biPlanes := 1; bmi.bmiHeader.biBitCount := 32; bmi.bmiHeader.biCompression := BI_RGB;
  GBbBits := nil; GBbDib := CreateDIBSection(0, bmi, DIB_RGB_COLORS, GBbBits, 0, 0);
  GBbOld := SelectObject(GBbDC, GBbDib);
  GBbW := rw; GBbH := rh;
end;

procedure FreeBackBuffer;
begin
  if GBbDC = 0 then Exit;
  SelectObject(GBbDC, GBbOld); DeleteObject(GBbDib); DeleteDC(GBbDC);
  GBbDC := 0; GBbDib := 0; GBbBits := nil; GBbW := 0; GBbH := 0;
end;

procedure WPaint(dc: HDC);
var rw, rh: Integer; dens: Single;
begin
  // GPU path: Direct2D renders the full viewport and presents straight to the
  // HWND — no reduced-resolution back-buffer, no StretchBlt. On device-lost the
  // target is rebuilt and the frame re-requested.
  if GUseD2D and (GD2D <> nil) then
  begin
    GD2D.BeginFrame;
    TinaFrame(GW, GH, GWinScale);   // GW/GH are physical px; lay out at CSS px, raster crisp
    if not GD2D.EndFrame then begin GD2D.Recreate; WRepaint; end;
    Inc(GFrameCount);
    // Diagnostic (TINA4_FRAMES=1): the title counter rises on every repaint, so
    // you can confirm the window is re-rendering on hover (parallax should track).
    if GShowFrames then
      SetWindowTextW(GHwnd, PWideChar(GAppTitle + '  [frames ' +
        UnicodeString(IntToStr(GFrameCount)) + '  win ' + UnicodeString(IntToStr(GW)) +
        'x' + UnicodeString(IntToStr(GH)) + '  rt ' + UnicodeString(IntToStr(GD2D.RtW)) +
        'x' + UnicodeString(IntToStr(GD2D.RtH)) + ']'));
    Exit;
  end;
  RenderDims(rw, rh, dens);
  EnsureBackBuffer(dc, rw, rh);
  if (GBbDib = 0) or (GBbBits = nil) then Exit;
  // One memset clears RGB and alpha to opaque white in a single pass. TinaFrame
  // repaints the whole viewport over this each frame.
  FillChar(GBbBits^, rw * rh * 4, $FF);
  GCanvas.BeginFrame(GBbDC, GBbBits, rw, rh);
  TinaFrame(rw, rh, dens);     // full CSS viewport (GWxGH css px), rasterised at rw x rh
  GdiFlush;
  if (rw = GW) and (rh = GH) then
    BitBlt(dc, 0, 0, GW, GH, GBbDC, 0, 0, SRCCOPY)
  else
  begin
    SetStretchBltMode(dc, HALFTONE); SetBrushOrgEx(dc, 0, 0, nil);
    StretchBlt(dc, 0, 0, GW, GH, GBbDC, 0, 0, rw, rh, SRCCOPY);   // hardware upscale
  end;
end;

{ Native Windows folder picker (classic Shell browse dialog — no COM init needed).
  Returns the chosen directory path or '' if cancelled. }
function WinPickFolder: string;
var bi: TBrowseInfoW; idl: PItemIDList; buf: array[0..MAX_PATH] of WideChar;
begin
  Result := '';
  FillChar(bi, SizeOf(bi), 0);
  bi.hwndOwner := GHwnd;
  bi.ulFlags := BIF_RETURNONLYFSDIRS;
  idl := SHBrowseForFolderW(@bi);
  if idl <> nil then
  begin
    if SHGetPathFromIDListW(idl, @buf[0]) then Result := UTF8Encode(UnicodeString(PWideChar(@buf[0])));
    CoTaskMemFree(idl);
  end;
end;

{ comdlg32's file dialog, declared here so no extra unit is linked }
type
  TOpenFileNameRec = record
    lStructSize: DWORD; hwndOwner: HWND; hInstance: HINST;
    lpstrFilter, lpstrCustomFilter: PWideChar; nMaxCustFilter, nFilterIndex: DWORD;
    lpstrFile: PWideChar; nMaxFile: DWORD; lpstrFileTitle: PWideChar; nMaxFileTitle: DWORD;
    lpstrInitialDir, lpstrTitle: PWideChar; Flags: DWORD; nFileOffset, nFileExtension: Word;
    lpstrDefExt: PWideChar; lCustData: LPARAM; lpfnHook: Pointer; lpTemplateName: PWideChar;
    pvReserved: Pointer; dwReserved, FlagsEx: DWORD;
  end;
function OpenFileDialogW(var ofn: TOpenFileNameRec): BOOL; stdcall; external 'comdlg32.dll' name 'GetOpenFileNameW';

function WinPickFile: string;
var ofn: TOpenFileNameRec; buf: array[0..32767] of WideChar;
begin
  Result := '';
  FillChar(ofn, SizeOf(ofn), 0); buf[0] := #0;
  ofn.lStructSize := SizeOf(ofn); ofn.hwndOwner := GHwnd;
  ofn.lpstrFile := @buf[0]; ofn.nMaxFile := Length(buf);
  ofn.Flags := $00001000 or $00000800 or $00000008;   // the file and its folder exist; keep our own current folder
  if OpenFileDialogW(ofn) then Result := UTF8Encode(UnicodeString(PWideChar(@buf[0])));
end;

function WinClipboardText: string;
var h: THandle; p: PWideChar;
begin
  Result := '';
  if not OpenClipboard(GHwnd) then Exit;
  h := GetClipboardData(CF_UNICODETEXT);
  if h <> 0 then
  begin
    p := PWideChar(GlobalLock(h));
    if p <> nil then begin Result := UTF8Encode(UnicodeString(p)); GlobalUnlock(h); end;
  end;
  CloseClipboard;
end;

{ Keys that are not letters. Letters come by WM_CHAR. }
procedure WinKeyDown(vk: WPARAM);
begin
  case vk of
    VK_LEFT:   TinaCaret(tcmLeft);
    VK_RIGHT:  TinaCaret(tcmRight);
    VK_UP:     TinaCaret(tcmUp);
    VK_DOWN:   TinaCaret(tcmDown);
    VK_HOME:   TinaCaret(tcmHome);
    VK_END:    TinaCaret(tcmEnd);
    VK_DELETE: TinaKey(127);
  else Exit;
  end;
  WRepaint;
end;

var
  GHighHalf: WideChar = #0;      // the first half of a letter outside the 16-bit range

procedure WinChar(wp: WPARAM);
var c: WideChar;
begin
  c := WideChar(Word(wp));
  if (Ord(c) >= $D800) and (Ord(c) < $DC00) then begin GHighHalf := c; Exit; end;
  case Ord(c) of
    8:  TinaKey(8);
    13: if GetKeyState(VK_SHIFT) < 0 then TinaKey(13) else TinaKey(10);
    10: TinaKey(13);                                   // Ctrl+Enter
    22: TinaInsert(WinClipboardText);                  // Ctrl+V
  else
    if Ord(c) < 32 then Exit;
    if (Ord(c) >= $DC00) and (Ord(c) < $E000) then
      TinaInsert(UTF8Encode(UnicodeString(GHighHalf) + c))
    else
      TinaInsert(UTF8Encode(UnicodeString(c)));
  end;
  WRepaint;
end;

function WWndProc(hwnd: HWND; msg: UINT; wp: WPARAM; lp: LPARAM): LRESULT; stdcall;
var ps: PAINTSTRUCT; dc: HDC; x, y, dz: Integer; fdir: string; prc: PRect;
begin
  Result := 0;
  case msg of
    WM_PAINT: begin dc := BeginPaint(hwnd, ps); WPaint(dc); EndPaint(hwnd, ps); end;
    WM_ERASEBKGND: Result := 1;
    WM_SIZE: begin GW := SmallInt(lp and $FFFF); GH := SmallInt((lp shr 16) and $FFFF);
      // wp=SIZE_MINIMIZED (1) gives a 0-size client — skip the rebuild then.
      if GUseD2D and (GD2D <> nil) and (wp <> SIZE_MINIMIZED) and (GW > 0) and (GH > 0) then
        GD2D.Recreate(GW, GH);
      WRepaint; end;
    $02E0 {WM_DPICHANGED}: begin   // moved to a monitor with different scaling
      GWinScale := (wp and $FFFF) / 96;         // new DPI in the low word of wParam
      prc := PRect(lp);                         // Windows' suggested new window rect
      if prc <> nil then
        SetWindowPos(hwnd, 0, prc^.Left, prc^.Top,
          prc^.Right - prc^.Left, prc^.Bottom - prc^.Top,
          SWP_NOZORDER or SWP_NOACTIVATE);      // fires WM_SIZE -> D2D RT rebuilds at new px
      WRepaint; end;
    WM_LBUTTONDOWN: begin GMouseDown := True; SetCapture(hwnd);
      x := SmallInt(lp and $FFFF); y := SmallInt((lp shr 16) and $FFFF); TinaTouch(0, x, y); WRepaint; end;
    WM_LBUTTONUP: begin GMouseDown := False; ReleaseCapture;
      x := SmallInt(lp and $FFFF); y := SmallInt((lp shr 16) and $FFFF);
      case TinaTouch(1, x, y) of
        TINA_PICK_FOLDER:                               // a `directory` file input was tapped
          begin fdir := WinPickFolder; if fdir <> '' then TinaSetFolder(fdir); end;
        TINA_PICK_FILE:
          begin fdir := WinPickFile; if fdir <> '' then TinaSetFile(fdir); end;
      end;
      WRepaint; end;
    WM_MOUSEMOVE: begin x := SmallInt(lp and $FFFF); y := SmallInt((lp shr 16) and $FFFF);
      if GMouseDown then begin TinaTouch(2, x, y); WRepaint; end
      else begin TinaHover(x, y); if TinaTakeMoveRepaint then WRepaint; end; end;
    WM_MOUSEWHEEL: begin dz := SmallInt((wp shr 16) and $FFFF); TinaScrollBy(GW div 2, GH div 2, 0, -dz); WRepaint; end;
    WM_KEYDOWN: WinKeyDown(wp);
    WM_CHAR: WinChar(wp);
    WM_TIMER:
      begin
        if HttpPump > 0 then WRepaint;     // replies to HttpGet / HttpPost
        if FireAppTick then WRepaint;      // the program's own work
        if TinaTick <> 0 then WRepaint;
      end;
    WM_DESTROY: begin FreeBackBuffer; if GD2D <> nil then begin GD2D.Free; GD2D := nil; end; PostQuitMessage(0); end;
  else
    Result := DefWindowProcW(hwnd, msg, wp, lp);
  end;
end;

{ current headless render target (a top-down 32-bit DIB) for --snapshot/--script }
var
  GhMem: HDC; GhBits: PByte; GhW, GhH: Integer;

procedure WinRenderFrame;
begin
  GCanvas.BeginFrame(GhMem, GhBits, GhW, GhH);
  TinaFrame(GhW, GhH, 1.0);
  GdiFlush;
end;
procedure WinSaveFrame(const Path: string);
begin
  WinRenderFrame;                         // ensure the latest state is painted
  WinSaveDibPng(GhBits, GhW, GhH, Path);
end;

{ headless render (no window): a --script replay, and/or a --snapshot (+overlay),
  and/or a JSON inspection dump. }
procedure WinHeadless(const TemplateDir, Template, JsonContext: string; sw, sh: Integer;
  const snap: string; overlay: Boolean; const dumpKind, dumpOut: string; ix, iy: Single);
var dib, oldb: HGDIOBJ; bmi: BITMAPINFO; i: Integer;
begin
  GhMem := CreateCompatibleDC(0); GhW := sw; GhH := sh;
  FillChar(bmi, SizeOf(bmi), 0);
  bmi.bmiHeader.biSize := SizeOf(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth := sw; bmi.bmiHeader.biHeight := -sh;
  bmi.bmiHeader.biPlanes := 1; bmi.bmiHeader.biBitCount := 32; bmi.bmiHeader.biCompression := BI_RGB;
  GhBits := nil; dib := CreateDIBSection(0, bmi, DIB_RGB_COLORS, GhBits, 0, 0);
  oldb := SelectObject(GhMem, dib);
  SetBkMode(GhMem, TRANSPARENT); SetGraphicsMode(GhMem, GM_ADVANCED);
  if GhBits <> nil then for i := 0 to sw * sh - 1 do begin GhBits[i*4]:=255; GhBits[i*4+1]:=255; GhBits[i*4+2]:=255; GhBits[i*4+3]:=255; end;
  GCanvas := TWinCanvas.Create;
  TinaInit(GCanvas);
  LoadUI(TemplateDir, Template, JsonContext);
  if overlay then TinaSetDebugOverlay(True);
  if GScript <> '' then
    RunScript(GScript, @WinRenderFrame, @WinSaveFrame)
  else
  begin
    WinRenderFrame;
    if snap <> '' then WinSaveDibPng(GhBits, sw, sh, snap);
    EmitDump(dumpKind, dumpOut, ix, iy);
  end;
  GCanvas.Free; SelectObject(GhMem, oldb); DeleteObject(dib); DeleteDC(GhMem);
end;

{ ---- HiDPI ---------------------------------------------------------------
  A DPI-UNAWARE window is rendered by Windows at 96 DPI into a logical-size
  back-buffer and then bitmap-stretched to the monitor's scaling (e.g. 1.5x at
  150%) — that stretch is what blurs text and borders. We declare per-monitor
  awareness at startup so the client area becomes real device pixels (no OS
  stretch), then feed the scale into the engine as `density`: the HTML lays out
  at CSS px (pixel-identical to the browser) but rasterises crisp at device px.
  The APIs are resolved dynamically so the exe still loads on older Windows. }
procedure MakeProcessDpiAware;
type
  TSetCtx       = function(ctx: PtrInt): BOOL; stdcall;      // Win10 1703+
  TSetAwareness = function(value: Integer): HResult; stdcall; // Win8.1
  TSetAware     = function: BOOL; stdcall;                    // Vista+
const
  PER_MONITOR_AWARE_V2 = PtrInt(-4);     // DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2
  PROCESS_PER_MONITOR_DPI_AWARE = 2;
var u32, shc: HMODULE; pCtx: TSetCtx; pAw: TSetAwareness; pOld: TSetAware;
begin
  u32 := GetModuleHandleW('user32.dll');
  if u32 <> 0 then
  begin
    pCtx := TSetCtx(GetProcAddress(u32, 'SetProcessDpiAwarenessContext'));
    if Assigned(pCtx) and pCtx(PER_MONITOR_AWARE_V2) then Exit;
  end;
  shc := LoadLibraryW('shcore.dll');
  if shc <> 0 then
  begin
    pAw := TSetAwareness(GetProcAddress(shc, 'SetProcessDpiAwareness'));
    if Assigned(pAw) and (pAw(PROCESS_PER_MONITOR_DPI_AWARE) = S_OK) then Exit;
  end;
  if u32 <> 0 then
  begin
    pOld := TSetAware(GetProcAddress(u32, 'SetProcessDPIAware'));
    if Assigned(pOld) then pOld();
  end;
end;

{ Scale (1.0 = 96 DPI) for a window, or the primary monitor when hwnd=0 (used to
  size the window before it exists). Falls back to the DC's LOGPIXELSX — correct
  for a DPI-aware process — on Windows older than 1607. }
function DpiScaleFor(hwnd: HWND): Single;
type
  TGetDpiWin = function(h: HWND): UINT; stdcall;
  TGetDpiSys = function: UINT; stdcall;
var u32: HMODULE; pWin: TGetDpiWin; pSys: TGetDpiSys; dpi: UINT; dc: HDC;
begin
  dpi := 0;
  u32 := GetModuleHandleW('user32.dll');
  if u32 <> 0 then
  begin
    if hwnd <> 0 then
    begin
      pWin := TGetDpiWin(GetProcAddress(u32, 'GetDpiForWindow'));
      if Assigned(pWin) then dpi := pWin(hwnd);
    end;
    if dpi = 0 then
    begin
      pSys := TGetDpiSys(GetProcAddress(u32, 'GetDpiForSystem'));
      if Assigned(pSys) then dpi := pSys();
    end;
  end;
  if dpi = 0 then
  begin
    dc := GetDC(0);
    if dc <> 0 then begin dpi := GetDeviceCaps(dc, LOGPIXELSX); ReleaseDC(0, dc); end;
  end;
  if dpi = 0 then dpi := 96;
  Result := dpi / 96;
end;

procedure RunApp(const Title, TemplateDir, Template, JsonContext, IconPath: string; W, H: Integer);
var wc: WNDCLASSEXW; m: MSG; cls, cap: UnicodeString; ico, appIco: HICON;
    snap, dk, dout: string; overlay: Boolean; ix, iy: Single; initScale: Single;
begin
  GW := W; GH := H;
  ParseArgs(snap, GW, GH, overlay, dk, dout, ix, iy);
  RenderPdfAndExit(TemplateDir, Template, JsonContext, GW);   // --pdf: headless, no window
  if (snap <> '') or (dk <> '') or (GScript <> '') then
  begin WinHeadless(TemplateDir, Template, JsonContext, GW, GH, snap, overlay, dk, dout, ix, iy); Halt(0); end;
  // Windowed path only: become DPI-aware BEFORE any window/DC so Windows stops
  // stretching us. (Headless above keeps 96-DPI 1:1 — the browser-comparison
  // ground truth — so this is deliberately after the headless early-returns.)
  MakeProcessDpiAware;
  initScale := DpiScaleFor(0);   // primary-monitor scale, to size the window 1:1 in apparent px
  cls := 'Tina4AppWindow';
  { the exe's own embedded icon (MAINICON, from a {$R app.rc}), if it has one —
    used for the window title bar + taskbar so a standalone app is branded with
    no external file. IconPath (a PNG) still overrides at runtime below. }
  appIco := LoadIconW(HInstance, PWideChar(UnicodeString('MAINICON')));
  FillChar(wc, SizeOf(wc), 0);
  wc.cbSize := SizeOf(wc); wc.style := CS_HREDRAW or CS_VREDRAW;
  wc.lpfnWndProc := @WWndProc; wc.hInstance := HInstance;
  wc.hCursor := LoadCursor(0, IDC_ARROW); wc.hbrBackground := 0;
  wc.hIcon := appIco; wc.hIconSm := appIco;
  wc.lpszClassName := PWideChar(cls);
  RegisterClassExW(wc);
  cap := UnicodeString(Title);
  GHwnd := CreateWindowExW(0, PWideChar(cls), PWideChar(cap), WS_OVERLAPPEDWINDOW,
    CW_USEDEFAULT, CW_USEDEFAULT, Round(W * initScale), Round(H * initScale),
    0, 0, HInstance, nil);
  GWinScale := DpiScaleFor(GHwnd);   // the window's real scale drives layout density
  ico := 0;
  if IconPath <> '' then ico := WinLoadHIcon(IconPath);   // explicit PNG wins
  if ico = 0 then ico := appIco;                          // else the embedded icon
  if ico <> 0 then
  begin
    SendMessageW(GHwnd, WM_SETICON, ICON_BIG, LPARAM(ico));
    SendMessageW(GHwnd, WM_SETICON, ICON_SMALL, LPARAM(ico));
  end;
  // Renderer: GPU Direct2D by default (TINA4_D2D=0 forces the GDI+ fallback). If
  // the D2D target can't be created (old OS / no d2d1.dll), fall back silently.
  GUseD2D := (SysUtils.GetEnvironmentVariable('TINA4_D2D') <> '0');
  GShowFrames := (SysUtils.GetEnvironmentVariable('TINA4_FRAMES') = '1');
  GAppTitle := cap;
  if GUseD2D then
  begin
    GD2D := TD2DCanvas.Create(GHwnd);
    if GD2D.Available then TinaInit(GD2D)
    else begin GD2D.Free; GD2D := nil; GUseD2D := False; end;
  end;
  if not GUseD2D then
  begin
    GCanvas := TWinCanvas.Create;
    TinaInit(GCanvas);
  end;
  InitAppStore;
  Tina4SetPickFileHandler(@WinPickFile);
  Tina4SetPickFolderHandler(@WinPickFolder);
  Tina4InstallClipboard;
  Tina4InstallLinkOpener;
  LoadUI(TemplateDir, Template, JsonContext);
  DumpHtmlAndExitIfRequested;    // --dump-html: write HTML, exit (no window)
  SetWindowTextW(GHwnd, PWideChar(cap));
  SetTimer(GHwnd, 1, 16, nil);
  ShowWindow(GHwnd, SW_SHOW); UpdateWindow(GHwnd);
  while GetMessage(m, 0, 0, 0) do begin TranslateMessage(m); DispatchMessage(m); end;
end;
{$ENDIF}

{$IFDEF LINUX}
{ ---- Linux / X11 ---- }
const
  ExposureMask = 1 shl 15; ButtonPressMask = 1 shl 2; ButtonReleaseMask = 1 shl 3;
  PointerMotionMask = 1 shl 6; StructureNotifyMask = 1 shl 17;
  Expose_ = 12; ButtonPress_ = 4; ButtonRelease_ = 5; MotionNotify_ = 6;
  ConfigureNotify_ = 22; ClientMessage_ = 33;
  KeyPressMask = 1; KeyPress_ = 2; OFF_STATE = 80; OFF_BUTTON = 84;
  OFF_X = 64; OFF_Y = 68; OFF_CFG_W = 56; OFF_CFG_H = 60; OFF_EXPOSE_COUNT = 56; OFF_CM_DATA0 = 56;

function XOpenDisplay(name: PChar): PXDisplay; cdecl; external 'X11';
function XCloseDisplay(d: PXDisplay): cint; cdecl; external 'X11';
function XDefaultScreen(d: PXDisplay): cint; cdecl; external 'X11';
function XRootWindow(d: PXDisplay; s: cint): TXID; cdecl; external 'X11';
function XDefaultDepth(d: PXDisplay; s: cint): cint; cdecl; external 'X11';
function XWhitePixel(d: PXDisplay; s: cint): culong; cdecl; external 'X11';
function XBlackPixel(d: PXDisplay; s: cint): culong; cdecl; external 'X11';
function XCreateSimpleWindow(d: PXDisplay; parent: TXID; x, y: cint; w, h, bw: cuint; border, bg: culong): TXID; cdecl; external 'X11';
function XStoreName(d: PXDisplay; w: TXID; name: PChar): cint; cdecl; external 'X11';
function XSelectInput(d: PXDisplay; w: TXID; mask: clong): cint; cdecl; external 'X11';
function XMapWindow(d: PXDisplay; w: TXID): cint; cdecl; external 'X11';
function XCreatePixmap(d: PXDisplay; drw: TXID; w, h, depth: cuint): TXID; cdecl; external 'X11';
function XFreePixmap(d: PXDisplay; p: TXID): cint; cdecl; external 'X11';
function XCreateGC(d: PXDisplay; drw: TXID; mask: culong; values: Pointer): TGC; cdecl; external 'X11';
function XCopyArea(d: PXDisplay; src, dst: TXID; gc: TGC; sx, sy: cint; w, h: cuint; dx, dy: cint): cint; cdecl; external 'X11';
function XFlush(d: PXDisplay): cint; cdecl; external 'X11';
function XPending(d: PXDisplay): cint; cdecl; external 'X11';
function XConnectionNumber(d: PXDisplay): cint; cdecl; external 'X11';
function XLookupString(ev: Pointer; buf: PChar; len: cint; keysym: Pointer; compose: Pointer): cint; cdecl; external 'X11';
function XNextEvent(d: PXDisplay; ev: Pointer): cint; cdecl; external 'X11';
function XInternAtom(d: PXDisplay; name: PChar; only_if: cint): TXID; cdecl; external 'X11';
function XSetWMProtocols(d: PXDisplay; w: TXID; protocols: Pointer; count: cint): cint; cdecl; external 'X11';

function LI32(const ev; off: Integer): cint; begin Result := PInt32(PByte(@ev) + off)^; end;

{ What a helper program prints, '' when it isn't there or was cancelled. }
function OutputOf(const Command: string; OneLine: Boolean): string;
var f: Text; s: string;
begin
  Result := '';
  if POpen(f, Command + ' 2>/dev/null', 'R') <> 0 then Exit;
  while not Eof(f) do
  begin
    ReadLn(f, s);
    if Result <> '' then Result := Result + #10;
    Result := Result + s;
    if OneLine then Break;
  end;
  PClose(f);
end;

{ Native Linux pickers via zenity (the de-facto GTK dialog helper). }
function LinuxPickFolder: string;
begin Result := Trim(OutputOf('zenity --file-selection --directory', True)); end;
function LinuxPickFile: string;
begin Result := Trim(OutputOf('zenity --file-selection', True)); end;

{ The clipboard belongs to whichever window filled it. When that is ours, we hand
  the text to every program that asks for it, for as long as we run; no helper is
  needed. Read another window's through one. }
type
  TXSelectionRequest = record
    kind: cint; serial: culong; sent: cint; dpy: PXDisplay;
    owner, requestor, selection, target, prop: TXID; time: culong;
  end;
  TXSelectionNotify = record
    kind: cint; serial: culong; sent: cint; dpy: PXDisplay;
    requestor, selection, target, prop: TXID; time: culong;
    rest: array[0..15] of culong;               // an XEvent is 24 longs
  end;
const
  SelectionClear_ = 29; SelectionRequest_ = 30; SelectionNotify_ = 31;
function XSetSelectionOwner(d: PXDisplay; sel, owner: TXID; time: culong): cint; cdecl; external 'X11';
function XChangeProperty(d: PXDisplay; w, prop, kind: TXID; format, mode: cint; data: Pointer; n: cint): cint; cdecl; external 'X11';
function XSendEvent(d: PXDisplay; w: TXID; propagate: cint; mask: clong; ev: Pointer): cint; cdecl; external 'X11';
function XMaxRequestSize(d: PXDisplay): clong; cdecl; external 'X11';
function XExtendedMaxRequestSize(d: PXDisplay): clong; cdecl; external 'X11';

var
  GClipText: string = ''; GClipDpy: PXDisplay = nil; GClipWin: TXID = 0;

procedure LinuxSetClipboard(const Text: string);
begin
  if (Text = '') or (GClipDpy = nil) then Exit;
  GClipText := Text;
  XSetSelectionOwner(GClipDpy, XInternAtom(GClipDpy, 'CLIPBOARD', 0), GClipWin, 0);
  XFlush(GClipDpy);
end;

procedure LinuxGiveClipboard(const R: TXSelectionRequest);
var a: TXSelectionNotify; utf8, targets, atom: TXID; list: array[0..2] of TXID; room: clong;
begin
  FillChar(a, SizeOf(a), 0);
  a.kind := SelectionNotify_; a.dpy := R.dpy; a.requestor := R.requestor; a.selection := R.selection; a.target := R.target; a.time := R.time;
  utf8 := XInternAtom(R.dpy, 'UTF8_STRING', 0); targets := XInternAtom(R.dpy, 'TARGETS', 0); atom := 4;   // XA_ATOM
  a.prop := R.prop; if a.prop = 0 then a.prop := R.target;       // how older programs ask
  list[0] := targets; list[1] := utf8; list[2] := XInternAtom(R.dpy, 'text/plain;charset=utf-8', 0);
  room := XExtendedMaxRequestSize(R.dpy); if room = 0 then room := XMaxRequestSize(R.dpy);                 // in 4-byte units
  if (GClipText <> '') and (R.target = targets) then XChangeProperty(R.dpy, R.requestor, a.prop, atom, 32, 0, @list[0], 3)
  else if (GClipText <> '') and ((R.target = utf8) or (R.target = list[2])) and (Length(GClipText) < (room - 16) * 4) then
    XChangeProperty(R.dpy, R.requestor, a.prop, R.target, 8, 0, @GClipText[1], Length(GClipText))
  else a.prop := 0;                                               // "I haven't got that"
  XSendEvent(R.dpy, R.requestor, 0, 0, @a);
  XFlush(R.dpy);
end;

function LinuxClipboardText: string;
begin
  if GClipText <> '' then Exit(GClipText);                        // our own: asking a helper would wait for ourselves
  Result := OutputOf('wl-paste -n', False);
  if Result = '' then Result := OutputOf('xclip -o -selection clipboard', False);
  if Result = '' then Result := OutputOf('xsel -ob', False);
end;

procedure LinuxKey(ev: Pointer);
var sym: culong; buf: array[0..15] of Char; state: Integer; u: UnicodeString; cp: LongWord;
begin
  sym := 0;
  XLookupString(ev, @buf[0], SizeOf(buf), @sym, nil);
  state := LI32(ev^, OFF_STATE);
  case sym of
    $FF08: TinaKey(8);
    $FF0D, $FF8D: if (state and 1) <> 0 then TinaKey(13) else TinaKey(10);
    $FF50, $FF95: TinaCaret(tcmHome);
    $FF51, $FF96: TinaCaret(tcmLeft);
    $FF52, $FF97: TinaCaret(tcmUp);
    $FF53, $FF98: TinaCaret(tcmRight);
    $FF54, $FF99: TinaCaret(tcmDown);
    $FF57, $FF9C: TinaCaret(tcmEnd);
    $FFFF, $FF9F: TinaKey(127);
  else
    if (state and 4) <> 0 then                           // Ctrl
    begin
      if (sym = Ord('v')) or (sym = Ord('V')) then TinaInsert(LinuxClipboardText);
      Exit;
    end;
    if (sym >= $FFAA) and (sym <= $FFB9) then sym := sym - $FF80;   // the number pad
    // a key's number is its Latin-1 letter, or $01000000 + its Unicode one
    if ((sym >= $20) and (sym < $7F)) or ((sym >= $A0) and (sym <= $FF)) then cp := sym
    else if (sym >= $01000100) and (sym <= $0110FFFF) then cp := sym - $01000000
    else if sym = $20AC then cp := sym                   // the euro has a number of its own
    else Exit;
    if cp < $10000 then u := WideChar(cp)
    else begin u := WideChar($D800 + (cp - $10000) shr 10); u := u + WideChar($DC00 + (cp - $10000) and $3FF); end;
    TinaInsert(UTF8Encode(u));
  end;
end;

{ current headless render target (a Pixmap) for --snapshot/--script }
var
  GLdpy: PXDisplay; GLpixmap: TXID; GLcanvas: TX11Canvas; GLw, GLh: cint;

procedure LinRenderFrame;
begin
  GLcanvas.BeginFrame(GLpixmap, GLw, GLh);
  TinaFrame(GLw, GLh, 1.0);
  XFlush(GLdpy);
end;
procedure LinSaveFrame(const Path: string);
begin
  LinRenderFrame;
  LinSaveBmp(GLdpy, GLpixmap, GLw, GLh, Path);
end;

procedure RunApp(const Title, TemplateDir, Template, JsonContext, IconPath: string; W, H: Integer);
var
  dpy: PXDisplay; scr: cint; win, pixmap: TXID; gc: TGC; canvas: TX11Canvas;
  GWv, GHv, pmW, pmH: cint; mouseDown: Boolean; wmDelete: TXID; ev: array[0..191] of Byte; etype: Integer; fdir: string;
  fds: TFDSet; tv: TTimeVal; xfd: cint;
  snap, dk, dout: string; aw, ah: Integer; overlay: Boolean; ix, iy: Single;

  procedure EnsurePixmap;
  begin
    if (pixmap = 0) or (pmW <> GWv) or (pmH <> GHv) then
    begin
      if pixmap <> 0 then XFreePixmap(dpy, pixmap);
      pixmap := XCreatePixmap(dpy, XRootWindow(dpy, scr), GWv, GHv, XDefaultDepth(dpy, scr));
      pmW := GWv; pmH := GHv;
    end;
  end;
  procedure Render;
  begin
    EnsurePixmap; canvas.BeginFrame(pixmap, GWv, GHv); TinaFrame(GWv, GHv, 1.0);
    XCopyArea(dpy, pixmap, win, gc, 0, 0, GWv, GHv, 0, 0); XFlush(dpy);
  end;
begin
  GWv := W; GHv := H; pixmap := 0; pmW := 0; pmH := 0; mouseDown := False;
  dpy := XOpenDisplay(nil);
  if dpy = nil then begin SayError('cannot open X display (set DISPLAY)'); Halt(1); end;
  scr := XDefaultScreen(dpy);
  gc := XCreateGC(dpy, XRootWindow(dpy, scr), 0, nil);
  aw := GWv; ah := GHv; ParseArgs(snap, aw, ah, overlay, dk, dout, ix, iy); GWv := aw; GHv := ah;
  RenderPdfAndExit(TemplateDir, Template, JsonContext, GWv);   // --pdf: headless, no window
  if (snap <> '') or (dk <> '') or (GScript <> '') then
  begin
    GLdpy := dpy; GLw := GWv; GLh := GHv;
    GLpixmap := XCreatePixmap(dpy, XRootWindow(dpy, scr), GWv, GHv, XDefaultDepth(dpy, scr));
    GLcanvas := TX11Canvas.Create(dpy, scr, gc);
    TinaInit(GLcanvas);
    LoadUI(TemplateDir, Template, JsonContext);
    if overlay then TinaSetDebugOverlay(True);
    if GScript <> '' then
      RunScript(GScript, @LinRenderFrame, @LinSaveFrame)
    else
    begin
      LinRenderFrame;
      if snap <> '' then LinSaveBmp(dpy, GLpixmap, GWv, GHv, snap);
      EmitDump(dk, dout, ix, iy);
    end;
    XCloseDisplay(dpy);
    Halt(0);
  end;
  win := XCreateSimpleWindow(dpy, XRootWindow(dpy, scr), 0, 0, GWv, GHv, 0,
    XBlackPixel(dpy, scr), XWhitePixel(dpy, scr));
  XStoreName(dpy, win, PChar(Title));
  XSelectInput(dpy, win, ExposureMask or ButtonPressMask or ButtonReleaseMask or
    PointerMotionMask or StructureNotifyMask or KeyPressMask);
  wmDelete := XInternAtom(dpy, 'WM_DELETE_WINDOW', 0);
  XSetWMProtocols(dpy, win, @wmDelete, 1);
  XMapWindow(dpy, win);
  canvas := TX11Canvas.Create(dpy, scr, gc);
  TinaInit(canvas);
  InitAppStore;
  LoadUI(TemplateDir, Template, JsonContext);
  DumpHtmlAndExitIfRequested;    // --dump-html: write HTML, exit (no window)
  Tina4SetPickFileHandler(@LinuxPickFile);
  Tina4SetPickFolderHandler(@LinuxPickFolder);
  GClipDpy := dpy; GClipWin := win;
  Tina4SetClipboardHandler(@LinuxSetClipboard);
  Tina4InstallLinkOpener;
  xfd := XConnectionNumber(dpy);
  while True do
  begin
    { No event waiting: sleep on the display's socket for one frame at most, then
      let timers, replies and the program itself have their turn. }
    if XPending(dpy) = 0 then
    begin
      fpFD_ZERO(fds); fpFD_SET(xfd, fds);
      tv.tv_sec := 0; tv.tv_usec := 16000;
      if fpSelect(xfd + 1, @fds, nil, nil, @tv) <= 0 then
      begin
        overlay := HttpPump > 0;
        if FireAppTick then overlay := True;
        if TinaTick <> 0 then overlay := True;
        if overlay then Render;
        Continue;
      end;
    end;
    XNextEvent(dpy, @ev); etype := LI32(ev, 0);
    case etype of
      Expose_: if LI32(ev, OFF_EXPOSE_COUNT) = 0 then Render;
      ConfigureNotify_: if (LI32(ev, OFF_CFG_W) > 0) and (LI32(ev, OFF_CFG_H) > 0) then
        begin GWv := LI32(ev, OFF_CFG_W); GHv := LI32(ev, OFF_CFG_H); end;
      ButtonPress_:
        case LI32(ev, OFF_BUTTON) of
          1: begin mouseDown := True; TinaTouch(0, LI32(ev, OFF_X), LI32(ev, OFF_Y)); Render; end;
          4: begin TinaScrollBy(LI32(ev, OFF_X), LI32(ev, OFF_Y), 0, 60); Render; end;     // the wheel is buttons 4 and 5
          5: begin TinaScrollBy(LI32(ev, OFF_X), LI32(ev, OFF_Y), 0, -60); Render; end;
        end;
      ButtonRelease_: if LI32(ev, OFF_BUTTON) = 1 then begin mouseDown := False;
        case TinaTouch(1, LI32(ev, OFF_X), LI32(ev, OFF_Y)) of
          TINA_PICK_FOLDER: begin fdir := LinuxPickFolder; if fdir <> '' then TinaSetFolder(fdir); end;
          TINA_PICK_FILE:   begin fdir := LinuxPickFile; if fdir <> '' then TinaSetFile(fdir); end;
        end;
        Render; end;
      KeyPress_: begin LinuxKey(@ev); Render; end;
      MotionNotify_: if mouseDown then begin TinaTouch(2, LI32(ev, OFF_X), LI32(ev, OFF_Y)); Render; end
        else begin TinaHover(LI32(ev, OFF_X), LI32(ev, OFF_Y)); if TinaTakeMoveRepaint then Render; end;
      SelectionRequest_: LinuxGiveClipboard(TXSelectionRequest(Pointer(@ev)^));
      SelectionClear_: GClipText := '';                           // another program has copied something
      ClientMessage_: if TXID(PPtrUInt(PByte(@ev) + OFF_CM_DATA0)^) = wmDelete then Break;
    end;
  end;
  XCloseDisplay(dpy);
end;
{$ENDIF}

{$IFDEF DARWIN}
{ ---- macOS / Cocoa ---- wires TCocoaShell into the shared Tina4Interact engine.
  The shell's On* events are method pointers (procedure ... of object), so the
  handlers live on a small driver object rather than being standalone procedures
  (the same pattern the htmlviewer example uses). }
type
  TAppDriver = class
    Shell: TCocoaShell;
    LastPaintMs: Integer;   // wall time the last frame took
    LastRepaint: QWord;     // when we last posted an animation repaint
    LastCaretMs: QWord;     // when the caret blink phase last flipped
    procedure Paint(Canvas: TTina4Canvas; W, H: Single);
    procedure Down(X, Y: Single);
    procedure Up(X, Y: Single);
    procedure Move(X, Y: Single);
    procedure Drag(X, Y: Single);
    procedure Scroll(X, Y, DX, DY: Single);
    procedure Key(const Chars: string; KeyCode: Integer);
    procedure Tick;
  end;

var
  GShell: TCocoaShell;
  GDriver: TAppDriver;
  GMacW: Integer = 1024; GMacH: Integer = 768;   // headless dims for --script

{ Cocoa renders through the shell; a --script step builds/refreshes layout via a
  frame and each `snap` captures it. }
procedure MacFrame; begin TinaFrame(GMacW, GMacH, 1.0); end;
procedure MacRenderFrame; begin Tina4Pooled(@MacFrame); end;
procedure MacSaveFrame(const Path: string); begin GShell.Snapshot(Path); end;
function MacPickFile: string; begin Result := GShell.PickFile; end;
function MacPickFolder: string; begin Result := GShell.PickFolder; end;
function MacCameraFrame(const ElementId: string): TBytes; begin Result := GShell.GrabCameraFrame(ElementId); end;

procedure TAppDriver.Paint(Canvas: TTina4Canvas; W, H: Single);
var t0: QWord;
begin
  t0 := GetTickCount64;
  TinaFrame(Round(W), Round(H), 1.0);
  LastPaintMs := Integer(GetTickCount64 - t0);   // drives adaptive anim pacing in Tick
end;
procedure TAppDriver.Down(X, Y: Single); begin TinaTouch(0, X, Y); Shell.Invalidate; end;
procedure TAppDriver.Up(X, Y: Single);
var dir: string;
begin
  case TinaTouch(1, X, Y) of
    TINA_PICK_FOLDER:              // a `directory` file input was tapped
      begin dir := Shell.PickFolder; if dir <> '' then TinaSetFolder(dir); end;
    TINA_PICK_FILE:
      begin dir := Shell.PickFile; if dir <> '' then TinaSetFile(dir); end;
  end;
  Shell.Invalidate;
end;
procedure TAppDriver.Move(X, Y: Single); begin TinaHover(X, Y); if TinaTakeMoveRepaint then Shell.Invalidate; end;
procedure TAppDriver.Drag(X, Y: Single); begin TinaTouch(2, X, Y); Shell.Invalidate; end;
procedure TAppDriver.Scroll(X, Y, DX, DY: Single); begin TinaScrollBy(X, Y, DX, DY); Shell.Invalidate; end;
{ Keyboard: the shell delivers either a printable string (KeyCode = TK_NONE) or a
  special key. Route it into the focused control the way WM_CHAR does on Windows. }
procedure TAppDriver.Key(const Chars: string; KeyCode: Integer);
begin
  case KeyCode of
    TK_RETURN:    TinaKey(10);
    TK_BACKSPACE: TinaKey(8);
    TK_DELETE:    TinaKey(127);
    TK_TAB:       TinaFocusNext;
    TK_ESCAPE:    TinaBlurInput;
    TK_LEFT:      TinaCaret(tcmLeft);
    TK_RIGHT:     TinaCaret(tcmRight);
    TK_UP:        TinaCaret(tcmUp);
    TK_DOWN:      TinaCaret(tcmDown);
    TK_HOME:      TinaCaret(tcmHome);
    TK_END:       TinaCaret(tcmEnd);
  else
    TinaInsert(Chars);
  end;
  if Shell <> nil then Shell.Invalidate;
end;
procedure TAppDriver.Tick;
var nowMs: QWord; thresh: Integer;
begin
{$IFDEF DARWIN}
  if Tina4LocationMacOSPump then Shell.Invalidate;
{$ENDIF}
  // a store answered (StoreKit runs off any input event): show the result
  if Tina4PurchaseTakeRepaint and (Shell <> nil) then Shell.Invalidate;
  if (HttpPump > 0) and (Shell <> nil) then Shell.Invalidate;   // replies to HttpGet / HttpPost
  if FireAppTick and (Shell <> nil) then Shell.Invalidate;      // the program's own work
  // Blink the text caret ~every 530ms while a field is focused.
  nowMs := GetTickCount64;
  if nowMs - LastCaretMs >= 530 then
  begin
    LastCaretMs := nowMs;
    if TinaBlinkCaret = 1 then Shell.Invalidate;
  end;
  // TinaTick advances the animation clock by real elapsed time and drives momentum.
  // Pace actual repaints adaptively to avoid overloading the CPU.
  if TinaTick <> 0 then
  begin
    nowMs := GetTickCount64;
    thresh := Round(LastPaintMs * 2.5);
    if thresh < 16 then thresh := 16;
    if nowMs - LastRepaint >= QWord(thresh) then
    begin
      LastRepaint := nowMs;
      Shell.Invalidate;
    end;
  end;
end;

procedure RunApp(const Title, TemplateDir, Template, JsonContext, IconPath: string; W, H: Integer);
var snap, dk, dout: string; aw, ah: Integer; overlay: Boolean; ix, iy: Single;
    TemplateDirIn, res: string;
begin
  { Launched from a .app (Finder starts it with cwd "/"): the page and its
    assets are in Contents/Resources. Move there so relative paths resolve. }
  TemplateDirIn := TemplateDir;
  if Tina4ResolveBundle(ParamStr(0), GetCurrentDir, TemplateDirIn, Template, res) then
    SetCurrentDir(res);
  aw := W; ah := H; ParseArgs(snap, aw, ah, overlay, dk, dout, ix, iy);
  GMacW := aw; GMacH := ah;
  RenderPdfAndExit(TemplateDirIn, Template, JsonContext, aw);   // --pdf: headless, no window
  GShell := TCocoaShell.Create;
  GDriver := TAppDriver.Create;
  GDriver.Shell := GShell;
  if (snap <> '') or (dk <> '') or (GScript <> '') then GShell.Headless := True;
  TinaInit(GShell.GetMeasuringCanvas);
  if not GShell.Headless then InitAppStore;   // headless runs never touch the user's saved data
  // headless purchases stay in memory (no store file, no ledger) so scripts
  // can buy and restore without leaving anything behind
  if GShell.Headless and not Tina4HasPurchaseAdapter then InstallLocalPurchases;
  LoadUI(TemplateDirIn, Template, JsonContext);
  DumpHtmlAndExitIfRequested;    // --dump-html: write HTML, exit (no window)
  if overlay then TinaSetDebugOverlay(True);
  GShell.OnPaint := @GDriver.Paint;
  GShell.OnMouseDown := @GDriver.Down;
  GShell.OnMouseUp := @GDriver.Up;
  GShell.OnMouseMove := @GDriver.Move;
  GShell.OnMouseDrag := @GDriver.Drag;
  GShell.OnScroll := @GDriver.Scroll;
  GShell.OnKeyDown := @GDriver.Key;        // keyboard input into focused controls
  GShell.OnTick := @GDriver.Tick;
  GShell.Initialize(aw, ah, Title);
  if not GShell.Headless then
  begin
    GShell.InstallMenu(Title);
    Tina4SetPickFileHandler(@MacPickFile);
    Tina4SetPickFolderHandler(@MacPickFolder);
    Tina4SetCameraFrameHandler(@MacCameraFrame);
    Tina4InstallClipboard;
    Tina4InstallLinkOpener;
  end;
  if IconPath <> '' then GShell.SetAppIcon(IconPath);   // Dock / app-switcher icon
  if (snap <> '') or (dk <> '') or (GScript <> '') then
  begin
    if GScript <> '' then RunScript(GScript, @MacRenderFrame, @MacSaveFrame)
    else begin if snap <> '' then GShell.Snapshot(snap) else TinaFrame(aw, ah, 1.0); EmitDump(dk, dout, ix, iy); end;
    Halt(0);
  end;
  GShell.StartTicker(16);
  GShell.Run;
end;
{$ENDIF}

end.

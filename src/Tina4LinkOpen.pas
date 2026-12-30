unit Tina4LinkOpen;

{ Cross-platform <a href> opener for the Tina4 native renderer.

  A click on an anchor the core can't handle itself (a link with no onclick /
  control) fires Tina4InvokeLink; wire this unit's handler with
  Tina4InstallLinkOpener and the URL is handed to the operating system, which
  routes it by scheme:

    <a href="tel:+27115551234">Call us</a>       → the phone dialer
    <a href="mailto:hi@tina4.com?subject=Hi">…</a> → the mail composer
    <a href="sms:+27115551234">Text us</a>        → the SMS app
    <a href="https://tina4.com">Visit</a>          → the default browser
    <a href="geo:-33.9,18.4">Map</a> / maps:…       → the maps app

  Shell-side utility — the per-OS conditionals live HERE, never in the core
  (Tina4HTMLDom / Tina4HTMLLayout stay OS-free and only call the abstract
  Tina4InvokeLink hook). Target ("_blank" etc.) is accepted for parity and
  ignored; the OS decides the surface. }

{$mode delphi}{$H+}

interface

uses
  Tina4RenderBackend;

{ Open a URL through the OS by its scheme (tel:/mailto:/sms:/http(s):/geo:/…). }
procedure Tina4OpenUrl(const Url: string);

{ The ready-made link handler and its one-line installer (call once at startup,
  after the shell is up): registers Tina4OpenUrl as the core's link hook. }
procedure Tina4DefaultLinkHandler(const Href, Target: string);
procedure Tina4InstallLinkOpener;

{ Put text on the OS clipboard: Windows' own call, pbcopy on a Mac, and wl-copy,
  xclip or xsel elsewhere (the X11 shell in Tina4App needs none of them). Shell-side, same as Tina4OpenUrl. Tina4InstallClipboard registers it as
  the core's clipboard hook so TinaCopySelection (Cmd/Ctrl+C) copies. }
procedure Tina4SetClipboardText(const Text: string);
procedure Tina4InstallClipboard;

implementation

uses
  SysUtils, Classes
  {$IFDEF WINDOWS}, Windows, ShellApi{$ELSE}, Unix{$ENDIF};

procedure Tina4OpenUrl(const Url: string);
var u: string;
begin
  u := Trim(Url);
  if u = '' then Exit;
  {$IFDEF WINDOWS}
  ShellExecuteW(0, 'open', PWideChar(UTF8Decode(u)), nil, nil, 5 { SW_SHOW });
  {$ELSE}{$IFDEF DARWIN}
  fpSystem('open ' + QuotedStr(u));                       // routes every scheme
  {$ELSE}
  fpSystem('xdg-open ' + QuotedStr(u) + ' >/dev/null 2>&1 &');
  {$ENDIF}{$ENDIF}
end;

procedure Tina4DefaultLinkHandler(const Href, Target: string);
begin
  Tina4OpenUrl(Href);
end;

procedure Tina4InstallLinkOpener;
begin
  Tina4SetLinkHandler(@Tina4DefaultLinkHandler);
end;

{$IFDEF WINDOWS}
procedure Tina4SetClipboardText(const Text: string);
var u: UnicodeString; h: HGLOBAL; p: Pointer; tries: Integer; owner, ours: HWND;
begin
  if Text = '' then Exit;
  u := UTF8Decode(AdjustLineBreaks(Text, tlbsCRLF));
  // emptied for no window, the clipboard belongs to no one and Windows may refuse what is put in it
  ours := 0; owner := GetActiveWindow;
  if owner = 0 then begin ours := CreateWindowExW(0, 'STATIC', nil, 0, 0, 0, 0, 0, HWND(-3) { HWND_MESSAGE }, 0, HInstance, nil); owner := ours; end;
  tries := 0;
  while not OpenClipboard(owner) do            // another program may hold it for a moment
  begin
    Inc(tries); if tries = 10 then begin if ours <> 0 then DestroyWindow(ours); Exit; end;
    Sleep(10);
  end;
  try
    EmptyClipboard;
    h := GlobalAlloc(GMEM_MOVEABLE, (Length(u) + 1) * SizeOf(WideChar));
    if h = 0 then Exit;
    p := GlobalLock(h);
    if p <> nil then begin Move(PWideChar(u)^, p^, (Length(u) + 1) * SizeOf(WideChar)); GlobalUnlock(h); end;
    if (p = nil) or (SetClipboardData(CF_UNICODETEXT, h) = 0) then GlobalFree(h);     // once it is set, it is Windows'
  finally
    CloseClipboard;
    if ours <> 0 then DestroyWindow(ours);
  end;
end;
{$ELSE}
procedure Tina4SetClipboardText(const Text: string);
{$IFDEF DARWIN}var f: file;{$ELSE}var n: string; fs: TFileStream;{$ENDIF}
begin
  if Text = '' then Exit;
  {$IFDEF DARWIN}
  // a program started from the Dock has no locale, and pbcopy then takes UTF-8 for Mac Roman
  if POpen(f, 'LC_CTYPE=UTF-8 pbcopy', 'W') <> 0 then Exit;
  BlockWrite(f, Text[1], Length(Text));
  PClose(f);
  {$ELSE}
  // the X11 shell keeps the text itself (Tina4App); this is for a program without one
  n := GetTempFileName;
  try
    fs := TFileStream.Create(n, fmCreate or $180);       // $180: only this person can read it
    try fs.WriteBuffer(Text[1], Length(Text)); finally fs.Free; end;
    fpSystem('(wl-copy < ' + QuotedStr(n) + ' || xclip -selection clipboard < ' + QuotedStr(n) +
             ' || xsel --clipboard --input < ' + QuotedStr(n) + ') >/dev/null 2>&1');
  except
  end;
  SysUtils.DeleteFile(n);
  {$ENDIF}
end;
{$ENDIF}

procedure Tina4InstallClipboard;
begin
  Tina4SetClipboardHandler(@Tina4SetClipboardText);
end;

end.

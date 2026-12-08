program test_media;

{ @media support: min-width/max-width breakpoints, orientation and
  min-height/max-height (viewport height), and prefers-color-scheme dark
  (incl. :root custom-property overrides — the dark-theme color-vars path).
  Verified at the computed-style level against a live media context. }

{$mode delphi}{$H+}

uses SysUtils, Tina4RenderBackend, Tina4HTMLDom, Tina4HTMLLayout;

var Passed, Failed: Integer;

procedure Check(Cond: Boolean; const Name: string);
begin if Cond then Inc(Passed) else begin Inc(Failed); Writeln('  FAIL: ', Name); end; end;

function ById(N: THTMLTag; const Id: string): THTMLTag;
var c: THTMLTag;
begin
  Result := nil; if N = nil then Exit;
  if N.GetAttribute('id') = Id then Exit(N);
  for c in N.Children do begin Result := ById(c, Id); if Result <> nil then Exit; end;
end;

const HTML =
  '<style>' +
  ':root{--c:#2b41e6}' +
  '.x{color:var(--c);background:#111111}' +
  '@media (prefers-color-scheme: dark){:root{--c:#ff0000}}' +
  '@media (min-width: 768px){.x{background:#00ff00}}' +
  '@media (max-width: 400px){.x{background:#0000ff}}' +
  '.o{background:#111111}' +
  '@media (orientation: landscape){.o{background:#ff0000}}' +
  '@media (orientation: portrait){.o{color:#00ff00}}' +
  '@media (orientation: landscape) and (min-width: 900px){.o{color:#0000ff}}' +
  '.h{background:#111111}' +
  '@media (min-height: 700px){.h{background:#ff00ff}}' +
  '@media (max-height: 500px){.h{background:#00ffff}}' +
  '</style><span class="x" id="s">hi</span><span class="o" id="o">o</span><span class="h" id="h">h</span>';

var
  P: THTMLParser; S: TCSSStyleSheet; el, eo, eh: THTMLTag; base, st: TComputedStyle; i: Integer;

function BgAt(W: Single; dark: Boolean): TTina4Color;
begin S.SetMediaContext(W, dark); st := TComputedStyle.ForTag(el, base, S); Result := st.BackgroundColor; end;
function ColorAt(W: Single; dark: Boolean): TTina4Color;
begin S.SetMediaContext(W, dark); st := TComputedStyle.ForTag(el, base, S); Result := st.Color; end;

function OAt(W, H: Single): TComputedStyle;
begin S.SetMediaContext(W, H, False); Result := TComputedStyle.ForTag(eo, base, S); end;
function HBg(W, H: Single): TTina4Color;
begin S.SetMediaContext(W, H, False); Result := TComputedStyle.ForTag(eh, base, S).BackgroundColor; end;

begin
  Passed := 0; Failed := 0;
  P := THTMLParser.Create; S := TCSSStyleSheet.Create;
  P.Parse(HTML);
  for i := 0 to P.StyleBlocks.Count - 1 do S.AddCSS(P.StyleBlocks[i]);
  el := ById(P.Root, 's'); eo := ById(P.Root, 'o'); eh := ById(P.Root, 'h'); base := TComputedStyle.ForTag(nil, Default(TComputedStyle), S);

  Check(S.HasMediaRules, 'sheet reports @media rules');
  Check(ColorAt(700, False) = $FF2B41E6, 'light: color var = blue');
  Check(ColorAt(700, True)  = $FFFF0000, 'dark: :root var override = red (color-vars fix)');
  Check(BgAt(500, False) = $FF111111, 'mid width: base background (no breakpoint)');
  Check(BgAt(1000, False) = $FF00FF00, 'min-width:768 applies at 1000');
  Check(BgAt(700, False) = $FF111111, 'min-width:768 does NOT apply at 700');
  Check(BgAt(360, False) = $FF0000FF, 'max-width:400 applies at 360');

  // orientation: landscape when the viewport is wider than tall
  Check(OAt(1180, 820).BackgroundColor = $FFFF0000, 'orientation:landscape applies at 1180x820');
  Check(OAt(820, 1180).BackgroundColor = $FF111111, 'orientation:landscape does NOT apply at 820x1180');
  Check(OAt(820, 1180).Color = $FF00FF00, 'orientation:portrait applies at 820x1180');
  Check(OAt(1180, 820).Color = $FF0000FF, 'landscape and min-width:900 applies at 1180x820');
  Check(OAt(844, 390).Color <> $FF0000FF, 'landscape and min-width:900 does NOT apply on a phone 844x390');
  Check(OAt(402, 874).BackgroundColor = $FF111111, 'phone portrait is not landscape');
  // min-height / max-height
  Check(HBg(820, 1180) = $FFFF00FF, 'min-height:700 applies at height 1180');
  Check(HBg(1180, 820) = $FFFF00FF, 'min-height:700 applies at height 820');
  Check(HBg(844, 390) = $FF00FFFF, 'max-height:500 applies at height 390');
  Check(HBg(844, 600) <> $FF00FFFF, 'max-height:500 does NOT apply at height 600');
  Check(HBg(844, 600) <> $FFFF00FF, 'min-height:700 does NOT apply at height 600');

  // without a height the old 2-argument context stays permissive (no regressions)
  S.SetMediaContext(1180, False);
  Check(TComputedStyle.ForTag(eo, base, S).BackgroundColor = $FFFF0000, 'no height known: orientation stays permissive');

  Writeln; Writeln(Passed, ' assertions passed, ', Failed, ' failed.');
  if Failed = 0 then begin Writeln('ALL TESTS PASS'); Halt(0); end else Halt(1);
end.

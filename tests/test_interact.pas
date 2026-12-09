program test_interact;
{ REAL interaction test — drives the actual tap -> mutate -> rebuild path through
  Tina4Interact (the same unit the Win/Linux hosts use), not a smoke test.

  Every click routes through TinaTouch, and TinaFrame relayouts by calling
  GEngine.Build on the LIVE (mutated) DOM — which re-runs InjectPseudo. The page
  deliberately carries ::before/::after content, so each of the ~12 clicks below
  strips-and-reinjects the pseudo nodes: this is the exact path that used to
  raise EArgumentOutOfRangeException (the InjectPseudo double-delete) and that a
  snapshot/leakcheck run never touched because neither drives interaction.

  Assertions read LIVE DOM state back via TinaHasAttr/TinaAttr — TinaCurrentHtml
  returns the original source, not the mutated tree, so it cannot prove a toggle.
  Each assertion would flip to FAIL if the behaviour regressed:
    - checkbox toggles on/off across rebuilds
    - a radio group stays mutually exclusive
    - a <select> commits the tapped option's value through the overlay path
  Control centres come from TinaBoxTree (real laid-out geometry), so the test
  does not hard-code pixel positions for the direct controls. }
{$mode delphi}{$H+}

uses SysUtils, fpjson, jsonparser,
     Tina4RenderBackend, Tina4RasterCanvas, Tina4Interact;

const
  VW = 320; VH = 420;         // viewport, physical px (density 1 -> CSS px == physical)
  OPT_ROW_H = 44;             // Tina4Interact GOptRowH: <select> overlay row height
  { The dropdown panel sits at selectBox.y + selectBox.h + 6, with a 6px inner
    pad before the first row. Row i spans [top + i*ROW_H, +ROW_H). These mirror
    RenderSelectOverlay; if that geometry changes, the select assertion fails
    loudly (correctly) and this is the one place to update. }
  PANEL_GAP = 6;
  PANEL_PAD = 6;

var
  Canvas: TTina4RasterCanvas;
  Fails: Integer = 0; Total: Integer = 0;

procedure Check(Cond: Boolean; const Msg: string);
begin
  Inc(Total);
  if Cond then WriteLn('  ok   ', Msg)
  else begin WriteLn('  FAIL ', Msg); Inc(Fails); end;
end;

{ Captures the URL an <a href> click hands to the link hook (a headless stand-in
  for the shell's OS opener), so the test can assert the exact scheme+href. }
var LastLink: string = '';
procedure LinkCap(const Href, Target: string);
begin LastLink := Href; end;

{ Captures what the clipboard hook receives, standing in for the shell's OS
  pasteboard, so the test can assert Cmd+C copied the exact selection. }
var LastClip: string = '';
procedure ClipCap(const Text: string);
begin LastClip := Text; end;

{ Depth-first search of the box-tree JSON for a node carrying "id":Id. }
function FindNode(N: TJSONData; const Id: string): TJSONObject;
var o: TJSONObject; kids: TJSONArray; i: Integer; r: TJSONObject;
begin
  Result := nil;
  if not (N is TJSONObject) then Exit;
  o := TJSONObject(N);
  if (o.IndexOfName('id') >= 0) and (o.Get('id', '') = Id) then Exit(o);
  if o.IndexOfName('children') >= 0 then
  begin
    kids := o.Get('children', TJSONArray(nil));
    if kids <> nil then
      for i := 0 to kids.Count - 1 do
      begin
        r := FindNode(kids.Items[i], Id);
        if r <> nil then Exit(r);
      end;
  end;
end;

{ Centre of the laid-out box with the given id, in physical px. Fails hard (via
  a returned negative) if the id is not in the tree. }
procedure BoxCentre(const Id: string; out cx, cy: Single; out found: Boolean);
var root: TJSONData; node: TJSONObject;
begin
  cx := -1; cy := -1; found := False;
  root := GetJSON(TinaBoxTree);
  try
    node := FindNode(root, Id);
    if node = nil then Exit;
    cx := node.Get('x', 0.0) + node.Get('w', 0.0) / 2;
    cy := node.Get('y', 0.0) + node.Get('h', 0.0) / 2;
    found := True;
  finally
    root.Free;
  end;
end;

{ Top-left/size of a box, for computing the select overlay row positions. }
procedure BoxRect(const Id: string; out bx, by, bw, bh: Single; out found: Boolean);
var root: TJSONData; node: TJSONObject;
begin
  bx := 0; by := 0; bw := 0; bh := 0; found := False;
  root := GetJSON(TinaBoxTree);
  try
    node := FindNode(root, Id);
    if node = nil then Exit;
    bx := node.Get('x', 0.0); by := node.Get('y', 0.0);
    bw := node.Get('w', 0.0); bh := node.Get('h', 0.0);
    found := True;
  finally
    root.Free;
  end;
end;

procedure Frame; begin TinaFrame(VW, VH, 1); end;

{ One tap (down then up) at physical px, then relayout — the shell's click. }
procedure Tap(x, y: Single);
begin
  TinaTouch(0, x, y);
  TinaTouch(1, x, y);
  Frame;
end;

{ Tap the centre of the control with the given id. }
function TapId(const Id: string): Boolean;
var cx, cy: Single; ok: Boolean;
begin
  BoxCentre(Id, cx, cy, ok);
  Result := ok;
  if ok then Tap(cx, cy);
end;

const PAGE =
  '<body style="margin:0;font-family:Helvetica">' +
  '<style>' +
  '  .tag::before{content:"# "}' +          // pseudo nodes injected+stripped every Build
  '  .tag::after{content:" ."}' +
  '  .note::before{content:"* "}' +
  '</style>' +
  '<h1 class="tag" style="height:40px;margin:0">Form</h1>' +
  '<a href="tel:+27115551234" id="call" style="display:block;height:30px">Call us</a>' +
  '<a href="mailto:hi@tina4.com?subject=Hi" id="mail" style="display:block;height:30px">Email us</a>' +
  '<label style="display:block;height:34px"><input type="checkbox" id="agree"> I agree</label>' +
  '<label class="note" style="display:block;height:34px"><input type="radio" name="plan" id="mo" checked> Monthly</label>' +
  '<label style="display:block;height:34px"><input type="radio" name="plan" id="yr"> Yearly</label>' +
  '<select id="fruit" style="display:block;margin-top:8px">' +
    '<option>Apple</option><option>Banana</option><option>Cherry</option>' +
  '</select>' +
  '<recorder id="mic" onrecord="notify.show(''Saved'',''ok'')" ' +
    'style="display:block;width:180px;height:40px;margin-top:8px"></recorder>' +
  '<audio id="rec" controls></audio>' +
  '<p class="tag">done</p>' +
  '<div id="rz" style="box-sizing:border-box;width:100px;height:60px;' +
    'overflow:auto;resize:both;border:1px solid #333">box</div>' +
  '<p id="seltext" style="user-select:text;width:400px;height:24px;margin:0">ABCDEFGHIJKL</p>' +
  '<p id="words" style="user-select:text;width:400px;height:24px;margin:0;font-size:16px">Alpha Bravo Charlie</p>' +
  '<p id="nosel" style="user-select:none;width:400px;height:24px;margin:0">no selecting here</p>' +
  '</body>';

var
  selX, selY, selW, selH, rowCy: Single;
  ok: Boolean;
  i: Integer;

begin
  WriteLn('=== real interaction test (tap -> mutate -> rebuild) ===');
  Canvas := TTina4RasterCanvas.Create(VW, VH);
  try
    TinaInit(Canvas);
    Tina4SetLinkHandler(@LinkCap);   // <a href> clicks land here (stands in for the OS opener)
    Tina4SetClipboardHandler(@ClipCap);   // Cmd+C copy lands here (stands in for the OS pasteboard)
    TinaSetHtml(PAGE);
    Frame;   // first Build injects the ::before/::after pseudo nodes

    // ---- <a href> scheme links dispatch to the core link hook ------------
    LastLink := '';
    Check(TapId('call'), 'tel: anchor hittable');
    Check(LastLink = 'tel:+27115551234',
          'tel: anchor fires the link hook with the exact href (got "' + LastLink + '")');
    LastLink := '';
    Check(TapId('mail'), 'mailto: anchor hittable');
    Check(LastLink = 'mailto:hi@tina4.com?subject=Hi',
          'mailto: anchor fires the link hook, query preserved (got "' + LastLink + '")');

    // ---- checkbox: toggles across rebuilds -------------------------------
    Check(not TinaHasAttr('agree', 'checked'), 'checkbox starts unchecked');
    Check(TapId('agree'), 'checkbox is hittable at its box centre');
    Check(TinaHasAttr('agree', 'checked'), 'first tap checks the checkbox');
    TapId('agree');
    Check(not TinaHasAttr('agree', 'checked'), 'second tap unchecks it');
    TapId('agree');
    Check(TinaHasAttr('agree', 'checked'), 'third tap re-checks (stable across Builds)');

    // ---- radio group: mutual exclusivity ---------------------------------
    Check(TinaHasAttr('mo', 'checked') and not TinaHasAttr('yr', 'checked'),
          'radio: Monthly checked, Yearly not (initial)');
    Check(TapId('yr'), 'radio Yearly hittable');
    Check(TinaHasAttr('yr', 'checked') and not TinaHasAttr('mo', 'checked'),
          'tapping Yearly checks it and clears Monthly (exclusive)');
    TapId('mo');
    Check(TinaHasAttr('mo', 'checked') and not TinaHasAttr('yr', 'checked'),
          'tapping Monthly back flips exclusivity the other way');

    // ---- select: commit the tapped option's value ------------------------
    Check(TinaAttr('fruit', 'value') = '', 'select has no committed value initially');
    BoxRect('fruit', selX, selY, selW, selH, ok);
    Check(ok, 'select box found in layout tree');
    // open the dropdown, then tap row index 1 ("Banana")
    Tap(selX + selW / 2, selY + selH / 2);                 // open
    rowCy := selY + selH + PANEL_GAP + PANEL_PAD + 1 * OPT_ROW_H + OPT_ROW_H / 2;
    Tap(selX + selW / 2, rowCy);                           // pick "Banana"
    Check(TinaAttr('fruit', 'value') = 'Banana',
          'tapping row 1 commits value "Banana" (got "' + TinaAttr('fruit', 'value') + '")');

    // ---- <recorder>: stateful mic toggle (arm -> stop -> file) -----------
    // No mic in a headless test, so we drive the state machine directly: a tap
    // arms it (TINA_RECORD_START, 'recording' set), a second tap disarms it
    // (TINA_RECORD_STOP), and the host's result hand-off stamps the file.
    Check(not TinaHasAttr('mic', 'recording'), 'recorder starts idle');
    Check(TapId('mic'), 'recorder hittable');
    Check(TinaHasAttr('mic', 'recording'), 'first tap arms the recorder (recording set)');
    TapId('mic');
    Check(not TinaHasAttr('mic', 'recording'), 'second tap disarms it');
    Check(TinaAttr('mic', 'value') = '', 'no file until the host delivers one');
    // host finished capture: hand back a path
    TinaSetRecording('/tmp/tina4-rec-test.m4a');
    Frame;
    Check(TinaAttr('mic', 'value') = 'tina4-rec-test.m4a',
          'TinaSetRecording stamps the recorder value');
    Check(TinaAttr('rec', 'src') = '/tmp/tina4-rec-test.m4a',
          'the clip is routed into <audio id="rec">');
    Check(not TinaHasAttr('mic', 'recording'), 'recorder is disarmed after delivery');

    // ---- resize: drag the bottom-right grip, box grows ------------------
    BoxRect('rz', selX, selY, selW, selH, ok);
    Check(ok and (Abs(selW - 100) < 2) and (Abs(selH - 60) < 2),
      'resizable box starts 100x60');
    if ok then
    begin
      // grab the grip (bottom-right corner), drag +40x/+30y, release
      TinaTouch(0, selX + selW - 3, selY + selH - 3);
      TinaTouch(2, selX + selW - 3 + 40, selY + selH - 3 + 30);
      TinaTouch(1, selX + selW - 3 + 40, selY + selH - 3 + 30);
      Frame;
      BoxRect('rz', selX, selY, selW, selH, ok);
      Check(Abs(selW - 140) < 3, 'drag widened the box to ~140 (border-box)');
      Check(Abs(selH - 90) < 3, 'drag heightened the box to ~90');
    end;

    // ---- user-select: drag over selectable text selects it --------------
    BoxRect('seltext', selX, selY, selW, selH, ok);
    Check(ok, 'selectable paragraph found in layout tree');
    if ok then
    begin
      // drag from the left edge rightwards across ~half the line
      TinaTouch(0, selX + 1, selY + selH / 2);
      TinaTouch(2, selX + selW * 0.5, selY + selH / 2);
      TinaTouch(1, selX + selW * 0.5, selY + selH / 2);
      Frame;
      Check(Length(TinaSelectedText) > 0, 'a user-select:text drag selects text');
      Check(Pos(TinaSelectedText, 'ABCDEFGHIJKL') = 1,
        'selection is a left-anchored prefix of the paragraph');
      // Cmd+C copies the selection to the OS clipboard via the handler
      LastClip := '';
      Check(TinaCopySelection, 'copy reports a selection was copied');
      Check(LastClip = TinaSelectedText, 'clipboard got exactly the selected text');
    end;
    // double-click selects the whole word under the point
    BoxRect('words', selX, selY, selW, selH, ok);
    if ok then
    begin
      // "Bravo" (the middle word) sits ~70px into the 16px-font line
      TinaSelectWordAt(selX + 70, selY + selH * 0.5);
      Frame;
      Check(TinaSelectedText = 'Bravo',
        'double-click selects the whole word ("' + TinaSelectedText + '")');
    end;
    // the real path: two rapid down/up at the same spot = a double-click
    BoxRect('words', selX, selY, selW, selH, ok);
    if ok then
    begin
      TinaTouch(0, selX + 70, selY + selH * 0.5); TinaTouch(1, selX + 70, selY + selH * 0.5);
      TinaTouch(0, selX + 70, selY + selH * 0.5); TinaTouch(1, selX + 70, selY + selH * 0.5);
      Frame;
      Check(TinaSelectedText = 'Bravo', 'double-click (two rapid taps) selects the word');
    end;

    // select-all grabs every selectable glyph, skipping user-select:none
    Check(TinaSelectAll, 'select-all reports success');
    Frame;
    Check(Pos('Bravo', TinaSelectedText) > 0, 'select-all includes selectable text');
    Check(Pos('no selecting', TinaSelectedText) = 0, 'select-all skips user-select:none');

    // dragging over a user-select:none paragraph selects nothing (and clears)
    BoxRect('nosel', selX, selY, selW, selH, ok);
    if ok then
    begin
      TinaTouch(0, selX + 1, selY + selH / 2);
      TinaTouch(2, selX + selW * 0.5, selY + selH / 2);
      TinaTouch(1, selX + selW * 0.5, selY + selH / 2);
      Frame;
      Check(TinaSelectedText = '', 'user-select:none is not selectable');
    end;

    // ---- survive a burst of rebuilds on the pseudo page ------------------
    for i := 1 to 6 do TapId('agree');    // 6 more Builds, InjectPseudo each time
    Check(True, 'no crash after a burst of pseudo-page rebuilds');

    // ---- a real fingertip rolls a few points during a tap -----------------
    // iOS delivers down, a move, then the tap recogniser's up (UIKit allows
    // ~10pt of movement in a tap; Android's touch slop is 8dp). A 6px roll is
    // still a tap; a 20px drag is a scroll and must not activate the control.
    BoxCentre('agree', selX, selY, ok);
    Check(ok, 'checkbox found for the finger-roll tap');
    if ok then
    begin
      ok := TinaHasAttr('agree', 'checked');
      TinaTouch(0, selX, selY);
      TinaTouch(2, selX + 6, selY + 2);
      TinaTouch(1, selX + 6, selY + 2);
      Frame;
      Check(TinaHasAttr('agree', 'checked') <> ok,
            'a tap with a 6px finger roll still toggles the checkbox');
      ok := TinaHasAttr('agree', 'checked');
      TinaTouch(0, selX, selY);
      TinaTouch(2, selX + 20, selY);
      TinaTouch(1, selX + 20, selY);
      Frame;
      Check(TinaHasAttr('agree', 'checked') = ok,
            'a 20px drag is not a tap (checkbox unchanged)');
    end;

    // A fixed footer remains in viewport coordinates after document scrolling.
    TinaSetHtml('<body style="margin:0"><div style="height:1200px">Long page</div>' +
      '<a id="fixed-link" href="https://example.test/fixed" style="position:fixed;' +
      'left:20px;top:360px;width:120px;height:44px">Fixed link</a></body>');
    Frame;
    TinaTouch(0, 200, 300);
    TinaTouch(2, 200, 100);
    TinaTouch(1, 200, 100);
    Frame;
    LastLink := '';
    Tap(80, 380);
    Check(LastLink = 'https://example.test/fixed',
      'fixed footer stays tappable after scrolling (got "' + LastLink + '")');

  finally
    Canvas.Free;
  end;

  WriteLn(Total - Fails, '/', Total, ' assertions passed.');
  if Fails = 0 then WriteLn('ALL TESTS PASS')
  else begin WriteLn('FAILURES: ', Fails); Halt(1); end;
end.

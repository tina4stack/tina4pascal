program test_held_elements;

{ What the pointer, a press, a drag or an open list rests on can be thrown away by
  the app at any moment: a view is swapped, or the page is laid out again. Nothing
  may go on using it. Memory that is given back is filled with rubbish here and
  kept, so reading through it stops the test at once, and writing to it shows at the end.
    fpc -Mdelphi -Fu../src -Fu../3d test_held_elements.pas && ./test_held_elements }

{$mode delphi}{$H+}

uses
  SysUtils, Tina4RenderBackend, Tina4RasterCanvas, Tina4Interact, Tina4Builtins;

const
  VW = 200; VH = 160;
  HEAD = '<html><head><style>body{margin:0;background:#ffffff}' +
    '.row{display:flex;width:100px;height:40px;background:#eeeeee}.row:hover{background:#ff0000}.row:active{background:#0000ff}' +
    '#box{width:120px;background:#dddddd}#box:hover{background:#00ff00}.b{width:100px;height:40px}</style></head><body>';
  PAGE = HEAD + '<div id="box"><div class="b"><p><span>one</span></p></div></div><div id="rest" class="b">rest</div></body></html>';
  FLEX = HEAD + '<div class="row">text in a row<b>, bold</b> and more</div><div id="box"></div></body></html>';
  NEXT = '<div class="b"><p><span>two</span></p></div>';

var
  Kept: array[0..1999999] of record P: Pointer; Size: PtrUInt; end;
  KeptN: Integer = 0;
  Old, Mine: TMemoryManager;
  Total, Fails: Integer;
  Canvas: TTina4RasterCanvas;

{ Memory given back is kept from being handed out again, so it can be looked at. }
function KeepFree(P: Pointer): PtrUInt;
begin
  Result := 0;
  if P = nil then Exit;
  Result := Old.MemSize(P);
  FillChar(P^, Result, $F1);
  if (Result > 4096) or (KeptN > High(Kept)) then Exit(Old.FreeMem(P));
  Kept[KeptN].P := P; Kept[KeptN].Size := Result; Inc(KeptN);
end;

function KeepFreeSize(P: Pointer; Size: PtrUInt): PtrUInt;
begin
  Result := KeepFree(P);
end;

{ How many of the blocks given back were written to afterwards. }
function WrittenTo: Integer;
var i, k: Integer;
begin
  Result := 0;
  for i := 0 to KeptN - 1 do
    for k := 0 to Integer(Kept[i].Size) - 1 do
      if PByte(Kept[i].P)[k] <> $F1 then begin Inc(Result); Break; end;
end;

procedure Check(Ok: Boolean; const What: string);
begin
  Inc(Total);
  if Ok then WriteLn('  ok   ', What) else begin Inc(Fails); WriteLn('  FAIL ', What); end;
end;

function Px(X, Y: Integer): Cardinal;
begin
  Result := PCardinal(Canvas.Bits)[Y * Canvas.PixWidth + X] and $00FFFFFF;
end;

procedure Show(const Html: string);
begin
  TinaSetHtml(Html); TinaFrame(VW, VH, 1);
end;

{ The mouse moves over an element, its view is swapped, the mouse moves on. }
procedure HoverThenSwap(Painted: Boolean);
var i: Integer;
begin
  Show(PAGE);
  for i := 1 to 20 do
  begin
    TinaHover(5 + i, 20);
    TinaSetViewHtml('box', NEXT);
    if Painted then TinaFrame(VW, VH, 1);
    TinaHover(6 + i, 20);
    TinaCursorAt(6 + i, 20);
  end;
  TinaFrame(VW, VH, 1);
end;

procedure HoverHoldsTheHost;
begin
  Show(PAGE);
  TinaHover(10, 20); TinaFrame(VW, VH, 1);
  Check(Px(115, 5) = $00FF00, 'the view is lit while the pointer is on something in it');
  TinaSetViewHtml('box', NEXT);
  TinaHover(10, 100); TinaFrame(VW, VH, 1);
  Check(Px(115, 5) = $DDDDDD, Format('and goes out when the pointer leaves after a swap (got #%.6x)', [Px(115, 5)]));
end;

{ Text straight in a flex row is laid out through an element of the layout's own. }
procedure TextInARow;
var i: Integer;
begin
  Show(FLEX);
  for i := 1 to 20 do
  begin
    TinaHover(5 + i, 5);
    TinaSetViewHtml('box', NEXT);
    TinaFrame(VW, VH, 1);
    TinaHover(150, 150); TinaFrame(VW, VH, 1);
  end;
  TinaHover(5, 5); TinaFrame(VW, VH, 1);
  Check(Px(95, 35) = $FF0000, Format('the text lights its row (got #%.6x)', [Px(95, 35)]));
  TinaHover(150, 150); TinaFrame(VW, VH, 1);
  Check(Px(95, 35) = $EEEEEE, Format('which goes out again (got #%.6x)', [Px(95, 35)]));
end;

{ An app takes one element out by itself, or replaces the whole page. }
procedure RemoveUnderThePointer;
var i: Integer;
begin
  for i := 1 to 5 do
  begin
    Show(PAGE);
    TinaHover(5 + i, 20); TinaTouch(0, 5 + i, 20);
    RemoveNode(FindById(BuiltinsRoot, 'box'));
    TinaHover(6 + i, 20); TinaTouch(1, 6 + i, 20); TinaFrame(VW, VH, 1); TinaHover(7 + i, 20);
  end;
  Check(True, 'an element removed under the pointer');
end;

procedure PressThenSwap(const Html, What: string);
begin
  Show(Html);
  TinaTouch(0, 10, 10);
  TinaFrame(VW, VH, 1);
  TinaSetViewHtml('box', NEXT);
  TinaTouch(2, 12, 11);
  TinaFrame(VW, VH, 1);
  TinaTouch(1, 12, 11);
  TinaFrame(VW, VH, 1);
  Check(True, What);
end;

procedure Inside(const Control, What: string);
begin
  PressThenSwap(HEAD + '<div id="box">' + Control + '</div><div id="rest" class="b">rest</div></body></html>', What);
  // and tapped open first, then swapped, then tapped again
  Show(HEAD + '<div id="box">' + Control + '</div><div id="rest" class="b">rest</div></body></html>');
  TinaTouch(0, 10, 10); TinaTouch(1, 10, 10); TinaFrame(VW, VH, 1);
  TinaSetViewHtml('box', NEXT);
  TinaTouch(0, 10, 10); TinaTouch(1, 10, 10); TinaFrame(VW, VH, 1);
  TinaSetFile('/tmp/none.txt'); TinaFrame(VW, VH, 1);
  Check(True, What + ', open');
  // what was open went with its view: the next tap is not swallowed by it
  Show(HEAD + '<div id="box">' + Control + '</div></body></html>');
  TinaTouch(0, 10, 10); TinaTouch(1, 10, 10); TinaFrame(VW, VH, 1);
  TinaSetViewHtml('box', '<input type="checkbox" id="tick" style="width:30px;height:30px">'); TinaFrame(VW, VH, 1);
  TinaTouch(0, 10, 10); TinaTouch(1, 10, 10); TinaFrame(VW, VH, 1);
  Check(FindById(BuiltinsRoot, 'tick').HasAttribute('checked'), What + ', and the first tap on the next view counts');
  Show(HEAD + '<div id="box">' + Control + '</div></body></html>');
  TinaTouch(0, 10, 10); TinaTouch(1, 10, 10); TinaFrame(VW, VH, 1);
  Show(PAGE);
  TinaTouch(0, 10, 10); TinaTouch(2, 14, 10); TinaTouch(1, 14, 10); TinaSetFile('/tmp/none.txt'); TinaFrame(VW, VH, 1);
  Check(True, What + ', and then another page');
end;

begin
  Total := 0; Fails := 0;
  WriteLn('=== what is thrown away is let go of ===');
  GetMemoryManager(Old); Mine := Old;
  Mine.FreeMem := KeepFree; Mine.FreeMemSize := KeepFreeSize;
  SetMemoryManager(Mine);
  Canvas := TTina4RasterCanvas.Create(VW, VH);
  TinaInit(Canvas);
  try
    HoverThenSwap(True);  Check(True, 'a swap under the pointer, then a paint, then a move');
    HoverThenSwap(False); Check(True, 'a swap under the pointer, then a move before the paint');
    HoverHoldsTheHost;
    TextInARow;
    RemoveUnderThePointer;
    PressThenSwap(PAGE, 'a swap under a press');
    PressThenSwap(HEAD + '<div id="box"><button style="width:100px;height:40px">Go</button></div></body></html>', 'a swap under a pressed button');
    Inside('<input type="range" min="0" max="10" value="3" style="width:100px;height:30px">', 'a slider');
    Inside('<select style="width:100px;height:30px"><option>a</option><option>b</option></select>', 'a list');
    Inside('<input type="date" value="2026-01-02" style="width:100px;height:30px">', 'a date');
    Inside('<input type="file" style="width:100px;height:30px">', 'a file field');
    Inside('<div style="width:100px;height:30px;overflow-y:auto"><div style="height:300px">long</div></div>', 'a scroller');
    Inside('<audio controls src="x.mp3" style="width:100px;height:30px"></audio>', 'a player');
  except
    on E: Exception do begin Inc(Total); Inc(Fails); WriteLn('  FAIL ', E.ClassName, ' after check ', Total - 1); end;
  end;
  SetMemoryManager(Old);
  Check(KeptN <= High(Kept), Format('all %d blocks given back were watched', [KeptN]));
  Check(WrittenTo = 0, Format('and none was written to afterwards (%d were)', [WrittenTo]));
  WriteLn(Total - Fails, '/', Total, ' assertions passed.');
  if Fails = 0 then WriteLn('ALL TESTS PASS') else WriteLn('FAILURES: ', Fails);
  Halt(Ord(Fails > 0));
end.

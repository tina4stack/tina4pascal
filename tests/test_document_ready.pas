program test_document_ready;
{ The document-ready event (Tina4Events.OnDocumentReady), driven through the REAL
  page pipeline: Tina4Interact parses and lays out the page on the raster canvas,
  exactly as every shell does. No stand-ins.

  What it proves:
    - registering a proc does not run it; nothing fires before a page is parsed
    - the first frame of a new page runs every registered proc once, in order
    - a DOM change made by a ready proc is in the FIRST layout (box tree height, frame 1)
    - more frames and relayouts of the same page do not run it again
    - loading a new page runs it again

  Build + run from the repo root:
    fpc -Mdelphi -Fusrc -FEbuild/unit -FUbuild/unit tests/test_document_ready.pas && build/unit/test_document_ready }
{$mode delphi}{$H+}

uses SysUtils, StrUtils, Tina4RenderBackend, Tina4RasterCanvas, Tina4Interact,
     Tina4Events, Tina4Builtins, Tina4HTMLDom;

const
  VW = 320; VH = 240;
  PAGE = '<body><p id="msg">Template default</p></body>';

var
  Canvas: TTina4RasterCanvas;
  Fails: Integer = 0; Total: Integer = 0;
  Runs: Integer = 0;
  Order: string = '';

procedure Check(Cond: Boolean; const Msg: string);
begin
  Inc(Total);
  if Cond then WriteLn('  ok   ', Msg)
  else begin WriteLn('  FAIL ', Msg); Inc(Fails); end;
end;

{ An app's ready proc: count the call and set the page's initial state. }
procedure AppReady;
var t: THTMLTag;
begin
  Inc(Runs);
  Order := Order + 'a';
  t := FindById(BuiltinsRoot, 'msg');
  if t <> nil then SetStyleProp(t, 'height', '77px');   // a change the layout can see
end;

procedure SecondReady;
begin
  Order := Order + 'b';
end;

procedure Frame; begin TinaFrame(VW, VH, 1); end;

{ The laid-out height of #msg, read from the real box tree (-1 if absent). }
function MsgHeight: Single;
var tree: string; i, j: Integer;
begin
  Result := -1;
  tree := TinaBoxTree;
  i := Pos('"id":"msg"', tree);
  if i = 0 then Exit;
  i := PosEx('"h":', tree, i);
  if i = 0 then Exit;
  Inc(i, 4); j := i;
  while (j <= Length(tree)) and (tree[j] in ['0'..'9', '.', '-']) do Inc(j);
  Result := StrToFloatDef(Copy(tree, i, j - i), -1);
end;

begin
  WriteLn('=== document-ready event ===');
  Canvas := TTina4RasterCanvas.Create(VW, VH);
  try
    TinaInit(Canvas);
    OnDocumentReady(@AppReady);
    OnDocumentReady(@SecondReady);
    Check(Runs = 0, 'registering does not run the proc');

    TinaSetHtml(PAGE);
    Check(Runs = 0, 'setting the HTML alone does not run it (no page parsed yet)');

    Frame;
    Check(Runs = 1, 'the first frame of the page runs it once (ran ' + IntToStr(Runs) + ')');
    Check(Order = 'ab', 'both procs ran, in registration order (got "' + Order + '")');
    Check(MsgHeight = 77, 'the change it made is in the first layout (msg height ' +
          FloatToStr(MsgHeight) + ')');

    Frame; Frame;
    TinaInvalidateLayout; Frame;
    Check(Runs = 1, 'more frames and a relayout of the same page do not run it again (ran ' +
          IntToStr(Runs) + ')');

    TinaSetHtml('<body><p id="msg">Another page</p></body>');
    Frame;
    Check(Runs = 2, 'a new page runs it again (ran ' + IntToStr(Runs) + ')');
    Check(MsgHeight = 77, 'and the new page is set up on its first frame (msg height ' +
          FloatToStr(MsgHeight) + ')');
  finally
    Canvas.Free;
  end;
  WriteLn(Format('document ready: %d passed, %d failed', [Total - Fails, Fails]));
  if Fails > 0 then Halt(1);
end.

program test_paint_in_sight;

{ Only the lines in sight are drawn.
  A box out of sight was skipped, but a box with a screenful in sight drew every
  line it had, so one block of 5,000 lines cost 5,000 DrawText calls a frame.
    fpc -Mdelphi -Fu../src -Fu../3d test_paint_in_sight.pas && ./test_paint_in_sight }

{$mode delphi}{$H+}

uses
  SysUtils, Math, Tina4RenderBackend, Tina4HTMLDom, Tina4HTMLLayout, Tina4RasterCanvas;

type
  TCountCanvas = class(TTina4RasterCanvas)
    Drawn: Integer;
    First, Last: string;
    procedure DrawText(X, Y: Single; const Text: string; FontSize: Single;
      Styles: TTina4FontStyles; Color: TTina4Color); override;
  end;

var
  Total: Integer = 0;
  Fails: Integer = 0;

procedure TCountCanvas.DrawText(X, Y: Single; const Text: string; FontSize: Single;
  Styles: TTina4FontStyles; Color: TTina4Color);
begin
  Inc(Drawn);
  if First = '' then First := Text;
  Last := Text;
end;

procedure Check(Ok: Boolean; const What: string);
begin
  Inc(Total);
  if Ok then WriteLn('  ok   ', What) else begin Inc(Fails); WriteLn('  FAIL ', What); end;
end;

{ Draws Html in a window of 400 by ViewH, scrolled down by Top; how many texts that took. }
function Paint(const Html: string; ViewH, Top: Single; out First, Last: string): Integer;
var prs: THTMLParser; e: TLayoutEngine; cv: TCountCanvas; b: TLayoutBox;
begin
  cv := TCountCanvas.Create(400, 300); prs := THTMLParser.Create; e := TLayoutEngine.Create(cv, nil);
  try
    prs.Parse('<body style="margin:0;font-size:15px">' + Html + '</body>');
    b := e.Build(prs.Root, 400, 300);
    try
      Tina4PaintViewH := ViewH;
      PaintBox(cv, b, Top);
      Tina4PaintViewH := 0;
      Result := cv.Drawn; First := cv.First; Last := cv.Last;
    finally b.Free; end;
  finally e.Free; prs.Free; cv.Free; end;
end;

var h, a, z: string; i, n: Integer;
begin
  WriteLn('=== only the lines in sight are drawn ===');
  h := '';
  for i := 1 to 2000 do h := h + 'line' + IntToStr(i) + '<br>';
  n := Paint('<div>' + h + '</div>', 300, 0, a, z);
  Check((n < 80) and (a = 'line1'), Format('the top of one long block: %d of 2000, from %s', [n, a]));
  n := Paint('<div>' + h + '</div>', 300, 10000, a, z);
  Check((n > 10) and (n < 80) and (a <> 'line1') and (z <> 'line2000'), Format('its middle: %d, %s to %s', [n, a, z]));
  n := Paint('<div>' + h + '</div>', 300, 1000000, a, z);
  Check(n = 0, Format('past its end: %d', [n]));
  n := Paint('<div>' + h + '</div>', 0, 0, a, z);
  Check((n = 2000) and (z = 'line2000'), Format('a picture of the whole page has every line: %d', [n]));
  n := Paint('<div style="transform:translateY(-9000px)">' + h + '</div>', 300, 0, a, z);
  Check(n > 10, Format('a block that is moved into sight is drawn: %d', [n]));
  n := Paint('<div>one</div><div style="margin-top:100px">two</div>', 300, 0, a, z);
  Check((n = 2) and (z = 'two'), 'a short page is drawn as before');
  WriteLn(Format('%d checks, %d failed', [Total, Fails]));
  Halt(Ord(Fails <> 0));
end.

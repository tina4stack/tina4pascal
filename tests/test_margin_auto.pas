program test_margin_auto;

{ margin: 0 auto centres a block whose width comes from max-width (the common
  "centred column" pattern: .app with max-width 600px and margin 0 auto), not
  only one with an explicit width. The centring used to run before the
  max-width clamp, so such a column stuck to the left edge on wide screens.
  Also: max-width:none means no limit (it used to parse as 0).
    fpc -Mdelphi -Fu../src -Fu../3d test_margin_auto.pas && ./test_margin_auto }

{$mode delphi}{$H+}

uses
  SysUtils, Tina4RenderBackend, Tina4RasterCanvas, Tina4Interact;

const
  VW = 440; VH = 120;

var
  Total, Fails: Integer;
  Canvas: TTina4RasterCanvas;

procedure Check(Ok: Boolean; const What: string);
begin
  Inc(Total);
  if Ok then WriteLn('  ok   ', What) else begin Inc(Fails); WriteLn('  FAIL ', What); end;
end;

{ First and last black pixel on row Y (-1 when none). }
procedure Span(Y: Integer; out L, R: Integer);
var x: Integer;
begin
  L := -1; R := -1;
  for x := 0 to Canvas.PixWidth - 1 do
    if (PCardinal(Canvas.Bits)[Y * Canvas.PixWidth + x] and $00FFFFFF) = 0 then
    begin
      if L < 0 then L := x;
      R := x;
    end;
end;

var
  page: string; l, r: Integer;
begin
  Total := 0; Fails := 0;
  WriteLn('=== margin: 0 auto centring ===');
  page := '<body style="margin:0;background:#ffffff">' +
    // explicit width (already worked)
    '<div style="width:200px;margin:0 auto;height:10px;background:#000000"></div>' +
    '<div style="height:10px"></div>' +
    // max-width only: the regression this test guards
    '<div style="max-width:200px;margin:0 auto;height:10px;background:#000000"></div>' +
    '<div style="height:10px"></div>' +
    // max-width as a percentage
    '<div style="max-width:50%;margin:0 auto;height:10px;background:#000000"></div>' +
    '<div style="height:10px"></div>' +
    // max-width wider than the viewport: fills, no offset
    '<div style="max-width:900px;margin:0 auto;height:10px;background:#000000"></div>' +
    '<div style="height:10px"></div>' +
    // max-width:none is "no limit", not 0 (it used to parse as 0 → zero width)
    '<div style="max-width:none;height:10px;background:#000000"></div>' +
    '</body>';

  Canvas := TTina4RasterCanvas.Create(VW, VH);
  try
    TinaInit(Canvas);
    TinaSetHtml(page);
    TinaFrame(VW, VH, 1);
    Span(5, l, r);
    Check((l = 120) and (r = 319), Format('width:200 + margin auto spans 120..319 (got %d..%d)', [l, r]));
    Span(25, l, r);
    Check((l = 120) and (r = 319), Format('max-width:200 + margin auto spans 120..319 (got %d..%d)', [l, r]));
    Span(45, l, r);
    Check((l = 110) and (r = 329), Format('max-width:50%% + margin auto spans 110..329 (got %d..%d)', [l, r]));
    Span(65, l, r);
    Check((l = 0) and (r = VW - 1), Format('max-width wider than the viewport fills 0..%d (got %d..%d)', [VW - 1, l, r]));
    Span(85, l, r);
    Check((l = 0) and (r = VW - 1), Format('max-width:none fills 0..%d (got %d..%d)', [VW - 1, l, r]));
  finally
    Canvas.Free;
  end;
  WriteLn(Total - Fails, '/', Total, ' assertions passed.');
  if Fails = 0 then WriteLn('ALL TESTS PASS')
  else begin WriteLn('FAILURES: ', Fails); Halt(1); end;
end.

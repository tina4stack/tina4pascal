program test_flex_label_width;

{ A flex item sized to its own text must hold that text on one line.
  1. Rounding: the item's width is text + padding + border, and the line gets
     that minus the edges again. In single precision that can come back a hair
     narrower than the text, and the last word dropped to a second line.
  2. Mixed text: "Model <b>Qwen3</b> now" was measured as one run in the
     item's own font, so a bold or larger part did not fit.
    fpc -Mdelphi -Fu../src -Fu../3d test_flex_label_width.pas && ./test_flex_label_width }

{$mode delphi}{$H+}

uses
  SysUtils, Tina4RenderBackend, Tina4HTMLDom, Tina4HTMLLayout, Tina4RasterCanvas;

type
  { Advances with a fractional part, as real fonts have; bold is wider. }
  TFontCanvas = class(TTina4RasterCanvas)
    function MeasureText(const Text: string; FontSize: Single;
      Styles: TTina4FontStyles): TTina4TextMetrics; override;
  end;

var
  Total, Fails: Integer;
  Advance: Single;

function TFontCanvas.MeasureText(const Text: string; FontSize: Single;
  Styles: TTina4FontStyles): TTina4TextMetrics;
var per: Single;
begin
  per := Advance * FontSize / 15;
  if tfsBold in Styles then per := per * 1.2;
  Result.Width := Length(Text) * per;
  Result.Ascent := FontSize * 0.8;
  Result.Descent := FontSize * 0.2;
end;

procedure Check(Ok: Boolean; const What: string);
begin
  Inc(Total);
  if Ok then WriteLn('  ok   ', What) else begin Inc(Fails); WriteLn('  FAIL ', What); end;
end;

{ Lowest and highest run top below Box: apart by a line when the text wrapped. }
procedure Tops(Box: TLayoutBox; var Lo, Hi: Single; var Words: Integer);
var i: Integer; c: TLayoutBox;
begin
  for i := 0 to Box.Runs.Count - 1 do
  begin
    Inc(Words);
    if Box.Runs[i].Y < Lo then Lo := Box.Runs[i].Y;
    if Box.Runs[i].Y > Hi then Hi := Box.Runs[i].Y;
  end;
  for c in Box.Children do Tops(c, Lo, Hi, Words);
end;

{ True when the label's text spans more than one line. }
function Wraps(const Label_: string; ViewW: Single; const Css: string = ''): Boolean;
var p: THTMLParser; e: TLayoutEngine; cv: TFontCanvas; b: TLayoutBox; lo, hi: Single; n: Integer;
begin
  cv := TFontCanvas.Create(64, 64);
  p := THTMLParser.Create;
  e := TLayoutEngine.Create(cv, nil);
  try
    p.Parse('<body style="margin:0;font-size:15px"><div style="display:flex">' +
      '<div style="padding:8px 16px;border:1px solid #888;' + Css + '">' + Label_ + '</div></div></body>');
    b := e.Build(p.Root, ViewW);
    try
      lo := 1e9; hi := -1e9; n := 0;
      Tops(b, lo, hi, n);
      if n = 0 then raise Exception.Create('no text laid out');
      Result := hi - lo > 12;
    finally b.Free; end;
  finally
    e.Free; p.Free; cv.Free;
  end;
end;

var
  i, bad: Integer;
begin
  Total := 0; Fails := 0;
  WriteLn('=== a flex item holds its own text on one line ===');
  bad := 0;
  for i := 0 to 999 do
  begin
    Advance := 6 + i * 0.00371;
    if Wraps('This computer', 1000) then Inc(bad);
  end;
  Check(bad = 0, Format('two words, 1000 letter widths: %d wrapped', [bad]));
  Advance := 7;
  Check(not Wraps('Model <b>Qwen3 0.6B wide</b> now', 1000), 'a bold part');
  Check(not Wraps('Model <span style="font-size:24px">Qwen3 large</span> now', 1000), 'a larger part');
  Check(not Wraps('Model <b>Qwen3</b> now', 1000, 'text-transform:uppercase;'), 'a bold part in capitals');
  // the other way round: what should wrap still does
  Check(Wraps('This computer', 100), 'too narrow a window still wraps two words');
  Check(Wraps('Model <b>Qwen3 0.6B wide</b> now', 120), 'too narrow a window still wraps mixed text');
  Check(Wraps('Model<br><b>Qwen3</b>', 1000), 'a <br> still breaks');
  WriteLn(Total - Fails, '/', Total, ' assertions passed.');
  if Fails = 0 then WriteLn('ALL TESTS PASS')
  else begin WriteLn('FAILURES: ', Fails); Halt(1); end;
end.

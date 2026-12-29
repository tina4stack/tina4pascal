program test_box_fonts;

{ Text is measured in the letters it is drawn in.
  A <code>-like span with a background is a small box of its own. Its width was
  measured without its font-family or weight, so `connection` in monospace got
  the width it has in the page's font and the next word was drawn over its end.
  Table cells, ruby, buttons and the space between two words had the same slip.
    fpc -Mdelphi -Fu../src -Fu../3d test_box_fonts.pas && ./test_box_fonts }

{$mode delphi}{$H+}

uses
  SysUtils, Math, Tina4RenderBackend, Tina4HTMLDom, Tina4HTMLLayout, Tina4RasterCanvas;

type
  { 6 a letter; monospace 9; a heavy weight 2 more. }
  TFontCanvas = class(TTina4RasterCanvas)
    function MeasureText(const Text: string; FontSize: Single;
      Styles: TTina4FontStyles): TTina4TextMetrics; override;
  end;

  TPlaced = record Text: string; L, R, Y: Single; end;

var
  Total: Integer = 0;
  Fails: Integer = 0;
  P: array of TPlaced;

function TFontCanvas.MeasureText(const Text: string; FontSize: Single;
  Styles: TTina4FontStyles): TTina4TextMetrics;
var per: Single;
begin
  per := 6;
  if Pos('monospace', FontFamily) > 0 then per := 9;
  if FontWeight >= 700 then per := per + 2;
  Result.Width := Length(Text) * per;
  Result.Ascent := FontSize * 0.8;
  Result.Descent := FontSize * 0.2;
  Result.LineHeight := FontSize;
end;

procedure Check(Ok: Boolean; const What: string);
begin
  Inc(Total);
  if Ok then WriteLn('  ok   ', What) else begin Inc(Fails); WriteLn('  FAIL ', What); end;
end;

{ Every run with where it starts and where its last letter really ends. }
procedure Collect(Box: TLayoutBox; cv: TFontCanvas);
var i: Integer; c: TLayoutBox; r: TTextRun;
begin
  for i := 0 to Box.Runs.Count - 1 do
  begin
    r := Box.Runs[i];
    SetLength(P, Length(P) + 1);
    cv.FontFamily := r.FontFamily; cv.FontWeight := r.FontWeight;
    P[High(P)].Text := r.Text; P[High(P)].L := r.X; P[High(P)].Y := r.Y;
    P[High(P)].R := r.X + cv.MeasureText(r.Text, r.FontSize, r.Styles).Width;
  end;
  cv.FontFamily := ''; cv.FontWeight := 0;
  for c in Box.Children do Collect(c, cv);
end;

procedure Lay(const Html: string; ViewW: Single);
var prs: THTMLParser; e: TLayoutEngine; cv: TFontCanvas; b: TLayoutBox; i: Integer;
begin
  SetLength(P, 0);
  cv := TFontCanvas.Create(64, 64); prs := THTMLParser.Create; e := TLayoutEngine.Create(cv, nil);
  try
    prs.Parse('<body style="margin:0;font-size:15px">' + Html + '</body>');
    b := e.Build(prs.Root, ViewW);
    try Collect(b, cv); finally b.Free; end;
  finally e.Free; prs.Free; cv.Free; end;
  if GetEnvironmentVariable('SHOW') <> '' then
    for i := 0 to High(P) do WriteLn(Format('    %-14s %.1f..%.1f y %.1f', [P[i].Text, P[i].L, P[i].R, P[i].Y]));
end;

function Find(const T: string): Integer;
begin
  for Result := 0 to High(P) do if P[Result].Text = T then Exit;
  raise Exception.Create('not laid out: ' + T);
end;

function Gap(const A, B: string): Single;
begin Result := P[Find(B)].L - P[Find(A)].R; end;

{ The furthest any run reaches to the right. }
function Reach: Single;
var i: Integer;
begin Result := 0; for i := 0 to High(P) do Result := Max(Result, P[i].R); end;

function Lines: Integer;
var i, j: Integer; seen: Boolean;
begin
  Result := 0;
  for i := 0 to High(P) do
  begin
    seen := False;
    for j := 0 to i - 1 do if Abs(P[j].Y - P[i].Y) < 4 then seen := True;
    if not seen then Inc(Result);
  end;
end;

function Text: string;
var i: Integer;
begin Result := ''; for i := 0 to High(P) do begin if i > 0 then Result := Result + ' '; Result := Result + P[i].Text; end; end;

const Code = '<span style="font-family:monospace;background:#eee">';
begin
  WriteLn('=== text is measured in the letters it is drawn in ===');
  Lay('<div>if ' + Code + 'connection</span> or</div>', 900);
  Check(Abs(Gap('connection', 'or') - 6) < 0.1, Format('a word after code: %.1f, one space is 6', [Gap('connection', 'or')]));
  Lay('<div>' + Code + 'connection</span>, or</div>', 900);
  Check(Abs(Gap('connection', ',')) < 0.1, 'a comma right after code');
  Lay('<div><span style="font-weight:800;background:#eee">heavy</span>, or</div>', 900);
  Check(Abs(Gap('heavy', ',')) < 0.1, 'a heavy word in a box');
  Lay('<div><span style="background:#eee">plain</span>, or</div>', 900);
  Check(Abs(Gap('plain', ',')) < 0.1, 'the page''s own font as before');

  Lay('<div style="font-family:monospace">one two</div>', 900);
  Check(Abs(Gap('one', 'two') - 9) < 0.1, Format('a space in monospace: %.1f, one is 9', [Gap('one', 'two')]));

  Lay('<table style="border-spacing:0"><tr><td style="font-family:monospace;padding:0">connection</td><td style="padding:0">or</td></tr></table>', 900);
  Check(Gap('connection', 'or') >= 0, 'a table cell holds its text');
  Lay('<div><ruby style="font-family:monospace">connection<rt>x</rt></ruby>, or</div>', 900);
  Check(Abs(Gap('connection', ',')) < 0.1, 'ruby');

  Lay('<div>see ' + Code + 'one two three four five six seven eight</span> or</div>', 200);
  Check(Reach <= 200.5, Format('long code stays inside its 200: reaches %.0f', [Reach]));
  Check(Lines > 1, 'by going on to another line');
  Lay('<div>see <span style="background:#eee;white-space:nowrap">one two three four five six seven eight</span></div>', 200);
  Check(Reach > 200.5, 'nowrap stays on one line');
  Lay('<div>see ' + Code + 'one two</span> or</div>', 200);
  Check(Lines = 1, 'short code stays on its line');

  { Quotes in a sentence are letters: splitting it into words took them off. }
  Lay('<div>he said "one two" and "three" then ""</div>', 900);
  Check((Text = 'he said "one two" and "three" then ""'), 'quotes stay: ' + Text);
  Lay('<div>a 5" pipe, "half open</div>', 900);
  Check((Text = 'a 5" pipe, "half open'), 'also without a partner: ' + Text);

  WriteLn(Total - Fails, '/', Total, ' assertions passed.');
  if Fails = 0 then WriteLn('ALL TESTS PASS')
  else begin WriteLn('FAILURES: ', Fails); Halt(1); end;
end.

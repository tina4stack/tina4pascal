program test_break_word;

{ overflow-wrap: a word wider than its box goes on to the next line, and no emoji
  or accented letter is cut in two there.
    fpc -Mdelphi -Fu../src -Fu../3d test_break_word.pas && ./test_break_word }

{$mode delphi}{$H+}{$codepage utf8}

uses
  SysUtils, Tina4RenderBackend, Tina4HTMLDom, Tina4HTMLLayout, Tina4RasterCanvas;

type
  { Every byte is as wide as another, so a line's room is a number of bytes. }
  TByteCanvas = class(TTina4RasterCanvas)
    function MeasureText(const Text: string; FontSize: Single;
      Styles: TTina4FontStyles): TTina4TextMetrics; override;
  end;

var
  Total, Fails: Integer;

function TByteCanvas.MeasureText(const Text: string; FontSize: Single;
  Styles: TTina4FontStyles): TTina4TextMetrics;
begin
  Result.Width := Length(Text) * 5;
  Result.Ascent := FontSize * 0.8;
  Result.Descent := FontSize * 0.2;
end;

procedure Check(Ok: Boolean; const What: string);
begin
  Inc(Total);
  if Ok then WriteLn('  ok   ', What) else begin Inc(Fails); WriteLn('  FAIL ', What); end;
end;

procedure Collect(Box: TLayoutBox; var All: string; var Widest: Single; var Lines: Integer; var LastY: Single);
var i: Integer; c: TLayoutBox;
begin
  for i := 0 to Box.Runs.Count - 1 do
  begin
    if Box.Runs[i].Text = '' then Continue;
    if Abs(Box.Runs[i].Y - LastY) > 1 then begin Inc(Lines); All := All + '|'; LastY := Box.Runs[i].Y; end;
    All := All + Box.Runs[i].Text;
    if Box.Runs[i].X + Length(Box.Runs[i].Text) * 5 > Widest then Widest := Box.Runs[i].X + Length(Box.Runs[i].Text) * 5;
  end;
  for c in Box.Children do Collect(c, All, Widest, Lines, LastY);
end;

{ The text as laid out in 100 px, a | where each line starts. }
function Laid(const Css, Text: string; out Widest: Single; out Lines: Integer): string;
var p: THTMLParser; e: TLayoutEngine; cv: TByteCanvas; b: TLayoutBox; y: Single;
begin
  cv := TByteCanvas.Create(64, 64);
  p := THTMLParser.Create;
  e := TLayoutEngine.Create(cv, nil);
  try
    p.Parse('<body style="margin:0;font-size:10px"><div style="width:100px;' + Css + '">' + Text + '</div></body>');
    b := e.Build(p.Root, 400);
    try
      Result := ''; Widest := 0; Lines := 0; y := -1000;
      Collect(b, Result, Widest, Lines, y);
    finally b.Free; end;
  finally
    e.Free; p.Free; cv.Free;
  end;
end;

function Many(const Piece: string; N: Integer): string;
begin
  Result := '';
  while N > 0 do begin Result := Result + Piece; Dec(N); end;
end;

{ Each line holds whole Pieces only, and all of them are there. }
procedure Whole(const Css, Piece, What: string);
var got, rest: string; w: Single; n: Integer;
begin
  got := Laid(Css, Many(Piece, 12), w, n);
  rest := StringReplace(got, Piece, '', [rfReplaceAll]);
  Check((n > 1) and (w <= 100.5), Format('%s: %d lines, %.0f px wide', [What, n, w]));
  Check((StringReplace(rest, '|', '', [rfReplaceAll]) = '') and (Length(got) = 12 * Length(Piece) + n), What + ': none is cut in two');
end;

const
  Wrap = 'overflow-wrap:break-word;';
  Pre = 'white-space:pre-wrap;overflow-wrap:break-word;';
var
  w: Single; n: Integer; got: string;
begin
  Total := 0; Fails := 0;
  WriteLn('=== a long word goes on to the next line ===');
  Whole(Wrap, #$F0#$9F#$8D#$95, 'pizza');
  Whole(Wrap, #$E2#$9D#$A4#$EF#$B8#$8F, 'a heart with its colour');
  Whole(Wrap, #$F0#$9F#$91#$8D#$F0#$9F#$8F#$BD, 'a thumb with a skin tone');
  Whole(Wrap, #$F0#$9F#$87#$BF#$F0#$9F#$87#$A6, 'a flag of two letters');
  Whole(Wrap, #$F0#$9F#$91#$A9#$E2#$80#$8D#$F0#$9F#$92#$BB, 'a person at a computer, joined of two');
  Whole(Wrap, '1' + #$EF#$B8#$8F#$E2#$83#$A3, 'a key with a number');
  Whole(Wrap, 'e' + #$CC#$81, 'a letter with its accent apart');
  Whole(Wrap, #$E6#$97#$A5, 'Japanese');
  Whole(Pre, #$F0#$9F#$8D#$95, 'pizza in a code block');
  got := Laid(Pre, 'if  x:' + #10 + '  ' + Many('a', 50), w, n);
  Check((w <= 100.5) and (Pos('if  x:', got) > 0) and (Length(StringReplace(got, '|', '', [rfReplaceAll])) = 58), 'a code block keeps its spaces and its letters: ' + got);
  // and what shouldn't break doesn't
  Laid('', Many('a', 50), w, n);
  Check((n = 1) and (w > 200), 'without the rule a long word stays whole');
  Laid('white-space:pre;overflow-wrap:break-word;', Many('a', 50), w, n);
  Check((n = 1) and (w > 200), 'white-space:pre stays whole');
  got := Laid(Wrap, 'short words stay whole here', w, n);
  Check((Pos('short', got) > 0) and (Pos('words', got) > 0) and (Pos('whole', got) > 0) and (n = 2), 'words that fit are left alone: ' + got);
  got := Laid(Wrap, Many(#$F0#$9F, 30), w, n);
  Check((w <= 100.5) and (n > 1), 'bytes that are no text end as well');
  WriteLn(Total - Fails, '/', Total, ' assertions passed.');
  if Fails = 0 then WriteLn('ALL TESTS PASS')
  else begin WriteLn('FAILURES: ', Fails); Halt(1); end;
end.

program test_stacked_rows;
{ A flex item that holds parts under one another is as wide as the widest part,
  also when a part is a row of its own - not as wide as all of them side by side. }
{$mode delphi}{$H+}
uses SysUtils, Tina4RenderBackend, Tina4RasterCanvas, Tina4HTMLLayout, Tina4Events, Tina4Interact;

type
  TWatching = class(TTina4RasterCanvas)
  public
    Wide, Last: Single; Lines: Integer;
    procedure DrawText(X, Y: Single; const Text: string; FontSize: Single; Styles: TTina4FontStyles; Color: TTina4Color); override;
    procedure FillRect(X, Y, W, H: Single; Color: TTina4Color); override;
  end;

var Fails: Integer = 0; Total: Integer = 0; Canvas: TWatching;

procedure TWatching.DrawText(X, Y: Single; const Text: string; FontSize: Single; Styles: TTina4FontStyles; Color: TTina4Color);
begin
  if Abs(Y - Last) > 2 then begin Inc(Lines); Last := Y; end;
end;

procedure TWatching.FillRect(X, Y, W, H: Single; Color: TTina4Color);
begin
  if (Color and $FFFFFF) = $00FF00 then Wide := W;
end;

function W(const S: string): Single;
begin
  Result := Canvas.MeasureText(S, 16, []).Width;
end;

procedure Try_(const Inner: string; Want: Single; Lines: Integer; const What: string);
begin
  TinaSetHtml('<style>.row{display:flex;gap:10px}.col{display:flex;flex-direction:column}</style><body style="margin:0;font-size:16px"><div style="display:flex"><div style="background:#00ff00;padding:0 8px">' + Inner + '</div></div></body>');
  Canvas.Wide := 0; Canvas.Lines := 0; Canvas.Last := -99;
  TinaFrame(900, 300, 1);
  Inc(Total);
  if (Abs(Canvas.Wide - Want - 16) < 1.5) and (Canvas.Lines = Lines) then WriteLn('  ok   ', What)
  else begin Inc(Fails); WriteLn(Format('  FAIL %s: %.1f wide, expected %.1f; %d lines, expected %d', [What, Canvas.Wide, Want + 16, Canvas.Lines, Lines])); end;
end;

const Row = '<div class="row"><div>Heading</div><div>Show</div></div>';
      Long = 'A text that is a good deal longer than the row above it';
var r: Single;
begin
  Canvas := TWatching.Create(900, 300); TinaInit(Canvas);
  r := W('Heading') + W('Show') + 10;
  Try_('<div>Heading</div><div>' + Long + '</div>', W(Long), 2, 'two blocks');
  Try_(Row + '<div>' + Long + '</div>', W(Long), 2, 'a row, then a longer text');
  Try_(Row + '<div>Yes</div>', r, 2, 'a row, then a shorter text');
  Try_('<div>' + Row + '</div><div>Yes</div>', r, 2, 'a row inside a block');
  Try_(Row, r, 1, 'nothing but a row');
  Try_('<div class="row">' + Row + '<div>Then</div></div><div>Yes</div>', r + 10 + W('Then'), 2, 'a row inside a row');
  Try_('<div class="col"><div>Heading</div><div>' + Long + '</div></div><div>Yes</div>', W(Long), 3, 'a column');
  Try_('<div class="row"><div style="width:120px">Heading</div><div style="padding:0 5px;margin-left:3px">Show</div></div><div>Yes</div>', 120 + 10 + 13 + W('Show'), 2, 'a width, a padding and a margin of its own');
  Try_('<div class="row"><div>Heading</div><div style="display:none">Hidden</div></div><div>Yes</div>', W('Heading'), 2, 'one that is not shown');
  WriteLn(Total, ' checks, ', Fails, ' failed');
  Halt(Ord(Fails > 0));
end.

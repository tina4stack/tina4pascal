program test_field_layout;
{ A letter typed in a field lays out that field, not the whole page - and the
  picture is the same, text for text, as when the whole page is laid out again. }
{$mode delphi}{$H+}
uses SysUtils, Tina4RenderBackend, Tina4RasterCanvas, Tina4HTMLLayout, Tina4Events, Tina4Interact;

type
  TCounting = class(TTina4RasterCanvas)
  public
    Asked: Integer; Said: string;
    function MeasureText(const Text: string; FontSize: Single; Styles: TTina4FontStyles): TTina4TextMetrics; override;
    procedure DrawText(X, Y: Single; const Text: string; FontSize: Single; Styles: TTina4FontStyles; Color: TTina4Color); override;
    procedure FillRect(X, Y, W, H: Single; Color: TTina4Color); override;
  end;

var Fails: Integer = 0; Total: Integer = 0; Canvas: TCounting; page: string; i, whole: Integer;

function TCounting.MeasureText(const Text: string; FontSize: Single; Styles: TTina4FontStyles): TTina4TextMetrics;
begin
  Inc(Asked);
  Result := inherited MeasureText(Text, FontSize, Styles);
end;

procedure TCounting.DrawText(X, Y: Single; const Text: string; FontSize: Single; Styles: TTina4FontStyles; Color: TTina4Color);
begin
  Said := Said + Format('"%s" at %.2f,%.2f %x'#10, [Text, X, Y, Color]);
end;

procedure TCounting.FillRect(X, Y, W, H: Single; Color: TTina4Color);
begin                                    // the caret is one of these
  Said := Said + Format('%.1f x %.1f at %.2f,%.2f %x'#10, [W, H, X, Y, Color]);
end;

procedure Check(Cond: Boolean; const Msg: string);
begin
  Inc(Total);
  if Cond then WriteLn('  ok   ', Msg) else begin WriteLn('  FAIL ', Msg); Inc(Fails); end;
end;

function Shot: string;
begin
  Canvas.Said := ''; Tina4CaretVisible := True;
  TinaFrame(400, 300, 1);
  Result := Canvas.Said;
end;

{ The picture now, and the one after the whole page is laid out again. }
procedure Same(const What: string);
var quick, slow: string;
begin
  quick := Shot; TinaInvalidateLayout;
  slow := Shot;
  Check((quick = slow) and (Length(quick) > 40), What);
  if quick <> slow then WriteLn('--- quick'#10, quick, '--- whole'#10, slow);
end;

procedure Typed(const Id, Text: string);
var i: Integer;
begin
  for i := 1 to Length(Text) do TinaInsert(Text[i]);
  Same(Id + ' after "' + Text + '"');
end;

procedure TryField(const Style, Fields: string);
begin
  TinaSetHtml('<style>' + Style + '</style><body style="margin:0;font-size:16px">' + Fields + '</body>');
  Shot; TinaFocus('f'); Shot;
  Typed(Fields, 'one two three four five six seven eight nine ten eleven twelve');
  TinaKey(8); TinaCaret(tcmHome); Same('  and with the caret at the start');
  TinaCaret(tcmRight); TinaCaret(tcmRight); Same('  and two letters on');
  for i := 1 to 70 do TinaKey(127);
  Same('  and with all of it taken away');
end;

procedure Grow(const Args: string);
begin TinaSetAttr('f', 'rows', IntToStr(TinaLinesOf('f'))); end;

begin
  Canvas := TCounting.Create(400, 300);
  TinaInit(Canvas); RegisterAction('grow', Grow);
  WriteLn('=== a letter lays out its field, not the page ===');
  for i := 1 to 1500 do page := page + 'line ' + IntToStr(i) + '<br>';
  TinaSetHtml('<body><textarea id="f" rows="1" oninput="grow()"></textarea><div style="height:200px;overflow:auto">' + page + '</div></body>');
  Shot; TinaFocus('f'); Shot;
  Canvas.Asked := 0; TinaInvalidateLayout; Shot; whole := Canvas.Asked;
  Canvas.Asked := 0; TinaInsert('a'); Shot;
  Check(Canvas.Asked * 20 < whole, Format('a letter measures %d texts, the whole page %d', [Canvas.Asked, whole]));

  TryField('', '<input id="f"><p>below</p>');
  TryField('', '<input id="f" style="display:block"><p>below</p>');
  TryField('', '<input id="f" type="password" placeholder="Password" style="display:block;width:50%"><p>below</p>');
  TryField('', '<textarea id="f" rows="2" placeholder="Write"></textarea><p>below</p>');
  TryField('', '<textarea id="f" rows="2" style="display:block"></textarea><p>below</p>');
  TryField('', '<textarea id="f" rows="1" oninput="grow()" style="width:200px"></textarea><p>below</p>');
  TryField('', '<div style="display:flex;gap:8px"><textarea id="f" rows="2" style="flex:1"></textarea><button>Send</button></div><p>below</p>');
  TryField('', '<div style="display:flex;gap:8px;height:90px"><input id="f" style="flex:1"><button>Send</button></div><p>below</p>');
  TryField('', '<div style="display:grid;grid-template-columns:1fr 1fr"><input id="f"><input value="x"></div><p>below</p>');
  TryField('input[value="one"]{color:red;height:60px}', '<input id="f"><p>below</p>');
  WriteLn(Format('%d checks, %d failed', [Total, Fails]));
  Halt(Ord(Fails <> 0));
end.

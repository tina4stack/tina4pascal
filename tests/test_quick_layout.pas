program test_quick_layout;
{ A layout measures a box at every level around it. It works a style and a word out once, and the page comes out the same. }
{$mode delphi}{$H+}
uses SysUtils, Classes, Math, Tina4RenderBackend, Tina4RasterCanvas, Tina4HTMLDom, Tina4HTMLLayout, Tina4Interact;
var Fails: Integer = 0; Total: Integer = 0;

procedure Check(Cond: Boolean; const Msg: string);
begin
  Inc(Total);
  if Cond then WriteLn('  ok   ', Msg) else begin WriteLn('  FAIL ', Msg); Inc(Fails); end;
end;

type
  TCounting = class(TTina4RasterCanvas)
    Asked: Integer;
    function MeasureText(const Text: string; FontSize: Single; Styles: TTina4FontStyles): TTina4TextMetrics; override;
  end;

function TCounting.MeasureText(const Text: string; FontSize: Single; Styles: TTina4FontStyles): TTina4TextMetrics;
begin
  Inc(Asked);
  Result := inherited MeasureText(Text, FontSize, Styles);
end;

const Ids: array[0..6] of string = ('bar', 'side', 'main', 'talk', 'last', 'msg', 'btn');
function Page(const Last: string): string;
var i: Integer; s: string;
begin
  s := '';
  for i := 1 to 12 do s := s + '<div class="left"><div class="it"><div class="say">Answer number ' + IntToStr(i) + ' with <b>some</b> words</div><div class="cp">copy</div></div></div>';
  Result := '<html><head><style>.left{display:flex}.it{display:flex;gap:4px;max-width:80%}.say{padding:6px 1em;line-height:1.4em}.cp{width:calc(1% + 10px)}.b{padding:5px 1em}.b.p{font-weight:bold}</style></head>' +
    '<body style="margin:0;display:flex;flex-direction:column;height:100vh"><div id="bar" style="display:flex;gap:8px"><div class="b p">One</div><div class="b">Two</div></div>' +
    '<div id="page" style="flex:1;min-height:0;display:flex"><div id="side" style="width:150px;display:flex;flex-direction:column"><div class="b">New</div></div>' +
    '<div id="main" style="flex:1;display:flex;flex-direction:column"><div id="talk" style="flex:1;overflow-y:auto">' + s + '<div class="left"><div class="it"><div class="say" id="last">' + Last + '</div></div></div></div>' +
    '<div style="display:flex"><input id="msg" style="flex:1"><div id="btn" class="b p">Send</div></div></div></div></body></html>';
end;

function Boxes: string;
var i: Integer; x, y, w, h: Single;
begin
  Result := '';
  for i := 0 to High(Ids) do
  begin
    TinaRectOf(Ids[i], x, y, w, h);
    Result := Result + Format('%s %.3f %.3f %.3f %.3f; ', [Ids[i], x, y, w, h]);
  end;
end;

procedure Frame(W: Integer = 700); begin TinaFrame(W, 500, 1); end;
procedure Say(const S: string); begin TinaSetViewHtml('last', S); Frame; end;

function CountTags(T: THTMLTag): Integer;
var c: THTMLTag;
begin
  Result := 1;
  for c in T.Children do Inc(Result, CountTags(c));
end;

var c: TCounting; plain, quick: string; worked, afresh: Int64; asked: Integer; p: THTMLParser; tags: Integer;
begin
  p := THTMLParser.Create; p.Parse(Page('word')); tags := CountTags(p.Root); p.Free;
  c := TCounting.Create(700, 500);
  TinaInit(c);
  StyleMemoOff := True; TinaSetHtml(Page('one two')); Frame; StylesWorkedOut := 0; Say('one two three'); plain := Boxes; afresh := StylesWorkedOut;
  StyleMemoOff := False; TinaSetHtml(Page('one two')); Frame; StylesWorkedOut := 0; Say('one two three'); quick := Boxes; worked := StylesWorkedOut; c.Asked := 0; Say('one two three four'); asked := c.Asked;
  if plain <> quick then WriteLn(plain, #10, quick);
  Check(plain = quick, 'the page is the same');
  WriteLn('       ', tags, ' tags, ', afresh, ' styles without, ', worked, ' with, ', asked, ' texts measured');
  Check(worked <= 3 * tags, 'a style is worked out about once for a tag, however deep it is');
  Check((asked > 0) and (asked <= 6), 'only the words that are new are measured');

  // what changes between two layouts is seen
  TinaSetAttr('last', 'style', 'font-size:30px;padding:20px'); Frame; quick := Boxes;
  StyleMemoOff := True; TinaSetAttr('last', 'style', 'font-size:30px;padding:20px'); Frame; Check((quick = Boxes) and (quick <> plain), 'a new style is taken');
  StyleMemoOff := False; Frame(400); quick := Boxes; StyleMemoOff := True; Frame(401); Frame(400); Check(quick = Boxes, 'and a new width');
  StyleMemoOff := False;

  // what a text measures depends on more than the text
  c.Asked := 0;
  c.FontFamily := 'Aa'; c.Measure('w', 10, []); c.Measure('w', 10, []); Check(c.Asked = 1, 'the same is asked once');
  c.FontFamily := 'Bb'; c.Measure('w', 10, []); Check(c.Asked = 2, 'another family again');
  c.FontWeight := 700; c.Measure('w', 10, []); Check(c.Asked = 3, 'another weight');
  c.LetterSpacing := 2; c.Measure('w', 10, []); Check(c.Asked = 4, 'another spacing');
  c.Measure('w', 11, []); c.Measure('w', 11, [tfsBold]); Check(c.Asked = 6, 'another size and style');
  c.ForgetMeasures; c.Measure('w', 11, [tfsBold]); Check(c.Asked = 7, 'and once it was told to forget');

  WriteLn; if Fails = 0 then WriteLn('ALL ', Total, ' PASS') else WriteLn(Fails, ' of ', Total, ' FAILED');
  Halt(Ord(Fails <> 0));
end.

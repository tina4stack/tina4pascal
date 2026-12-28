program test_textedit;
{ Writing in a field the way a person does: accents, arrows, paste, Enter, a
  line that wraps. And a scrolled list stays where it was when the page changes. }
{$mode delphi}{$H+}
uses SysUtils, fpjson, jsonparser, Tina4RenderBackend, Tina4RasterCanvas, Tina4Events, Tina4Interact, Tina4Builtins;

const E2 = #$C3#$A9;   // é
var Fails: Integer = 0; Total: Integer = 0; Sent: string = ''; Edits: Integer = 0; Ticks: Integer = 0;
    Canvas: TTina4RasterCanvas; x, y, w, h, top: Single; i: Integer; s: string;

procedure Check(Cond: Boolean; const Msg: string);
begin
  Inc(Total);
  if Cond then WriteLn('  ok   ', Msg) else begin WriteLn('  FAIL ', Msg); Inc(Fails); end;
end;
procedure Send(const Args: string); begin Sent := Sent + '<' + TinaAttr('msg', 'value') + '>'; end;
procedure Edited(const Args: string); begin Inc(Edits); end;
function Tick: Boolean; begin Inc(Ticks); Result := Ticks = 2; end;
function Picker: string; begin Result := '/tmp/a file.txt'; end;
function FolderPicker: string; begin Result := '/tmp/a folder'; end;
procedure Frame; begin TinaFrame(400, 300, 1); end;
procedure TapAt(px, py: Single); begin TinaTouch(0, px, py); TinaTouch(1, px, py); Frame; end;
procedure TapId(const Id: string);
begin Check(TinaRectOf(Id, x, y, w, h), Id + ' is on the page'); TapAt(x + w - 6, y + h / 2); end;

begin
  Canvas := TTina4RasterCanvas.Create(400, 300);
  TinaInit(Canvas);
  RegisterAction('send', Send); RegisterAction('edited', Edited);
  TinaSetHtml('<body style="margin:0;font-size:16px">' +
    '<input id="msg" onenter="send()" oninput="edited()" style="display:block;width:200px">' +
    '<textarea id="area" rows="3" onenter="send()" style="display:block;width:200px"></textarea>' +
    '<div id="list" style="height:60px;overflow:auto"><div id="in"><div style="height:400px">rows</div></div></div>' +
    '<p id="other">x</p></body>');
  Frame;

  TapId('msg');
  TinaInsert('caf' + E2);
  Check(TinaAttr('msg', 'value') = 'caf' + E2, 'text goes in whole');
  Check(Edits = 1, 'and is one edit, not one a byte');
  TinaKey(8);
  Check(TinaAttr('msg', 'value') = 'caf', 'backspace takes a whole letter');
  TinaInsert(E2 + 's');
  TinaCaret(tcmLeft); TinaCaret(tcmLeft); TinaKey(8);
  Check(TinaAttr('msg', 'value') = 'ca' + E2 + 's', 'the arrows move over letters, and backspace works there');
  TinaKey(127);
  Check(TinaAttr('msg', 'value') = 'cas', 'delete takes the letter after');
  TinaCaret(tcmHome); TinaInsert('1'); TinaCaret(tcmEnd); TinaKey(Ord('9'));
  Check(TinaAttr('msg', 'value') = '1cas9', 'start and end of the line');
  TinaCaret(tcmRight); TinaCaret(tcmRight); TinaKey(127);
  Check(TinaAttr('msg', 'value') = '1cas9', 'nothing past the end');
  TinaCaret(tcmHome); TinaCaret(tcmLeft); TinaKey(8);
  Check(TinaAttr('msg', 'value') = '1cas9', 'nothing before the start');
  TinaKey(10);
  Check((Sent = '<1cas9>') and (TinaAttr('msg', 'value') = '1cas9'), 'Enter calls onenter');
  TinaInsert('a'#13#10'b'#9'c');
  Check(TinaAttr('msg', 'value') = 'a b c1cas9', 'a one-line field keeps pasted lines on its line');

  // a click puts the caret under the pointer
  TinaSetValue('msg', 'WWWWWWWW'); Frame;
  TinaRectOf('msg', x, y, w, h);
  TapAt(x + 1, y + h / 2); TinaInsert('i');
  Check(TinaAttr('msg', 'value') = 'iWWWWWWWW', 'a click at the front writes at the front');

  // a long line in a one-line field: the end is in view while writing there
  TinaSetValue('msg', StringOfChar('W', 60)); TinaCaret(tcmEnd); Frame;
  TapAt(x + w - 8, y + h / 2); TinaInsert('i');
  Check(Copy(TinaAttr('msg', 'value'), 55, 99) = 'WWWWWWi', 'a long line follows the caret');

  // several lines
  Sent := '';
  TapId('area');
  TinaInsert('one'#10'two');
  Check(TinaAttr('area', 'value') = 'one'#10'two', 'an area keeps its lines');
  TinaCaret(tcmUp); TinaInsert('!');
  Check(TinaAttr('area', 'value') = 'one!'#10'two', 'up goes to the line above');
  TinaCaret(tcmDown); TinaCaret(tcmHome); TinaInsert('>');
  Check(TinaAttr('area', 'value') = 'one!'#10'>two', 'down, and the start of that line');
  TinaKey(10);
  Check((Sent <> '') and (TinaAttr('area', 'value') = 'one!'#10'>two'), 'Enter sends when the area says so');
  TinaKey(13);
  Check(TinaAttr('area', 'value') = 'one!'#10'>'#10'two', 'Shift+Enter makes a line');
  s := ''; for i := 1 to 40 do s := s + 'word ';
  TinaSetValue('area', s); TinaCaret(tcmEnd); Frame;
  Check(TinaLinesOf('area') > 4, 'a long line wraps');
  TinaCaret(tcmUp); TinaInsert('#');
  i := Pos('#', TinaAttr('area', 'value'));
  Check((i > 100) and (i < Length(s)), 'up goes to the wrapped line above');

  TinaRectOf('area', x, y, w, h); top := h; TinaSetAttr('area', 'rows', '6'); TinaRectOf('area', x, y, w, h);
  Check(h > top + 20, 'the program can give it more lines');

  // a scrolled list
  TinaRectOf('list', x, y, w, h);
  TinaScrollBy(x + 5, y + 5, 0, -120); Frame;
  top := TinaScrollTop('list');
  Check(top = 120, 'the list scrolls');
  TinaSetViewHtml('other', 'changed'); Frame;
  Check(TinaScrollTop('list') = top, 'and stays there when something else changes');
  TinaSetViewHtml('in', '<div style="height:100px">less</div>'); Frame;
  Check(Abs(TinaScrollTop('list') - 40) < 0.01, 'a shorter list ends at its end');
  TinaSetViewHtml('in', '<div style="height:900px">more</div>'); TinaScrollToEnd('list'); Frame;
  Check(Abs(TinaScrollTop('list') - 840) < 0.01, 'asked to, it goes to its end');
  Check(TinaAtEnd('list'), 'and says it is there');
  TinaSetViewHtml('other', '<div id="small" style="height:40px;overflow-y:auto"><div style="height:200px">s</div></div>'); Frame;
  TinaSetViewHtml('in', '<div style="height:1000px">more</div>');
  TinaScrollToEnd('list'); TinaScrollToEnd('small'); Frame;
  Check(TinaAtEnd('list') and TinaAtEnd('small') and (Abs(TinaScrollTop('small') - 160) < 0.01), 'two of them can be sent there at once');
  TinaSetViewHtml('other', 'changed'); TinaSetViewHtml('in', '<div style="height:900px">more</div>'); Frame;
  TinaScrollBy(x + 5, y + 5, 0, 200); Frame;
  Check(not TinaAtEnd('list'), 'and that it is not, after scrolling up');
  TinaSetViewHtml('list', '<div id="in">new</div>'); Frame;
  Check(TinaScrollTop('list') = 0, 'a list that no longer scrolls is at its top');

  // hooks for the program
  OnAppTick(Tick);
  Check(not FireAppTick and FireAppTick, 'a tick says when to draw again');
  Check(Tina4PickFile = '', 'no picker: nothing is chosen');
  Tina4SetPickFileHandler(Picker);
  Check(Tina4PickFile = '/tmp/a file.txt', 'a picked file comes back');
  Check(Tina4PickFolder = '', 'no folder picker: nothing is chosen');
  Tina4SetPickFolderHandler(FolderPicker);
  Check(Tina4PickFolder = '/tmp/a folder', 'a picked folder comes back, and the file picker is left alone');
  Check(Tina4PickFile = '/tmp/a file.txt', 'as it was');
  // an area with a height of its own shows as many lines as fit, and scrolls
  TinaSetHtml('<body style="margin:0"><textarea id="tall" style="display:block;width:200px;height:88px;box-sizing:border-box;padding:2px;border:0;line-height:20px;font-size:14px"></textarea></body>'); Frame;
  s := ''; for i := 1 to 30 do s := s + 'L' + IntToStr(i) + #10;
  TinaBlurInput; TinaSetValue('tall', s); Frame;
  TinaRectOf('tall', x, y, w, h);
  Check(Abs(h - 88) < 0.01, 'an area keeps the height it was given');
  TapAt(x + 3, y + 6); TinaInsert('*');
  Check(Copy(TinaAttr('tall', 'value'), 1, 4) = '*L1'#10, 'a new text is shown from its start');
  TinaScrollBy(x + 5, y + 5, 0, -200); Frame;
  TapAt(x + 3, y + 6); TinaInsert('*');
  Check(Pos('*L11'#10, TinaAttr('tall', 'value')) > 0, 'the wheel scrolls it: ten lines on');
  TapAt(x + 3, y + 66); TinaInsert('+');
  Check(Pos('+L14'#10, TinaAttr('tall', 'value')) > 0, 'and it stays there while it is written in');
  TinaScrollBy(x + 5, y + 5, 0, 5000); Frame; TinaCaret(tcmDown); TinaCaret(tcmHome); TinaInsert('=');
  Check(Pos('=L15'#10, TinaAttr('tall', 'value')) > 0, 'an arrow goes on from the caret, not from what was in view');
  TinaScrollBy(x + 5, y + 5, 0, -5000); Frame; TapAt(x + 3, y + 46); TinaInsert('-');
  Check(Pos('-L30'#10, TinaAttr('tall', 'value')) > 0, 'it stops at its last line');
  WriteLn; if Fails = 0 then WriteLn('ALL ', Total, ' PASS') else WriteLn(Fails, ' of ', Total, ' FAILED');
  Halt(Ord(Fails <> 0));
end.

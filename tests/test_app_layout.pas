program test_app_layout;
{ The layout of an ordinary app window: a bar on top, a list that scrolls in what is left, a field that keeps the
  caret while other parts of the page change. }
{$mode delphi}{$H+}
uses SysUtils, Math, Tina4RenderBackend, Tina4RasterCanvas, Tina4Interact, Tina4Events, Tina4Builtins;
var Fails: Integer = 0; Total: Integer = 0; x, y, w, h, x2, y2, w2, h2: Single; s: string; i: Integer;

procedure Check(Cond: Boolean; const Msg: string);
begin
  Inc(Total);
  if Cond then WriteLn('  ok   ', Msg) else begin WriteLn('  FAIL ', Msg); Inc(Fails); end;
end;
var Taps: Integer = 0;
procedure Tapped(const A: string); begin Inc(Taps); end;
procedure Frame; begin TinaFrame(600, 400, 1); end;

begin
  TinaInit(TTina4RasterCanvas.Create(600, 400));
  s := '';
  for i := 1 to 40 do s := s + '<div style="height:30px">row</div>';
  TinaSetHtml('<body style="margin:0;font-size:16px">' +
    '<div style="display:flex;gap:8px;width:600px"><div id="a" style="margin-right:20px">Name</div><div id="g" style="flex:1"></div>' +
    '<div id="z" style="padding:4px 10px">Last</div></div>' +
    '<div id="col" style="display:flex;flex-direction:column;height:300px">' +
    '<div id="list" style="flex:1;overflow-y:auto;margin-bottom:10px">' + s + '</div>' +
    '<div id="line" style="display:flex;gap:10px"><input id="msg" style="flex:1"><div id="wrap"><div id="btn" style="padding:5px 20px;border:1px solid #000">Send</div></div>' +
    '<div id="next">Next</div></div></div></body>');
  Frame;
  TinaRectOf('z', x, y, w, h);
  Check(Abs(x + w - 600) < 0.6, 'a margin in the bar does not push its last item out');
  TinaRectOf('btn', x, y, w, h); TinaRectOf('next', x2, y2, w2, h2);
  Check(w >= TTina4RasterCanvas.Create(1, 1).MeasureText('Send', 16, []).Width + 42 - 0.6, 'a padded box inside a flex item keeps its padding');
  Check(x + w <= x2 + 0.6, 'and does not run into the next one');

  TinaRectOf('line', x2, y2, w2, h2); TinaRectOf('list', x, y, w, h); TinaRectOf('col', x2, x2, w2, w2);
  Check(Abs(h - (300 - 10 - h2)) < 1, 'the list takes what is left and no more');
  TinaScrollToEnd('list'); Frame;
  Check(Abs(TinaScrollTop('list') - (1200 - h)) < 1, 'and its rows scroll to the last one');

  TinaSetViewHtml('g', ''); TinaSetViewHtml('z', '<img id="pic" src="nothing.png" style="height:36px">'); Frame;
  TinaRectOf('pic', x, y, w, h);
  Check((h = 36) and (w > 10), 'a picture given only a height has a width too');
  TinaSetViewHtml('z', '<div>One line</div><div><div>and another one</div></div>'); Frame;
  TinaRectOf('z', x, y, w, h);
  Check(Abs(w - 20 - TTina4RasterCanvas.Create(1, 1).MeasureText('and another one', 16, []).Width) < 2, 'lines under one another make it as wide as the widest');
  TinaSetViewHtml('z', 'Last'); Frame;

  RegisterAction('t.tapped', Tapped);
  TinaSetViewHtml('z', '<div style="user-select:text"><div id="tap" onclick="t.tapped()">Tap me</div></div>'); Frame;
  TinaRectOf('tap', x, y, w, h);
  TinaTouch(0, x + 5, y + 5); TinaTouch(1, x + 5, y + 5);
  Check(Taps = 1, 'a tap on a link inside text that can be selected is a tap');
  TinaTouch(0, x + 2, y + 5); TinaTouch(2, x + 40, y + 5); TinaTouch(1, x + 40, y + 5);
  Check(Taps = 1, 'and a drag over it selects');
  TinaSetViewHtml('z', 'Last'); Frame;

  TinaFocus('msg'); TinaInsert('ab');
  TinaSetViewHtml('list', '<div>other</div>');
  TinaInsert('c');
  Check(TinaAttr('msg', 'value') = 'abc', 'the field keeps the caret when another part changes');
  TinaSetViewHtml('line', '<div>gone</div>');
  TinaInsert('d'); Frame;
  Check(TinaWantsKeyboard = 0, 'and lets go when it is itself replaced');
  // a list at the side of a page: both columns are as tall as the row, and their own lists scroll
  s := '';
  for i := 1 to 40 do s := s + '<div style="height:30px">row</div>';
  TinaSetHtml('<body style="margin:0;display:flex;flex-direction:column;height:100vh"><div id="bar" style="height:50px">Bar</div>' +
    '<div id="page" style="flex:1;min-height:0;overflow:hidden;display:flex">' +
    '<div id="side" style="width:150px;display:flex;flex-direction:column"><div id="top" style="height:20px">Top</div><div id="few" style="flex:1;overflow-y:auto">one</div></div>' +
    '<div id="main" style="flex:1;margin-left:10px;display:flex;flex-direction:column"><div id="talk" style="flex:1;overflow-y:auto">' + s + '</div><div id="ask" style="height:40px">Ask</div></div></div></body>');
  Frame;
  TinaRectOf('side', x, y, w, h); TinaRectOf('few', x2, y2, w2, h2);
  Check((Abs(h - 350) < 1) and (Abs(h2 - 330) < 1), 'a short column in a row grows to the height of the row, and its list with it');
  TinaRectOf('ask', x, y, w, h); TinaRectOf('talk', x2, y2, w2, h2);
  Check((Abs(y + h - 400) < 1) and (Abs(h2 - 310) < 1), 'a long one stays that height, and what is under its list stays in sight');
  Check((Abs(x - 160) < 1) and (Abs(w - 440) < 1), 'and it keeps its margin and its width');
  TinaScrollToEnd('talk'); Frame;
  Check(Abs(TinaScrollTop('talk') - (1200 - 310)) < 1, 'and its rows scroll to the last one');

  WriteLn; if Fails = 0 then WriteLn('ALL ', Total, ' PASS') else WriteLn(Fails, ' of ', Total, ' FAILED');
  Halt(Ord(Fails <> 0));
end.

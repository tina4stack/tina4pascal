program clipboard_app;
{ A window that copies something as soon as it is up and writes the same to `said`.
  tests/cli/test_clipboard.sh reads it back with another program. }
{$mode delphi}{$H+}
uses SysUtils, Classes, Tina4RenderBackend, Tina4Interact, Tina4Events, Tina4App;
var said: string; i: Integer; done: Boolean = False;

function Tick: Boolean;
var f: TFileStream;
begin
  Result := False;
  if done then Exit;
  done := True;
  if not Tina4SetClipboard(said) then Exit;
  f := TFileStream.Create('said', fmCreate); f.WriteBuffer(said[1], Length(said)); f.Free;
end;

var page: TStringList;
begin
  said := 'Caf'#195#169' '#226#128#156'd'#195#169'j'#195#160#226#128#157' 65 '#195#151' 906 '#226#130#172' '#240#159#152#128;
  if ParamStr(1) = 'long' then for i := 1 to 14 do said := said + #10 + said;
  page := TStringList.Create; page.Text := '<p>copied</p>'; page.SaveToFile('page.html'); page.Free;
  OnAppTick(Tick);
  RunApp('clipboard', '.', 'page.html', '{}', '', 300, 100);
end.

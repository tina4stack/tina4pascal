program test_clipboard;
{ Copied text arrives letter for letter in other programs, and nothing of it is
  left on the disk. On a Mac `pbcopy` is looked up on the PATH, so test_clipboard.sh
  sends it to a pasteboard nobody uses; on Windows it is read back from the clipboard. }
{$mode delphi}{$H+}
uses SysUtils, Classes{$IFDEF WINDOWS}, Windows{$ENDIF}, Tina4LinkOpen;

var said{$IFDEF WINDOWS}, got{$ENDIF}: string; i: Integer;
{$IFDEF WINDOWS}
function Held: string;
var h: THandle; p: PWideChar;
begin
  Result := '';
  if not OpenClipboard(0) then Exit;
  h := GetClipboardData(CF_UNICODETEXT);
  if h <> 0 then begin p := PWideChar(GlobalLock(h)); if p <> nil then Result := UTF8Encode(UnicodeString(p)); GlobalUnlock(h); end;
  CloseClipboard;
end;
{$ENDIF}
begin
  said := 'Caf'#195#169' '#226#128#156'd'#195#169'j'#195#160#226#128#157' 65 '#195#151' 906 '#226#130#172' '#240#159#152#128;
  if ParamStr(1) = 'long' then for i := 1 to 14 do said := said + #10 + said;     // over 500 KB
  Tina4SetClipboardText(said);
  if FileExists(GetTempDir + 'tina4-clip.txt') then begin WriteLn('  FAIL the text was left in a file'); Halt(1); end;
  {$IFDEF WINDOWS}
  got := StringReplace(Held, #13#10, #10, [rfReplaceAll]);       // byte by byte: `<>` would first convert one encoding to the other
  if (Length(got) <> Length(said)) or (CompareByte(got[1], said[1], Length(said)) <> 0) then
  begin WriteLn('  FAIL the clipboard holds something else: ', Length(got), ' bytes, not ', Length(said)); Halt(1); end;
  WriteLn('  ok   the clipboard holds it');
  {$ELSE}
  Write(said);
  {$ENDIF}
end.

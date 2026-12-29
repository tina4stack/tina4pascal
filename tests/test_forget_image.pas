program test_forget_image;
{ A picture an app is done with gives its memory back, and one that is still on
  the page is opened again. }
{$mode delphi}{$H+}
uses SysUtils, Classes, Tina4RenderBackend, Tina4RasterCanvas, Tina4Interact;

const
  SOLID_DATA: array[0..37] of Byte = (
    82,73,70,70,30,0,0,0,87,69,66,80,86,80,56,76,17,0,0,0,
    47,7,192,1,0,7,80,153,34,23,170,255,129,136,232,127,0,0);

type
  TWatching = class(TTina4RasterCanvas)
  public
    Drawn: Integer;
    procedure DrawImage(Handle: Integer; X, Y, W, H: Single); override;
  end;

var Fails: Integer = 0; Canvas: TWatching; a, b: string; first, again: Integer; w, h: Single;

procedure TWatching.DrawImage(Handle: Integer; X, Y, W, H: Single);
var iw, ih: Single;
begin
  if ImageSize(Handle, iw, ih) then Inc(Drawn);
end;

procedure Check(Cond: Boolean; const Msg: string);
begin
  if Cond then WriteLn('  ok   ', Msg) else begin WriteLn('  FAIL ', Msg); Inc(Fails); end;
end;

function Picture(const Name: string): string;
var f: TFileStream;
begin
  Result := IncludeTrailingPathDelimiter(GetTempDir(False)) + Name;
  f := TFileStream.Create(Result, fmCreate);
  f.WriteBuffer(SOLID_DATA, SizeOf(SOLID_DATA)); f.Free;
end;

function Frame: Integer;
begin
  Canvas.Drawn := 0; TinaFrame(300, 200, 1); Result := Canvas.Drawn;
end;

begin
  a := Picture('forget-a.webp'); b := Picture('forget-b.webp');
  Canvas := TWatching.Create(300, 200); TinaInit(Canvas);
  first := Canvas.LoadImage(a);
  Check((first >= 0) and Canvas.ImageSize(first, w, h), 'a picture is opened');
  Check(Canvas.LoadImage(a) = first, 'and kept for the next time');
  Canvas.ForgetImage(a);
  Check(not Canvas.ImageSize(first, w, h), 'forgotten, its handle holds nothing');
  Canvas.DrawImage(first, 0, 0, 10, 10);
  again := Canvas.LoadImage(a);
  Check((again >= 0) and (again <> first) and Canvas.ImageSize(again, w, h), 'it can be opened again');
  Canvas.ForgetImage(a); Canvas.ForgetImage(a); Canvas.ForgetImage(''); Canvas.ForgetImage('nothere.webp');
  Check(Canvas.LoadImage(b) >= 0, 'twice, nothing, or one that was never there does no harm');
  TinaSetHtml('<img src="' + a + '" style="width:20px;height:20px"><img src="' + b + '" style="width:20px;height:20px">');
  Check(Frame = 2, 'two pictures on a page');
  TinaForgetImage(a);
  Check(Frame = 2, 'one that is still on the page is opened again');
  DeleteFile(a); TinaForgetImage(a);
  Check(Frame = 1, 'and is gone when its file is');
  DeleteFile(b);
  if Fails > 0 then begin WriteLn(Fails, ' failed'); Halt(1); end;
end.

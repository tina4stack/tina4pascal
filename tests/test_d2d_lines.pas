program test_d2d_lines;
{ Windows only: lines drawn by the Direct2D canvas have to arrive on the screen.
  A real window is painted and read back from the desktop. The headless snapshots
  use the GDI+ canvas, so they can't see a fault in this one.
  A filled square is drawn too: when that can't be read back, the test says so
  instead of blaming the lines. }
{$mode delphi}{$H+}
uses Windows, SysUtils, Tina4RenderBackend, Tina4ShellWinD2D;

const
  SIZE = 200; WHITE_ = TTina4Color($FFFFFFFF); BLACK_ = TTina4Color($FF000000);

var
  wnd: HWND; failed: Integer = 0;

function Proc(h: HWND; m: UINT; w: WPARAM; l: LPARAM): LRESULT; stdcall;
begin
  if m = WM_ERASEBKGND then Exit(1);
  Result := DefWindowProcW(h, m, w, l);
end;

procedure Pump;
var m: TMsg;
begin
  while PeekMessageW(m, 0, 0, 0, PM_REMOVE) do begin TranslateMessage(m); DispatchMessageW(m); end;
end;

var
  seen: array[0..SIZE - 1, 0..SIZE - 1] of Cardinal;

{ The window as the desktop shows it, in one copy: asking for single pixels takes a
  refresh of the screen each. }
procedure Look;
var dc, mem: HDC; bmp: HBITMAP; old: HGDIOBJ; info: BITMAPINFO;
begin
  FillChar(info, SizeOf(info), 0);
  info.bmiHeader.biSize := SizeOf(info.bmiHeader);
  info.bmiHeader.biWidth := SIZE; info.bmiHeader.biHeight := -SIZE;
  info.bmiHeader.biPlanes := 1; info.bmiHeader.biBitCount := 32;
  dc := GetDC(0); mem := CreateCompatibleDC(dc); bmp := CreateCompatibleBitmap(dc, SIZE, SIZE);
  old := SelectObject(mem, bmp);
  BitBlt(mem, 0, 0, SIZE, SIZE, dc, 100, 100, SRCCOPY);
  SelectObject(mem, old);
  GetDIBits(dc, bmp, 0, SIZE, @seen, info, DIB_RGB_COLORS);
  DeleteObject(bmp); DeleteDC(mem); ReleaseDC(0, dc);
end;

{ dark pixels in a part of it }
function Dark(X0, Y0, X1, Y1: Integer): Integer;
var x, y: Integer;
begin
  Result := 0;
  for y := Y0 to Y1 - 1 do
    for x := X0 to X1 - 1 do
      if (seen[y, x] and $FF) < 100 then Inc(Result);
end;

procedure Check(const What: string; Got, Low, High: Integer);
begin
  if (Got >= Low) and (Got <= High) then WriteLn('ok   ', What, ' (', Got, ' dark pixels)')
  else begin WriteLn('FAIL ', What, ': ', Got, ' dark pixels, expected ', Low, ' to ', High); Inc(failed); end;
end;

var
  wc: WNDCLASSW; cv: TD2DCanvas; pts: TTina4PointArray; i: Integer;
begin
  FillChar(wc, SizeOf(wc), 0);
  wc.lpfnWndProc := @Proc; wc.hInstance := HInstance; wc.lpszClassName := 'D2DLines';
  RegisterClassW(wc);
  wnd := CreateWindowExW(WS_EX_TOPMOST or WS_EX_TOOLWINDOW, 'D2DLines', '', WS_POPUP, 100, 100, SIZE, SIZE, 0, 0, HInstance, nil);
  ShowWindow(wnd, SW_SHOWNOACTIVATE); UpdateWindow(wnd);
  cv := TD2DCanvas.Create(wnd);
  if not cv.Available then begin WriteLn('FAIL no Direct2D on this machine'); Halt(1); end;
  SetLength(pts, 3);
  pts[0].X := 120; pts[0].Y := 120; pts[1].X := 180; pts[1].Y := 120; pts[2].X := 180; pts[2].Y := 180;
  for i := 1 to 10 do
  begin
    cv.BeginFrame;
    cv.FillRect(0, 0, SIZE, SIZE, WHITE_);
    cv.FillRect(20, 20, 40, 40, BLACK_);                 // the control
    cv.DrawLine(20, 140, 80, 140, 4, BLACK_);            // one line
    cv.StrokePolyline(pts, 4, BLACK_, False);            // a corner
    cv.EndFrame;
    Pump; Sleep(50);
  end;
  Look;
  Check('the window can be read back', Dark(20, 20, 60, 60), 1500, 1600);
  if failed > 0 then Halt(1);
  Check('a line is where it was drawn', Dark(20, 130, 80, 150), 200, 320);
  Check('a corner of two lines is where it was drawn', Dark(115, 115, 185, 185), 400, 620);
  Check('nothing is drawn anywhere else', Dark(0, 0, SIZE, SIZE) - Dark(20, 20, 60, 60) - Dark(20, 130, 80, 150) - Dark(115, 115, 185, 185), 0, 20);
  cv.Free; DestroyWindow(wnd);
  if failed > 0 then Halt(1);
  WriteLn('ALL OK');
end.

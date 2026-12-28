program test_sse_post;
{ TTina4SSE with POST: a real socket server on this machine sends an event
  stream in awkwardly cut chunks. What the page would see must not depend on
  where the network cut it, and Close must not wait for a server that is quiet. }
{$mode delphi}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  SysUtils, Classes, ssockets, Tina4SSE;

type
  TReply = (rpChunked, rpError, rpQuiet);

  TServe = class(TThread)
    Server: TInetServer; Reply: TReply; Request: string; ClientLeft: Boolean;
    procedure Got(Sender: TObject; Data: TSocketStream);
    procedure Execute; override;
  end;

  TSeen = class
    Datas: TStringList; Done: Integer; Status: Integer; Error: string;
    procedure Event(const EventName, Data, Id: string);
    procedure Finished(Status_: Integer; const Error_: string);
  end;

var Fails: Integer = 0; Total: Integer = 0;

procedure Check(Cond: Boolean; const Msg: string);
begin
  Inc(Total);
  if Cond then WriteLn('  ok   ', Msg) else begin WriteLn('  FAIL ', Msg); Inc(Fails); end;
end;

procedure TServe.Execute;
begin
  try Server.StartAccepting; except end;
end;

procedure TServe.Got(Sender: TObject; Data: TSocketStream);
var b: array[0..1023] of Char; n, want, p, i: Integer; s: string;
  procedure Say(const S: string); begin Data.WriteBuffer(S[1], Length(S)); end;
  procedure Chunk(const S: string); begin Say(LowerCase(IntToHex(Length(S), 1)) + #13#10 + S + #13#10); end;
begin
  Request := ''; want := MaxInt;
  while Length(Request) < want do
  begin
    n := Data.Read(b, SizeOf(b)); if n <= 0 then Break;
    SetString(s, PChar(@b[0]), n); Request := Request + s;
    p := Pos(#13#10#13#10, Request);
    if (p > 0) and (want = MaxInt) then
    begin
      i := Pos('content-length: ', LowerCase(Request));
      if i = 0 then want := p + 3
      else want := p + 3 + StrToInt(Trim(Copy(Request, i + 16, Pos(#13#10, Copy(Request, i + 16, 99)) - 1)));
    end;
  end;
  case Reply of
    rpChunked:
      begin
        Say('HTTP/1.1 200 OK'#13#10'Content-Type: text/event-stream'#13#10'Transfer-Encoding: chunked'#13#10#13#10);
        Chunk('data: caf' + #$C3); Sleep(30);
        Chunk(#$A9#10); Chunk(#10'da'); Sleep(30);
        s := 'e'#13#10'ta: second'#10#10 + #13#10;           // the size line itself arrives in pieces
        s := LowerCase(IntToHex(Length('ta: second'#10#10), 1)) + #13#10'ta: second'#10#10#13#10;
        for i := 1 to Length(s) do begin Say(s[i]); Sleep(1); end;
        Say('0'#13#10#13#10);
      end;
    rpError:
      Say('HTTP/1.1 400 Bad Request'#13#10'Content-Length: 17'#13#10#13#10'{"error":"too m"}');
    rpQuiet:
      begin
        Say('HTTP/1.1 200 OK'#13#10'Content-Type: text/event-stream'#13#10'Transfer-Encoding: chunked'#13#10#13#10);
        Chunk('data: first'#10#10);
        ClientLeft := Data.Read(b, 1) <= 0;                    // says nothing more; waits for the client to go
      end;
  end;
  Data.Free;
end;

procedure TSeen.Event(const EventName, Data, Id: string); begin Datas.Add(Data); end;
procedure TSeen.Finished(Status_: Integer; const Error_: string); begin Inc(Done); Status := Status_; Error := Error_; end;

var srv: TServe; seen: TSeen; sse: TTina4SSE; port: Integer; t: QWord;

procedure Ask(Reply: TReply);
begin
  srv := TServe.Create(True); srv.Reply := Reply;
  Inc(port);
  srv.Server := TInetServer.Create('127.0.0.1', port); srv.Server.ReuseAddress := True;
  srv.Server.OnConnect := srv.Got; srv.Server.Listen; srv.Start;
  seen := TSeen.Create; seen.Datas := TStringList.Create;
  sse := TTina4SSE.Create('http://127.0.0.1:' + IntToStr(port) + '/chat');
  sse.OnEvent := seen.Event; sse.OnDone := seen.Finished;
  sse.Headers := 'Authorization: Bearer k';
  sse.Post('{"stream":true}', 'application/json');
end;

procedure WaitFor(Events, Dones: Integer);
var t0: QWord;
begin
  t0 := GetTickCount64;
  while ((seen.Datas.Count < Events) or (seen.Done < Dones)) and (GetTickCount64 - t0 < 5000) do begin sse.Drain; Sleep(5); end;
end;

begin
  Randomize; port := 20000 + Random(20000);
  WriteLn('=== event streams over POST ===');
  Ask(rpChunked); WaitFor(2, 1);
  Check(Pos('POST /chat HTTP/1.1'#13#10, srv.Request) = 1, 'asks with POST');
  Check(Pos('Authorization: Bearer k'#13#10, srv.Request) > 0, 'sends its own headers');
  Check(Copy(srv.Request, Length(srv.Request) - 14, 15) = '{"stream":true}', 'sends the body whole');
  Check((seen.Datas.Count = 2) and (seen.Datas[0] = 'caf'#$C3#$A9) and (seen.Datas[1] = 'second'), 'events are whole however the chunks were cut');
  Check((seen.Done = 1) and (seen.Status = 200) and (seen.Error = ''), 'says once that it ended');
  Sleep(700); sse.Drain;
  Check((seen.Done = 1) and (seen.Datas.Count = 2), 'a POST is never sent again by itself');
  sse.Free;

  Ask(rpError); WaitFor(0, 1);
  Check((seen.Status = 400) and (seen.Error = '{"error":"too m"}') and (seen.Datas.Count = 0), 'a refusal comes back with what the server said');
  sse.Free;

  Ask(rpQuiet); WaitFor(1, 0);
  Check(seen.Datas.Count = 1, 'an event is there before the reply ends');
  t := GetTickCount64; sse.Close;
  Check(GetTickCount64 - t < 1000, 'Close does not wait for a quiet server');
  Sleep(200);
  Check(srv.ClientLeft, 'and the server sees the client go');
  sse.Free;

  sse := TTina4SSE.Create('http://127.0.0.1:1/chat'); seen.Done := 0; sse.OnDone := seen.Finished;
  sse.Post('{}', 'application/json'); WaitFor(0, 1);
  Check((seen.Done = 1) and (seen.Status = 0) and (seen.Error <> ''), 'no server: said, not waited for');
  sse.Free;

  WriteLn; if Fails = 0 then WriteLn('ALL ', Total, ' PASS') else WriteLn(Fails, ' of ', Total, ' FAILED');
  Halt(Ord(Fails <> 0));
end.

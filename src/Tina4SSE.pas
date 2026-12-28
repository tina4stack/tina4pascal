unit Tina4SSE;

{ Server-Sent Events client for the Tina4 native data layer.

  SSE is a long-lived HTTP GET whose body streams `event:`/`data:`/`id:` lines
  (text/event-stream). This unit has two pieces:

    • TSSEParser — the pure line-protocol state machine (no I/O). Feed it bytes;
      it fires OnEvent(name, data, id) once per blank-line-terminated block.
      Fully deterministic and unit-tested.

    • TTina4SSE — a worker thread (FPC ssockets) that opens the stream and feeds
      the parser, queueing each event thread-safely. The UI thread calls Drain
      (from the shell ticker) to fire OnEvent on itself, so handlers may touch
      the DOM and repaint. Auto-reconnect honours `retry:` and Last-Event-ID.

  v1 is plaintext http:// (portable on every FPC target via ssockets). https://
  (TLS) is a follow-up — reuse each shell's OS stack or openssl.

  Post() asks with a body instead (a chat API's streamed reply). It is sent once
  and never repeated by itself, and OnDone says when it ended and how. }

{$mode delphi}{$H+}

interface

uses
  SysUtils, Classes, SyncObjs, sockets, ssockets, sslsockets, opensslsockets;

type
  { fired once per SSE event; EventName defaults to 'message' }
  TSSEEventProc = procedure(const EventName, Data, Id: string) of object;

  { pure line-protocol parser — no sockets, unit-testable }
  TSSEParser = class
  private
    FBuf: string;            // bytes not yet split into a complete line
    FEvent, FData, FId: string;
    FHasData: Boolean;
    procedure HandleLine(const Line: string);
    procedure Dispatch;
  public
    OnEvent: TSSEEventProc;
    LastId: string;
    RetryMs: Integer;
    procedure Feed(const Chunk: string);   // push raw bytes; fires OnEvent inline
    procedure Reset;
  end;

  { undoes HTTP's chunked transfer coding; bytes may be fed in any pieces }
  TChunkedDecoder = class
  private
    FLine: string;       // a size line (or the CRLF after a chunk) not whole yet
    FLeft: Integer;      // bytes of the current chunk still to come
    FInData: Boolean;
  public
    Finished: Boolean;   // the last (empty) chunk was seen
    function Feed(const Raw: string): string;
  end;

  { fired once when a Post ended: the HTTP status (0: no connection), and what
    went wrong ('' when nothing did; the server's own words when it refused) }
  TSSEDoneProc = procedure(Status: Integer; const Error: string) of object;

  TTina4SSE = class;

  TSSEThread = class(TThread)
  private
    FOwner: TTina4SSE;
  protected
    procedure Execute; override;
  public
    constructor Create(AOwner: TTina4SSE);
  end;

  { queued (name,data,id) waiting for the UI thread to fire it }
  TSSEQueued = record EventName, Data, Id: string; Done: Boolean; Status: Integer; end;

  TTina4SSE = class
  private
    FUrl, FHost, FPath: string;
    FPort: Word;
    FSecure: Boolean;            // https:// → wrap the socket in TLS
    FThread: TSSEThread;
    FLock: TCriticalSection;
    FQueue: array of TSSEQueued;
    FLastId: string;
    FStop: Boolean;
    FPost: Boolean;              // one POST, no reconnecting
    FBody, FContentType: string;
    FSock: TInetSocket;          // the open connection, under FLock, so Close can end it
    procedure Hold(Sock: TInetSocket);
    procedure EnqueueDone(Status: Integer; const Error: string);
    procedure Enqueue(const EventName, Data, Id: string);
  public
    OnEvent: TSSEEventProc;    // fired on the UI thread from Drain
    OnDone: TSSEDoneProc;      // Post only; fired on the UI thread from Drain
    Headers: string;           // more request headers, one "Name: Value" a line
    constructor Create(const Url: string);
    destructor Destroy; override;
    procedure Open;
    { Ask with a body and stream the reply. Sent once, never repeated. }
    procedure Post(const Body, ContentType: string);
    procedure Close;           // ends the connection at once
    { UI thread: fire queued events on OnEvent. Call from the shell ticker. }
    procedure Drain;
    property Host: string read FHost;
    property Path: string read FPath;
    property Port: Word read FPort;
  end;

{ Split a URL into host/port/path. Returns False if not http://. }
function ParseHttpUrl(const Url: string; out Host: string; out Port: Word; out Path: string): Boolean;

implementation

function ParseHttpUrl(const Url: string; out Host: string; out Port: Word; out Path: string): Boolean;
var s, hostport: string; p: Integer;
begin
  Result := False; Host := ''; Port := 80; Path := '/';
  s := Url;
  if LowerCase(Copy(s, 1, 7)) = 'http://' then Delete(s, 1, 7)
  else if LowerCase(Copy(s, 1, 8)) = 'https://' then begin Delete(s, 1, 8); Port := 443; end
  else Exit;
  p := Pos('/', s);
  if p > 0 then begin hostport := Copy(s, 1, p - 1); Path := Copy(s, p, MaxInt); end
  else begin hostport := s; Path := '/'; end;
  p := Pos(':', hostport);
  if p > 0 then
  begin
    Host := Copy(hostport, 1, p - 1);
    Port := StrToIntDef(Copy(hostport, p + 1, MaxInt), Port);
  end
  else Host := hostport;
  Result := Host <> '';
end;

{ ---- TSSEParser --------------------------------------------------------- }

procedure TSSEParser.Reset;
begin
  FBuf := ''; FEvent := ''; FData := ''; FId := ''; FHasData := False;
end;

procedure TSSEParser.Dispatch;
var name, data: string;
begin
  if not FHasData then
  begin
    // a lone `id:` with no data still updates LastId but emits nothing
    FEvent := ''; Exit;
  end;
  if FEvent <> '' then name := FEvent else name := 'message';
  data := FData;
  if (data <> '') and (data[Length(data)] = #10) then Delete(data, Length(data), 1);
  if Assigned(OnEvent) then OnEvent(name, data, LastId);
  FEvent := ''; FData := ''; FHasData := False;
end;

procedure TSSEParser.HandleLine(const Line: string);
var field, value: string; c: Integer;
begin
  if Line = '' then begin Dispatch; Exit; end;       // blank line ends an event
  if Line[1] = ':' then Exit;                          // comment
  c := Pos(':', Line);
  if c = 0 then begin field := Line; value := ''; end
  else
  begin
    field := Copy(Line, 1, c - 1);
    value := Copy(Line, c + 1, MaxInt);
    if (value <> '') and (value[1] = ' ') then Delete(value, 1, 1);  // one leading space
  end;
  if field = 'event' then FEvent := value
  else if field = 'data' then begin FData := FData + value + #10; FHasData := True; end
  else if field = 'id' then begin FId := value; LastId := value; end
  else if field = 'retry' then RetryMs := StrToIntDef(value, RetryMs);
end;

procedure TSSEParser.Feed(const Chunk: string);
var i: Integer; line: string;
begin
  FBuf := FBuf + Chunk;
  // process complete lines (handle \n, \r\n and bare \r)
  i := 1;
  while i <= Length(FBuf) do
  begin
    if (FBuf[i] = #10) or (FBuf[i] = #13) then
    begin
      line := Copy(FBuf, 1, i - 1);
      // consume the newline (and a paired \n after \r)
      if (FBuf[i] = #13) and (i < Length(FBuf)) and (FBuf[i + 1] = #10) then Inc(i);
      Delete(FBuf, 1, i);
      HandleLine(line);
      i := 1;
    end
    else Inc(i);
  end;
end;

{ ---- TChunkedDecoder ---------------------------------------------------- }

function TChunkedDecoder.Feed(const Raw: string): string;
var i, n, p: Integer; size: string;
begin
  Result := ''; i := 1;
  while (i <= Length(Raw)) and not Finished do
    if FInData then
    begin
      n := Length(Raw) - i + 1; if n > FLeft then n := FLeft;
      Result := Result + Copy(Raw, i, n);
      Inc(i, n); Dec(FLeft, n);
      if FLeft = 0 then FInData := False;
    end
    else
    begin
      if Raw[i] = #10 then
      begin
        size := Trim(FLine); FLine := '';
        p := Pos(';', size); if p > 0 then size := Trim(Copy(size, 1, p - 1));   // chunk extensions
        if size <> '' then                                   // '' is the CRLF that ends a chunk
        begin
          FLeft := StrToIntDef('$' + size, 0);
          if FLeft = 0 then Finished := True else FInData := True;
        end;
      end
      else FLine := FLine + Raw[i];
      Inc(i);
    end;
end;

{ ---- TSSEThread (worker) ------------------------------------------------ }

constructor TSSEThread.Create(AOwner: TTina4SSE);
begin
  FOwner := AOwner;
  FreeOnTerminate := False;
  inherited Create(False);
end;

function HeaderOf(const Head, Name: string): string;   // '' when it isn't there
var p, q: Integer; h: string;
begin
  Result := '';
  h := #13#10 + Head + #13#10;
  p := Pos(#13#10 + LowerCase(Name) + ':', LowerCase(h));
  if p = 0 then Exit;
  Inc(p, Length(Name) + 3);
  q := p; while h[q] <> #13 do Inc(q);
  Result := Trim(Copy(h, p, q - p));
end;

procedure TSSEThread.Execute;
var
  sock: TInetSocket; parser: TSSEParser; req, chunk: string;
  buf: array[0..4095] of Byte; n, i, headerEnd: Integer; raw, head, said, wrong, line: string; inBody: Boolean;
  retry, status, want: Integer; chunks: TChunkedDecoder; lines: TStringList;
begin
  parser := TSSEParser.Create;
  parser.OnEvent := FOwner.Enqueue;   // (name,data,id) -> owner queue
  parser.RetryMs := 3000;
  try
    while not FOwner.FStop do
    begin
      inBody := False; raw := ''; said := ''; wrong := ''; status := 0; want := -1;
      sock := nil; chunks := nil;
      try
        try
          if FOwner.FSecure then
            sock := TInetSocket.Create(FOwner.FHost, FOwner.FPort,
                      TSSLSocketHandler.GetDefaultHandlerClass.Create)   // TLS (needs OpenSSL)
          else
            sock := TInetSocket.Create(FOwner.FHost, FOwner.FPort);
        except
          on E: Exception do begin sock := nil; wrong := E.Message; end;
        end;
        if sock <> nil then
        try
          FOwner.Hold(sock);
          if FOwner.FPost then req := 'POST ' else req := 'GET ';
          req := req + FOwner.FPath + ' HTTP/1.1'#13#10 +
                 'Host: ' + FOwner.FHost + #13#10 +
                 'Accept: text/event-stream'#13#10 +
                 'Cache-Control: no-cache'#13#10;
          if FOwner.FLastId <> '' then req := req + 'Last-Event-ID: ' + FOwner.FLastId + #13#10;
          lines := TStringList.Create;
          try
            lines.Text := FOwner.Headers;
            for i := 0 to lines.Count - 1 do
            begin line := Trim(lines[i]); if line <> '' then req := req + line + #13#10; end;
          finally lines.Free; end;
          if FOwner.FPost then
            req := req + 'Content-Type: ' + FOwner.FContentType + #13#10 +
                   'Content-Length: ' + IntToStr(Length(FOwner.FBody)) + #13#10 +
                   'Connection: close'#13#10#13#10 + FOwner.FBody
          else
            req := req + 'Connection: keep-alive'#13#10#13#10;
          sock.WriteBuffer(req[1], Length(req));
          while not FOwner.FStop do
          begin
            n := sock.Read(buf, SizeOf(buf));
            if n <= 0 then Break;              // server closed / error → reconnect
            SetString(chunk, PAnsiChar(@buf[0]), n);
            if not inBody then
            begin
              raw := raw + chunk;
              headerEnd := Pos(#13#10#13#10, raw);
              if headerEnd = 0 then Continue;
              inBody := True;
              head := Copy(raw, 1, headerEnd - 1);
              chunk := Copy(raw, headerEnd + 4, MaxInt);
              raw := '';
              status := StrToIntDef(Copy(head, Pos(' ', head) + 1, 3), 0);
              if Pos('chunked', LowerCase(HeaderOf(head, 'Transfer-Encoding'))) > 0 then
                chunks := TChunkedDecoder.Create
              else
                want := StrToIntDef(HeaderOf(head, 'Content-Length'), -1);
            end;
            if want >= 0 then Dec(want, Length(chunk));
            if chunks <> nil then chunk := chunks.Feed(chunk);
            if FOwner.FPost and (status div 100 <> 2) then said := said + chunk
            else parser.Feed(chunk);
            if (want = 0) or ((chunks <> nil) and chunks.Finished) then Break;   // the whole reply is here
          end;
          if FOwner.FPost and not FOwner.FStop then
            if status = 0 then wrong := 'the server closed the connection'
            else if status div 100 <> 2 then
            begin wrong := said; if wrong = '' then wrong := 'HTTP ' + IntToStr(status); end
            else if ((chunks <> nil) and not chunks.Finished) or (want > 0) then
              wrong := 'the connection was lost before the reply ended';
        except
          on E: Exception do wrong := E.Message;
        end;
      finally
        chunks.Free;
        FOwner.Hold(nil);
        if sock <> nil then sock.Free;
      end;
      if FOwner.FPost then
      begin
        if not FOwner.FStop then FOwner.EnqueueDone(status, wrong);
        Break;                                 // a POST is asked once
      end;
      if FOwner.FStop then Break;
      parser.FBuf := '';                       // half a line from the old connection isn't part of the new one
      // reconnect after the retry interval (Last-Event-ID carried in FOwner)
      FOwner.FLastId := parser.LastId;
      retry := parser.RetryMs; if retry < 500 then retry := 500;
      i := 0;
      while (i < retry) and (not FOwner.FStop) do begin Sleep(50); Inc(i, 50); end;
    end;
  finally
    parser.Free;
  end;
end;

{ ---- TTina4SSE ---------------------------------------------------------- }

constructor TTina4SSE.Create(const Url: string);
begin
  FUrl := Url;
  ParseHttpUrl(Url, FHost, FPort, FPath);
  FSecure := LowerCase(Copy(Trim(Url), 1, 6)) = 'https:';
  FLock := TCriticalSection.Create;
end;

destructor TTina4SSE.Destroy;
begin
  Close;
  FLock.Free;
  inherited Destroy;
end;

procedure TTina4SSE.Enqueue(const EventName, Data, Id: string);
var n: Integer;
begin
  FLock.Enter;
  try
    n := Length(FQueue); SetLength(FQueue, n + 1);
    FQueue[n].EventName := EventName; FQueue[n].Data := Data; FQueue[n].Id := Id;
    FQueue[n].Done := False;
  finally
    FLock.Leave;
  end;
end;

procedure TTina4SSE.EnqueueDone(Status: Integer; const Error: string);
var n: Integer;
begin
  FLock.Enter;
  try
    n := Length(FQueue); SetLength(FQueue, n + 1);
    FQueue[n].Done := True; FQueue[n].Status := Status; FQueue[n].Data := Error;
  finally
    FLock.Leave;
  end;
end;

{ Remember the open connection, or forget it before it is freed. }
procedure TTina4SSE.Hold(Sock: TInetSocket);
begin
  FLock.Enter;
  try
    FSock := Sock;
    if FStop and (Sock <> nil) then fpShutdown(Sock.Handle, 2);
  finally FLock.Leave; end;
end;

procedure TTina4SSE.Post(const Body, ContentType: string);
begin
  Close;
  FPost := True; FBody := Body; FContentType := ContentType;
  Open;
end;

procedure TTina4SSE.Open;
begin
  if FThread <> nil then Exit;
  FStop := False;
  FThread := TSSEThread.Create(Self);
end;

procedure TTina4SSE.Close;
begin
  FStop := True;
  // a reader waiting on a quiet server wakes when its connection is shut
  FLock.Enter;
  try if FSock <> nil then fpShutdown(FSock.Handle, 2); finally FLock.Leave; end;
  if FThread <> nil then
  begin
    FThread.WaitFor;
    FThread.Free;
    FThread := nil;
  end;
end;

procedure TTina4SSE.Drain;
var items: array of TSSEQueued; i: Integer;
begin
  FLock.Enter;
  try
    items := FQueue; FQueue := nil;
  finally
    FLock.Leave;
  end;
  for i := 0 to High(items) do
    if items[i].Done then begin if Assigned(OnDone) then OnDone(items[i].Status, items[i].Data); end
    else if Assigned(OnEvent) then OnEvent(items[i].EventName, items[i].Data, items[i].Id);
end;

end.

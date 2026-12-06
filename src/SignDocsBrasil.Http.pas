unit SignDocsBrasil.Http;

{$I signdocsbrasil.inc}

{ SignDocs Brasil - SDK Lazarus / Free Pascal
  Transporte HTTP e politica de novas tentativas.

  ISignDocsBrasilTransport e a unica porta de saida para a rede. O padrao,
  TSignDocsBrasilFPHttpTransport, usa TFPHTTPClient (fphttpclient) com TLS via
  opensslsockets. No Windows, as DLLs do OpenSSL (libssl-3-x64.dll e
  libcrypto-3-x64.dll, ou as 1.1) precisam estar ao lado do .exe ou no PATH.
  Os testes trocam o transporte por um falso, sem rede.

  Um TFPHTTPClient novo e criado a cada requisicao: o transporte nao guarda
  estado e pode ser usado por varias threads ao mesmo tempo. }

interface

uses
  SysUtils;

type
  TSignDocsBrasilHeader = record
    Name: string;
    Value: string;
  end;

  TSignDocsBrasilHeaders = TArray<TSignDocsBrasilHeader>;

  TSignDocsBrasilHttpRequest = record
    Method: string;
    Url: string;
    Headers: TSignDocsBrasilHeaders;
    Body: TBytes;
    { Tempo limite de conexao e de leitura, em milissegundos (0 = padrao). }
    TimeoutMs: Integer;
    procedure AddHeader(const AName, AValue: string);
    function HeaderValue(const AName: string): string;
    function HasHeader(const AName: string): Boolean;
  end;

  TSignDocsBrasilHttpResponse = record
    StatusCode: Integer;
    Body: TBytes;
    ContentType: string;
    RetryAfter: string;
    function BodyAsString: string;
    { Corpo como UTF-8, sem passar pela code page do programa (que no Windows
      costuma ser a 1252 e perderia caracteres fora dela). }
    function BodyAsUtf8: UTF8String;
    function IsSuccess: Boolean;
  end;

  ISignDocsBrasilTransport = interface
    ['{8A1E6C3D-2B4F-4E7A-9C5D-0F1B2A3C4D5E}']
    { Envia a requisicao e devolve a resposta, qualquer que seja o status HTTP.
      Falhas de rede levantam ESignDocsBrasilConnectionError. }
    function Send(const ARequest: TSignDocsBrasilHttpRequest): TSignDocsBrasilHttpResponse;
  end;

  TSignDocsBrasilFPHttpTransport = class(TInterfacedObject, ISignDocsBrasilTransport)
  public
    function Send(const ARequest: TSignDocsBrasilHttpRequest): TSignDocsBrasilHttpResponse;
  end;

  { Funcao de espera entre tentativas. Os testes trocam por uma que nao espera. }
  TSignDocsBrasilSleepProc = procedure(AMilliseconds: Integer);

  TSignDocsBrasilRetry = class
  public
    { 429, 502, 503 e 504. }
    class function IsRetryableStatus(AStatus: Integer): Boolean; static;
    { Retry-After em segundos, limitado a 0..60. Formato de data HTTP vira 0. }
    class function ParseRetryAfter(const AValue: string): Integer; static;
    { Espera antes da nova tentativa AAttempt (0, 1, 2...): Retry-After quando
      houver; senao 2^AAttempt segundos + ate 1 s aleatorio, no maximo 30 s. }
    class function DelayMs(AAttempt, ARetryAfterSeconds: Integer): Integer; static;
  end;

{ Espera com SysUtils.Sleep. }
procedure SignDocsBrasilDefaultSleep(AMilliseconds: Integer);

{ O FPC 3.2.2 so conhece o OpenSSL ate a versao 1.1 pelo nome: no Windows
  procura libssl-1_1(-x64).dll e no Linux libssl.so (link que so existe com o
  pacote de desenvolvimento) ou libssl.so.1.1. Esta rotina, chamada na
  inicializacao da unit, aponta para o OpenSSL 3 (libssl-3(-x64).dll /
  libssl.so.3) quando a versao esperada nao existe e a 3 existe. Pode ser
  chamada de novo sem efeito. }
procedure SignDocsBrasilPrepareOpenSSL;

implementation

uses
  Classes, dynlibs, openssl, fphttpclient, opensslsockets, SignDocsBrasil.Errors, SignDocsBrasil.Utils;

{ TSignDocsBrasilHttpRequest }

procedure TSignDocsBrasilHttpRequest.AddHeader(const AName, AValue: string);
var
  I: Integer;
begin
  for I := 0 to High(Headers) do
    if SameText(Headers[I].Name, AName) then
    begin
      Headers[I].Value := AValue;
      Exit;
    end;
  SetLength(Headers, Length(Headers) + 1);
  Headers[High(Headers)].Name := AName;
  Headers[High(Headers)].Value := AValue;
end;

function TSignDocsBrasilHttpRequest.HeaderValue(const AName: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to High(Headers) do
    if SameText(Headers[I].Name, AName) then
      Exit(Headers[I].Value);
end;

function TSignDocsBrasilHttpRequest.HasHeader(const AName: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to High(Headers) do
    if SameText(Headers[I].Name, AName) then
      Exit(True);
end;

{ TSignDocsBrasilHttpResponse }

function TSignDocsBrasilHttpResponse.BodyAsString: string;
begin
  Result := SignDocsBrasilUtf8String(Body);
end;

function TSignDocsBrasilHttpResponse.BodyAsUtf8: UTF8String;
begin
  SetLength(Result, Length(Body));
  if Length(Body) > 0 then
    Move(Body[0], Result[1], Length(Body));
end;

function TSignDocsBrasilHttpResponse.IsSuccess: Boolean;
begin
  Result := (StatusCode >= 200) and (StatusCode < 300);
end;

{ TSignDocsBrasilFPHttpTransport }

function TSignDocsBrasilFPHttpTransport.Send(
  const ARequest: TSignDocsBrasilHttpRequest): TSignDocsBrasilHttpResponse;
var
  C: TFPHTTPClient;
  ReqStream: TBytesStream;
  RespStream: TBytesStream;
  I: Integer;
  LMethod: string;
begin
  Result := Default(TSignDocsBrasilHttpResponse);
  LMethod := UpperCase(ARequest.Method);
  C := TFPHTTPClient.Create(nil);
  ReqStream := nil;
  RespStream := TBytesStream.Create;
  try
    C.KeepConnection := False;
    C.AllowRedirect := True;
    if ARequest.TimeoutMs > 0 then
    begin
      C.ConnectTimeout := ARequest.TimeoutMs;
      C.IOTimeout := ARequest.TimeoutMs;
    end;
    for I := 0 to High(ARequest.Headers) do
      C.AddHeader(ARequest.Headers[I].Name, ARequest.Headers[I].Value);
    if Length(ARequest.Body) > 0 then
    begin
      ReqStream := TBytesStream.Create(ARequest.Body);
      C.RequestBody := ReqStream;
    end
    else if (LMethod = 'POST') or (LMethod = 'PUT') or (LMethod = 'PATCH') then
      // Sem corpo: alguns intermediarios exigem Content-Length (411).
      C.AddHeader('Content-Length', '0');
    try
      C.HTTPMethod(LMethod, ARequest.Url, RespStream, []);
    except
      on E: ESignDocsBrasilError do
        raise;
      on E: Exception do
        raise ESignDocsBrasilConnectionError.CreateFmt(
          'Falha de rede ao chamar %s %s: %s (%s)',
          [LMethod, ARequest.Url, E.Message, E.ClassName]);
    end;
    Result.StatusCode := C.ResponseStatusCode;
    Result.ContentType := C.GetHeader(C.ResponseHeaders, 'Content-Type');
    Result.RetryAfter := C.GetHeader(C.ResponseHeaders, 'Retry-After');
    Result.Body := Copy(RespStream.Bytes, 0, RespStream.Size);
  finally
    C.RequestBody := nil;
    ReqStream.Free;
    RespStream.Free;
    C.Free;
  end;
end;

{ TSignDocsBrasilRetry }

class function TSignDocsBrasilRetry.IsRetryableStatus(AStatus: Integer): Boolean;
begin
  Result := (AStatus = 429) or (AStatus = 502) or (AStatus = 503) or (AStatus = 504);
end;

class function TSignDocsBrasilRetry.ParseRetryAfter(const AValue: string): Integer;
begin
  Result := StrToIntDef(Trim(AValue), 0);
  if Result < 0 then
    Result := 0;
  if Result > 60 then
    Result := 60;
end;

class function TSignDocsBrasilRetry.DelayMs(AAttempt, ARetryAfterSeconds: Integer): Integer;
var
  LBase: Int64;
begin
  if ARetryAfterSeconds > 0 then
    Exit(ARetryAfterSeconds * 1000);
  if AAttempt > 5 then
    AAttempt := 5;
  LBase := (Int64(1) shl AAttempt) * 1000 + Random(1000);
  if LBase > 30000 then
    LBase := 30000;
  Result := Integer(LBase);
end;

procedure SignDocsBrasilDefaultSleep(AMilliseconds: Integer);
begin
  if AMilliseconds > 0 then
    Sleep(AMilliseconds);
end;

function LibraryExists(const AName: string): Boolean;
var
  H: TLibHandle;
begin
  H := SafeLoadLibrary(AName);
  Result := H <> NilHandle;
  if Result then
    UnloadLibrary(H);
end;

procedure SignDocsBrasilPrepareOpenSSL;
begin
{$IFDEF WINDOWS}
  {$IFDEF WIN64}
  if (not LibraryExists('libcrypto-1_1-x64.dll')) and LibraryExists('libcrypto-3-x64.dll') then
  begin
    DLLUtilName2 := 'libcrypto-3-x64.dll';
    DLLSSLName3 := 'libssl-3-x64.dll';
  end;
  {$ELSE}
  if (not LibraryExists('libcrypto-1_1.dll')) and LibraryExists('libcrypto-3.dll') then
  begin
    DLLUtilName2 := 'libcrypto-3.dll';
    DLLSSLName3 := 'libssl-3.dll';
  end;
  {$ENDIF}
{$ELSE}
  {$IFDEF LINUX}
  if (DLLVersions[1] = '') and (not LibraryExists('libssl.so')) and
    (not LibraryExists('libssl.so.1.1')) and LibraryExists('libssl.so.3') then
    DLLVersions[1] := '.3';
  {$ENDIF}
{$ENDIF}
end;

initialization
  if RandSeed = 0 then
    Randomize;
  SignDocsBrasilPrepareOpenSSL;

end.

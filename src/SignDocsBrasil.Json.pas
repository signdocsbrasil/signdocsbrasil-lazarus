unit SignDocsBrasil.Json;

{$I signdocsbrasil.inc}

{ SignDocs Brasil - SDK Lazarus / Free Pascal
  Acesso ao JSON das respostas (sobre fpjson).

  ISignDocsBrasilJson embrulha um TJSONObject e o libera sozinho quando a
  ultima referencia a interface sai de escopo (contagem de referencias). Os
  registros de resultado do SDK guardam a resposta completa no campo Raw
  (ISignDocsBrasilJson): use-o para ler campos que nao viraram campo tipado.

  Propriedade da memoria:
  - Raw.Obj devolve o TJSONObject interno EMPRESTADO: nao chame Free nele e
    nao o use depois que a ultima referencia ao ISignDocsBrasilJson sumir.
    Para guardar uma copia sua, use Raw.Obj.Clone (e libere a copia).
  - GetObject/GetObjects devolvem novas interfaces que mantem o documento
    inteiro vivo; podem ser guardadas a vontade. }

interface

uses
  SysUtils, fpjson;

type
  ISignDocsBrasilJson = interface
    ['{4C0E2B7A-9D31-4F5E-8B6A-1F2D3C4B5A69}']
    function GetObj: TJSONObject;
    { True quando o campo existe e nao e null. }
    function Has(const AName: string): Boolean;
    function GetString(const AName: string; const ADefault: string = ''): string;
    function GetInteger(const AName: string; ADefault: Int64 = 0): Int64;
    function GetBoolean(const AName: string; ADefault: Boolean = False): Boolean;
    { Objeto aninhado; nil quando ausente ou de outro tipo. }
    function GetObject(const AName: string): ISignDocsBrasilJson;
    { Lista de objetos; vazia quando ausente. }
    function GetObjects(const AName: string): TArray<ISignDocsBrasilJson>;
    { Lista de textos; vazia quando ausente. }
    function GetStrings(const AName: string): TArray<string>;
    { JSON compacto do objeto. }
    function ToJsonString: string;
    property Obj: TJSONObject read GetObj;
  end;

  TSignDocsBrasilJson = class(TInterfacedObject, ISignDocsBrasilJson)
  private
    FObj: TJSONObject;
    FOwnsObj: Boolean;
    FRoot: ISignDocsBrasilJson;
    function Find(const AName: string): TJSONData;
  public
    { Assume a posse de AObj (libera no destrutor). }
    constructor CreateOwned(AObj: TJSONObject);
    { AObj pertence a ARoot; ARoot fica vivo enquanto esta instancia existir. }
    constructor CreateBorrowed(AObj: TJSONObject; const ARoot: ISignDocsBrasilJson);
    destructor Destroy; override;
    function GetObj: TJSONObject;
    function Has(const AName: string): Boolean;
    function GetString(const AName: string; const ADefault: string = ''): string;
    function GetInteger(const AName: string; ADefault: Int64 = 0): Int64;
    function GetBoolean(const AName: string; ADefault: Boolean = False): Boolean;
    function GetObject(const AName: string): ISignDocsBrasilJson;
    function GetObjects(const AName: string): TArray<ISignDocsBrasilJson>;
    function GetStrings(const AName: string): TArray<string>;
    function ToJsonString: string;
  end;

{ Interpreta um texto JSON (UTF-8) que deve ser um objeto. Levanta
  ESignDocsBrasilError se nao for. }
function SignDocsBrasilParseJson(const AText: RawByteString): ISignDocsBrasilJson;

{ Embrulha um TJSONObject ja criado; a interface passa a ser a dona dele. }
function SignDocsBrasilWrapJson(AObj: TJSONObject): ISignDocsBrasilJson;

{ JSON compacto (sem espacos) de um objeto, em UTF-8. }
function SignDocsBrasilJsonToString(AObj: TJSONData): string;

{ Auxiliares de montagem: so adicionam o par quando o valor nao esta vazio. }
procedure SignDocsBrasilAddString(AObj: TJSONObject; const AName, AValue: string);
procedure SignDocsBrasilAddInteger(AObj: TJSONObject; const AName: string; AValue: Int64);
procedure SignDocsBrasilAddStringArray(AObj: TJSONObject; const AName: string;
  const AValues: TArray<string>);

implementation

uses
  jsonparser, SignDocsBrasil.Errors, SignDocsBrasil.Utils;

{ TSignDocsBrasilJson }

constructor TSignDocsBrasilJson.CreateOwned(AObj: TJSONObject);
begin
  inherited Create;
  FObj := AObj;
  FOwnsObj := True;
end;

constructor TSignDocsBrasilJson.CreateBorrowed(AObj: TJSONObject; const ARoot: ISignDocsBrasilJson);
begin
  inherited Create;
  FObj := AObj;
  FOwnsObj := False;
  FRoot := ARoot;
end;

destructor TSignDocsBrasilJson.Destroy;
begin
  if FOwnsObj then
    FObj.Free;
  FRoot := nil;
  inherited Destroy;
end;

function TSignDocsBrasilJson.Find(const AName: string): TJSONData;
begin
  Result := nil;
  if FObj <> nil then
    Result := FObj.Find(AName);
end;

function TSignDocsBrasilJson.GetObj: TJSONObject;
begin
  Result := FObj;
end;

function TSignDocsBrasilJson.Has(const AName: string): Boolean;
var
  V: TJSONData;
begin
  V := Find(AName);
  Result := (V <> nil) and (V.JSONType <> jtNull);
end;

function TSignDocsBrasilJson.GetString(const AName: string; const ADefault: string): string;
var
  V: TJSONData;
begin
  V := Find(AName);
  if V = nil then
    Exit(ADefault);
  case V.JSONType of
    jtString, jtNumber, jtBoolean: Result := V.AsString;
  else
    Result := ADefault;
  end;
end;

function TSignDocsBrasilJson.GetInteger(const AName: string; ADefault: Int64): Int64;
var
  V: TJSONData;
begin
  V := Find(AName);
  if V = nil then
    Exit(ADefault);
  case V.JSONType of
    jtNumber: Result := V.AsInt64;
    jtString: Result := StrToInt64Def(V.AsString, ADefault);
  else
    Result := ADefault;
  end;
end;

function TSignDocsBrasilJson.GetBoolean(const AName: string; ADefault: Boolean): Boolean;
var
  V: TJSONData;
begin
  V := Find(AName);
  if (V <> nil) and (V.JSONType = jtBoolean) then
    Result := V.AsBoolean
  else
    Result := ADefault;
end;

function TSignDocsBrasilJson.GetObject(const AName: string): ISignDocsBrasilJson;
var
  V: TJSONData;
  LRoot: ISignDocsBrasilJson;
begin
  Result := nil;
  V := Find(AName);
  if (V <> nil) and (V.JSONType = jtObject) then
  begin
    if FRoot <> nil then LRoot := FRoot else LRoot := Self;
    Result := TSignDocsBrasilJson.CreateBorrowed(TJSONObject(V), LRoot);
  end;
end;

function TSignDocsBrasilJson.GetObjects(const AName: string): TArray<ISignDocsBrasilJson>;
var
  V: TJSONData;
  A: TJSONArray;
  I, N: Integer;
  LRoot: ISignDocsBrasilJson;
begin
  Result := nil;
  V := Find(AName);
  if (V = nil) or (V.JSONType <> jtArray) then
    Exit;
  if FRoot <> nil then LRoot := FRoot else LRoot := Self;
  A := TJSONArray(V);
  SetLength(Result, A.Count);
  N := 0;
  for I := 0 to A.Count - 1 do
    if A.Items[I].JSONType = jtObject then
    begin
      Result[N] := TSignDocsBrasilJson.CreateBorrowed(TJSONObject(A.Items[I]), LRoot);
      Inc(N);
    end;
  SetLength(Result, N);
end;

function TSignDocsBrasilJson.GetStrings(const AName: string): TArray<string>;
var
  V: TJSONData;
  A: TJSONArray;
  I, N: Integer;
begin
  Result := nil;
  V := Find(AName);
  if (V = nil) or (V.JSONType <> jtArray) then
    Exit;
  A := TJSONArray(V);
  SetLength(Result, A.Count);
  N := 0;
  for I := 0 to A.Count - 1 do
    if A.Items[I].JSONType = jtString then
    begin
      Result[N] := A.Items[I].AsString;
      Inc(N);
    end;
  SetLength(Result, N);
end;

function TSignDocsBrasilJson.ToJsonString: string;
begin
  Result := SignDocsBrasilJsonToString(FObj);
end;

function SignDocsBrasilParseJson(const AText: RawByteString): ISignDocsBrasilJson;
var
  D: TJSONData;
begin
  try
    D := GetJSON(SignDocsBrasilToUtf8(AText));
  except
    on E: Exception do
      raise ESignDocsBrasilError.CreateFmt('Resposta inesperada da API (JSON invalido): %s', [E.Message]);
  end;
  if (D = nil) or (D.JSONType <> jtObject) then
  begin
    D.Free;
    raise ESignDocsBrasilError.Create('Resposta inesperada da API: o JSON nao e um objeto.');
  end;
  Result := TSignDocsBrasilJson.CreateOwned(TJSONObject(D));
end;

function SignDocsBrasilWrapJson(AObj: TJSONObject): ISignDocsBrasilJson;
begin
  Result := TSignDocsBrasilJson.CreateOwned(AObj);
end;

function SignDocsBrasilJsonToString(AObj: TJSONData): string;
begin
  if AObj = nil then
    Exit('');
  Result := AObj.FormatJSON([foSingleLineArray, foSingleLineObject, foSkipWhiteSpace], 0);
end;

procedure SignDocsBrasilAddString(AObj: TJSONObject; const AName, AValue: string);
begin
  if AValue <> '' then
    AObj.Add(AName, AValue);
end;

procedure SignDocsBrasilAddInteger(AObj: TJSONObject; const AName: string; AValue: Int64);
begin
  if AValue <> 0 then
    AObj.Add(AName, AValue);
end;

procedure SignDocsBrasilAddStringArray(AObj: TJSONObject; const AName: string;
  const AValues: TArray<string>);
var
  A: TJSONArray;
  S: string;
begin
  if Length(AValues) = 0 then
    Exit;
  A := TJSONArray.Create;
  for S in AValues do
    A.Add(S);
  AObj.Add(AName, A);
end;

end.

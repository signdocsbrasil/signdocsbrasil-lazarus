program SignDocsBrasilTests;

{ Executor dos testes (FPCUnit, console). Sai com codigo 1 se algum teste
  falhar, para servir ao CI.

    fpc -Fu../src -Fi../src -FUlib SignDocsBrasilTests.lpr
    ./SignDocsBrasilTests            (ou SignDocsBrasilTests.exe)

  Os testes nao acessam a rede: usam um transporte falso. }

{$mode delphi}{$H+}

uses
  {$IFDEF UNIX}cthreads, cwstring,{$ENDIF}
  SysUtils, Classes, fpcunit, testregistry, testutils,
  SignDocsBrasil.Tests.Support,
  SignDocsBrasil.Tests.Crypto,
  SignDocsBrasil.Tests.Errors,
  SignDocsBrasil.Tests.Json,
  SignDocsBrasil.Tests.Requester,
  SignDocsBrasil.Tests.Version;

type
  TListener = class(TInterfacedObject, ITestListener)
  public
    Failed: TStringList;
    Current: string;
    CurrentFailed: Boolean;
    constructor Create;
    destructor Destroy; override;
    procedure AddFailure(ATest: TTest; AFailure: TTestFailure);
    procedure AddError(ATest: TTest; AError: TTestFailure);
    procedure StartTest(ATest: TTest);
    procedure EndTest(ATest: TTest);
    procedure StartTestSuite(ATestSuite: TTestSuite);
    procedure EndTestSuite(ATestSuite: TTestSuite);
  end;

constructor TListener.Create;
begin
  inherited Create;
  Failed := TStringList.Create;
end;

destructor TListener.Destroy;
begin
  Failed.Free;
  inherited Destroy;
end;

procedure TListener.AddFailure(ATest: TTest; AFailure: TTestFailure);
begin
  CurrentFailed := True;
  Failed.Add(Format('FALHA  %s: %s', [ATest.TestSuiteName + '.' + ATest.TestName, AFailure.ExceptionMessage]));
end;

procedure TListener.AddError(ATest: TTest; AError: TTestFailure);
begin
  CurrentFailed := True;
  Failed.Add(Format('ERRO   %s: %s: %s', [ATest.TestSuiteName + '.' + ATest.TestName,
    AError.ExceptionClassName, AError.ExceptionMessage]));
end;

procedure TListener.StartTest(ATest: TTest);
begin
  CurrentFailed := False;
end;

procedure TListener.EndTest(ATest: TTest);
begin
  if CurrentFailed then
    WriteLn('  [x] ', ATest.TestSuiteName, '.', ATest.TestName)
  else
    WriteLn('  [ok] ', ATest.TestSuiteName, '.', ATest.TestName);
end;

procedure TListener.StartTestSuite(ATestSuite: TTestSuite);
begin
end;

procedure TListener.EndTestSuite(ATestSuite: TTestSuite);
begin
end;

var
  R: TTestResult;
  L: TListener;
  LIntf: ITestListener;
  S: string;
  Code: Integer;
begin
  R := TTestResult.Create;
  L := TListener.Create;
  LIntf := L;
  try
    R.AddListener(L);
    GetTestRegistry.Run(R);
    WriteLn;
    for S in L.Failed do
      WriteLn(S);
    WriteLn(Format('%d testes, %d falhas, %d erros', [R.RunTests, R.NumberOfFailures, R.NumberOfErrors]));
    if (R.NumberOfFailures > 0) or (R.NumberOfErrors > 0) then
      Code := 1
    else
      Code := 0;
  finally
    R.Free;
  end;
  LIntf := nil;
  Halt(Code);
end.

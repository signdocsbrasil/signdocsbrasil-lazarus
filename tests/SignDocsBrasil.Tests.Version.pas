unit SignDocsBrasil.Tests.Version;

{$mode delphi}{$H+}

{ SIGNDOCSBRASIL_VERSION precisa bater com a versao do signdocsbrasil.lpk (e
  aparecer no CHANGELOG). }

interface

uses
  SysUtils, Classes, fpcunit, testregistry;

type
  TVersionTests = class(TTestCase)
  published
    procedure MatchesLpk;
    procedure UserAgentFormat;
    procedure ChangelogMentionsVersion;
  end;

implementation

uses
  DOM, XMLRead, SignDocsBrasil.Version, SignDocsBrasil.Tests.Support;

function AttrInt(E: TDOMElement; const AName: string): Integer;
begin
  Result := StrToIntDef(string(E.GetAttribute(DOMString(AName))), 0);
end;

procedure TVersionTests.MatchesLpk;
var
  Doc: TXMLDocument;
  PkgNode, N: TDOMNode;
  V: TDOMElement;
  LpkVersion: string;
begin
  ReadXMLFile(Doc, RepoRoot + 'signdocsbrasil.lpk');
  try
    PkgNode := Doc.DocumentElement.FindNode('Package');
    AssertNotNull('no <Package>', PkgNode);
    V := nil;
    N := PkgNode.FirstChild;
    while N <> nil do
    begin
      // <Version Major=.. Minor=.. Release=.. Build=../> do pacote (nao o de
      // CompilerOptions nem o de PublishOptions, que tem Value=).
      if (N.NodeName = 'Version') and (N is TDOMElement) and
        (TDOMElement(N).GetAttribute('Value') = '') then
        V := TDOMElement(N);
      N := N.NextSibling;
    end;
    AssertNotNull('no <Version> do pacote', V);
    LpkVersion := Format('%d.%d.%d', [AttrInt(V, 'Major'), AttrInt(V, 'Minor'), AttrInt(V, 'Release')]);
    AssertEquals(SIGNDOCSBRASIL_VERSION, LpkVersion);
  finally
    Doc.Free;
  end;
end;

procedure TVersionTests.UserAgentFormat;
begin
  AssertEquals('signdocs-brasil-lazarus/' + SIGNDOCSBRASIL_VERSION, SIGNDOCSBRASIL_USER_AGENT);
end;

procedure TVersionTests.ChangelogMentionsVersion;
var
  SL: TStringList;
begin
  SL := TStringList.Create;
  try
    SL.LoadFromFile(RepoRoot + 'CHANGELOG.md');
    AssertTrue(Pos('[' + SIGNDOCSBRASIL_VERSION + ']', SL.Text) > 0);
  finally
    SL.Free;
  end;
end;

initialization
  RegisterTest(TVersionTests);

end.

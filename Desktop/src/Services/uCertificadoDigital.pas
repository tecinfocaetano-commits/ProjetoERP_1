unit uCertificadoDigital;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Validade do certificado digital A1
  ------------------------------------------------------------
  Marco 3.120. Antes de assinar o XML (validação local da NF-e/
  NFC-e e emissão real), confere se o certificado PFX está dentro
  do período de validade (NotBefore/NotAfter).

  A comparação de datas fica numa função pura, sem ACBr/OpenSSL,
  coberta pelos testes. A leitura do PFX usa TDFeSSL (ACBrDFeSSL)
  apenas quando o app é compilado com -dACBR; nenhuma função aqui
  faz HTTP nem envia dados à SEFAZ.
  ============================================================ }

interface

uses
  Classes, SysUtils;

{ Confere se AReferencia (padrão: agora) está entre AInicio e
  AVencimento. Devolve True quando dentro da validade; caso contrário
  False e AMensagem explica o motivo. }
function PeriodoCertificadoValido(AInicio, AVencimento: TDateTime;
  out AMensagem: string; AReferencia: TDateTime = 0): Boolean;

{ Lê o PFX e confere o período de validade. Em compilação sem ACBr
  devolve False com a mensagem de indisponibilidade. }
function VerificarValidadeCertificadoPFX(const ACaminhoPFX,
  ASenha: string; out AInicio, AVencimento: TDateTime;
  out AMensagem: string): Boolean;

implementation

uses
  DateUtils
{$IFDEF ACBR}
  , ACBrDFeSSL
{$ENDIF}
  ;

function FormatarDataHora(const AData: TDateTime): string;
begin
  if Trunc(AData) = AData then
    Result := FormatDateTime('dd/mm/yyyy', AData)
  else
    Result := FormatDateTime('dd/mm/yyyy hh:nn', AData);
end;

function PeriodoCertificadoValido(AInicio, AVencimento: TDateTime;
  out AMensagem: string; AReferencia: TDateTime): Boolean;
begin
  AMensagem := '';
  if AReferencia = 0 then
    AReferencia := Now;

  if AVencimento <= 0 then
  begin
    AMensagem := 'Certificado digital sem data de validade.';
    Exit(False);
  end;
  if AReferencia > AVencimento then
  begin
    AMensagem := 'Certificado digital vencido em ' +
      FormatarDataHora(AVencimento) + '.';
    Exit(False);
  end;
  if (AInicio > 0) and (AReferencia < AInicio) then
  begin
    AMensagem := 'Certificado digital ainda não é válido (válido a partir de ' +
      FormatarDataHora(AInicio) + ').';
    Exit(False);
  end;
  Result := True;
end;

function VerificarValidadeCertificadoPFX(const ACaminhoPFX,
  ASenha: string; out AInicio, AVencimento: TDateTime;
  out AMensagem: string): Boolean;
{$IFDEF ACBR}
var
  LSSL: TDFeSSL;
begin
  AInicio := 0;
  AVencimento := 0;
  AMensagem := '';
  if Trim(ACaminhoPFX) = '' then
  begin
    AMensagem := 'Certificado digital não configurado.';
    Exit(False);
  end;
  if not FileExists(ACaminhoPFX) then
  begin
    AMensagem := 'Certificado digital não encontrado: ' + ACaminhoPFX;
    Exit(False);
  end;
  if ASenha = '' then
  begin
    AMensagem := 'Senha do certificado digital não informada.';
    Exit(False);
  end;

  LSSL := TDFeSSL.Create;
  try
    LSSL.SSLCryptLib := cryOpenSSL;
    LSSL.SSLHttpLib := httpNone;
    LSSL.SSLXmlSignLib := xsLibXml2;
    LSSL.ArquivoPFX := ACaminhoPFX;
    LSSL.Senha := ASenha;
    try
      LSSL.CarregarCertificado;
      AVencimento := LSSL.CertDataVenc;
      AInicio := LSSL.DadosCertificado.DataInicioValidade;
    except
      on E: Exception do
      begin
        AMensagem := 'Não foi possível ler o certificado digital ' +
          '(arquivo inválido ou senha incorreta): ' + E.Message;
        Exit(False);
      end;
    end;
  finally
    LSSL.Free;
  end;
  Result := PeriodoCertificadoValido(AInicio, AVencimento, AMensagem);
end;
{$ELSE}
begin
  AInicio := 0;
  AVencimento := 0;
  AMensagem := 'Verificação de validade do certificado indisponível: ' +
    'recompile o aplicativo com o ACBr (-dACBR).';
  Result := False;
end;
{$ENDIF}

end.

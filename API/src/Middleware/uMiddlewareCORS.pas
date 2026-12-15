unit uMiddlewareCORS;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - FASE 7 - Middleware CORS
  Descricao: Cross-Origin Resource Sharing (D11)

  Configuracao por variavel de ambiente ERP_CORS_ORIGEM:
    - vazio em desenvolvimento: '*'
    - vazio em producao (ERP_AMBIENTE=producao ou ERP_PRODUCAO=1):
      CORS fechado (nenhum Access-Control-Allow-Origin e enviado)
    - '*' explicito: aberto (sem credenciais)
    - lista separada por virgula (ex.: https://app.exemplo.com,https://adm.exemplo.com):
      so ecoa o header Origin quando ele estiver na lista, com
      Access-Control-Allow-Credentials: true
  ============================================================ }

interface

uses
  Horse;

procedure MiddlewareCORS(Req: THorseRequest; Res: THorseResponse; Next: TNextProc);

{ Emite aviso no stderr quando em producao o CORS nao foi configurado. }
procedure ValidarConfiguracaoCORS;

implementation

uses
  SysUtils;

function AmbienteProducao: Boolean;
var
  LAmbiente, LFlag: string;
begin
  LAmbiente := LowerCase(Trim(GetEnvironmentVariable('ERP_AMBIENTE')));
  LFlag := Trim(GetEnvironmentVariable('ERP_PRODUCAO'));
  Result := (LAmbiente = 'producao') or (LAmbiente = 'production') or
            (LFlag = '1');
end;

function OrigemCORSConfigurada: string;
begin
  Result := Trim(GetEnvironmentVariable('ERP_CORS_ORIGEM'));
  if Result = '' then
  begin
    if AmbienteProducao then
      Result := '' { fechado por padrao em producao }
    else
      Result := '*';
  end;
end;

function NormalizarOrigem(const AOrigem: string): string;
begin
  Result := Trim(AOrigem);
  while (Length(Result) > 0) and (Result[Length(Result)] = '/') do
    Delete(Result, Length(Result), 1);
end;

function OrigemNaLista(const AOrigem, ALista: string): Boolean;
var
  LLista, LItem: string;
  LPos: Integer;
begin
  Result := False;
  LLista := ALista;
  while LLista <> '' do
  begin
    LPos := Pos(',', LLista);
    if LPos > 0 then
    begin
      LItem := Copy(LLista, 1, LPos - 1);
      Delete(LLista, 1, LPos);
    end
    else
    begin
      LItem := LLista;
      LLista := '';
    end;
    LItem := NormalizarOrigem(LItem);
    if (LItem = '*') or ((LItem <> '') and SameText(NormalizarOrigem(AOrigem), LItem)) then
    begin
      Result := True;
      Exit;
    end;
  end;
end;

procedure ValidarConfiguracaoCORS;
begin
  if (Trim(GetEnvironmentVariable('ERP_CORS_ORIGEM')) = '') and AmbienteProducao then
    WriteLn(ErrOutput, 'AVISO: ERP_CORS_ORIGEM nao definido em producao; ',
      'CORS fechado (sem Access-Control-Allow-Origin). Defina a origem ',
      'permitida, ex.: https://erp.suaempresa.com');
end;

procedure MiddlewareCORS(Req: THorseRequest; Res: THorseResponse; Next: TNextProc);
var
  LConfig, LOrigemReq, LOrigem: string;
begin
  LConfig := OrigemCORSConfigurada;
  LOrigemReq := Trim(Req.Headers['Origin']);
  LOrigem := '';

  if LConfig = '*' then
    LOrigem := '*'
  else if (LOrigemReq <> '') and OrigemNaLista(LOrigemReq, LConfig) then
  begin
    if Pos('*', LConfig) > 0 then
      LOrigem := '*'
    else
      LOrigem := LOrigemReq;
  end;

  if LOrigem <> '' then
  begin
    Res.RawWebResponse.SetCustomHeader('Access-Control-Allow-Origin', LOrigem);
    Res.RawWebResponse.SetCustomHeader('Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE, OPTIONS');
    Res.RawWebResponse.SetCustomHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');
    if LOrigem <> '*' then
      Res.RawWebResponse.SetCustomHeader('Access-Control-Allow-Credentials', 'true');
  end;
  Res.RawWebResponse.SetCustomHeader('Vary', 'Origin');

  { Todas as respostas da API sao JSON em UTF-8. Sem isso o cliente assume
    text/html e pode decodificar os acentos como Latin-1. }
  Res.ContentType('application/json; charset=UTF-8');

  if Req.RawWebRequest.Method = 'OPTIONS' then
  begin
    Res.Send('').Status(THTTPStatus.NoContent);
    Exit;
  end;

  Next;
end;

end.

unit uMiddlewareCORS;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - FASE 7 - Middleware CORS
  Descrição: Cross-Origin Resource Sharing
  ============================================================ }

interface

uses
  Horse;

procedure MiddlewareCORS(Req: THorseRequest; Res: THorseResponse; Next: TNextProc);

implementation

uses
  SysUtils;

function OrigemCORS: string;
begin
  Result := Trim(GetEnvironmentVariable('ERP_CORS_ORIGEM'));
  if Result = '' then
    Result := '*';
end;

procedure MiddlewareCORS(Req: THorseRequest; Res: THorseResponse; Next: TNextProc);
var
  LOrigem: string;
begin
  LOrigem := OrigemCORS;
  Res.RawWebResponse.SetCustomHeader('Access-Control-Allow-Origin', LOrigem);
  Res.RawWebResponse.SetCustomHeader('Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE, OPTIONS');
  Res.RawWebResponse.SetCustomHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');
  Res.RawWebResponse.SetCustomHeader('Vary', 'Origin');
  if LOrigem <> '*' then
    Res.RawWebResponse.SetCustomHeader('Access-Control-Allow-Credentials', 'true');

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

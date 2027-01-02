unit uRotasComum;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Apoio comum às rotas de leitura (F2)
  ------------------------------------------------------------
  Funções pequenas compartilhadas pelas rotas de espelho:
    - resposta de erro JSON no padrão {"error":"..."};
    - validação do token/empresa (mesmo 401 das rotas existentes);
    - leitura de filtros de data (AAAA-MM-DD e DD/MM/AAAA);
    - conversão de campos nulos para string ISO/vazio/zero.

  As datas são devolvidas em ISO (data AAAA-MM-DD e data/hora
  AAAA-MM-DDTHH:MM:SS) para não depender do locale do servidor.
  ============================================================ }

interface

uses
  SysUtils, DB, SQLDB, Horse, fpjson;

function JsonErro(const AMensagem: string): string;
procedure ResponderErro(Res: THorseResponse; const AMensagem: string;
  AStatus: THTTPStatus);
function TokenComEmpresa(Req: THorseRequest; Res: THorseResponse;
  out AEmpresaId: Int64): Boolean;
function LerDataQuery(const ATexto: string; out AData: TDate): Boolean;
function LerDatasDeAte(Req: THorseRequest; Res: THorseResponse;
  out ADe, AAte: TDate; out ATemDe, ATemAte: Boolean): Boolean;
function CampoDataISO(Q: TSQLQuery; const ACampo: string): string;
function CampoDataHoraISO(Q: TSQLQuery; const ACampo: string): string;
function CampoTexto(Q: TSQLQuery; const ACampo: string): string;
function CampoTextoTrim(Q: TSQLQuery; const ACampo: string): string;
function CampoInteiro(Q: TSQLQuery; const ACampo: string): Int64;
function CampoDouble(Q: TSQLQuery; const ACampo: string): Double;
function CampoTemTexto(Q: TSQLQuery; const ACampo: string): Boolean;

implementation

uses
  DateUtils, uMiddlewareJWT;

function JsonErro(const AMensagem: string): string;
var
  LObj: TJSONObject;
begin
  LObj := TJSONObject.Create;
  try
    LObj.Add('error', AMensagem);
    Result := LObj.AsJSON;
  finally
    LObj.Free;
  end;
end;

procedure ResponderErro(Res: THorseResponse; const AMensagem: string;
  AStatus: THTTPStatus);
begin
  Res.Send(JsonErro(AMensagem)).Status(AStatus);
end;

function TokenComEmpresa(Req: THorseRequest; Res: THorseResponse;
  out AEmpresaId: Int64): Boolean;
var
  LUsuarioId: Int64;
begin
  DadosDoToken(Req, LUsuarioId, AEmpresaId);
  Result := AEmpresaId > 0;
  if not Result then
    ResponderErro(Res, 'Token sem empresa. Entre novamente.',
      THTTPStatus.Unauthorized);
end;

function LerDataQuery(const ATexto: string; out AData: TDate): Boolean;
var
  S: string;
  LAno, LMes, LDia: Integer;
begin
  Result := False;
  AData := 0;
  S := Trim(ATexto);
  if S = '' then
    Exit;
  if Length(S) > 10 then
    S := Copy(S, 1, 10);
  if Length(S) <> 10 then
    Exit;

  if (S[5] in ['-', '/']) and (S[8] in ['-', '/']) then
  begin
    { AAAA-MM-DD }
    if (not TryStrToInt(Copy(S, 1, 4), LAno)) or
       (not TryStrToInt(Copy(S, 6, 2), LMes)) or
       (not TryStrToInt(Copy(S, 9, 2), LDia)) then
      Exit;
  end
  else if (S[3] in ['/', '-']) and (S[6] in ['/', '-']) then
  begin
    { DD/MM/AAAA }
    if (not TryStrToInt(Copy(S, 1, 2), LDia)) or
       (not TryStrToInt(Copy(S, 4, 2), LMes)) or
       (not TryStrToInt(Copy(S, 7, 4), LAno)) then
      Exit;
  end
  else
    Exit;

  try
    AData := EncodeDate(LAno, LMes, LDia);
    Result := True;
  except
    Result := False;
  end;
end;

function LerDatasDeAte(Req: THorseRequest; Res: THorseResponse;
  out ADe, AAte: TDate; out ATemDe, ATemAte: Boolean): Boolean;
var
  SDe, SAte: string;
begin
  Result := False;
  ATemDe := False;
  ATemAte := False;
  ADe := 0;
  AAte := 0;

  SDe := Trim(Req.Query['de']);
  SAte := Trim(Req.Query['ate']);

  if SDe <> '' then
  begin
    if not LerDataQuery(SDe, ADe) then
    begin
      ResponderErro(Res, 'Data inicial inválida (use AAAA-MM-DD).',
        THTTPStatus.BadRequest);
      Exit;
    end;
    ATemDe := True;
  end;

  if SAte <> '' then
  begin
    if not LerDataQuery(SAte, AAte) then
    begin
      ResponderErro(Res, 'Data final inválida (use AAAA-MM-DD).',
        THTTPStatus.BadRequest);
      Exit;
    end;
    ATemAte := True;
  end;

  Result := True;
end;

function CampoDataISO(Q: TSQLQuery; const ACampo: string): string;
var
  LCampo: TField;
begin
  LCampo := Q.FieldByName(ACampo);
  if LCampo.IsNull then
    Exit('');
  Result := FormatDateTime('yyyy-mm-dd', LCampo.AsDateTime);
end;

function CampoDataHoraISO(Q: TSQLQuery; const ACampo: string): string;
var
  LCampo: TField;
begin
  LCampo := Q.FieldByName(ACampo);
  if LCampo.IsNull then
    Exit('');
  Result := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', LCampo.AsDateTime);
end;

function CampoTexto(Q: TSQLQuery; const ACampo: string): string;
var
  LCampo: TField;
begin
  LCampo := Q.FieldByName(ACampo);
  if LCampo.IsNull then
    Exit('');
  Result := LCampo.AsString;
end;

function CampoTextoTrim(Q: TSQLQuery; const ACampo: string): string;
begin
  Result := Trim(CampoTexto(Q, ACampo));
end;

function CampoInteiro(Q: TSQLQuery; const ACampo: string): Int64;
var
  LCampo: TField;
begin
  LCampo := Q.FieldByName(ACampo);
  if LCampo.IsNull then
    Exit(0);
  Result := LCampo.AsLargeInt;
end;

function CampoDouble(Q: TSQLQuery; const ACampo: string): Double;
var
  LCampo: TField;
begin
  LCampo := Q.FieldByName(ACampo);
  if LCampo.IsNull then
    Exit(0);
  Result := LCampo.AsFloat;
end;

function CampoTemTexto(Q: TSQLQuery; const ACampo: string): Boolean;
var
  LCampo: TField;
begin
  LCampo := Q.FieldByName(ACampo);
  Result := (not LCampo.IsNull) and (Trim(LCampo.AsString) <> '');
end;

end.

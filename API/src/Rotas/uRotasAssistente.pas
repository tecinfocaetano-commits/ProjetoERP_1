unit uRotasAssistente;

{$mode objfpc}{$H+}

{ API - Assistente IA (MVP local/simulado, sem token externo)
  POST /api/assistente/perguntar  {tela, pergunta}
  Reusa o uAssistenteIAService (SQL whitelisted, por EMPRESA_ID). }

interface

uses
  Horse;

procedure RegistrarRotasAssistente;

implementation

uses
  SysUtils, fpjson, jsonparser, uMiddlewareJWT, uAssistenteIAService;

function JsonEscape(const S: string): string;
begin
  Result := StringReplace(S, '\', '\\', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '\"', [rfReplaceAll]);
  Result := StringReplace(Result, #13, '\r', [rfReplaceAll]);
  Result := StringReplace(Result, #10, '\n', [rfReplaceAll]);
end;

{ Formata numero com ponto decimal (JSON nao aceita virgula). }
function FloatJSON(const AValor: Double): string;
var
  LFS: TFormatSettings;
begin
  LFS := DefaultFormatSettings;
  LFS.DecimalSeparator := '.';
  Result := FormatFloat('0.0000', AValor, LFS);
end;

procedure RotaPerguntar(Req: THorseRequest; Res: THorseResponse);
var
  LBody: TJSONData;
  LTela, LPergunta: string;
  LService: TAssistenteIAService;
  LResp: TIAResposta;
begin
  { Endpoint protegido por MiddlewareJWT/Sessao. Permissao fina segue o padrao
    atual da API (sem ChecarPermissao aqui); service filtra por EMPRESA_ID. }
  LTela := 'COPILOTO';
  LPergunta := '';
  LBody := nil;
  try
    if Trim(Req.Body) <> '' then
      LBody := GetJSON(Req.Body);
    if LBody is TJSONObject then
    begin
      LTela := TJSONObject(LBody).Get('tela', 'COPILOTO');
      LPergunta := TJSONObject(LBody).Get('pergunta', '');
    end;
  except
    LBody.Free;
    Res.Send('{"erro":"JSON invalido"}').Status(THTTPStatus.BadRequest);
    Exit;
  end;
  if Assigned(LBody) then LBody.Free;
  LPergunta := Trim(LPergunta);
  if LPergunta = '' then
  begin
    Res.Send('{"erro":"Informe a pergunta"}').Status(THTTPStatus.BadRequest);
    Exit;
  end;
  LService := TAssistenteIAService.Create;
  try
    try
      LResp := LService.Responder(LTela, LPergunta);
      Res.ContentType('application/json; charset=UTF-8')
        .Send(Format('{"intencao":"%s","confianca":%s,"resposta":"%s","modo":"%s"}',
          [JsonEscape(LResp.Intencao), FloatJSON(LResp.Confianca),
           JsonEscape(LResp.Texto), JsonEscape(LResp.Modo)]))
        .Status(THTTPStatus.OK);
    except
      on E: Exception do
        Res.Send(Format('{"erro":"%s"}', [JsonEscape(E.Message)]))
          .Status(THTTPStatus.InternalServerError);
    end;
  finally
    LService.Free;
  end;
end;

procedure RegistrarRotasAssistente;
begin
  THorse.Post('/api/assistente/perguntar', @RotaPerguntar);
end;

end.

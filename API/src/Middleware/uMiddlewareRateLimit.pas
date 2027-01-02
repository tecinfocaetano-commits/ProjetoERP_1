unit uMiddlewareRateLimit;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - API - Middleware de rate limiting
  ------------------------------------------------------------
  Limita requisicoes por IP em janela fixa de tempo, com
  configuracao por variavel de ambiente:

    ERP_RATE_LIMIT_MAX         requisicoes por janela por IP
                               (padrao 600; 0 desativa)
    ERP_RATE_LIMIT_JANELA_SEG  tamanho da janela em segundos
                               (padrao 60; 1..3600)
    ERP_RATE_LIMIT_LOGIN_MAX   limite extra para POST /api/login
                               (padrao 30; 0 desativa o limite extra)
    ERP_PROXY_CONFIAVEL        1/true/sim confia no proxy reverso e usa
                               o ultimo IP de X-Forwarded-For; vazio
                               usa o RemoteAddress do socket

  Comportamento:
    - /api/health fica isento (monitoramento e health check);
    - resposta normal recebe X-RateLimit-Limit, X-RateLimit-Remaining
      e X-RateLimit-Reset (segundos ate a janela reiniciar);
    - ao exceder responde 429 com Retry-After e JSON de erro.
  ============================================================ }

interface

uses
  Horse;

procedure MiddlewareRateLimit(Req: THorseRequest; Res: THorseResponse;
  Next: TNextProc);

{ Em producao, avisa no stderr se o rate limiting foi desativado. }
procedure ValidarConfiguracaoRateLimit;

{ Resumo da configuracao efetiva (para o log de inicializacao). }
function DescricaoRateLimit: string;

implementation

uses
  SysUtils, SyncObjs, DateUtils;

const
  LIMITE_GERAL_PADRAO = 600;
  LIMITE_LOGIN_PADRAO = 30;
  JANELA_PADRAO_SEG = 60;

type
  TRegistroRate = record
    Chave: string;
    Janela: Int64;
    Contagem: Integer;
  end;

  TRateLimitStore = class
  private
    FLock: TCriticalSection;
    FItens: array of TRegistroRate;
    FUltimaJanela: Int64;
    FJanelaSeg: Integer;
    procedure LimparJanelasAnteriores(AJanela: Int64);
  public
    constructor Create(AJanelaSeg: Integer);
    destructor Destroy; override;
    function Permitir(const AChave: string; AMaximo: Integer;
      out ARestante, AResetSeg: Integer): Boolean;
  end;

var
  GStore: TRateLimitStore;
  GLimiteGeral: Integer;
  GLimiteLogin: Integer;
  GJanelaSeg: Integer;
  GProxyConfiavel: Boolean;

function LerInteiroEnv(const ANome: string; APadrao, AMinimo,
  AMaximo: Integer): Integer;
var
  LTexto: string;
begin
  LTexto := Trim(GetEnvironmentVariable(ANome));
  if LTexto = '' then
    Result := APadrao
  else
    Result := StrToIntDef(LTexto, APadrao);
  if Result < AMinimo then
    Result := AMinimo;
  if Result > AMaximo then
    Result := AMaximo;
end;

function TextoVerdadeiro(const AValor: string): Boolean;
var
  LTexto: string;
begin
  LTexto := LowerCase(Trim(AValor));
  Result := (LTexto = '1') or (LTexto = 'true') or (LTexto = 'sim') or
    (LTexto = 'yes') or (LTexto = 'on');
end;

function AmbienteProducao: Boolean;
var
  LAmbiente, LFlag: string;
begin
  LAmbiente := LowerCase(Trim(GetEnvironmentVariable('ERP_AMBIENTE')));
  LFlag := Trim(GetEnvironmentVariable('ERP_PRODUCAO'));
  Result := (LAmbiente = 'producao') or (LAmbiente = 'production') or
    (LFlag = '1');
end;

{ ------------------------------------------------------------
  TRateLimitStore
  ------------------------------------------------------------ }

constructor TRateLimitStore.Create(AJanelaSeg: Integer);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FJanelaSeg := AJanelaSeg;
  FUltimaJanela := -1;
  SetLength(FItens, 0);
end;

destructor TRateLimitStore.Destroy;
begin
  FreeAndNil(FLock);
  inherited Destroy;
end;

procedure TRateLimitStore.LimparJanelasAnteriores(AJanela: Int64);
var
  I, LDestino: Integer;
begin
  if AJanela = FUltimaJanela then
    Exit;
  LDestino := 0;
  for I := 0 to High(FItens) do
  begin
    if FItens[I].Janela = AJanela then
    begin
      if LDestino <> I then
        FItens[LDestino] := FItens[I];
      Inc(LDestino);
    end;
  end;
  SetLength(FItens, LDestino);
  FUltimaJanela := AJanela;
end;

function TRateLimitStore.Permitir(const AChave: string; AMaximo: Integer;
  out ARestante, AResetSeg: Integer): Boolean;
var
  LAgora, LJanela: Int64;
  I, LContagem: Integer;
begin
  ARestante := 0;
  AResetSeg := 1;
  if AMaximo <= 0 then
  begin
    Result := True;
    Exit;
  end;

  LAgora := DateTimeToUnix(Now);
  LJanela := LAgora div FJanelaSeg;
  AResetSeg := Integer((LJanela + 1) * FJanelaSeg - LAgora);
  if AResetSeg < 1 then
    AResetSeg := 1;

  FLock.Enter;
  try
    LimparJanelasAnteriores(LJanela);

    I := -1;
    for LContagem := 0 to High(FItens) do
      if FItens[LContagem].Chave = AChave then
      begin
        I := LContagem;
        Break;
      end;

    if I < 0 then
    begin
      I := Length(FItens);
      SetLength(FItens, I + 1);
      FItens[I].Chave := AChave;
      FItens[I].Janela := LJanela;
      FItens[I].Contagem := 0;
    end;

    LContagem := FItens[I].Contagem;
    if LContagem >= AMaximo then
    begin
      Result := False;
      ARestante := 0;
      Exit;
    end;

    Inc(LContagem);
    FItens[I].Contagem := LContagem;
    ARestante := AMaximo - LContagem;
    if ARestante < 0 then
      ARestante := 0;
    Result := True;
  finally
    FLock.Leave;
  end;
end;

{ ------------------------------------------------------------
  Identificacao do cliente e resposta
  ------------------------------------------------------------ }

function UltimoIpForwarded(const AValor: string): string;
var
  LLista, LItem: string;
  LPos: Integer;
begin
  Result := '';
  LLista := AValor;
  while LLista <> '' do
  begin
    LPos := Pos(',', LLista);
    if LPos > 0 then
    begin
      LItem := Trim(Copy(LLista, 1, LPos - 1));
      Delete(LLista, 1, LPos);
    end
    else
    begin
      LItem := Trim(LLista);
      LLista := '';
    end;
    if LItem <> '' then
      Result := LItem;
  end;
end;

function IpDoCliente(Req: THorseRequest): string;
begin
  Result := '';
  if GProxyConfiavel then
  begin
    Result := UltimoIpForwarded(Req.Headers['X-Forwarded-For']);
    if Result = '' then
      Result := Trim(Req.Headers['X-Real-IP']);
  end;
  if (Result = '') and (Req.RawWebRequest <> nil) then
    Result := Trim(Req.RawWebRequest.RemoteAddress);
  if Result = '' then
    Result := 'desconhecido';
end;

procedure ResponderLimite(Res: THorseResponse; ALimite, ARestante,
  AResetSeg: Integer);
begin
  Res.RawWebResponse.SetCustomHeader('X-RateLimit-Limit', IntToStr(ALimite));
  Res.RawWebResponse.SetCustomHeader('X-RateLimit-Remaining', IntToStr(ARestante));
  Res.RawWebResponse.SetCustomHeader('X-RateLimit-Reset', IntToStr(AResetSeg));
  Res.RawWebResponse.SetCustomHeader('Retry-After', IntToStr(AResetSeg));
  Res.Send('{"error":"Muitas requisições. Tente novamente em ' +
    IntToStr(AResetSeg) + 's."}').Status(THTTPStatus.TooManyRequests);
end;

procedure MiddlewareRateLimit(Req: THorseRequest; Res: THorseResponse;
  Next: TNextProc);
var
  LIp: string;
  LLogin: Boolean;
  LRestanteGeral, LRestanteLogin, LResetGeral, LResetLogin: Integer;
begin
  if GLimiteGeral <= 0 then
  begin
    Next;
    Exit;
  end;

  { Health check e monitoramento nao podem ser bloqueados pelo limite. }
  if SameText(Req.PathInfo, '/api/health') then
  begin
    Next;
    Exit;
  end;

  LIp := IpDoCliente(Req);
  LLogin := SameText(Req.PathInfo, '/api/login') and
    SameText(Req.RawWebRequest.Method, 'POST');

  if not GStore.Permitir(LIp, GLimiteGeral, LRestanteGeral, LResetGeral) then
  begin
    ResponderLimite(Res, GLimiteGeral, 0, LResetGeral);
    Exit;
  end;

  if LLogin and (GLimiteLogin > 0) then
  begin
    if not GStore.Permitir('L|' + LIp, GLimiteLogin, LRestanteLogin,
      LResetLogin) then
    begin
      ResponderLimite(Res, GLimiteLogin, 0, LResetLogin);
      Exit;
    end;
  end;

  Res.RawWebResponse.SetCustomHeader('X-RateLimit-Limit', IntToStr(GLimiteGeral));
  Res.RawWebResponse.SetCustomHeader('X-RateLimit-Remaining', IntToStr(LRestanteGeral));
  Res.RawWebResponse.SetCustomHeader('X-RateLimit-Reset', IntToStr(LResetGeral));
  Next;
end;

procedure ValidarConfiguracaoRateLimit;
begin
  if (GLimiteGeral <= 0) and AmbienteProducao then
    WriteLn(ErrOutput, 'AVISO: ERP_RATE_LIMIT_MAX=0; rate limiting ',
      'DESATIVADO em producao. Defina um limite por minuto, ex.: 300.');
end;

function DescricaoRateLimit: string;
begin
  if GLimiteGeral <= 0 then
    Result := 'desativado (ERP_RATE_LIMIT_MAX=0)'
  else
  begin
    Result := Format('%d req/%ds por IP', [GLimiteGeral, GJanelaSeg]);
    if GLimiteLogin > 0 then
      Result := Result + Format('; login %d req/%ds', [GLimiteLogin, GJanelaSeg]);
    if GProxyConfiavel then
      Result := Result + '; X-Forwarded-For confiavel'
    else
      Result := Result + '; ignora X-Forwarded-For';
  end;
end;

initialization
  GLimiteGeral := LerInteiroEnv('ERP_RATE_LIMIT_MAX', LIMITE_GERAL_PADRAO,
    0, 100000);
  GLimiteLogin := LerInteiroEnv('ERP_RATE_LIMIT_LOGIN_MAX', LIMITE_LOGIN_PADRAO,
    0, 100000);
  GJanelaSeg := LerInteiroEnv('ERP_RATE_LIMIT_JANELA_SEG', JANELA_PADRAO_SEG,
    1, 3600);
  GProxyConfiavel := TextoVerdadeiro(GetEnvironmentVariable('ERP_PROXY_CONFIAVEL'));
  if GLimiteGeral <= 0 then
    GLimiteLogin := 0;
  GStore := TRateLimitStore.Create(GJanelaSeg);

finalization
  FreeAndNil(GStore);

end.

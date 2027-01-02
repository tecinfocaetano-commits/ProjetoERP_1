unit uRotasCaixa;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - F2 - Espelho de leitura do Caixa
  Endpoints:
    GET /api/caixa                     - caixas da empresa (+ saldo)
    GET /api/caixa/:id                 - detalhe + resumo
    GET /api/caixa/:id/resumo          - entradas / saidas / saldo
    GET /api/caixa/:id/movimentos      - movimentos do caixa

  Regras espelhadas de TCaixaService (Desktop):
    - escopo (EMPRESA_ID = :EMP OR EMPRESA_ID IS NULL) para manter
      compatibilidade com caixas legados sem empresa;
    - saldo E+V-S calculado no SQL com CAST NUMERIC(18,4);
    - movimentos isolados pelo caixa e pelo escopo do caixa.
  Somente leitura; paginação opcional (uPaginacao).
  ============================================================ }

interface

uses
  Horse;

procedure RegistrarRotasCaixa;

implementation

uses
  SysUtils, DateUtils, fpjson, SQLDB, DB,
  uConexao, uRotasComum, uPaginacao;

const
  SQL_SALDO_CAIXA =
    'CAST(COALESCE((SELECT SUM(CASE MC.TIPO WHEN ''E'' THEN MC.VALOR ' +
    'WHEN ''V'' THEN MC.VALOR WHEN ''S'' THEN -MC.VALOR ELSE 0 END) ' +
    'FROM MOVIMENTO_CAIXA MC WHERE MC.CAIXA_ID = C.ID), 0) ' +
    'AS NUMERIC(18,4))';
  SQL_RESUMO_CAIXA =
    'SELECT ' +
    'CAST(COALESCE(SUM(CASE WHEN MC.TIPO IN (''E'',''V'') THEN MC.VALOR ELSE 0 END), 0) ' +
    'AS NUMERIC(18,4)) AS ENTRADAS, ' +
    'CAST(COALESCE(SUM(CASE WHEN MC.TIPO = ''S'' THEN MC.VALOR ELSE 0 END), 0) ' +
    'AS NUMERIC(18,4)) AS SAIDAS, ' +
    'CAST(COALESCE(SUM(CASE WHEN MC.TIPO IN (''E'',''V'') THEN MC.VALOR ' +
    'WHEN MC.TIPO = ''S'' THEN -MC.VALOR ELSE 0 END), 0) ' +
    'AS NUMERIC(18,4)) AS SALDO ' +
    'FROM MOVIMENTO_CAIXA MC ' +
    'JOIN CAIXA C ON C.ID = MC.CAIXA_ID ' +
    'WHERE MC.CAIXA_ID = :CX ' +
    '  AND (C.EMPRESA_ID = :EMP OR C.EMPRESA_ID IS NULL)';

function StatusCaixaDesc(const ACodigo: string): string;
begin
  case UpCase(Trim(ACodigo)) of
    'A': Result := 'Aberto';
    'F': Result := 'Fechado';
  else
    Result := Trim(ACodigo);
  end;
end;

function CaixaNaEmpresa(AConexao: TConexao; ACaixaId, AEmpresaId: Int64): Boolean;
var
  LQuery: TSQLQuery;
begin
  Result := False;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := AConexao.Connection;
    LQuery.Transaction := AConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT FIRST 1 C.ID FROM CAIXA C ' +
      'WHERE C.ID = :ID AND (C.EMPRESA_ID = :EMP OR C.EMPRESA_ID IS NULL)';
    LQuery.ParamByName('ID').AsLargeInt := ACaixaId;
    LQuery.ParamByName('EMP').AsLargeInt := AEmpresaId;
    LQuery.Open;
    Result := not LQuery.IsEmpty;
  finally
    LQuery.Free;
  end;
end;

procedure AdicionarCamposCaixa(Q: TSQLQuery; LObj: TJSONObject);
begin
  LObj.Add('id', CampoInteiro(Q, 'ID'));
  LObj.Add('numero', CampoTextoTrim(Q, 'NUMERO'));
  LObj.Add('usuario', CampoTextoTrim(Q, 'USUARIO'));
  LObj.Add('data_abertura', CampoDataISO(Q, 'DATA_ABERTURA'));
  LObj.Add('valor_abertura', CampoDouble(Q, 'VALOR_ABERTURA'));
  LObj.Add('status', CampoTextoTrim(Q, 'STATUS'));
  LObj.Add('status_desc', StatusCaixaDesc(CampoTextoTrim(Q, 'STATUS')));
  LObj.Add('data_fechamento', CampoDataHoraISO(Q, 'DATA_FECHAMENTO'));
  LObj.Add('valor_fechamento', CampoDouble(Q, 'VALOR_FECHAMENTO'));
  LObj.Add('observacoes', CampoTextoTrim(Q, 'OBSERVACOES'));
  LObj.Add('saldo', CampoDouble(Q, 'SALDO'));
end;

procedure GetCaixas(Req: THorseRequest; Res: THorseResponse);
var
  LEmpresaId, LTotal: Int64;
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LArray: TJSONArray;
  LObj: TJSONObject;
  P: TPaginacao;
  LSql, LFrom, LWhere, LStatus: string;
  LDe, LAte: TDate;
  LTemDe, LTemAte: Boolean;
begin
  if not TokenComEmpresa(Req, Res, LEmpresaId) then
    Exit;
  if not LerDatasDeAte(Req, Res, LDe, LAte, LTemDe, LTemAte) then
    Exit;

  LStatus := UpperCase(Trim(Req.Query['status']));
  if (LStatus <> '') and (LStatus <> 'A') and (LStatus <> 'F') then
  begin
    ResponderErro(Res, 'Status de caixa inválido (use A ou F).',
      THTTPStatus.BadRequest);
    Exit;
  end;

  LFrom := 'FROM CAIXA C LEFT JOIN USUARIO U ON U.ID = C.USUARIO_ID ';
  LWhere := 'WHERE (C.EMPRESA_ID = :EMP OR C.EMPRESA_ID IS NULL) ';
  if LStatus <> '' then
    LWhere := LWhere + 'AND C.STATUS = :STS ';
  if LTemDe then
    LWhere := LWhere + 'AND C.DATA_ABERTURA >= :DE ';
  if LTemAte then
    LWhere := LWhere + 'AND C.DATA_ABERTURA < :DF ';

  LConexao := TConexao.GetInstance;
  LQuery := TSQLQuery.Create(nil);
  LArray := TJSONArray.Create;
  try
    try
      LQuery.DataBase := LConexao.Connection;
      LQuery.Transaction := LConexao.Transaction;
      LerPaginacao(Req, P);

      if P.Ativa then
      begin
        LQuery.SQL.Text := 'SELECT COUNT(*) ' + LFrom + LWhere;
        LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
        if LStatus <> '' then
          LQuery.ParamByName('STS').AsString := LStatus;
        if LTemDe then
          LQuery.ParamByName('DE').AsDate := LDe;
        if LTemAte then
          LQuery.ParamByName('DF').AsDate := IncDay(LAte, 1);
        LQuery.Open;
        LTotal := LQuery.Fields[0].AsLargeInt;
        LQuery.Close;
      end
      else
        LTotal := 0;

      LSql :=
        'SELECT C.ID, CAST(C.NUMERO AS VARCHAR(20)) AS NUMERO, ' +
        'U.NOME AS USUARIO, C.DATA_ABERTURA, C.VALOR_ABERTURA, C.STATUS, ' +
        'C.DATA_FECHAMENTO, C.VALOR_FECHAMENTO, C.OBSERVACOES, ' +
        SQL_SALDO_CAIXA + ' AS SALDO ' + LFrom + LWhere +
        'ORDER BY C.ID DESC ';
      if P.Ativa then
        LSql := LSql + 'ROWS :LINI TO :LIMF'
      else
        LSql := LSql + 'ROWS 100';
      LQuery.SQL.Text := LSql;
      LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      if LStatus <> '' then
        LQuery.ParamByName('STS').AsString := LStatus;
      if LTemDe then
        LQuery.ParamByName('DE').AsDate := LDe;
      if LTemAte then
        LQuery.ParamByName('DF').AsDate := IncDay(LAte, 1);
      if P.Ativa then
      begin
        LQuery.ParamByName('LINI').AsInteger := PrimeiraLinha(P);
        LQuery.ParamByName('LIMF').AsInteger := UltimaLinha(P);
      end;
      LQuery.Open;

      while not LQuery.EOF do
      begin
        LObj := TJSONObject.Create;
        AdicionarCamposCaixa(LQuery, LObj);
        LArray.Add(LObj);
        LQuery.Next;
      end;

      if P.Ativa then
        EnviarPagina(Res, LArray, LTotal, P)
      else
        Res.Send(LArray.AsJSON).Status(THTTPStatus.OK);
    except
      on E: Exception do
        ResponderErro(Res, 'Falha ao listar caixas: ' + E.Message,
          THTTPStatus.InternalServerError);
    end;
  finally
    LArray.Free;
    LQuery.Free;
  end;
end;

procedure GetCaixaById(Req: THorseRequest; Res: THorseResponse);
var
  LEmpresaId, LId: Int64;
  LConexao: TConexao;
  LQuery, LResumoQuery: TSQLQuery;
  LObj, LResumo: TJSONObject;
begin
  if not TokenComEmpresa(Req, Res, LEmpresaId) then
    Exit;

  LId := StrToInt64Def(Req.Params['id'], 0);
  if LId <= 0 then
  begin
    ResponderErro(Res, 'Caixa inválido.', THTTPStatus.BadRequest);
    Exit;
  end;

  LConexao := TConexao.GetInstance;
  LQuery := TSQLQuery.Create(nil);
  LResumoQuery := TSQLQuery.Create(nil);
  LObj := nil;
  try
    try
      LQuery.DataBase := LConexao.Connection;
      LQuery.Transaction := LConexao.Transaction;
      LQuery.SQL.Text :=
        'SELECT C.ID, CAST(C.NUMERO AS VARCHAR(20)) AS NUMERO, ' +
        'U.NOME AS USUARIO, C.DATA_ABERTURA, C.VALOR_ABERTURA, C.STATUS, ' +
        'C.DATA_FECHAMENTO, C.VALOR_FECHAMENTO, C.OBSERVACOES, ' +
        SQL_SALDO_CAIXA + ' AS SALDO ' +
        'FROM CAIXA C LEFT JOIN USUARIO U ON U.ID = C.USUARIO_ID ' +
        'WHERE C.ID = :ID AND (C.EMPRESA_ID = :EMP OR C.EMPRESA_ID IS NULL)';
      LQuery.ParamByName('ID').AsLargeInt := LId;
      LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      LQuery.Open;

      if LQuery.IsEmpty then
      begin
        ResponderErro(Res, 'Caixa não encontrado.', THTTPStatus.NotFound);
        Exit;
      end;

      LObj := TJSONObject.Create;
      AdicionarCamposCaixa(LQuery, LObj);
      LQuery.Close;

      LResumoQuery.DataBase := LConexao.Connection;
      LResumoQuery.Transaction := LConexao.Transaction;
      LResumoQuery.SQL.Text := SQL_RESUMO_CAIXA;
      LResumoQuery.ParamByName('CX').AsLargeInt := LId;
      LResumoQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      LResumoQuery.Open;
      LResumo := TJSONObject.Create;
      LResumo.Add('entradas', CampoDouble(LResumoQuery, 'ENTRADAS'));
      LResumo.Add('saidas', CampoDouble(LResumoQuery, 'SAIDAS'));
      LResumo.Add('saldo', CampoDouble(LResumoQuery, 'SALDO'));
      LObj.Add('resumo', LResumo);
      LResumoQuery.Close;

      Res.Send(LObj.AsJSON).Status(THTTPStatus.OK);
    except
      on E: Exception do
        ResponderErro(Res, 'Falha ao carregar o caixa: ' + E.Message,
          THTTPStatus.InternalServerError);
    end;
  finally
    LObj.Free;
    LResumoQuery.Free;
    LQuery.Free;
  end;
end;

procedure GetCaixaResumo(Req: THorseRequest; Res: THorseResponse);
var
  LEmpresaId, LId: Int64;
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LObj: TJSONObject;
begin
  if not TokenComEmpresa(Req, Res, LEmpresaId) then
    Exit;

  LId := StrToInt64Def(Req.Params['id'], 0);
  if LId <= 0 then
  begin
    ResponderErro(Res, 'Caixa inválido.', THTTPStatus.BadRequest);
    Exit;
  end;

  LConexao := TConexao.GetInstance;
  LQuery := TSQLQuery.Create(nil);
  LObj := nil;
  try
    try
      if not CaixaNaEmpresa(LConexao, LId, LEmpresaId) then
      begin
        ResponderErro(Res, 'Caixa não encontrado.', THTTPStatus.NotFound);
        Exit;
      end;

      LQuery.DataBase := LConexao.Connection;
      LQuery.Transaction := LConexao.Transaction;
      LQuery.SQL.Text := SQL_RESUMO_CAIXA;
      LQuery.ParamByName('CX').AsLargeInt := LId;
      LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      LQuery.Open;

      LObj := TJSONObject.Create;
      LObj.Add('caixa_id', LId);
      LObj.Add('entradas', CampoDouble(LQuery, 'ENTRADAS'));
      LObj.Add('saidas', CampoDouble(LQuery, 'SAIDAS'));
      LObj.Add('saldo', CampoDouble(LQuery, 'SALDO'));
      Res.Send(LObj.AsJSON).Status(THTTPStatus.OK);
    except
      on E: Exception do
        ResponderErro(Res, 'Falha ao calcular o resumo do caixa: ' + E.Message,
          THTTPStatus.InternalServerError);
    end;
  finally
    LObj.Free;
    LQuery.Free;
  end;
end;

procedure GetCaixaMovimentos(Req: THorseRequest; Res: THorseResponse);
var
  LEmpresaId, LId, LTotal: Int64;
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LArray: TJSONArray;
  LObj: TJSONObject;
  P: TPaginacao;
  LSql, LFrom, LWhere, LTipoRaw, LTipo: string;
  LDe, LAte: TDate;
  LTemDe, LTemAte: Boolean;
begin
  if not TokenComEmpresa(Req, Res, LEmpresaId) then
    Exit;

  LId := StrToInt64Def(Req.Params['id'], 0);
  if LId <= 0 then
  begin
    ResponderErro(Res, 'Caixa inválido.', THTTPStatus.BadRequest);
    Exit;
  end;

  if not LerDatasDeAte(Req, Res, LDe, LAte, LTemDe, LTemAte) then
    Exit;

  LTipoRaw := UpperCase(Trim(Req.Query['tipo']));
  if LTipoRaw = 'ENTRADA' then
    LTipo := 'E'
  else if LTipoRaw = 'SAIDA' then
    LTipo := 'S'
  else if LTipoRaw = 'VENDA' then
    LTipo := 'V'
  else
    LTipo := LTipoRaw;
  if (LTipo <> '') and (LTipo <> 'E') and (LTipo <> 'S') and (LTipo <> 'V') then
  begin
    ResponderErro(Res, 'Tipo de movimento inválido (use E, S ou V).',
      THTTPStatus.BadRequest);
    Exit;
  end;

  LConexao := TConexao.GetInstance;
  LQuery := TSQLQuery.Create(nil);
  LArray := TJSONArray.Create;
  try
    try
      if not CaixaNaEmpresa(LConexao, LId, LEmpresaId) then
      begin
        ResponderErro(Res, 'Caixa não encontrado.', THTTPStatus.NotFound);
        Exit;
      end;

      LFrom :=
        'FROM MOVIMENTO_CAIXA MC ' +
        'JOIN CAIXA C ON C.ID = MC.CAIXA_ID ' +
        'LEFT JOIN USUARIO U ON U.ID = MC.USUARIO_ID ';
      LWhere :=
        'WHERE MC.CAIXA_ID = :CX ' +
        'AND (C.EMPRESA_ID = :EMP OR C.EMPRESA_ID IS NULL) ';
      if LTipo <> '' then
        LWhere := LWhere + 'AND MC.TIPO = :TIPO ';
      if LTemDe then
        LWhere := LWhere + 'AND MC.DATA_MOVIMENTO >= :DE ';
      if LTemAte then
        LWhere := LWhere + 'AND MC.DATA_MOVIMENTO < :DF ';

      LQuery.DataBase := LConexao.Connection;
      LQuery.Transaction := LConexao.Transaction;
      LerPaginacao(Req, P);

      if P.Ativa then
      begin
        LQuery.SQL.Text := 'SELECT COUNT(*) ' + LFrom + LWhere;
        LQuery.ParamByName('CX').AsLargeInt := LId;
        LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
        if LTipo <> '' then
          LQuery.ParamByName('TIPO').AsString := LTipo;
        if LTemDe then
          LQuery.ParamByName('DE').AsDate := LDe;
        if LTemAte then
          LQuery.ParamByName('DF').AsDate := IncDay(LAte, 1);
        LQuery.Open;
        LTotal := LQuery.Fields[0].AsLargeInt;
        LQuery.Close;
      end
      else
        LTotal := 0;

      LSql :=
        'SELECT MC.ID, MC.CAIXA_ID, MC.TIPO, ' +
        'CASE MC.TIPO WHEN ''E'' THEN ''ENTRADA'' WHEN ''S'' THEN ''SAIDA'' ' +
        'WHEN ''V'' THEN ''VENDA'' ELSE MC.TIPO END AS TIPO_DESC, ' +
        'MC.VALOR, MC.DESCRICAO, MC.DATA_MOVIMENTO, MC.USUARIO_ID, ' +
        'U.NOME AS USUARIO, MC.PEDIDO_VENDA_ID, MC.FORMA_PAGAMENTO_ID ' +
        LFrom + LWhere + 'ORDER BY MC.ID DESC ';
      if P.Ativa then
        LSql := LSql + 'ROWS :LINI TO :LIMF'
      else
        LSql := LSql + 'ROWS 100';
      LQuery.SQL.Text := LSql;
      LQuery.ParamByName('CX').AsLargeInt := LId;
      LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      if LTipo <> '' then
        LQuery.ParamByName('TIPO').AsString := LTipo;
      if LTemDe then
        LQuery.ParamByName('DE').AsDate := LDe;
      if LTemAte then
        LQuery.ParamByName('DF').AsDate := IncDay(LAte, 1);
      if P.Ativa then
      begin
        LQuery.ParamByName('LINI').AsInteger := PrimeiraLinha(P);
        LQuery.ParamByName('LIMF').AsInteger := UltimaLinha(P);
      end;
      LQuery.Open;

      while not LQuery.EOF do
      begin
        LObj := TJSONObject.Create;
        LObj.Add('id', CampoInteiro(LQuery, 'ID'));
        LObj.Add('caixa_id', CampoInteiro(LQuery, 'CAIXA_ID'));
        LObj.Add('tipo', CampoTextoTrim(LQuery, 'TIPO'));
        LObj.Add('tipo_desc', CampoTextoTrim(LQuery, 'TIPO_DESC'));
        LObj.Add('valor', CampoDouble(LQuery, 'VALOR'));
        LObj.Add('descricao', CampoTextoTrim(LQuery, 'DESCRICAO'));
        LObj.Add('data_movimento', CampoDataISO(LQuery, 'DATA_MOVIMENTO'));
        LObj.Add('usuario_id', CampoInteiro(LQuery, 'USUARIO_ID'));
        LObj.Add('usuario', CampoTextoTrim(LQuery, 'USUARIO'));
        LObj.Add('pedido_venda_id', CampoInteiro(LQuery, 'PEDIDO_VENDA_ID'));
        LObj.Add('forma_pagamento_id',
          CampoInteiro(LQuery, 'FORMA_PAGAMENTO_ID'));
        LArray.Add(LObj);
        LQuery.Next;
      end;

      if P.Ativa then
        EnviarPagina(Res, LArray, LTotal, P)
      else
        Res.Send(LArray.AsJSON).Status(THTTPStatus.OK);
    except
      on E: Exception do
        ResponderErro(Res, 'Falha ao listar movimentos do caixa: ' + E.Message,
          THTTPStatus.InternalServerError);
    end;
  finally
    LArray.Free;
    LQuery.Free;
  end;
end;

procedure RegistrarRotasCaixa;
begin
  THorse.Get('/api/caixa', @GetCaixas);
  THorse.Get('/api/caixa/:id', @GetCaixaById);
  THorse.Get('/api/caixa/:id/resumo', @GetCaixaResumo);
  THorse.Get('/api/caixa/:id/movimentos', @GetCaixaMovimentos);
end;

end.

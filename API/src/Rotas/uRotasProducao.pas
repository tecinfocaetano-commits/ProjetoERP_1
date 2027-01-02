unit uRotasProducao;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Rotas de Produção (bipagem de talões)
  Endpoints:
    POST /api/producao/bipar     { "codigo": "...", "origem": "..." }
    GET  /api/producao/bipagens?limite=50

  A regra de negócio é a MESMA do desktop: executada por
  uProducaoBipagem.ExecutarBipagemTalao (unit compartilhada),
  com EMPRESA_ID/USUARIO_ID vindos do JWT — nunca do corpo.
  ============================================================ }

interface

uses
  Horse;

procedure RegistrarRotasProducao;

implementation

uses
  SysUtils, DateUtils, fpjson, jsonparser, SQLDB, IBConnection,
  uConexao, uMiddlewareJWT, uProducaoBipagem, uRotasComum, uPaginacao,
  uMapaProducaoStatus;

function ErroJSON(const AMensagem: string): string;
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

procedure PostBiparTalao(Req: THorseRequest; Res: THorseResponse);
var
  LData: TJSONData;
  LBody: TJSONObject;
  LConexao: TConexao;
  LUsuarioId, LEmpresaId: Int64;
  LCodigo, LOrigem: string;
  LBip: TBipagemTalao;
  LObj: TJSONObject;
begin
  LData := nil;
  try
    try
      LData := GetJSON(Req.Body);
    except
      LData := nil;
    end;
    if not (LData is TJSONObject) then
    begin
      Res.Send(ErroJSON('Corpo da requisição inválido (objeto JSON esperado)'))
        .Status(THTTPStatus.BadRequest);
      Exit;
    end;

    DadosDoToken(Req, LUsuarioId, LEmpresaId);
    if LEmpresaId <= 0 then
    begin
      Res.Send(ErroJSON('Token sem empresa. Entre novamente.'))
        .Status(THTTPStatus.Unauthorized);
      Exit;
    end;

    LBody := TJSONObject(LData);
    LData := nil; { posse passa para LBody — evita double-free no finally }
    try
      LCodigo := LBody.Get('codigo', '');
      LOrigem := LBody.Get('origem', 'API');
    finally
      LBody.Free;
    end;

    if Trim(LCodigo) = '' then
    begin
      Res.Send(ErroJSON('Informe o código de barras do talão.'))
        .Status(THTTPStatus.BadRequest);
      Exit;
    end;

    LConexao := TConexao.GetInstance;
    LConexao.IniciarTransacao;
    try
      LBip := ExecutarBipagemTalao(LConexao.Connection,
        LConexao.Transaction, LEmpresaId, LUsuarioId, LCodigo, LOrigem);
      LConexao.Confirmar;
    except
      on E: Exception do
      begin
        LConexao.Cancelar;
        Res.Send(ErroJSON('Falha ao processar a bipagem: ' + E.Message))
          .Status(THTTPStatus.InternalServerError);
        Exit;
      end;
    end;

    LObj := TJSONObject.Create;
    try
      LObj.Add('resultado', LBip.Resultado);
      LObj.Add('mensagem', LBip.Mensagem);
      LObj.Add('etapa', LBip.Etapa);
      LObj.Add('codigo_barras', LBip.CodigoBarras);
      LObj.Add('talão_id', LBip.TalaoId);
      LObj.Add('numero_talao', LBip.NumeroTalao);
      LObj.Add('produto', LBip.Produto);
      LObj.Add('quantidade', LBip.Quantidade);
      LObj.Add('status_anterior', LBip.StatusAnterior);
      LObj.Add('status_novo', LBip.StatusNovo);
      LObj.Add('mapa_id', LBip.MapaId);
      LObj.Add('mapa_numero', LBip.MapaNumero);
      LObj.Add('mapa_concluido', LBip.MapaConcluido);
      Res.Send(LObj.AsJSON).Status(THTTPStatus.OK);
    finally
      LObj.Free;
    end;
  finally
    if LData <> nil then
      LData.Free;
  end;
end;

{ GET /api/producao/bipagens?limite=50 — últimas bipagens da empresa.
  TALAO_BIPAGEM não tem EMPRESA_ID: o isolamento é pelo USUARIO que
  bipou (USUARIO.EMPRESA_ID = empresa do token). TALAO_ID = 0 marca
  código inexistente, então o join com TALAO é LEFT. }
procedure GetBipagens(Req: THorseRequest; Res: THorseResponse);
var
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LUsuarioId, LEmpresaId: Int64;
  LLimite: Integer;
  LArr: TJSONArray;
  LObj: TJSONObject;
  LParam: string;
begin
  DadosDoToken(Req, LUsuarioId, LEmpresaId);
  if LEmpresaId <= 0 then
  begin
    Res.Send(ErroJSON('Token sem empresa. Entre novamente.'))
      .Status(THTTPStatus.Unauthorized);
    Exit;
  end;

  LLimite := StrToIntDef(Req.Query['limite'], 50);
  if (LLimite <= 0) or (LLimite > 500) then
    LLimite := 50;

  LConexao := TConexao.GetInstance;
  LQuery := TSQLQuery.Create(nil);
  LArr := TJSONArray.Create;
  try
    LConexao.IniciarTransacao;
    try
      LQuery.DataBase := LConexao.Connection;
      LQuery.Transaction := LConexao.Transaction;
      LQuery.SQL.Text :=
      'SELECT FIRST ' + IntToStr(LLimite) + ' ' +
      '  B.ID, B.DATA_HORA, B.ETAPA, B.ORIGEM, B.RESULTADO, ' +
      '  B.OBSERVACAO, B.USUARIO_ID, U.NOME AS OPERADOR, ' +
      '  T.NUMERO AS NUMERO_TALAO, T.CODIGO_BARRAS, T.STATUS AS STATUS_TALAO ' +
      'FROM TALAO_BIPAGEM B ' +
      '  JOIN USUARIO U ON U.ID = B.USUARIO_ID ' +
      '  LEFT JOIN TALAO T ON T.ID = B.TALAO_ID ' +
      'WHERE U.EMPRESA_ID = :EMP ' +
      'ORDER BY B.DATA_HORA DESC, B.ID DESC';
    LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
    LQuery.Open;
    while not LQuery.EOF do
    begin
      { a TJSONArray passa a ser dona do objeto — não liberar aqui }
      LObj := TJSONObject.Create;
      LObj.Add('id', LQuery.FieldByName('ID').AsLargeInt);
        LObj.Add('data_hora', LQuery.FieldByName('DATA_HORA').AsString);
        LObj.Add('etapa', LQuery.FieldByName('ETAPA').AsString);
        LObj.Add('origem', LQuery.FieldByName('ORIGEM').AsString);
        LObj.Add('resultado', LQuery.FieldByName('RESULTADO').AsString);
        LParam := LQuery.FieldByName('OBSERVACAO').AsString;
        if LParam <> '' then
          LObj.Add('observacao', LParam);
        LObj.Add('usuario_id', LQuery.FieldByName('USUARIO_ID').AsLargeInt);
        LObj.Add('operador', LQuery.FieldByName('OPERADOR').AsString);
        if not LQuery.FieldByName('NUMERO_TALAO').IsNull then
        begin
          LObj.Add('numero_talao',
            LQuery.FieldByName('NUMERO_TALAO').AsInteger);
          LObj.Add('codigo_barras',
            LQuery.FieldByName('CODIGO_BARRAS').AsString);
          LObj.Add('status_talao',
            LQuery.FieldByName('STATUS_TALAO').AsString);
        end;
        LArr.Add(LObj);
      LQuery.Next;
    end;
    LConexao.Confirmar;
    Res.Send(LArr.AsJSON).Status(THTTPStatus.OK);
  except
    on E: Exception do
    begin
      try
        LConexao.Cancelar;
      except
      end;
      Res.Send(ErroJSON('Falha ao listar bipagens: ' + E.Message))
        .Status(THTTPStatus.InternalServerError);
    end;
    end;
  finally
    LArr.Free;
    LQuery.Free;
  end;
end;

{ ------------------------------------------------------------------
  F2 - espelho de leitura da Produção
  ------------------------------------------------------------------ }
function StatusTalaoValido(const ACodigo: string): Boolean;
begin
  Result := (ACodigo = 'GERADO') or (ACodigo = 'IMPRESSO') or
    (ACodigo = 'EM_PRODUCAO') or (ACodigo = 'CONCLUIDO') or
    (ACodigo = 'CANCELADO');
end;

procedure GetMapas(Req: THorseRequest; Res: THorseResponse);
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
  if (LStatus <> '') and (not uMapaProducaoStatus.CodigoValido(LStatus)) then
  begin
    ResponderErro(Res, 'Status de mapa inválido.',
      THTTPStatus.BadRequest);
    Exit;
  end;

  LFrom :=
    'FROM MAPA_PRODUCAO M ' +
    'JOIN PEDIDO_VENDA PV ON PV.ID = M.PEDIDO_VENDA_ID ' +
    'LEFT JOIN PESSOA C ON C.ID = PV.CLIENTE_ID AND C.TIPO = ''C'' ';
  LWhere := 'WHERE M.EMPRESA_ID = :EMP ';
  if LStatus <> '' then
    LWhere := LWhere + 'AND M.STATUS = :STATUS ';
  if LTemDe then
    LWhere := LWhere + 'AND M.DATA_CRIACAO >= :DI ';
  if LTemAte then
    LWhere := LWhere + 'AND M.DATA_CRIACAO < :DF ';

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
          LQuery.ParamByName('STATUS').AsString := LStatus;
        if LTemDe then
          LQuery.ParamByName('DI').AsDate := LDe;
        if LTemAte then
          LQuery.ParamByName('DF').AsDate := IncDay(LAte, 1);
        LQuery.Open;
        LTotal := LQuery.Fields[0].AsLargeInt;
        LQuery.Close;
      end
      else
        LTotal := 0;

      LSql :=
        'SELECT M.ID, M.NUMERO, M.DATA_CRIACAO, M.DATA_PREVISTA, ' +
        'M.DATA_FIM, M.STATUS, ' +
        uMapaProducaoStatus.SqlCaseStatusMapa('M.STATUS') +
        ' AS STATUS_DESC, PV.NUMERO AS PEDIDO, ' +
        'COALESCE(C.NOME, ''(sem cliente)'') AS CLIENTE, ' +
        '(SELECT COUNT(*) FROM MAPA_PRODUCAO_ITEM MI ' +
        '   WHERE MI.MAPA_PRODUCAO_ID = M.ID ' +
        '     AND MI.STATUS <> ''CANCELADO'') AS ITENS ' +
        LFrom + LWhere + 'ORDER BY M.ID DESC ';
      if P.Ativa then
        LSql := LSql + 'ROWS :LINI TO :LIMF'
      else
        LSql := LSql + 'ROWS 100';
      LQuery.SQL.Text := LSql;
      LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      if LStatus <> '' then
        LQuery.ParamByName('STATUS').AsString := LStatus;
      if LTemDe then
        LQuery.ParamByName('DI').AsDate := LDe;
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
        LObj.Add('numero', CampoInteiro(LQuery, 'NUMERO'));
        LObj.Add('data_criacao', CampoDataHoraISO(LQuery, 'DATA_CRIACAO'));
        LObj.Add('data_prevista', CampoDataISO(LQuery, 'DATA_PREVISTA'));
        LObj.Add('data_fim', CampoDataHoraISO(LQuery, 'DATA_FIM'));
        LObj.Add('status', CampoTextoTrim(LQuery, 'STATUS'));
        LObj.Add('status_desc', CampoTextoTrim(LQuery, 'STATUS_DESC'));
        LObj.Add('pedido', CampoTextoTrim(LQuery, 'PEDIDO'));
        LObj.Add('cliente', CampoTextoTrim(LQuery, 'CLIENTE'));
        LObj.Add('itens', CampoInteiro(LQuery, 'ITENS'));
        LArray.Add(LObj);
        LQuery.Next;
      end;

      if P.Ativa then
        EnviarPagina(Res, LArray, LTotal, P)
      else
        Res.Send(LArray.AsJSON).Status(THTTPStatus.OK);
    except
      on E: Exception do
        ResponderErro(Res, 'Falha ao listar mapas de produção: ' + E.Message,
          THTTPStatus.InternalServerError);
    end;
  finally
    LArray.Free;
    LQuery.Free;
  end;
end;

procedure GetMapaById(Req: THorseRequest; Res: THorseResponse);
var
  LEmpresaId, LId: Int64;
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LObj, LProg: TJSONObject;
  LItens: TJSONArray;
  LItem: TJSONObject;
  LTotal, LProduzido, LEmProducao, LPendente: Double;
begin
  if not TokenComEmpresa(Req, Res, LEmpresaId) then
    Exit;

  LId := StrToInt64Def(Req.Params['id'], 0);
  if LId <= 0 then
  begin
    ResponderErro(Res, 'Mapa inválido.', THTTPStatus.BadRequest);
    Exit;
  end;

  LConexao := TConexao.GetInstance;
  LQuery := TSQLQuery.Create(nil);
  LObj := nil;
  try
    try
      LQuery.DataBase := LConexao.Connection;
      LQuery.Transaction := LConexao.Transaction;
      LQuery.SQL.Text :=
        'SELECT M.ID, M.NUMERO, M.DATA_CRIACAO, M.DATA_PREVISTA, ' +
        'M.DATA_FIM, M.DATA_INICIO, M.DATA_CANCELAMENTO, M.STATUS, ' +
        uMapaProducaoStatus.SqlCaseStatusMapa('M.STATUS') +
        ' AS STATUS_DESC, PV.NUMERO AS PEDIDO, ' +
        'COALESCE(C.NOME, ''(sem cliente)'') AS CLIENTE, ' +
        'M.OBSERVACAO, M.MOTIVO_CANCELAMENTO, M.PEDIDO_VENDA_ID ' +
        'FROM MAPA_PRODUCAO M ' +
        'JOIN PEDIDO_VENDA PV ON PV.ID = M.PEDIDO_VENDA_ID ' +
        'LEFT JOIN PESSOA C ON C.ID = PV.CLIENTE_ID AND C.TIPO = ''C'' ' +
        'WHERE M.ID = :ID AND M.EMPRESA_ID = :EMP';
      LQuery.ParamByName('ID').AsLargeInt := LId;
      LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      LQuery.Open;
      if LQuery.IsEmpty then
      begin
        ResponderErro(Res, 'Mapa de produção não encontrado.',
          THTTPStatus.NotFound);
        Exit;
      end;

      LObj := TJSONObject.Create;
      LObj.Add('id', CampoInteiro(LQuery, 'ID'));
      LObj.Add('numero', CampoInteiro(LQuery, 'NUMERO'));
      LObj.Add('data_criacao', CampoDataHoraISO(LQuery, 'DATA_CRIACAO'));
      LObj.Add('data_prevista', CampoDataISO(LQuery, 'DATA_PREVISTA'));
      LObj.Add('data_inicio', CampoDataHoraISO(LQuery, 'DATA_INICIO'));
      LObj.Add('data_fim', CampoDataHoraISO(LQuery, 'DATA_FIM'));
      LObj.Add('data_cancelamento',
        CampoDataHoraISO(LQuery, 'DATA_CANCELAMENTO'));
      LObj.Add('status', CampoTextoTrim(LQuery, 'STATUS'));
      LObj.Add('status_desc', CampoTextoTrim(LQuery, 'STATUS_DESC'));
      LObj.Add('pedido', CampoTextoTrim(LQuery, 'PEDIDO'));
      LObj.Add('pedido_venda_id', CampoInteiro(LQuery, 'PEDIDO_VENDA_ID'));
      LObj.Add('cliente', CampoTextoTrim(LQuery, 'CLIENTE'));
      LObj.Add('observacao', CampoTextoTrim(LQuery, 'OBSERVACAO'));
      LObj.Add('motivo_cancelamento',
        CampoTextoTrim(LQuery, 'MOTIVO_CANCELAMENTO'));
      LQuery.Close;

      { progresso: mesma regra de TProducaoService.ProgressoMapa }
      LQuery.SQL.Text :=
        'SELECT ' +
        '  CAST(COALESCE((SELECT SUM(MI.QUANTIDADE) FROM MAPA_PRODUCAO_ITEM MI ' +
        '      JOIN MAPA_PRODUCAO M ON M.ID = MI.MAPA_PRODUCAO_ID ' +
        '      WHERE MI.MAPA_PRODUCAO_ID = :ID AND MI.STATUS <> ''CANCELADO'' ' +
        '        AND M.EMPRESA_ID = :EMP), 0) AS NUMERIC(18,4)) AS TOTAL, ' +
        '  CAST(COALESCE((SELECT SUM(T.QUANTIDADE) FROM TALAO T ' +
        '      JOIN MAPA_PRODUCAO_ITEM MI ON MI.ID = T.MAPA_PRODUCAO_ITEM_ID ' +
        '      JOIN MAPA_PRODUCAO M ON M.ID = MI.MAPA_PRODUCAO_ID ' +
        '      WHERE MI.MAPA_PRODUCAO_ID = :ID AND T.STATUS = ''CONCLUIDO'' ' +
        '        AND M.EMPRESA_ID = :EMP), 0) AS NUMERIC(18,4)) AS PRODUZIDO, ' +
        '  CAST(COALESCE((SELECT SUM(T.QUANTIDADE) FROM TALAO T ' +
        '      JOIN MAPA_PRODUCAO_ITEM MI ON MI.ID = T.MAPA_PRODUCAO_ITEM_ID ' +
        '      JOIN MAPA_PRODUCAO M ON M.ID = MI.MAPA_PRODUCAO_ID ' +
        '      WHERE MI.MAPA_PRODUCAO_ID = :ID ' +
        '        AND T.STATUS IN (''GERADO'', ''IMPRESSO'', ''EM_PRODUCAO'') ' +
        '        AND M.EMPRESA_ID = :EMP), 0) AS NUMERIC(18,4)) AS EM_PRODUCAO ' +
        'FROM RDB$DATABASE';
      LQuery.ParamByName('ID').AsLargeInt := LId;
      LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      LQuery.Open;
      LTotal := CampoDouble(LQuery, 'TOTAL');
      LProduzido := CampoDouble(LQuery, 'PRODUZIDO');
      LEmProducao := CampoDouble(LQuery, 'EM_PRODUCAO');
      LPendente := LTotal - LProduzido - LEmProducao;
      if LPendente < 0 then
        LPendente := 0;
      LQuery.Close;

      LProg := TJSONObject.Create;
      LProg.Add('total', LTotal);
      LProg.Add('produzido', LProduzido);
      LProg.Add('em_producao', LEmProducao);
      LProg.Add('pendente', LPendente);
      LObj.Add('progresso', LProg);

      LQuery.SQL.Text :=
        'SELECT MI.ID, MI.PRODUTO_ID, COALESCE(PR.CODIGO, '''') AS CODIGO, ' +
        'COALESCE(PR.DESCRICAO, '''') AS DESCRICAO, MI.STATUS, ' +
        'CASE MI.STATUS WHEN ''PENDENTE'' THEN ''Pendente'' ' +
        '     WHEN ''EM_PRODUCAO'' THEN ''Em produção'' ' +
        '     WHEN ''CONCLUIDO'' THEN ''Concluído'' ' +
        '     WHEN ''CANCELADO'' THEN ''Cancelado'' ELSE MI.STATUS END AS STATUS_DESC, ' +
        'MI.QUANTIDADE, ' +
        '(SELECT COUNT(*) FROM TALAO T WHERE T.MAPA_PRODUCAO_ITEM_ID = MI.ID ' +
        '   AND T.STATUS <> ''CANCELADO'') AS TALOES, ' +
        '(SELECT COUNT(*) FROM TALAO T WHERE T.MAPA_PRODUCAO_ITEM_ID = MI.ID ' +
        '   AND T.STATUS = ''CONCLUIDO'') AS CONCLUIDOS, ' +
        'CAST(COALESCE((SELECT SUM(T.QUANTIDADE) FROM TALAO T ' +
        '   WHERE T.MAPA_PRODUCAO_ITEM_ID = MI.ID ' +
        '     AND T.STATUS = ''CONCLUIDO''), 0) AS NUMERIC(18,4)) AS PRODUZIDO ' +
        'FROM MAPA_PRODUCAO_ITEM MI ' +
        'LEFT JOIN PRODUTO PR ON PR.ID = MI.PRODUTO_ID ' +
        'WHERE MI.MAPA_PRODUCAO_ID = :ID ORDER BY MI.ID';
      LQuery.ParamByName('ID').AsLargeInt := LId;
      LQuery.Open;

      LItens := TJSONArray.Create;
      try
        while not LQuery.EOF do
        begin
          LItem := TJSONObject.Create;
          LItem.Add('id', CampoInteiro(LQuery, 'ID'));
          LItem.Add('produto_id', CampoInteiro(LQuery, 'PRODUTO_ID'));
          LItem.Add('codigo', CampoTextoTrim(LQuery, 'CODIGO'));
          LItem.Add('descricao', CampoTextoTrim(LQuery, 'DESCRICAO'));
          LItem.Add('status', CampoTextoTrim(LQuery, 'STATUS'));
          LItem.Add('status_desc', CampoTextoTrim(LQuery, 'STATUS_DESC'));
          LItem.Add('quantidade', CampoDouble(LQuery, 'QUANTIDADE'));
          LItem.Add('taloes', CampoInteiro(LQuery, 'TALOES'));
          LItem.Add('concluidos', CampoInteiro(LQuery, 'CONCLUIDOS'));
          LItem.Add('produzido', CampoDouble(LQuery, 'PRODUZIDO'));
          LItens.Add(LItem);
          LQuery.Next;
        end;
      except
        LItens.Free;
        raise;
      end;
      LObj.Add('itens', LItens);

      Res.Send(LObj.AsJSON).Status(THTTPStatus.OK);
    except
      on E: Exception do
        ResponderErro(Res, 'Falha ao carregar o mapa de produção: ' + E.Message,
          THTTPStatus.InternalServerError);
    end;
  finally
    LObj.Free;
    LQuery.Free;
  end;
end;

procedure GetMapaTaloes(Req: THorseRequest; Res: THorseResponse);
var
  LEmpresaId, LId, LTotal: Int64;
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LArray: TJSONArray;
  LObj: TJSONObject;
  P: TPaginacao;
  LSql, LFrom, LWhere, LStatus: string;
begin
  if not TokenComEmpresa(Req, Res, LEmpresaId) then
    Exit;

  LId := StrToInt64Def(Req.Params['id'], 0);
  if LId <= 0 then
  begin
    ResponderErro(Res, 'Mapa inválido.', THTTPStatus.BadRequest);
    Exit;
  end;

  LStatus := UpperCase(Trim(Req.Query['status']));
  if (LStatus <> '') and (not StatusTalaoValido(LStatus)) then
  begin
    ResponderErro(Res, 'Status de talão inválido.',
      THTTPStatus.BadRequest);
    Exit;
  end;

  LConexao := TConexao.GetInstance;
  LQuery := TSQLQuery.Create(nil);
  LArray := TJSONArray.Create;
  try
    try
      LQuery.DataBase := LConexao.Connection;
      LQuery.Transaction := LConexao.Transaction;

      LQuery.SQL.Text :=
        'SELECT FIRST 1 M.ID FROM MAPA_PRODUCAO M ' +
        'WHERE M.ID = :ID AND M.EMPRESA_ID = :EMP';
      LQuery.ParamByName('ID').AsLargeInt := LId;
      LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      LQuery.Open;
      if LQuery.IsEmpty then
      begin
        LQuery.Close;
        ResponderErro(Res, 'Mapa de produção não encontrado.',
          THTTPStatus.NotFound);
        Exit;
      end;
      LQuery.Close;

      LFrom :=
        'FROM TALAO T ' +
        'JOIN MAPA_PRODUCAO_ITEM MI ON MI.ID = T.MAPA_PRODUCAO_ITEM_ID ' +
        'JOIN MAPA_PRODUCAO M ON M.ID = MI.MAPA_PRODUCAO_ID ' +
        'JOIN PEDIDO_VENDA PV ON PV.ID = M.PEDIDO_VENDA_ID ' +
        'LEFT JOIN PESSOA C ON C.ID = PV.CLIENTE_ID AND C.TIPO = ''C'' ' +
        'LEFT JOIN PRODUTO PR ON PR.ID = MI.PRODUTO_ID ';
      LWhere := 'WHERE M.ID = :ID AND M.EMPRESA_ID = :EMP ';
      if LStatus <> '' then
        LWhere := LWhere + 'AND T.STATUS = :STS ';

      LerPaginacao(Req, P);
      if P.Ativa then
      begin
        LQuery.SQL.Text := 'SELECT COUNT(*) ' + LFrom + LWhere;
        LQuery.ParamByName('ID').AsLargeInt := LId;
        LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
        if LStatus <> '' then
          LQuery.ParamByName('STS').AsString := LStatus;
        LQuery.Open;
        LTotal := LQuery.Fields[0].AsLargeInt;
        LQuery.Close;
      end
      else
        LTotal := 0;

      LSql :=
        'SELECT T.ID, T.NUMERO, T.SEQUENCIA, ' +
        'CAST(T.QUANTIDADE AS NUMERIC(15,4)) AS QUANTIDADE, ' +
        'T.CODIGO_BARRAS, T.DATA_GERACAO, ' +
        'COALESCE(T.QTD_IMPRESSOES, 0) AS QTD_IMPRESSOES, T.STATUS, ' +
        'CASE T.STATUS WHEN ''GERADO'' THEN ''Gerado'' ' +
        '     WHEN ''IMPRESSO'' THEN ''Impresso'' ' +
        '     WHEN ''EM_PRODUCAO'' THEN ''Em produção'' ' +
        '     WHEN ''CONCLUIDO'' THEN ''Concluído'' ' +
        '     WHEN ''CANCELADO'' THEN ''Cancelado'' ELSE T.STATUS END AS STATUS_DESC, ' +
        'COALESCE(PR.CODIGO, '''') || CASE WHEN PR.DESCRICAO IS NULL THEN '''' ' +
        '     ELSE '' - '' || PR.DESCRICAO END AS PRODUTO, ' +
        'M.NUMERO AS MAPA_NUMERO, PV.NUMERO AS PEDIDO_NUMERO, ' +
        'COALESCE(C.NOME, ''(sem cliente)'') AS CLIENTE, M.DATA_PREVISTA ' +
        LFrom + LWhere + 'ORDER BY T.NUMERO, T.ID ';
      if P.Ativa then
        LSql := LSql + 'ROWS :LINI TO :LIMF'
      else
        LSql := LSql + 'ROWS 100';
      LQuery.SQL.Text := LSql;
      LQuery.ParamByName('ID').AsLargeInt := LId;
      LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      if LStatus <> '' then
        LQuery.ParamByName('STS').AsString := LStatus;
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
        LObj.Add('numero', CampoInteiro(LQuery, 'NUMERO'));
        LObj.Add('sequencia', CampoInteiro(LQuery, 'SEQUENCIA'));
        LObj.Add('quantidade', CampoDouble(LQuery, 'QUANTIDADE'));
        LObj.Add('codigo_barras', CampoTextoTrim(LQuery, 'CODIGO_BARRAS'));
        LObj.Add('data_geracao', CampoDataHoraISO(LQuery, 'DATA_GERACAO'));
        LObj.Add('qtd_impressoes', CampoInteiro(LQuery, 'QTD_IMPRESSOES'));
        LObj.Add('status', CampoTextoTrim(LQuery, 'STATUS'));
        LObj.Add('status_desc', CampoTextoTrim(LQuery, 'STATUS_DESC'));
        LObj.Add('produto', CampoTextoTrim(LQuery, 'PRODUTO'));
        LObj.Add('mapa_numero', CampoInteiro(LQuery, 'MAPA_NUMERO'));
        LObj.Add('pedido_numero', CampoTextoTrim(LQuery, 'PEDIDO_NUMERO'));
        LObj.Add('cliente', CampoTextoTrim(LQuery, 'CLIENTE'));
        LObj.Add('data_prevista', CampoDataISO(LQuery, 'DATA_PREVISTA'));
        LArray.Add(LObj);
        LQuery.Next;
      end;

      if P.Ativa then
        EnviarPagina(Res, LArray, LTotal, P)
      else
        Res.Send(LArray.AsJSON).Status(THTTPStatus.OK);
    except
      on E: Exception do
        ResponderErro(Res, 'Falha ao listar talões do mapa: ' + E.Message,
          THTTPStatus.InternalServerError);
    end;
  finally
    LArray.Free;
    LQuery.Free;
  end;
end;

procedure RegistrarRotasProducao;
begin
  THorse.Post('/api/producao/bipar', @PostBiparTalao);
  THorse.Get('/api/producao/bipagens', @GetBipagens);
  THorse.Get('/api/producao/mapas', @GetMapas);
  THorse.Get('/api/producao/mapas/:id', @GetMapaById);
  THorse.Get('/api/producao/mapas/:id/taloes', @GetMapaTaloes);
end;

end.

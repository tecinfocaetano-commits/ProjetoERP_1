unit uRotasFinanceiro;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - FASE 7 - Rotas Financeiro
  Endpoints:
    GET  /api/financeiro
    GET  /api/financeiro/receber
    GET  /api/financeiro/pagar
    POST /api/financeiro/receber/:id/baixa  (F3 Android)
    POST /api/financeiro/pagar/:id/baixa    (F3 Android)

  As baixas usam TContasService (validação, transação e auditoria
  LOG_SISTEMA no próprio Service). A listagem devolve também o
  saldo em aberto (VALOR + JUROS + MULTA - VALOR_PAGO), os valores
  de juros/multa/pago e o status para o app calcular a baixa sem
  alterar o contrato anterior dos campos id/cliente/descricao/valor.
  ============================================================ }

interface

uses
  Horse;

procedure RegistrarRotasFinanceiro;

implementation

uses
  SysUtils, fpjson, jsonparser, SQLDB, uConexao, uMiddlewareJWT, uPaginacao,
  uContasService;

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

procedure EnviarErro(Res: THorseResponse; const AMensagem: string;
  AStatus: THTTPStatus);
begin
  Res.Send(ErroJSON(AMensagem)).Status(AStatus);
end;

{ F3: mensagens do TContasService são erros do cliente (validação,
  conta inexistente/de outra empresa ou status já alterado). Os
  prefixos evitam acentos para não depender do encoding do fonte;
  "baixar a conta (status alterado)" é ASCII e cobre a mensagem de
  concorrência do Service. }
function EhErroValidacao(const AMensagem: string): Boolean;
begin
  Result :=
    (Pos('Conta a pagar', AMensagem) = 1) or
    (Pos('Conta a receber', AMensagem) = 1) or
    (Pos('Os juros', AMensagem) = 1) or
    (Pos('A multa', AMensagem) = 1) or
    (Pos('Apenas contas', AMensagem) = 1) or
    (Pos('A conta j', AMensagem) = 1) or
    (Pos('O valor da baixa', AMensagem) = 1) or
    (Pos('baixar a conta (status alterado)', AMensagem) > 0);
end;

function CorpoJSON(Req: THorseRequest; Res: THorseResponse;
  out LBody: TJSONObject): Boolean;
var
  LData: TJSONData;
begin
  Result := False;
  LBody := nil;
  LData := nil;
  try
    LData := GetJSON(Req.Body);
  except
    LData := nil;
  end;
  if not (LData is TJSONObject) then
  begin
    if LData <> nil then
      LData.Free;
    EnviarErro(Res, 'Corpo da requisição inválido (objeto JSON esperado)',
      THTTPStatus.BadRequest);
    Exit;
  end;
  LBody := TJSONObject(LData);
  Result := True;
end;

procedure GetResumoFinanceiro(Req: THorseRequest; Res: THorseResponse);
var
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LObj: TJSONObject;
  LUsuarioId, LEmpresaId: Int64;
begin
  DadosDoToken(Req, LUsuarioId, LEmpresaId);
  if LEmpresaId <= 0 then
  begin
    Res.Send('{"error":"Token sem empresa. Entre novamente."}')
      .Status(THTTPStatus.Unauthorized);
    Exit;
  end;

  LConexao := TConexao.GetInstance;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := LConexao.Connection;
    LQuery.Transaction := LConexao.Transaction;

    LObj := TJSONObject.Create;

    // Contas a Receber
    // CAST para DOUBLE PRECISION: sem isto o driver devolve o SUM(CASE ...)
    // como BCD nulo (NUMERIC(18,4)), e o resumo saia sempre zerado.
    LQuery.SQL.Text :=
      'SELECT CAST(COALESCE(SUM(CASE WHEN STATUS = ''A'' THEN VALOR ELSE 0 END), 0) AS DOUBLE PRECISION) AS A_RECEBER, ' +
      'CAST(COALESCE(SUM(CASE WHEN STATUS = ''P'' THEN VALOR_PAGO ELSE 0 END), 0) AS DOUBLE PRECISION) AS RECEBIDO ' +
      'FROM CONTA_RECEBER WHERE EMPRESA_ID = :EMP';
    LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
    LQuery.Open;
    LObj.Add('a_receber', LQuery.FieldByName('A_RECEBER').AsFloat);
    LObj.Add('recebido', LQuery.FieldByName('RECEBIDO').AsFloat);
    LQuery.Close;

    // Contas a Pagar
    LQuery.SQL.Text :=
      'SELECT CAST(COALESCE(SUM(CASE WHEN STATUS = ''A'' THEN VALOR ELSE 0 END), 0) AS DOUBLE PRECISION) AS A_PAGAR, ' +
      'CAST(COALESCE(SUM(CASE WHEN STATUS = ''P'' THEN VALOR_PAGO ELSE 0 END), 0) AS DOUBLE PRECISION) AS PAGO ' +
      'FROM CONTA_PAGAR WHERE EMPRESA_ID = :EMP';
    LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
    LQuery.Open;
    LObj.Add('a_pagar', LQuery.FieldByName('A_PAGAR').AsFloat);
    LObj.Add('pago', LQuery.FieldByName('PAGO').AsFloat);
    LQuery.Close;

    // Faturamento do mês
    LQuery.SQL.Text :=
      'SELECT CAST(COALESCE(SUM(TOTAL), 0) AS DOUBLE PRECISION) AS FATURAMENTO_MES ' +
      'FROM PEDIDO_VENDA WHERE STATUS = ''F'' AND EMPRESA_ID = :EMP ' +
      'AND EXTRACT(MONTH FROM DATA_EMISSAO) = EXTRACT(MONTH FROM CURRENT_DATE) ' +
      'AND EXTRACT(YEAR FROM DATA_EMISSAO) = EXTRACT(YEAR FROM CURRENT_DATE)';
    LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
    LQuery.Open;
    LObj.Add('faturamento_mes', LQuery.FieldByName('FATURAMENTO_MES').AsFloat);
    LQuery.Close;

    // Vendas do mês
    LQuery.SQL.Text :=
      'SELECT COUNT(*) AS QTD_VENDAS FROM PEDIDO_VENDA ' +
      'WHERE STATUS IN (''F'', ''A'') AND EMPRESA_ID = :EMP ' +
      'AND EXTRACT(MONTH FROM DATA_EMISSAO) = EXTRACT(MONTH FROM CURRENT_DATE) ' +
      'AND EXTRACT(YEAR FROM DATA_EMISSAO) = EXTRACT(YEAR FROM CURRENT_DATE)';
    LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
    LQuery.Open;
    LObj.Add('vendas_mes', LQuery.FieldByName('QTD_VENDAS').AsInteger);

    Res.Send(LObj.AsJSON).Status(THTTPStatus.OK);
    LObj.Free;
  finally
    LQuery.Free;
  end;
end;

procedure GetContasReceber(Req: THorseRequest; Res: THorseResponse);
var
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LArray: TJSONArray;
  LObj: TJSONObject;
  LUsuarioId, LEmpresaId: Int64;
  P: TPaginacao;
  LTotal: Int64;
  LSql: string;
begin
  DadosDoToken(Req, LUsuarioId, LEmpresaId);
  if LEmpresaId <= 0 then
  begin
    Res.Send('{"error":"Token sem empresa. Entre novamente."}')
      .Status(THTTPStatus.Unauthorized);
    Exit;
  end;

  LConexao := TConexao.GetInstance;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := LConexao.Connection;
    LQuery.Transaction := LConexao.Transaction;

    LerPaginacao(Req, P);
    if P.Ativa then
    begin
      LQuery.SQL.Text :=
        'SELECT COUNT(*) FROM CONTA_RECEBER CR ' +
        'WHERE CR.STATUS = ''A'' AND CR.EMPRESA_ID = :EMP';
      LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      LQuery.Open;
      LTotal := LQuery.Fields[0].AsLargeInt;
      LQuery.Close;
    end
    else
      LTotal := 0;

    LSql :=
      'SELECT CR.ID, C.NOME AS CLIENTE, CR.DESCRICAO, CR.VALOR, ' +
      'CR.DATA_VENCIMENTO, CR.STATUS, ' +
      'COALESCE(CR.VALOR_PAGO, 0) AS VALOR_PAGO, ' +
      'COALESCE(CR.VALOR_JUROS, 0) AS VALOR_JUROS, ' +
      'COALESCE(CR.VALOR_MULTA, 0) AS VALOR_MULTA, ' +
      '(COALESCE(CR.VALOR, 0) + COALESCE(CR.VALOR_JUROS, 0) + ' +
      ' COALESCE(CR.VALOR_MULTA, 0) - COALESCE(CR.VALOR_PAGO, 0)) AS SALDO ' +
      'FROM CONTA_RECEBER CR LEFT JOIN PESSOA C ON C.ID = CR.CLIENTE_ID AND C.TIPO = ''C'' ' +
      'WHERE CR.STATUS = ''A'' AND CR.EMPRESA_ID = :EMP ';
    if P.Ativa then
      LSql := LSql + 'ORDER BY CR.DATA_VENCIMENTO, CR.ID ROWS :LINI TO :LIMF'
    else
      LSql := LSql + 'ORDER BY CR.DATA_VENCIMENTO ROWS 100';
    LQuery.SQL.Text := LSql;
    LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
    if P.Ativa then
    begin
      LQuery.ParamByName('LINI').AsInteger := PrimeiraLinha(P);
      LQuery.ParamByName('LIMF').AsInteger := UltimaLinha(P);
    end;
    LQuery.Open;

    LArray := TJSONArray.Create;
    while not LQuery.EOF do
    begin
      LObj := TJSONObject.Create;
      LObj.Add('id', LQuery.FieldByName('ID').AsLargeInt);
      LObj.Add('cliente', LQuery.FieldByName('CLIENTE').AsString);
      LObj.Add('descricao', LQuery.FieldByName('DESCRICAO').AsString);
      LObj.Add('valor', LQuery.FieldByName('VALOR').AsFloat);
      LObj.Add('vencimento', LQuery.FieldByName('DATA_VENCIMENTO').AsString);
      LObj.Add('status', Trim(LQuery.FieldByName('STATUS').AsString));
      LObj.Add('valor_pago', LQuery.FieldByName('VALOR_PAGO').AsFloat);
      LObj.Add('juros', LQuery.FieldByName('VALOR_JUROS').AsFloat);
      LObj.Add('multa', LQuery.FieldByName('VALOR_MULTA').AsFloat);
      LObj.Add('saldo', LQuery.FieldByName('SALDO').AsFloat);
      LArray.Add(LObj);
      LQuery.Next;
    end;
    if P.Ativa then
      EnviarPagina(Res, LArray, LTotal, P)
    else
      Res.Send(LArray.AsJSON).Status(THTTPStatus.OK);
    LArray.Free;
  finally
    LQuery.Free;
  end;
end;

procedure GetContasPagar(Req: THorseRequest; Res: THorseResponse);
var
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LArray: TJSONArray;
  LObj: TJSONObject;
  LUsuarioId, LEmpresaId: Int64;
  P: TPaginacao;
  LTotal: Int64;
  LSql: string;
begin
  DadosDoToken(Req, LUsuarioId, LEmpresaId);
  if LEmpresaId <= 0 then
  begin
    Res.Send('{"error":"Token sem empresa. Entre novamente."}')
      .Status(THTTPStatus.Unauthorized);
    Exit;
  end;

  LConexao := TConexao.GetInstance;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := LConexao.Connection;
    LQuery.Transaction := LConexao.Transaction;

    LerPaginacao(Req, P);
    if P.Ativa then
    begin
      LQuery.SQL.Text :=
        'SELECT COUNT(*) FROM CONTA_PAGAR CP ' +
        'WHERE CP.STATUS = ''A'' AND CP.EMPRESA_ID = :EMP';
      LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      LQuery.Open;
      LTotal := LQuery.Fields[0].AsLargeInt;
      LQuery.Close;
    end
    else
      LTotal := 0;

    LSql :=
      'SELECT CP.ID, COALESCE(F.NOME_FANTASIA, F.NOME) AS FORNECEDOR, CP.DESCRICAO, CP.VALOR, ' +
      'CP.DATA_VENCIMENTO, CP.STATUS, ' +
      'COALESCE(CP.VALOR_PAGO, 0) AS VALOR_PAGO, ' +
      'COALESCE(CP.VALOR_JUROS, 0) AS VALOR_JUROS, ' +
      'COALESCE(CP.VALOR_MULTA, 0) AS VALOR_MULTA, ' +
      '(COALESCE(CP.VALOR, 0) + COALESCE(CP.VALOR_JUROS, 0) + ' +
      ' COALESCE(CP.VALOR_MULTA, 0) - COALESCE(CP.VALOR_PAGO, 0)) AS SALDO ' +
      'FROM CONTA_PAGAR CP LEFT JOIN PESSOA F ON F.ID = CP.FORNECEDOR_ID AND F.TIPO = ''F'' ' +
      'WHERE CP.STATUS = ''A'' AND CP.EMPRESA_ID = :EMP ';
    if P.Ativa then
      LSql := LSql + 'ORDER BY CP.DATA_VENCIMENTO, CP.ID ROWS :LINI TO :LIMF'
    else
      LSql := LSql + 'ORDER BY CP.DATA_VENCIMENTO ROWS 100';
    LQuery.SQL.Text := LSql;
    LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
    if P.Ativa then
    begin
      LQuery.ParamByName('LINI').AsInteger := PrimeiraLinha(P);
      LQuery.ParamByName('LIMF').AsInteger := UltimaLinha(P);
    end;
    LQuery.Open;

    LArray := TJSONArray.Create;
    while not LQuery.EOF do
    begin
      LObj := TJSONObject.Create;
      LObj.Add('id', LQuery.FieldByName('ID').AsLargeInt);
      LObj.Add('fornecedor', LQuery.FieldByName('FORNECEDOR').AsString);
      LObj.Add('descricao', LQuery.FieldByName('DESCRICAO').AsString);
      LObj.Add('valor', LQuery.FieldByName('VALOR').AsFloat);
      LObj.Add('vencimento', LQuery.FieldByName('DATA_VENCIMENTO').AsString);
      LObj.Add('status', Trim(LQuery.FieldByName('STATUS').AsString));
      LObj.Add('valor_pago', LQuery.FieldByName('VALOR_PAGO').AsFloat);
      LObj.Add('juros', LQuery.FieldByName('VALOR_JUROS').AsFloat);
      LObj.Add('multa', LQuery.FieldByName('VALOR_MULTA').AsFloat);
      LObj.Add('saldo', LQuery.FieldByName('SALDO').AsFloat);
      LArray.Add(LObj);
      LQuery.Next;
    end;
    if P.Ativa then
      EnviarPagina(Res, LArray, LTotal, P)
    else
      Res.Send(LArray.AsJSON).Status(THTTPStatus.OK);
    LArray.Free;
  finally
    LQuery.Free;
  end;
end;

{ F3: baixa total/parcial de uma conta em aberto. O corpo tem os campos
  opcionais valor_pago (0 = saldo em aberto), juros e multa. O Service
  valida empresa/status/saldo, grava VALOR_PAGO/STATUS e audita BAIXA. }
procedure PostBaixaConta(Req: THorseRequest; Res: THorseResponse;
  AReceber: Boolean);
var
  LBody: TJSONObject;
  LData: TJSONData;
  LServico: TContasService;
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LResposta: TJSONObject;
  LUsuarioId, LEmpresaId, LId: Int64;
  LValorPago, LJuros, LMulta: Double;
  LStatus: string;
  LValor, LValorPagoFinal, LJurosFinal, LMultaFinal, LSaldo: Double;
  LTabela: string;
begin
  try
    DadosDoToken(Req, LUsuarioId, LEmpresaId);
    if LEmpresaId <= 0 then
    begin
      EnviarErro(Res, 'Token sem empresa. Entre novamente.',
        THTTPStatus.Unauthorized);
      Exit;
    end;

    LId := StrToInt64Def(Req.Params['id'], 0);

    LBody := nil;
    if Trim(Req.Body) <> '' then
    begin
      LData := nil;
      try
        LData := GetJSON(Req.Body);
      except
        LData := nil;
      end;
      if not (LData is TJSONObject) then
      begin
        if LData <> nil then
          LData.Free;
        EnviarErro(Res, 'Corpo da requisição inválido (objeto JSON esperado)',
          THTTPStatus.BadRequest);
        Exit;
      end;
      LBody := TJSONObject(LData);
    end;

    try
      LValorPago := 0;
      LJuros := 0;
      LMulta := 0;
      if LBody <> nil then
      begin
        LValorPago := LBody.Get('valor_pago', Double(0));
        LJuros := LBody.Get('juros', Double(0));
        LMulta := LBody.Get('multa', Double(0));
      end;

      LServico := TContasService.Create;
      try
        if AReceber then
          LServico.BaixarContaReceber(LId, LValorPago, LJuros, LMulta)
        else
          LServico.BaixarContaPagar(LId, LValorPago, LJuros, LMulta);
      finally
        LServico.Free;
      end;
    finally
      LBody.Free;
    end;

    if AReceber then
      LTabela := 'CONTA_RECEBER'
    else
      LTabela := 'CONTA_PAGAR';

    LConexao := TConexao.GetInstance;
    LQuery := TSQLQuery.Create(nil);
    try
      LQuery.DataBase := LConexao.Connection;
      LQuery.Transaction := LConexao.Transaction;
      LQuery.SQL.Text :=
        'SELECT STATUS, COALESCE(VALOR, 0) AS VALOR, ' +
        'COALESCE(VALOR_PAGO, 0) AS VALOR_PAGO, ' +
        'COALESCE(VALOR_JUROS, 0) AS VALOR_JUROS, ' +
        'COALESCE(VALOR_MULTA, 0) AS VALOR_MULTA ' +
        'FROM ' + LTabela + ' WHERE ID = :ID AND EMPRESA_ID = :EMP';
      LQuery.ParamByName('ID').AsLargeInt := LId;
      LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      LQuery.Open;

      LStatus := '';
      LValor := 0;
      LValorPagoFinal := 0;
      LJurosFinal := 0;
      LMultaFinal := 0;
      if not LQuery.IsEmpty then
      begin
        LStatus := Trim(LQuery.FieldByName('STATUS').AsString);
        LValor := LQuery.FieldByName('VALOR').AsFloat;
        LValorPagoFinal := LQuery.FieldByName('VALOR_PAGO').AsFloat;
        LJurosFinal := LQuery.FieldByName('VALOR_JUROS').AsFloat;
        LMultaFinal := LQuery.FieldByName('VALOR_MULTA').AsFloat;
      end;
      LSaldo := LValor + LJurosFinal + LMultaFinal - LValorPagoFinal;
      if LSaldo < 0 then
        LSaldo := 0;

      LResposta := TJSONObject.Create;
      try
        LResposta.Add('message', 'Baixa registrada com sucesso');
        LResposta.Add('id', LId);
        LResposta.Add('status', LStatus);
        LResposta.Add('valor_pago', LValorPagoFinal);
        LResposta.Add('juros', LJurosFinal);
        LResposta.Add('multa', LMultaFinal);
        LResposta.Add('saldo', LSaldo);
        Res.Send(LResposta.AsJSON).Status(THTTPStatus.OK);
      finally
        LResposta.Free;
      end;
    finally
      LQuery.Free;
    end;
  except
    on E: Exception do
    begin
      if EhErroValidacao(E.Message) then
        EnviarErro(Res, E.Message, THTTPStatus.BadRequest)
      else
        EnviarErro(Res, E.Message, THTTPStatus.InternalServerError);
    end;
  end;
end;

procedure PostBaixaReceber(Req: THorseRequest; Res: THorseResponse);
begin
  PostBaixaConta(Req, Res, True);
end;

procedure PostBaixaPagar(Req: THorseRequest; Res: THorseResponse);
begin
  PostBaixaConta(Req, Res, False);
end;

procedure RegistrarRotasFinanceiro;
begin
  THorse.Get('/api/financeiro', @GetResumoFinanceiro);
  THorse.Get('/api/financeiro/receber', @GetContasReceber);
  THorse.Get('/api/financeiro/pagar', @GetContasPagar);
  THorse.Post('/api/financeiro/receber/:id/baixa', @PostBaixaReceber);
  THorse.Post('/api/financeiro/pagar/:id/baixa', @PostBaixaPagar);
end;

end.

unit uRotasNotas;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - F2 - Espelho de leitura das Notas Fiscais
  Endpoints:
    GET /api/notas/saida          - notas de saída da empresa
    GET /api/notas/saida/:id      - nota de saída + itens
    GET /api/notas/entrada        - notas de entrada da empresa
    GET /api/notas/entrada/:id    - nota de entrada + itens
    GET /api/notas/servico        - notas de serviço (NFS-e) da empresa
    GET /api/notas/servico/:id    - nota de serviço + dados completos

  Regras espelhadas do Desktop (uFrmNotaSaida/uFrmNotaEntrada):
    - isolamento por EMPRESA_ID vindo do JWT;
    - rótulos de status iguais aos das telas;
    - itens com o mesmo cálculo de TOTAL exibido na tela;
    - notas de entrada expõem tipo_documento/provedor e os campos de
      serviço do item (tipo, codigo_servico, municipio_id/municipio_ibge,
      aliquota_iss/valor_iss) da migration 027;
    - XML não é devolvido (apenas o indicador tem_xml).
  Filtros opcionais: status/situacao, de, ate e paginação (uPaginacao).
  ============================================================ }

interface

uses
  Horse;

procedure RegistrarRotasNotas;

implementation

uses
  SysUtils, DateUtils, fpjson, SQLDB, DB,
  uConexao, uRotasComum, uPaginacao;

function StatusNotaSaidaDesc(const ACodigo: string): string;
begin
  case UpCase(Trim(ACodigo)) of
    'A': Result := 'Aberta';
    'P': Result := 'Faturada';
    'C': Result := 'Cancelada';
  else
    Result := Trim(ACodigo);
  end;
end;

function StatusNotaEntradaDesc(const ACodigo: string): string;
begin
  case UpCase(Trim(ACodigo)) of
    'A': Result := 'Aberta';
    'P': Result := 'Processada';
    'C': Result := 'Cancelada';
  else
    Result := Trim(ACodigo);
  end;
end;

function SituacaoServicoValida(const ASituacao: string): Boolean;
begin
  Result := (ASituacao = 'GERADA') or (ASituacao = 'VALIDADA') or
    (ASituacao = 'ASSINADA') or (ASituacao = 'EMITIDA') or
    (ASituacao = 'CANCELADA') or (ASituacao = 'ERRO');
end;

{ ------------------------------------------------------------------
  Notas de saída
  ------------------------------------------------------------------ }
procedure GetNotasSaida(Req: THorseRequest; Res: THorseResponse);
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
  if (LStatus <> '') and (LStatus <> 'A') and (LStatus <> 'P') and
     (LStatus <> 'C') then
  begin
    ResponderErro(Res, 'Status de nota inválido (use A, P ou C).',
      THTTPStatus.BadRequest);
    Exit;
  end;

  LFrom :=
    'FROM NOTA_SAIDA N ' +
    'LEFT JOIN PESSOA C ON C.ID = N.CLIENTE_ID AND C.TIPO = ''C'' ';
  LWhere := 'WHERE N.EMPRESA_ID = :EMP ';
  if LStatus <> '' then
    LWhere := LWhere + 'AND N.STATUS = :STS ';
  if LTemDe then
    LWhere := LWhere + 'AND N.DATA_SAIDA >= :DI ';
  if LTemAte then
    LWhere := LWhere + 'AND N.DATA_SAIDA < :DF ';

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
        'SELECT N.ID, N.NUMERO, N.SERIE, N.MODELO, N.DATA_SAIDA, ' +
        'N.VALOR_TOTAL, N.STATUS, N.CHAVE_ACESSO, ' +
        'COALESCE(C.NOME, ''(sem cliente)'') AS CLIENTE, ' +
        'CASE N.STATUS WHEN ''A'' THEN ''Aberta'' WHEN ''P'' THEN ''Faturada'' ' +
        'WHEN ''C'' THEN ''Cancelada'' ELSE N.STATUS END AS STATUS_DESC ' +
        LFrom + LWhere + 'ORDER BY N.DATA_SAIDA DESC, N.ID DESC ';
      if P.Ativa then
        LSql := LSql + 'ROWS :LINI TO :LIMF'
      else
        LSql := LSql + 'ROWS 100';
      LQuery.SQL.Text := LSql;
      LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      if LStatus <> '' then
        LQuery.ParamByName('STS').AsString := LStatus;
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
        LObj.Add('numero', CampoTextoTrim(LQuery, 'NUMERO'));
        LObj.Add('serie', CampoTextoTrim(LQuery, 'SERIE'));
        LObj.Add('modelo', CampoTextoTrim(LQuery, 'MODELO'));
        LObj.Add('data_saida', CampoDataISO(LQuery, 'DATA_SAIDA'));
        LObj.Add('valor_total', CampoDouble(LQuery, 'VALOR_TOTAL'));
        LObj.Add('status', CampoTextoTrim(LQuery, 'STATUS'));
        LObj.Add('status_desc', CampoTextoTrim(LQuery, 'STATUS_DESC'));
        LObj.Add('chave_acesso', CampoTextoTrim(LQuery, 'CHAVE_ACESSO'));
        LObj.Add('cliente', CampoTextoTrim(LQuery, 'CLIENTE'));
        LArray.Add(LObj);
        LQuery.Next;
      end;

      if P.Ativa then
        EnviarPagina(Res, LArray, LTotal, P)
      else
        Res.Send(LArray.AsJSON).Status(THTTPStatus.OK);
    except
      on E: Exception do
        ResponderErro(Res, 'Falha ao listar notas de saída: ' + E.Message,
          THTTPStatus.InternalServerError);
    end;
  finally
    LArray.Free;
    LQuery.Free;
  end;
end;

procedure GetNotaSaidaById(Req: THorseRequest; Res: THorseResponse);
var
  LEmpresaId, LId: Int64;
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LObj: TJSONObject;
  LArray: TJSONArray;
  LItem: TJSONObject;
  LStatus: string;
begin
  if not TokenComEmpresa(Req, Res, LEmpresaId) then
    Exit;

  LId := StrToInt64Def(Req.Params['id'], 0);
  if LId <= 0 then
  begin
    ResponderErro(Res, 'Nota de saída inválida.', THTTPStatus.BadRequest);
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
        'SELECT N.*, COALESCE(C.NOME, ''(sem cliente)'') AS CLIENTE ' +
        'FROM NOTA_SAIDA N ' +
        'LEFT JOIN PESSOA C ON C.ID = N.CLIENTE_ID AND C.TIPO = ''C'' ' +
        'WHERE N.ID = :ID AND N.EMPRESA_ID = :EMP';
      LQuery.ParamByName('ID').AsLargeInt := LId;
      LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      LQuery.Open;
      if LQuery.IsEmpty then
      begin
        ResponderErro(Res, 'Nota de saída não encontrada.',
          THTTPStatus.NotFound);
        Exit;
      end;

      LObj := TJSONObject.Create;
      LObj.Add('id', CampoInteiro(LQuery, 'ID'));
      LObj.Add('numero', CampoTextoTrim(LQuery, 'NUMERO'));
      LObj.Add('serie', CampoTextoTrim(LQuery, 'SERIE'));
      LObj.Add('modelo', CampoTextoTrim(LQuery, 'MODELO'));
      LObj.Add('chave_acesso', CampoTextoTrim(LQuery, 'CHAVE_ACESSO'));
      LObj.Add('protocolo', CampoTextoTrim(LQuery, 'PROTOCOLO'));
      LObj.Add('natureza_operacao',
        CampoTextoTrim(LQuery, 'NATUREZA_OPERACAO'));
      LObj.Add('cfop', CampoTextoTrim(LQuery, 'CFOP'));
      LObj.Add('data_emissao', CampoDataISO(LQuery, 'DATA_EMISSAO'));
      LObj.Add('data_saida', CampoDataISO(LQuery, 'DATA_SAIDA'));
      LObj.Add('valor_produtos', CampoDouble(LQuery, 'VALOR_PRODUTOS'));
      LObj.Add('valor_frete', CampoDouble(LQuery, 'VALOR_FRETE'));
      LObj.Add('valor_seguro', CampoDouble(LQuery, 'VALOR_SEGURO'));
      LObj.Add('valor_outras', CampoDouble(LQuery, 'VALOR_OUTRAS'));
      LObj.Add('valor_desconto', CampoDouble(LQuery, 'VALOR_DESCONTO'));
      LObj.Add('valor_icms', CampoDouble(LQuery, 'VALOR_ICMS'));
      LObj.Add('valor_total', CampoDouble(LQuery, 'VALOR_TOTAL'));
      LStatus := CampoTextoTrim(LQuery, 'STATUS');
      LObj.Add('status', LStatus);
      LObj.Add('status_desc', StatusNotaSaidaDesc(LStatus));
      LObj.Add('cliente', CampoTextoTrim(LQuery, 'CLIENTE'));
      LObj.Add('cliente_id', CampoInteiro(LQuery, 'CLIENTE_ID'));
      LObj.Add('pedido_venda_id', CampoInteiro(LQuery, 'PEDIDO_VENDA_ID'));
      LObj.Add('condicao_pagamento_id',
        CampoInteiro(LQuery, 'CONDICAO_PAGAMENTO_ID'));
      LObj.Add('forma_pagamento_id',
        CampoInteiro(LQuery, 'FORMA_PAGAMENTO_ID'));
      LObj.Add('transportadora', CampoTextoTrim(LQuery, 'TRANSPORTADORA'));
      LObj.Add('peso_bruto', CampoDouble(LQuery, 'PESO_BRUTO'));
      LObj.Add('peso_liquido', CampoDouble(LQuery, 'PESO_LIQUIDO'));
      LObj.Add('modalidade_frete',
        CampoTextoTrim(LQuery, 'MODALIDADE_FRETE'));
      LObj.Add('observacoes', CampoTextoTrim(LQuery, 'OBSERVACOES'));
      LObj.Add('motivo_cancelamento',
        CampoTextoTrim(LQuery, 'MOTIVO_CANCELAMENTO'));
      LObj.Add('tem_xml', CampoTemTexto(LQuery, 'XML_ARQUIVO'));
      LQuery.Close;

      LQuery.SQL.Text :=
        'SELECT I.ID, I.PRODUTO_ID, COALESCE(P.CODIGO, '''') AS CODIGO, ' +
        'I.DESCRICAO, COALESCE(I.UNIDADE, '''') AS UNIDADE, ' +
        'I.QUANTIDADE, I.VALOR_UNITARIO, I.DESCONTO, ' +
        'CAST((I.QUANTIDADE * I.VALOR_UNITARIO) AS NUMERIC(18,4)) AS TOTAL, ' +
        'I.CFOP, CAST(COALESCE(I.SALDO_APOS, 0) AS NUMERIC(18,4)) AS SALDO_APOS, ' +
        'CASE WHEN (I.PRODUTO_ID IS NULL OR I.PRODUTO_ID = 0) ' +
        '     THEN ''sem produto'' ELSE '''' END AS AVISO ' +
        'FROM NOTA_SAIDA_ITEM I LEFT JOIN PRODUTO P ON P.ID = I.PRODUTO_ID ' +
        'WHERE I.NOTA_SAIDA_ID = :ID ORDER BY I.ID';
      LQuery.ParamByName('ID').AsLargeInt := LId;
      LQuery.Open;

      LArray := TJSONArray.Create;
      try
        while not LQuery.EOF do
        begin
          LItem := TJSONObject.Create;
          LItem.Add('id', CampoInteiro(LQuery, 'ID'));
          LItem.Add('produto_id', CampoInteiro(LQuery, 'PRODUTO_ID'));
          LItem.Add('codigo', CampoTextoTrim(LQuery, 'CODIGO'));
          LItem.Add('descricao', CampoTextoTrim(LQuery, 'DESCRICAO'));
          LItem.Add('unidade', CampoTextoTrim(LQuery, 'UNIDADE'));
          LItem.Add('quantidade', CampoDouble(LQuery, 'QUANTIDADE'));
          LItem.Add('valor_unitario', CampoDouble(LQuery, 'VALOR_UNITARIO'));
          LItem.Add('desconto', CampoDouble(LQuery, 'DESCONTO'));
          LItem.Add('total', CampoDouble(LQuery, 'TOTAL'));
          LItem.Add('cfop', CampoTextoTrim(LQuery, 'CFOP'));
          LItem.Add('saldo_apos', CampoDouble(LQuery, 'SALDO_APOS'));
          LItem.Add('aviso', CampoTextoTrim(LQuery, 'AVISO'));
          LArray.Add(LItem);
          LQuery.Next;
        end;
      except
        LArray.Free;
        raise;
      end;
      LObj.Add('itens', LArray);

      Res.Send(LObj.AsJSON).Status(THTTPStatus.OK);
    except
      on E: Exception do
        ResponderErro(Res, 'Falha ao carregar a nota de saída: ' + E.Message,
          THTTPStatus.InternalServerError);
    end;
  finally
    LObj.Free;
    LQuery.Free;
  end;
end;

{ ------------------------------------------------------------------
  Notas de entrada
  ------------------------------------------------------------------ }
procedure GetNotasEntrada(Req: THorseRequest; Res: THorseResponse);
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
  if (LStatus <> '') and (LStatus <> 'A') and (LStatus <> 'P') and
     (LStatus <> 'C') then
  begin
    ResponderErro(Res, 'Status de nota inválido (use A, P ou C).',
      THTTPStatus.BadRequest);
    Exit;
  end;

  LFrom :=
    'FROM NOTA_ENTRADA N ' +
    'LEFT JOIN PESSOA F ON F.ID = N.FORNECEDOR_ID AND F.TIPO = ''F'' ';
  LWhere := 'WHERE N.EMPRESA_ID = :EMP ';
  if LStatus <> '' then
    LWhere := LWhere + 'AND N.STATUS = :STS ';
  if LTemDe then
    LWhere := LWhere + 'AND N.DATA_ENTRADA >= :DI ';
  if LTemAte then
    LWhere := LWhere + 'AND N.DATA_ENTRADA < :DF ';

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
        'SELECT N.ID, N.NUMERO, N.SERIE, N.MODELO, N.TIPO_DOCUMENTO, ' +
        'N.PROVEDOR, N.DATA_ENTRADA, ' +
        'N.VALOR_TOTAL, N.STATUS, N.CHAVE_ACESSO, ' +
        'COALESCE(F.NOME_FANTASIA, F.NOME, ''(sem fornecedor)'') AS FORNECEDOR, ' +
        'CASE N.STATUS WHEN ''A'' THEN ''Aberta'' WHEN ''P'' THEN ''Processada'' ' +
        'WHEN ''C'' THEN ''Cancelada'' ELSE N.STATUS END AS STATUS_DESC ' +
        LFrom + LWhere + 'ORDER BY N.DATA_ENTRADA DESC, N.ID DESC ';
      if P.Ativa then
        LSql := LSql + 'ROWS :LINI TO :LIMF'
      else
        LSql := LSql + 'ROWS 100';
      LQuery.SQL.Text := LSql;
      LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      if LStatus <> '' then
        LQuery.ParamByName('STS').AsString := LStatus;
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
        LObj.Add('numero', CampoTextoTrim(LQuery, 'NUMERO'));
        LObj.Add('serie', CampoTextoTrim(LQuery, 'SERIE'));
        LObj.Add('modelo', CampoTextoTrim(LQuery, 'MODELO'));
        LObj.Add('tipo_documento', CampoTextoTrim(LQuery, 'TIPO_DOCUMENTO'));
        LObj.Add('provedor', CampoTextoTrim(LQuery, 'PROVEDOR'));
        LObj.Add('data_entrada', CampoDataISO(LQuery, 'DATA_ENTRADA'));
        LObj.Add('valor_total', CampoDouble(LQuery, 'VALOR_TOTAL'));
        LObj.Add('status', CampoTextoTrim(LQuery, 'STATUS'));
        LObj.Add('status_desc', CampoTextoTrim(LQuery, 'STATUS_DESC'));
        LObj.Add('chave_acesso', CampoTextoTrim(LQuery, 'CHAVE_ACESSO'));
        LObj.Add('fornecedor', CampoTextoTrim(LQuery, 'FORNECEDOR'));
        LArray.Add(LObj);
        LQuery.Next;
      end;

      if P.Ativa then
        EnviarPagina(Res, LArray, LTotal, P)
      else
        Res.Send(LArray.AsJSON).Status(THTTPStatus.OK);
    except
      on E: Exception do
        ResponderErro(Res, 'Falha ao listar notas de entrada: ' + E.Message,
          THTTPStatus.InternalServerError);
    end;
  finally
    LArray.Free;
    LQuery.Free;
  end;
end;

procedure GetNotaEntradaById(Req: THorseRequest; Res: THorseResponse);
var
  LEmpresaId, LId: Int64;
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LObj: TJSONObject;
  LArray: TJSONArray;
  LItem: TJSONObject;
  LStatus: string;
begin
  if not TokenComEmpresa(Req, Res, LEmpresaId) then
    Exit;

  LId := StrToInt64Def(Req.Params['id'], 0);
  if LId <= 0 then
  begin
    ResponderErro(Res, 'Nota de entrada inválida.', THTTPStatus.BadRequest);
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
        'SELECT N.*, ' +
        'COALESCE(F.NOME_FANTASIA, F.NOME, ''(sem fornecedor)'') AS FORNECEDOR ' +
        'FROM NOTA_ENTRADA N ' +
        'LEFT JOIN PESSOA F ON F.ID = N.FORNECEDOR_ID AND F.TIPO = ''F'' ' +
        'WHERE N.ID = :ID AND N.EMPRESA_ID = :EMP';
      LQuery.ParamByName('ID').AsLargeInt := LId;
      LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      LQuery.Open;
      if LQuery.IsEmpty then
      begin
        ResponderErro(Res, 'Nota de entrada não encontrada.',
          THTTPStatus.NotFound);
        Exit;
      end;

      LObj := TJSONObject.Create;
      LObj.Add('id', CampoInteiro(LQuery, 'ID'));
      LObj.Add('numero', CampoTextoTrim(LQuery, 'NUMERO'));
      LObj.Add('serie', CampoTextoTrim(LQuery, 'SERIE'));
      LObj.Add('modelo', CampoTextoTrim(LQuery, 'MODELO'));
      LObj.Add('tipo_documento', CampoTextoTrim(LQuery, 'TIPO_DOCUMENTO'));
      LObj.Add('provedor', CampoTextoTrim(LQuery, 'PROVEDOR'));
      LObj.Add('chave_acesso', CampoTextoTrim(LQuery, 'CHAVE_ACESSO'));
      LObj.Add('data_emissao', CampoDataISO(LQuery, 'DATA_EMISSAO'));
      LObj.Add('data_entrada', CampoDataISO(LQuery, 'DATA_ENTRADA'));
      LObj.Add('natureza_operacao',
        CampoTextoTrim(LQuery, 'NATUREZA_OPERACAO'));
      LObj.Add('cfop', CampoTextoTrim(LQuery, 'CFOP'));
      LObj.Add('valor_produtos', CampoDouble(LQuery, 'VALOR_PRODUTOS'));
      LObj.Add('valor_frete', CampoDouble(LQuery, 'VALOR_FRETE'));
      LObj.Add('valor_seguro', CampoDouble(LQuery, 'VALOR_SEGURO'));
      LObj.Add('valor_desconto', CampoDouble(LQuery, 'VALOR_DESCONTO'));
      LObj.Add('valor_outras', CampoDouble(LQuery, 'VALOR_OUTRAS'));
      LObj.Add('valor_icms', CampoDouble(LQuery, 'VALOR_ICMS'));
      LObj.Add('valor_ipi', CampoDouble(LQuery, 'VALOR_IPI'));
      LObj.Add('valor_pis', CampoDouble(LQuery, 'VALOR_PIS'));
      LObj.Add('valor_cofins', CampoDouble(LQuery, 'VALOR_COFINS'));
      LObj.Add('valor_total', CampoDouble(LQuery, 'VALOR_TOTAL'));
      LStatus := CampoTextoTrim(LQuery, 'STATUS');
      LObj.Add('status', LStatus);
      LObj.Add('status_desc', StatusNotaEntradaDesc(LStatus));
      LObj.Add('fornecedor', CampoTextoTrim(LQuery, 'FORNECEDOR'));
      LObj.Add('fornecedor_id', CampoInteiro(LQuery, 'FORNECEDOR_ID'));
      LObj.Add('condicao_pagamento_id',
        CampoInteiro(LQuery, 'CONDICAO_PAGAMENTO_ID'));
      LObj.Add('forma_pagamento_id',
        CampoInteiro(LQuery, 'FORMA_PAGAMENTO_ID'));
      LObj.Add('observacoes', CampoTextoTrim(LQuery, 'OBSERVACOES'));
      LObj.Add('tem_xml', CampoTemTexto(LQuery, 'XML_ARQUIVO'));
      LQuery.Close;

      LQuery.SQL.Text :=
        'SELECT I.ID, I.PRODUTO_ID, I.MATERIAL_ID, ' +
        'COALESCE(P.CODIGO, M.CODIGO, '''') AS CODIGO, I.DESCRICAO, ' +
        'I.QUANTIDADE, I.VALOR_UNITARIO, I.DESCONTO, ' +
        'CAST((I.QUANTIDADE * I.VALOR_UNITARIO - COALESCE(I.DESCONTO, 0)) ' +
        '  AS NUMERIC(18,4)) AS TOTAL, ' +
        'I.CFOP, COALESCE(I.NCM, '''') AS NCM, ' +
        'I.TIPO, COALESCE(I.CODIGO_SERVICO, '''') AS CODIGO_SERVICO, ' +
        'I.MUNICIPIO_ID, COALESCE(I.MUNICIPIO_IBGE, '''') AS MUNICIPIO_IBGE, ' +
        'I.ALIQUOTA_ISS, I.VALOR_ISS, ' +
        'CASE WHEN (I.PRODUTO_ID IS NULL OR I.PRODUTO_ID = 0) ' +
        '       AND (I.MATERIAL_ID IS NULL OR I.MATERIAL_ID = 0) ' +
        '     THEN ''sem produto'' ELSE '''' END AS AVISO ' +
        'FROM NOTA_ENTRADA_ITEM I ' +
        'LEFT JOIN PRODUTO P ON P.ID = I.PRODUTO_ID ' +
        'LEFT JOIN MATERIAL M ON M.ID = I.MATERIAL_ID ' +
        'WHERE I.NOTA_ENTRADA_ID = :ID ORDER BY I.ID';
      LQuery.ParamByName('ID').AsLargeInt := LId;
      LQuery.Open;

      LArray := TJSONArray.Create;
      try
        while not LQuery.EOF do
        begin
          LItem := TJSONObject.Create;
          LItem.Add('id', CampoInteiro(LQuery, 'ID'));
          LItem.Add('produto_id', CampoInteiro(LQuery, 'PRODUTO_ID'));
          LItem.Add('material_id', CampoInteiro(LQuery, 'MATERIAL_ID'));
          LItem.Add('codigo', CampoTextoTrim(LQuery, 'CODIGO'));
          LItem.Add('descricao', CampoTextoTrim(LQuery, 'DESCRICAO'));
          LItem.Add('quantidade', CampoDouble(LQuery, 'QUANTIDADE'));
          LItem.Add('valor_unitario', CampoDouble(LQuery, 'VALOR_UNITARIO'));
          LItem.Add('desconto', CampoDouble(LQuery, 'DESCONTO'));
          LItem.Add('total', CampoDouble(LQuery, 'TOTAL'));
          LItem.Add('cfop', CampoTextoTrim(LQuery, 'CFOP'));
          LItem.Add('ncm', CampoTextoTrim(LQuery, 'NCM'));
          LItem.Add('tipo', CampoTextoTrim(LQuery, 'TIPO'));
          LItem.Add('codigo_servico',
            CampoTextoTrim(LQuery, 'CODIGO_SERVICO'));
          LItem.Add('municipio_id', CampoInteiro(LQuery, 'MUNICIPIO_ID'));
          LItem.Add('municipio_ibge',
            CampoTextoTrim(LQuery, 'MUNICIPIO_IBGE'));
          LItem.Add('aliquota_iss', CampoDouble(LQuery, 'ALIQUOTA_ISS'));
          LItem.Add('valor_iss', CampoDouble(LQuery, 'VALOR_ISS'));
          LItem.Add('aviso', CampoTextoTrim(LQuery, 'AVISO'));
          LArray.Add(LItem);
          LQuery.Next;
        end;
      except
        LArray.Free;
        raise;
      end;
      LObj.Add('itens', LArray);

      Res.Send(LObj.AsJSON).Status(THTTPStatus.OK);
    except
      on E: Exception do
        ResponderErro(Res, 'Falha ao carregar a nota de entrada: ' + E.Message,
          THTTPStatus.InternalServerError);
    end;
  finally
    LObj.Free;
    LQuery.Free;
  end;
end;

{ ------------------------------------------------------------------
  Notas de saída de serviço (NFS-e)
  ------------------------------------------------------------------ }
procedure GetNotasServico(Req: THorseRequest; Res: THorseResponse);
var
  LEmpresaId, LTotal: Int64;
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LArray: TJSONArray;
  LObj: TJSONObject;
  P: TPaginacao;
  LSql, LFrom, LWhere, LSituacao: string;
  LDe, LAte: TDate;
  LTemDe, LTemAte: Boolean;
begin
  if not TokenComEmpresa(Req, Res, LEmpresaId) then
    Exit;
  if not LerDatasDeAte(Req, Res, LDe, LAte, LTemDe, LTemAte) then
    Exit;

  LSituacao := UpperCase(Trim(Req.Query['situacao']));
  if (LSituacao <> '') and (not SituacaoServicoValida(LSituacao)) then
  begin
    ResponderErro(Res, 'Situação de nota de serviço inválida.',
      THTTPStatus.BadRequest);
    Exit;
  end;

  LFrom :=
    'FROM NOTA_SAIDA_SERVICO N ' +
    'LEFT JOIN PESSOA P ON P.ID = N.PESSOA_ID ';
  LWhere := 'WHERE N.EMPRESA_ID = :EMP ';
  if LSituacao <> '' then
    LWhere := LWhere + 'AND N.SITUACAO = :SIT ';
  if LTemDe then
    LWhere := LWhere + 'AND N.DATA_EMISSAO >= :DI ';
  if LTemAte then
    LWhere := LWhere + 'AND N.DATA_EMISSAO < :DF ';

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
        if LSituacao <> '' then
          LQuery.ParamByName('SIT').AsString := LSituacao;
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
        'SELECT N.ID, N.NUMERO, N.SERIE, N.DATA_EMISSAO, N.DATA_COMPETENCIA, ' +
        'N.PESSOA_ID, COALESCE(P.NOME, '''') AS PESSOA, N.DESCRICAO_SERVICO, ' +
        'N.VALOR_SERVICO, N.SITUACAO, N.CHAVE_NFSE, N.PROVEDOR ' +
        LFrom + LWhere + 'ORDER BY N.DATA_EMISSAO DESC, N.ID DESC ';
      if P.Ativa then
        LSql := LSql + 'ROWS :LINI TO :LIMF'
      else
        LSql := LSql + 'ROWS 100';
      LQuery.SQL.Text := LSql;
      LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      if LSituacao <> '' then
        LQuery.ParamByName('SIT').AsString := LSituacao;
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
        LObj.Add('serie', CampoTextoTrim(LQuery, 'SERIE'));
        LObj.Add('data_emissao', CampoDataHoraISO(LQuery, 'DATA_EMISSAO'));
        LObj.Add('data_competencia', CampoDataISO(LQuery, 'DATA_COMPETENCIA'));
        LObj.Add('pessoa_id', CampoInteiro(LQuery, 'PESSOA_ID'));
        LObj.Add('pessoa', CampoTextoTrim(LQuery, 'PESSOA'));
        LObj.Add('descricao_servico',
          CampoTextoTrim(LQuery, 'DESCRICAO_SERVICO'));
        LObj.Add('valor_servico', CampoDouble(LQuery, 'VALOR_SERVICO'));
        LObj.Add('situacao', CampoTextoTrim(LQuery, 'SITUACAO'));
        LObj.Add('chave_nfse', CampoTextoTrim(LQuery, 'CHAVE_NFSE'));
        LObj.Add('provedor', CampoTextoTrim(LQuery, 'PROVEDOR'));
        LArray.Add(LObj);
        LQuery.Next;
      end;

      if P.Ativa then
        EnviarPagina(Res, LArray, LTotal, P)
      else
        Res.Send(LArray.AsJSON).Status(THTTPStatus.OK);
    except
      on E: Exception do
        ResponderErro(Res, 'Falha ao listar notas de serviço: ' + E.Message,
          THTTPStatus.InternalServerError);
    end;
  finally
    LArray.Free;
    LQuery.Free;
  end;
end;

procedure GetNotaServicoById(Req: THorseRequest; Res: THorseResponse);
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
    ResponderErro(Res, 'Nota de serviço inválida.', THTTPStatus.BadRequest);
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
        'SELECT N.*, COALESCE(P.NOME, '''') AS PESSOA ' +
        'FROM NOTA_SAIDA_SERVICO N ' +
        'LEFT JOIN PESSOA P ON P.ID = N.PESSOA_ID ' +
        'WHERE N.ID = :ID AND N.EMPRESA_ID = :EMP';
      LQuery.ParamByName('ID').AsLargeInt := LId;
      LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      LQuery.Open;
      if LQuery.IsEmpty then
      begin
        ResponderErro(Res, 'Nota de serviço não encontrada.',
          THTTPStatus.NotFound);
        Exit;
      end;

      LObj := TJSONObject.Create;
      LObj.Add('id', CampoInteiro(LQuery, 'ID'));
      LObj.Add('numero', CampoInteiro(LQuery, 'NUMERO'));
      LObj.Add('serie', CampoTextoTrim(LQuery, 'SERIE'));
      LObj.Add('data_emissao', CampoDataHoraISO(LQuery, 'DATA_EMISSAO'));
      LObj.Add('data_competencia', CampoDataISO(LQuery, 'DATA_COMPETENCIA'));
      LObj.Add('pessoa_id', CampoInteiro(LQuery, 'PESSOA_ID'));
      LObj.Add('pessoa', CampoTextoTrim(LQuery, 'PESSOA'));
      LObj.Add('municipio_ibge', CampoTextoTrim(LQuery, 'MUNICIPIO_IBGE'));
      LObj.Add('uf', CampoTextoTrim(LQuery, 'UF'));
      LObj.Add('inscricao_municipal',
        CampoTextoTrim(LQuery, 'INSCRICAO_MUNICIPAL'));
      LObj.Add('codigo_servico', CampoTextoTrim(LQuery, 'CODIGO_SERVICO'));
      LObj.Add('descricao_servico',
        CampoTextoTrim(LQuery, 'DESCRICAO_SERVICO'));
      LObj.Add('valor_servico', CampoDouble(LQuery, 'VALOR_SERVICO'));
      LObj.Add('desconto', CampoDouble(LQuery, 'DESCONTO'));
      LObj.Add('aliquota_iss', CampoDouble(LQuery, 'ALIQUOTA_ISS'));
      LObj.Add('valor_iss', CampoDouble(LQuery, 'VALOR_ISS'));
      LObj.Add('tipo_retencao_iss',
        CampoTextoTrim(LQuery, 'TIPO_RETENCAO_ISS'));
      LObj.Add('valor_ret_pis', CampoDouble(LQuery, 'VALOR_RET_PIS'));
      LObj.Add('valor_ret_cofins', CampoDouble(LQuery, 'VALOR_RET_COFINS'));
      LObj.Add('valor_ret_inss', CampoDouble(LQuery, 'VALOR_RET_INSS'));
      LObj.Add('provedor', CampoTextoTrim(LQuery, 'PROVEDOR'));
      LObj.Add('id_dps', CampoTextoTrim(LQuery, 'ID_DPS'));
      LObj.Add('chave_nfse', CampoTextoTrim(LQuery, 'CHAVE_NFSE'));
      LObj.Add('protocolo', CampoTextoTrim(LQuery, 'PROTOCOLO'));
      LObj.Add('situacao', CampoTextoTrim(LQuery, 'SITUACAO'));
      LObj.Add('observacao', CampoTextoTrim(LQuery, 'OBSERVACAO'));
      LObj.Add('tem_xml', CampoTemTexto(LQuery, 'XML_ARQUIVO'));
      LObj.Add('data_criacao', CampoDataHoraISO(LQuery, 'DATA_CRIACAO'));

      Res.Send(LObj.AsJSON).Status(THTTPStatus.OK);
    except
      on E: Exception do
        ResponderErro(Res, 'Falha ao carregar a nota de serviço: ' + E.Message,
          THTTPStatus.InternalServerError);
    end;
  finally
    LObj.Free;
    LQuery.Free;
  end;
end;

procedure RegistrarRotasNotas;
begin
  THorse.Get('/api/notas/saida', @GetNotasSaida);
  THorse.Get('/api/notas/saida/:id', @GetNotaSaidaById);
  THorse.Get('/api/notas/entrada', @GetNotasEntrada);
  THorse.Get('/api/notas/entrada/:id', @GetNotaEntradaById);
  THorse.Get('/api/notas/servico', @GetNotasServico);
  THorse.Get('/api/notas/servico/:id', @GetNotaServicoById);
end;

end.

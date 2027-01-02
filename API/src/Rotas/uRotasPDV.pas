unit uRotasPDV;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Rotas do PDV Mobile (frente de caixa)
  Endpoints:
    GET  /api/pdv/status                  - caixa aberto do usuário + saldo
    POST /api/pdv/caixa/abrir              - abre o caixa ({valor_abertura})
    POST /api/pdv/caixa/fechar             - fecha o caixa (devolve saldo)
    POST /api/pdv/caixa/movimento          - suprimento 'E' / sangria 'S'
    GET  /api/pdv/produtos?busca=          - produtos ativos da empresa
    GET  /api/pdv/produtos/buscar?codigo=  - busca exata por código/barras
    GET  /api/pdv/formas-pagamento         - formas ativas (tabela global)
    POST /api/pdv/vendas                   - venda balcão via TPDVService

  Todas as regras ficam em TPDVService (Desktop\src\Services):
  um caixa aberto por usuário, venda STATUS 'F' + itens + movimento
  de caixa 'V' na mesma transação, auditoria e EMPRESA_ID do JWT.
  ============================================================ }

interface

uses
  Horse;

procedure RegistrarRotasPDV;

implementation

uses
  SysUtils, Classes, DateUtils, fpjson, jsonparser, SQLDB, uConexao,
  uMiddlewareJWT, uPDVService, uPagamentoService, uPagamentoTipos,
  uSessao, uConfiguracaoService, uHMAC, uRotasComum, uPaginacao,
  uPedidoStatus;

const
  LIMITE_PRODUTOS = 60;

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
    LData.Free;
    EnviarErro(Res, 'Corpo da requisição inválido (objeto JSON esperado)',
      THTTPStatus.BadRequest);
    Exit;
  end;
  LBody := TJSONObject(LData);
  Result := True;
end;

function TokenOuErro(Req: THorseRequest; Res: THorseResponse;
  var LUsuarioId, LEmpresaId: Int64): Boolean;
begin
  DadosDoToken(Req, LUsuarioId, LEmpresaId);
  Result := (LUsuarioId > 0) and (LEmpresaId > 0);
  if not Result then
    EnviarErro(Res, 'Token sem usuário/empresa. Entre novamente.',
      THTTPStatus.Unauthorized);
end;

{ ------------------------------------------------------------------
  GET /api/pdv/status
  ------------------------------------------------------------------ }
procedure GetStatus(Req: THorseRequest; Res: THorseResponse);
var
  LUsuarioId, LEmpresaId: Int64;
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LServico: TPDVService;
  LObj: TJSONObject;
  LCaixaId: Int64;
begin
  if not TokenOuErro(Req, Res, LUsuarioId, LEmpresaId) then
    Exit;

  LServico := TPDVService.Create;
  try
    LCaixaId := LServico.CaixaAberto(LUsuarioId);
  finally
    LServico.Free;
  end;

  LObj := TJSONObject.Create;
  try
    LObj.Add('tem_caixa', LCaixaId > 0);
    if LCaixaId > 0 then
    begin
      LConexao := TConexao.GetInstance;
      LQuery := TSQLQuery.Create(nil);
      try
        LQuery.DataBase := LConexao.Connection;
        LQuery.Transaction := LConexao.Transaction;
        LQuery.SQL.Text :=
          'SELECT NUMERO, VALOR_ABERTURA FROM CAIXA ' +
          'WHERE ID = :ID AND EMPRESA_ID = :EMP';
        LQuery.ParamByName('ID').AsLargeInt := LCaixaId;
        LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
        LQuery.Open;
        LObj.Add('caixa_id', LCaixaId);
        LObj.Add('numero', LQuery.FieldByName('NUMERO').AsString);
        LObj.Add('valor_abertura',
          LQuery.FieldByName('VALOR_ABERTURA').AsFloat);
        LQuery.Close;
      finally
        LQuery.Free;
      end;

      LServico := TPDVService.Create;
      try
        LObj.Add('saldo', LServico.SaldoCaixa(LCaixaId));
      finally
        LServico.Free;
      end;
    end;
    Res.Send(LObj.AsJSON).Status(THTTPStatus.OK);
  finally
    LObj.Free;
  end;
end;

{ ------------------------------------------------------------------
  POST /api/pdv/caixa/abrir
  ------------------------------------------------------------------ }
procedure PostAbrirCaixa(Req: THorseRequest; Res: THorseResponse);
var
  LUsuarioId, LEmpresaId: Int64;
  LBody: TJSONObject;
  LServico: TPDVService;
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LObj: TJSONObject;
  LCaixaId: Int64;
  LValor: Double;
begin
  if not TokenOuErro(Req, Res, LUsuarioId, LEmpresaId) then
    Exit;
  if not CorpoJSON(Req, Res, LBody) then
    Exit;
  try
    try
      LValor := LBody.Get('valor_abertura', Double(0));
      LServico := TPDVService.Create;
      try
        LCaixaId := LServico.AbrirCaixa(LValor);
      finally
        LServico.Free;
      end;

      { devolve número e saldo iniciais para a tela de PDV }
      LConexao := TConexao.GetInstance;
      LQuery := TSQLQuery.Create(nil);
      LObj := TJSONObject.Create;
      try
        LQuery.DataBase := LConexao.Connection;
        LQuery.Transaction := LConexao.Transaction;
        LQuery.SQL.Text :=
          'SELECT NUMERO, VALOR_ABERTURA FROM CAIXA ' +
          'WHERE ID = :ID AND EMPRESA_ID = :EMP';
        LQuery.ParamByName('ID').AsLargeInt := LCaixaId;
        LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
        LQuery.Open;
        LObj.Add('caixa_id', LCaixaId);
        LObj.Add('numero', LQuery.FieldByName('NUMERO').AsString);
        LObj.Add('valor_abertura', LValor);
        LObj.Add('saldo', LValor);
        LQuery.Close;
        Res.Send(LObj.AsJSON).Status(THTTPStatus.Created);
      finally
        LQuery.Free;
        LObj.Free;
      end;
    except
      on E: Exception do
        EnviarErro(Res, E.Message, THTTPStatus.BadRequest);
    end;
  finally
    LBody.Free;
  end;
end;

{ ------------------------------------------------------------------
  POST /api/pdv/caixa/fechar
  ------------------------------------------------------------------ }
procedure PostFecharCaixa(Req: THorseRequest; Res: THorseResponse);
var
  LUsuarioId, LEmpresaId: Int64;
  LServico: TPDVService;
  LObj: TJSONObject;
  LCaixaId: Int64;
  LSaldo: Double;
begin
  if not TokenOuErro(Req, Res, LUsuarioId, LEmpresaId) then
    Exit;

  LServico := TPDVService.Create;
  try
    LCaixaId := LServico.CaixaAberto(LUsuarioId);
    if LCaixaId <= 0 then
    begin
      EnviarErro(Res, 'Nenhum caixa aberto para este usuário.',
        THTTPStatus.BadRequest);
      Exit;
    end;
    LSaldo := LServico.FecharCaixa(LCaixaId);
  finally
    LServico.Free;
  end;

  LObj := TJSONObject.Create;
  try
    LObj.Add('caixa_id', LCaixaId);
    LObj.Add('valor_fechamento', LSaldo);
    LObj.Add('message', 'Caixa fechado com sucesso.');
    Res.Send(LObj.AsJSON).Status(THTTPStatus.OK);
  finally
    LObj.Free;
  end;
end;

{ ------------------------------------------------------------------
  POST /api/pdv/caixa/movimento  {tipo: 'E'|'S', valor, descricao}
  ------------------------------------------------------------------ }
procedure PostMovimentoCaixa(Req: THorseRequest; Res: THorseResponse);
var
  LUsuarioId, LEmpresaId: Int64;
  LBody: TJSONObject;
  LServico: TPDVService;
  LObj: TJSONObject;
  LCaixaId: Int64;
  LTipo: Char;
  LTipoStr: string;
  LValor: Double;
  LDescricao: string;
begin
  if not TokenOuErro(Req, Res, LUsuarioId, LEmpresaId) then
    Exit;
  if not CorpoJSON(Req, Res, LBody) then
    Exit;
  try
    try
      LDescricao := Trim(LBody.Get('descricao', ''));
      if LDescricao = '' then
      begin
        EnviarErro(Res, 'Informe a descrição do movimento.',
          THTTPStatus.BadRequest);
        Exit;
      end;
      LTipoStr := UpCase(Trim(LBody.Get('tipo', '')));
      LTipo := ' ';
      if LTipoStr <> '' then
        LTipo := LTipoStr[1];
      if (LTipo <> 'E') and (LTipo <> 'S') then
      begin
        EnviarErro(Res, 'Tipo de movimento inválido (use E ou S).',
          THTTPStatus.BadRequest);
        Exit;
      end;
      LValor := LBody.Get('valor', Double(0));

      LServico := TPDVService.Create;
      try
        LCaixaId := LServico.CaixaAberto(LUsuarioId);
        if LCaixaId <= 0 then
        begin
          EnviarErro(Res, 'Nenhum caixa aberto para este usuário.',
            THTTPStatus.BadRequest);
          Exit;
        end;
        LServico.RegistrarMovimento(LCaixaId, LTipo, LValor, LDescricao);
      finally
        LServico.Free;
      end;

      LObj := TJSONObject.Create;
      try
        LObj.Add('caixa_id', LCaixaId);
        LObj.Add('tipo', LTipo);
        LObj.Add('valor', LValor);
        LObj.Add('message', 'Movimento registrado no caixa.');
        Res.Send(LObj.AsJSON).Status(THTTPStatus.Created);
      finally
        LObj.Free;
      end;
    except
      on E: Exception do
        EnviarErro(Res, E.Message, THTTPStatus.BadRequest);
    end;
  finally
    LBody.Free;
  end;
end;

{ ------------------------------------------------------------------
  GET /api/pdv/produtos?busca=
  ------------------------------------------------------------------ }
procedure GetProdutos(Req: THorseRequest; Res: THorseResponse);
var
  LUsuarioId, LEmpresaId: Int64;
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LArray: TJSONArray;
  LObj: TJSONObject;
  LBusca, LSql: string;
begin
  if not TokenOuErro(Req, Res, LUsuarioId, LEmpresaId) then
    Exit;

  LBusca := Trim(Req.Query['busca']);
  LSql :=
    'SELECT ID, CODIGO, CODIGO_BARRAS, DESCRICAO, ' +
    '  COALESCE(DESCRICAO_PDV, '''') AS DESCRICAO_PDV, PRECO_VENDA ' +
    'FROM PRODUTO WHERE EMPRESA_ID = :EMP AND ATIVO = ''A'' ';
  if LBusca <> '' then
    LSql := LSql +
      'AND (UPPER(CAST(DESCRICAO AS VARCHAR(1000))) CONTAINING UPPER(:T) OR ' +
      'UPPER(CAST(CODIGO AS VARCHAR(200))) CONTAINING UPPER(:T) OR ' +
      'UPPER(CAST(CODIGO_BARRAS AS VARCHAR(200))) CONTAINING UPPER(:T)) ';
  LSql := LSql + 'ORDER BY DESCRICAO ROWS :LIM';

  LConexao := TConexao.GetInstance;
  LQuery := TSQLQuery.Create(nil);
  LArray := TJSONArray.Create;
  try
    LQuery.DataBase := LConexao.Connection;
    LQuery.Transaction := LConexao.Transaction;
    LQuery.SQL.Text := LSql;
    LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
    if LBusca <> '' then
      LQuery.ParamByName('T').AsString := LBusca;
    LQuery.ParamByName('LIM').AsInteger := LIMITE_PRODUTOS;
    LQuery.Open;
    while not LQuery.EOF do
    begin
      LObj := TJSONObject.Create;
      LObj.Add('id', LQuery.FieldByName('ID').AsLargeInt);
      LObj.Add('codigo', LQuery.FieldByName('CODIGO').AsString);
      LObj.Add('codigo_barras', LQuery.FieldByName('CODIGO_BARRAS').AsString);
      LObj.Add('descricao', LQuery.FieldByName('DESCRICAO').AsString);
      LObj.Add('descricao_pdv', LQuery.FieldByName('DESCRICAO_PDV').AsString);
      LObj.Add('preco_venda', LQuery.FieldByName('PRECO_VENDA').AsFloat);
      LArray.Add(LObj);
      LQuery.Next;
    end;
    Res.Send(LArray.AsJSON).Status(THTTPStatus.OK);
    LArray.Free;
  finally
    LQuery.Free;
  end;
end;

{ ------------------------------------------------------------------
  GET /api/pdv/produtos/buscar?codigo=
  Busca exata por código ou código de barras (mesma regra do scanner
  do PDV desktop: TPDVService.BuscarProduto).
  ------------------------------------------------------------------ }
procedure GetProdutoBuscar(Req: THorseRequest; Res: THorseResponse);
var
  LUsuarioId, LEmpresaId: Int64;
  LServico: TPDVService;
  LObj: TJSONObject;
  LProdutoId: Int64;
  LCodigo, LDescricao: string;
  LPreco: Double;
begin
  if not TokenOuErro(Req, Res, LUsuarioId, LEmpresaId) then
    Exit;

  LServico := TPDVService.Create;
  try
    if not LServico.BuscarProduto(Trim(Req.Query['codigo']), LProdutoId,
      LCodigo, LDescricao, LPreco) then
    begin
      EnviarErro(Res, 'Produto não encontrado.', THTTPStatus.NotFound);
      Exit;
    end;
  finally
    LServico.Free;
  end;

  LObj := TJSONObject.Create;
  try
    LObj.Add('id', LProdutoId);
    LObj.Add('codigo', LCodigo);
    LObj.Add('descricao', LDescricao);
    LObj.Add('preco_venda', LPreco);
    Res.Send(LObj.AsJSON).Status(THTTPStatus.OK);
  finally
    LObj.Free;
  end;
end;

{ ------------------------------------------------------------------
  GET /api/pdv/formas-pagamento
  FORMA_PAGAMENTO é tabela global (sem EMPRESA_ID — convenção do
  projeto); só as ativas são listadas.
  ------------------------------------------------------------------ }
procedure GetFormasPagamento(Req: THorseRequest; Res: THorseResponse);
var
  LUsuarioId, LEmpresaId: Int64;
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LArray: TJSONArray;
  LObj: TJSONObject;
begin
  if not TokenOuErro(Req, Res, LUsuarioId, LEmpresaId) then
    Exit;

  LConexao := TConexao.GetInstance;
  LQuery := TSQLQuery.Create(nil);
  LArray := TJSONArray.Create;
  try
    LQuery.DataBase := LConexao.Connection;
    LQuery.Transaction := LConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT ID, DESCRICAO, TRIM(TIPO) AS TIPO FROM FORMA_PAGAMENTO ' +
      'WHERE ATIVO = ''A'' ORDER BY ID';
    LQuery.Open;
    while not LQuery.EOF do
    begin
      LObj := TJSONObject.Create;
      LObj.Add('id', LQuery.FieldByName('ID').AsLargeInt);
      LObj.Add('descricao', LQuery.FieldByName('DESCRICAO').AsString);
      LObj.Add('tipo', LQuery.FieldByName('TIPO').AsString);
      LArray.Add(LObj);
      LQuery.Next;
    end;
    Res.Send(LArray.AsJSON).Status(THTTPStatus.OK);
    LArray.Free;
  finally
    LQuery.Free;
  end;
end;

{ Itens do body -> TItensPDVEntrada. Quando preco_unitario não vem,
  usa o PRECO_VENDA do produto da empresa (mesma regra do PDV desktop
  e do POST /api/vendas). }
function ItensDaVendaPDV(AItens: TJSONArray; AQuery: TSQLQuery;
  AEmpresaId: Int64; out AItensServico: TItensPDVEntrada;
  out AMensagem: string): Boolean;
var
  LItem: TJSONObject;
  LDado: TJSONData;
  I: Integer;
begin
  Result := False;
  AMensagem := '';
  SetLength(AItensServico, AItens.Count);
  for I := 0 to AItens.Count - 1 do
  begin
    if not (AItens.Items[I] is TJSONObject) then
    begin
      AMensagem := Format('Item %d inválido.', [I + 1]);
      Exit;
    end;
    LItem := TJSONObject(AItens.Items[I]);
    AItensServico[I].ProdutoId := LItem.Get('produto_id', Int64(0));
    AItensServico[I].Quantidade := LItem.Get('quantidade', Double(0));
    LDado := LItem.Find('preco_unitario');
    if LDado <> nil then
      AItensServico[I].PrecoUnitario := LDado.AsFloat
    else
    begin
      AQuery.SQL.Text :=
        'SELECT PRECO_VENDA FROM PRODUTO WHERE ID = :ID AND ATIVO = ''A'' ' +
        'AND EMPRESA_ID = :EMP';
      AQuery.ParamByName('ID').AsLargeInt := AItensServico[I].ProdutoId;
      AQuery.ParamByName('EMP').AsLargeInt := AEmpresaId;
      AQuery.Open;
      if AQuery.IsEmpty then
      begin
        AQuery.Close;
        AMensagem := Format('Item %d: produto não encontrado ou inativo.',
          [I + 1]);
        Exit;
      end;
      AItensServico[I].PrecoUnitario :=
        AQuery.FieldByName('PRECO_VENDA').AsFloat;
      AQuery.Close;
    end;
  end;
  Result := True;
end;

function FormaPagamentoValida(AQuery: TSQLQuery; AFormaId: Int64): Boolean;
begin
  Result := False;
  if AFormaId <= 0 then
    Exit;
  AQuery.SQL.Text :=
    'SELECT FIRST 1 ID FROM FORMA_PAGAMENTO WHERE ID = :ID AND ATIVO = ''A''';
  AQuery.ParamByName('ID').AsLargeInt := AFormaId;
  AQuery.Open;
  Result := not AQuery.IsEmpty;
  AQuery.Close;
end;

{ ------------------------------------------------------------------
  POST /api/pdv/vendas
  Body: { itens: [{produto_id, quantidade, preco_unitario?}],
          desconto?, forma_pagamento_id?, valor_pago?, observacoes? }
  Exige caixa aberto do usuário (TokenOuErro já validou empresa).
  Resposta: id, numero, subtotal, desconto, total, troco.
  ------------------------------------------------------------------ }
procedure PostVendaPDV(Req: THorseRequest; Res: THorseResponse);
var
  LUsuarioId, LEmpresaId: Int64;
  LBody: TJSONObject;
  LDadosItens: TJSONData;
  LItens: TJSONArray;
  LItensServico: TItensPDVEntrada;
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LServico: TPDVService;
  LObj: TJSONObject;
  LCaixaId, LVendaId, LFormaId: Int64;
  LDesconto, LSubtotal, LTotal, LValorPago, LTroco: Double;
  LNumero, LMensagem: string;
  I: Integer;
begin
  if not TokenOuErro(Req, Res, LUsuarioId, LEmpresaId) then
    Exit;
  if not CorpoJSON(Req, Res, LBody) then
    Exit;
  try
    try
      LDadosItens := LBody.Find('itens');
      if not (LDadosItens is TJSONArray) then
      begin
        EnviarErro(Res, 'Informe os itens da venda (itens).',
          THTTPStatus.BadRequest);
        Exit;
      end;
      LItens := TJSONArray(LDadosItens);
      if LItens.Count = 0 then
      begin
        EnviarErro(Res, 'Adicione pelo menos um item à venda.',
          THTTPStatus.BadRequest);
        Exit;
      end;

      LDesconto := LBody.Get('desconto', Double(0));
      if LDesconto < 0 then
      begin
        EnviarErro(Res, 'O desconto da venda não pode ser negativo.',
          THTTPStatus.BadRequest);
        Exit;
      end;

      LFormaId := LBody.Get('forma_pagamento_id', Int64(0));
      LValorPago := LBody.Get('valor_pago', Double(0));

      LConexao := TConexao.GetInstance;
      LQuery := TSQLQuery.Create(nil);
      try
        LQuery.DataBase := LConexao.Connection;
        LQuery.Transaction := LConexao.Transaction;

        if not FormaPagamentoValida(LQuery, LFormaId) then
        begin
          EnviarErro(Res, 'Forma de pagamento inválida.',
            THTTPStatus.BadRequest);
          Exit;
        end;
        if not ItensDaVendaPDV(LItens, LQuery, LEmpresaId,
          LItensServico, LMensagem) then
        begin
          EnviarErro(Res, LMensagem, THTTPStatus.BadRequest);
          Exit;
        end;
      finally
        LQuery.Free;
      end;

      LServico := TPDVService.Create;
      try
        LCaixaId := LServico.CaixaAberto(LUsuarioId);
        if LCaixaId <= 0 then
        begin
          EnviarErro(Res, 'Nenhum caixa aberto. Abra o caixa antes de vender.',
            THTTPStatus.Conflict);
          Exit;
        end;

        LSubtotal := 0;
        for I := 0 to High(LItensServico) do
          LSubtotal := LSubtotal + TotalItemPDV(LItensServico[I].Quantidade,
            LItensServico[I].PrecoUnitario);
        LTotal := TotalVendaPDV(LSubtotal, LDesconto);

        LVendaId := LServico.SalvarVenda(LCaixaId, LItensServico,
          LDesconto, LFormaId, 0, LBody.Get('observacoes', 'PDV Mobile'));
      finally
        LServico.Free;
      end;

      { número gerado pelo Service dentro da transação }
      LNumero := '';
      LQuery := TSQLQuery.Create(nil);
      try
        LQuery.DataBase := LConexao.Connection;
        LQuery.Transaction := LConexao.Transaction;
        LQuery.SQL.Text :=
          'SELECT NUMERO FROM PEDIDO_VENDA WHERE ID = :ID';
        LQuery.ParamByName('ID').AsLargeInt := LVendaId;
        LQuery.Open;
        if not LQuery.IsEmpty then
          LNumero := LQuery.FieldByName('NUMERO').AsString;
      finally
        LQuery.Free;
      end;

      LTroco := LValorPago - LTotal;
      if LTroco < 0 then
        LTroco := 0;

      LObj := TJSONObject.Create;
      try
        LObj.Add('id', LVendaId);
        LObj.Add('numero', LNumero);
        LObj.Add('caixa_id', LCaixaId);
        LObj.Add('subtotal', LSubtotal);
        LObj.Add('desconto', LDesconto);
        LObj.Add('total', LTotal);
        LObj.Add('valor_pago', LValorPago);
        LObj.Add('troco', LTroco);
        LObj.Add('message', 'Venda registrada no caixa.');
        Res.Send(LObj.AsJSON).Status(THTTPStatus.Created);
      finally
        LObj.Free;
      end;
    except
      on E: Exception do
        EnviarErro(Res, E.Message, THTTPStatus.BadRequest);
    end;
  finally
    LBody.Free;
  end;
end;

{ ============================================================
  PAGAMENTOS ELETRONICOS (esqueleto multi-provedor)
  POST /api/pdv/pagamentos/iniciar   - cria cobranca PENDENTE
  GET  /api/pdv/pagamentos/:id/status- polling; finaliza a venda
                                       quando APROVADO
  POST /api/pdv/pagamentos/:id/cancelar
  POST /api/pdv/pagamentos/webhook   - rota PUBLICA (sem JWT):
                                       o PSP nao tem token; a
                                       autenticidade e pela
                                       assinatura PAG_WEBHOOK_SECRET
  Nenhuma venda/cupom existe ate APROVADO. Regras em
  TPagamentoService (Desktop\src\Services).
  ============================================================ }

{ Tipo da cobranca a partir do TIPO da FORMA_PAGAMENTO:
  PI->PIX, CC/CD->CARTAO, demais->OUTRO. }
function TipoCobrancaDaForma(const ATipoForma: string): string;
begin
  if SameText(Trim(ATipoForma), 'PI') then
    Result := 'PIX'
  else if SameText(Trim(ATipoForma), 'CC') or
          SameText(Trim(ATipoForma), 'CD') then
    Result := 'CARTAO'
  else
    Result := 'OUTRO';
end;

{ Carrinho normalizado para DADOS_JSON:
  {"itens":[...],"desconto":N,"valor":N} - o "valor" alimenta o
  payload de cobranca do provedor (ex.: QR PIX). }
function JsonCarrinho(const AItens: TItensPDVEntrada;
  ADesconto, AValor: Double): string;
var
  LRoot, LItem: TJSONObject;
  LArr: TJSONArray;
  I: Integer;
begin
  LRoot := TJSONObject.Create;
  LArr := TJSONArray.Create;
  try
    for I := 0 to High(AItens) do
    begin
      LItem := TJSONObject.Create;
      LItem.Add('produto_id', AItens[I].ProdutoId);
      LItem.Add('quantidade', AItens[I].Quantidade);
      LItem.Add('preco_unitario', AItens[I].PrecoUnitario);
      LArr.Add(LItem);
    end;
    LRoot.Add('itens', LArr);
    LRoot.Add('desconto', ADesconto);
    LRoot.Add('valor', AValor);
    Result := LRoot.AsJSON;
  finally
    LRoot.Free;
    { LArr pertence ao root; nao liberar }
  end;
end;

{ ------------------------------------------------------------------
  POST /api/pdv/pagamentos/iniciar
  Body: { itens, desconto?, forma_pagamento_id, tipo_cobranca?,
          idempotency_key? }
  ------------------------------------------------------------------ }
procedure PostPagamentoIniciar(Req: THorseRequest; Res: THorseResponse);
var
  LUsuarioId, LEmpresaId: Int64;
  LBody: TJSONObject;
  LDadosItens: TJSONData;
  LItens: TJSONArray;
  LItensServico: TItensPDVEntrada;
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LServicoPDV: TPDVService;
  LServicoPag: TPagamentoService;
  LObj, LCobrancaInfo: TJSONObject;
  LCaixaId, LFormaId, LPagamentoId: Int64;
  LDesconto, LSubtotal, LTotal: Double;
  LNumeroForma, LTipoForma, LTipoCobranca, LIdem, LJsonCarrinho,
    LBandeira, LMensagem: string;
  I: Integer;
begin
  if not TokenOuErro(Req, Res, LUsuarioId, LEmpresaId) then
    Exit;
  if not CorpoJSON(Req, Res, LBody) then
    Exit;
  try
    try
      LDadosItens := LBody.Find('itens');
      if not (LDadosItens is TJSONArray) then
      begin
        EnviarErro(Res, 'Informe os itens da venda (itens).',
          THTTPStatus.BadRequest);
        Exit;
      end;
      LItens := TJSONArray(LDadosItens);
      if LItens.Count = 0 then
      begin
        EnviarErro(Res, 'Adicione pelo menos um item à venda.',
          THTTPStatus.BadRequest);
        Exit;
      end;

      LDesconto := LBody.Get('desconto', Double(0));
      LFormaId := LBody.Get('forma_pagamento_id', Int64(0));
      LIdem := Trim(LBody.Get('idempotency_key', ''));

      LConexao := TConexao.GetInstance;
      LQuery := TSQLQuery.Create(nil);
      try
        LQuery.DataBase := LConexao.Connection;
        LQuery.Transaction := LConexao.Transaction;

        { tipo da forma de pagamento (rejeita DINHEIRO: esse segue
          direto em POST /api/pdv/vendas) }
        LQuery.SQL.Text :=
          'SELECT TRIM(TIPO) AS TIPO, DESCRICAO FROM FORMA_PAGAMENTO ' +
          'WHERE ID = :ID AND ATIVO = ''A''';
        LQuery.ParamByName('ID').AsLargeInt := LFormaId;
        LQuery.Open;
        if LQuery.IsEmpty then
        begin
          EnviarErro(Res, 'Forma de pagamento inválida.',
            THTTPStatus.BadRequest);
          Exit;
        end;
        LTipoForma := Trim(LQuery.FieldByName('TIPO').AsString);
        LNumeroForma := LQuery.FieldByName('DESCRICAO').AsString;
        LQuery.Close;
        if SameText(LTipoForma, 'DI') then
        begin
          EnviarErro(Res, 'Dinheiro não usa cobrança eletrônica — ' +
            'use POST /api/pdv/vendas.', THTTPStatus.BadRequest);
          Exit;
        end;

        if not ItensDaVendaPDV(LItens, LQuery, LEmpresaId,
          LItensServico, LMensagem) then
        begin
          EnviarErro(Res, LMensagem, THTTPStatus.BadRequest);
          Exit;
        end;
      finally
        LQuery.Free;
      end;

      LSubtotal := 0;
      for I := 0 to High(LItensServico) do
        LSubtotal := LSubtotal + TotalItemPDV(LItensServico[I].Quantidade,
          LItensServico[I].PrecoUnitario);
      LTotal := TotalVendaPDV(LSubtotal, LDesconto);
      LTipoCobranca := LBody.Get('tipo_cobranca',
        TipoCobrancaDaForma(LTipoForma));
      LJsonCarrinho := JsonCarrinho(LItensServico, LDesconto, LTotal);

      LServicoPDV := TPDVService.Create;
      try
        LCaixaId := LServicoPDV.CaixaAberto(LUsuarioId);
      finally
        LServicoPDV.Free;
      end;
      if LCaixaId <= 0 then
      begin
        EnviarErro(Res, 'Nenhum caixa aberto. Abra o caixa antes de vender.',
          THTTPStatus.Conflict);
        Exit;
      end;

      if LIdem = '' then
        LIdem := 'PDV-' + IntToStr(LUsuarioId) + '-' +
          IntToStr(DateTimeToUnix(Now)) + '-' + IntToStr(Random(9999));

      LBandeira := Trim(LBody.Get('bandeira', ''));

      LServicoPag := TPagamentoService.Create;
      try
        LPagamentoId := LServicoPag.IniciarCobranca(LCaixaId, LFormaId,
          LTotal, LDesconto, LJsonCarrinho, LIdem, LTipoCobranca,
          LBandeira);
      finally
        LServicoPag.Free;
      end;

      { detalhes para a tela de espera (QR, instruções, expiração) }
      LQuery := TSQLQuery.Create(nil);
      LObj := TJSONObject.Create;
      try
        LQuery.DataBase := LConexao.Connection;
        LQuery.Transaction := LConexao.Transaction;
        LQuery.SQL.Text :=
          'SELECT PROVEDOR, STATUS, PROVEDOR_TXID, QR_PAYLOAD, ' +
          '  QR_IMAGEM_URL, EXPIRA_EM, OBSERVACOES FROM PAGAMENTO ' +
          'WHERE ID = :ID';
        LQuery.ParamByName('ID').AsLargeInt := LPagamentoId;
        LQuery.Open;
        LObj.Add('pagamento_id', LPagamentoId);
        LObj.Add('status', LQuery.FieldByName('STATUS').AsString);
        LObj.Add('provedor', LQuery.FieldByName('PROVEDOR').AsString);
        LObj.Add('tipo_cobranca', LTipoCobranca);
        LObj.Add('valor', LTotal);
        LObj.Add('forma_pagamento', LNumeroForma);
        LObj.Add('txid', LQuery.FieldByName('PROVEDOR_TXID').AsString);
        LObj.Add('qr_payload', LQuery.FieldByName('QR_PAYLOAD').AsString);
        LObj.Add('qr_imagem_url',
          LQuery.FieldByName('QR_IMAGEM_URL').AsString);
        LObj.Add('instrucoes', LQuery.FieldByName('OBSERVACOES').AsString);
        if not LQuery.FieldByName('EXPIRA_EM').IsNull then
          LObj.Add('expira_em',
            LQuery.FieldByName('EXPIRA_EM').AsDateTime);
      finally
        LQuery.Free;
      end;
      Res.Send(LObj.AsJSON).Status(THTTPStatus.Created);
      LObj.Free;
    except
      on E: Exception do
        EnviarErro(Res, E.Message, THTTPStatus.BadRequest);
    end;
  finally
    LBody.Free;
  end;
end;

{ ------------------------------------------------------------------
  GET /api/pdv/pagamentos/:id/status
  Polling da tela de espera. Quando APROVADO e ainda nao havia
  venda, TPagamentoService.ConsultarStatus finaliza a venda.
  ------------------------------------------------------------------ }
procedure GetPagamentoStatus(Req: THorseRequest; Res: THorseResponse);
var
  LUsuarioId, LEmpresaId: Int64;
  LPagamentoId, LVendaId: Int64;
  LServico: TPagamentoService;
  LStatus: TStatusPagamento;
  LNumero: string;
  LTotal: Double;
  LObj: TJSONObject;
begin
  if not TokenOuErro(Req, Res, LUsuarioId, LEmpresaId) then
    Exit;

  LPagamentoId := StrToInt64Def(Req.Params['id'], 0);
  if LPagamentoId <= 0 then
  begin
    EnviarErro(Res, 'Pagamento inválido.', THTTPStatus.BadRequest);
    Exit;
  end;

  LServico := TPagamentoService.Create;
  try
    LStatus := LServico.ConsultarStatus(LPagamentoId, LVendaId,
      LNumero, LTotal);
  finally
    LServico.Free;
  end;

  LObj := TJSONObject.Create;
  try
    LObj.Add('pagamento_id', LPagamentoId);
    LObj.Add('status', StatusParaTexto(LStatus));
    if LVendaId > 0 then
    begin
      LObj.Add('venda_id', LVendaId);
      LObj.Add('numero', LNumero);
      LObj.Add('total', LTotal);
    end;
    Res.Send(LObj.AsJSON).Status(THTTPStatus.OK);
  finally
    LObj.Free;
  end;
end;

{ ------------------------------------------------------------------
  POST /api/pdv/pagamentos/:id/cancelar
  ------------------------------------------------------------------ }
procedure PostPagamentoCancelar(Req: THorseRequest; Res: THorseResponse);
var
  LUsuarioId, LEmpresaId: Int64;
  LPagamentoId: Int64;
  LServico: TPagamentoService;
  LObj: TJSONObject;
begin
  if not TokenOuErro(Req, Res, LUsuarioId, LEmpresaId) then
    Exit;

  LPagamentoId := StrToInt64Def(Req.Params['id'], 0);
  if LPagamentoId <= 0 then
  begin
    EnviarErro(Res, 'Pagamento inválido.', THTTPStatus.BadRequest);
    Exit;
  end;

  try
    LServico := TPagamentoService.Create;
    try
      LServico.CancelarCobranca(LPagamentoId);
    finally
      LServico.Free;
    end;
  except
    on E: Exception do
    begin
      EnviarErro(Res, E.Message, THTTPStatus.BadRequest);
      Exit;
    end;
  end;

  LObj := TJSONObject.Create;
  try
    LObj.Add('pagamento_id', LPagamentoId);
    LObj.Add('status', 'CANCELADO');
    LObj.Add('message', 'Cobrança cancelada.');
    Res.Send(LObj.AsJSON).Status(THTTPStatus.OK);
  finally
    LObj.Free;
  end;
end;

{ Mapeia o status textual do PSP para TStatusPagamento.
  Aceita sinônimos comuns (approved/paid/confirmed...). }
function StatusDoWebhook(const AStatus: string): TStatusPagamento;
begin
  if SameText(AStatus, 'APROVADO') or SameText(AStatus, 'APPROVED') or
     SameText(AStatus, 'PAID') or SameText(AStatus, 'CONFIRMED') or
     SameText(AStatus, 'RECEIVED') then
    Result := spAprovado
  else if SameText(AStatus, 'CANCELADO') or SameText(AStatus, 'CANCELLED')
          or SameText(AStatus, 'CANCELED') or SameText(AStatus, 'VOIDED') then
    Result := spCancelado
  else if SameText(AStatus, 'EXPIRADO') or SameText(AStatus, 'EXPIRED')
          or SameText(AStatus, 'EXPIRED_BY_TIMEOUT') then
    Result := spExpirado
  else if SameText(AStatus, 'RECUSADO') or SameText(AStatus, 'REFUSED')
          or SameText(AStatus, 'REJECTED') or SameText(AStatus, 'FAILED')
          or SameText(AStatus, 'DENIED') then
    Result := spRecusado
  else
    Result := spProcessando;
end;

{ Extrai "chave=valor" de uma lista separada por virgula
  (cabecalho x-signature do Mercado Pago: "ts=...,v1=..."). }
function ValorDoPar(const ALista, AChave: string): string;
var
  LPartes: TStringList;
  I: Integer;
  LPar: string;
begin
  Result := '';
  LPartes := TStringList.Create;
  try
    LPartes.Delimiter := ',';
    LPartes.StrictDelimiter := True;
    LPartes.DelimitedText := ALista;
    for I := 0 to LPartes.Count - 1 do
    begin
      LPar := Trim(LPartes[I]);
      if Pos(AChave + '=', LPar) = 1 then
        Exit(Copy(LPar, Length(AChave) + 2, MaxInt));
    end;
  finally
    LPartes.Free;
  end;
end;

{ Validacao x-signature do Mercado Pago:
    manifesto = "id:<data.id>;request-id:<x-request-id>;ts:<ts>;"
    v1 = HMAC-SHA256(manifesto, PAG_WEBHOOK_SECRET) em hex minusculo.
  Fonte: documentacao de webhooks do Mercado Pago. }
function AssinaturaMercadoPagoValida(Req: THorseRequest;
  const ADataId, ASecret: string): Boolean;
var
  LSignature, LTs, LV1, LRequestId, LManifesto, LV1Calc: string;
begin
  Result := False;
  LSignature := Trim(Req.Headers['x-signature']);
  if LSignature = '' then
    LSignature := Trim(Req.Headers['X-Signature']);
  if LSignature = '' then
    Exit;
  LRequestId := Trim(Req.Headers['x-request-id']);
  if LRequestId = '' then
    LRequestId := Trim(Req.Headers['X-Request-Id']);
  LTs := ValorDoPar(LSignature, 'ts');
  LV1 := LowerCase(ValorDoPar(LSignature, 'v1'));
  if (LTs = '') or (LV1 = '') or (LRequestId = '') or (ADataId = '') then
    Exit;
  LManifesto := 'id:' + ADataId + ';request-id:' + LRequestId +
    ';ts:' + LTs + ';';
  LV1Calc := LowerCase(HMAC_SHA256_Hex(LManifesto, ASecret));
  Result := LV1Calc = LV1;
end;

{ ------------------------------------------------------------------
  POST /api/pdv/pagamentos/webhook  (PUBLICA - sem JWT)
  Formato simples: { provedor, txid, status, assinatura? }
  Formato Mercado Pago: query "?data.id=<id>" + body
    {"action":"payment.*","data":{"id":"<id>"}} + headers
    x-signature/x-request-id. Nesse caso o status NAO vem no body:
    consultamos o provedor (ConsultarStatus) e ele decide.
  Autenticidade: PAG_WEBHOOK_SECRET (CONFIGURACAO da empresa).
  ------------------------------------------------------------------ }
procedure PostPagamentoWebhook(Req: THorseRequest; Res: THorseResponse);
var
  LBody: TJSONObject;
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LServico: TPagamentoService;
  LConfig: TConfiguracaoService;
  LEmpresaId, LUsuarioId, LPagamentoId, LVendaId: Int64;
  LProvider, LTxId, LStatusTxt, LAssinatura, LSecret: string;
  LStatus: TStatusPagamento;
  LNumero: string;
  LTotal: Double;
  LObj: TJSONObject;
  LAplicado: Boolean;
  LDataJson: TJSONData;
  LMPDataId: string;
begin
  if not CorpoJSON(Req, Res, LBody) then
    Exit;
  try
    { Mercado Pago notifica com body {"data":{"id":...}} e/ou query
      ?data.id=... — sem provedor/txid/status no formato simples. }
    LMPDataId := '';
    LDataJson := LBody.Find('data');
    if (LDataJson <> nil) and (LDataJson.JSONType = jtObject) then
      LMPDataId := Trim(TJSONObject(LDataJson).Get('id', ''));
    if LMPDataId = '' then
      LMPDataId := Trim(Req.Query['data.id']);

    if LMPDataId <> '' then
    begin
      LProvider := 'MERCADOPAGO';
      LTxId := LMPDataId;
      LStatusTxt := '';   { status real e consultado no provedor }
    end
    else
    begin
      LProvider := Trim(LBody.Get('provedor', ''));
      LTxId := Trim(LBody.Get('txid', ''));
      LStatusTxt := Trim(LBody.Get('status', ''));
      LAssinatura := Trim(LBody.Get('assinatura', ''));
      if (LProvider = '') or (LTxId = '') or (LStatusTxt = '') then
      begin
        EnviarErro(Res, 'provedor, txid e status são obrigatórios.',
          THTTPStatus.BadRequest);
        Exit;
      end;
    end;

    { localiza a cobranca pelo par provedor+txid (sem empresa ainda) }
    LConexao := TConexao.GetInstance;
    LQuery := TSQLQuery.Create(nil);
    try
      LQuery.DataBase := LConexao.Connection;
      LQuery.Transaction := LConexao.Transaction;
      LQuery.SQL.Text :=
        'SELECT FIRST 1 ID, EMPRESA_ID, USUARIO_ID FROM PAGAMENTO ' +
        'WHERE PROVEDOR = :PROV AND PROVEDOR_TXID = :TX';
      LQuery.ParamByName('PROV').AsString := LProvider;
      LQuery.ParamByName('TX').AsString := LTxId;
      LQuery.Open;
      if LQuery.IsEmpty then
      begin
        { PSP pode reenviar txid desconhecido: responde 200 para
          nao gerar retentativa infinita, mas nao altera nada }
        LObj := TJSONObject.Create;
        try
          LObj.Add('recebido', True);
          LObj.Add('encontrado', False);
          Res.Send(LObj.AsJSON).Status(THTTPStatus.OK);
        finally
          LObj.Free;
        end;
        Exit;
      end;
      LPagamentoId := LQuery.FieldByName('ID').AsLargeInt;
      LEmpresaId := LQuery.FieldByName('EMPRESA_ID').AsLargeInt;
      LUsuarioId := LQuery.FieldByName('USUARIO_ID').AsLargeInt;
    finally
      LQuery.Free;
    end;

    { contexto de sessao da empresa dona da cobranca }
    TSessao.DefinirContexto(LUsuarioId, LEmpresaId, 0, '', '', False);
    try
      { assinatura: se PAG_WEBHOOK_SECRET estiver configurado,
        exige correspondencia; sem secret configurado aceita
        (ambiente de desenvolvimento — configurar em producao) }
      LConfig := TConfiguracaoService.Create;
      try
        LSecret := Trim(LConfig.LerValor('PAG_WEBHOOK_SECRET'));
      finally
        LConfig.Free;
      end;
      if LMPDataId <> '' then
      begin
        { Mercado Pago: x-signature e OBRIGATORIA e o secret precisa
          estar configurado — sem ele nao ha como autenticar. }
        if (LSecret = '') or
           not AssinaturaMercadoPagoValida(Req, LMPDataId, LSecret) then
        begin
          EnviarErro(Res, 'Assinatura de webhook inválida.',
            THTTPStatus.Unauthorized);
          Exit;
        end;
      end
      else if (LSecret <> '') and not SameText(LAssinatura, LSecret) then
      begin
        { formato simples: secret configurado exige correspondencia;
          sem secret aceita (desenvolvimento — configurar em producao) }
        EnviarErro(Res, 'Assinatura de webhook inválida.',
          THTTPStatus.Unauthorized);
        Exit;
      end;

      LServico := TPagamentoService.Create;
      try
        if LMPDataId <> '' then
        begin
          { status real vem do proprio Mercado Pago via ConsultarStatus
            (que tambem finaliza a venda se aprovado — idempotente) }
          LStatus := LServico.ConsultarStatus(LPagamentoId, LVendaId,
            LNumero, LTotal);
          LAplicado := True;
        end
        else
        begin
          LStatus := StatusDoWebhook(LStatusTxt);
          LAplicado := LServico.AplicarStatusExterno(LPagamentoId, LStatus,
            'Webhook ' + LProvider + ': ' + LStatusTxt);

          { se ficou aprovado e ainda nao gerou venda, finaliza agora }
          if LAplicado and (LStatus = spAprovado) then
            LServico.ConsultarStatus(LPagamentoId, LVendaId, LNumero,
              LTotal)
          else
            LVendaId := 0;
        end;
      finally
        LServico.Free;
      end;

      LObj := TJSONObject.Create;
      try
        LObj.Add('recebido', True);
        LObj.Add('pagamento_id', LPagamentoId);
        LObj.Add('status', StatusParaTexto(LStatus));
        LObj.Add('aplicado', LAplicado);
        if LVendaId > 0 then
        begin
          LObj.Add('venda_id', LVendaId);
          LObj.Add('numero', LNumero);
          LObj.Add('total', LTotal);
        end;
        Res.Send(LObj.AsJSON).Status(THTTPStatus.OK);
      finally
        LObj.Free;
      end;
    finally
      TSessao.LimparContexto;
    end;
  finally
    LBody.Free;
  end;
end;

{ ------------------------------------------------------------------
  GET /api/pdv/pagamentos?status=&de=&ate=
  Conciliacao: lista cobrancas da empresa com filtro opcional.
  ------------------------------------------------------------------ }
procedure GetPagamentos(Req: THorseRequest; Res: THorseResponse);
var
  LUsuarioId, LEmpresaId: Int64;
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LArray: TJSONArray;
  LObj: TJSONObject;
  LSql, LStatus, LDe, LAte: string;
begin
  if not TokenOuErro(Req, Res, LUsuarioId, LEmpresaId) then
    Exit;

  LStatus := Trim(Req.Query['status']);
  LDe := Trim(Req.Query['de']);
  LAte := Trim(Req.Query['ate']);

  LSql :=
    'SELECT ID, PROVEDOR, TIPO_COBRANCA, BANDEIRA, STATUS, VALOR, ' +
    '  DESCONTO, PROVEDOR_TXID, PEDIDO_VENDA_ID, MOTIVO, ' +
    '  DATA_CADASTRO, CONFIRMADO_EM, EXPIRA_EM ' +
    'FROM PAGAMENTO WHERE EMPRESA_ID = :EMP ';
  if LStatus <> '' then
    LSql := LSql + 'AND STATUS = :STS ';
  if LDe <> '' then
    LSql := LSql + 'AND DATA_CADASTRO >= :DE ';
  if LAte <> '' then
    LSql := LSql + 'AND DATA_CADASTRO < :ATE ';
  LSql := LSql + 'ORDER BY ID DESC ROWS 200';

  LConexao := TConexao.GetInstance;
  LQuery := TSQLQuery.Create(nil);
  LArray := TJSONArray.Create;
  try
    LQuery.DataBase := LConexao.Connection;
    LQuery.Transaction := LConexao.Transaction;
    LQuery.SQL.Text := LSql;
    LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
    if LStatus <> '' then
      LQuery.ParamByName('STS').AsString := LStatus;
    if LDe <> '' then
      LQuery.ParamByName('DE').AsDateTime :=
        StrToDateTimeDef(LDe + ' 00:00:00', Now);
    if LAte <> '' then
      LQuery.ParamByName('ATE').AsDateTime :=
        StrToDateTimeDef(LAte + ' 23:59:59', Now);
    LQuery.Open;
    while not LQuery.EOF do
    begin
      LObj := TJSONObject.Create;
      LObj.Add('id', LQuery.FieldByName('ID').AsLargeInt);
      LObj.Add('provedor', LQuery.FieldByName('PROVEDOR').AsString);
      LObj.Add('tipo_cobranca',
        LQuery.FieldByName('TIPO_COBRANCA').AsString);
      LObj.Add('bandeira', LQuery.FieldByName('BANDEIRA').AsString);
      LObj.Add('status', LQuery.FieldByName('STATUS').AsString);
      LObj.Add('valor', LQuery.FieldByName('VALOR').AsFloat);
      LObj.Add('desconto', LQuery.FieldByName('DESCONTO').AsFloat);
      LObj.Add('txid', LQuery.FieldByName('PROVEDOR_TXID').AsString);
      if LQuery.FieldByName('PEDIDO_VENDA_ID').IsNull then
        LObj.Add('venda_id', Int64(0))
      else
        LObj.Add('venda_id',
          LQuery.FieldByName('PEDIDO_VENDA_ID').AsLargeInt);
      LObj.Add('motivo', LQuery.FieldByName('MOTIVO').AsString);
      LObj.Add('data_cadastro',
        LQuery.FieldByName('DATA_CADASTRO').AsDateTime);
      if not LQuery.FieldByName('CONFIRMADO_EM').IsNull then
        LObj.Add('confirmado_em',
          LQuery.FieldByName('CONFIRMADO_EM').AsDateTime);
      LArray.Add(LObj);
      LQuery.Next;
    end;
    Res.Send(LArray.AsJSON).Status(THTTPStatus.OK);
    LArray.Free;
  finally
    LQuery.Free;
  end;
end;

{ ------------------------------------------------------------------
  F2 - espelho de leitura das vendas do PDV
  Uma venda do PDV é um PEDIDO_VENDA com MOVIMENTO_CAIXA TIPO='V'
  ligado ao pedido (mesma gravação de TPDVService.SalvarVenda).
  O caixa precisa pertencer à empresa do token (ou ser legado sem
  empresa), preservando o escopo de TCaixaService.
  ------------------------------------------------------------------ }
procedure GetVendasPDV(Req: THorseRequest; Res: THorseResponse);
var
  LUsuarioId, LEmpresaId, LTotal, LCaixaId: Int64;
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LArray: TJSONArray;
  LObj: TJSONObject;
  P: TPaginacao;
  LSql, LFrom, LWhere, SCaixaId: string;
  LDe, LAte: TDate;
  LTemDe, LTemAte: Boolean;
begin
  if not TokenOuErro(Req, Res, LUsuarioId, LEmpresaId) then
    Exit;
  if not LerDatasDeAte(Req, Res, LDe, LAte, LTemDe, LTemAte) then
    Exit;

  LCaixaId := 0;
  SCaixaId := Trim(Req.Query['caixa_id']);
  if SCaixaId <> '' then
  begin
    LCaixaId := StrToInt64Def(SCaixaId, 0);
    if LCaixaId <= 0 then
    begin
      EnviarErro(Res, 'Caixa inválido.', THTTPStatus.BadRequest);
      Exit;
    end;
  end;

  LFrom :=
    'FROM PEDIDO_VENDA PV ' +
    'LEFT JOIN PESSOA C ON C.ID = PV.CLIENTE_ID AND C.TIPO = ''C'' ';
  LWhere :=
    'WHERE PV.EMPRESA_ID = :EMP ' +
    'AND EXISTS (SELECT 1 FROM MOVIMENTO_CAIXA MC ' +
    '  JOIN CAIXA CX ON CX.ID = MC.CAIXA_ID ' +
    '  WHERE MC.PEDIDO_VENDA_ID = PV.ID AND MC.TIPO = ''V'' ' +
    '    AND (CX.EMPRESA_ID = :EMP OR CX.EMPRESA_ID IS NULL)) ';
  if LCaixaId > 0 then
    LWhere := LWhere +
      'AND EXISTS (SELECT 1 FROM MOVIMENTO_CAIXA MCX ' +
      '  WHERE MCX.PEDIDO_VENDA_ID = PV.ID AND MCX.TIPO = ''V'' ' +
      '    AND MCX.CAIXA_ID = :CX) ';
  if LTemDe then
    LWhere := LWhere + 'AND PV.DATA_EMISSAO >= :DE ';
  if LTemAte then
    LWhere := LWhere + 'AND PV.DATA_EMISSAO < :DF ';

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
        if LCaixaId > 0 then
          LQuery.ParamByName('CX').AsLargeInt := LCaixaId;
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
        'SELECT PV.ID, PV.NUMERO, COALESCE(C.NOME, ''(sem cliente)'') AS CLIENTE, ' +
        'PV.DATA_EMISSAO, PV.TOTAL, PV.DESCONTO, PV.STATUS, ' +
        SqlCaseStatusPedido('PV.STATUS') + ' AS STATUS_DESC, ' +
        '(SELECT FIRST 1 MC.CAIXA_ID FROM MOVIMENTO_CAIXA MC ' +
        '   WHERE MC.PEDIDO_VENDA_ID = PV.ID AND MC.TIPO = ''V'' ' +
        '   ORDER BY MC.ID DESC) AS CAIXA_ID, ' +
        '(SELECT FIRST 1 CX.NUMERO FROM MOVIMENTO_CAIXA MC ' +
        '   JOIN CAIXA CX ON CX.ID = MC.CAIXA_ID ' +
        '   WHERE MC.PEDIDO_VENDA_ID = PV.ID AND MC.TIPO = ''V'' ' +
        '   ORDER BY MC.ID DESC) AS CAIXA_NUMERO ' +
        LFrom + LWhere + 'ORDER BY PV.DATA_EMISSAO DESC, PV.ID DESC ';
      if P.Ativa then
        LSql := LSql + 'ROWS :LINI TO :LIMF'
      else
        LSql := LSql + 'ROWS 100';
      LQuery.SQL.Text := LSql;
      LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      if LCaixaId > 0 then
        LQuery.ParamByName('CX').AsLargeInt := LCaixaId;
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
        LObj.Add('numero', CampoTextoTrim(LQuery, 'NUMERO'));
        LObj.Add('cliente', CampoTextoTrim(LQuery, 'CLIENTE'));
        LObj.Add('data_emissao', CampoDataISO(LQuery, 'DATA_EMISSAO'));
        LObj.Add('total', CampoDouble(LQuery, 'TOTAL'));
        LObj.Add('desconto', CampoDouble(LQuery, 'DESCONTO'));
        LObj.Add('status', CampoTextoTrim(LQuery, 'STATUS'));
        LObj.Add('status_desc', CampoTextoTrim(LQuery, 'STATUS_DESC'));
        LObj.Add('caixa_id', CampoInteiro(LQuery, 'CAIXA_ID'));
        LObj.Add('caixa_numero', CampoTextoTrim(LQuery, 'CAIXA_NUMERO'));
        LArray.Add(LObj);
        LQuery.Next;
      end;

      if P.Ativa then
        EnviarPagina(Res, LArray, LTotal, P)
      else
        Res.Send(LArray.AsJSON).Status(THTTPStatus.OK);
    except
      on E: Exception do
        EnviarErro(Res, 'Falha ao listar vendas do PDV: ' + E.Message,
          THTTPStatus.InternalServerError);
    end;
  finally
    LArray.Free;
    LQuery.Free;
  end;
end;

procedure GetVendaPDVById(Req: THorseRequest; Res: THorseResponse);
var
  LUsuarioId, LEmpresaId, LId: Int64;
  LConexao: TConexao;
  LQuery: TSQLQuery;
  LObj: TJSONObject;
  LItens: TJSONArray;
  LItem: TJSONObject;
  LStatus: string;
begin
  if not TokenOuErro(Req, Res, LUsuarioId, LEmpresaId) then
    Exit;

  LId := StrToInt64Def(Req.Params['id'], 0);
  if LId <= 0 then
  begin
    EnviarErro(Res, 'Venda do PDV inválida.', THTTPStatus.BadRequest);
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
        'SELECT PV.ID, PV.NUMERO, PV.CLIENTE_ID, ' +
        'COALESCE(C.NOME, ''(sem cliente)'') AS CLIENTE, PV.DATA_EMISSAO, ' +
        'PV.SUBTOTAL, PV.DESCONTO, PV.ACRESCIMO, PV.TOTAL, PV.STATUS, ' +
        SqlCaseStatusPedido('PV.STATUS') + ' AS STATUS_DESC, ' +
        'PV.OBSERVACOES, PV.FORMA_PAGAMENTO_ID, ' +
        'COALESCE(FP.DESCRICAO, '''') AS FORMA_PAGAMENTO, ' +
        '(SELECT FIRST 1 MC.CAIXA_ID FROM MOVIMENTO_CAIXA MC ' +
        '   WHERE MC.PEDIDO_VENDA_ID = PV.ID AND MC.TIPO = ''V'' ' +
        '   ORDER BY MC.ID DESC) AS CAIXA_ID, ' +
        '(SELECT FIRST 1 CX.NUMERO FROM MOVIMENTO_CAIXA MC ' +
        '   JOIN CAIXA CX ON CX.ID = MC.CAIXA_ID ' +
        '   WHERE MC.PEDIDO_VENDA_ID = PV.ID AND MC.TIPO = ''V'' ' +
        '   ORDER BY MC.ID DESC) AS CAIXA_NUMERO ' +
        'FROM PEDIDO_VENDA PV ' +
        'LEFT JOIN PESSOA C ON C.ID = PV.CLIENTE_ID AND C.TIPO = ''C'' ' +
        'LEFT JOIN FORMA_PAGAMENTO FP ON FP.ID = PV.FORMA_PAGAMENTO_ID ' +
        'WHERE PV.ID = :ID AND PV.EMPRESA_ID = :EMP ' +
        'AND EXISTS (SELECT 1 FROM MOVIMENTO_CAIXA MC2 ' +
        '  JOIN CAIXA CX2 ON CX2.ID = MC2.CAIXA_ID ' +
        '  WHERE MC2.PEDIDO_VENDA_ID = PV.ID AND MC2.TIPO = ''V'' ' +
        '    AND (CX2.EMPRESA_ID = :EMP OR CX2.EMPRESA_ID IS NULL))';
      LQuery.ParamByName('ID').AsLargeInt := LId;
      LQuery.ParamByName('EMP').AsLargeInt := LEmpresaId;
      LQuery.Open;
      if LQuery.IsEmpty then
      begin
        EnviarErro(Res, 'Venda do PDV não encontrada.', THTTPStatus.NotFound);
        Exit;
      end;

      LObj := TJSONObject.Create;
      LObj.Add('id', CampoInteiro(LQuery, 'ID'));
      LObj.Add('numero', CampoTextoTrim(LQuery, 'NUMERO'));
      LObj.Add('cliente_id', CampoInteiro(LQuery, 'CLIENTE_ID'));
      LObj.Add('cliente', CampoTextoTrim(LQuery, 'CLIENTE'));
      LObj.Add('data_emissao', CampoDataISO(LQuery, 'DATA_EMISSAO'));
      LObj.Add('subtotal', CampoDouble(LQuery, 'SUBTOTAL'));
      LObj.Add('desconto', CampoDouble(LQuery, 'DESCONTO'));
      LObj.Add('acrescimo', CampoDouble(LQuery, 'ACRESCIMO'));
      LObj.Add('total', CampoDouble(LQuery, 'TOTAL'));
      LStatus := CampoTextoTrim(LQuery, 'STATUS');
      LObj.Add('status', LStatus);
      LObj.Add('status_desc', CampoTextoTrim(LQuery, 'STATUS_DESC'));
      LObj.Add('observacoes', CampoTextoTrim(LQuery, 'OBSERVACOES'));
      LObj.Add('forma_pagamento_id',
        CampoInteiro(LQuery, 'FORMA_PAGAMENTO_ID'));
      LObj.Add('forma_pagamento', CampoTextoTrim(LQuery, 'FORMA_PAGAMENTO'));
      LObj.Add('caixa_id', CampoInteiro(LQuery, 'CAIXA_ID'));
      LObj.Add('caixa_numero', CampoTextoTrim(LQuery, 'CAIXA_NUMERO'));
      LQuery.Close;

      LQuery.SQL.Text :=
        'SELECT IP.ID, IP.PRODUTO_ID, COALESCE(P.CODIGO, '''') AS CODIGO, ' +
        'COALESCE(P.DESCRICAO, '''') AS PRODUTO, IP.QUANTIDADE, ' +
        'CAST(COALESCE(IP.PRECO_UNITARIO, IP.VALOR_UNITARIO, 0) ' +
        '  AS NUMERIC(15,4)) AS VALOR_UNITARIO, ' +
        'CAST(COALESCE(IP.DESCONTO, 0) AS NUMERIC(15,4)) AS DESCONTO, ' +
        'CAST(COALESCE(IP.VALOR_TOTAL, 0) AS NUMERIC(15,4)) AS VALOR_TOTAL, ' +
        'COALESCE(IP.CFOP, '''') AS CFOP ' +
        'FROM ITEM_PEDIDO IP LEFT JOIN PRODUTO P ON P.ID = IP.PRODUTO_ID ' +
        'WHERE IP.PEDIDO_VENDA_ID = :PED ORDER BY IP.ID';
      LQuery.ParamByName('PED').AsLargeInt := LId;
      LQuery.Open;

      LItens := TJSONArray.Create;
      try
        while not LQuery.EOF do
        begin
          LItem := TJSONObject.Create;
          LItem.Add('id', CampoInteiro(LQuery, 'ID'));
          LItem.Add('produto_id', CampoInteiro(LQuery, 'PRODUTO_ID'));
          LItem.Add('codigo', CampoTextoTrim(LQuery, 'CODIGO'));
          LItem.Add('produto', CampoTextoTrim(LQuery, 'PRODUTO'));
          LItem.Add('quantidade', CampoDouble(LQuery, 'QUANTIDADE'));
          LItem.Add('valor_unitario', CampoDouble(LQuery, 'VALOR_UNITARIO'));
          LItem.Add('desconto', CampoDouble(LQuery, 'DESCONTO'));
          LItem.Add('valor_total', CampoDouble(LQuery, 'VALOR_TOTAL'));
          LItem.Add('cfop', CampoTextoTrim(LQuery, 'CFOP'));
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
        EnviarErro(Res, 'Falha ao carregar a venda do PDV: ' + E.Message,
          THTTPStatus.InternalServerError);
    end;
  finally
    LObj.Free;
    LQuery.Free;
  end;
end;

procedure RegistrarRotasPDV;
begin
  THorse.Get('/api/pdv/status', @GetStatus);
  THorse.Post('/api/pdv/caixa/abrir', @PostAbrirCaixa);
  THorse.Post('/api/pdv/caixa/fechar', @PostFecharCaixa);
  THorse.Post('/api/pdv/caixa/movimento', @PostMovimentoCaixa);
  THorse.Get('/api/pdv/produtos', @GetProdutos);
  THorse.Get('/api/pdv/produtos/buscar', @GetProdutoBuscar);
  THorse.Get('/api/pdv/formas-pagamento', @GetFormasPagamento);
  THorse.Get('/api/pdv/vendas', @GetVendasPDV);
  THorse.Get('/api/pdv/vendas/:id', @GetVendaPDVById);
  THorse.Post('/api/pdv/vendas', @PostVendaPDV);
  THorse.Post('/api/pdv/pagamentos/iniciar', @PostPagamentoIniciar);
  THorse.Get('/api/pdv/pagamentos/:id/status', @GetPagamentoStatus);
  THorse.Post('/api/pdv/pagamentos/:id/cancelar', @PostPagamentoCancelar);
  THorse.Post('/api/pdv/pagamentos/webhook', @PostPagamentoWebhook);
  THorse.Get('/api/pdv/pagamentos', @GetPagamentos);
end;

end.

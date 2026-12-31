unit uRelatorioTest;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Testes dos relatórios operacionais e exportação (F7)
  ------------------------------------------------------------
  Cobre TRelatorioService:
    - Pedidos de venda: período, status, pesquisa por número/
      cliente, isolamento por empresa e período inválido;
    - Vendas por produto: agregação de itens de pedidos não
      cancelados, filtros de período/status/pesquisa e exclusão
      do status C;
    - Contas a receber e a pagar: período (vencimento), status,
      pesquisa, saldo (valor + juros + multa - pago), descrição
      do status e isolamento por empresa;
    - Estoque atual: soma das linhas de ESTOQUE por produto da
      empresa, custo médio, valor em estoque, situação (zerado/
      abaixo do mínimo/normal) e filtro de pesquisa;
    - Produtos e clientes: situação A/I, pesquisa por código,
      descrição, código de barras ou documento/cidade, exclusão
      de fornecedores da lista de clientes e isolamento;
    - Exportação CSV: UTF-8 com BOM, cabeçalho acentuado,
      separador ';', aspas/; escapados, datas pt-BR e números
      com vírgula decimal;
    - Exportação XLSX: arquivo OpenXML válido, entradas do zip
      verificadas com TUnZipper, XML com texto escapado, números
      nativos e cabeçalho congelado.

  Padrão da suíte: dados com sufixo de timestamp, limpeza
  explícita no finally, nenhum mock de banco e LOG_SISTEMA cortado
  pelo topo capturado antes da suíte.
  ============================================================ }

interface

uses
  Classes, SysUtils, SQLDB, uAssert, uConexao, uSessao, uRelatorioService;

type
  { TRelatorioTest }
  TRelatorioTest = class
  public
    class procedure RunAllTests(ASuite: TTestSuite);
  end;

implementation

uses
  DateUtils, zipper, uPedidoStatus;

{ TRelatorioTest }

class procedure TRelatorioTest.RunAllTests(ASuite: TTestSuite);
var
  LConexao: TConexao;
  LSessao: TSessao;
  LQuery: TSQLQuery;
  LResultado: TSQLQuery;
  LService: TRelatorioService;
  LSufixo: string;
  LTopoLog: Int64;
  LFinReceberId: Int64;
  LFinPagarId: Int64;
  LClienteId: Int64;
  LClienteInativoId: Int64;
  LClienteOutraId: Int64;
  LFornecedorId: Int64;
  LProdutoAId: Int64;
  LProdutoBId: Int64;
  LProdutoCId: Int64;
  LPedido1Id: Int64;
  LPedido2Id: Int64;
  LPedido3Id: Int64;
  LPedidoOutraId: Int64;
  LPedidoAntigoId: Int64;
  LDataInicio: TDateTime;
  LDataFim: TDateTime;
  LDataA: TDateTime;
  LDataB: TDateTime;
  LDataAntiga: TDateTime;

  function NumeroDoc(const ADigito: string): string;
  begin
    Result := '0' + ADigito + LSufixo;
  end;

  function NovoFiltro(AInicio, AFim: TDateTime; const AStatus,
    APesquisa: string): TRelatorioFiltro;
  begin
    Result.DataInicio := AInicio;
    Result.DataFim := AFim;
    Result.Status := AStatus;
    Result.Pesquisa := APesquisa;
  end;

  function FiltroPadrao(const AStatus, APesquisa: string): TRelatorioFiltro;
  begin
    Result := NovoFiltro(LDataAntiga - 1, LDataFim, AStatus, APesquisa);
  end;

  function TextoEm(AQuery: TSQLQuery; const ACampo: string): string;
  begin
    Result := Trim(AQuery.FieldByName(ACampo).AsString);
  end;

  function FloatEm(AQuery: TSQLQuery; const ACampo: string): Double;
  begin
    Result := AQuery.FieldByName(ACampo).AsFloat;
  end;

  function QuaseIgual(A, B: Double): Boolean;
  begin
    Result := Abs(A - B) < 0.001;
  end;

  function ContarLinhas(AQuery: TSQLQuery): Integer;
  begin
    Result := 0;
    AQuery.DisableControls;
    try
      AQuery.First;
      while not AQuery.EOF do
      begin
        Inc(Result);
        AQuery.Next;
      end;
    finally
      AQuery.EnableControls;
    end;
    AQuery.First;
  end;

  function IrPara(AQuery: TSQLQuery; const ACampo, AValor: string): Boolean;
  var
    LValor: string;
  begin
    Result := False;
    AQuery.First;
    while not AQuery.EOF do
    begin
      LValor := Trim(AQuery.FieldByName(ACampo).AsString);
      if Pos(AValor, LValor) > 0 then
      begin
        Result := True;
        Exit;
      end;
      AQuery.Next;
    end;
  end;

  function IrParaExato(AQuery: TSQLQuery; const ACampo, AValor: string): Boolean;
  var
    LValor: string;
  begin
    Result := False;
    AQuery.First;
    while not AQuery.EOF do
    begin
      LValor := Trim(AQuery.FieldByName(ACampo).AsString);
      if LValor = AValor then
      begin
        Result := True;
        Exit;
      end;
      AQuery.Next;
    end;
  end;

  procedure Confirmar;
  begin
    LConexao.Confirmar;
  end;

  procedure Executar(const ASQL: string);
  begin
    LQuery.Close;
    LQuery.SQL.Text := ASQL;
    LQuery.ExecSQL;
    Confirmar;
  end;

  function LerFinId(const ATipo: string; const AFallback: Int64): Int64;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT FIRST 1 ID FROM FINANCEIRO WHERE EMPRESA_ID = 1 AND TIPO = :T ' +
      'ORDER BY ID';
    LQuery.ParamByName('T').AsString := ATipo;
    LQuery.Open;
    if not LQuery.IsEmpty then
      Result := LQuery.FieldByName('ID').AsLargeInt
    else
      Result := AFallback;
    LQuery.Close;
  end;

  function CriarPessoa(const ANome, ATipo, ATipoPessoa, AAtivo, ADoc,
    ACidade, AUF, ATelefone, AFantasia: string; AEmpresaId: Int64): Int64;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'INSERT INTO PESSOA (EMPRESA_ID, TIPO, TIPO_PESSOA, NOME, ' +
      '  NOME_FANTASIA, CPF_CNPJ, CIDADE, UF, TELEFONE, ATIVO, ' +
      '  DATA_CADASTRO) ' +
      'VALUES (:EMP, :TIPO, :TP, :NOME, :FANT, :DOC, :CID, :UF, :TEL, ' +
      '  :ATIVO, CURRENT_TIMESTAMP) RETURNING ID';
    LQuery.ParamByName('EMP').AsLargeInt := AEmpresaId;
    LQuery.ParamByName('TIPO').AsString := ATipo;
    LQuery.ParamByName('TP').AsString := ATipoPessoa;
    LQuery.ParamByName('NOME').AsString := ANome;
    if AFantasia = '' then
      LQuery.ParamByName('FANT').Clear
    else
      LQuery.ParamByName('FANT').AsString := AFantasia;
    LQuery.ParamByName('DOC').AsString := ADoc;
    LQuery.ParamByName('CID').AsString := ACidade;
    LQuery.ParamByName('UF').AsString := AUF;
    LQuery.ParamByName('TEL').AsString := ATelefone;
    LQuery.ParamByName('ATIVO').AsString := AAtivo;
    LQuery.Open;
    Result := LQuery.FieldByName('ID').AsLargeInt;
    LQuery.Close;
    Confirmar;
  end;

  function CriarProduto(const ACodigo, ACodigoBarras, ADescricao, AAtivo: string;
    ACusto, AVenda, AMinimo, AMaximo: Double; AEmpresaId: Int64): Int64;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'INSERT INTO PRODUTO (EMPRESA_ID, CATEGORIA_ID, UNIDADE_ID, CODIGO, ' +
      '  CODIGO_BARRAS, DESCRICAO, PRECO_CUSTO, PRECO_VENDA, ' +
      '  ESTOQUE_MINIMO, ESTOQUE_MAXIMO, ATIVO, DATA_CADASTRO) ' +
      'VALUES (:EMP, 1, 1, :COD, :BAR, :DESC, :CUSTO, :VENDA, :MIN, :MAX, ' +
      '  :ATIVO, CURRENT_TIMESTAMP) RETURNING ID';
    LQuery.ParamByName('EMP').AsLargeInt := AEmpresaId;
    LQuery.ParamByName('COD').AsString := ACodigo;
    LQuery.ParamByName('BAR').AsString := ACodigoBarras;
    LQuery.ParamByName('DESC').AsString := ADescricao;
    LQuery.ParamByName('CUSTO').AsFloat := ACusto;
    LQuery.ParamByName('VENDA').AsFloat := AVenda;
    LQuery.ParamByName('MIN').AsFloat := AMinimo;
    LQuery.ParamByName('MAX').AsFloat := AMaximo;
    LQuery.ParamByName('ATIVO').AsString := AAtivo;
    LQuery.Open;
    Result := LQuery.FieldByName('ID').AsLargeInt;
    LQuery.Close;
    Confirmar;
  end;

  procedure CriarEstoque(AProdutoId: Int64; AEmpresaId: Int64; AQtd,
    ACustoMedio: Double);
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'INSERT INTO ESTOQUE (EMPRESA_ID, PRODUTO_ID, QUANTIDADE, CUSTO_MEDIO) ' +
      'VALUES (:EMP, :PROD, :QTD, :CUSTO)';
    LQuery.ParamByName('EMP').AsLargeInt := AEmpresaId;
    LQuery.ParamByName('PROD').AsLargeInt := AProdutoId;
    LQuery.ParamByName('QTD').AsFloat := AQtd;
    LQuery.ParamByName('CUSTO').AsFloat := ACustoMedio;
    LQuery.ExecSQL;
    Confirmar;
  end;

  function CriarPedido(AClienteId, AEmpresaId: Int64; const ANumero: string;
    AData: TDateTime; const AStatus: string; ASubtotal, ADesconto,
    AAcrescimo, ATotal: Double): Int64;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'INSERT INTO PEDIDO_VENDA (EMPRESA_ID, CLIENTE_ID, NUMERO, ' +
      '  DATA_EMISSAO, STATUS, SUBTOTAL, DESCONTO, ACRESCIMO, TOTAL) ' +
      'VALUES (:EMP, :CLI, :NUM, :DATA, :STATUS, :SUB, :DESC, :ACR, :TOT) ' +
      'RETURNING ID';
    LQuery.ParamByName('EMP').AsLargeInt := AEmpresaId;
    LQuery.ParamByName('CLI').AsLargeInt := AClienteId;
    LQuery.ParamByName('NUM').AsString := ANumero;
    LQuery.ParamByName('DATA').AsDate := AData;
    LQuery.ParamByName('STATUS').AsString := AStatus;
    LQuery.ParamByName('SUB').AsFloat := ASubtotal;
    LQuery.ParamByName('DESC').AsFloat := ADesconto;
    LQuery.ParamByName('ACR').AsFloat := AAcrescimo;
    LQuery.ParamByName('TOT').AsFloat := ATotal;
    LQuery.Open;
    Result := LQuery.FieldByName('ID').AsLargeInt;
    LQuery.Close;
    Confirmar;
  end;

  procedure CriarItem(APedidoId, AProdutoId: Int64; AQtd, AUnitario,
    ATotal: Double);
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'INSERT INTO ITEM_PEDIDO (PEDIDO_VENDA_ID, PRODUTO_ID, QUANTIDADE, ' +
      '  PRECO_UNITARIO, VALOR_TOTAL, DESCONTO) ' +
      'VALUES (:PED, :PROD, :QTD, :UNIT, :TOT, 0)';
    LQuery.ParamByName('PED').AsLargeInt := APedidoId;
    LQuery.ParamByName('PROD').AsLargeInt := AProdutoId;
    LQuery.ParamByName('QTD').AsFloat := AQtd;
    LQuery.ParamByName('UNIT').AsFloat := AUnitario;
    LQuery.ParamByName('TOT').AsFloat := ATotal;
    LQuery.ExecSQL;
    Confirmar;
  end;

  function CriarContaReceber(AClienteId, AEmpresaId: Int64;
    const ADescricao: string; AValor, AJuros, AMulta, APago: Double;
    AVencimento: TDateTime; const AStatus: string): Int64;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'INSERT INTO CONTA_RECEBER (EMPRESA_ID, FINANCEIRO_ID, CLIENTE_ID, ' +
      '  DESCRICAO, VALOR, DATA_VENCIMENTO, VALOR_PAGO, STATUS, PARCELA, ' +
      '  VALOR_JUROS, VALOR_MULTA) ' +
      'VALUES (:EMP, :FIN, :CLI, :DESC, :VALOR, :VENC, :PAGO, :STATUS, 1, ' +
      '  :JUROS, :MULTA) RETURNING ID';
    LQuery.ParamByName('EMP').AsLargeInt := AEmpresaId;
    LQuery.ParamByName('FIN').AsLargeInt := LFinReceberId;
    LQuery.ParamByName('CLI').AsLargeInt := AClienteId;
    LQuery.ParamByName('DESC').AsString := ADescricao;
    LQuery.ParamByName('VALOR').AsFloat := AValor;
    LQuery.ParamByName('VENC').AsDate := AVencimento;
    LQuery.ParamByName('PAGO').AsFloat := APago;
    LQuery.ParamByName('STATUS').AsString := AStatus;
    LQuery.ParamByName('JUROS').AsFloat := AJuros;
    LQuery.ParamByName('MULTA').AsFloat := AMulta;
    LQuery.Open;
    Result := LQuery.FieldByName('ID').AsLargeInt;
    LQuery.Close;
    Confirmar;
  end;

  function CriarContaPagar(AFornecedorId, AEmpresaId: Int64;
    const ADescricao: string; AValor, AJuros, AMulta, APago: Double;
    AVencimento: TDateTime; const AStatus: string): Int64;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'INSERT INTO CONTA_PAGAR (EMPRESA_ID, FINANCEIRO_ID, FORNECEDOR_ID, ' +
      '  DESCRICAO, VALOR, DATA_VENCIMENTO, VALOR_PAGO, STATUS, PARCELA, ' +
      '  VALOR_JUROS, VALOR_MULTA) ' +
      'VALUES (:EMP, :FIN, :FORN, :DESC, :VALOR, :VENC, :PAGO, :STATUS, 1, ' +
      '  :JUROS, :MULTA) RETURNING ID';
    LQuery.ParamByName('EMP').AsLargeInt := AEmpresaId;
    LQuery.ParamByName('FIN').AsLargeInt := LFinPagarId;
    LQuery.ParamByName('FORN').AsLargeInt := AFornecedorId;
    LQuery.ParamByName('DESC').AsString := ADescricao;
    LQuery.ParamByName('VALOR').AsFloat := AValor;
    LQuery.ParamByName('VENC').AsDate := AVencimento;
    LQuery.ParamByName('PAGO').AsFloat := APago;
    LQuery.ParamByName('STATUS').AsString := AStatus;
    LQuery.ParamByName('JUROS').AsFloat := AJuros;
    LQuery.ParamByName('MULTA').AsFloat := AMulta;
    LQuery.Open;
    Result := LQuery.FieldByName('ID').AsLargeInt;
    LQuery.Close;
    Confirmar;
  end;

  function LerArquivo(const ACaminho: string): string;
  var
    LStream: TFileStream;
  begin
    Result := '';
    LStream := TFileStream.Create(ACaminho, fmOpenRead or fmShareDenyNone);
    try
      SetLength(Result, LStream.Size);
      if LStream.Size > 0 then
        LStream.ReadBuffer(Result[1], LStream.Size);
    finally
      LStream.Free;
    end;
  end;

  procedure ApagarPasta(const APasta: string);
  var
    LBusca: TSearchRec;
    LCaminho: string;
  begin
    if not DirectoryExists(APasta) then
      Exit;
    if FindFirst(APasta + PathDelim + '*.*', faAnyFile, LBusca) = 0 then
    begin
      repeat
        if (LBusca.Name <> '.') and (LBusca.Name <> '..') then
        begin
          LCaminho := APasta + PathDelim + LBusca.Name;
          if (LBusca.Attr and faDirectory) <> 0 then
            ApagarPasta(LCaminho)
          else
            DeleteFile(LCaminho);
        end;
      until FindNext(LBusca) <> 0;
      FindClose(LBusca);
    end;
    RemoveDir(APasta);
  end;

  procedure TestPedidosVenda;
  begin
    try
      LService.CarregarRelatorio(LResultado, rtPedidosVenda,
        FiltroPadrao('', LSufixo));
      AssertTrue(ContarLinhas(LResultado) = 4,
        'pedidos: devem aparecer 4 pedidos da empresa no período');

      AssertTrue(IrParaExato(LResultado, 'NUMERO', 'PV' + LSufixo + '1'),
        'pedidos: deve listar o pedido 1 pelo número');
      AssertTrue(Trunc(LResultado.FieldByName('DATA_EMISSAO').AsDateTime) =
        Trunc(LDataA), 'pedidos: data de emissão do pedido 1');
      AssertTrue(Pos('Cliente "Açaí"; ' + LSufixo,
        TextoEm(LResultado, 'CLIENTE')) > 0,
        'pedidos: deve mostrar o nome do cliente');
      AssertEquals(DescricaoDoStatusEnum(psFaturado),
        TextoEm(LResultado, 'STATUS'), 'pedidos: status F traduzido');
      AssertTrue(QuaseIgual(30, FloatEm(LResultado, 'SUBTOTAL')),
        'pedidos: subtotal do pedido 1');
      AssertTrue(QuaseIgual(1, FloatEm(LResultado, 'DESCONTO')),
        'pedidos: desconto do pedido 1');
      AssertTrue(QuaseIgual(2, FloatEm(LResultado, 'ACRESCIMO')),
        'pedidos: acréscimo do pedido 1');
      AssertTrue(QuaseIgual(31, FloatEm(LResultado, 'TOTAL')),
        'pedidos: total do pedido 1');

      LService.CarregarRelatorio(LResultado, rtPedidosVenda,
        FiltroPadrao('F', LSufixo));
      AssertTrue(ContarLinhas(LResultado) = 2,
        'pedidos: status F deve trazer o pedido 1 e o antigo');

      LService.CarregarRelatorio(LResultado, rtPedidosVenda,
        FiltroPadrao('C', LSufixo));
      AssertTrue(ContarLinhas(LResultado) = 1,
        'pedidos: status C deve trazer apenas o cancelado');
      AssertEquals(DescricaoDoStatusEnum(psCancelado),
        TextoEm(LResultado, 'STATUS'), 'pedidos: status C traduzido');

      LService.CarregarRelatorio(LResultado, rtPedidosVenda,
        NovoFiltro(LDataA, LDataA, '', LSufixo));
      AssertTrue(ContarLinhas(LResultado) = 1,
        'pedidos: período de um dia deve trazer só o pedido 1');
      AssertEquals('PV' + LSufixo + '1', TextoEm(LResultado, 'NUMERO'),
        'pedidos: filtro de período inclusivo');

      LService.CarregarRelatorio(LResultado, rtPedidosVenda,
        FiltroPadrao('', 'PV' + LSufixo + '1'));
      AssertTrue((ContarLinhas(LResultado) = 1) and
        (TextoEm(LResultado, 'NUMERO') = 'PV' + LSufixo + '1'),
        'pedidos: pesquisa por número deve localizar o pedido');

      LService.CarregarRelatorio(LResultado, rtPedidosVenda,
        NovoFiltro(LDataA, LDataB, '', 'Cliente "Açaí"; ' + LSufixo));
      AssertTrue(ContarLinhas(LResultado) = 3,
        'pedidos: pesquisa pelo nome do cliente no período');

      LSessao.Logar(1, 999999, 1, 'Usuario Teste', 'testuser', True);
      try
        LService.CarregarRelatorio(LResultado, rtPedidosVenda,
          FiltroPadrao('', LSufixo));
        AssertTrue(ContarLinhas(LResultado) = 1,
          'pedidos: outra empresa deve ver só o próprio pedido');
        AssertTrue(QuaseIgual(105, FloatEm(LResultado, 'TOTAL')),
          'pedidos: total do pedido da outra empresa');
      finally
        LSessao.Logar(1, 1, 1, 'Usuario Teste', 'testuser', True);
      end;

      ASuite.AddResult('TestRelatorioPedidosVenda', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestRelatorioPedidosVenda', False, E.Message);
    end;
  end;

  procedure TestPeriodoInvalido;
  var
    LDeu: Boolean;
  begin
    try
      LDeu := False;
      try
        LService.CarregarRelatorio(LResultado, rtPedidosVenda,
          NovoFiltro(LDataB, LDataA, '', ''));
      except
        on E: Exception do
          LDeu := True;
      end;
      AssertTrue(LDeu, 'período com fim anterior ao início deve ser recusado');

      LDeu := False;
      try
        LService.CarregarRelatorio(LResultado, rtContasReceber,
          NovoFiltro(LDataFim + 1, LDataFim, '', ''));
      except
        on E: Exception do
          LDeu := True;
      end;
      AssertTrue(LDeu, 'período inválido também deve ser recusado em contas');

      ASuite.AddResult('TestRelatorioPeriodoInvalido', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestRelatorioPeriodoInvalido', False, E.Message);
    end;
  end;

  procedure TestVendasPorProduto;
  begin
    try
      LService.CarregarRelatorio(LResultado, rtVendasPorProduto,
        FiltroPadrao('', LSufixo));
      AssertTrue(ContarLinhas(LResultado) = 1,
        'vendas por produto: deve agregar em uma linha por produto');
      AssertEquals('P' + LSufixo + 'A', TextoEm(LResultado, 'CODIGO'),
        'vendas por produto: código do produto');
      AssertTrue(Pos('Produto Açaí', TextoEm(LResultado, 'PRODUTO')) > 0,
        'vendas por produto: descrição do produto');
      AssertTrue(QuaseIgual(5, FloatEm(LResultado, 'QUANTIDADE')),
        'vendas por produto: soma das quantidades (2 + 3), sem cancelado');
      AssertTrue(QuaseIgual(75, FloatEm(LResultado, 'TOTAL_VENDIDO')),
        'vendas por produto: soma dos totais (30 + 45)');
      AssertEquals('2', TextoEm(LResultado, 'PEDIDOS'),
        'vendas por produto: deve contar 2 pedidos');

      LService.CarregarRelatorio(LResultado, rtVendasPorProduto,
        FiltroPadrao('P', LSufixo));
      AssertTrue((ContarLinhas(LResultado) = 1) and
        QuaseIgual(3, FloatEm(LResultado, 'QUANTIDADE')) and
        QuaseIgual(45, FloatEm(LResultado, 'TOTAL_VENDIDO')) and
        (TextoEm(LResultado, 'PEDIDOS') = '1'),
        'vendas por produto: filtro de status P');

      LService.CarregarRelatorio(LResultado, rtVendasPorProduto,
        FiltroPadrao('C', LSufixo));
      AssertTrue(ContarLinhas(LResultado) = 0,
        'vendas por produto: status cancelado não deve trazer linhas');

      LService.CarregarRelatorio(LResultado, rtVendasPorProduto,
        NovoFiltro(LDataA, LDataA, '', LSufixo));
      AssertTrue((ContarLinhas(LResultado) = 1) and
        QuaseIgual(2, FloatEm(LResultado, 'QUANTIDADE')) and
        QuaseIgual(30, FloatEm(LResultado, 'TOTAL_VENDIDO')) and
        (TextoEm(LResultado, 'PEDIDOS') = '1'),
        'vendas por produto: filtro de período');

      LService.CarregarRelatorio(LResultado, rtVendasPorProduto,
        FiltroPadrao('', 'P' + LSufixo + 'A'));
      AssertTrue(ContarLinhas(LResultado) = 1,
        'vendas por produto: pesquisa por código do produto');

      LService.CarregarRelatorio(LResultado, rtVendasPorProduto,
        FiltroPadrao('', 'Produto Açaí'));
      AssertTrue(ContarLinhas(LResultado) = 1,
        'vendas por produto: pesquisa por descrição do produto');

      LSessao.Logar(1, 999999, 1, 'Usuario Teste', 'testuser', True);
      try
        LService.CarregarRelatorio(LResultado, rtVendasPorProduto,
          FiltroPadrao('', LSufixo));
        AssertTrue((ContarLinhas(LResultado) = 1) and
          (TextoEm(LResultado, 'CODIGO') = 'P' + LSufixo + 'C') and
          QuaseIgual(7, FloatEm(LResultado, 'QUANTIDADE')) and
          QuaseIgual(105, FloatEm(LResultado, 'TOTAL_VENDIDO')),
          'vendas por produto: outra empresa vê só o próprio pedido');
      finally
        LSessao.Logar(1, 1, 1, 'Usuario Teste', 'testuser', True);
      end;

      ASuite.AddResult('TestRelatorioVendasPorProduto', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestRelatorioVendasPorProduto', False, E.Message);
    end;
  end;

  procedure TestContasReceber;
  begin
    try
      LService.CarregarRelatorio(LResultado, rtContasReceber,
        FiltroPadrao('', LSufixo));
      AssertTrue(ContarLinhas(LResultado) = 2,
        'contas a receber: duas contas da empresa no período');

      AssertTrue(IrPara(LResultado, 'DESCRICAO', 'Receber "Açaí"'),
        'contas a receber: deve listar a conta aberta');
      AssertTrue(Trunc(LResultado.FieldByName('VENCIMENTO').AsDateTime) =
        Trunc(LDataA), 'contas a receber: data de vencimento');
      AssertTrue(Pos('Cliente "Açaí"; ' + LSufixo,
        TextoEm(LResultado, 'CLIENTE')) > 0,
        'contas a receber: nome do cliente');
      AssertTrue(QuaseIgual(100, FloatEm(LResultado, 'VALOR')),
        'contas a receber: valor original');
      AssertTrue(QuaseIgual(5, FloatEm(LResultado, 'JUROS')),
        'contas a receber: juros');
      AssertTrue(QuaseIgual(2, FloatEm(LResultado, 'MULTA')),
        'contas a receber: multa');
      AssertTrue(QuaseIgual(107, FloatEm(LResultado, 'SALDO')),
        'contas a receber: saldo = valor + juros + multa - pago');
      AssertEquals('Aberta', TextoEm(LResultado, 'STATUS'),
        'contas a receber: status A traduzido');

      LService.CarregarRelatorio(LResultado, rtContasReceber,
        FiltroPadrao('A', LSufixo));
      AssertTrue((ContarLinhas(LResultado) = 1) and
        QuaseIgual(107, FloatEm(LResultado, 'SALDO')),
        'contas a receber: filtro de status aberto');

      LService.CarregarRelatorio(LResultado, rtContasReceber,
        FiltroPadrao('P', LSufixo));
      AssertTrue(ContarLinhas(LResultado) = 1,
        'contas a receber: filtro de status pago');
      AssertEquals('Paga', TextoEm(LResultado, 'STATUS'),
        'contas a receber: status P traduzido');
      AssertTrue(QuaseIgual(0, FloatEm(LResultado, 'SALDO')),
        'contas a receber: conta paga tem saldo zero');

      LService.CarregarRelatorio(LResultado, rtContasReceber,
        NovoFiltro(LDataA, LDataA, '', LSufixo));
      AssertTrue(ContarLinhas(LResultado) = 1,
        'contas a receber: filtro de período inclusivo');

      LService.CarregarRelatorio(LResultado, rtContasReceber,
        FiltroPadrao('', 'Receber "Açaí"'));
      AssertTrue(ContarLinhas(LResultado) = 1,
        'contas a receber: pesquisa por descrição');

      LService.CarregarRelatorio(LResultado, rtContasReceber,
        FiltroPadrao('', 'Cliente "Açaí"; ' + LSufixo));
      AssertTrue(ContarLinhas(LResultado) = 2,
        'contas a receber: pesquisa pelo cliente');

      LSessao.Logar(1, 999999, 1, 'Usuario Teste', 'testuser', True);
      try
        LService.CarregarRelatorio(LResultado, rtContasReceber,
          FiltroPadrao('', LSufixo));
        AssertTrue((ContarLinhas(LResultado) = 1) and
          (Pos('Outra Empresa', TextoEm(LResultado, 'DESCRICAO')) > 0),
          'contas a receber: isolamento por empresa');
      finally
        LSessao.Logar(1, 1, 1, 'Usuario Teste', 'testuser', True);
      end;

      ASuite.AddResult('TestRelatorioContasReceber', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestRelatorioContasReceber', False, E.Message);
    end;
  end;

  procedure TestContasPagar;
  begin
    try
      LService.CarregarRelatorio(LResultado, rtContasPagar,
        FiltroPadrao('', LSufixo));
      AssertTrue(ContarLinhas(LResultado) = 2,
        'contas a pagar: duas contas da empresa no período');

      AssertTrue(IrPara(LResultado, 'DESCRICAO', 'Pagar "Açaí"'),
        'contas a pagar: deve listar a conta aberta');
      AssertTrue(Pos('Fornecedor Fantasia ' + LSufixo,
        TextoEm(LResultado, 'FORNECEDOR')) > 0,
        'contas a pagar: nome fantasia do fornecedor');
      AssertTrue(QuaseIgual(204, FloatEm(LResultado, 'SALDO')),
        'contas a pagar: saldo = 200 + 3 + 1');
      AssertEquals('Aberta', TextoEm(LResultado, 'STATUS'),
        'contas a pagar: status A traduzido');

      LService.CarregarRelatorio(LResultado, rtContasPagar,
        FiltroPadrao('A', LSufixo));
      AssertTrue((ContarLinhas(LResultado) = 1) and
        QuaseIgual(204, FloatEm(LResultado, 'SALDO')),
        'contas a pagar: filtro de status aberto');

      LService.CarregarRelatorio(LResultado, rtContasPagar,
        FiltroPadrao('P', LSufixo));
      AssertTrue(ContarLinhas(LResultado) = 1,
        'contas a pagar: filtro de status paga');
      AssertEquals('Paga', TextoEm(LResultado, 'STATUS'),
        'contas a pagar: status P traduzido');
      AssertTrue(QuaseIgual(0, FloatEm(LResultado, 'SALDO')),
        'contas a pagar: conta paga tem saldo zero');

      LService.CarregarRelatorio(LResultado, rtContasPagar,
        NovoFiltro(LDataB, LDataB, '', LSufixo));
      AssertTrue((ContarLinhas(LResultado) = 1) and
        (TextoEm(LResultado, 'STATUS') = 'Paga'),
        'contas a pagar: filtro de período pelo vencimento');

      LService.CarregarRelatorio(LResultado, rtContasPagar,
        FiltroPadrao('', 'Fornecedor Fantasia ' + LSufixo));
      AssertTrue(ContarLinhas(LResultado) = 2,
        'contas a pagar: pesquisa pelo fornecedor');

      LSessao.Logar(1, 999999, 1, 'Usuario Teste', 'testuser', True);
      try
        LService.CarregarRelatorio(LResultado, rtContasPagar,
          FiltroPadrao('', LSufixo));
        AssertTrue((ContarLinhas(LResultado) = 1) and
          (Pos('Outra Empresa', TextoEm(LResultado, 'DESCRICAO')) > 0),
          'contas a pagar: isolamento por empresa');
      finally
        LSessao.Logar(1, 1, 1, 'Usuario Teste', 'testuser', True);
      end;

      ASuite.AddResult('TestRelatorioContasPagar', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestRelatorioContasPagar', False, E.Message);
    end;
  end;

  procedure TestEstoqueAtual;
  begin
    try
      LService.CarregarRelatorio(LResultado, rtEstoqueAtual,
        NovoFiltro(0, 0, '', LSufixo));
      AssertTrue(ContarLinhas(LResultado) = 2,
        'estoque atual: dois produtos da empresa com a pesquisa');

      AssertTrue(IrPara(LResultado, 'CODIGO', 'P' + LSufixo + 'A'),
        'estoque atual: deve listar o produto A');
      AssertTrue(QuaseIgual(5, FloatEm(LResultado, 'QUANTIDADE')),
        'estoque atual: soma o estoque da empresa (2 + 3), sem a outra');
      AssertTrue(QuaseIgual(6, FloatEm(LResultado, 'MINIMO')),
        'estoque atual: estoque mínimo');
      AssertTrue(QuaseIgual(12, FloatEm(LResultado, 'CUSTO_MEDIO')),
        'estoque atual: custo médio das linhas');
      AssertTrue(QuaseIgual(60, FloatEm(LResultado, 'VALOR_ESTOQUE')),
        'estoque atual: valor em estoque = quantidade * custo médio');
      AssertEquals('Abaixo do mínimo', TextoEm(LResultado, 'SITUACAO'),
        'estoque atual: situação abaixo do mínimo');

      AssertTrue(IrPara(LResultado, 'CODIGO', 'P' + LSufixo + 'B'),
        'estoque atual: deve listar o produto B');
      AssertTrue(QuaseIgual(0, FloatEm(LResultado, 'QUANTIDADE')),
        'estoque atual: produto sem linha de estoque fica zerado');
      AssertTrue(QuaseIgual(0, FloatEm(LResultado, 'VALOR_ESTOQUE')),
        'estoque atual: valor zero sem estoque');
      AssertEquals('Zerado', TextoEm(LResultado, 'SITUACAO'),
        'estoque atual: situação zerado');

      LService.CarregarRelatorio(LResultado, rtEstoqueAtual,
        NovoFiltro(0, 0, '', '789' + Copy(LSufixo, 1, 16) + '1'));
      AssertTrue(ContarLinhas(LResultado) = 0,
        'estoque atual: pesquisa não considera código de barras');

      LService.CarregarRelatorio(LResultado, rtEstoqueAtual,
        NovoFiltro(0, 0, '', 'P' + LSufixo + 'A'));
      AssertTrue(ContarLinhas(LResultado) = 1,
        'estoque atual: pesquisa por código do produto');

      LSessao.Logar(1, 999999, 1, 'Usuario Teste', 'testuser', True);
      try
        LService.CarregarRelatorio(LResultado, rtEstoqueAtual,
          NovoFiltro(0, 0, '', LSufixo));
        AssertTrue((ContarLinhas(LResultado) = 1) and
          (TextoEm(LResultado, 'CODIGO') = 'P' + LSufixo + 'C') and
          QuaseIgual(4, FloatEm(LResultado, 'QUANTIDADE')),
          'estoque atual: isolamento e soma por empresa');
      finally
        LSessao.Logar(1, 1, 1, 'Usuario Teste', 'testuser', True);
      end;

      ASuite.AddResult('TestRelatorioEstoqueAtual', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestRelatorioEstoqueAtual', False, E.Message);
    end;
  end;

  procedure TestProdutos;
  begin
    try
      LService.CarregarRelatorio(LResultado, rtProdutos,
        NovoFiltro(0, 0, '', LSufixo));
      AssertTrue(ContarLinhas(LResultado) = 2,
        'produtos: dois produtos da empresa com a pesquisa');

      AssertTrue(IrPara(LResultado, 'CODIGO', 'P' + LSufixo + 'A'),
        'produtos: deve listar o produto A');
      AssertTrue(Pos('Produto Açaí; "X" & Cia ' + LSufixo,
        TextoEm(LResultado, 'PRODUTO')) > 0,
        'produtos: descrição do produto A');
      AssertEquals('UN', TextoEm(LResultado, 'UNIDADE'),
        'produtos: unidade do produto');
      AssertTrue(QuaseIgual(10, FloatEm(LResultado, 'PRECO_CUSTO')),
        'produtos: preço de custo');
      AssertTrue(QuaseIgual(20, FloatEm(LResultado, 'PRECO_VENDA')),
        'produtos: preço de venda');
      AssertTrue(QuaseIgual(6, FloatEm(LResultado, 'ESTOQUE_MIN')),
        'produtos: estoque mínimo');
      AssertEquals('Ativo', TextoEm(LResultado, 'SITUACAO'),
        'produtos: situação ativo');

      AssertTrue(IrPara(LResultado, 'CODIGO', 'P' + LSufixo + 'B'),
        'produtos: deve listar o produto B');
      AssertEquals('Inativo', TextoEm(LResultado, 'SITUACAO'),
        'produtos: situação inativo');

      LService.CarregarRelatorio(LResultado, rtProdutos,
        NovoFiltro(0, 0, 'A', LSufixo));
      AssertTrue((ContarLinhas(LResultado) = 1) and
        (TextoEm(LResultado, 'CODIGO') = 'P' + LSufixo + 'A'),
        'produtos: filtro de ativos');

      LService.CarregarRelatorio(LResultado, rtProdutos,
        NovoFiltro(0, 0, 'I', LSufixo));
      AssertTrue((ContarLinhas(LResultado) = 1) and
        (TextoEm(LResultado, 'CODIGO') = 'P' + LSufixo + 'B'),
        'produtos: filtro de inativos');

      LService.CarregarRelatorio(LResultado, rtProdutos,
        NovoFiltro(0, 0, '', '789' + Copy(LSufixo, 1, 16) + '1'));
      AssertTrue((ContarLinhas(LResultado) = 1) and
        (TextoEm(LResultado, 'CODIGO') = 'P' + LSufixo + 'A'),
        'produtos: pesquisa por código de barras');

      LService.CarregarRelatorio(LResultado, rtProdutos,
        NovoFiltro(0, 0, '', 'Produto Açaí'));
      AssertTrue(ContarLinhas(LResultado) = 1,
        'produtos: pesquisa por descrição');

      LSessao.Logar(1, 999999, 1, 'Usuario Teste', 'testuser', True);
      try
        LService.CarregarRelatorio(LResultado, rtProdutos,
          NovoFiltro(0, 0, '', LSufixo));
        AssertTrue((ContarLinhas(LResultado) = 1) and
          (TextoEm(LResultado, 'CODIGO') = 'P' + LSufixo + 'C'),
          'produtos: isolamento por empresa');
      finally
        LSessao.Logar(1, 1, 1, 'Usuario Teste', 'testuser', True);
      end;

      ASuite.AddResult('TestRelatorioProdutos', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestRelatorioProdutos', False, E.Message);
    end;
  end;

  procedure TestClientes;
  begin
    try
      LService.CarregarRelatorio(LResultado, rtClientes,
        NovoFiltro(0, 0, '', LSufixo));
      AssertTrue(ContarLinhas(LResultado) = 2,
        'clientes: somente pessoas TIPO C da empresa (sem fornecedor)');

      AssertTrue(IrPara(LResultado, 'NOME', 'Cliente "Açaí"; ' + LSufixo),
        'clientes: deve listar o cliente ativo');
      AssertEquals('Física', TextoEm(LResultado, 'TIPO_PESSOA'),
        'clientes: tipo pessoa física');
      AssertEquals(NumeroDoc('1'), TextoEm(LResultado, 'CPF_CNPJ'),
        'clientes: documento do cliente');
      AssertEquals('(11) 99999-0001', TextoEm(LResultado, 'TELEFONE'),
        'clientes: telefone do cliente');
      AssertEquals('São Paulo', TextoEm(LResultado, 'CIDADE'),
        'clientes: cidade do cliente');
      AssertEquals('SP', TextoEm(LResultado, 'UF'),
        'clientes: UF do cliente');
      AssertEquals('Ativo', TextoEm(LResultado, 'SITUACAO'),
        'clientes: situação ativo');

      AssertTrue(IrPara(LResultado, 'NOME', 'Cliente Inativo ' + LSufixo),
        'clientes: deve listar o cliente inativo');
      AssertEquals('Jurídica', TextoEm(LResultado, 'TIPO_PESSOA'),
        'clientes: tipo pessoa jurídica');
      AssertEquals('Inativo', TextoEm(LResultado, 'SITUACAO'),
        'clientes: situação inativo');

      LService.CarregarRelatorio(LResultado, rtClientes,
        NovoFiltro(0, 0, 'A', LSufixo));
      AssertTrue((ContarLinhas(LResultado) = 1) and
        (TextoEm(LResultado, 'NOME') = 'Cliente "Açaí"; ' + LSufixo),
        'clientes: filtro de ativos');

      LService.CarregarRelatorio(LResultado, rtClientes,
        NovoFiltro(0, 0, 'I', LSufixo));
      AssertTrue((ContarLinhas(LResultado) = 1) and
        (TextoEm(LResultado, 'NOME') = 'Cliente Inativo ' + LSufixo),
        'clientes: filtro de inativos');

      LService.CarregarRelatorio(LResultado, rtClientes,
        NovoFiltro(0, 0, '', NumeroDoc('2')));
      AssertTrue((ContarLinhas(LResultado) = 1) and
        (TextoEm(LResultado, 'NOME') = 'Cliente Inativo ' + LSufixo),
        'clientes: pesquisa por CPF/CNPJ');

      LService.CarregarRelatorio(LResultado, rtClientes,
        NovoFiltro(0, 0, '', 'Rio de Janeiro ' + LSufixo));
      AssertTrue((ContarLinhas(LResultado) = 1) and
        (TextoEm(LResultado, 'NOME') = 'Cliente Inativo ' + LSufixo),
        'clientes: pesquisa por cidade');

      LSessao.Logar(1, 999999, 1, 'Usuario Teste', 'testuser', True);
      try
        LService.CarregarRelatorio(LResultado, rtClientes,
          NovoFiltro(0, 0, '', LSufixo));
        AssertTrue((ContarLinhas(LResultado) = 1) and
          (TextoEm(LResultado, 'NOME') = 'Cliente Outra Empresa ' + LSufixo),
          'clientes: isolamento por empresa');
      finally
        LSessao.Logar(1, 1, 1, 'Usuario Teste', 'testuser', True);
      end;

      ASuite.AddResult('TestRelatorioClientes', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestRelatorioClientes', False, E.Message);
    end;
  end;

  procedure TestExportacaoCSV;
  var
    LArquivo, LConteudo: string;
    LLinhas: Integer;
  begin
    try
      LService.CarregarRelatorio(LResultado, rtContasReceber,
        FiltroPadrao('', LSufixo));
      LArquivo := IncludeTrailingPathDelimiter(GetTempDir) +
        'erp_relatorio_' + LSufixo + '.csv';
      DeleteFile(LArquivo);
      LLinhas := LService.ExportarCSV(LResultado, LArquivo);
      AssertTrue(LLinhas = 2, 'CSV: deve exportar as duas linhas');
      AssertTrue(FileExists(LArquivo), 'CSV: arquivo deve existir');

      LConteudo := LerArquivo(LArquivo);
      AssertTrue((Length(LConteudo) >= 3) and
        (Ord(LConteudo[1]) = $EF) and (Ord(LConteudo[2]) = $BB) and
        (Ord(LConteudo[3]) = $BF),
        'CSV: deve começar com BOM UTF-8');
      AssertTrue(Pos('Vencimento;Cliente;Descrição;Valor;Juros;Multa;' +
        'Pago;Saldo;Situação' + #13#10, LConteudo) > 0,
        'CSV: cabeçalho acentuado com separador ; e CRLF');
      AssertTrue(Pos('"Receber ""Açaí"" & Cia; ' + LSufixo + '"',
        LConteudo) > 0,
        'CSV: aspas e ponto e vírgula devem ser escapados');
      AssertTrue(Pos(FormatDateTime('dd/mm/yyyy', LDataA), LConteudo) > 0,
        'CSV: data no formato dd/mm/aaaa');
      AssertTrue(Pos('107,00', LConteudo) > 0,
        'CSV: número com vírgula decimal');
      AssertTrue(Pos('Aberta' + #13#10, LConteudo) > 0,
        'CSV: status e fim de linha CRLF');
      AssertTrue(Pos('Receber Pago ' + LSufixo, LConteudo) > 0,
        'CSV: segunda linha presente');

      AssertTrue(LResultado.Active and LResultado.EOF = False,
        'CSV: deve reposicionar a consulta no início após exportar');
      DeleteFile(LArquivo);

      begin
        LLinhas := 0;
        try
          LService.ExportarCSV(LResultado, '');
        except
          LLinhas := 1;
        end;
        AssertTrue(LLinhas = 1, 'CSV: destino vazio deve ser recusado');
      end;

      ASuite.AddResult('TestRelatorioExportacaoCSV', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestRelatorioExportacaoCSV', False, E.Message);
    end;
  end;

  procedure TestExportacaoXLSX;
  var
    LArquivo, LPasta, LSheet, LWorkbook, LContentTypes, LStyles: string;
    LUnzip: TUnZipper;
    LLinhas, I: Integer;
    LAchouSheet, LAchouEntrada: Boolean;
    LArquivoTemp: string;
  begin
    try
      LService.CarregarRelatorio(LResultado, rtContasReceber,
        FiltroPadrao('', LSufixo));
      LArquivo := IncludeTrailingPathDelimiter(GetTempDir) +
        'erp_relatorio_' + LSufixo + '.xlsx';
      LPasta := IncludeTrailingPathDelimiter(GetTempDir) +
        'erp_relatorio_xlsx_' + LSufixo;
      DeleteFile(LArquivo);
      ApagarPasta(LPasta);
      CreateDir(LPasta);

      LLinhas := LService.ExportarXLSX(LResultado, LArquivo);
      AssertTrue(LLinhas = 2, 'XLSX: deve exportar as duas linhas');
      AssertTrue(FileExists(LArquivo), 'XLSX: arquivo deve existir');

      LAchouSheet := False;
      LAchouEntrada := False;
      LUnzip := TUnZipper.Create;
      try
        LUnzip.FileName := LArquivo;
        LUnzip.OutputPath := LPasta;
        LUnzip.UnZipAllFiles;
        for I := 0 to LUnzip.Entries.Count - 1 do
          if LUnzip.Entries[I].ArchiveFileName = 'xl/worksheets/sheet1.xml' then
            LAchouEntrada := True;
      finally
        LUnzip.Free;
      end;
      AssertTrue(LAchouEntrada,
        'XLSX: pacote deve conter xl/worksheets/sheet1.xml');

      LSheet := IncludeTrailingPathDelimiter(LPasta) + 'xl' + PathDelim +
        'worksheets' + PathDelim + 'sheet1.xml';
      LWorkbook := IncludeTrailingPathDelimiter(LPasta) + 'xl' + PathDelim +
        'workbook.xml';
      LStyles := IncludeTrailingPathDelimiter(LPasta) + 'xl' + PathDelim +
        'styles.xml';
      LContentTypes := IncludeTrailingPathDelimiter(LPasta) +
        '[Content_Types].xml';
      AssertTrue(FileExists(LSheet) and FileExists(LWorkbook) and
        FileExists(LStyles) and FileExists(LContentTypes),
        'XLSX: arquivos OpenXML obrigatórios devem existir');

      LAchouSheet := Pos('<sheet name="Relatorio"',
        LerArquivo(LWorkbook)) > 0;
      AssertTrue(LAchouSheet, 'XLSX: workbook deve declarar a planilha');
      AssertTrue(Pos('Relatorio', LerArquivo(LStyles)) >= 0,
        'XLSX: styles.xml deve ser legível');

      LArquivoTemp := LerArquivo(LSheet);
      AssertTrue(Pos('<row r="1">', LArquivoTemp) > 0,
        'XLSX: linha de cabeçalho');
      AssertTrue(Pos('Descrição', LArquivoTemp) > 0,
        'XLSX: cabeçalho acentuado em UTF-8');
      AssertTrue(Pos('Situação', LArquivoTemp) > 0,
        'XLSX: rótulo de situação no cabeçalho');
      AssertTrue(Pos('Receber &quot;Açaí&quot; &amp; Cia; ' + LSufixo,
        LArquivoTemp) > 0,
        'XLSX: XML deve escapar aspas e &');
      AssertTrue(Pos('<v>107</v>', LArquivoTemp) > 0,
        'XLSX: saldo deve ser célula numérica nativa');
      AssertTrue(Pos('<v>100</v>', LArquivoTemp) > 0,
        'XLSX: valor deve ser célula numérica nativa');
      AssertTrue(Pos('<row r="3">', LArquivoTemp) > 0,
        'XLSX: segunda linha de dados');
      AssertTrue(Pos('state="frozen"', LArquivoTemp) > 0,
        'XLSX: painel do cabeçalho congelado');
      AssertTrue(Pos(FormatDateTime('dd/mm/yyyy', LDataA), LArquivoTemp) > 0,
        'XLSX: data no formato dd/mm/aaaa');
      AssertTrue(Pos('Aberta', LArquivoTemp) > 0,
        'XLSX: status traduzido');

      AssertTrue(LResultado.Active and LResultado.EOF = False,
        'XLSX: deve reposicionar a consulta no início após exportar');

      DeleteFile(LArquivo);
      ApagarPasta(LPasta);
      ASuite.AddResult('TestRelatorioExportacaoXLSX', True, '');
    except
      on E: Exception do
      begin
        try
          if LArquivo <> '' then
            DeleteFile(LArquivo);
          ApagarPasta(LPasta);
        except
        end;
        ASuite.AddResult('TestRelatorioExportacaoXLSX', False, E.Message);
      end;
    end;
  end;

  procedure TestUtilitarios;
  begin
    try
      AssertEquals('Pedidos de venda', NomeRelatorio(rtPedidosVenda),
        'nome do relatório de pedidos');
      AssertEquals('Vendas por produto', NomeRelatorio(rtVendasPorProduto),
        'nome do relatório de vendas por produto');
      AssertEquals('Contas a receber', NomeRelatorio(rtContasReceber),
        'nome do relatório de contas a receber');
      AssertEquals('Contas a pagar', NomeRelatorio(rtContasPagar),
        'nome do relatório de contas a pagar');
      AssertEquals('Estoque atual', NomeRelatorio(rtEstoqueAtual),
        'nome do relatório de estoque atual');
      AssertEquals('Produtos', NomeRelatorio(rtProdutos),
        'nome do relatório de produtos');
      AssertEquals('Clientes', NomeRelatorio(rtClientes),
        'nome do relatório de clientes');
      AssertEquals('pedidos_venda',
        CodigoRelatorioParaArquivo(rtPedidosVenda),
        'código de arquivo do relatório de pedidos');
      AssertEquals('vendas_por_produto',
        CodigoRelatorioParaArquivo(rtVendasPorProduto),
        'código de arquivo do relatório de vendas por produto');
      AssertTrue(RelatorioUsaPeriodo(rtPedidosVenda) and
        RelatorioUsaPeriodo(rtVendasPorProduto) and
        RelatorioUsaPeriodo(rtContasReceber) and
        RelatorioUsaPeriodo(rtContasPagar) and
        (not RelatorioUsaPeriodo(rtEstoqueAtual)) and
        (not RelatorioUsaPeriodo(rtProdutos)) and
        (not RelatorioUsaPeriodo(rtClientes)),
        'uso de período por relatório');
      AssertTrue(RelatorioUsaStatus(rtPedidosVenda) and
        RelatorioUsaStatus(rtVendasPorProduto) and
        RelatorioUsaStatus(rtContasReceber) and
        RelatorioUsaStatus(rtContasPagar) and
        (not RelatorioUsaStatus(rtEstoqueAtual)) and
        RelatorioUsaStatus(rtProdutos) and
        RelatorioUsaStatus(rtClientes),
        'uso de status por relatório');

      ASuite.AddResult('TestRelatorioUtilitarios', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestRelatorioUtilitarios', False, E.Message);
    end;
  end;

  procedure Limpar;
  const
    PESQUISA = 'NOME CONTAINING :P1 OR CPF_CNPJ CONTAINING :P1';
  begin
    try
      LQuery.Close;
      LQuery.SQL.Text :=
        'DELETE FROM ITEM_PEDIDO WHERE PEDIDO_VENDA_ID IN (' +
        '  SELECT ID FROM PEDIDO_VENDA WHERE CLIENTE_ID IN (' +
        '    SELECT ID FROM PESSOA WHERE ' + PESQUISA + ')' +
        '  OR NUMERO CONTAINING :P1)' +
        ' OR PRODUTO_ID IN (SELECT ID FROM PRODUTO ' +
        '    WHERE DESCRICAO CONTAINING :P1)';
      LQuery.ParamByName('P1').AsString := LSufixo;
      LQuery.ExecSQL;
      Confirmar;
    except
    end;
    try
      LQuery.Close;
      LQuery.SQL.Text :=
        'DELETE FROM PEDIDO_VENDA WHERE CLIENTE_ID IN (' +
        '  SELECT ID FROM PESSOA WHERE ' + PESQUISA + ') ' +
        'OR NUMERO CONTAINING :P1';
      LQuery.ParamByName('P1').AsString := LSufixo;
      LQuery.ExecSQL;
      Confirmar;
    except
    end;
    try
      LQuery.Close;
      LQuery.SQL.Text :=
        'DELETE FROM ESTOQUE WHERE PRODUTO_ID IN (' +
        '  SELECT ID FROM PRODUTO WHERE CODIGO CONTAINING :P1 OR ' +
        '  DESCRICAO CONTAINING :P1)';
      LQuery.ParamByName('P1').AsString := LSufixo;
      LQuery.ExecSQL;
      Confirmar;
    except
    end;
    try
      LQuery.Close;
      LQuery.SQL.Text :=
        'DELETE FROM CONTA_RECEBER WHERE DESCRICAO CONTAINING :P1 OR ' +
        'CLIENTE_ID IN (SELECT ID FROM PESSOA WHERE ' + PESQUISA + ')';
      LQuery.ParamByName('P1').AsString := LSufixo;
      LQuery.ExecSQL;
      Confirmar;
    except
    end;
    try
      LQuery.Close;
      LQuery.SQL.Text :=
        'DELETE FROM CONTA_PAGAR WHERE DESCRICAO CONTAINING :P1 OR ' +
        'FORNECEDOR_ID IN (SELECT ID FROM PESSOA WHERE ' + PESQUISA + ')';
      LQuery.ParamByName('P1').AsString := LSufixo;
      LQuery.ExecSQL;
      Confirmar;
    except
    end;
    try
      LQuery.Close;
      LQuery.SQL.Text :=
        'DELETE FROM PRODUTO WHERE CODIGO CONTAINING :P1 OR ' +
        'DESCRICAO CONTAINING :P1';
      LQuery.ParamByName('P1').AsString := LSufixo;
      LQuery.ExecSQL;
      Confirmar;
    except
    end;
    try
      LQuery.Close;
      LQuery.SQL.Text :=
        'DELETE FROM PESSOA WHERE ' + PESQUISA;
      LQuery.ParamByName('P1').AsString := LSufixo;
      LQuery.ExecSQL;
      Confirmar;
    except
    end;
    try
      LQuery.Close;
      LQuery.SQL.Text := 'DELETE FROM LOG_SISTEMA WHERE ID > :TOPO';
      LQuery.ParamByName('TOPO').AsLargeInt := LTopoLog;
      LQuery.ExecSQL;
      Confirmar;
    except
    end;
  end;

begin
  LConexao := TConexao.GetInstance;
  LSessao := TSessao.GetInstance;
  LSufixo := FormatDateTime('yyyymmddhhnnsszzz', Now);
  LTopoLog := 0;
  LQuery := TSQLQuery.Create(nil);
  LQuery.DataBase := LConexao.Connection;
  LQuery.Transaction := LConexao.Transaction;
  LResultado := TSQLQuery.Create(nil);
  LResultado.DataBase := LConexao.Connection;
  LResultado.Transaction := LConexao.Transaction;
  LService := TRelatorioService.Create;
  LPedido1Id := 0;
  LPedido2Id := 0;
  LPedido3Id := 0;
  LPedidoOutraId := 0;
  LPedidoAntigoId := 0;

  try
    LQuery.Close;
    LQuery.SQL.Text := 'SELECT COALESCE(MAX(ID), 0) FROM LOG_SISTEMA';
    LQuery.Open;
    LTopoLog := LQuery.Fields[0].AsLargeInt;
    LQuery.Close;

    LFinReceberId := LerFinId('R', 0);
    LFinPagarId := LerFinId('P', 0);

    LDataInicio := Trunc(Now) - 10;
    LDataFim := Trunc(Now);
    LDataA := Trunc(Now) - 5;
    LDataB := Trunc(Now) - 2;
    LDataAntiga := Trunc(Now) - 60;

    LClienteId := CriarPessoa('Cliente "Açaí"; ' + LSufixo, 'C', 'F', 'A',
      NumeroDoc('1'), 'São Paulo', 'SP', '(11) 99999-0001', '', 1);
    LClienteInativoId := CriarPessoa('Cliente Inativo ' + LSufixo, 'C', 'J',
      'I', NumeroDoc('2'), 'Rio de Janeiro ' + LSufixo, 'RJ',
      '(21) 88888-0002', '', 1);
    LClienteOutraId := CriarPessoa('Cliente Outra Empresa ' + LSufixo, 'C',
      'F', 'A', NumeroDoc('3'), 'Curitiba', 'PR', '', '', 999999);
    LFornecedorId := CriarPessoa('Fornecedor ' + LSufixo, 'F', 'J', 'A',
      NumeroDoc('4'), 'Campinas', 'SP', '', 'Fornecedor Fantasia ' + LSufixo,
      1);

    LProdutoAId := CriarProduto('P' + LSufixo + 'A',
      '789' + Copy(LSufixo, 1, 16) + '1',
      'Produto Açaí; "X" & Cia ' + LSufixo, 'A', 10, 20, 6, 100, 1);
    LProdutoBId := CriarProduto('P' + LSufixo + 'B',
      '789' + Copy(LSufixo, 1, 16) + '2',
      'Produto Inativo ' + LSufixo, 'I', 4, 8, 1, 50, 1);
    LProdutoCId := CriarProduto('P' + LSufixo + 'C',
      '789' + Copy(LSufixo, 1, 16) + '3',
      'Produto Outra Empresa ' + LSufixo, 'A', 2, 5, 0, 10, 999999);

    CriarEstoque(LProdutoAId, 1, 2, 10);
    CriarEstoque(LProdutoAId, 1, 3, 12);
    CriarEstoque(LProdutoAId, 999999, 50, 10);
    CriarEstoque(LProdutoCId, 999999, 4, 2);

    LPedido1Id := CriarPedido(LClienteId, 1, 'PV' + LSufixo + '1',
      LDataA, 'F', 30, 1, 2, 31);
    CriarItem(LPedido1Id, LProdutoAId, 2, 15, 30);

    LPedido2Id := CriarPedido(LClienteId, 1, 'PV' + LSufixo + '2',
      LDataB, 'P', 45, 0, 0, 45);
    CriarItem(LPedido2Id, LProdutoAId, 3, 15, 45);

    LPedido3Id := CriarPedido(LClienteId, 1, 'PV' + LSufixo + '3',
      LDataB, 'C', 150, 0, 0, 150);
    CriarItem(LPedido3Id, LProdutoAId, 10, 15, 150);

    LPedidoOutraId := CriarPedido(LClienteOutraId, 999999,
      'PV' + LSufixo + '4', LDataA, 'F', 105, 0, 0, 105);
    CriarItem(LPedidoOutraId, LProdutoCId, 7, 15, 105);

    LPedidoAntigoId := CriarPedido(LClienteId, 1, 'PV' + LSufixo + '5',
      LDataAntiga, 'F', 10, 0, 0, 10);

    CriarContaReceber(LClienteId, 1,
      'Receber "Açaí" & Cia; ' + LSufixo, 100, 5, 2, 0, LDataA, 'A');
    CriarContaReceber(LClienteId, 1, 'Receber Pago ' + LSufixo,
      50, 0, 0, 50, LDataB, 'P');
    CriarContaReceber(999999, 999999, 'Receber Outra Empresa ' + LSufixo,
      10, 0, 0, 0, LDataA, 'A');

    CriarContaPagar(LFornecedorId, 1,
      'Pagar "Açaí" & Cia; ' + LSufixo, 200, 3, 1, 0, LDataA, 'A');
    CriarContaPagar(LFornecedorId, 1, 'Pagar Paga ' + LSufixo,
      70, 0, 0, 70, LDataB, 'P');
    CriarContaPagar(999999, 999999, 'Pagar Outra Empresa ' + LSufixo,
      15, 0, 0, 0, LDataA, 'A');

    TestUtilitarios;
    TestPeriodoInvalido;
    TestPedidosVenda;
    TestVendasPorProduto;
    TestContasReceber;
    TestContasPagar;
    TestEstoqueAtual;
    TestProdutos;
    TestClientes;
    TestExportacaoCSV;
    TestExportacaoXLSX;
  finally
    LSessao.Logar(1, 1, 1, 'Usuario Teste', 'testuser', True);
    try
      Limpar;
    except
    end;
    LService.Free;
    LResultado.Free;
    LQuery.Free;
  end;
end;

end.

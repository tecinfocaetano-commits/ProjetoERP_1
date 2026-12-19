unit uPedidoVendaTest;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Testes do pedido de venda
  ------------------------------------------------------------
  Cobre TPedidoVendaService (extraído de uFrmPedidoVenda):

    - totais: item = quantidade * valor - desconto + acréscimo
      (nunca negativo) e pedido = subtotal - desconto + acréscimo
      (nunca negativo);
    - numeração: maior NUMERO numérico da empresa + 1, ignorando
      textos como "PV-TESTE-5" e pedidos de outra empresa;
    - gravação: cabeçalho (empresa, cliente, usuário, status 'P',
      subtotal, desconto, acréscimo, total, forma/condição,
      observações e entrega opcionais) e itens (PRECO_UNITARIO,
      VALOR_UNITARIO, DESCONTO, ACRESCIMO, CFOP padrão 5102) na
      MESMA transação, com auditoria INSERT incluindo o acréscimo;
    - grade: a quantidade do item passa a ser a soma das
      quantidades por tamanho e a grade efetiva é gravada em
      ITEM_PEDIDO_GRADE;
    - validações: cliente ativo tipo 'C' da empresa, pelo menos um
      item, produto da empresa, quantidade > 0, valores não
      negativos, CFOP até 5, observações até 255, número até 20 e
      status de 1 caractere;
    - F5 desktop: CarregarPedido (cabeçalho/itens/grade da empresa),
      AtualizarPedido (troca itens/grade preservando número, emissão
      e status; bloqueia status fora de P/A, mapa ativo e nota ativa;
      auditoria 'U'), AlterarStatus (máquina de estados de
      uPedidoStatus, bloqueio de cancelamento com mapa/nota ativos,
      auditoria 'STATUS') e ExcluirPedido (somente P/A/C e sem
      vínculos de mapa, nota, caixa, financeiro ou pagamento;
      auditoria 'D').

  Padrão da suíte: dados com sufixo de timestamp, limpeza explícita
  no finally e nenhum mock de banco.
  ============================================================ }

interface

uses
  Classes, SysUtils, SQLDB, uAssert, uConexao, uSessao,
  uGrade, uPedidoStatus, uPedidoVendaService;

type
  { TPedidoVendaTest }
  TPedidoVendaTest = class
  public
    class procedure RunAllTests(ASuite: TTestSuite);
  end;

implementation

{ TPedidoVendaTest }

class procedure TPedidoVendaTest.RunAllTests(ASuite: TTestSuite);
var
  LConexao: TConexao;
  LSessao: TSessao;
  LQuery: TSQLQuery;
  LPedido: TPedidoVendaService;
  LSufixo: string;
  LSeq: Integer;
  LTopoLog: Int64;
  LCliente: Int64;
  LCliente2: Int64;
  LClienteInativo: Int64;
  LClienteFornecedor: Int64;
  LClienteOutraEmpresa: Int64;
  LProdutoA: Int64;
  LProdutoB: Int64;
  LProdutoOutraEmpresa: Int64;

  function QuaseIgual(A, B: Double): Boolean;
  begin
    Result := Abs(A - B) < 0.001;
  end;

  function NovoNome(const APrefixo: string): string;
  begin
    Inc(LSeq);
    Result := APrefixo + ' ' + LSufixo + '-' + IntToStr(LSeq);
  end;

  function NovoNumeroF5(const APrefixo: string): string;
  begin
    Inc(LSeq);
    Result := APrefixo + Copy(LSufixo, 1, 14) + IntToStr(LSeq mod 1000);
  end;

  function NovoDocumento: string;
  begin
    Inc(LSeq);
    Result := Copy(LSufixo, 1, 14) + IntToStr(LSeq);
  end;

  function CriarPessoa(const ANome, ATipo, AAtivo: string;
    AEmpresaId: Int64): Int64;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'INSERT INTO PESSOA (EMPRESA_ID, TIPO, TIPO_PESSOA, NOME, CPF_CNPJ, ' +
      '  ATIVO, DATA_CADASTRO) ' +
      'VALUES (:EMP, :TIPO, ''F'', :NOME, :DOC, :ATIVO, CURRENT_TIMESTAMP) ' +
      'RETURNING ID';
    LQuery.ParamByName('EMP').AsLargeInt := AEmpresaId;
    LQuery.ParamByName('TIPO').AsString := ATipo;
    LQuery.ParamByName('NOME').AsString := ANome;
    LQuery.ParamByName('DOC').AsString := NovoDocumento;
    LQuery.ParamByName('ATIVO').AsString := AAtivo;
    LQuery.Open;
    Result := LQuery.FieldByName('ID').AsLargeInt;
    LQuery.Close;
    LConexao.Confirmar;
  end;

  function CriarProduto(const ADescricao: string; AEmpresaId: Int64): Int64;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'INSERT INTO PRODUTO (EMPRESA_ID, CATEGORIA_ID, UNIDADE_ID, CODIGO, ' +
      '  DESCRICAO, PRECO_CUSTO, PRECO_VENDA, CONTROLA_ESTOQUE, ATIVO) ' +
      'VALUES (:EMP, 1, 1, :COD, :DESC, 1, 2, ''S'', ''A'') RETURNING ID';
    LQuery.ParamByName('EMP').AsLargeInt := AEmpresaId;
    LQuery.ParamByName('COD').AsString := 'PED' + Copy(LSufixo, 1, 12) +
      IntToStr(LSeq);
    LQuery.ParamByName('DESC').AsString := ADescricao;
    LQuery.Open;
    Result := LQuery.FieldByName('ID').AsLargeInt;
    LQuery.Close;
    LConexao.Confirmar;
  end;

  function ItemSimples(AProdutoId: Int64; AQtd, AVlr, ADesc: Double;
    const ACfop: string): TItemPedidoEntrada;
  begin
    Result.ProdutoId := AProdutoId;
    Result.Quantidade := AQtd;
    Result.ValorUnitario := AVlr;
    Result.Desconto := ADesc;
    Result.Acrescimo := 0;
    Result.Cfop := ACfop;
    Result.Tamanhos := nil;
  end;

  function ItemComGrade(AProdutoId: Int64; AVlr, AQtd1, AQtd2: Double):
    TItemPedidoEntrada;
  begin
    Result := ItemSimples(AProdutoId, 0, AVlr, 0, '5102');
    SetLength(Result.Tamanhos, 2);
    Result.Tamanhos[0].Tamanho := 'P';
    Result.Tamanhos[0].Ordem := 0;
    Result.Tamanhos[0].Quantidade := AQtd1;
    Result.Tamanhos[0].Ativo := 'A';
    Result.Tamanhos[1].Tamanho := 'M';
    Result.Tamanhos[1].Ordem := 1;
    Result.Tamanhos[1].Quantidade := AQtd2;
    Result.Tamanhos[1].Ativo := 'A';
  end;

  function TextoPedido(const ACampo: string; AId: Int64): string;
  begin
    Result := '';
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT CAST(' + ACampo + ' AS VARCHAR(1000)) AS VALOR ' +
      'FROM PEDIDO_VENDA WHERE ID = :ID';
    LQuery.ParamByName('ID').AsLargeInt := AId;
    LQuery.Open;
    if not LQuery.IsEmpty then
      Result := Trim(LQuery.FieldByName('VALOR').AsString);
    LQuery.Close;
  end;

  function FloatPedido(const ACampo: string; AId: Int64): Double;
  begin
    Result := 0;
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT ' + ACampo + ' AS VALOR FROM PEDIDO_VENDA WHERE ID = :ID';
    LQuery.ParamByName('ID').AsLargeInt := AId;
    LQuery.Open;
    if not LQuery.IsEmpty then
      Result := LQuery.FieldByName('VALOR').AsFloat;
    LQuery.Close;
  end;

  function InteiroPedido(const ACampo: string; AId: Int64): Int64;
  begin
    Result := 0;
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT ' + ACampo + ' AS VALOR FROM PEDIDO_VENDA WHERE ID = :ID';
    LQuery.ParamByName('ID').AsLargeInt := AId;
    LQuery.Open;
    if not LQuery.IsEmpty then
      Result := LQuery.FieldByName('VALOR').AsLargeInt;
    LQuery.Close;
  end;

  function DataPedido(const ACampo: string; AId: Int64): TDateTime;
  begin
    Result := 0;
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT ' + ACampo + ' AS VALOR FROM PEDIDO_VENDA WHERE ID = :ID';
    LQuery.ParamByName('ID').AsLargeInt := AId;
    LQuery.Open;
    if not LQuery.IsEmpty then
      Result := LQuery.FieldByName('VALOR').AsDateTime;
    LQuery.Close;
  end;

  function NuloPedido(const ACampo: string; AId: Int64): Boolean;
  begin
    Result := False;
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT ' + ACampo + ' AS VALOR FROM PEDIDO_VENDA WHERE ID = :ID';
    LQuery.ParamByName('ID').AsLargeInt := AId;
    LQuery.Open;
    if not LQuery.IsEmpty then
      Result := LQuery.FieldByName('VALOR').IsNull;
    LQuery.Close;
  end;

  function PrimeiroItem(AId: Int64): Int64;
  begin
    Result := 0;
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT FIRST 1 ID FROM ITEM_PEDIDO WHERE PEDIDO_VENDA_ID = :PED ' +
      'ORDER BY ID';
    LQuery.ParamByName('PED').AsLargeInt := AId;
    LQuery.Open;
    if not LQuery.IsEmpty then
      Result := LQuery.FieldByName('ID').AsLargeInt;
    LQuery.Close;
  end;

  function TextoItem(const ACampo: string; AId: Int64): string;
  begin
    Result := '';
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT CAST(' + ACampo + ' AS VARCHAR(1000)) AS VALOR ' +
      'FROM ITEM_PEDIDO WHERE ID = :ID';
    LQuery.ParamByName('ID').AsLargeInt := AId;
    LQuery.Open;
    if not LQuery.IsEmpty then
      Result := Trim(LQuery.FieldByName('VALOR').AsString);
    LQuery.Close;
  end;

  function FloatItem(const ACampo: string; AId: Int64): Double;
  begin
    Result := 0;
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT ' + ACampo + ' AS VALOR FROM ITEM_PEDIDO WHERE ID = :ID';
    LQuery.ParamByName('ID').AsLargeInt := AId;
    LQuery.Open;
    if not LQuery.IsEmpty then
      Result := LQuery.FieldByName('VALOR').AsFloat;
    LQuery.Close;
  end;

  function ContarGrade(AItemId: Int64): Integer;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT COUNT(*) FROM ITEM_PEDIDO_GRADE WHERE ITEM_PEDIDO_ID = :ITEM';
    LQuery.ParamByName('ITEM').AsLargeInt := AItemId;
    LQuery.Open;
    Result := LQuery.Fields[0].AsInteger;
    LQuery.Close;
  end;

  function SomaGrade(AItemId: Int64): Double;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT CAST(COALESCE(SUM(QUANTIDADE), 0) AS NUMERIC(15,4)) AS VALOR ' +
      'FROM ITEM_PEDIDO_GRADE WHERE ITEM_PEDIDO_ID = :ITEM';
    LQuery.ParamByName('ITEM').AsLargeInt := AItemId;
    LQuery.Open;
    Result := LQuery.FieldByName('VALOR').AsFloat;
    LQuery.Close;
  end;

  function ContarLog(AId: Int64): Integer;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT COUNT(*) FROM LOG_SISTEMA WHERE TABELA = ''PEDIDO_VENDA'' ' +
      '  AND OPERACAO = ''INSERT'' AND REGISTRO_ID = :REG';
    LQuery.ParamByName('REG').AsLargeInt := AId;
    LQuery.Open;
    Result := LQuery.Fields[0].AsInteger;
    LQuery.Close;
  end;

  function DadosNovosLog(AId: Int64): string;
  begin
    Result := '';
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT DADOS_NOVOS FROM LOG_SISTEMA WHERE TABELA = ''PEDIDO_VENDA'' ' +
      '  AND OPERACAO = ''INSERT'' AND REGISTRO_ID = :REG';
    LQuery.ParamByName('REG').AsLargeInt := AId;
    LQuery.Open;
    if not LQuery.IsEmpty then
      Result := LQuery.FieldByName('DADOS_NOVOS').AsString;
    LQuery.Close;
  end;

  function ContarLogOperacao(AId: Int64; const AOperacao: string): Integer;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT COUNT(*) FROM LOG_SISTEMA WHERE TABELA = ''PEDIDO_VENDA'' ' +
      '  AND OPERACAO = :OP AND REGISTRO_ID = :REG';
    LQuery.ParamByName('OP').AsString := AOperacao;
    LQuery.ParamByName('REG').AsLargeInt := AId;
    LQuery.Open;
    Result := LQuery.Fields[0].AsInteger;
    LQuery.Close;
  end;

  function DadosLogOperacao(AId: Int64; const AOperacao,
    ACampo: string): string;
  begin
    Result := '';
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT ' + ACampo + ' AS VALOR FROM LOG_SISTEMA ' +
      'WHERE TABELA = ''PEDIDO_VENDA'' AND OPERACAO = :OP ' +
      '  AND REGISTRO_ID = :REG ORDER BY ID DESC';
    LQuery.ParamByName('OP').AsString := AOperacao;
    LQuery.ParamByName('REG').AsLargeInt := AId;
    LQuery.Open;
    if not LQuery.IsEmpty then
      Result := LQuery.FieldByName('VALOR').AsString;
    LQuery.Close;
  end;

  function ContarItensPedido(AId: Int64): Integer;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT COUNT(*) FROM ITEM_PEDIDO WHERE PEDIDO_VENDA_ID = :PED';
    LQuery.ParamByName('PED').AsLargeInt := AId;
    LQuery.Open;
    Result := LQuery.Fields[0].AsInteger;
    LQuery.Close;
  end;

  function ContarGradeDoPedido(AId: Int64): Integer;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT COUNT(*) FROM ITEM_PEDIDO_GRADE G ' +
      'JOIN ITEM_PEDIDO I ON I.ID = G.ITEM_PEDIDO_ID ' +
      'WHERE I.PEDIDO_VENDA_ID = :PED';
    LQuery.ParamByName('PED').AsLargeInt := AId;
    LQuery.Open;
    Result := LQuery.Fields[0].AsInteger;
    LQuery.Close;
  end;

  function PedidoExiste(AId: Int64): Boolean;
  begin
    LQuery.Close;
    LQuery.SQL.Text := 'SELECT COUNT(*) FROM PEDIDO_VENDA WHERE ID = :ID';
    LQuery.ParamByName('ID').AsLargeInt := AId;
    LQuery.Open;
    Result := LQuery.Fields[0].AsInteger > 0;
    LQuery.Close;
  end;

  function InserirPedidoStatus(AEmpresaId, AClienteId: Int64;
    const ANumero, AStatus: string): Int64;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'INSERT INTO PEDIDO_VENDA (EMPRESA_ID, CLIENTE_ID, USUARIO_ID, ' +
      '  NUMERO, STATUS, SUBTOTAL, DESCONTO, TOTAL) ' +
      'VALUES (:EMP, :CLI, :USR, :NUM, :STS, 0, 0, 0) RETURNING ID';
    LQuery.ParamByName('EMP').AsLargeInt := AEmpresaId;
    LQuery.ParamByName('CLI').AsLargeInt := AClienteId;
    LQuery.ParamByName('USR').AsLargeInt := LSessao.UsuarioId;
    LQuery.ParamByName('NUM').AsString := ANumero;
    LQuery.ParamByName('STS').AsString := AStatus;
    LQuery.Open;
    Result := LQuery.FieldByName('ID').AsLargeInt;
    LQuery.Close;
    LConexao.Confirmar;
  end;

  function InserirPedidoDireto(AEmpresaId, AClienteId: Int64;
    const ANumero: string): Int64;
  begin
    Result := InserirPedidoStatus(AEmpresaId, AClienteId, ANumero, 'P');
  end;

  procedure AlterarStatusPedidoDireto(AId: Int64; const AStatus: string);
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'UPDATE PEDIDO_VENDA SET STATUS = :STS WHERE ID = :ID';
    LQuery.ParamByName('STS').AsString := AStatus;
    LQuery.ParamByName('ID').AsLargeInt := AId;
    LQuery.ExecSQL;
    LConexao.Confirmar;
  end;

  function InserirMapaStatus(APedidoId: Int64;
    const AStatus: string): Int64;
  var
    LNumero: Integer;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT COALESCE(MAX(NUMERO), 0) + 1 AS PROX FROM MAPA_PRODUCAO ' +
      'WHERE EMPRESA_ID = :EMP';
    LQuery.ParamByName('EMP').AsLargeInt := LSessao.EmpresaId;
    LQuery.Open;
    LNumero := LQuery.FieldByName('PROX').AsInteger;
    LQuery.Close;

    LQuery.SQL.Text :=
      'INSERT INTO MAPA_PRODUCAO (EMPRESA_ID, NUMERO, PEDIDO_VENDA_ID, ' +
      '  STATUS, USUARIO_ID) VALUES (:EMP, :NUM, :PED, :STS, :USR) ' +
      'RETURNING ID';
    LQuery.ParamByName('EMP').AsLargeInt := LSessao.EmpresaId;
    LQuery.ParamByName('NUM').AsInteger := LNumero;
    LQuery.ParamByName('PED').AsLargeInt := APedidoId;
    LQuery.ParamByName('STS').AsString := AStatus;
    LQuery.ParamByName('USR').AsLargeInt := LSessao.UsuarioId;
    LQuery.Open;
    Result := LQuery.FieldByName('ID').AsLargeInt;
    LQuery.Close;
    LConexao.Confirmar;
  end;

  procedure AlterarMapaStatusDireto(AId: Int64; const AStatus: string);
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'UPDATE MAPA_PRODUCAO SET STATUS = :STS WHERE ID = :ID';
    LQuery.ParamByName('STS').AsString := AStatus;
    LQuery.ParamByName('ID').AsLargeInt := AId;
    LQuery.ExecSQL;
    LConexao.Confirmar;
  end;

  function InserirNotaStatus(APedidoId, AClienteId: Int64;
    const AStatus: string): Int64;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'INSERT INTO NOTA_SAIDA (EMPRESA_ID, CLIENTE_ID, PEDIDO_VENDA_ID, ' +
      '  NUMERO, SERIE, MODELO, NATUREZA_OPERACAO, CFOP, DATA_EMISSAO, ' +
      '  DATA_SAIDA, STATUS, OBSERVACOES, USUARIO_ID, DATA_CADASTRO) ' +
      'VALUES (:EMP, :CLI, :PED, :NUM, ''1'', ''55'', ''VENDA DE MERCADORIA'', ' +
      '  ''5102'', CURRENT_DATE, CURRENT_DATE, :STS, :OBS, :USR, ' +
      '  CURRENT_TIMESTAMP) RETURNING ID';
    LQuery.ParamByName('EMP').AsLargeInt := LSessao.EmpresaId;
    LQuery.ParamByName('CLI').AsLargeInt := AClienteId;
    LQuery.ParamByName('PED').AsLargeInt := APedidoId;
    Inc(LSeq);
    LQuery.ParamByName('NUM').AsString :=
      'F5' + Copy(LSufixo, 1, 14) + IntToStr(LSeq mod 1000);
    LQuery.ParamByName('STS').AsString := AStatus;
    LQuery.ParamByName('OBS').AsString :=
      'Nota F5 teste ' + LSufixo + '-' + IntToStr(LSeq);
    LQuery.ParamByName('USR').AsLargeInt := LSessao.UsuarioId;
    LQuery.Open;
    Result := LQuery.FieldByName('ID').AsLargeInt;
    LQuery.Close;
    LConexao.Confirmar;
  end;

  procedure AlterarNotaStatusDireto(AId: Int64; const AStatus: string);
  begin
    LQuery.Close;
    LQuery.SQL.Text := 'UPDATE NOTA_SAIDA SET STATUS = :STS WHERE ID = :ID';
    LQuery.ParamByName('STS').AsString := AStatus;
    LQuery.ParamByName('ID').AsLargeInt := AId;
    LQuery.ExecSQL;
    LConexao.Confirmar;
  end;

  function InserirMovimentoCaixaF5(APedidoId: Int64): Int64;
  var
    LCaixaId: Int64;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT FIRST 1 ID FROM CAIXA WHERE EMPRESA_ID = :EMP ORDER BY ID';
    LQuery.ParamByName('EMP').AsLargeInt := LSessao.EmpresaId;
    LQuery.Open;
    LCaixaId := 1;
    if not LQuery.IsEmpty then
      LCaixaId := LQuery.FieldByName('ID').AsLargeInt;
    LQuery.Close;

    LQuery.Close;
    LQuery.SQL.Text :=
      'INSERT INTO MOVIMENTO_CAIXA (EMPRESA_ID, CAIXA_ID, TIPO, VALOR, ' +
      '  DESCRICAO, DATA_MOVIMENTO, USUARIO_ID, PEDIDO_VENDA_ID) ' +
      'VALUES (:EMP, :CX, ''E'', 1, :DESC, CURRENT_TIMESTAMP, :USR, :PED) ' +
      'RETURNING ID';
    LQuery.ParamByName('EMP').AsLargeInt := LSessao.EmpresaId;
    LQuery.ParamByName('CX').AsLargeInt := LCaixaId;
    LQuery.ParamByName('DESC').AsString := 'F5 caixa ' + LSufixo;
    LQuery.ParamByName('USR').AsLargeInt := LSessao.UsuarioId;
    LQuery.ParamByName('PED').AsLargeInt := APedidoId;
    LQuery.Open;
    Result := LQuery.FieldByName('ID').AsLargeInt;
    LQuery.Close;
    LConexao.Confirmar;
  end;

  function InserirFinanceiroF5(APedidoId: Int64): Int64;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'INSERT INTO FINANCEIRO (EMPRESA_ID, TIPO, DESCRICAO, VALOR, ' +
      '  DATA_VENCIMENTO, STATUS, PEDIDO_VENDA_ID) ' +
      'VALUES (:EMP, ''R'', :DESC, 1, CURRENT_DATE, ''A'', :PED) ' +
      'RETURNING ID';
    LQuery.ParamByName('EMP').AsLargeInt := LSessao.EmpresaId;
    LQuery.ParamByName('DESC').AsString := 'F5 fin ' + LSufixo;
    LQuery.ParamByName('PED').AsLargeInt := APedidoId;
    LQuery.Open;
    Result := LQuery.FieldByName('ID').AsLargeInt;
    LQuery.Close;
    LConexao.Confirmar;
  end;

  function InserirPagamentoF5(APedidoId: Int64): Int64;
  begin
    Inc(LSeq);
    LQuery.Close;
    LQuery.SQL.Text :=
      'INSERT INTO PAGAMENTO (EMPRESA_ID, USUARIO_ID, PROVEDOR, STATUS, ' +
      '  VALOR, PEDIDO_VENDA_ID, IDEMPOTENCY_KEY, DATA_CADASTRO) ' +
      'VALUES (:EMP, :USR, ''TESTE'', ''PENDENTE'', 1, :PED, :KEY, ' +
      '  CURRENT_TIMESTAMP) RETURNING ID';
    LQuery.ParamByName('EMP').AsLargeInt := LSessao.EmpresaId;
    LQuery.ParamByName('USR').AsLargeInt := LSessao.UsuarioId;
    LQuery.ParamByName('PED').AsLargeInt := APedidoId;
    LQuery.ParamByName('KEY').AsString :=
      'F5-' + LSufixo + '-' + IntToStr(LSeq);
    LQuery.Open;
    Result := LQuery.FieldByName('ID').AsLargeInt;
    LQuery.Close;
    LConexao.Confirmar;
  end;

  procedure DeletarPorId(const ATabela: string; AId: Int64);
  begin
    LQuery.Close;
    LQuery.SQL.Text := 'DELETE FROM ' + ATabela + ' WHERE ID = :ID';
    LQuery.ParamByName('ID').AsLargeInt := AId;
    LQuery.ExecSQL;
    LConexao.Confirmar;
  end;

  function CarregarFalhou(AId: Int64): Boolean;
  var
    LDummy: TPedidoVendaCarregado;
  begin
    Result := False;
    try
      LDummy := LPedido.CarregarPedido(AId);
    except
      on E: Exception do
        Result := True;
    end;
  end;

  function AtualizarFalhou(AId, AClienteId: Int64;
    const AItens: TItensPedidoEntrada; ADesconto: Double;
    const AObs: string = ''; AAcrescimo: Double = 0): Boolean;
  begin
    Result := False;
    try
      LPedido.AtualizarPedido(AId, AClienteId, AItens, ADesconto, 0, 0,
        AObs, 0, AAcrescimo);
    except
      on E: Exception do
        Result := True;
    end;
  end;

  function AlterarStatusFalhou(AId: Int64;
    const AStatus: string): Boolean;
  begin
    Result := False;
    try
      LPedido.AlterarStatus(AId, AStatus);
    except
      on E: Exception do
        Result := True;
    end;
  end;

  function ExcluirFalhou(AId: Int64): Boolean;
  begin
    Result := False;
    try
      LPedido.ExcluirPedido(AId);
    except
      on E: Exception do
        Result := True;
    end;
  end;

  function RecusouSalvar(AClienteId: Int64;
    const AItens: TItensPedidoEntrada; ADesconto: Double;
    const ANumero, AObs, AStatus: string; AAcrescimo: Double = 0): Boolean;
  begin
    Result := False;
    try
      LPedido.SalvarPedido(AClienteId, ANumero, AItens, ADesconto, 0, 0,
        AObs, AStatus, 0, AAcrescimo);
    except
      on E: Exception do
        Result := True;
    end;
  end;

  // ------------------------------------------------------------------
  // Totais
  // ------------------------------------------------------------------

  procedure TestTotais;
  begin
    try
      AssertTrue(QuaseIgual(19, TotalItemPedido(2, 10, 1)),
        'item: 2 * 10 - 1 = 19');
      AssertTrue(QuaseIgual(0, TotalItemPedido(2, 10, 25)),
        'desconto maior que o valor zera o item');
      AssertTrue(QuaseIgual(7, TotalDoPedidoVenda(10, 3)),
        'pedido: 10 - 3 = 7');
      AssertTrue(QuaseIgual(0, TotalDoPedidoVenda(10, 15)),
        'desconto maior que o subtotal zera o pedido');
      AssertTrue(QuaseIgual(23, TotalItemPedido(2, 10, 1, 4)),
        'item: 2 * 10 - 1 + 4 = 23');
      AssertTrue(QuaseIgual(0, TotalItemPedido(2, 10, 25, 4)),
        'desconto maior que o valor zera o item mesmo com acréscimo');
      AssertTrue(QuaseIgual(12, TotalDoPedidoVenda(10, 3, 5)),
        'pedido: 10 - 3 + 5 = 12');
      AssertTrue(QuaseIgual(5, TotalDoPedidoVenda(0, 0, 5)),
        'pedido: acréscimo entra no total');

      ASuite.AddResult('TestPedidoTotais', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoTotais', False, E.Message);
    end;
  end;

  procedure TestTotaisDosItensNoService;
  var
    LItens: TItensPedidoEntrada;
  begin
    try
      SetLength(LItens, 2);
      LItens[0] := ItemSimples(LProdutoA, 2, 10, 1, '5102');   // 19
      LItens[1] := ItemComGrade(LProdutoB, 5, 2, 3);           // 5 * 5 = 25

      AssertTrue(QuaseIgual(44, LPedido.SubtotalDosItens(LItens)),
        'subtotal deve somar os itens (inclusive pela grade)');
      AssertTrue(QuaseIgual(40, LPedido.TotalDoPedido(LItens, 4)),
        'total do pedido deve descontar do subtotal');

      LItens[0].Acrescimo := 3;
      AssertTrue(QuaseIgual(47, LPedido.SubtotalDosItens(LItens)),
        'subtotal deve somar o acréscimo do item');
      AssertTrue(QuaseIgual(48, LPedido.TotalDoPedido(LItens, 4, 5)),
        'total do pedido deve somar o acréscimo e descontar do subtotal');

      ASuite.AddResult('TestPedidoTotaisDosItensNoService', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoTotaisDosItensNoService', False, E.Message);
    end;
  end;

  // ------------------------------------------------------------------
  // Gravação
  // ------------------------------------------------------------------

  procedure TestSalvarPedidoCompleto;
  var
    LId, LItemId: Int64;
    LItens: TItensPedidoEntrada;
    LNumero: string;
  begin
    try
      LNumero := 'T' + Copy(LSufixo, 1, 12);
      SetLength(LItens, 1);
      LItens[0] := ItemSimples(LProdutoA, 2, 10, 1, '');
      LId := LPedido.SalvarPedido(LCliente, LNumero, LItens, 0, 0, 0,
        'OBS ' + LSufixo, 'P');

      AssertTrue(LId > 0, 'SalvarPedido deve devolver o ID');
      AssertEquals(LNumero, TextoPedido('NUMERO', LId),
        'o número informado deve ser gravado');
      AssertEquals('P', TextoPedido('STATUS', LId),
        'o status deve ser gravado');
      AssertEquals(IntToStr(LSessao.EmpresaId), TextoPedido('EMPRESA_ID', LId),
        'o pedido deve pertencer à empresa da sessão');
      AssertEquals(IntToStr(LCliente), TextoPedido('CLIENTE_ID', LId),
        'o cliente deve ser gravado');
      AssertEquals(IntToStr(LSessao.UsuarioId), TextoPedido('USUARIO_ID', LId),
        'o usuário da sessão deve ser gravado');
      AssertTrue(QuaseIgual(19, FloatPedido('SUBTOTAL', LId)),
        'o subtotal deve ser calculado pelos itens');
      AssertTrue(QuaseIgual(0, FloatPedido('DESCONTO', LId)),
        'o desconto do pedido deve ser gravado');
      AssertTrue(QuaseIgual(19, FloatPedido('TOTAL', LId)),
        'o total deve ser calculado');
      AssertEquals('OBS ' + LSufixo, TextoPedido('OBSERVACOES', LId),
        'as observações devem ser gravadas');
      AssertFalse(DataPedido('DATA_EMISSAO', LId) = 0,
        'a data de emissão deve ser preenchida pela trigger');
      AssertTrue(ContarLog(LId) = 1, 'o pedido deve gerar auditoria INSERT');
      AssertEquals('1', IntToStr(LPedido.QuantidadeItens(LId)),
        'o pedido deve ter um item');

      LItemId := PrimeiroItem(LId);
      AssertTrue(LItemId > 0, 'o item deve ser gravado');
      AssertEquals(IntToStr(LProdutoA), TextoItem('PRODUTO_ID', LItemId),
        'o produto do item deve ser gravado');
      AssertTrue(QuaseIgual(2, FloatItem('QUANTIDADE', LItemId)),
        'a quantidade do item deve ser gravada');
      AssertTrue(QuaseIgual(10, FloatItem('PRECO_UNITARIO', LItemId)),
        'o preço unitário deve ser gravado');
      AssertTrue(QuaseIgual(10, FloatItem('VALOR_UNITARIO', LItemId)),
        'o valor unitário deve ser gravado');
      AssertTrue(QuaseIgual(1, FloatItem('DESCONTO', LItemId)),
        'o desconto do item deve ser gravado');
      AssertTrue(QuaseIgual(19, FloatItem('VALOR_TOTAL', LItemId)),
        'o total do item deve ser calculado');
      AssertEquals('5102', TextoItem('CFOP', LItemId),
        'o CFOP vazio deve usar o padrão 5102');
      AssertTrue(ContarGrade(LItemId) = 0,
        'item sem grade não deve gravar ITEM_PEDIDO_GRADE');

      ASuite.AddResult('TestPedidoSalvarCompleto', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoSalvarCompleto', False, E.Message);
    end;
  end;

  procedure TestNumeroAutomatico;
  var
    LId: Int64;
    LItens: TItensPedidoEntrada;
    LBase: Integer;
  begin
    try
      LBase := LPedido.ProximoNumero;
      SetLength(LItens, 1);
      LItens[0] := ItemSimples(LProdutoA, 1, 10, 0, '5102');

      LId := LPedido.SalvarPedido(LCliente, '', LItens, 0);
      AssertEquals(IntToStr(LBase), TextoPedido('NUMERO', LId),
        'número vazio deve usar o próximo número');

      LId := LPedido.SalvarPedido(LCliente, '0', LItens, 0);
      AssertEquals(IntToStr(LBase + 1), TextoPedido('NUMERO', LId),
        'número "0" também deve usar o próximo número');

      ASuite.AddResult('TestPedidoNumeroAutomatico', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoNumeroAutomatico', False, E.Message);
    end;
  end;

  procedure TestProximoNumeroIgnoraTexto;
  var
    LItens: TItensPedidoEntrada;
    LBase: Integer;
    LId: Int64;
  begin
    try
      LBase := LPedido.ProximoNumero;
      SetLength(LItens, 1);
      LItens[0] := ItemSimples(LProdutoA, 1, 10, 0, '5102');

      LId := LPedido.SalvarPedido(LCliente, IntToStr(LBase), LItens, 0);
      AssertEquals(IntToStr(LBase), TextoPedido('NUMERO', LId),
        'o número numérico deve ser gravado');
      AssertTrue(LPedido.ProximoNumero = LBase + 1,
        'o próximo número deve avançar após o numérico');

      LId := LPedido.SalvarPedido(LCliente,
        'PV-' + Copy(LSufixo, 1, 10), LItens, 0);
      AssertTrue(LId > 0, 'pedido com número texto deve ser aceito');
      AssertTrue(LPedido.ProximoNumero = LBase + 1,
        'número texto não pode entrar na numeração');

      ASuite.AddResult('TestPedidoProximoNumeroIgnoraTexto', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoProximoNumeroIgnoraTexto', False, E.Message);
    end;
  end;

  procedure TestProximoNumeroPorEmpresa;
  var
    LBase: Integer;
  begin
    try
      LBase := LPedido.ProximoNumero;
      InserirPedidoDireto(999999, LClienteOutraEmpresa, '987654');
      AssertTrue(LPedido.ProximoNumero = LBase,
        'pedido de outra empresa não pode entrar na numeração');

      ASuite.AddResult('TestPedidoProximoNumeroPorEmpresa', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoProximoNumeroPorEmpresa', False, E.Message);
    end;
  end;

  procedure TestSalvarPedidoComGrade;
  var
    LId, LItemId: Int64;
    LItens: TItensPedidoEntrada;
  begin
    try
      SetLength(LItens, 1);
      { quantidade 99 é ignorada: com grade vale a soma dos tamanhos }
      LItens[0] := ItemComGrade(LProdutoA, 10, 2, 3);
      LItens[0].Quantidade := 99;
      LId := LPedido.SalvarPedido(LCliente, 'G' + Copy(LSufixo, 1, 12),
        LItens, 0);

      LItemId := PrimeiroItem(LId);
      AssertTrue(QuaseIgual(5, FloatItem('QUANTIDADE', LItemId)),
        'a quantidade do item deve ser a soma da grade');
      AssertTrue(QuaseIgual(50, FloatItem('VALOR_TOTAL', LItemId)),
        'o total do item deve usar a quantidade da grade');
      AssertTrue(QuaseIgual(50, FloatPedido('SUBTOTAL', LId)),
        'o subtotal do pedido deve usar a quantidade da grade');
      AssertEquals('2', IntToStr(ContarGrade(LItemId)),
        'a grade efetiva deve ser gravada');
      AssertTrue(QuaseIgual(5, SomaGrade(LItemId)),
        'a soma dos tamanhos gravados deve ser 5');

      ASuite.AddResult('TestPedidoSalvarComGrade', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoSalvarComGrade', False, E.Message);
    end;
  end;

  procedure TestSalvarPedidoMultiplosItens;
  var
    LId: Int64;
    LItens: TItensPedidoEntrada;
  begin
    try
      SetLength(LItens, 2);
      LItens[0] := ItemSimples(LProdutoA, 2, 10, 2, '5102');  // 18
      LItens[1] := ItemSimples(LProdutoB, 1, 5, 0, '6102');   // 5
      LId := LPedido.SalvarPedido(LCliente, 'M' + Copy(LSufixo, 1, 12),
        LItens, 3);

      AssertTrue(QuaseIgual(23, FloatPedido('SUBTOTAL', LId)),
        'o subtotal deve somar os dois itens');
      AssertTrue(QuaseIgual(3, FloatPedido('DESCONTO', LId)),
        'o desconto do pedido deve ser gravado');
      AssertTrue(QuaseIgual(20, FloatPedido('TOTAL', LId)),
        'o total deve descontar o valor do pedido');
      AssertEquals('2', IntToStr(LPedido.QuantidadeItens(LId)),
        'o pedido deve ter dois itens');

      ASuite.AddResult('TestPedidoSalvarMultiplosItens', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoSalvarMultiplosItens', False, E.Message);
    end;
  end;

  procedure TestSalvarPedidoComAcrescimo;
  var
    LId, LItemId: Int64;
    LItens: TItensPedidoEntrada;
  begin
    try
      SetLength(LItens, 2);
      LItens[0] := ItemSimples(LProdutoA, 2, 10, 1, '5102');
      LItens[0].Acrescimo := 3;                               // 2*10 - 1 + 3 = 22
      LItens[1] := ItemSimples(LProdutoB, 1, 5, 0, '6102');
      LItens[1].Acrescimo := 2;                               // 1*5 + 2 = 7
      LId := LPedido.SalvarPedido(LCliente, 'R' + Copy(LSufixo, 1, 12),
        LItens, 4, 0, 0, '', 'P', 0, 6);

      AssertTrue(LId > 0, 'pedido com acréscimo deve ser gravado');
      AssertTrue(QuaseIgual(29, FloatPedido('SUBTOTAL', LId)),
        'subtotal deve somar os totais dos itens com acréscimo (22 + 7)');
      AssertTrue(QuaseIgual(4, FloatPedido('DESCONTO', LId)),
        'desconto do pedido deve ser gravado');
      AssertTrue(QuaseIgual(6, FloatPedido('ACRESCIMO', LId)),
        'acréscimo do pedido deve ser gravado');
      AssertTrue(QuaseIgual(31, FloatPedido('TOTAL', LId)),
        'total deve ser subtotal - desconto + acréscimo (29 - 4 + 6 = 31)');

      LItemId := PrimeiroItem(LId);
      AssertTrue(QuaseIgual(3, FloatItem('ACRESCIMO', LItemId)),
        'acréscimo do item deve ser gravado');
      AssertTrue(QuaseIgual(22, FloatItem('VALOR_TOTAL', LItemId)),
        'total do item deve incluir o acréscimo');
      AssertTrue(Pos('ACRESCIMO=6', DadosNovosLog(LId)) > 0,
        'auditoria INSERT deve incluir o acréscimo do pedido');
      AssertTrue(ContarLog(LId) = 1, 'o pedido deve gerar auditoria INSERT');

      ASuite.AddResult('TestPedidoSalvarComAcrescimo', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoSalvarComAcrescimo', False, E.Message);
    end;
  end;

  procedure TestSalvarPedidoAcrescimoComGrade;
  var
    LId, LItemId: Int64;
    LItens: TItensPedidoEntrada;
  begin
    try
      SetLength(LItens, 1);
      LItens[0] := ItemComGrade(LProdutoA, 10, 2, 3);         // qtd 5 => 50
      LItens[0].Quantidade := 1;                              // ignorada: vale a grade
      LItens[0].Acrescimo := 7;                               // 50 + 7 = 57
      LId := LPedido.SalvarPedido(LCliente, 'H' + Copy(LSufixo, 1, 12),
        LItens, 0, 0, 0, '', 'P', 0, 4);

      LItemId := PrimeiroItem(LId);
      AssertTrue(QuaseIgual(5, FloatItem('QUANTIDADE', LItemId)),
        'a quantidade do item deve ser a soma da grade');
      AssertTrue(QuaseIgual(7, FloatItem('ACRESCIMO', LItemId)),
        'acréscimo do item com grade deve ser gravado');
      AssertTrue(QuaseIgual(57, FloatItem('VALOR_TOTAL', LItemId)),
        'total do item com grade deve incluir o acréscimo (5 * 10 + 7)');
      AssertTrue(QuaseIgual(57, FloatPedido('SUBTOTAL', LId)),
        'subtotal do pedido deve incluir o item com grade e acréscimo');
      AssertTrue(QuaseIgual(4, FloatPedido('ACRESCIMO', LId)),
        'acréscimo do pedido deve ser gravado');
      AssertTrue(QuaseIgual(61, FloatPedido('TOTAL', LId)),
        'total do pedido com grade deve somar o acréscimo (57 + 4 = 61)');

      ASuite.AddResult('TestPedidoSalvarAcrescimoComGrade', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoSalvarAcrescimoComGrade', False,
          E.Message);
    end;
  end;

  procedure TestSalvarPedidoDescontoMaior;
  var
    LId: Int64;
    LItens: TItensPedidoEntrada;
  begin
    try
      SetLength(LItens, 1);
      LItens[0] := ItemSimples(LProdutoA, 1, 10, 0, '5102');
      LId := LPedido.SalvarPedido(LCliente, 'D' + Copy(LSufixo, 1, 12),
        LItens, 15);

      AssertTrue(QuaseIgual(10, FloatPedido('SUBTOTAL', LId)),
        'o subtotal continua sendo o dos itens');
      AssertTrue(QuaseIgual(0, FloatPedido('TOTAL', LId)),
        'o total do pedido nunca fica negativo');

      ASuite.AddResult('TestPedidoSalvarDescontoMaior', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoSalvarDescontoMaior', False, E.Message);
    end;
  end;

  procedure TestSalvarPedidoDataEntrega;
  var
    LId: Int64;
    LItens: TItensPedidoEntrada;
    LEntrega: TDateTime;
  begin
    try
      LEntrega := Trunc(Now) + 5;
      SetLength(LItens, 1);
      LItens[0] := ItemSimples(LProdutoA, 1, 10, 0, '5102');
      LId := LPedido.SalvarPedido(LCliente, 'E' + Copy(LSufixo, 1, 12),
        LItens, 0, 0, 0, '', 'P', LEntrega);

      AssertTrue(Trunc(DataPedido('DATA_ENTREGA', LId)) = LEntrega,
        'a data de entrega deve ser gravada');

      ASuite.AddResult('TestPedidoSalvarDataEntrega', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoSalvarDataEntrega', False, E.Message);
    end;
  end;

  procedure TestSalvarPedidoSemFormaCondicao;
  var
    LId: Int64;
    LItens: TItensPedidoEntrada;
  begin
    try
      SetLength(LItens, 1);
      LItens[0] := ItemSimples(LProdutoA, 1, 10, 0, '5102');
      LId := LPedido.SalvarPedido(LCliente, 'F' + Copy(LSufixo, 1, 12),
        LItens, 0, 0, 0);

      AssertTrue(NuloPedido('FORMA_PAGAMENTO_ID', LId),
        'forma de pagamento 0 deve ficar nula');
      AssertTrue(NuloPedido('CONDICAO_PAGAMENTO_ID', LId),
        'condição de pagamento 0 deve ficar nula');
      AssertTrue(NuloPedido('DATA_ENTREGA', LId),
        'entrega não informada deve ficar nula');

      ASuite.AddResult('TestPedidoSalvarSemFormaCondicao', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoSalvarSemFormaCondicao', False, E.Message);
    end;
  end;

  procedure TestSalvarPedidoStatus;
  var
    LId: Int64;
    LItens: TItensPedidoEntrada;
  begin
    try
      SetLength(LItens, 1);
      LItens[0] := ItemSimples(LProdutoA, 1, 10, 0, '5102');

      LId := LPedido.SalvarPedido(LCliente, 'S' + Copy(LSufixo, 1, 12),
        LItens, 0, 0, 0, '', '');
      AssertEquals('P', TextoPedido('STATUS', LId),
        'status vazio deve assumir P (pendente)');

      LId := LPedido.SalvarPedido(LCliente, 'A' + Copy(LSufixo, 1, 12),
        LItens, 0, 0, 0, '', 'A');
      AssertEquals('A', TextoPedido('STATUS', LId),
        'status informado deve ser gravado');

      ASuite.AddResult('TestPedidoSalvarStatus', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoSalvarStatus', False, E.Message);
    end;
  end;

  // ------------------------------------------------------------------
  // Validações
  // ------------------------------------------------------------------

  procedure TestRecusarClienteInativo;
  var
    LItens: TItensPedidoEntrada;
  begin
    try
      SetLength(LItens, 1);
      LItens[0] := ItemSimples(LProdutoA, 1, 10, 0, '5102');
      AssertTrue(RecusouSalvar(LClienteInativo, LItens, 0, 'X', '', 'P'),
        'cliente inativo deve ser recusado');

      ASuite.AddResult('TestPedidoRecusarClienteInativo', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoRecusarClienteInativo', False, E.Message);
    end;
  end;

  procedure TestRecusarClienteInexistente;
  var
    LItens: TItensPedidoEntrada;
  begin
    try
      SetLength(LItens, 1);
      LItens[0] := ItemSimples(LProdutoA, 1, 10, 0, '5102');
      AssertTrue(RecusouSalvar(0, LItens, 0, 'X', '', 'P'),
        'cliente 0 deve ser recusado');
      AssertTrue(RecusouSalvar(999999999, LItens, 0, 'X', '', 'P'),
        'cliente inexistente deve ser recusado');

      ASuite.AddResult('TestPedidoRecusarClienteInexistente', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoRecusarClienteInexistente', False,
          E.Message);
    end;
  end;

  procedure TestRecusarClienteFornecedor;
  var
    LItens: TItensPedidoEntrada;
  begin
    try
      SetLength(LItens, 1);
      LItens[0] := ItemSimples(LProdutoA, 1, 10, 0, '5102');
      AssertTrue(RecusouSalvar(LClienteFornecedor, LItens, 0, 'X', '', 'P'),
        'pessoa tipo F não pode ser cliente do pedido');

      ASuite.AddResult('TestPedidoRecusarClienteFornecedor', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoRecusarClienteFornecedor', False,
          E.Message);
    end;
  end;

  procedure TestRecusarSemItens;
  var
    LItens: TItensPedidoEntrada;
  begin
    try
      LItens := nil;
      AssertTrue(RecusouSalvar(LCliente, LItens, 0, 'X', '', 'P'),
        'pedido sem itens deve ser recusado');

      ASuite.AddResult('TestPedidoRecusarSemItens', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoRecusarSemItens', False, E.Message);
    end;
  end;

  procedure TestRecusarProdutoInvalido;
  var
    LItens: TItensPedidoEntrada;
  begin
    try
      SetLength(LItens, 1);
      LItens[0] := ItemSimples(0, 1, 10, 0, '5102');
      AssertTrue(RecusouSalvar(LCliente, LItens, 0, 'X', '', 'P'),
        'produto 0 deve ser recusado');

      LItens[0] := ItemSimples(999999999, 1, 10, 0, '5102');
      AssertTrue(RecusouSalvar(LCliente, LItens, 0, 'X', '', 'P'),
        'produto inexistente deve ser recusado');

      ASuite.AddResult('TestPedidoRecusarProdutoInvalido', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoRecusarProdutoInvalido', False,
          E.Message);
    end;
  end;

  procedure TestRecusarProdutoOutraEmpresa;
  var
    LItens: TItensPedidoEntrada;
  begin
    try
      SetLength(LItens, 1);
      LItens[0] := ItemSimples(LProdutoOutraEmpresa, 1, 10, 0, '5102');
      AssertTrue(RecusouSalvar(LCliente, LItens, 0, 'X', '', 'P'),
        'produto de outra empresa deve ser recusado');

      ASuite.AddResult('TestPedidoRecusarProdutoOutraEmpresa', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoRecusarProdutoOutraEmpresa', False,
          E.Message);
    end;
  end;

  procedure TestRecusarQuantidadeInvalida;
  var
    LItens: TItensPedidoEntrada;
  begin
    try
      SetLength(LItens, 1);
      LItens[0] := ItemSimples(LProdutoA, 0, 10, 0, '5102');
      AssertTrue(RecusouSalvar(LCliente, LItens, 0, 'X', '', 'P'),
        'quantidade zero deve ser recusada');

      LItens[0] := ItemSimples(LProdutoA, -1, 10, 0, '5102');
      AssertTrue(RecusouSalvar(LCliente, LItens, 0, 'X', '', 'P'),
        'quantidade negativa deve ser recusada');

      LItens[0] := ItemComGrade(LProdutoA, 10, 0, 0);
      AssertTrue(RecusouSalvar(LCliente, LItens, 0, 'X', '', 'P'),
        'grade com soma zero deve ser recusada');

      ASuite.AddResult('TestPedidoRecusarQuantidadeInvalida', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoRecusarQuantidadeInvalida', False,
          E.Message);
    end;
  end;

  procedure TestRecusarValoresNegativos;
  var
    LItens: TItensPedidoEntrada;
  begin
    try
      SetLength(LItens, 1);
      LItens[0] := ItemSimples(LProdutoA, 1, -1, 0, '5102');
      AssertTrue(RecusouSalvar(LCliente, LItens, 0, 'X', '', 'P'),
        'valor unitário negativo deve ser recusado');

      LItens[0] := ItemSimples(LProdutoA, 1, 10, -1, '5102');
      AssertTrue(RecusouSalvar(LCliente, LItens, 0, 'X', '', 'P'),
        'desconto negativo no item deve ser recusado');

      LItens[0] := ItemSimples(LProdutoA, 1, 10, 0, '5102');
      AssertTrue(RecusouSalvar(LCliente, LItens, -1, 'X', '', 'P'),
        'desconto negativo no pedido deve ser recusado');

      LItens[0] := ItemSimples(LProdutoA, 1, 10, 0, '5102');
      LItens[0].Acrescimo := -1;
      AssertTrue(RecusouSalvar(LCliente, LItens, 0, 'X', '', 'P'),
        'acréscimo negativo no item deve ser recusado');

      LItens[0] := ItemSimples(LProdutoA, 1, 10, 0, '5102');
      AssertTrue(RecusouSalvar(LCliente, LItens, 0, 'X', '', 'P', -1),
        'acréscimo negativo no pedido deve ser recusado');

      ASuite.AddResult('TestPedidoRecusarValoresNegativos', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoRecusarValoresNegativos', False,
          E.Message);
    end;
  end;

  procedure TestRecusarCfopLongo;
  var
    LItens: TItensPedidoEntrada;
  begin
    try
      SetLength(LItens, 1);
      LItens[0] := ItemSimples(LProdutoA, 1, 10, 0, '123456');
      AssertTrue(RecusouSalvar(LCliente, LItens, 0, 'X', '', 'P'),
        'CFOP com mais de 5 caracteres deve ser recusado');

      ASuite.AddResult('TestPedidoRecusarCfopLongo', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoRecusarCfopLongo', False, E.Message);
    end;
  end;

  procedure TestRecusarObservacoesLongas;
  var
    LItens: TItensPedidoEntrada;
  begin
    try
      SetLength(LItens, 1);
      LItens[0] := ItemSimples(LProdutoA, 1, 10, 0, '5102');
      AssertTrue(RecusouSalvar(LCliente, LItens, 0, 'X',
        StringOfChar('X', 256), 'P'),
        'observações com mais de 255 caracteres devem ser recusadas');

      ASuite.AddResult('TestPedidoRecusarObservacoesLongas', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoRecusarObservacoesLongas', False,
          E.Message);
    end;
  end;

  procedure TestRecusarNumeroLongo;
  var
    LItens: TItensPedidoEntrada;
  begin
    try
      SetLength(LItens, 1);
      LItens[0] := ItemSimples(LProdutoA, 1, 10, 0, '5102');
      AssertTrue(RecusouSalvar(LCliente, LItens, 0, StringOfChar('9', 21),
        '', 'P'),
        'número com mais de 20 caracteres deve ser recusado');

      ASuite.AddResult('TestPedidoRecusarNumeroLongo', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoRecusarNumeroLongo', False, E.Message);
    end;
  end;

  procedure TestRecusarStatusInvalido;
  var
    LItens: TItensPedidoEntrada;
  begin
    try
      SetLength(LItens, 1);
      LItens[0] := ItemSimples(LProdutoA, 1, 10, 0, '5102');
      AssertTrue(RecusouSalvar(LCliente, LItens, 0, 'X', '', 'PX'),
        'status com mais de 1 caractere deve ser recusado');

      ASuite.AddResult('TestPedidoRecusarStatusInvalido', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoRecusarStatusInvalido', False, E.Message);
    end;
  end;

  procedure TestQuantidadeItensInexistente;
  begin
    try
      AssertTrue(LPedido.QuantidadeItens(0) = 0,
        'pedido 0 não deve ter itens');
      AssertTrue(LPedido.QuantidadeItens(999999999) = 0,
        'pedido inexistente não deve ter itens');

      ASuite.AddResult('TestPedidoQuantidadeItensInexistente', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoQuantidadeItensInexistente', False,
          E.Message);
    end;
  end;

  // ------------------------------------------------------------------
  // F5 desktop: carregar, atualizar, alterar status e excluir
  // ------------------------------------------------------------------

  procedure TestCarregarPedido;
  var
    LItens: TItensPedidoEntrada;
    LId, LIdNulo, LIdOutra: Int64;
    LNumero: string;
    LEntrega: TDateTime;
    LDados: TPedidoVendaCarregado;
    LAchouP, LAchouM: Boolean;
    LQtdP, LQtdM: Double;
    I: Integer;
  begin
    try
      LNumero := NovoNumeroF5('F5');
      LEntrega := EncodeDate(2026, 12, 31);
      SetLength(LItens, 2);
      LItens[0] := ItemSimples(LProdutoA, 2, 10, 1, '5102');
      LItens[1] := ItemComGrade(LProdutoB, 5, 2, 3);
      LItens[1].Quantidade := 5;
      LItens[1].Desconto := 2;
      LItens[1].Acrescimo := 4;
      LId := LPedido.SalvarPedido(LCliente, LNumero, LItens, 1, 1, 1,
        'Obs carregar', 'P', LEntrega, 2);

      LDados := LPedido.CarregarPedido(LId);
      AssertTrue(LDados.Id = LId, 'ID do pedido carregado');
      AssertEquals(LNumero, LDados.Numero, 'numero carregado');
      AssertTrue(LDados.ClienteId = LCliente, 'cliente carregado');
      AssertTrue(Pos('CLIENTE PEDIDO', LDados.ClienteNome) > 0,
        'nome do cliente carregado');
      AssertEquals('P', LDados.Status, 'status carregado');
      AssertTrue(QuaseIgual(LDados.Subtotal, 46), 'subtotal 19 + 27 = 46');
      AssertTrue(QuaseIgual(LDados.Desconto, 1), 'desconto do pedido');
      AssertTrue(QuaseIgual(LDados.Acrescimo, 2), 'acrescimo do pedido');
      AssertTrue(QuaseIgual(LDados.Total, 47), 'total 46 - 1 + 2 = 47');
      AssertTrue(LDados.FormaPagamentoId = 1, 'forma de pagamento carregada');
      AssertTrue(LDados.CondicaoPagamentoId = 1,
        'condicao de pagamento carregada');
      AssertTrue(Abs(LDados.DataEmissao -
        DataPedido('DATA_EMISSAO', LId)) < 0.001, 'data de emissao carregada');
      AssertTrue(Abs(LDados.DataEntrega - LEntrega) < 0.001,
        'data de entrega carregada');
      AssertEquals('Obs carregar', Trim(LDados.Observacoes),
        'observacoes carregadas');
      AssertTrue(Length(LDados.Itens) = 2, 'dois itens carregados');
      if Length(LDados.Itens) = 2 then
      begin
        AssertTrue(LDados.Itens[0].ProdutoId = LProdutoA,
          'produto do item 0');
        AssertTrue(Pos('PRODUTO PEDIDO A', LDados.Itens[0].Descricao) > 0,
          'descricao do item 0');
        AssertTrue(QuaseIgual(LDados.Itens[0].Quantidade, 2),
          'quantidade do item 0');
        AssertTrue(QuaseIgual(LDados.Itens[0].ValorUnitario, 10),
          'valor unitario do item 0');
        AssertTrue(QuaseIgual(LDados.Itens[0].Desconto, 1),
          'desconto do item 0');
        AssertTrue(QuaseIgual(LDados.Itens[0].Total, 19),
          'total do item 0');
        AssertEquals('5102', LDados.Itens[0].Cfop, 'CFOP do item 0');
        AssertTrue(Length(LDados.Itens[0].Tamanhos) = 0,
          'item 0 sem grade');

        AssertTrue(LDados.Itens[1].ProdutoId = LProdutoB,
          'produto do item 1');
        AssertTrue(Pos('PRODUTO PEDIDO B', LDados.Itens[1].Descricao) > 0,
          'descricao do item 1');
        AssertTrue(QuaseIgual(LDados.Itens[1].Quantidade, 5),
          'quantidade do item 1 = soma da grade');
        AssertTrue(QuaseIgual(LDados.Itens[1].ValorUnitario, 5),
          'valor unitario do item 1');
        AssertTrue(QuaseIgual(LDados.Itens[1].Desconto, 2),
          'desconto do item 1');
        AssertTrue(QuaseIgual(LDados.Itens[1].Acrescimo, 4),
          'acrescimo do item 1');
        AssertTrue(QuaseIgual(LDados.Itens[1].Total, 27),
          'total do item 1 = 25 - 2 + 4');

        LAchouP := False;
        LAchouM := False;
        LQtdP := 0;
        LQtdM := 0;
        for I := 0 to High(LDados.Itens[1].Tamanhos) do
        begin
          if Trim(LDados.Itens[1].Tamanhos[I].Tamanho) = 'P' then
          begin
            LAchouP := True;
            LQtdP := LDados.Itens[1].Tamanhos[I].Quantidade;
          end;
          if Trim(LDados.Itens[1].Tamanhos[I].Tamanho) = 'M' then
          begin
            LAchouM := True;
            LQtdM := LDados.Itens[1].Tamanhos[I].Quantidade;
          end;
        end;
        AssertTrue(LAchouP and QuaseIgual(LQtdP, 2),
          'grade do item 1: P com quantidade 2');
        AssertTrue(LAchouM and QuaseIgual(LQtdM, 3),
          'grade do item 1: M com quantidade 3');
      end;

      { pedido mínimo (sem forma/condição/entrega/observação/itens) }
      LIdNulo := InserirPedidoDireto(LSessao.EmpresaId, LCliente,
        NovoNumeroF5('F5'));
      LDados := LPedido.CarregarPedido(LIdNulo);
      AssertTrue(LDados.FormaPagamentoId = 0, 'forma ausente vira 0');
      AssertTrue(LDados.CondicaoPagamentoId = 0, 'condicao ausente vira 0');
      AssertTrue(QuaseIgual(LDados.Acrescimo, 0), 'acrescimo ausente vira 0');
      AssertTrue(LDados.DataEntrega = 0, 'entrega ausente vira 0');
      AssertTrue(LDados.DataEmissao > 0, 'emissao preenchida pelo banco');
      AssertTrue(Length(LDados.Itens) = 0, 'pedido sem itens carrega vazio');

      { pedido inválido, inexistente ou de outra empresa }
      AssertTrue(CarregarFalhou(0), 'pedido 0 deve ser recusado');
      AssertTrue(CarregarFalhou(999999999),
        'pedido inexistente deve ser recusado');
      LIdOutra := InserirPedidoStatus(999999, LClienteOutraEmpresa,
        NovoNumeroF5('F5'), 'P');
      AssertTrue(CarregarFalhou(LIdOutra),
        'pedido de outra empresa deve ser recusado');

      ASuite.AddResult('TestPedidoCarregar', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoCarregar', False, E.Message);
    end;
  end;

  procedure TestAtualizarPedido;
  const
    STATUS_BLOQUEADOS: array[0..3] of string = ('E', 'D', 'F', 'C');
  var
    LItens, LItens2, LItensUm, LItensBad, LItensVazio: TItensPedidoEntrada;
    LId, LIdBloq, LIdOutra, LPedMapa, LPedNota, LPedA,
      LMapaId, LNotaId: Int64;
    LNumero: string;
    LEmissaoAntes, LEntrega: TDateTime;
    LItemAntes: Int64;
    LDados: TPedidoVendaCarregado;
    I: Integer;
    LStatus: string;
  begin
    try
      { pedido original: 2 itens (um com grade), desconto 1, acréscimo 2 }
      LNumero := NovoNumeroF5('F5');
      SetLength(LItens, 2);
      LItens[0] := ItemSimples(LProdutoA, 2, 10, 1, '5102');
      LItens[1] := ItemComGrade(LProdutoB, 5, 2, 3);
      LItens[1].Quantidade := 5;
      LId := LPedido.SalvarPedido(LCliente, LNumero, LItens, 1, 1, 1,
        'Antes', 'P', EncodeDate(2026, 11, 15), 2);
      LEmissaoAntes := DataPedido('DATA_EMISSAO', LId);
      LItemAntes := PrimeiroItem(LId);

      { novo conteúdo: item 31 + item com grade 16 = 47;
        desconto 4 + acréscimo 6 => total 49 }
      SetLength(LItens2, 2);
      LItens2[0] := ItemSimples(LProdutoA, 3, 10, 1, '6102');
      LItens2[0].Acrescimo := 2;
      LItens2[1] := ItemComGrade(LProdutoB, 8, 1, 1);
      LItens2[1].Quantidade := 2;
      LItens2[1].Desconto := 0;
      LItens2[1].Acrescimo := 0;
      LEntrega := EncodeDate(2027, 1, 20);
      AssertTrue(LPedido.AtualizarPedido(LId, LCliente2, LItens2, 4, 1, 1,
        'Depois', LEntrega, 6), 'atualizar pedido pendente retorna true');

      AssertTrue(PedidoExiste(LId), 'pedido continua existindo');
      AssertEquals(LNumero, TextoPedido('NUMERO', LId), 'numero preservado');
      AssertEquals('P', TextoPedido('STATUS', LId), 'status preservado');
      AssertTrue(InteiroPedido('CLIENTE_ID', LId) = LCliente2,
        'cliente alterado');
      AssertTrue(QuaseIgual(FloatPedido('SUBTOTAL', LId), 47),
        'subtotal atualizado para 47');
      AssertTrue(QuaseIgual(FloatPedido('DESCONTO', LId), 4),
        'desconto atualizado para 4');
      AssertTrue(QuaseIgual(FloatPedido('ACRESCIMO', LId), 6),
        'acrescimo atualizado para 6');
      AssertTrue(QuaseIgual(FloatPedido('TOTAL', LId), 49),
        'total atualizado para 49');
      AssertEquals('Depois', TextoPedido('OBSERVACOES', LId),
        'observacoes alteradas');
      AssertTrue(Abs(DataPedido('DATA_EMISSAO', LId) - LEmissaoAntes) < 0.001,
        'data de emissao preservada');
      AssertTrue(Abs(DataPedido('DATA_ENTREGA', LId) - LEntrega) < 0.001,
        'data de entrega alterada');
      AssertTrue(ContarItensPedido(LId) = 2, 'itens substituidos (2)');
      AssertTrue(ContarGradeDoPedido(LId) = 2, 'grades substituidas (2)');
      AssertTrue(PrimeiroItem(LId) <> LItemAntes, 'itens recriados');

      LDados := LPedido.CarregarPedido(LId);
      AssertTrue(LDados.ClienteId = LCliente2, 'carregado com cliente 2');
      AssertTrue(Length(LDados.Itens) = 2, 'carregados 2 itens');
      if Length(LDados.Itens) = 2 then
      begin
        AssertTrue(QuaseIgual(LDados.Itens[0].Total, 31),
          'item 0 atualizado tem total 31');
        AssertEquals('6102', LDados.Itens[0].Cfop, 'CFOP do item 0 alterado');
        AssertTrue(QuaseIgual(LDados.Itens[1].Quantidade, 2),
          'item 1 com grade tem quantidade 2');
        AssertTrue(QuaseIgual(LDados.Itens[1].Total, 16),
          'item 1 atualizado tem total 16');
        AssertTrue(Length(LDados.Itens[1].Tamanhos) = 2,
          'item 1 mantem grade com 2 tamanhos');
      end;

      AssertTrue(ContarLogOperacao(LId, 'U') = 1, 'auditoria U do pedido');
      AssertTrue(Pos('TOTAL=45',
        DadosLogOperacao(LId, 'U', 'DADOS_ANTERIORES')) > 0,
        'log U anterior com total 45');
      AssertTrue(Pos('SUBTOTAL=44',
        DadosLogOperacao(LId, 'U', 'DADOS_ANTERIORES')) > 0,
        'log U anterior com subtotal 44');
      AssertTrue(Pos('CLIENTE_ID=' + IntToStr(LCliente),
        DadosLogOperacao(LId, 'U', 'DADOS_ANTERIORES')) > 0,
        'log U anterior com cliente antigo');
      AssertTrue(Pos('TOTAL=49',
        DadosLogOperacao(LId, 'U', 'DADOS_NOVOS')) > 0,
        'log U novo com total 49');
      AssertTrue(Pos('ACRESCIMO=6',
        DadosLogOperacao(LId, 'U', 'DADOS_NOVOS')) > 0,
        'log U novo com acrescimo 6');
      AssertTrue(Pos('CLIENTE_ID=' + IntToStr(LCliente2),
        DadosLogOperacao(LId, 'U', 'DADOS_NOVOS')) > 0,
        'log U novo com cliente novo');

      { pedido aprovado ('A') também pode ser atualizado e mantém o status }
      LPedA := InserirPedidoStatus(LSessao.EmpresaId, LCliente,
        NovoNumeroF5('F5'), 'A');
      AssertTrue(LPedido.AtualizarPedido(LPedA, LCliente, LItens2, 0, 0, 0,
        'Aprovado', 0, 0), 'atualizar pedido aprovado retorna true');
      AssertEquals('A', TextoPedido('STATUS', LPedA),
        'status aprovado preservado');
      AssertTrue(ContarItensPedido(LPedA) = 2,
        'itens do pedido aprovado gravados');

      { status fora de P/A não podem ser atualizados }
      for I := Low(STATUS_BLOQUEADOS) to High(STATUS_BLOQUEADOS) do
      begin
        LStatus := STATUS_BLOQUEADOS[I];
        LIdBloq := InserirPedidoStatus(LSessao.EmpresaId, LCliente,
          NovoNumeroF5('F5'), LStatus);
        AssertTrue(AtualizarFalhou(LIdBloq, LCliente, LItens2, 0, 'x'),
          'status ' + LStatus + ' deve bloquear atualizacao');
        AssertEquals(LStatus, TextoPedido('STATUS', LIdBloq),
          'status ' + LStatus + ' preservado');
        AssertTrue(ContarItensPedido(LIdBloq) = 0,
          'status ' + LStatus + ' nao gravou itens');
        AssertTrue(ContarLogOperacao(LIdBloq, 'U') = 0,
          'status ' + LStatus + ' nao auditou U');
      end;

      SetLength(LItensUm, 1);
      LItensUm[0] := ItemSimples(LProdutoA, 1, 10, 0, '5102');

      { mapa de produção ativo bloqueia; concluído libera }
      LPedMapa := LPedido.SalvarPedido(LCliente, NovoNumeroF5('F5'),
        LItensUm, 0, 0, 0, 'Mapa', 'P');
      LMapaId := InserirMapaStatus(LPedMapa, 'ABERTO');
      AssertTrue(AtualizarFalhou(LPedMapa, LCliente2, LItens2, 0, 'Novo'),
        'mapa ativo deve bloquear atualizacao');
      LDados := LPedido.CarregarPedido(LPedMapa);
      AssertTrue(LDados.ClienteId = LCliente,
        'cliente preservado apos bloqueio por mapa');
      AssertTrue(Length(LDados.Itens) = 1,
        'itens preservados apos bloqueio por mapa');
      AssertEquals('Mapa', Trim(LDados.Observacoes),
        'observacoes preservadas apos bloqueio por mapa');
      AssertTrue(ContarLogOperacao(LPedMapa, 'U') = 0,
        'bloqueio por mapa nao audita U');
      AlterarMapaStatusDireto(LMapaId, 'CONCLUIDO');
      AssertTrue(LPedido.AtualizarPedido(LPedMapa, LCliente2, LItens2, 0, 0,
        0, 'Mapa ok', 0, 0), 'mapa concluido nao bloqueia atualizacao');
      AssertTrue(InteiroPedido('CLIENTE_ID', LPedMapa) = LCliente2,
        'pedido atualizado apos concluir mapa');

      { nota de saída ativa bloqueia; cancelada libera }
      LPedNota := LPedido.SalvarPedido(LCliente, NovoNumeroF5('F5'),
        LItensUm, 0, 0, 0, 'Nota', 'P');
      LNotaId := InserirNotaStatus(LPedNota, LCliente, 'A');
      AssertTrue(AtualizarFalhou(LPedNota, LCliente2, LItens2, 0, 'Novo'),
        'nota ativa deve bloquear atualizacao');
      AssertTrue(ContarItensPedido(LPedNota) = 1,
        'itens preservados apos bloqueio por nota');
      AssertTrue(ContarLogOperacao(LPedNota, 'U') = 0,
        'bloqueio por nota nao audita U');
      AlterarNotaStatusDireto(LNotaId, 'C');
      AssertTrue(LPedido.AtualizarPedido(LPedNota, LCliente2, LItens2, 0, 0,
        0, 'Nota ok', 0, 0), 'nota cancelada nao bloqueia atualizacao');
      AssertEquals('Nota ok', TextoPedido('OBSERVACOES', LPedNota),
        'pedido atualizado apos cancelar nota');

      { validações de entrada, isolamento e auditoria }
      LIdBloq := InserirPedidoDireto(LSessao.EmpresaId, LCliente,
        NovoNumeroF5('F5'));
      LItensVazio := nil;
      SetLength(LItensBad, 1);
      LItensBad[0] := ItemSimples(LProdutoOutraEmpresa, 1, 10, 0, '5102');
      AssertTrue(AtualizarFalhou(LIdBloq, LClienteInativo, LItens2, 0, 'x'),
        'cliente inativo recusado na atualizacao');
      AssertTrue(AtualizarFalhou(LIdBloq, LClienteFornecedor, LItens2, 0, 'x'),
        'fornecedor recusado na atualizacao');
      AssertTrue(AtualizarFalhou(LIdBloq, LClienteOutraEmpresa, LItens2, 0, 'x'),
        'cliente de outra empresa recusado na atualizacao');
      AssertTrue(AtualizarFalhou(LIdBloq, LCliente, LItensVazio, 0, 'x'),
        'pedido sem itens recusado na atualizacao');
      AssertTrue(AtualizarFalhou(LIdBloq, LCliente, LItensBad, 0, 'x'),
        'produto de outra empresa recusado na atualizacao');
      AssertTrue(AtualizarFalhou(LIdBloq, LCliente, LItens2, -1, 'x'),
        'desconto negativo recusado na atualizacao');
      AssertTrue(AtualizarFalhou(LIdBloq, LCliente, LItens2, 0, 'x', -1),
        'acrescimo negativo recusado na atualizacao');
      AssertTrue(AtualizarFalhou(LIdBloq, LCliente, LItens2, 0,
        StringOfChar('x', 256)), 'observacoes longas recusadas na atualizacao');
      AssertTrue(AtualizarFalhou(0, LCliente, LItens2, 0, 'x'),
        'pedido 0 recusado na atualizacao');
      AssertTrue(AtualizarFalhou(999999999, LCliente, LItens2, 0, 'x'),
        'pedido inexistente recusado na atualizacao');
      LIdOutra := InserirPedidoStatus(999999, LClienteOutraEmpresa,
        NovoNumeroF5('F5'), 'P');
      AssertTrue(AtualizarFalhou(LIdOutra, LCliente, LItens2, 0, 'x'),
        'pedido de outra empresa recusado na atualizacao');
      AssertTrue(ContarItensPedido(LIdBloq) = 0,
        'nenhuma atualizacao invalida gravou itens');
      AssertTrue(ContarLogOperacao(LIdBloq, 'U') = 0,
        'nenhuma atualizacao invalida auditou U');

      ASuite.AddResult('TestPedidoAtualizar', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoAtualizar', False, E.Message);
    end;
  end;

  procedure TestAlterarStatus;
  const
    CAMINHO: array[0..4] of string = ('A', 'E', 'D', 'F', 'C');
  var
    LId, LId2, LIdOutra, LPedMapa, LPedNota, LMapaId, LNotaId: Int64;
    I: Integer;
    LAnterior, LNovo: string;
  begin
    try
      { caminho completo P -> A -> E -> D -> F -> C }
      LAnterior := PEDIDO_STATUS_PENDENTE;
      LId := InserirPedidoStatus(LSessao.EmpresaId, LCliente,
        NovoNumeroF5('F5'), LAnterior);
      for I := Low(CAMINHO) to High(CAMINHO) do
      begin
        LNovo := CAMINHO[I];
        AssertTrue(LPedido.AlterarStatus(LId, LNovo),
          'transicao ' + LAnterior + ' -> ' + LNovo + ' retorna true');
        AssertEquals(LNovo, TextoPedido('STATUS', LId),
          'status apos transicao para ' + LNovo);
        AssertTrue(ContarLogOperacao(LId, 'STATUS') = I + 1,
          'auditoria STATUS apos ' + LNovo);
        AssertEquals('STATUS=' + LAnterior,
          DadosLogOperacao(LId, 'STATUS', 'DADOS_ANTERIORES'),
          'log anterior da transicao ' + LAnterior);
        AssertEquals('STATUS=' + LNovo,
          DadosLogOperacao(LId, 'STATUS', 'DADOS_NOVOS'),
          'log novo da transicao ' + LNovo);
        LAnterior := LNovo;
      end;

      { repetir o mesmo status é no-op (true, sem auditoria) }
      AssertTrue(LPedido.AlterarStatus(LId, 'C'),
        'mesmo status cancelado retorna true');
      AssertTrue(ContarLogOperacao(LId, 'STATUS') = 5,
        'mesmo status cancelado nao audita');
      LId2 := InserirPedidoStatus(LSessao.EmpresaId, LCliente,
        NovoNumeroF5('F5'), 'P');
      AssertTrue(LPedido.AlterarStatus(LId2, 'P'),
        'mesmo status pendente retorna true');
      AssertEquals('P', TextoPedido('STATUS', LId2),
        'status pendente mantido no no-op');
      AssertTrue(ContarLogOperacao(LId2, 'STATUS') = 0,
        'no-op pendente nao audita');

      { status inválido, transição inválida e isolamento de empresa }
      AssertTrue(AlterarStatusFalhou(LId2, 'X'), 'codigo X recusado');
      AssertTrue(AlterarStatusFalhou(LId2, ''), 'codigo vazio recusado');
      AssertTrue(AlterarStatusFalhou(LId2, 'O'), 'codigo O recusado');
      AssertTrue(AlterarStatusFalhou(LId2, 'D'),
        'transicao P -> D deve ser recusada');
      AssertEquals('P', TextoPedido('STATUS', LId2),
        'status permanece P apos recusas');
      AssertTrue(ContarLogOperacao(LId2, 'STATUS') = 0,
        'recusas de status nao auditam');
      AssertTrue(AlterarStatusFalhou(0, 'A'), 'pedido 0 recusado');
      AssertTrue(AlterarStatusFalhou(999999999, 'A'),
        'pedido inexistente recusado');
      LIdOutra := InserirPedidoStatus(999999, LClienteOutraEmpresa,
        NovoNumeroF5('F5'), 'P');
      AssertTrue(AlterarStatusFalhou(LIdOutra, 'A'),
        'pedido de outra empresa recusado');
      AssertEquals('P', TextoPedido('STATUS', LIdOutra),
        'pedido de outra empresa permanece P');

      { cancelar bloqueia com mapa ativo e libera após cancelar o mapa }
      LPedMapa := InserirPedidoStatus(LSessao.EmpresaId, LCliente,
        NovoNumeroF5('F5'), 'P');
      LMapaId := InserirMapaStatus(LPedMapa, 'EM_PRODUCAO');
      AssertTrue(AlterarStatusFalhou(LPedMapa, 'C'),
        'cancelar com mapa ativo deve falhar');
      AssertEquals('P', TextoPedido('STATUS', LPedMapa),
        'status P mantido com mapa ativo');
      AssertTrue(ContarLogOperacao(LPedMapa, 'STATUS') = 0,
        'cancelamento bloqueado por mapa nao audita');
      AlterarMapaStatusDireto(LMapaId, 'CANCELADO');
      AssertTrue(LPedido.AlterarStatus(LPedMapa, 'C'),
        'cancelar apos cancelar o mapa');
      AssertEquals('C', TextoPedido('STATUS', LPedMapa),
        'pedido cancelado com mapa cancelado');
      AssertTrue(ContarLogOperacao(LPedMapa, 'STATUS') = 1,
        'cancelamento efetivo auditado');

      { cancelar bloqueia com nota ativa e libera após cancelar a nota }
      LPedNota := InserirPedidoStatus(LSessao.EmpresaId, LCliente,
        NovoNumeroF5('F5'), 'P');
      LNotaId := InserirNotaStatus(LPedNota, LCliente, 'A');
      AssertTrue(AlterarStatusFalhou(LPedNota, 'C'),
        'cancelar com nota ativa deve falhar');
      AssertEquals('P', TextoPedido('STATUS', LPedNota),
        'status P mantido com nota ativa');
      AssertTrue(ContarLogOperacao(LPedNota, 'STATUS') = 0,
        'cancelamento bloqueado por nota nao audita');
      AlterarNotaStatusDireto(LNotaId, 'C');
      AssertTrue(LPedido.AlterarStatus(LPedNota, 'C'),
        'cancelar apos cancelar a nota');
      AssertEquals('C', TextoPedido('STATUS', LPedNota),
        'pedido cancelado com nota cancelada');
      AssertTrue(ContarLogOperacao(LPedNota, 'STATUS') = 1,
        'cancelamento com nota cancelada auditado');

      ASuite.AddResult('TestPedidoAlterarStatus', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoAlterarStatus', False, E.Message);
    end;
  end;

  procedure TestExcluirPedido;
  const
    STATUS_BLOQUEADOS: array[0..3] of string = ('E', 'D', 'F', 'O');
  var
    LItens: TItensPedidoEntrada;
    LId, LId2, LPedMapa, LPedNota, LPedCaixa, LPedFin, LPedPag,
      LLinkId, LIdOutra: Int64;
    LNumero: string;
    I: Integer;
  begin
    try
      { exclusão efetiva de pendente com itens e grade }
      LNumero := NovoNumeroF5('F5');
      SetLength(LItens, 2);
      LItens[0] := ItemSimples(LProdutoA, 1, 10, 0, '5102');
      LItens[1] := ItemComGrade(LProdutoB, 4, 2, 1);
      LItens[1].Quantidade := 3;
      LId := LPedido.SalvarPedido(LCliente, LNumero, LItens, 0, 0, 0,
        'Excluir', 'P');
      AssertTrue(ContarItensPedido(LId) = 2,
        'pedido tem 2 itens antes da exclusao');
      AssertTrue(ContarGradeDoPedido(LId) = 2,
        'pedido tem 2 grades antes da exclusao');
      AssertTrue(LPedido.ExcluirPedido(LId),
        'excluir pedido pendente retorna true');
      AssertFalse(PedidoExiste(LId), 'cabecalho do pedido removido');
      AssertTrue(ContarItensPedido(LId) = 0, 'itens do pedido removidos');
      AssertTrue(ContarGradeDoPedido(LId) = 0, 'grades do pedido removidas');
      AssertTrue(ContarLogOperacao(LId, 'D') = 1, 'auditoria D da exclusao');
      AssertTrue(Pos('NUMERO=' + LNumero,
        DadosLogOperacao(LId, 'D', 'DADOS_ANTERIORES')) > 0,
        'log D com numero');
      AssertTrue(Pos('CLIENTE_ID=' + IntToStr(LCliente),
        DadosLogOperacao(LId, 'D', 'DADOS_ANTERIORES')) > 0,
        'log D com cliente');
      AssertTrue(Pos('STATUS=P',
        DadosLogOperacao(LId, 'D', 'DADOS_ANTERIORES')) > 0,
        'log D com status');
      AssertTrue(Pos('TOTAL=22',
        DadosLogOperacao(LId, 'D', 'DADOS_ANTERIORES')) > 0,
        'log D com total');

      { aprovado e cancelado também podem ser excluídos }
      LId2 := InserirPedidoStatus(LSessao.EmpresaId, LCliente,
        NovoNumeroF5('F5'), 'A');
      AssertTrue(LPedido.ExcluirPedido(LId2), 'excluir pedido aprovado');
      AssertFalse(PedidoExiste(LId2), 'pedido aprovado removido');
      LId2 := InserirPedidoStatus(LSessao.EmpresaId, LCliente,
        NovoNumeroF5('F5'), 'P');
      AssertTrue(LPedido.AlterarStatus(LId2, 'C'),
        'cancelar pedido antes de excluir');
      AssertTrue(LPedido.ExcluirPedido(LId2), 'excluir pedido cancelado');
      AssertFalse(PedidoExiste(LId2), 'pedido cancelado removido');

      { status E, D, F e O não podem ser excluídos }
      for I := Low(STATUS_BLOQUEADOS) to High(STATUS_BLOQUEADOS) do
      begin
        LId2 := InserirPedidoStatus(LSessao.EmpresaId, LCliente,
          NovoNumeroF5('F5'), STATUS_BLOQUEADOS[I]);
        AssertTrue(ExcluirFalhou(LId2),
          'status ' + STATUS_BLOQUEADOS[I] + ' deve bloquear exclusao');
        AssertTrue(PedidoExiste(LId2),
          'pedido ' + STATUS_BLOQUEADOS[I] + ' permanece');
      end;

      { cada vínculo bloqueia a exclusão até ser removido }
      LPedMapa := InserirPedidoStatus(LSessao.EmpresaId, LCliente,
        NovoNumeroF5('F5'), 'P');
      LLinkId := InserirMapaStatus(LPedMapa, 'ABERTO');
      AssertTrue(ExcluirFalhou(LPedMapa), 'mapa deve bloquear exclusao');
      AssertTrue(PedidoExiste(LPedMapa), 'pedido com mapa permanece');
      DeletarPorId('MAPA_PRODUCAO', LLinkId);
      AssertTrue(LPedido.ExcluirPedido(LPedMapa),
        'excluir apos remover mapa');

      LPedNota := InserirPedidoStatus(LSessao.EmpresaId, LCliente,
        NovoNumeroF5('F5'), 'P');
      LLinkId := InserirNotaStatus(LPedNota, LCliente, 'A');
      AssertTrue(ExcluirFalhou(LPedNota), 'nota deve bloquear exclusao');
      AssertTrue(PedidoExiste(LPedNota), 'pedido com nota permanece');
      DeletarPorId('NOTA_SAIDA', LLinkId);
      AssertTrue(LPedido.ExcluirPedido(LPedNota),
        'excluir apos remover nota');

      LPedCaixa := InserirPedidoStatus(LSessao.EmpresaId, LCliente,
        NovoNumeroF5('F5'), 'P');
      LLinkId := InserirMovimentoCaixaF5(LPedCaixa);
      AssertTrue(ExcluirFalhou(LPedCaixa),
        'movimento de caixa deve bloquear exclusao');
      AssertTrue(PedidoExiste(LPedCaixa), 'pedido com caixa permanece');
      DeletarPorId('MOVIMENTO_CAIXA', LLinkId);
      AssertTrue(LPedido.ExcluirPedido(LPedCaixa),
        'excluir apos remover movimento de caixa');

      LPedFin := InserirPedidoStatus(LSessao.EmpresaId, LCliente,
        NovoNumeroF5('F5'), 'P');
      LLinkId := InserirFinanceiroF5(LPedFin);
      AssertTrue(ExcluirFalhou(LPedFin), 'financeiro deve bloquear exclusao');
      AssertTrue(PedidoExiste(LPedFin), 'pedido com financeiro permanece');
      DeletarPorId('FINANCEIRO', LLinkId);
      AssertTrue(LPedido.ExcluirPedido(LPedFin),
        'excluir apos remover financeiro');

      LPedPag := InserirPedidoStatus(LSessao.EmpresaId, LCliente,
        NovoNumeroF5('F5'), 'P');
      LLinkId := InserirPagamentoF5(LPedPag);
      AssertTrue(ExcluirFalhou(LPedPag), 'pagamento deve bloquear exclusao');
      AssertTrue(PedidoExiste(LPedPag), 'pedido com pagamento permanece');
      DeletarPorId('PAGAMENTO', LLinkId);
      AssertTrue(LPedido.ExcluirPedido(LPedPag),
        'excluir apos remover pagamento');

      { pedido inválido, inexistente ou de outra empresa }
      AssertTrue(ExcluirFalhou(0), 'pedido 0 recusado na exclusao');
      AssertTrue(ExcluirFalhou(999999999),
        'pedido inexistente recusado na exclusao');
      LIdOutra := InserirPedidoStatus(999999, LClienteOutraEmpresa,
        NovoNumeroF5('F5'), 'P');
      AssertTrue(ExcluirFalhou(LIdOutra),
        'pedido de outra empresa recusado na exclusao');
      AssertTrue(PedidoExiste(LIdOutra),
        'pedido de outra empresa permanece apos recusa');

      ASuite.AddResult('TestPedidoExcluir', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestPedidoExcluir', False, E.Message);
    end;
  end;

  // ------------------------------------------------------------------
  // Limpeza
  // ------------------------------------------------------------------

  procedure ExecSufixo(const ASQL: string);
  begin
    LQuery.Close;
    LQuery.SQL.Text := ASQL;
    LQuery.ParamByName('P1').AsString := LSufixo;
    LQuery.ExecSQL;
    LConexao.Confirmar;
  end;

  procedure LimparSobraPorSufixo;
  begin
    { vínculos criados pelos testes de F5 (mapa/nota/caixa/financeiro/
      pagamento) precisam sair antes do pedido; mapas e notas podem ter
      itens/grade que também precisam ser removidos antes }
    try
      ExecSufixo(
        'DELETE FROM MAPA_PRODUCAO_ITEM_GRADE WHERE MAPA_PRODUCAO_ITEM_ID IN (' +
        '  SELECT I.ID FROM MAPA_PRODUCAO_ITEM I ' +
        '  JOIN MAPA_PRODUCAO M ON M.ID = I.MAPA_PRODUCAO_ID ' +
        '  JOIN PEDIDO_VENDA P ON P.ID = M.PEDIDO_VENDA_ID ' +
        '  JOIN PESSOA C ON C.ID = P.CLIENTE_ID ' +
        '  WHERE C.NOME CONTAINING :P1)');
    except
    end;
    try
      ExecSufixo(
        'DELETE FROM MAPA_PRODUCAO_ITEM WHERE MAPA_PRODUCAO_ID IN (' +
        '  SELECT M.ID FROM MAPA_PRODUCAO M ' +
        '  JOIN PEDIDO_VENDA P ON P.ID = M.PEDIDO_VENDA_ID ' +
        '  JOIN PESSOA C ON C.ID = P.CLIENTE_ID ' +
        '  WHERE C.NOME CONTAINING :P1)');
    except
    end;
    try
      ExecSufixo(
        'DELETE FROM MAPA_PRODUCAO WHERE PEDIDO_VENDA_ID IN (' +
        '  SELECT P.ID FROM PEDIDO_VENDA P ' +
        '  JOIN PESSOA C ON C.ID = P.CLIENTE_ID ' +
        '  WHERE C.NOME CONTAINING :P1)');
    except
    end;
    try
      ExecSufixo(
        'DELETE FROM NOTA_SAIDA_ITEM WHERE NOTA_SAIDA_ID IN (' +
        '  SELECT N.ID FROM NOTA_SAIDA N ' +
        '  JOIN PEDIDO_VENDA P ON P.ID = N.PEDIDO_VENDA_ID ' +
        '  JOIN PESSOA C ON C.ID = P.CLIENTE_ID ' +
        '  WHERE C.NOME CONTAINING :P1)');
    except
    end;
    try
      ExecSufixo(
        'DELETE FROM NOTA_SAIDA WHERE PEDIDO_VENDA_ID IN (' +
        '  SELECT P.ID FROM PEDIDO_VENDA P ' +
        '  JOIN PESSOA C ON C.ID = P.CLIENTE_ID ' +
        '  WHERE C.NOME CONTAINING :P1)');
    except
    end;
    try
      ExecSufixo(
        'DELETE FROM PAGAMENTO WHERE PEDIDO_VENDA_ID IN (' +
        '  SELECT P.ID FROM PEDIDO_VENDA P ' +
        '  JOIN PESSOA C ON C.ID = P.CLIENTE_ID ' +
        '  WHERE C.NOME CONTAINING :P1)');
    except
    end;
    try
      ExecSufixo(
        'DELETE FROM FINANCEIRO WHERE PEDIDO_VENDA_ID IN (' +
        '  SELECT P.ID FROM PEDIDO_VENDA P ' +
        '  JOIN PESSOA C ON C.ID = P.CLIENTE_ID ' +
        '  WHERE C.NOME CONTAINING :P1)');
    except
    end;
    try
      ExecSufixo(
        'DELETE FROM MOVIMENTO_CAIXA WHERE PEDIDO_VENDA_ID IN (' +
        '  SELECT P.ID FROM PEDIDO_VENDA P ' +
        '  JOIN PESSOA C ON C.ID = P.CLIENTE_ID ' +
        '  WHERE C.NOME CONTAINING :P1)');
    except
    end;
    try
      ExecSufixo(
        'DELETE FROM ITEM_PEDIDO_GRADE WHERE ITEM_PEDIDO_ID IN (' +
        '  SELECT I.ID FROM ITEM_PEDIDO I ' +
        '  JOIN PEDIDO_VENDA P ON P.ID = I.PEDIDO_VENDA_ID ' +
        '  JOIN PESSOA C ON C.ID = P.CLIENTE_ID ' +
        '  WHERE C.NOME CONTAINING :P1)');
    except
    end;
    try
      ExecSufixo(
        'DELETE FROM ITEM_PEDIDO WHERE PEDIDO_VENDA_ID IN (' +
        '  SELECT P.ID FROM PEDIDO_VENDA P ' +
        '  JOIN PESSOA C ON C.ID = P.CLIENTE_ID ' +
        '  WHERE C.NOME CONTAINING :P1)');
    except
    end;
    try
      ExecSufixo(
        'DELETE FROM PEDIDO_VENDA WHERE CLIENTE_ID IN (' +
        '  SELECT ID FROM PESSOA WHERE NOME CONTAINING :P1)');
    except
    end;
    try
      ExecSufixo('DELETE FROM PRODUTO WHERE DESCRICAO CONTAINING :P1');
    except
    end;
    try
      ExecSufixo('DELETE FROM PESSOA WHERE NOME CONTAINING :P1');
    except
    end;
    try
      LQuery.Close;
      LQuery.SQL.Text := 'DELETE FROM LOG_SISTEMA WHERE ID > :TOPO';
      LQuery.ParamByName('TOPO').AsLargeInt := LTopoLog;
      LQuery.ExecSQL;
      LConexao.Confirmar;
    except
    end;
  end;

begin
  LConexao := TConexao.GetInstance;
  LSessao := TSessao.GetInstance;
  LQuery := TSQLQuery.Create(nil);
  LPedido := TPedidoVendaService.Create;
  LSufixo := FormatDateTime('yyyymmddhhnnsszzz', Now);
  LSeq := 0;
  try
    LQuery.DataBase := LConexao.Connection;
    LQuery.Transaction := LConexao.Transaction;

    LTopoLog := 0;
    LQuery.Close;
    LQuery.SQL.Text := 'SELECT FIRST 1 ID FROM LOG_SISTEMA ORDER BY ID DESC';
    LQuery.Open;
    if not LQuery.IsEmpty then
      LTopoLog := LQuery.FieldByName('ID').AsLargeInt;
    LQuery.Close;

    WriteLn('========================================');
    WriteLn('EXECUTANDO TESTES DE PEDIDO DE VENDA');
    WriteLn('========================================');

    LCliente := CriarPessoa(NovoNome('CLIENTE PEDIDO'), 'C', 'A',
      LSessao.EmpresaId);
    LCliente2 := CriarPessoa(NovoNome('CLIENTE PEDIDO 2'), 'C', 'A',
      LSessao.EmpresaId);
    LClienteInativo := CriarPessoa(NovoNome('CLIENTE INATIVO'), 'C', 'I',
      LSessao.EmpresaId);
    LClienteFornecedor := CriarPessoa(NovoNome('FORNECEDOR PEDIDO'), 'F',
      'A', LSessao.EmpresaId);
    LClienteOutraEmpresa := CriarPessoa(NovoNome('CLIENTE OUTRA EMPRESA'),
      'C', 'A', 999999);
    LProdutoA := CriarProduto(NovoNome('PRODUTO PEDIDO A'),
      LSessao.EmpresaId);
    LProdutoB := CriarProduto(NovoNome('PRODUTO PEDIDO B'),
      LSessao.EmpresaId);
    LProdutoOutraEmpresa := CriarProduto(NovoNome('PRODUTO PEDIDO OUTRA'),
      999999);

    TestTotais;
    TestTotaisDosItensNoService;
    TestSalvarPedidoCompleto;
    TestNumeroAutomatico;
    TestProximoNumeroIgnoraTexto;
    TestProximoNumeroPorEmpresa;
    TestSalvarPedidoComGrade;
    TestSalvarPedidoMultiplosItens;
    TestSalvarPedidoComAcrescimo;
    TestSalvarPedidoAcrescimoComGrade;
    TestSalvarPedidoDescontoMaior;
    TestSalvarPedidoDataEntrega;
    TestSalvarPedidoSemFormaCondicao;
    TestSalvarPedidoStatus;
    TestRecusarClienteInativo;
    TestRecusarClienteInexistente;
    TestRecusarClienteFornecedor;
    TestRecusarSemItens;
    TestRecusarProdutoInvalido;
    TestRecusarProdutoOutraEmpresa;
    TestRecusarQuantidadeInvalida;
    TestRecusarValoresNegativos;
    TestRecusarCfopLongo;
    TestRecusarObservacoesLongas;
    TestRecusarNumeroLongo;
    TestRecusarStatusInvalido;
    TestQuantidadeItensInexistente;
    TestCarregarPedido;
    TestAtualizarPedido;
    TestAlterarStatus;
    TestExcluirPedido;
  finally
    LimparSobraPorSufixo;
    LPedido.Free;
    LQuery.Free;
  end;
end;

end.

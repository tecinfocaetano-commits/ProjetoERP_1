unit uPedidoVendaService;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Service de pedido de venda
  ------------------------------------------------------------
  Regras que antes estavam dentro de uFrmPedidoVenda:

    - numeração: maior NUMERO numérico da empresa da sessão + 1
      (valores não numéricos, como "PV-TESTE-5", são ignorados);
    - item: total = quantidade * valor unitário - desconto + acréscimo,
      nunca negativo; quando o item tem grade, a quantidade passa a ser
      a soma das quantidades por tamanho;
    - pedido: subtotal = soma dos itens, total = subtotal - desconto
      + acréscimo (nunca negativo);
    - gravação: cliente ativo do tipo 'C' da empresa, pelo menos um
      item, produto da empresa, quantidade > 0, valor unitário,
      desconto e acréscimo não negativos, CFOP até 5 caracteres,
      observações até 255; cabeçalho (ACRESCIMO) e itens (ACRESCIMO)
      na MESMA transação, com a grade efetiva de cada item
      (ITEM_PEDIDO_GRADE) e auditoria INSERT;
    - status 'P' por padrão (pedido pendente), como a tela já fazia.

  F5 desktop (ciclo de vida do pedido):
    - CarregarPedido: cabeçalho + itens + grade efetiva da empresa;
    - AtualizarPedido: somente pendente ('P') ou aprovado ('A'), sem
      mapa ativo/nota de saída; substitui itens/grade e preserva
      NUMERO, DATA_EMISSAO e STATUS, com auditoria 'U';
    - AlterarStatus: valida a máquina de estados de uPedidoStatus,
      empresa e vínculos (mapa ativo/nota impedem cancelar), com
      auditoria 'STATUS';
    - ExcluirPedido: somente pendente/aprovado/cancelado e sem
      vínculos (mapa, nota, caixa, financeiro, pagamento), removendo
      itens e grades na mesma transação, com auditoria 'D'.

  Diferente da tela antiga, a numeração é por empresa e o
  PRECO_UNITARIO também é gravado no item (a tela deixava nulo).
  ============================================================ }

interface

uses
  Classes, SysUtils, SQLDB, uConexao, uGrade, uGradeService;

type
  { Item informado para a gravação do pedido. Tamanhos é opcional:
    quando preenchido, a quantidade do item é a soma das quantidades
    por tamanho. }
  TItemPedidoEntrada = record
    ProdutoId: Int64;
    Quantidade: Double;
    ValorUnitario: Double;
    Desconto: Double;
    Acrescimo: Double;
    Cfop: string;
    Tamanhos: TGradeTamanhos;
  end;
  TItensPedidoEntrada = array of TItemPedidoEntrada;

  { F5 desktop: item carregado do banco para edição/detalhe. }
  TItemPedidoCarregado = record
    ProdutoId: Int64;
    Descricao: string;
    Quantidade: Double;
    ValorUnitario: Double;
    Desconto: Double;
    Acrescimo: Double;
    Total: Double;
    Cfop: string;
    Tamanhos: TGradeTamanhos;
  end;
  TItensPedidoCarregado = array of TItemPedidoCarregado;

  { F5 desktop: cabeçalho + itens de um pedido salvo. }
  TPedidoVendaCarregado = record
    Id: Int64;
    Numero: string;
    ClienteId: Int64;
    ClienteNome: string;
    Status: string;
    Subtotal: Double;
    Desconto: Double;
    Acrescimo: Double;
    Total: Double;
    FormaPagamentoId: Int64;
    CondicaoPagamentoId: Int64;
    DataEmissao: TDateTime;
    DataEntrega: TDateTime;
    Observacoes: string;
    Itens: TItensPedidoCarregado;
  end;

  { TPedidoVendaService }
  TPedidoVendaService = class
  private
    FConexao: TConexao;
    FGrade: TGradeService;

    procedure ValidarItens(const AItens: TItensPedidoEntrada);
    function ClienteValido(AClienteId: Int64): Boolean;
    function ProdutoDaEmpresa(AProdutoId: Int64): Boolean;
    function ResolverNumero(const ANumero: string): string;
    procedure InserirItens(APedidoId: Int64;
      const AItens: TItensPedidoEntrada);
    function PedidoDaEmpresa(APedidoId: Int64; out AStatus: string): Boolean;
    function TemMapaAtivo(APedidoId: Int64): Boolean;
    function TemNotaAtiva(APedidoId: Int64): Boolean;
    function PrimeiroVinculoPedido(APedidoId: Int64): string;
  public
    constructor Create;
    destructor Destroy; override;

    { Maior número numérico da empresa + 1; ignora textos. }
    function ProximoNumero: Integer;

    { Subtotal e total a partir dos itens informados. }
    function SubtotalDosItens(const AItens: TItensPedidoEntrada): Double;
    function TotalDoPedido(const AItens: TItensPedidoEntrada;
      ADesconto: Double; AAcrescimo: Double = 0): Double;

    { Grava cabeçalho e itens (com grade) na mesma transação e
      devolve o ID do pedido. ANumero vazio ou '0' usa ProximoNumero. }
    function SalvarPedido(AClienteId: Int64; const ANumero: string;
      const AItens: TItensPedidoEntrada; ADesconto: Double;
      AFormaPagamentoId: Int64 = 0; ACondicaoPagamentoId: Int64 = 0;
      const AObservacoes: string = ''; const AStatus: string = 'P';
      ADataEntrega: TDateTime = 0; AAcrescimo: Double = 0): Int64;

    { F5 desktop: carrega cabeçalho, itens e grade efetiva de um pedido
      da empresa da sessão. Pedido inexistente/outra empresa é recusado. }
    function CarregarPedido(APedidoId: Int64): TPedidoVendaCarregado;

    { F5 desktop: altera pedido pendente/aprovado (sem mapa ativo/nota),
      substituindo itens/grade e preservando NUMERO, DATA_EMISSAO e STATUS. }
    function AtualizarPedido(APedidoId, AClienteId: Int64;
      const AItens: TItensPedidoEntrada; ADesconto: Double;
      AFormaPagamentoId: Int64 = 0; ACondicaoPagamentoId: Int64 = 0;
      const AObservacoes: string = ''; ADataEntrega: TDateTime = 0;
      AAcrescimo: Double = 0): Boolean;

    { F5 desktop: altera o status validando transição (uPedidoStatus),
      empresa e vínculos (mapa ativo/nota impedem cancelar). }
    function AlterarStatus(APedidoId: Int64;
      const ANovoStatus: string): Boolean;

    { F5 desktop: exclui pedido pendente/aprovado/cancelado sem vínculos. }
    function ExcluirPedido(APedidoId: Int64): Boolean;

    { Quantidade de itens do pedido. }
    function QuantidadeItens(APedidoId: Int64): Integer;
  end;

{ Total de um item: quantidade * valor unitário - desconto + acréscimo,
  nunca negativo. Exportado para a tela usar a mesma regra no grid. }
function TotalItemPedido(AQuantidade, AValorUnitario,
  ADesconto: Double; AAcrescimo: Double = 0): Double;

{ Total do pedido: subtotal - desconto + acréscimo, nunca negativo. }
function TotalDoPedidoVenda(ASubtotal, ADesconto: Double;
  AAcrescimo: Double = 0): Double;

implementation

uses
  uSessao, uAuditoria, uPedidoStatus;

const
  TAMANHO_NUMERO = 20;
  TAMANHO_CFOP = 5;
  TAMANHO_OBSERVACOES = 255;
  CFOP_PADRAO = '5102';

function TotalItemPedido(AQuantidade, AValorUnitario,
  ADesconto: Double; AAcrescimo: Double): Double;
begin
  Result := (AQuantidade * AValorUnitario) - ADesconto + AAcrescimo;
  if Result < 0 then
    Result := 0;
end;

function TotalDoPedidoVenda(ASubtotal, ADesconto: Double;
  AAcrescimo: Double): Double;
begin
  Result := ASubtotal - ADesconto + AAcrescimo;
  if Result < 0 then
    Result := 0;
end;

constructor TPedidoVendaService.Create;
begin
  inherited Create;
  FConexao := TConexao.GetInstance;
  FGrade := TGradeService.Create;
end;

destructor TPedidoVendaService.Destroy;
begin
  FGrade.Free;
  inherited Destroy;
end;

function TPedidoVendaService.ProximoNumero: Integer;
var
  LQuery: TSQLQuery;
  LNum, LMax: Integer;
begin
  LMax := 0;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    { NUMERO é VARCHAR: valores como "PV-TESTE-5" são ignorados }
    LQuery.SQL.Text :=
      'SELECT NUMERO FROM PEDIDO_VENDA WHERE EMPRESA_ID = :EMP';
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.Open;
    while not LQuery.EOF do
    begin
      LNum := StrToIntDef(Trim(LQuery.FieldByName('NUMERO').AsString), 0);
      if LNum > LMax then
        LMax := LNum;
      LQuery.Next;
    end;
  finally
    LQuery.Free;
  end;
  Result := LMax + 1;
end;

function TPedidoVendaService.SubtotalDosItens(
  const AItens: TItensPedidoEntrada): Double;
var
  I: Integer;
  LQtd: Double;
begin
  Result := 0;
  for I := 0 to High(AItens) do
  begin
    LQtd := AItens[I].Quantidade;
    if Length(AItens[I].Tamanhos) > 0 then
      LQtd := SomarQuantidades(AItens[I].Tamanhos);
    Result := Result + TotalItemPedido(LQtd, AItens[I].ValorUnitario,
      AItens[I].Desconto, AItens[I].Acrescimo);
  end;
end;

function TPedidoVendaService.TotalDoPedido(
  const AItens: TItensPedidoEntrada; ADesconto: Double;
  AAcrescimo: Double): Double;
begin
  Result := TotalDoPedidoVenda(SubtotalDosItens(AItens), ADesconto,
    AAcrescimo);
end;

function TPedidoVendaService.ClienteValido(AClienteId: Int64): Boolean;
var
  LQuery: TSQLQuery;
begin
  Result := False;
  if AClienteId <= 0 then
    Exit;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT FIRST 1 ID FROM PESSOA ' +
      'WHERE ID = :ID AND EMPRESA_ID = :EMP AND TIPO = ''C'' AND ATIVO = ''A''';
    LQuery.ParamByName('ID').AsLargeInt := AClienteId;
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.Open;
    Result := not LQuery.IsEmpty;
  finally
    LQuery.Free;
  end;
end;

function TPedidoVendaService.ProdutoDaEmpresa(AProdutoId: Int64): Boolean;
var
  LQuery: TSQLQuery;
begin
  Result := False;
  if AProdutoId <= 0 then
    Exit;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT FIRST 1 ID FROM PRODUTO WHERE ID = :ID AND EMPRESA_ID = :EMP';
    LQuery.ParamByName('ID').AsLargeInt := AProdutoId;
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.Open;
    Result := not LQuery.IsEmpty;
  finally
    LQuery.Free;
  end;
end;

procedure TPedidoVendaService.ValidarItens(
  const AItens: TItensPedidoEntrada);
var
  I, J: Integer;
  LQtd: Double;
begin
  if Length(AItens) = 0 then
    raise Exception.Create('Adicione pelo menos um item ao pedido.');

  for I := 0 to High(AItens) do
  begin
    if AItens[I].ProdutoId <= 0 then
      raise Exception.Create('Selecione um produto para o item.');
    if not ProdutoDaEmpresa(AItens[I].ProdutoId) then
      raise Exception.Create('Produto do item não encontrado.');
    if AItens[I].Quantidade <= 0 then
      raise Exception.Create('A quantidade do item deve ser maior que zero.');
    if AItens[I].ValorUnitario < 0 then
      raise Exception.Create('O valor unitário do item não pode ser negativo.');
    if AItens[I].Desconto < 0 then
      raise Exception.Create('O desconto do item não pode ser negativo.');
    if AItens[I].Acrescimo < 0 then
      raise Exception.Create('O acréscimo do item não pode ser negativo.');
    if Length(AItens[I].Cfop) > TAMANHO_CFOP then
      raise Exception.CreateFmt('O CFOP do item deve ter no máximo %d caracteres.',
        [TAMANHO_CFOP]);

    for J := 0 to High(AItens[I].Tamanhos) do
    begin
      if AItens[I].Tamanhos[J].Quantidade < 0 then
        raise Exception.CreateFmt(
          'Quantidade negativa no tamanho "%s".',
          [Trim(AItens[I].Tamanhos[J].Tamanho)]);
      if Length(Trim(AItens[I].Tamanhos[J].Tamanho)) > 10 then
        raise Exception.CreateFmt(
          'O tamanho "%s" tem mais de 10 caracteres.',
          [Trim(AItens[I].Tamanhos[J].Tamanho)]);
    end;

    if Length(AItens[I].Tamanhos) > 0 then
    begin
      LQtd := SomarQuantidades(AItens[I].Tamanhos);
      if LQtd <= 0 then
        raise Exception.Create(
          'A soma das quantidades da grade deve ser maior que zero.');
    end;
  end;
end;

function TPedidoVendaService.ResolverNumero(const ANumero: string): string;
var
  LNumero: string;
begin
  LNumero := Trim(ANumero);
  if (LNumero = '') or (LNumero = '0') then
    LNumero := IntToStr(ProximoNumero);
  if Length(LNumero) > TAMANHO_NUMERO then
    raise Exception.CreateFmt('O número do pedido deve ter no máximo %d caracteres.',
      [TAMANHO_NUMERO]);
  Result := LNumero;
end;

function TPedidoVendaService.SalvarPedido(AClienteId: Int64;
  const ANumero: string; const AItens: TItensPedidoEntrada;
  ADesconto: Double; AFormaPagamentoId, ACondicaoPagamentoId: Int64;
  const AObservacoes: string; const AStatus: string;
  ADataEntrega: TDateTime; AAcrescimo: Double): Int64;
var
  LQuery: TSQLQuery;
  LNumero, LStatus: string;
  LSubtotal, LTotal: Double;
begin
  if not ClienteValido(AClienteId) then
    raise Exception.Create('Selecione um cliente ativo.');
  ValidarItens(AItens);
  if ADesconto < 0 then
    raise Exception.Create('O desconto do pedido não pode ser negativo.');
  if AAcrescimo < 0 then
    raise Exception.Create('O acréscimo do pedido não pode ser negativo.');
  if Length(AObservacoes) > TAMANHO_OBSERVACOES then
    raise Exception.CreateFmt('As observações devem ter no máximo %d caracteres.',
      [TAMANHO_OBSERVACOES]);
  LStatus := Trim(AStatus);
  if LStatus = '' then
    LStatus := 'P';
  if Length(LStatus) <> 1 then
    raise Exception.Create('Status do pedido inválido.');

  LNumero := ResolverNumero(ANumero);
  LSubtotal := SubtotalDosItens(AItens);
  LTotal := TotalDoPedidoVenda(LSubtotal, ADesconto, AAcrescimo);

  FConexao.IniciarTransacao;
  LQuery := TSQLQuery.Create(nil);
  try
    try
      LQuery.DataBase := FConexao.Connection;
      LQuery.Transaction := FConexao.Transaction;

      LQuery.SQL.Text :=
        'INSERT INTO PEDIDO_VENDA (EMPRESA_ID, CLIENTE_ID, USUARIO_ID, ' +
        '  NUMERO, STATUS, SUBTOTAL, DESCONTO, ACRESCIMO, TOTAL, ' +
        '  FORMA_PAGAMENTO_ID, CONDICAO_PAGAMENTO_ID, OBSERVACOES, ' +
        '  DATA_ENTREGA) ' +
        'VALUES (:EMP, :CLI, :USR, :NUM, :STS, :SUB, :DESC, :ACR, :TOT, ' +
        '  :FP, :CP, :OBS, :ENTREGA) RETURNING ID';
      LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
      LQuery.ParamByName('CLI').AsLargeInt := AClienteId;
      LQuery.ParamByName('USR').AsLargeInt := TSessao.GetInstance.UsuarioId;
      LQuery.ParamByName('NUM').AsString := LNumero;
      LQuery.ParamByName('STS').AsString := LStatus;
      LQuery.ParamByName('SUB').AsFloat := LSubtotal;
      LQuery.ParamByName('DESC').AsFloat := ADesconto;
      LQuery.ParamByName('ACR').AsFloat := AAcrescimo;
      LQuery.ParamByName('TOT').AsFloat := LTotal;
      if AFormaPagamentoId > 0 then
        LQuery.ParamByName('FP').AsLargeInt := AFormaPagamentoId
      else
        LQuery.ParamByName('FP').Clear;
      if ACondicaoPagamentoId > 0 then
        LQuery.ParamByName('CP').AsLargeInt := ACondicaoPagamentoId
      else
        LQuery.ParamByName('CP').Clear;
      LQuery.ParamByName('OBS').AsString := Trim(AObservacoes);
      if ADataEntrega > 0 then
        LQuery.ParamByName('ENTREGA').AsDateTime := ADataEntrega
      else
        LQuery.ParamByName('ENTREGA').Clear;
      LQuery.Open;
      Result := LQuery.FieldByName('ID').AsLargeInt;
      LQuery.Close;

      InserirItens(Result, AItens);

      RegistrarAuditoriaSegura('PEDIDO_VENDA', 'INSERT', Result, '',
        ResumoAuditoria([
          'NUMERO=' + LNumero,
          'CLIENTE_ID=' + IntToStr(AClienteId),
          'ITENS=' + IntToStr(Length(AItens)),
          'SUBTOTAL=' + FloatToStr(LSubtotal),
          'DESCONTO=' + FloatToStr(ADesconto),
          'ACRESCIMO=' + FloatToStr(AAcrescimo),
          'TOTAL=' + FloatToStr(LTotal)]));

      FConexao.Confirmar;
    except
      FConexao.Cancelar;
      raise;
    end;
  finally
    LQuery.Free;
  end;
end;

procedure TPedidoVendaService.InserirItens(APedidoId: Int64;
  const AItens: TItensPedidoEntrada);
var
  LQuery: TSQLQuery;
  LQtd, LTotalItem: Double;
  LItemId: Int64;
  I: Integer;
begin
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    for I := 0 to High(AItens) do
    begin
      LQtd := AItens[I].Quantidade;
      if Length(AItens[I].Tamanhos) > 0 then
        LQtd := SomarQuantidades(AItens[I].Tamanhos);
      LTotalItem := TotalItemPedido(LQtd, AItens[I].ValorUnitario,
        AItens[I].Desconto, AItens[I].Acrescimo);

      LQuery.Close;
      LQuery.SQL.Text :=
        'INSERT INTO ITEM_PEDIDO (PEDIDO_VENDA_ID, PRODUTO_ID, QUANTIDADE, ' +
        '  PRECO_UNITARIO, VALOR_UNITARIO, DESCONTO, ACRESCIMO, ' +
        '  VALOR_TOTAL, CFOP) ' +
        'VALUES (:PED, :PROD, :QTD, :PRECO, :VLR, :DESC, :ACR, :TOT, ' +
        '  :CFOP) RETURNING ID';
      LQuery.ParamByName('PED').AsLargeInt := APedidoId;
      LQuery.ParamByName('PROD').AsLargeInt := AItens[I].ProdutoId;
      LQuery.ParamByName('QTD').AsFloat := LQtd;
      LQuery.ParamByName('PRECO').AsFloat := AItens[I].ValorUnitario;
      LQuery.ParamByName('VLR').AsFloat := AItens[I].ValorUnitario;
      LQuery.ParamByName('DESC').AsFloat := AItens[I].Desconto;
      LQuery.ParamByName('ACR').AsFloat := AItens[I].Acrescimo;
      LQuery.ParamByName('TOT').AsFloat := LTotalItem;
      if Trim(AItens[I].Cfop) <> '' then
        LQuery.ParamByName('CFOP').AsString := Trim(AItens[I].Cfop)
      else
        LQuery.ParamByName('CFOP').AsString := CFOP_PADRAO;
      LQuery.Open;
      LItemId := LQuery.FieldByName('ID').AsLargeInt;
      LQuery.Close;

      { grade efetiva entra na MESMA transação do pedido }
      if Length(AItens[I].Tamanhos) > 0 then
        FGrade.SalvarGradeItemPedido(LItemId, AItens[I].Tamanhos);
    end;
  finally
    LQuery.Free;
  end;
end;

function TPedidoVendaService.PedidoDaEmpresa(APedidoId: Int64;
  out AStatus: string): Boolean;
var
  LQuery: TSQLQuery;
begin
  Result := False;
  AStatus := '';
  if APedidoId <= 0 then
    Exit;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT STATUS FROM PEDIDO_VENDA WHERE ID = :ID AND EMPRESA_ID = :EMP';
    LQuery.ParamByName('ID').AsLargeInt := APedidoId;
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.Open;
    Result := not LQuery.IsEmpty;
    if Result then
      AStatus := Trim(LQuery.FieldByName('STATUS').AsString);
  finally
    LQuery.Free;
  end;
end;

function TPedidoVendaService.TemMapaAtivo(APedidoId: Int64): Boolean;
var
  LQuery: TSQLQuery;
begin
  Result := False;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT FIRST 1 ID FROM MAPA_PRODUCAO ' +
      'WHERE PEDIDO_VENDA_ID = :PED AND STATUS IN (''ABERTO'', ''EM_PRODUCAO'')';
    LQuery.ParamByName('PED').AsLargeInt := APedidoId;
    LQuery.Open;
    Result := not LQuery.IsEmpty;
  finally
    LQuery.Free;
  end;
end;

function TPedidoVendaService.TemNotaAtiva(APedidoId: Int64): Boolean;
var
  LQuery: TSQLQuery;
begin
  Result := False;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT FIRST 1 ID FROM NOTA_SAIDA ' +
      'WHERE PEDIDO_VENDA_ID = :PED AND STATUS <> ''C''';
    LQuery.ParamByName('PED').AsLargeInt := APedidoId;
    LQuery.Open;
    Result := not LQuery.IsEmpty;
  finally
    LQuery.Free;
  end;
end;

function TPedidoVendaService.PrimeiroVinculoPedido(APedidoId: Int64): string;
const
  TABELAS: array[0..4] of string = (
    'MAPA_PRODUCAO', 'NOTA_SAIDA', 'MOVIMENTO_CAIXA', 'FINANCEIRO', 'PAGAMENTO');
  NOMES: array[0..4] of string = (
    'um mapa de produção', 'uma nota de saída', 'um movimento de caixa',
    'um lançamento financeiro', 'um pagamento');
var
  LQuery: TSQLQuery;
  I: Integer;
begin
  Result := '';
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    for I := 0 to High(TABELAS) do
    begin
      LQuery.Close;
      LQuery.SQL.Text := 'SELECT FIRST 1 ID FROM ' + TABELAS[I] +
        ' WHERE PEDIDO_VENDA_ID = :PED';
      LQuery.ParamByName('PED').AsLargeInt := APedidoId;
      LQuery.Open;
      if not LQuery.IsEmpty then
      begin
        Result := NOMES[I];
        LQuery.Close;
        Exit;
      end;
    end;
  finally
    LQuery.Free;
  end;
end;

function TPedidoVendaService.CarregarPedido(
  APedidoId: Int64): TPedidoVendaCarregado;
var
  LQuery: TSQLQuery;
begin
  Result := Default(TPedidoVendaCarregado);
  if APedidoId <= 0 then
    raise Exception.Create('Pedido não encontrado.');

  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT PV.ID, PV.NUMERO, PV.CLIENTE_ID, C.NOME AS CLIENTE_NOME, ' +
      '  PV.STATUS, PV.SUBTOTAL, PV.DESCONTO, ' +
      '  COALESCE(PV.ACRESCIMO, 0) AS ACRESCIMO, PV.TOTAL, ' +
      '  COALESCE(PV.FORMA_PAGAMENTO_ID, 0) AS FORMA_PAGAMENTO_ID, ' +
      '  COALESCE(PV.CONDICAO_PAGAMENTO_ID, 0) AS CONDICAO_PAGAMENTO_ID, ' +
      '  PV.DATA_EMISSAO, PV.DATA_ENTREGA, PV.OBSERVACOES ' +
      'FROM PEDIDO_VENDA PV ' +
      'LEFT JOIN PESSOA C ON C.ID = PV.CLIENTE_ID ' +
      'WHERE PV.ID = :ID AND PV.EMPRESA_ID = :EMP';
    LQuery.ParamByName('ID').AsLargeInt := APedidoId;
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.Open;
    if LQuery.IsEmpty then
      raise Exception.Create('Pedido não encontrado.');
    Result.Id := LQuery.FieldByName('ID').AsLargeInt;
    Result.Numero := Trim(LQuery.FieldByName('NUMERO').AsString);
    Result.ClienteId := LQuery.FieldByName('CLIENTE_ID').AsLargeInt;
    Result.ClienteNome := Trim(LQuery.FieldByName('CLIENTE_NOME').AsString);
    Result.Status := Trim(LQuery.FieldByName('STATUS').AsString);
    Result.Subtotal := LQuery.FieldByName('SUBTOTAL').AsFloat;
    Result.Desconto := LQuery.FieldByName('DESCONTO').AsFloat;
    Result.Acrescimo := LQuery.FieldByName('ACRESCIMO').AsFloat;
    Result.Total := LQuery.FieldByName('TOTAL').AsFloat;
    Result.FormaPagamentoId :=
      LQuery.FieldByName('FORMA_PAGAMENTO_ID').AsLargeInt;
    Result.CondicaoPagamentoId :=
      LQuery.FieldByName('CONDICAO_PAGAMENTO_ID').AsLargeInt;
    if not LQuery.FieldByName('DATA_EMISSAO').IsNull then
      Result.DataEmissao := LQuery.FieldByName('DATA_EMISSAO').AsDateTime;
    if not LQuery.FieldByName('DATA_ENTREGA').IsNull then
      Result.DataEntrega := LQuery.FieldByName('DATA_ENTREGA').AsDateTime;
    Result.Observacoes := LQuery.FieldByName('OBSERVACOES').AsString;
    LQuery.Close;

    LQuery.SQL.Text :=
      'SELECT I.ID, I.PRODUTO_ID, P.DESCRICAO, I.QUANTIDADE, ' +
      '  COALESCE(NULLIF(I.VALOR_UNITARIO, 0), I.PRECO_UNITARIO) AS VALOR_UNIT, ' +
      '  COALESCE(I.DESCONTO, 0) AS DESCONTO, ' +
      '  COALESCE(I.ACRESCIMO, 0) AS ACRESCIMO, I.VALOR_TOTAL, I.CFOP ' +
      'FROM ITEM_PEDIDO I ' +
      'LEFT JOIN PRODUTO P ON P.ID = I.PRODUTO_ID ' +
      'WHERE I.PEDIDO_VENDA_ID = :PED ORDER BY I.ID';
    LQuery.ParamByName('PED').AsLargeInt := APedidoId;
    LQuery.Open;
    while not LQuery.EOF do
    begin
      SetLength(Result.Itens, Length(Result.Itens) + 1);
      with Result.Itens[High(Result.Itens)] do
      begin
        ProdutoId := LQuery.FieldByName('PRODUTO_ID').AsLargeInt;
        Descricao := Trim(LQuery.FieldByName('DESCRICAO').AsString);
        Quantidade := LQuery.FieldByName('QUANTIDADE').AsFloat;
        ValorUnitario := LQuery.FieldByName('VALOR_UNIT').AsFloat;
        Desconto := LQuery.FieldByName('DESCONTO').AsFloat;
        Acrescimo := LQuery.FieldByName('ACRESCIMO').AsFloat;
        Total := LQuery.FieldByName('VALOR_TOTAL').AsFloat;
        Cfop := Trim(LQuery.FieldByName('CFOP').AsString);
        Tamanhos := FGrade.GradeDoItemPedido(
          LQuery.FieldByName('ID').AsLargeInt);
      end;
      LQuery.Next;
    end;
  finally
    LQuery.Free;
  end;
end;

function TPedidoVendaService.AtualizarPedido(APedidoId, AClienteId: Int64;
  const AItens: TItensPedidoEntrada; ADesconto: Double;
  AFormaPagamentoId, ACondicaoPagamentoId: Int64;
  const AObservacoes: string; ADataEntrega: TDateTime;
  AAcrescimo: Double): Boolean;
var
  LQuery: TSQLQuery;
  LNumero, LStatus: string;
  LClienteAntes: Int64;
  LSubtotalAntes, LDescontoAntes, LTotalAntes: Double;
  LSubtotal, LTotal: Double;
begin
  Result := False;
  if APedidoId <= 0 then
    raise Exception.Create('Pedido não encontrado.');

  { estado atual na empresa da sessão }
  LClienteAntes := 0;
  LSubtotalAntes := 0;
  LDescontoAntes := 0;
  LTotalAntes := 0;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT NUMERO, CLIENTE_ID, STATUS, SUBTOTAL, DESCONTO, TOTAL ' +
      'FROM PEDIDO_VENDA WHERE ID = :ID AND EMPRESA_ID = :EMP';
    LQuery.ParamByName('ID').AsLargeInt := APedidoId;
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.Open;
    if LQuery.IsEmpty then
      raise Exception.Create('Pedido não encontrado.');
    LNumero := Trim(LQuery.FieldByName('NUMERO').AsString);
    LClienteAntes := LQuery.FieldByName('CLIENTE_ID').AsLargeInt;
    LStatus := UpperCase(Trim(LQuery.FieldByName('STATUS').AsString));
    LSubtotalAntes := LQuery.FieldByName('SUBTOTAL').AsFloat;
    LDescontoAntes := LQuery.FieldByName('DESCONTO').AsFloat;
    LTotalAntes := LQuery.FieldByName('TOTAL').AsFloat;
  finally
    LQuery.Free;
  end;

  if (LStatus <> PEDIDO_STATUS_PENDENTE) and
     (LStatus <> PEDIDO_STATUS_APROVADO) then
    raise Exception.Create(
      'Somente pedidos pendentes ou aprovados podem ser alterados.');
  if TemMapaAtivo(APedidoId) then
    raise Exception.Create(
      'Pedido possui mapa de produção ativo e não pode ser alterado.');
  if TemNotaAtiva(APedidoId) then
    raise Exception.Create(
      'Pedido possui nota de saída vinculada e não pode ser alterado.');
  if not ClienteValido(AClienteId) then
    raise Exception.Create('Selecione um cliente ativo.');
  ValidarItens(AItens);
  if ADesconto < 0 then
    raise Exception.Create('O desconto do pedido não pode ser negativo.');
  if AAcrescimo < 0 then
    raise Exception.Create('O acréscimo do pedido não pode ser negativo.');
  if Length(AObservacoes) > TAMANHO_OBSERVACOES then
    raise Exception.CreateFmt('As observações devem ter no máximo %d caracteres.',
      [TAMANHO_OBSERVACOES]);

  LSubtotal := SubtotalDosItens(AItens);
  LTotal := TotalDoPedidoVenda(LSubtotal, ADesconto, AAcrescimo);

  FConexao.IniciarTransacao;
  LQuery := TSQLQuery.Create(nil);
  try
    try
      LQuery.DataBase := FConexao.Connection;
      LQuery.Transaction := FConexao.Transaction;
      LQuery.SQL.Text :=
        'UPDATE PEDIDO_VENDA SET CLIENTE_ID = :CLI, SUBTOTAL = :SUB, ' +
        '  DESCONTO = :DESC, ACRESCIMO = :ACR, TOTAL = :TOT, ' +
        '  FORMA_PAGAMENTO_ID = :FP, CONDICAO_PAGAMENTO_ID = :CP, ' +
        '  OBSERVACOES = :OBS, DATA_ENTREGA = :ENTREGA ' +
        'WHERE ID = :ID AND EMPRESA_ID = :EMP AND STATUS IN (''P'', ''A'')';
      LQuery.ParamByName('CLI').AsLargeInt := AClienteId;
      LQuery.ParamByName('SUB').AsFloat := LSubtotal;
      LQuery.ParamByName('DESC').AsFloat := ADesconto;
      LQuery.ParamByName('ACR').AsFloat := AAcrescimo;
      LQuery.ParamByName('TOT').AsFloat := LTotal;
      if AFormaPagamentoId > 0 then
        LQuery.ParamByName('FP').AsLargeInt := AFormaPagamentoId
      else
        LQuery.ParamByName('FP').Clear;
      if ACondicaoPagamentoId > 0 then
        LQuery.ParamByName('CP').AsLargeInt := ACondicaoPagamentoId
      else
        LQuery.ParamByName('CP').Clear;
      LQuery.ParamByName('OBS').AsString := Trim(AObservacoes);
      if ADataEntrega > 0 then
        LQuery.ParamByName('ENTREGA').AsDateTime := ADataEntrega
      else
        LQuery.ParamByName('ENTREGA').Clear;
      LQuery.ParamByName('ID').AsLargeInt := APedidoId;
      LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
      LQuery.ExecSQL;
      if LQuery.RowsAffected <> 1 then
        raise Exception.Create(
          'Somente pedidos pendentes ou aprovados podem ser alterados.');

      { não há FK cascade no schema: apaga grades e depois os itens }
      LQuery.SQL.Text :=
        'DELETE FROM ITEM_PEDIDO_GRADE WHERE ITEM_PEDIDO_ID IN (' +
        '  SELECT ID FROM ITEM_PEDIDO WHERE PEDIDO_VENDA_ID = :PED)';
      LQuery.ParamByName('PED').AsLargeInt := APedidoId;
      LQuery.ExecSQL;

      LQuery.SQL.Text := 'DELETE FROM ITEM_PEDIDO WHERE PEDIDO_VENDA_ID = :PED';
      LQuery.ParamByName('PED').AsLargeInt := APedidoId;
      LQuery.ExecSQL;

      InserirItens(APedidoId, AItens);

      RegistrarAuditoriaSegura('PEDIDO_VENDA', 'U', APedidoId,
        ResumoAuditoria([
          'NUMERO=' + LNumero,
          'CLIENTE_ID=' + IntToStr(LClienteAntes),
          'STATUS=' + LStatus,
          'SUBTOTAL=' + FloatToStr(LSubtotalAntes),
          'DESCONTO=' + FloatToStr(LDescontoAntes),
          'TOTAL=' + FloatToStr(LTotalAntes)]),
        ResumoAuditoria([
          'NUMERO=' + LNumero,
          'CLIENTE_ID=' + IntToStr(AClienteId),
          'STATUS=' + LStatus,
          'ITENS=' + IntToStr(Length(AItens)),
          'SUBTOTAL=' + FloatToStr(LSubtotal),
          'DESCONTO=' + FloatToStr(ADesconto),
          'ACRESCIMO=' + FloatToStr(AAcrescimo),
          'TOTAL=' + FloatToStr(LTotal)]));

      FConexao.Confirmar;
      Result := True;
    except
      FConexao.Cancelar;
      raise;
    end;
  finally
    LQuery.Free;
  end;
end;

function TPedidoVendaService.AlterarStatus(APedidoId: Int64;
  const ANovoStatus: string): Boolean;
var
  LQuery: TSQLQuery;
  LAtual, LNovo: string;
begin
  Result := False;
  if APedidoId <= 0 then
    raise Exception.Create('Pedido não encontrado.');
  LNovo := UpperCase(Trim(ANovoStatus));
  if not CodigoValido(LNovo) then
    raise Exception.Create('Status do pedido inválido.');

  if not PedidoDaEmpresa(APedidoId, LAtual) then
    raise Exception.Create('Pedido não encontrado.');
  LAtual := UpperCase(Trim(LAtual));

  if LAtual = LNovo then
  begin
    Result := True;
    Exit;
  end;

  ValidarTransicao(LAtual, LNovo);

  if LNovo = PEDIDO_STATUS_CANCELADO then
  begin
    if TemMapaAtivo(APedidoId) then
      raise Exception.Create(
        'Pedido possui mapa de produção ativo. Cancele o mapa antes de cancelar o pedido.');
    if TemNotaAtiva(APedidoId) then
      raise Exception.Create(
        'Pedido possui nota de saída vinculada. Cancele a nota antes de cancelar o pedido.');
  end;

  FConexao.IniciarTransacao;
  LQuery := TSQLQuery.Create(nil);
  try
    try
      LQuery.DataBase := FConexao.Connection;
      LQuery.Transaction := FConexao.Transaction;
      LQuery.SQL.Text :=
        'UPDATE PEDIDO_VENDA SET STATUS = :NOVO ' +
        'WHERE ID = :ID AND EMPRESA_ID = :EMP AND STATUS = :ATUAL';
      LQuery.ParamByName('NOVO').AsString := LNovo;
      LQuery.ParamByName('ID').AsLargeInt := APedidoId;
      LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
      LQuery.ParamByName('ATUAL').AsString := LAtual;
      LQuery.ExecSQL;
      if LQuery.RowsAffected <> 1 then
        raise Exception.Create(
          'Não foi possível alterar o status do pedido: o status mudou.');

      RegistrarAuditoriaSegura('PEDIDO_VENDA', 'STATUS', APedidoId,
        'STATUS=' + LAtual, 'STATUS=' + LNovo);

      FConexao.Confirmar;
      Result := True;
    except
      FConexao.Cancelar;
      raise;
    end;
  finally
    LQuery.Free;
  end;
end;

function TPedidoVendaService.ExcluirPedido(APedidoId: Int64): Boolean;
var
  LQuery: TSQLQuery;
  LNumero, LStatus, LVinculo: string;
  LClienteId: Int64;
  LTotal: Double;
begin
  Result := False;
  if APedidoId <= 0 then
    raise Exception.Create('Pedido não encontrado.');

  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT NUMERO, CLIENTE_ID, STATUS, TOTAL FROM PEDIDO_VENDA ' +
      'WHERE ID = :ID AND EMPRESA_ID = :EMP';
    LQuery.ParamByName('ID').AsLargeInt := APedidoId;
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.Open;
    if LQuery.IsEmpty then
      raise Exception.Create('Pedido não encontrado.');
    LNumero := Trim(LQuery.FieldByName('NUMERO').AsString);
    LClienteId := LQuery.FieldByName('CLIENTE_ID').AsLargeInt;
    LStatus := UpperCase(Trim(LQuery.FieldByName('STATUS').AsString));
    LTotal := LQuery.FieldByName('TOTAL').AsFloat;
  finally
    LQuery.Free;
  end;

  if (LStatus <> PEDIDO_STATUS_PENDENTE) and
     (LStatus <> PEDIDO_STATUS_APROVADO) and
     (LStatus <> PEDIDO_STATUS_CANCELADO) then
    raise Exception.Create(
      'Somente pedidos pendentes, aprovados ou cancelados podem ser excluídos.');

  LVinculo := PrimeiroVinculoPedido(APedidoId);
  if LVinculo <> '' then
    raise Exception.CreateFmt(
      'Pedido possui %s vinculado e não pode ser excluído.', [LVinculo]);

  FConexao.IniciarTransacao;
  LQuery := TSQLQuery.Create(nil);
  try
    try
      LQuery.DataBase := FConexao.Connection;
      LQuery.Transaction := FConexao.Transaction;
      LQuery.SQL.Text :=
        'DELETE FROM ITEM_PEDIDO_GRADE WHERE ITEM_PEDIDO_ID IN (' +
        '  SELECT ID FROM ITEM_PEDIDO WHERE PEDIDO_VENDA_ID = :PED)';
      LQuery.ParamByName('PED').AsLargeInt := APedidoId;
      LQuery.ExecSQL;

      LQuery.SQL.Text := 'DELETE FROM ITEM_PEDIDO WHERE PEDIDO_VENDA_ID = :PED';
      LQuery.ParamByName('PED').AsLargeInt := APedidoId;
      LQuery.ExecSQL;

      LQuery.SQL.Text :=
        'DELETE FROM PEDIDO_VENDA WHERE ID = :ID AND EMPRESA_ID = :EMP ' +
        '  AND STATUS IN (''P'', ''A'', ''C'')';
      LQuery.ParamByName('ID').AsLargeInt := APedidoId;
      LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
      LQuery.ExecSQL;
      if LQuery.RowsAffected <> 1 then
        raise Exception.Create(
          'Não foi possível excluir o pedido: o registro ou o status mudou.');

      RegistrarAuditoriaSegura('PEDIDO_VENDA', 'D', APedidoId,
        ResumoAuditoria([
          'NUMERO=' + LNumero,
          'CLIENTE_ID=' + IntToStr(LClienteId),
          'STATUS=' + LStatus,
          'TOTAL=' + FormatFloat('0.00', LTotal)]), '');

      FConexao.Confirmar;
      Result := True;
    except
      FConexao.Cancelar;
      raise;
    end;
  finally
    LQuery.Free;
  end;
end;

function TPedidoVendaService.QuantidadeItens(APedidoId: Int64): Integer;
var
  LQuery: TSQLQuery;
begin
  Result := 0;
  if APedidoId <= 0 then
    Exit;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT COUNT(*) FROM ITEM_PEDIDO WHERE PEDIDO_VENDA_ID = :PED';
    LQuery.ParamByName('PED').AsLargeInt := APedidoId;
    LQuery.Open;
    Result := LQuery.Fields[0].AsInteger;
  finally
    LQuery.Free;
  end;
end;

end.

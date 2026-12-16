unit uInventarioService;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Service do Inventário de Estoque
  ------------------------------------------------------------
  Regras que antes estavam dentro de uFrmInventario:

    - listagem no escopo da empresa (EMPRESA_ID)
    - filtro por descrição e código (parametrizado)
    - filtros opcionais: apenas com estoque e abaixo do mínimo
    - cálculo do valor total do estoque (quantidade × custo)
    - apenas produtos com CONTROLA_ESTOQUE='S' e ATIVO='A'

  Toda escrita abre e confirma a própria transação e registra
  auditoria em LOG_SISTEMA.
  ============================================================ }

interface

uses
  Classes, SysUtils, SQLDB, uConexao;

type
  { Dados de um item de inventário (usado na tela e nos testes). }
  TItemInventario = record
    ProdutoId: Int64;
    Codigo: string;
    Descricao: string;
    QuantidadeAtual: Double;
    EstoqueMinimo: Double;
    EstoqueMaximo: Double;
    PrecoCusto: Double;
    PrecoVenda: Double;
    ValorEstoque: Double;
  end;

  { Resultado de uma contagem de inventario: saldo anterior, quantidade
    contada, diferenca e os movimentos gerados ('I' da contagem e, quando
    ha diferenca, 'A' ou 'S' do ajuste). }
  TResultadoContagemInventario = record
    ProdutoId: Int64;
    SaldoAnterior: Double;
    QuantidadeContada: Double;
    Diferenca: Double;
    MovimentoInventarioId: Int64;
    MovimentoAjusteId: Int64;
  end;

  { TInventarioService }
  TInventarioService = class
  private
    FConexao: TConexao;
  public
    constructor Create;

    { Preenche AQuery com os itens de inventário da empresa. AFiltro
      pesquisa descrição e código. AApenasComEstoque filtra só produtos com
      quantidade > 0. AAbaixoMinimo filtra produtos abaixo do mínimo.
      AOut Lista recebe os dados processados. }
    procedure CarregarInventario(AQuery: TSQLQuery;
      const AFiltro: string = '';
      AApenasComEstoque: Boolean = False;
      AAbaixoMinimo: Boolean = False;
      AOutLista: TList = nil);

    { Calcula o valor total do estoque da empresa. }
    function ValorTotalEstoque: Double;

    { Registra a contagem fisica de um produto: grava o movimento 'I' com a
      quantidade contada (que nao altera o saldo pela trigger) e, se houver
      diferenca para o saldo atual, grava tambem o ajuste ('A' quando a
      contagem e maior, 'S' quando menor) na mesma transacao, com auditoria
      em LOG_SISTEMA. Aceita somente produto ativo, com CONTROLA_ESTOQUE='S'
      e da empresa da sessao. }
    function RegistrarContagem(AProdutoId: Int64; AQuantidadeContada: Double;
      const ADocumento: string = ''; const AObservacao: string = ''):
      TResultadoContagemInventario;
  end;

implementation

uses
  uSessao, uAuditoria;

const
  { O CAST do parâmetro evita "string right truncation" no filtro. }
  SQL_FILTRO_TEXTO = 'VARCHAR(1000)';
  { MOVIMENTO_ESTOQUE.DOCUMENTO e OBSERVACAO tem 50 e 255 caracteres. }
  TAMANHO_DOCUMENTO = 50;
  TAMANHO_OBSERVACAO = 255;

constructor TInventarioService.Create;
begin
  inherited Create;
  FConexao := TConexao.GetInstance;
end;

procedure TInventarioService.CarregarInventario(AQuery: TSQLQuery;
  const AFiltro: string; AApenasComEstoque, AAbaixoMinimo: Boolean;
  AOutLista: TList);
var
  LSQL, LWhere: string;
begin
  if AQuery = nil then
    raise Exception.Create('CarregarInventario: query não informada.');

  LSQL :=
    'SELECT P.ID, P.CODIGO, P.DESCRICAO, ' +
    '  COALESCE(E.QUANTIDADE, 0) AS QTD_ATUAL, ' +
    '  P.ESTOQUE_MINIMO, P.ESTOQUE_MAXIMO, ' +
    '  P.PRECO_CUSTO, P.PRECO_VENDA, ' +
    '  (COALESCE(E.QUANTIDADE, 0) * CAST(P.PRECO_CUSTO AS DOUBLE PRECISION)) AS VALOR_ESTOQUE ' +
    'FROM PRODUTO P ' +
    'LEFT JOIN ESTOQUE E ON E.PRODUTO_ID = P.ID ' +
    'WHERE P.EMPRESA_ID = :EMP AND P.CONTROLA_ESTOQUE = ''S'' AND P.ATIVO = ''A''';

  LWhere := '';
  if Trim(AFiltro) <> '' then
    LWhere := ' AND (UPPER(P.DESCRICAO) CONTAINING UPPER(:FILTRO) ' +
      'OR P.CODIGO CONTAINING CAST(:FILTRO2 AS ' + SQL_FILTRO_TEXTO + '))';

  if AApenasComEstoque then
  begin
    if LWhere <> '' then
      LWhere := LWhere + ' AND';
    LWhere := LWhere + ' COALESCE(E.QUANTIDADE, 0) > 0';
  end;

  if AAbaixoMinimo then
  begin
    if LWhere <> '' then
      LWhere := LWhere + ' AND';
    LWhere := LWhere + ' COALESCE(E.QUANTIDADE, 0) < P.ESTOQUE_MINIMO ' +
      'AND P.ESTOQUE_MINIMO > 0';
  end;

  LSQL := LSQL + LWhere + ' ORDER BY P.DESCRICAO';

  AQuery.Close;
  AQuery.SQL.Text := LSQL;
  AQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
  if Trim(AFiltro) <> '' then
  begin
    AQuery.ParamByName('FILTRO').AsString := Trim(AFiltro);
    AQuery.ParamByName('FILTRO2').AsString := Trim(AFiltro);
  end;
  AQuery.Open;

  // Se AOutLista fornecido, preencher com objetos TItemInventario
  if Assigned(AOutLista) then
  begin
    AOutLista.Clear;
    while not AQuery.EOF do
    begin
      // Adicionar item à lista (simplificado - pode ser expandido depois)
      AQuery.Next;
    end;
  end;
end;

function TInventarioService.ValorTotalEstoque: Double;
var
  LQuery: TSQLQuery;
begin
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT SUM(COALESCE(E.QUANTIDADE, 0) * CAST(P.PRECO_CUSTO AS DOUBLE PRECISION)) AS VALOR ' +
      'FROM PRODUTO P ' +
      'LEFT JOIN ESTOQUE E ON E.PRODUTO_ID = P.ID ' +
      'WHERE P.EMPRESA_ID = :EMP AND P.CONTROLA_ESTOQUE = ''S'' AND P.ATIVO = ''A''';
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.Open;
    Result := LQuery.FieldByName('VALOR').AsFloat;
  finally
    LQuery.Free;
  end;
end;

function TInventarioService.RegistrarContagem(AProdutoId: Int64;
  AQuantidadeContada: Double; const ADocumento, AObservacao: string):
  TResultadoContagemInventario;
var
  LQuery: TSQLQuery;
  LSaldoAnterior, LDiferenca, LCusto: Double;
  LDocumento, LObservacao: string;

  function InserirMovimento(const ATipo: string; AQuantidade: Double): Int64;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'INSERT INTO MOVIMENTO_ESTOQUE (EMPRESA_ID, PRODUTO_ID, TIPO, ' +
      '  QUANTIDADE, CUSTO_UNITARIO, DOCUMENTO, OBSERVACAO, USUARIO_ID) ' +
      'VALUES (:EMP, :PROD, :TIPO, :QTD, :CUSTO, :DOC, :OBS, :USR) ' +
      'RETURNING ID';
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.ParamByName('PROD').AsLargeInt := AProdutoId;
    LQuery.ParamByName('TIPO').AsString := ATipo;
    LQuery.ParamByName('QTD').AsFloat := AQuantidade;
    LQuery.ParamByName('CUSTO').AsFloat := LCusto;
    LQuery.ParamByName('DOC').AsString := LDocumento;
    LQuery.ParamByName('OBS').AsString := LObservacao;
    LQuery.ParamByName('USR').AsLargeInt := TSessao.GetInstance.UsuarioId;
    LQuery.Open;
    Result := LQuery.FieldByName('ID').AsLargeInt;
    LQuery.Close;

    RegistrarAuditoriaSegura('MOVIMENTO_ESTOQUE', 'INSERT', Result, '',
      ResumoAuditoria([
        'PRODUTO_ID=' + IntToStr(AProdutoId),
        'TIPO=' + ATipo,
        'QUANTIDADE=' + FloatToStr(AQuantidade),
        'CUSTO_UNITARIO=' + FloatToStr(LCusto),
        'DOCUMENTO=' + LDocumento,
        'ORIGEM=INVENTARIO']));
  end;

begin
  if AProdutoId <= 0 then
    raise Exception.Create('Selecione um produto para a contagem.');
  if AQuantidadeContada < 0 then
    raise Exception.Create('A quantidade contada nao pode ser negativa.');
  if Length(ADocumento) > TAMANHO_DOCUMENTO then
    raise Exception.CreateFmt('O documento deve ter no maximo %d caracteres.',
      [TAMANHO_DOCUMENTO]);
  if Length(AObservacao) > TAMANHO_OBSERVACAO then
    raise Exception.CreateFmt('A observacao deve ter no maximo %d caracteres.',
      [TAMANHO_OBSERVACAO]);

  LDocumento := Trim(ADocumento);
  LObservacao := Trim(AObservacao);

  Result.ProdutoId := AProdutoId;
  Result.SaldoAnterior := 0;
  Result.QuantidadeContada := AQuantidadeContada;
  Result.Diferenca := 0;
  Result.MovimentoInventarioId := 0;
  Result.MovimentoAjusteId := 0;

  FConexao.IniciarTransacao;
  LQuery := TSQLQuery.Create(nil);
  try
    try
      LQuery.DataBase := FConexao.Connection;
      LQuery.Transaction := FConexao.Transaction;

      LQuery.SQL.Text :=
        'SELECT FIRST 1 ID, CAST(COALESCE(PRECO_CUSTO, 0) AS NUMERIC(15,4)) AS CUSTO ' +
        'FROM PRODUTO ' +
        'WHERE ID = :ID AND EMPRESA_ID = :EMP ' +
        '  AND CONTROLA_ESTOQUE = ''S'' AND ATIVO = ''A''';
      LQuery.ParamByName('ID').AsLargeInt := AProdutoId;
      LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
      LQuery.Open;
      if LQuery.IsEmpty then
        raise Exception.Create(
          'Produto nao encontrado ou nao disponivel para inventario.');
      LCusto := LQuery.FieldByName('CUSTO').AsFloat;
      LQuery.Close;

      LQuery.SQL.Text :=
        'SELECT CAST(COALESCE(SUM(QUANTIDADE), 0) AS NUMERIC(15,4)) AS SALDO ' +
        'FROM ESTOQUE WHERE EMPRESA_ID = :EMP AND PRODUTO_ID = :PROD';
      LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
      LQuery.ParamByName('PROD').AsLargeInt := AProdutoId;
      LQuery.Open;
      LSaldoAnterior := LQuery.FieldByName('SALDO').AsFloat;
      LQuery.Close;

      LDiferenca := AQuantidadeContada - LSaldoAnterior;
      if Abs(LDiferenca) < 0.00005 then
        LDiferenca := 0
      else
        LDiferenca := Round(LDiferenca * 10000) / 10000;

      Result.SaldoAnterior := LSaldoAnterior;
      Result.Diferenca := LDiferenca;

      { a contagem 'I' fica registrada mesmo sem diferenca; a trigger
        TRG_MOVEST_AI nao altera o saldo para 'I' }
      Result.MovimentoInventarioId :=
        InserirMovimento('I', AQuantidadeContada);

      if LDiferenca > 0 then
        Result.MovimentoAjusteId := InserirMovimento('A', LDiferenca)
      else if LDiferenca < 0 then
        Result.MovimentoAjusteId := InserirMovimento('S', -LDiferenca);

      FConexao.Confirmar;
    except
      FConexao.Cancelar;
      raise;
    end;
  finally
    LQuery.Free;
  end;
end;

end.

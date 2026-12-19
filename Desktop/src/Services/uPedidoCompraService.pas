unit uPedidoCompraService;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Service de pedido de compra
  ------------------------------------------------------------
  Regras que antes estavam dentro de uFrmCompras:

    - numeração: maior NUMERO numérico da empresa da sessão + 1
      (valores não numéricos, como "PC-TESTE-8", são ignorados);
    - item: total = quantidade * valor unitário - desconto, nunca
      negativo;
    - pedido: subtotal = soma dos itens, total = subtotal - desconto
      (nunca negativo);
    - gravação: fornecedor ativo do tipo 'F' da empresa, pelo menos
      um material da empresa, quantidade > 0, valor unitário e
      descontos não negativos, observações até 500, status ABERTO/
      CONFIRMADO/CANCELADO (vazio = ABERTO) e número até 20;
      cabeçalho e itens na MESMA transação, com auditoria INSERT;
    - datas de emissão/entrega opcionais (a trigger preenche a
      emissão com a data atual quando nula).

  Diferente da tela antiga, a numeração é por empresa, o ID vem de
  RETURNING ID (não de GEN_ID(..., 0)) e o total do item nunca fica
  negativo.
  ============================================================ }

interface

uses
  Classes, SysUtils, SQLDB, uConexao;

type
  { Material informado para a gravação do pedido de compra. }
  TItemCompraEntrada = record
    MaterialId: Int64;
    Quantidade: Double;
    ValorUnitario: Double;
    Desconto: Double;
  end;
  TItensCompraEntrada = array of TItemCompraEntrada;

  { F6 desktop: item carregado do banco para edição/detalhe. }
  TItemCompraCarregado = record
    MaterialId: Int64;
    Descricao: string;
    Quantidade: Double;
    ValorUnitario: Double;
    Desconto: Double;
    Total: Double;
  end;
  TItensCompraCarregados = array of TItemCompraCarregado;

  { F6 desktop: cabeçalho + itens de um pedido de compra salvo. }
  TPedidoCompraCarregado = record
    Id: Int64;
    Numero: string;
    FornecedorId: Int64;
    FornecedorNome: string;
    Status: string;
    Subtotal: Double;
    Desconto: Double;
    Total: Double;
    DataEmissao: TDateTime;
    DataEntrega: TDateTime;
    Observacoes: string;
    NotaEntradaId: Int64;
    Itens: TItensCompraCarregados;
  end;

  { F6 desktop: resumo para a listagem/seletor de pedidos. }
  TPedidoCompraResumo = record
    Id: Int64;
    Numero: string;
    FornecedorNome: string;
    DataEmissao: TDateTime;
    Status: string;
    Total: Double;
  end;
  TPedidosCompraResumo = array of TPedidoCompraResumo;

  { TPedidoCompraService }
  TPedidoCompraService = class
  private
    FConexao: TConexao;

    procedure ValidarItens(const AItens: TItensCompraEntrada);
    function FornecedorValido(AFornecedorId: Int64): Boolean;
    function MaterialDaEmpresa(AMaterialId: Int64): Boolean;
    function ResolverNumero(const ANumero: string): string;
    function ResolverStatus(const AStatus: string): string;
  public
    constructor Create;
    destructor Destroy; override;

    { Maior número numérico da empresa + 1; ignora textos. }
    function ProximoNumero: Integer;

    { Subtotal e total a partir dos itens informados. }
    function SubtotalDosItens(const AItens: TItensCompraEntrada): Double;
    function TotalDoPedido(const AItens: TItensCompraEntrada;
      ADesconto: Double): Double;

    { Grava cabeçalho e itens na mesma transação e devolve o ID do
      pedido. ANumero vazio ou '0' usa ProximoNumero. }
    function SalvarPedido(AFornecedorId: Int64; const ANumero: string;
      const AItens: TItensCompraEntrada; ADesconto: Double;
      const AObservacoes: string = ''; const AStatus: string = 'ABERTO';
      ADataEmissao: TDateTime = 0; ADataEntrega: TDateTime = 0): Int64;

    { Quantidade de itens do pedido. }
    function QuantidadeItens(APedidoId: Int64): Integer;

    { F6 desktop: pedidos da empresa da sessão (mais recentes primeiro). }
    function ListarPedidos: TPedidosCompraResumo;

    { F6 desktop: carrega cabeçalho e itens de um pedido da empresa. }
    function CarregarPedido(APedidoId: Int64): TPedidoCompraCarregado;

    { F6 desktop: altera um pedido ABERTO sem nota de entrada; preserva
      NUMERO/STATUS e substitui os itens na mesma transação. }
    function AtualizarPedido(APedidoId, AFornecedorId: Int64;
      const AItens: TItensCompraEntrada; ADesconto: Double;
      const AObservacoes: string; ADataEmissao: TDateTime = 0;
      ADataEntrega: TDateTime = 0): Boolean;

    { F6 desktop: cancela pedido ABERTO/CONFIRMADO cuja nota de entrada
      não esteja ativa (ausente ou status 'C'). }
    function CancelarPedido(APedidoId: Int64): Boolean;
  end;

{ Total de um item: quantidade * valor unitário - desconto, nunca
  negativo. Exportado para a tela usar a mesma regra no grid. }
function TotalItemCompra(AQuantidade, AValorUnitario,
  ADesconto: Double): Double;

{ Total do pedido: subtotal - desconto, nunca negativo. }
function TotalDoPedidoCompra(ASubtotal, ADesconto: Double): Double;

{ F6 desktop: descrição amigável do status do pedido de compra. }
function DescricaoStatusCompra(const AStatus: string): string;

implementation

uses
  uSessao, uAuditoria;

const
  TAMANHO_NUMERO = 20;
  TAMANHO_OBSERVACOES = 500;

function TotalItemCompra(AQuantidade, AValorUnitario,
  ADesconto: Double): Double;
begin
  Result := (AQuantidade * AValorUnitario) - ADesconto;
  if Result < 0 then
    Result := 0;
end;

function TotalDoPedidoCompra(ASubtotal, ADesconto: Double): Double;
begin
  Result := ASubtotal - ADesconto;
  if Result < 0 then
    Result := 0;
end;

function DescricaoStatusCompra(const AStatus: string): string;
var
  LStatus: string;
begin
  LStatus := UpperCase(Trim(AStatus));
  if LStatus = 'ABERTO' then
    Result := 'Aberto'
  else if LStatus = 'CONFIRMADO' then
    Result := 'Confirmado'
  else if LStatus = 'CANCELADO' then
    Result := 'Cancelado'
  else
    Result := Trim(AStatus);
end;

constructor TPedidoCompraService.Create;
begin
  inherited Create;
  FConexao := TConexao.GetInstance;
end;

destructor TPedidoCompraService.Destroy;
begin
  inherited Destroy;
end;

function TPedidoCompraService.ProximoNumero: Integer;
var
  LQuery: TSQLQuery;
  LNum, LMax: Integer;
begin
  LMax := 0;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    { NUMERO é VARCHAR: valores como "PC-TESTE-8" são ignorados }
    LQuery.SQL.Text :=
      'SELECT NUMERO FROM PEDIDO_COMPRA WHERE EMPRESA_ID = :EMP';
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

function TPedidoCompraService.SubtotalDosItens(
  const AItens: TItensCompraEntrada): Double;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(AItens) do
    Result := Result + TotalItemCompra(AItens[I].Quantidade,
      AItens[I].ValorUnitario, AItens[I].Desconto);
end;

function TPedidoCompraService.TotalDoPedido(
  const AItens: TItensCompraEntrada; ADesconto: Double): Double;
begin
  Result := TotalDoPedidoCompra(SubtotalDosItens(AItens), ADesconto);
end;

function TPedidoCompraService.FornecedorValido(AFornecedorId: Int64): Boolean;
var
  LQuery: TSQLQuery;
begin
  Result := False;
  if AFornecedorId <= 0 then
    Exit;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT FIRST 1 ID FROM PESSOA ' +
      'WHERE ID = :ID AND EMPRESA_ID = :EMP AND TIPO = ''F'' AND ATIVO = ''A''';
    LQuery.ParamByName('ID').AsLargeInt := AFornecedorId;
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.Open;
    Result := not LQuery.IsEmpty;
  finally
    LQuery.Free;
  end;
end;

function TPedidoCompraService.MaterialDaEmpresa(AMaterialId: Int64): Boolean;
var
  LQuery: TSQLQuery;
begin
  Result := False;
  if AMaterialId <= 0 then
    Exit;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT FIRST 1 ID FROM MATERIAL WHERE ID = :ID AND EMPRESA_ID = :EMP';
    LQuery.ParamByName('ID').AsLargeInt := AMaterialId;
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.Open;
    Result := not LQuery.IsEmpty;
  finally
    LQuery.Free;
  end;
end;

procedure TPedidoCompraService.ValidarItens(
  const AItens: TItensCompraEntrada);
var
  I: Integer;
begin
  if Length(AItens) = 0 then
    raise Exception.Create('Adicione pelo menos um material ao pedido.');

  for I := 0 to High(AItens) do
  begin
    if AItens[I].MaterialId <= 0 then
      raise Exception.Create('Selecione um material para o item.');
    if not MaterialDaEmpresa(AItens[I].MaterialId) then
      raise Exception.Create('Material do item não encontrado.');
    if AItens[I].Quantidade <= 0 then
      raise Exception.Create('A quantidade do item deve ser maior que zero.');
    if AItens[I].ValorUnitario < 0 then
      raise Exception.Create('O valor unitário do item não pode ser negativo.');
    if AItens[I].Desconto < 0 then
      raise Exception.Create('O desconto do item não pode ser negativo.');
  end;
end;

function TPedidoCompraService.ResolverNumero(const ANumero: string): string;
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

function TPedidoCompraService.ResolverStatus(const AStatus: string): string;
var
  LStatus: string;
begin
  LStatus := UpperCase(Trim(AStatus));
  if LStatus = '' then
    LStatus := 'ABERTO';
  if (LStatus <> 'ABERTO') and (LStatus <> 'CONFIRMADO') and
     (LStatus <> 'CANCELADO') then
    raise Exception.Create('Status do pedido de compra inválido.');
  Result := LStatus;
end;

function TPedidoCompraService.SalvarPedido(AFornecedorId: Int64;
  const ANumero: string; const AItens: TItensCompraEntrada;
  ADesconto: Double; const AObservacoes: string; const AStatus: string;
  ADataEmissao: TDateTime; ADataEntrega: TDateTime): Int64;
var
  LQuery: TSQLQuery;
  LNumero, LStatus: string;
  LSubtotal, LTotal, LTotalItem: Double;
  I: Integer;
begin
  if not FornecedorValido(AFornecedorId) then
    raise Exception.Create('Selecione um fornecedor ativo.');
  ValidarItens(AItens);
  if ADesconto < 0 then
    raise Exception.Create('O desconto do pedido não pode ser negativo.');
  if Length(AObservacoes) > TAMANHO_OBSERVACOES then
    raise Exception.CreateFmt('As observações devem ter no máximo %d caracteres.',
      [TAMANHO_OBSERVACOES]);
  LStatus := ResolverStatus(AStatus);
  LNumero := ResolverNumero(ANumero);
  LSubtotal := SubtotalDosItens(AItens);
  LTotal := TotalDoPedidoCompra(LSubtotal, ADesconto);

  FConexao.IniciarTransacao;
  LQuery := TSQLQuery.Create(nil);
  try
    try
      LQuery.DataBase := FConexao.Connection;
      LQuery.Transaction := FConexao.Transaction;

      LQuery.SQL.Text :=
        'INSERT INTO PEDIDO_COMPRA (EMPRESA_ID, FORNECEDOR_ID, USUARIO_ID, ' +
        '  NUMERO, DATA_EMISSAO, DATA_ENTREGA, STATUS, SUBTOTAL, DESCONTO, ' +
        '  TOTAL, OBSERVACOES) ' +
        'VALUES (:EMP, :FORN, :USR, :NUM, :DEMI, :DENT, :STS, :SUB, :DESC, ' +
        '  :TOT, :OBS) RETURNING ID';
      LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
      LQuery.ParamByName('FORN').AsLargeInt := AFornecedorId;
      LQuery.ParamByName('USR').AsLargeInt := TSessao.GetInstance.UsuarioId;
      LQuery.ParamByName('NUM').AsString := LNumero;
      LQuery.ParamByName('STS').AsString := LStatus;
      LQuery.ParamByName('SUB').AsFloat := LSubtotal;
      LQuery.ParamByName('DESC').AsFloat := ADesconto;
      LQuery.ParamByName('TOT').AsFloat := LTotal;
      LQuery.ParamByName('OBS').AsString := Trim(AObservacoes);
      if ADataEmissao > 0 then
        LQuery.ParamByName('DEMI').AsDateTime := ADataEmissao
      else
        LQuery.ParamByName('DEMI').Clear;
      if ADataEntrega > 0 then
        LQuery.ParamByName('DENT').AsDateTime := ADataEntrega
      else
        LQuery.ParamByName('DENT').Clear;
      LQuery.Open;
      Result := LQuery.FieldByName('ID').AsLargeInt;
      LQuery.Close;

      for I := 0 to High(AItens) do
      begin
        LTotalItem := TotalItemCompra(AItens[I].Quantidade,
          AItens[I].ValorUnitario, AItens[I].Desconto);
        LQuery.SQL.Text :=
          'INSERT INTO PEDIDO_COMPRA_ITEM (PEDIDO_COMPRA_ID, MATERIAL_ID, ' +
          '  QUANTIDADE, VALOR_UNITARIO, DESCONTO, VALOR_TOTAL) ' +
          'VALUES (:PED, :MAT, :QTD, :VLR, :DESC, :TOT)';
        LQuery.ParamByName('PED').AsLargeInt := Result;
        LQuery.ParamByName('MAT').AsLargeInt := AItens[I].MaterialId;
        LQuery.ParamByName('QTD').AsFloat := AItens[I].Quantidade;
        LQuery.ParamByName('VLR').AsFloat := AItens[I].ValorUnitario;
        LQuery.ParamByName('DESC').AsFloat := AItens[I].Desconto;
        LQuery.ParamByName('TOT').AsFloat := LTotalItem;
        LQuery.ExecSQL;
      end;

      RegistrarAuditoriaSegura('PEDIDO_COMPRA', 'INSERT', Result, '',
        ResumoAuditoria([
          'NUMERO=' + LNumero,
          'FORNECEDOR_ID=' + IntToStr(AFornecedorId),
          'ITENS=' + IntToStr(Length(AItens)),
          'SUBTOTAL=' + FloatToStr(LSubtotal),
          'DESCONTO=' + FloatToStr(ADesconto),
          'TOTAL=' + FloatToStr(LTotal),
          'STATUS=' + LStatus]));

      FConexao.Confirmar;
    except
      FConexao.Cancelar;
      raise;
    end;
  finally
    LQuery.Free;
  end;
end;

function TPedidoCompraService.QuantidadeItens(APedidoId: Int64): Integer;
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
      'SELECT COUNT(*) FROM PEDIDO_COMPRA_ITEM WHERE PEDIDO_COMPRA_ID = :PED';
    LQuery.ParamByName('PED').AsLargeInt := APedidoId;
    LQuery.Open;
    Result := LQuery.Fields[0].AsInteger;
  finally
    LQuery.Free;
  end;
end;

function TPedidoCompraService.ListarPedidos: TPedidosCompraResumo;
var
  LQuery: TSQLQuery;
  LCount: Integer;
begin
  Result := nil;
  LCount := 0;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT PC.ID, PC.NUMERO, PC.STATUS, PC.TOTAL, PC.DATA_EMISSAO, ' +
      '  COALESCE(F.NOME, '''') AS FORNECEDOR_NOME ' +
      'FROM PEDIDO_COMPRA PC ' +
      'LEFT JOIN PESSOA F ON F.ID = PC.FORNECEDOR_ID ' +
      'WHERE PC.EMPRESA_ID = :EMP ' +
      'ORDER BY PC.ID DESC';
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.Open;
    while not LQuery.EOF do
    begin
      if LCount >= Length(Result) then
        SetLength(Result, LCount + 16);
      Result[LCount].Id := LQuery.FieldByName('ID').AsLargeInt;
      Result[LCount].Numero := Trim(LQuery.FieldByName('NUMERO').AsString);
      Result[LCount].FornecedorNome :=
        Trim(LQuery.FieldByName('FORNECEDOR_NOME').AsString);
      Result[LCount].Status :=
        UpperCase(Trim(LQuery.FieldByName('STATUS').AsString));
      Result[LCount].Total := LQuery.FieldByName('TOTAL').AsFloat;
      if LQuery.FieldByName('DATA_EMISSAO').IsNull then
        Result[LCount].DataEmissao := 0
      else
        Result[LCount].DataEmissao :=
          LQuery.FieldByName('DATA_EMISSAO').AsDateTime;
      Inc(LCount);
      LQuery.Next;
    end;
    SetLength(Result, LCount);
  finally
    LQuery.Free;
  end;
end;

function TPedidoCompraService.CarregarPedido(
  APedidoId: Int64): TPedidoCompraCarregado;
var
  LQuery: TSQLQuery;
  LCount: Integer;
  LDescricao: string;
begin
  Result.Id := 0;
  Result.Numero := '';
  Result.FornecedorId := 0;
  Result.FornecedorNome := '';
  Result.Status := '';
  Result.Subtotal := 0;
  Result.Desconto := 0;
  Result.Total := 0;
  Result.DataEmissao := 0;
  Result.DataEntrega := 0;
  Result.Observacoes := '';
  Result.NotaEntradaId := 0;
  Result.Itens := nil;

  if APedidoId <= 0 then
    raise Exception.Create('Pedido de compra não encontrado.');

  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT PC.ID, PC.NUMERO, PC.FORNECEDOR_ID, PC.STATUS, PC.SUBTOTAL, ' +
      '  PC.DESCONTO, PC.TOTAL, PC.DATA_EMISSAO, PC.DATA_ENTREGA, ' +
      '  PC.OBSERVACOES, COALESCE(PC.NOTA_ENTRADA_ID, 0) AS NOTA_ID, ' +
      '  COALESCE(F.NOME, '''') AS FORNECEDOR_NOME ' +
      'FROM PEDIDO_COMPRA PC ' +
      'LEFT JOIN PESSOA F ON F.ID = PC.FORNECEDOR_ID ' +
      'WHERE PC.ID = :ID AND PC.EMPRESA_ID = :EMP';
    LQuery.ParamByName('ID').AsLargeInt := APedidoId;
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.Open;
    if LQuery.IsEmpty then
      raise Exception.Create('Pedido de compra não encontrado.');

    Result.Id := APedidoId;
    Result.Numero := Trim(LQuery.FieldByName('NUMERO').AsString);
    if not LQuery.FieldByName('FORNECEDOR_ID').IsNull then
      Result.FornecedorId := LQuery.FieldByName('FORNECEDOR_ID').AsLargeInt;
    Result.FornecedorNome := Trim(LQuery.FieldByName('FORNECEDOR_NOME').AsString);
    Result.Status := UpperCase(Trim(LQuery.FieldByName('STATUS').AsString));
    Result.Subtotal := LQuery.FieldByName('SUBTOTAL').AsFloat;
    Result.Desconto := LQuery.FieldByName('DESCONTO').AsFloat;
    Result.Total := LQuery.FieldByName('TOTAL').AsFloat;
    if not LQuery.FieldByName('DATA_EMISSAO').IsNull then
      Result.DataEmissao := LQuery.FieldByName('DATA_EMISSAO').AsDateTime;
    if not LQuery.FieldByName('DATA_ENTREGA').IsNull then
      Result.DataEntrega := LQuery.FieldByName('DATA_ENTREGA').AsDateTime;
    Result.Observacoes := LQuery.FieldByName('OBSERVACOES').AsString;
    Result.NotaEntradaId := LQuery.FieldByName('NOTA_ID').AsLargeInt;
    LQuery.Close;

    LQuery.SQL.Text :=
      'SELECT I.MATERIAL_ID, I.QUANTIDADE, I.VALOR_UNITARIO, ' +
      '  I.DESCONTO, I.VALOR_TOTAL, COALESCE(M.DESCRICAO, '''') AS DESCRICAO ' +
      'FROM PEDIDO_COMPRA_ITEM I ' +
      'LEFT JOIN MATERIAL M ON M.ID = I.MATERIAL_ID ' +
      'WHERE I.PEDIDO_COMPRA_ID = :ID ORDER BY I.ID';
    LQuery.ParamByName('ID').AsLargeInt := APedidoId;
    LQuery.Open;
    LCount := 0;
    while not LQuery.EOF do
    begin
      if LCount >= Length(Result.Itens) then
        SetLength(Result.Itens, LCount + 16);
      Result.Itens[LCount].MaterialId :=
        LQuery.FieldByName('MATERIAL_ID').AsLargeInt;
      LDescricao := Trim(LQuery.FieldByName('DESCRICAO').AsString);
      if LDescricao = '' then
        LDescricao := 'Material ' +
          IntToStr(Result.Itens[LCount].MaterialId);
      Result.Itens[LCount].Descricao := LDescricao;
      Result.Itens[LCount].Quantidade :=
        LQuery.FieldByName('QUANTIDADE').AsFloat;
      Result.Itens[LCount].ValorUnitario :=
        LQuery.FieldByName('VALOR_UNITARIO').AsFloat;
      Result.Itens[LCount].Desconto := LQuery.FieldByName('DESCONTO').AsFloat;
      Result.Itens[LCount].Total := LQuery.FieldByName('VALOR_TOTAL').AsFloat;
      Inc(LCount);
      LQuery.Next;
    end;
    SetLength(Result.Itens, LCount);
  finally
    LQuery.Free;
  end;
end;

function TPedidoCompraService.AtualizarPedido(APedidoId,
  AFornecedorId: Int64; const AItens: TItensCompraEntrada;
  ADesconto: Double; const AObservacoes: string; ADataEmissao: TDateTime;
  ADataEntrega: TDateTime): Boolean;
var
  LQuery: TSQLQuery;
  LNumero, LStatus: string;
  LFornecedorAntes, LNotaAntes: Int64;
  LSubtotalAntes, LDescontoAntes, LTotalAntes: Double;
  LDataEmissaoAntes, LDataEmissao: TDateTime;
  LSubtotal, LTotal, LTotalItem: Double;
  I: Integer;
begin
  Result := False;
  if APedidoId <= 0 then
    raise Exception.Create('Pedido de compra não encontrado.');

  { estado atual na empresa da sessão }
  LFornecedorAntes := 0;
  LNotaAntes := 0;
  LSubtotalAntes := 0;
  LDescontoAntes := 0;
  LTotalAntes := 0;
  LDataEmissaoAntes := 0;
  LNumero := '';
  LStatus := '';
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT NUMERO, FORNECEDOR_ID, STATUS, SUBTOTAL, DESCONTO, TOTAL, ' +
      '  DATA_EMISSAO, COALESCE(NOTA_ENTRADA_ID, 0) AS NOTA_ID ' +
      'FROM PEDIDO_COMPRA WHERE ID = :ID AND EMPRESA_ID = :EMP';
    LQuery.ParamByName('ID').AsLargeInt := APedidoId;
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.Open;
    if LQuery.IsEmpty then
      raise Exception.Create('Pedido de compra não encontrado.');
    LNumero := Trim(LQuery.FieldByName('NUMERO').AsString);
    if not LQuery.FieldByName('FORNECEDOR_ID').IsNull then
      LFornecedorAntes := LQuery.FieldByName('FORNECEDOR_ID').AsLargeInt;
    LStatus := UpperCase(Trim(LQuery.FieldByName('STATUS').AsString));
    LSubtotalAntes := LQuery.FieldByName('SUBTOTAL').AsFloat;
    LDescontoAntes := LQuery.FieldByName('DESCONTO').AsFloat;
    LTotalAntes := LQuery.FieldByName('TOTAL').AsFloat;
    if not LQuery.FieldByName('DATA_EMISSAO').IsNull then
      LDataEmissaoAntes := LQuery.FieldByName('DATA_EMISSAO').AsDateTime;
    LNotaAntes := LQuery.FieldByName('NOTA_ID').AsLargeInt;
    LQuery.Close;
  finally
    LQuery.Free;
  end;

  if LStatus <> 'ABERTO' then
    raise Exception.Create(
      'Somente pedidos de compra em aberto podem ser alterados.');
  if LNotaAntes > 0 then
    raise Exception.Create(
      'Pedido de compra já possui nota de entrada vinculada e não pode ser alterado.');
  if not FornecedorValido(AFornecedorId) then
    raise Exception.Create('Selecione um fornecedor ativo.');
  ValidarItens(AItens);
  if ADesconto < 0 then
    raise Exception.Create('O desconto do pedido não pode ser negativo.');
  if Length(AObservacoes) > TAMANHO_OBSERVACOES then
    raise Exception.CreateFmt('As observações devem ter no máximo %d caracteres.',
      [TAMANHO_OBSERVACOES]);

  LSubtotal := SubtotalDosItens(AItens);
  LTotal := TotalDoPedidoCompra(LSubtotal, ADesconto);
  if ADataEmissao > 0 then
    LDataEmissao := ADataEmissao
  else
    LDataEmissao := LDataEmissaoAntes;

  FConexao.IniciarTransacao;
  LQuery := TSQLQuery.Create(nil);
  try
    try
      LQuery.DataBase := FConexao.Connection;
      LQuery.Transaction := FConexao.Transaction;
      LQuery.SQL.Text :=
        'UPDATE PEDIDO_COMPRA SET FORNECEDOR_ID = :FORN, SUBTOTAL = :SUB, ' +
        '  DESCONTO = :DESC, TOTAL = :TOT, OBSERVACOES = :OBS, ' +
        '  DATA_EMISSAO = :DEMI, DATA_ENTREGA = :DENT ' +
        'WHERE ID = :ID AND EMPRESA_ID = :EMP AND STATUS = ''ABERTO'' ' +
        '  AND COALESCE(NOTA_ENTRADA_ID, 0) = 0';
      LQuery.ParamByName('FORN').AsLargeInt := AFornecedorId;
      LQuery.ParamByName('SUB').AsFloat := LSubtotal;
      LQuery.ParamByName('DESC').AsFloat := ADesconto;
      LQuery.ParamByName('TOT').AsFloat := LTotal;
      LQuery.ParamByName('OBS').AsString := Trim(AObservacoes);
      if LDataEmissao > 0 then
        LQuery.ParamByName('DEMI').AsDateTime := LDataEmissao
      else
        LQuery.ParamByName('DEMI').Clear;
      if ADataEntrega > 0 then
        LQuery.ParamByName('DENT').AsDateTime := ADataEntrega
      else
        LQuery.ParamByName('DENT').Clear;
      LQuery.ParamByName('ID').AsLargeInt := APedidoId;
      LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
      LQuery.ExecSQL;
      if LQuery.RowsAffected <> 1 then
        raise Exception.Create(
          'Somente pedidos de compra em aberto podem ser alterados.');

      { não há FK cascade no schema: regrava os itens do pedido }
      LQuery.SQL.Text :=
        'DELETE FROM PEDIDO_COMPRA_ITEM WHERE PEDIDO_COMPRA_ID = :PED';
      LQuery.ParamByName('PED').AsLargeInt := APedidoId;
      LQuery.ExecSQL;

      for I := 0 to High(AItens) do
      begin
        LTotalItem := TotalItemCompra(AItens[I].Quantidade,
          AItens[I].ValorUnitario, AItens[I].Desconto);
        LQuery.SQL.Text :=
          'INSERT INTO PEDIDO_COMPRA_ITEM (PEDIDO_COMPRA_ID, MATERIAL_ID, ' +
          '  QUANTIDADE, VALOR_UNITARIO, DESCONTO, VALOR_TOTAL) ' +
          'VALUES (:PED, :MAT, :QTD, :VLR, :DESC, :TOT)';
        LQuery.ParamByName('PED').AsLargeInt := APedidoId;
        LQuery.ParamByName('MAT').AsLargeInt := AItens[I].MaterialId;
        LQuery.ParamByName('QTD').AsFloat := AItens[I].Quantidade;
        LQuery.ParamByName('VLR').AsFloat := AItens[I].ValorUnitario;
        LQuery.ParamByName('DESC').AsFloat := AItens[I].Desconto;
        LQuery.ParamByName('TOT').AsFloat := LTotalItem;
        LQuery.ExecSQL;
      end;

      RegistrarAuditoriaSegura('PEDIDO_COMPRA', 'U', APedidoId,
        ResumoAuditoria([
          'NUMERO=' + LNumero,
          'FORNECEDOR_ID=' + IntToStr(LFornecedorAntes),
          'STATUS=' + LStatus,
          'SUBTOTAL=' + FloatToStr(LSubtotalAntes),
          'DESCONTO=' + FloatToStr(LDescontoAntes),
          'TOTAL=' + FloatToStr(LTotalAntes)]),
        ResumoAuditoria([
          'NUMERO=' + LNumero,
          'FORNECEDOR_ID=' + IntToStr(AFornecedorId),
          'STATUS=' + LStatus,
          'ITENS=' + IntToStr(Length(AItens)),
          'SUBTOTAL=' + FloatToStr(LSubtotal),
          'DESCONTO=' + FloatToStr(ADesconto),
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

function TPedidoCompraService.CancelarPedido(APedidoId: Int64): Boolean;
var
  LQuery: TSQLQuery;
  LStatus, LNumero, LNotaStatus: string;
  LNotaId: Int64;
begin
  Result := False;
  if APedidoId <= 0 then
    raise Exception.Create('Pedido de compra não encontrado.');
  LStatus := '';
  LNumero := '';
  LNotaId := 0;
  LNotaStatus := '';

  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT NUMERO, STATUS, COALESCE(NOTA_ENTRADA_ID, 0) AS NOTA_ID ' +
      'FROM PEDIDO_COMPRA WHERE ID = :ID AND EMPRESA_ID = :EMP';
    LQuery.ParamByName('ID').AsLargeInt := APedidoId;
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.Open;
    if LQuery.IsEmpty then
      raise Exception.Create('Pedido de compra não encontrado.');
    LNumero := Trim(LQuery.FieldByName('NUMERO').AsString);
    LStatus := UpperCase(Trim(LQuery.FieldByName('STATUS').AsString));
    LNotaId := LQuery.FieldByName('NOTA_ID').AsLargeInt;
    LQuery.Close;

    if LStatus = 'CANCELADO' then
      raise Exception.Create('O pedido de compra já está cancelado.');
    if (LStatus <> 'ABERTO') and (LStatus <> 'CONFIRMADO') then
      raise Exception.Create('Status do pedido de compra inválido.');

    if LNotaId > 0 then
    begin
      LQuery.SQL.Text :=
        'SELECT STATUS FROM NOTA_ENTRADA WHERE ID = :ID AND EMPRESA_ID = :EMP';
      LQuery.ParamByName('ID').AsLargeInt := LNotaId;
      LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
      LQuery.Open;
      if not LQuery.IsEmpty then
        LNotaStatus := UpperCase(Trim(LQuery.FieldByName('STATUS').AsString));
      LQuery.Close;
      if LNotaStatus <> 'C' then
        raise Exception.CreateFmt(
          'Pedido de compra está vinculado à nota de entrada nº %d. ' +
          'Cancele a nota antes de cancelar o pedido.', [LNotaId]);
    end;

    FConexao.IniciarTransacao;
    try
      LQuery.SQL.Text :=
        'UPDATE PEDIDO_COMPRA SET STATUS = ''CANCELADO'' ' +
        'WHERE ID = :ID AND EMPRESA_ID = :EMP AND STATUS = :ATUAL';
      LQuery.ParamByName('ID').AsLargeInt := APedidoId;
      LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
      LQuery.ParamByName('ATUAL').AsString := LStatus;
      LQuery.ExecSQL;
      if LQuery.RowsAffected <> 1 then
        raise Exception.Create('Não foi possível cancelar o pedido de compra.');
      RegistrarAuditoriaSegura('PEDIDO_COMPRA', 'STATUS', APedidoId,
        ResumoAuditoria(['NUMERO=' + LNumero, 'STATUS=' + LStatus]),
        ResumoAuditoria(['NUMERO=' + LNumero, 'STATUS=CANCELADO']));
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

end.

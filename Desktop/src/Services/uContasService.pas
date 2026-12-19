unit uContasService;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Service de contas a pagar e a receber
  ------------------------------------------------------------
  Regras:
    - plano financeiro: usa o primeiro FINANCEIRO da empresa com
      TIPO 'P' (pagar) ou 'R' (receber); cria o padrão quando
      não existe. CONTA_PAGAR.FINANCEIRO_ID e
      CONTA_RECEBER.FINANCEIRO_ID usam o domínio DM_ID (NOT NULL);
    - criação: descrição obrigatória, valor maior que zero e
      vencimento informado; status 'A', parcela 1; cliente/
      fornecedor opcional (0 = sem vínculo), mas quando informado
      deve existir, estar ativo e pertencer à empresa/tipo correto;
    - baixa: aceita valor pago, juros e multa (>= 0). Pagamento
      parcial mantém a conta aberta e acumula VALOR_PAGO; quitação
      total (VALOR_PAGO + pagamento >= VALOR + JUROS + MULTA) marca
      STATUS 'P'. Apenas contas em aberto podem receber baixa.
    - estorno: conta paga ou parcialmente paga volta a 'A' e zera
      VALOR_PAGO/JUROS/MULTA/DATA_PAGAMENTO; conta sem pagamento
      registrado ou cancelada é recusada.
    - listagem: período de vencimento, filtro de status e pesquisa
      por fornecedor/cliente/descrição, sempre no escopo da empresa
      da sessão e em ordem de vencimento.

  Toda escrita abre e confirma a própria transação e registra
  auditoria em LOG_SISTEMA.
  ============================================================ }

interface

uses
  Classes, SysUtils, SQLDB, uConexao;

type
  { TContasService }
  TContasService = class
  private
    FConexao: TConexao;

    function GarantirPlano(ATipo: Char; const ADescricao: string): Int64;
    procedure ValidarConta(const ADescricao: string; AValor: Double;
      AVencimento: TDateTime);
    procedure ValidarPessoaVinculo(AId: Int64; APagar: Boolean);
    procedure BaixarConta(const ATabela, AEntidade: string; AId: Int64;
      AValorPago, AJuros, AMulta: Double);
    procedure EstornarConta(const ATabela, AEntidade: string; AId: Int64);
    procedure CarregarContas(AQuery: TSQLQuery; ADataInicio, ADataFim: TDateTime;
      const AStatus, AFiltro: string; APagar: Boolean);
  public
    constructor Create;

    { Plano financeiro da empresa (cria o padrão quando não existe). }
    function GarantirFinanceiroPagar: Int64;
    function GarantirFinanceiroReceber: Int64;

    { Cria a conta em aberto e devolve o ID gerado. }
    function CriarContaPagar(const ADescricao: string; AValor: Double;
      AVencimento: TDateTime; AFornecedorId: Int64 = 0): Int64;
    function CriarContaReceber(const ADescricao: string; AValor: Double;
      AVencimento: TDateTime; AClienteId: Int64 = 0): Int64;

    { Baixa total ou parcial. AValorPago <= 0 usa o saldo em aberto.
      AJuros/AMulta substituem os valores atuais da conta. }
    procedure BaixarContaPagar(AId: Int64; AValorPago: Double = 0;
      AJuros: Double = 0; AMulta: Double = 0);
    procedure BaixarContaReceber(AId: Int64; AValorPago: Double = 0;
      AJuros: Double = 0; AMulta: Double = 0);

    { Estorna a baixa (total/parcial) e devolve a conta para aberta. }
    procedure EstornarContaPagar(AId: Int64);
    procedure EstornarContaReceber(AId: Int64);

    { Resolve cliente/fornecedor ativo da empresa pelo nome ou CPF/CNPJ.
      Texto vazio devolve 0 (sem vínculo). Levanta exceção se não achar. }
    function ResolverPessoaId(const ATexto: string; APagar: Boolean): Int64;

    { Preenche AQuery com as contas do período. AStatus: '' = todas,
      'A' = abertas, 'P' = pagas, 'C' = canceladas. AFiltro pesquisa
      no nome e na descrição. }
    procedure CarregarContasPagar(AQuery: TSQLQuery;
      ADataInicio, ADataFim: TDateTime;
      const AStatus: string = ''; const AFiltro: string = '');
    procedure CarregarContasReceber(AQuery: TSQLQuery;
      ADataInicio, ADataFim: TDateTime;
      const AStatus: string = ''; const AFiltro: string = '');
  end;

implementation

uses
  uSessao, uAuditoria;

const
  { CONTA_PAGAR e CONTA_RECEBER não têm coluna própria de filtro de
    texto: o CAST do parâmetro evita "string right truncation" quando
    o texto digitado é maior que a coluna (mesma lição do caixa). }
  SQL_FILTRO_TEXTO = 'VARCHAR(1000)';

constructor TContasService.Create;
begin
  inherited Create;
  FConexao := TConexao.GetInstance;
end;

function TContasService.GarantirPlano(ATipo: Char;
  const ADescricao: string): Int64;
var
  LQuery: TSQLQuery;
begin
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT FIRST 1 ID FROM FINANCEIRO ' +
      'WHERE EMPRESA_ID = :EMP AND TIPO = :TIPO ORDER BY ID';
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.ParamByName('TIPO').AsString := ATipo;
    LQuery.Open;
    if not LQuery.IsEmpty then
      Result := LQuery.FieldByName('ID').AsLargeInt
    else
    begin
      LQuery.Close;
      LQuery.SQL.Text :=
        'INSERT INTO FINANCEIRO (EMPRESA_ID, TIPO, DESCRICAO, STATUS) ' +
        'VALUES (:EMP, :TIPO, :DESC, ''A'') RETURNING ID';
      LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
      LQuery.ParamByName('TIPO').AsString := ATipo;
      LQuery.ParamByName('DESC').AsString := ADescricao;
      LQuery.Open;
      Result := LQuery.FieldByName('ID').AsLargeInt;
    end;
  finally
    LQuery.Free;
  end;
end;

function TContasService.GarantirFinanceiroPagar: Int64;
begin
  Result := GarantirPlano('P', 'Contas a pagar de compras');
end;

function TContasService.GarantirFinanceiroReceber: Int64;
begin
  Result := GarantirPlano('R', 'Contas a receber de vendas');
end;

procedure TContasService.ValidarConta(const ADescricao: string;
  AValor: Double; AVencimento: TDateTime);
begin
  if Trim(ADescricao) = '' then
    raise Exception.Create('Informe a descrição da conta.');
  if AValor <= 0 then
    raise Exception.Create('O valor da conta deve ser maior que zero.');
  if AVencimento = 0 then
    raise Exception.Create('Informe o vencimento da conta.');
end;

procedure TContasService.ValidarPessoaVinculo(AId: Int64; APagar: Boolean);
var
  LQuery: TSQLQuery;
  LTipo, LAtivo: string;
begin
  if AId <= 0 then
    Exit;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT TIPO, ATIVO, EMPRESA_ID FROM PESSOA WHERE ID = :ID';
    LQuery.ParamByName('ID').AsLargeInt := AId;
    LQuery.Open;
    if LQuery.IsEmpty then
      raise Exception.Create('Pessoa vinculada não encontrada.');
    if LQuery.FieldByName('EMPRESA_ID').AsLargeInt <> TSessao.GetInstance.EmpresaId then
      raise Exception.Create('A pessoa vinculada não pertence à empresa da sessão.');
    LTipo := Trim(UpperCase(LQuery.FieldByName('TIPO').AsString));
    LAtivo := Trim(UpperCase(LQuery.FieldByName('ATIVO').AsString));
    if (LAtivo <> '') and (LAtivo <> 'A') then
      raise Exception.Create('A pessoa vinculada está inativa.');
    if APagar and (LTipo <> 'F') then
      raise Exception.Create('Selecione um fornecedor ativo para a conta a pagar.');
    if (not APagar) and (LTipo <> 'C') then
      raise Exception.Create('Selecione um cliente ativo para a conta a receber.');
  finally
    LQuery.Free;
  end;
end;

function TContasService.ResolverPessoaId(const ATexto: string;
  APagar: Boolean): Int64;
var
  LQuery: TSQLQuery;
  LBusca, LTipo, LTipoNome: string;
begin
  LBusca := Trim(ATexto);
  if LBusca = '' then
    Exit(0);
  if APagar then
  begin
    LTipo := 'F';
    LTipoNome := 'Fornecedor';
  end
  else
  begin
    LTipo := 'C';
    LTipoNome := 'Cliente';
  end;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT FIRST 1 ID FROM PESSOA ' +
      'WHERE EMPRESA_ID = :EMP AND TIPO = :TIPO AND ATIVO = ''A'' ' +
      '  AND (UPPER(COALESCE(NOME, '''')) = UPPER(:BUSCA) ' +
      '    OR UPPER(COALESCE(NOME_FANTASIA, '''')) = UPPER(:BUSCA) ' +
      '    OR COALESCE(CPF_CNPJ, '''') = :BUSCA) ' +
      'ORDER BY ID';
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.ParamByName('TIPO').AsString := LTipo;
    LQuery.ParamByName('BUSCA').AsString := LBusca;
    LQuery.Open;
    if LQuery.IsEmpty then
      raise Exception.Create(LTipoNome + ' não encontrado (nome/CPF/CNPJ) na empresa.');
    Result := LQuery.FieldByName('ID').AsLargeInt;
  finally
    LQuery.Free;
  end;
end;
function TContasService.CriarContaPagar(const ADescricao: string;
  AValor: Double; AVencimento: TDateTime; AFornecedorId: Int64): Int64;
var
  LQuery: TSQLQuery;
  LFinanceiroId: Int64;
begin
  ValidarConta(ADescricao, AValor, AVencimento);

  FConexao.IniciarTransacao;
  LQuery := TSQLQuery.Create(nil);
  try
    try
      LQuery.DataBase := FConexao.Connection;
      LQuery.Transaction := FConexao.Transaction;

      ValidarPessoaVinculo(AFornecedorId, True);
      LFinanceiroId := GarantirFinanceiroPagar;

      LQuery.SQL.Text :=
        'INSERT INTO CONTA_PAGAR (EMPRESA_ID, FINANCEIRO_ID, FORNECEDOR_ID, ' +
        '  DESCRICAO, VALOR, DATA_VENCIMENTO, STATUS, PARCELA, VALOR_JUROS, VALOR_MULTA) ' +
        'VALUES (:EMP, :FIN, :FOR, :DESC, :VLR, :VENC, ''A'', 1, 0, 0) ' +
        'RETURNING ID';
      LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
      LQuery.ParamByName('FIN').AsLargeInt := LFinanceiroId;
      LQuery.ParamByName('FOR').AsLargeInt := AFornecedorId;
      LQuery.ParamByName('DESC').AsString := Trim(ADescricao);
      LQuery.ParamByName('VLR').AsFloat := AValor;
      LQuery.ParamByName('VENC').AsDate := AVencimento;
      LQuery.Open;
      Result := LQuery.FieldByName('ID').AsLargeInt;
      LQuery.Close;

      RegistrarAuditoriaSegura('CONTA_PAGAR', 'INSERT', Result, '',
        ResumoAuditoria([
          'DESCRICAO=' + Trim(ADescricao),
          'VALOR=' + FloatToStr(AValor),
          'VENCIMENTO=' + DateToStr(AVencimento),
          'FORNECEDOR_ID=' + IntToStr(AFornecedorId),
          'STATUS=A']));

      FConexao.Confirmar;
    except
      FConexao.Cancelar;
      raise;
    end;
  finally
    LQuery.Free;
  end;
end;

function TContasService.CriarContaReceber(const ADescricao: string;
  AValor: Double; AVencimento: TDateTime; AClienteId: Int64): Int64;
var
  LQuery: TSQLQuery;
  LFinanceiroId: Int64;
begin
  ValidarConta(ADescricao, AValor, AVencimento);

  FConexao.IniciarTransacao;
  LQuery := TSQLQuery.Create(nil);
  try
    try
      LQuery.DataBase := FConexao.Connection;
      LQuery.Transaction := FConexao.Transaction;

      ValidarPessoaVinculo(AClienteId, False);
      LFinanceiroId := GarantirFinanceiroReceber;

      LQuery.SQL.Text :=
        'INSERT INTO CONTA_RECEBER (EMPRESA_ID, FINANCEIRO_ID, CLIENTE_ID, ' +
        '  DESCRICAO, VALOR, DATA_VENCIMENTO, STATUS, PARCELA, VALOR_JUROS, VALOR_MULTA) ' +
        'VALUES (:EMP, :FIN, :CLI, :DESC, :VLR, :VENC, ''A'', 1, 0, 0) ' +
        'RETURNING ID';
      LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
      LQuery.ParamByName('FIN').AsLargeInt := LFinanceiroId;
      LQuery.ParamByName('CLI').AsLargeInt := AClienteId;
      LQuery.ParamByName('DESC').AsString := Trim(ADescricao);
      LQuery.ParamByName('VLR').AsFloat := AValor;
      LQuery.ParamByName('VENC').AsDate := AVencimento;
      LQuery.Open;
      Result := LQuery.FieldByName('ID').AsLargeInt;
      LQuery.Close;

      RegistrarAuditoriaSegura('CONTA_RECEBER', 'INSERT', Result, '',
        ResumoAuditoria([
          'DESCRICAO=' + Trim(ADescricao),
          'VALOR=' + FloatToStr(AValor),
          'VENCIMENTO=' + DateToStr(AVencimento),
          'CLIENTE_ID=' + IntToStr(AClienteId),
          'STATUS=A']));

      FConexao.Confirmar;
    except
      FConexao.Cancelar;
      raise;
    end;
  finally
    LQuery.Free;
  end;
end;

procedure TContasService.BaixarConta(const ATabela, AEntidade: string;
  AId: Int64; AValorPago, AJuros, AMulta: Double);
var
  LQuery: TSQLQuery;
  LStatus: string;
  LValor, LJaPago, LSaldo, LNovoPago, LTotalDevido: Double;
  LQuitado: Boolean;
  LNovoStatus: string;
begin
  if AId <= 0 then
    raise Exception.Create(AEntidade + ': ID inválido.');
  if AJuros < 0 then
    raise Exception.Create('Os juros não podem ser negativos.');
  if AMulta < 0 then
    raise Exception.Create('A multa não pode ser negativa.');

  FConexao.IniciarTransacao;
  LQuery := TSQLQuery.Create(nil);
  try
    try
      LQuery.DataBase := FConexao.Connection;
      LQuery.Transaction := FConexao.Transaction;

      LQuery.SQL.Text :=
        'SELECT STATUS, COALESCE(VALOR, 0) AS VALOR, COALESCE(VALOR_PAGO, 0) AS VALOR_PAGO ' +
        'FROM ' + ATabela +
        ' WHERE ID = :ID AND EMPRESA_ID = :EMP';
      LQuery.ParamByName('ID').AsLargeInt := AId;
      LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
      LQuery.Open;
      if LQuery.IsEmpty then
        raise Exception.Create(AEntidade + ' não encontrada.');
      LStatus := Trim(LQuery.FieldByName('STATUS').AsString);
      LValor := LQuery.FieldByName('VALOR').AsFloat;
      LJaPago := LQuery.FieldByName('VALOR_PAGO').AsFloat;
      LQuery.Close;

      if LStatus <> 'A' then
        raise Exception.Create('Apenas contas em aberto podem receber baixa.');

      LTotalDevido := LValor + AJuros + AMulta;
      LSaldo := LTotalDevido - LJaPago;
      if LSaldo <= 0.0001 then
        raise Exception.Create('A conta já está quitada.');

      if AValorPago <= 0 then
        AValorPago := LSaldo;
      if AValorPago <= 0 then
        raise Exception.Create('O valor da baixa deve ser maior que zero.');
      if AValorPago - LSaldo > 0.0001 then
        raise Exception.Create('O valor da baixa não pode ser maior que o saldo em aberto (R$ ' +
          FormatFloat('#,##0.00', LSaldo) + ').');

      LNovoPago := LJaPago + AValorPago;
      LQuitado := LNovoPago + 0.0001 >= LTotalDevido;
      if LQuitado then
        LNovoStatus := 'P'
      else
        LNovoStatus := 'A';

      LQuery.SQL.Text :=
        'UPDATE ' + ATabela + ' SET STATUS = :STATUS, ' +
        '  DATA_PAGAMENTO = CURRENT_DATE, VALOR_PAGO = :VALOR_PAGO, ' +
        '  VALOR_JUROS = :JUROS, VALOR_MULTA = :MULTA';
      if ATabela = 'CONTA_RECEBER' then
        LQuery.SQL.Text := LQuery.SQL.Text +
          ', DATA_RECEBIMENTO = CURRENT_DATE, VALOR_RECEBIDO = :VALOR_PAGO2';
      LQuery.SQL.Text := LQuery.SQL.Text +
        ' WHERE ID = :ID AND EMPRESA_ID = :EMP AND STATUS = ''A''';
      LQuery.ParamByName('STATUS').AsString := LNovoStatus;
      LQuery.ParamByName('VALOR_PAGO').AsFloat := LNovoPago;
      LQuery.ParamByName('JUROS').AsFloat := AJuros;
      LQuery.ParamByName('MULTA').AsFloat := AMulta;
      if ATabela = 'CONTA_RECEBER' then
        LQuery.ParamByName('VALOR_PAGO2').AsFloat := LNovoPago;
      LQuery.ParamByName('ID').AsLargeInt := AId;
      LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
      LQuery.ExecSQL;
      if LQuery.RowsAffected <> 1 then
        raise Exception.Create('Não foi possível baixar a conta (status alterado).');

      RegistrarAuditoriaSegura(ATabela, 'BAIXA', AId,
        ResumoAuditoria([
          'STATUS=' + LStatus,
          'VALOR=' + FloatToStr(LValor),
          'VALOR_PAGO=' + FloatToStr(LJaPago),
          'JUROS=0',
          'MULTA=0']),
        ResumoAuditoria([
          'STATUS=' + LNovoStatus,
          'VALOR=' + FloatToStr(LValor),
          'PAGAMENTO=' + FloatToStr(AValorPago),
          'VALOR_PAGO=' + FloatToStr(LNovoPago),
          'JUROS=' + FloatToStr(AJuros),
          'MULTA=' + FloatToStr(AMulta),
          'SALDO=' + FloatToStr(LTotalDevido - LNovoPago)]));

      FConexao.Confirmar;
    except
      FConexao.Cancelar;
      raise;
    end;
  finally
    LQuery.Free;
  end;
end;

procedure TContasService.EstornarConta(const ATabela, AEntidade: string;
  AId: Int64);
var
  LQuery: TSQLQuery;
  LStatus: string;
  LValor, LValorPago, LJuros, LMulta: Double;
begin
  if AId <= 0 then
    raise Exception.Create(AEntidade + ': ID inválido.');

  FConexao.IniciarTransacao;
  LQuery := TSQLQuery.Create(nil);
  try
    try
      LQuery.DataBase := FConexao.Connection;
      LQuery.Transaction := FConexao.Transaction;

      LQuery.SQL.Text :=
        'SELECT STATUS, COALESCE(VALOR, 0) AS VALOR, COALESCE(VALOR_PAGO, 0) AS VALOR_PAGO, ' +
        '  COALESCE(VALOR_JUROS, 0) AS VALOR_JUROS, COALESCE(VALOR_MULTA, 0) AS VALOR_MULTA ' +
        'FROM ' + ATabela +
        ' WHERE ID = :ID AND EMPRESA_ID = :EMP';
      LQuery.ParamByName('ID').AsLargeInt := AId;
      LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
      LQuery.Open;
      if LQuery.IsEmpty then
        raise Exception.Create(AEntidade + ' não encontrada.');
      LStatus := Trim(LQuery.FieldByName('STATUS').AsString);
      LValor := LQuery.FieldByName('VALOR').AsFloat;
      LValorPago := LQuery.FieldByName('VALOR_PAGO').AsFloat;
      LJuros := LQuery.FieldByName('VALOR_JUROS').AsFloat;
      LMulta := LQuery.FieldByName('VALOR_MULTA').AsFloat;
      LQuery.Close;

      if LStatus = 'C' then
        raise Exception.Create('Conta cancelada não pode ser estornada.');
      if (LStatus <> 'P') and (LValorPago <= 0.0001) then
        raise Exception.Create('Apenas contas baixadas (total ou parcial) podem ser estornadas.');

      LQuery.SQL.Text :=
        'UPDATE ' + ATabela + ' SET STATUS = ''A'', ' +
        '  DATA_PAGAMENTO = NULL, VALOR_PAGO = 0, VALOR_JUROS = 0, VALOR_MULTA = 0';
      if ATabela = 'CONTA_RECEBER' then
        LQuery.SQL.Text := LQuery.SQL.Text +
          ', DATA_RECEBIMENTO = NULL, VALOR_RECEBIDO = 0';
      LQuery.SQL.Text := LQuery.SQL.Text +
        ' WHERE ID = :ID AND EMPRESA_ID = :EMP AND STATUS <> ''C''';
      LQuery.ParamByName('ID').AsLargeInt := AId;
      LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
      LQuery.ExecSQL;
      if LQuery.RowsAffected <> 1 then
        raise Exception.Create('Não foi possível estornar a conta.');

      RegistrarAuditoriaSegura(ATabela, 'ESTORNO', AId,
        ResumoAuditoria([
          'STATUS=' + LStatus,
          'VALOR=' + FloatToStr(LValor),
          'VALOR_PAGO=' + FloatToStr(LValorPago),
          'JUROS=' + FloatToStr(LJuros),
          'MULTA=' + FloatToStr(LMulta)]),
        ResumoAuditoria([
          'STATUS=A',
          'VALOR_PAGO=0',
          'JUROS=0',
          'MULTA=0']));

      FConexao.Confirmar;
    except
      FConexao.Cancelar;
      raise;
    end;
  finally
    LQuery.Free;
  end;
end;

procedure TContasService.BaixarContaPagar(AId: Int64; AValorPago: Double;
  AJuros: Double; AMulta: Double);
begin
  BaixarConta('CONTA_PAGAR', 'Conta a pagar', AId, AValorPago, AJuros, AMulta);
end;

procedure TContasService.BaixarContaReceber(AId: Int64; AValorPago: Double;
  AJuros: Double; AMulta: Double);
begin
  BaixarConta('CONTA_RECEBER', 'Conta a receber', AId, AValorPago, AJuros, AMulta);
end;

procedure TContasService.EstornarContaPagar(AId: Int64);
begin
  EstornarConta('CONTA_PAGAR', 'Conta a pagar', AId);
end;

procedure TContasService.EstornarContaReceber(AId: Int64);
begin
  EstornarConta('CONTA_RECEBER', 'Conta a receber', AId);
end;

procedure TContasService.CarregarContas(AQuery: TSQLQuery;
  ADataInicio, ADataFim: TDateTime; const AStatus, AFiltro: string;
  APagar: Boolean);
var
  LSQL: string;
  LTabela, Alias, Juncao, CampoNome, CampoTipo: string;
begin
  if AQuery = nil then
    raise Exception.Create('CarregarContas: query não informada.');
  if ADataFim < ADataInicio then
    raise Exception.Create('A data final não pode ser anterior à inicial.');

  if APagar then
  begin
    LTabela := 'CONTA_PAGAR';
    Alias := 'CP';
    Juncao := 'LEFT JOIN PESSOA F ON F.ID = CP.FORNECEDOR_ID AND F.TIPO = ''F''';
    CampoNome := 'COALESCE(F.NOME_FANTASIA, F.NOME)';
    CampoTipo := 'FORNECEDOR';
  end
  else
  begin
    LTabela := 'CONTA_RECEBER';
    Alias := 'CR';
    Juncao := 'LEFT JOIN PESSOA C ON C.ID = CR.CLIENTE_ID AND C.TIPO = ''C''';
    CampoNome := 'C.NOME';
    CampoTipo := 'CLIENTE';
  end;

  LSQL :=
    'SELECT ' + Alias + '.ID, ' + CampoNome + ' AS ' + CampoTipo + ', ' +
    Alias + '.DESCRICAO, ' + Alias + '.VALOR, ' +
    'COALESCE(' + Alias + '.VALOR_JUROS, 0) AS VALOR_JUROS, ' +
    'COALESCE(' + Alias + '.VALOR_MULTA, 0) AS VALOR_MULTA, ' +
    Alias + '.DATA_VENCIMENTO, ' + Alias + '.DATA_PAGAMENTO, ' +
    'COALESCE(' + Alias + '.VALOR_PAGO, 0) AS VALOR_PAGO, ' +
    '(' + Alias + '.VALOR + COALESCE(' + Alias + '.VALOR_JUROS, 0) + COALESCE(' + Alias + '.VALOR_MULTA, 0) - COALESCE(' + Alias + '.VALOR_PAGO, 0)) AS SALDO, ' +
    'CASE ' + Alias + '.STATUS WHEN ''A'' THEN ''Aberta'' ' +
    'WHEN ''P'' THEN ''Paga'' WHEN ''C'' THEN ''Cancelada'' END AS STATUS_DESC ' +
    'FROM ' + LTabela + ' ' + Alias + ' ' + Juncao + ' ' +
    'WHERE ' + Alias + '.EMPRESA_ID = :EMP ' +
    '  AND ' + Alias + '.DATA_VENCIMENTO BETWEEN :DI AND :DF';

  if Trim(AStatus) <> '' then
    LSQL := LSQL + ' AND ' + Alias + '.STATUS = :STATUS';

  if Trim(AFiltro) <> '' then
    LSQL := LSQL + ' AND (UPPER(COALESCE(' + CampoNome + ', '''')) ' +
      'CONTAINING UPPER(CAST(:PESQ AS ' + SQL_FILTRO_TEXTO + '))' +
      ' OR UPPER(COALESCE(' + Alias + '.DESCRICAO, '''')) ' +
      'CONTAINING UPPER(CAST(:PESQ2 AS ' + SQL_FILTRO_TEXTO + ')))';

  LSQL := LSQL + ' ORDER BY ' + Alias + '.DATA_VENCIMENTO, ' + Alias + '.ID';

  AQuery.Close;
  AQuery.SQL.Text := LSQL;
  AQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
  AQuery.ParamByName('DI').AsDate := ADataInicio;
  AQuery.ParamByName('DF').AsDate := ADataFim;
  if Trim(AStatus) <> '' then
    AQuery.ParamByName('STATUS').AsString := Trim(AStatus);
  if Trim(AFiltro) <> '' then
  begin
    AQuery.ParamByName('PESQ').AsString := Trim(AFiltro);
    AQuery.ParamByName('PESQ2').AsString := Trim(AFiltro);
  end;
  AQuery.Open;
end;

procedure TContasService.CarregarContasPagar(AQuery: TSQLQuery;
  ADataInicio, ADataFim: TDateTime; const AStatus, AFiltro: string);
begin
  CarregarContas(AQuery, ADataInicio, ADataFim, AStatus, AFiltro, True);
end;

procedure TContasService.CarregarContasReceber(AQuery: TSQLQuery;
  ADataInicio, ADataFim: TDateTime; const AStatus, AFiltro: string);
begin
  CarregarContas(AQuery, ADataInicio, ADataFim, AStatus, AFiltro, False);
end;

end.

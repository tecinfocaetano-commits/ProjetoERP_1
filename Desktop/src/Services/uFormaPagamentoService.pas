unit uFormaPagamentoService;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - F4 - Service: Forma de Pagamento
  Descrição: Regras de negócio para Formas de Pagamento
             (tabela global, sem EMPRESA_ID).
             TIPO com 2 caracteres (DI/CC/CD/PI/BO/CH/TR), TEF
             'S'/'N' (padrão 'N'), STATUS e ATIVO mantidos
             sincronizados ('A'/'I'), exclusão bloqueada quando há
             lançamentos/notas/pedidos vinculados.
             SQL parametrizado e gravação em transação + auditoria.
  ============================================================ }

interface

uses
  Classes, SysUtils, SQLDB, uServiceBase, uRepositoryBase, uFormaPagamento;

type
  { TFormaPagamentoService }
  TFormaPagamentoService = class(TServiceBase)
  private
    FRepo: TRepositoryBase;
    procedure Validar(AObj: TFormaPagamento);
    procedure ValidarTamanho(const AValor, ACampo: string; AMaximo: Integer);
    procedure NormalizarStatus(AObj: TFormaPagamento);
    function PossuiVinculos(AId: Int64): Boolean;
  public
    constructor Create;
    destructor Destroy; override;

    function BuscarPorId(AId: Int64): TFormaPagamento;
    function BuscarTodos(const AFiltro: string = ''): TSQLQuery;
    function Inserir(AObj: TFormaPagamento): Int64;
    function Atualizar(AObj: TFormaPagamento): Boolean;
    function Excluir(AId: Int64): Boolean;
  end;

implementation

{ TFormaPagamentoService }

constructor TFormaPagamentoService.Create;
begin
  FRepo := TRepositoryBase.Create('FORMA_PAGAMENTO');
  inherited Create(FRepo);
end;

destructor TFormaPagamentoService.Destroy;
begin
  FRepo.Free;
  inherited Destroy;
end;

procedure TFormaPagamentoService.ValidarTamanho(const AValor,
  ACampo: string; AMaximo: Integer);
begin
  if Length(AValor) > AMaximo then
    raise Exception.CreateFmt(
      'O campo "%s" deve ter no máximo %d caracteres.', [ACampo, AMaximo]);
end;

procedure TFormaPagamentoService.NormalizarStatus(AObj: TFormaPagamento);
var
  LStatus, LAtivo: string;
begin
  LStatus := UpperCase(Trim(AObj.Status));
  LAtivo := UpperCase(Trim(AObj.Ativo));
  if (LStatus <> '') and (LStatus <> 'A') and (LStatus <> 'I') then
    raise Exception.Create('Status inválido (use A ou I).');
  if (LAtivo <> '') and (LAtivo <> 'A') and (LAtivo <> 'I') then
    raise Exception.Create('Situação inválida (use A ou I).');
  if LStatus = '' then
    LStatus := LAtivo;
  if LAtivo = '' then
    LAtivo := LStatus;
  if LStatus = '' then
    LStatus := 'A';
  { STATUS e ATIVO sempre espelham o mesmo valor }
  if (LStatus = 'I') or (LAtivo = 'I') then
    LStatus := 'I'
  else
    LStatus := 'A';
  AObj.Status := LStatus;
  AObj.Ativo := LStatus;
end;

procedure TFormaPagamentoService.Validar(AObj: TFormaPagamento);
begin
  ValidarCampoObrigatorio(AObj.Descricao, 'Descrição');
  ValidarTamanho(AObj.Descricao, 'Descrição', 100);

  AObj.Tipo := UpperCase(Trim(AObj.Tipo));
  if AObj.Tipo = '' then
    AObj.Tipo := 'DI';
  if Length(AObj.Tipo) <> 2 then
    raise Exception.Create(
      'O Tipo da forma de pagamento deve ter 2 caracteres (ex.: DI, CC, CD, PI, BO, CH, TR).');

  AObj.Tef := UpperCase(Trim(AObj.Tef));
  if AObj.Tef = '' then
    AObj.Tef := 'N';
  if (AObj.Tef <> 'S') and (AObj.Tef <> 'N') then
    raise Exception.Create('O campo TEF deve ser S ou N.');

  NormalizarStatus(AObj);
end;

function TFormaPagamentoService.PossuiVinculos(AId: Int64): Boolean;
var
  LQuery: TSQLQuery;
begin
  Result := False;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := Conexao.Connection;
    LQuery.Transaction := Conexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT (SELECT COUNT(*) FROM FINANCEIRO WHERE FORMA_PAGAMENTO_ID = :ID) + ' +
      '(SELECT COUNT(*) FROM MOVIMENTO_CAIXA WHERE FORMA_PAGAMENTO_ID = :ID) + ' +
      '(SELECT COUNT(*) FROM NOTA_ENTRADA WHERE FORMA_PAGAMENTO_ID = :ID) + ' +
      '(SELECT COUNT(*) FROM NOTA_SAIDA WHERE FORMA_PAGAMENTO_ID = :ID) + ' +
      '(SELECT COUNT(*) FROM PAGAMENTO WHERE FORMA_PAGAMENTO_ID = :ID) + ' +
      '(SELECT COUNT(*) FROM PEDIDO_VENDA WHERE FORMA_PAGAMENTO_ID = :ID) ' +
      'FROM RDB$DATABASE';
    LQuery.ParamByName('ID').AsLargeInt := AId;
    LQuery.Open;
    try
      Result := LQuery.Fields[0].AsLargeInt > 0;
    finally
      LQuery.Close;
    end;
  finally
    LQuery.Free;
  end;
end;

function TFormaPagamentoService.BuscarPorId(AId: Int64): TFormaPagamento;
var
  LQuery: TSQLQuery;
begin
  Result := nil;
  LQuery := FRepo.BuscarPorId(AId);
  try
    if not LQuery.IsEmpty then
    begin
      Result := TFormaPagamento.Create;
      Result.Id := LQuery.FieldByName('ID').AsLargeInt;
      Result.Descricao := LQuery.FieldByName('DESCRICAO').AsString;
      Result.Tipo := Trim(LQuery.FieldByName('TIPO').AsString);
      if Result.Tipo = '' then
        Result.Tipo := 'DI';
      Result.Tef := Trim(LQuery.FieldByName('TEF').AsString);
      if Result.Tef = '' then
        Result.Tef := 'N';
      Result.Status := Trim(LQuery.FieldByName('STATUS').AsString);
      if Result.Status = '' then
        Result.Status := 'A';
      Result.Ativo := Trim(LQuery.FieldByName('ATIVO').AsString);
      if Result.Ativo = '' then
        Result.Ativo := Result.Status;
    end;
  finally
    if LQuery.Active then
      LQuery.Close;
  end;
end;

function TFormaPagamentoService.BuscarTodos(
  const AFiltro: string): TSQLQuery;
begin
  if Trim(AFiltro) = '' then
    Result := FRepo.BuscarTodosParam('', [], [], 'DESCRICAO')
  else
    Result := FRepo.BuscarTodosParam(
      'UPPER(CAST(DESCRICAO AS VARCHAR(1000))) CONTAINING UPPER(:T) OR ' +
      'UPPER(CAST(COALESCE(TIPO, '''') AS VARCHAR(1000))) CONTAINING UPPER(:T)',
      ['T'], [AFiltro], 'DESCRICAO');
end;

function TFormaPagamentoService.Inserir(AObj: TFormaPagamento): Int64;
const
  CAMPOS = 'DESCRICAO, TIPO, TEF, STATUS, ATIVO';
  VALORES_PARAM = ':DESC, :TIPO, :TEF, :STATUS, :ATIVO';
begin
  Validar(AObj);
  Conexao.IniciarTransacao;
  try
    Result := FRepo.InserirParamNNaTransacao(
      CAMPOS, VALORES_PARAM,
      ['DESC', 'TIPO', 'TEF', 'STATUS', 'ATIVO'],
      [Trim(AObj.Descricao), AObj.Tipo, AObj.Tef, AObj.Status, AObj.Ativo],
      []);
    LogOperacao('FORMA_PAGAMENTO', 'I', Result);
    Conexao.Confirmar;
  except
    Conexao.Cancelar;
    raise;
  end;
end;

function TFormaPagamentoService.Atualizar(AObj: TFormaPagamento): Boolean;
const
  CAMPOS_PARAM = 'DESCRICAO = :DESC, TIPO = :TIPO, TEF = :TEF, ' +
                 'STATUS = :STATUS, ATIVO = :ATIVO';
begin
  ValidarId(AObj.Id, 'Forma de Pagamento');
  Validar(AObj);
  Conexao.IniciarTransacao;
  try
    Result := FRepo.AtualizarParamNNaTransacao(
      AObj.Id, CAMPOS_PARAM,
      ['DESC', 'TIPO', 'TEF', 'STATUS', 'ATIVO'],
      [Trim(AObj.Descricao), AObj.Tipo, AObj.Tef, AObj.Status, AObj.Ativo],
      []);
    LogOperacao('FORMA_PAGAMENTO', 'U', AObj.Id);
    Conexao.Confirmar;
  except
    Conexao.Cancelar;
    raise;
  end;
end;

function TFormaPagamentoService.Excluir(AId: Int64): Boolean;
begin
  ValidarId(AId, 'Forma de Pagamento');
  if PossuiVinculos(AId) then
    raise Exception.Create(
      'Esta forma de pagamento está vinculada a lançamentos e não pode ser excluída.');
  Conexao.IniciarTransacao;
  try
    Result := FRepo.ExcluirNaTransacao(AId);
    LogOperacao('FORMA_PAGAMENTO', 'D', AId);
    Conexao.Confirmar;
  except
    Conexao.Cancelar;
    raise;
  end;
end;

end.

unit uCondicaoPagamentoService;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - F4 - Service: Condição de Pagamento
  Descrição: Regras de negócio para Condições de Pagamento
             (tabela global, sem EMPRESA_ID).
             PARCELAS >= 1, DIAS_ENTRE_PARCELAS >= 0, STATUS e
             ATIVO mantidos sincronizados ('A'/'I'), exclusão
             bloqueada quando há notas/pedidos vinculados.
             SQL parametrizado e gravação em transação + auditoria.
  ============================================================ }

interface

uses
  Classes, SysUtils, SQLDB, uServiceBase, uRepositoryBase, uCondicaoPagamento;

type
  { TCondicaoPagamentoService }
  TCondicaoPagamentoService = class(TServiceBase)
  private
    FRepo: TRepositoryBase;
    procedure Validar(AObj: TCondicaoPagamento);
    procedure ValidarTamanho(const AValor, ACampo: string; AMaximo: Integer);
    procedure NormalizarStatus(AObj: TCondicaoPagamento);
    function PossuiVinculos(AId: Int64): Boolean;
  public
    constructor Create;
    destructor Destroy; override;

    function BuscarPorId(AId: Int64): TCondicaoPagamento;
    function BuscarTodos(const AFiltro: string = ''): TSQLQuery;
    function Inserir(AObj: TCondicaoPagamento): Int64;
    function Atualizar(AObj: TCondicaoPagamento): Boolean;
    function Excluir(AId: Int64): Boolean;
  end;

implementation

{ TCondicaoPagamentoService }

constructor TCondicaoPagamentoService.Create;
begin
  FRepo := TRepositoryBase.Create('CONDICAO_PAGAMENTO');
  inherited Create(FRepo);
end;

destructor TCondicaoPagamentoService.Destroy;
begin
  FRepo.Free;
  inherited Destroy;
end;

procedure TCondicaoPagamentoService.ValidarTamanho(const AValor,
  ACampo: string; AMaximo: Integer);
begin
  if Length(AValor) > AMaximo then
    raise Exception.CreateFmt(
      'O campo "%s" deve ter no máximo %d caracteres.', [ACampo, AMaximo]);
end;

procedure TCondicaoPagamentoService.NormalizarStatus(AObj: TCondicaoPagamento);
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

procedure TCondicaoPagamentoService.Validar(AObj: TCondicaoPagamento);
begin
  ValidarCampoObrigatorio(AObj.Descricao, 'Descrição');
  ValidarTamanho(AObj.Descricao, 'Descrição', 100);
  if AObj.Parcelas < 1 then
    raise Exception.Create('O número de parcelas deve ser maior ou igual a 1.');
  if AObj.DiasEntreParcelas < 0 then
    raise Exception.Create('Os dias entre parcelas não podem ser negativos.');
  NormalizarStatus(AObj);
end;

function TCondicaoPagamentoService.PossuiVinculos(AId: Int64): Boolean;
var
  LQuery: TSQLQuery;
begin
  Result := False;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := Conexao.Connection;
    LQuery.Transaction := Conexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT (SELECT COUNT(*) FROM NOTA_ENTRADA WHERE CONDICAO_PAGAMENTO_ID = :ID) + ' +
      '(SELECT COUNT(*) FROM NOTA_SAIDA WHERE CONDICAO_PAGAMENTO_ID = :ID) + ' +
      '(SELECT COUNT(*) FROM PEDIDO_VENDA WHERE CONDICAO_PAGAMENTO_ID = :ID) ' +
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

function TCondicaoPagamentoService.BuscarPorId(
  AId: Int64): TCondicaoPagamento;
var
  LQuery: TSQLQuery;
begin
  Result := nil;
  LQuery := FRepo.BuscarPorId(AId);
  try
    if not LQuery.IsEmpty then
    begin
      Result := TCondicaoPagamento.Create;
      Result.Id := LQuery.FieldByName('ID').AsLargeInt;
      Result.Descricao := LQuery.FieldByName('DESCRICAO').AsString;
      if not LQuery.FieldByName('PARCELAS').IsNull then
        Result.Parcelas := LQuery.FieldByName('PARCELAS').AsInteger
      else
        Result.Parcelas := 1;
      if not LQuery.FieldByName('DIAS_ENTRE_PARCELAS').IsNull then
        Result.DiasEntreParcelas :=
          LQuery.FieldByName('DIAS_ENTRE_PARCELAS').AsInteger
      else
        Result.DiasEntreParcelas := 30;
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

function TCondicaoPagamentoService.BuscarTodos(
  const AFiltro: string): TSQLQuery;
begin
  if Trim(AFiltro) = '' then
    Result := FRepo.BuscarTodosParam('', [], [], 'DESCRICAO')
  else
    Result := FRepo.BuscarTodosParam(
      'UPPER(CAST(DESCRICAO AS VARCHAR(1000))) CONTAINING UPPER(:T)',
      ['T'], [AFiltro], 'DESCRICAO');
end;

function TCondicaoPagamentoService.Inserir(
  AObj: TCondicaoPagamento): Int64;
const
  CAMPOS = 'DESCRICAO, PARCELAS, DIAS_ENTRE_PARCELAS, STATUS, ATIVO';
  VALORES_PARAM = ':DESC, :PARC, :DIAS, :STATUS, :ATIVO';
begin
  Validar(AObj);
  Conexao.IniciarTransacao;
  try
    Result := FRepo.InserirParamNNaTransacao(
      CAMPOS, VALORES_PARAM,
      ['DESC', 'PARC', 'DIAS', 'STATUS', 'ATIVO'],
      [Trim(AObj.Descricao), IntToStr(AObj.Parcelas),
       IntToStr(AObj.DiasEntreParcelas), AObj.Status, AObj.Ativo],
      []);
    LogOperacao('CONDICAO_PAGAMENTO', 'I', Result);
    Conexao.Confirmar;
  except
    Conexao.Cancelar;
    raise;
  end;
end;

function TCondicaoPagamentoService.Atualizar(
  AObj: TCondicaoPagamento): Boolean;
const
  CAMPOS_PARAM = 'DESCRICAO = :DESC, PARCELAS = :PARC, ' +
                 'DIAS_ENTRE_PARCELAS = :DIAS, STATUS = :STATUS, ' +
                 'ATIVO = :ATIVO';
begin
  ValidarId(AObj.Id, 'Condição de Pagamento');
  Validar(AObj);
  Conexao.IniciarTransacao;
  try
    Result := FRepo.AtualizarParamNNaTransacao(
      AObj.Id, CAMPOS_PARAM,
      ['DESC', 'PARC', 'DIAS', 'STATUS', 'ATIVO'],
      [Trim(AObj.Descricao), IntToStr(AObj.Parcelas),
       IntToStr(AObj.DiasEntreParcelas), AObj.Status, AObj.Ativo],
      []);
    LogOperacao('CONDICAO_PAGAMENTO', 'U', AObj.Id);
    Conexao.Confirmar;
  except
    Conexao.Cancelar;
    raise;
  end;
end;

function TCondicaoPagamentoService.Excluir(AId: Int64): Boolean;
begin
  ValidarId(AId, 'Condição de Pagamento');
  if PossuiVinculos(AId) then
    raise Exception.Create(
      'Esta condição de pagamento está vinculada a notas ou pedidos e não pode ser excluída.');
  Conexao.IniciarTransacao;
  try
    Result := FRepo.ExcluirNaTransacao(AId);
    LogOperacao('CONDICAO_PAGAMENTO', 'D', AId);
    Conexao.Confirmar;
  except
    Conexao.Cancelar;
    raise;
  end;
end;

end.

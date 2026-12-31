unit uUnidadeService;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - F4 - Service: Unidade
  Descrição: Regras de negócio para Unidades de medida
             (tabela global, sem EMPRESA_ID).
             SIGLA única (sem diferenciar maiúsculas), limites de
             SIGLA/ABREVIATURA e exclusão bloqueada quando há
             produtos/materiais vinculados. SQL parametrizado e
             gravação em transação + auditoria.
  ============================================================ }

interface

uses
  Classes, SysUtils, SQLDB, uServiceBase, uRepositoryBase, uUnidade;

type
  { TUnidadeService }
  TUnidadeService = class(TServiceBase)
  private
    FRepo: TRepositoryBase;
    procedure Validar(AObj: TUnidade);
    procedure ValidarTamanho(const AValor, ACampo: string; AMaximo: Integer);
    function SiglaExiste(const ASigla: string; AExcluirId: Int64): Boolean;
    function PossuiVinculos(AId: Int64): Boolean;
  public
    constructor Create;
    destructor Destroy; override;

    function BuscarPorId(AId: Int64): TUnidade;
    function BuscarTodos(const AFiltro: string = ''): TSQLQuery;
    function Inserir(AObj: TUnidade): Int64;
    function Atualizar(AObj: TUnidade): Boolean;
    function Excluir(AId: Int64): Boolean;
  end;

implementation

{ TUnidadeService }

constructor TUnidadeService.Create;
begin
  FRepo := TRepositoryBase.Create('UNIDADE');
  inherited Create(FRepo);
end;

destructor TUnidadeService.Destroy;
begin
  FRepo.Free;
  inherited Destroy;
end;

procedure TUnidadeService.ValidarTamanho(const AValor, ACampo: string;
  AMaximo: Integer);
begin
  if Length(AValor) > AMaximo then
    raise Exception.CreateFmt(
      'O campo "%s" deve ter no máximo %d caracteres.', [ACampo, AMaximo]);
end;

procedure TUnidadeService.Validar(AObj: TUnidade);
begin
  ValidarCampoObrigatorio(AObj.Nome, 'Nome');
  ValidarTamanho(AObj.Nome, 'Nome', 100);
  ValidarTamanho(AObj.Abreviatura, 'Abreviatura', 10);
  ValidarTamanho(AObj.Sigla, 'Sigla', 6);
  ValidarTamanho(AObj.Descricao, 'Descrição', 255);

  AObj.Sigla := UpperCase(Trim(AObj.Sigla));
  AObj.Abreviatura := UpperCase(Trim(AObj.Abreviatura));

  AObj.Ativo := UpperCase(Trim(AObj.Ativo));
  if AObj.Ativo = '' then
    AObj.Ativo := 'A';
  if (AObj.Ativo <> 'A') and (AObj.Ativo <> 'I') then
    raise Exception.Create('Situação inválida (use A ou I).');

  if (AObj.Sigla <> '') and SiglaExiste(AObj.Sigla, AObj.Id) then
    raise Exception.Create('Já existe uma unidade com esta sigla.');
end;

function TUnidadeService.SiglaExiste(const ASigla: string;
  AExcluirId: Int64): Boolean;
begin
  if Trim(ASigla) = '' then
    Exit(False);
  Result := FRepo.ContarParam(
    'UPPER(SIGLA) = UPPER(:SIGLA) AND ID <> :EXC',
    ['SIGLA', 'EXC'],
    [Trim(ASigla), IntToStr(AExcluirId)]) > 0;
end;

function TUnidadeService.PossuiVinculos(AId: Int64): Boolean;
var
  LQuery: TSQLQuery;
begin
  Result := False;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := Conexao.Connection;
    LQuery.Transaction := Conexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT (SELECT COUNT(*) FROM PRODUTO WHERE UNIDADE_ID = :ID) + ' +
      '(SELECT COUNT(*) FROM MATERIAL WHERE UNIDADE_ID = :ID) FROM RDB$DATABASE';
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

function TUnidadeService.BuscarPorId(AId: Int64): TUnidade;
var
  LQuery: TSQLQuery;
begin
  Result := nil;
  LQuery := FRepo.BuscarPorId(AId);
  try
    if not LQuery.IsEmpty then
    begin
      Result := TUnidade.Create;
      Result.Id := LQuery.FieldByName('ID').AsLargeInt;
      Result.Nome := LQuery.FieldByName('NOME').AsString;
      Result.Abreviatura := LQuery.FieldByName('ABREVIATURA').AsString;
      Result.Sigla := LQuery.FieldByName('SIGLA').AsString;
      Result.Descricao := LQuery.FieldByName('DESCRICAO').AsString;
      Result.Ativo := Trim(LQuery.FieldByName('ATIVO').AsString);
      if Result.Ativo = '' then
        Result.Ativo := 'A';
    end;
  finally
    if LQuery.Active then
      LQuery.Close;
  end;
end;

function TUnidadeService.BuscarTodos(const AFiltro: string): TSQLQuery;
begin
  if Trim(AFiltro) = '' then
    Result := FRepo.BuscarTodosParam('', [], [], 'NOME')
  else
    Result := FRepo.BuscarTodosParam(
      'UPPER(CAST(NOME AS VARCHAR(1000))) CONTAINING UPPER(:T) OR ' +
      'UPPER(CAST(COALESCE(SIGLA, '''') AS VARCHAR(1000))) CONTAINING UPPER(:T) OR ' +
      'UPPER(CAST(COALESCE(ABREVIATURA, '''') AS VARCHAR(1000))) CONTAINING UPPER(:T)',
      ['T'], [AFiltro], 'NOME');
end;

function TUnidadeService.Inserir(AObj: TUnidade): Int64;
const
  CAMPOS = 'NOME, ABREVIATURA, SIGLA, DESCRICAO, ATIVO';
  VALORES_PARAM = ':NOME, :ABREV, :SIGLA, :DESC, :ATIVO';
begin
  Validar(AObj);
  Conexao.IniciarTransacao;
  try
    Result := FRepo.InserirParamNNaTransacao(
      CAMPOS, VALORES_PARAM,
      ['NOME', 'ABREV', 'SIGLA', 'DESC', 'ATIVO'],
      [Trim(AObj.Nome), AObj.Abreviatura, AObj.Sigla,
       Trim(AObj.Descricao), AObj.Ativo],
      []);
    LogOperacao('UNIDADE', 'I', Result);
    Conexao.Confirmar;
  except
    Conexao.Cancelar;
    raise;
  end;
end;

function TUnidadeService.Atualizar(AObj: TUnidade): Boolean;
const
  CAMPOS_PARAM = 'NOME = :NOME, ABREVIATURA = :ABREV, SIGLA = :SIGLA, ' +
                 'DESCRICAO = :DESC, ATIVO = :ATIVO';
begin
  ValidarId(AObj.Id, 'Unidade');
  Validar(AObj);
  Conexao.IniciarTransacao;
  try
    Result := FRepo.AtualizarParamNNaTransacao(
      AObj.Id, CAMPOS_PARAM,
      ['NOME', 'ABREV', 'SIGLA', 'DESC', 'ATIVO'],
      [Trim(AObj.Nome), AObj.Abreviatura, AObj.Sigla,
       Trim(AObj.Descricao), AObj.Ativo],
      []);
    LogOperacao('UNIDADE', 'U', AObj.Id);
    Conexao.Confirmar;
  except
    Conexao.Cancelar;
    raise;
  end;
end;

function TUnidadeService.Excluir(AId: Int64): Boolean;
begin
  ValidarId(AId, 'Unidade');
  if PossuiVinculos(AId) then
    raise Exception.Create(
      'Esta unidade possui produtos ou materiais vinculados e não pode ser excluída.');
  Conexao.IniciarTransacao;
  try
    Result := FRepo.ExcluirNaTransacao(AId);
    LogOperacao('UNIDADE', 'D', AId);
    Conexao.Confirmar;
  except
    Conexao.Cancelar;
    raise;
  end;
end;

end.

unit uGrupoService;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - F4 - Service: Grupo
  Descrição: Regras de negócio para Grupos de usuários
             (tabela global, sem EMPRESA_ID).
             Nome único (sem diferenciar maiúsculas); exclusão
             bloqueada quando há permissões ou usuários
             vinculados. SQL parametrizado e gravação em
             transação + auditoria.
  ============================================================ }

interface

uses
  Classes, SysUtils, SQLDB, uServiceBase, uRepositoryBase, uGrupo;

type
  { TGrupoService }
  TGrupoService = class(TServiceBase)
  private
    FRepo: TRepositoryBase;
    procedure Validar(AObj: TGrupo);
    procedure ValidarTamanho(const AValor, ACampo: string; AMaximo: Integer);
    function NomeExiste(const ANome: string; AExcluirId: Int64): Boolean;
    function PossuiVinculos(AId: Int64): Boolean;
  public
    constructor Create;
    destructor Destroy; override;

    function BuscarPorId(AId: Int64): TGrupo;
    function BuscarTodos(const AFiltro: string = ''): TSQLQuery;
    function Inserir(AObj: TGrupo): Int64;
    function Atualizar(AObj: TGrupo): Boolean;
    function Excluir(AId: Int64): Boolean;
  end;

implementation

{ TGrupoService }

constructor TGrupoService.Create;
begin
  FRepo := TRepositoryBase.Create('GRUPO');
  inherited Create(FRepo);
end;

destructor TGrupoService.Destroy;
begin
  FRepo.Free;
  inherited Destroy;
end;

procedure TGrupoService.ValidarTamanho(const AValor, ACampo: string;
  AMaximo: Integer);
begin
  if Length(AValor) > AMaximo then
    raise Exception.CreateFmt(
      'O campo "%s" deve ter no máximo %d caracteres.', [ACampo, AMaximo]);
end;

procedure TGrupoService.Validar(AObj: TGrupo);
begin
  ValidarCampoObrigatorio(AObj.Nome, 'Nome');
  ValidarTamanho(AObj.Nome, 'Nome', 100);
  ValidarTamanho(AObj.Descricao, 'Descrição', 255);

  AObj.Ativo := UpperCase(Trim(AObj.Ativo));
  if AObj.Ativo = '' then
    AObj.Ativo := 'A';
  if (AObj.Ativo <> 'A') and (AObj.Ativo <> 'I') then
    raise Exception.Create('Situação inválida (use A ou I).');

  if NomeExiste(AObj.Nome, AObj.Id) then
    raise Exception.Create('Já existe um grupo com este nome.');
end;

function TGrupoService.NomeExiste(const ANome: string;
  AExcluirId: Int64): Boolean;
begin
  if Trim(ANome) = '' then
    Exit(False);
  Result := FRepo.ContarParam(
    'UPPER(NOME) = UPPER(:NOME) AND ID <> :EXC',
    ['NOME', 'EXC'],
    [Trim(ANome), IntToStr(AExcluirId)]) > 0;
end;

function TGrupoService.PossuiVinculos(AId: Int64): Boolean;
var
  LQuery: TSQLQuery;
begin
  Result := False;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := Conexao.Connection;
    LQuery.Transaction := Conexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT (SELECT COUNT(*) FROM PERMISSAO WHERE GRUPO_ID = :ID) + ' +
      '(SELECT COUNT(*) FROM USUARIO WHERE GRUPO_ID = :ID) FROM RDB$DATABASE';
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

function TGrupoService.BuscarPorId(AId: Int64): TGrupo;
var
  LQuery: TSQLQuery;
begin
  Result := nil;
  LQuery := FRepo.BuscarPorId(AId);
  try
    if not LQuery.IsEmpty then
    begin
      Result := TGrupo.Create;
      Result.Id := LQuery.FieldByName('ID').AsLargeInt;
      Result.Nome := LQuery.FieldByName('NOME').AsString;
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

function TGrupoService.BuscarTodos(const AFiltro: string): TSQLQuery;
begin
  if Trim(AFiltro) = '' then
    Result := FRepo.BuscarTodosParam('', [], [], 'NOME')
  else
    Result := FRepo.BuscarTodosParam(
      'UPPER(CAST(NOME AS VARCHAR(1000))) CONTAINING UPPER(:T) OR ' +
      'UPPER(CAST(COALESCE(DESCRICAO, '''') AS VARCHAR(1000))) CONTAINING UPPER(:T)',
      ['T'], [AFiltro], 'NOME');
end;

function TGrupoService.Inserir(AObj: TGrupo): Int64;
const
  CAMPOS = 'NOME, DESCRICAO, ATIVO';
  VALORES_PARAM = ':NOME, :DESC, :ATIVO';
begin
  Validar(AObj);
  Conexao.IniciarTransacao;
  try
    Result := FRepo.InserirParamNNaTransacao(
      CAMPOS, VALORES_PARAM,
      ['NOME', 'DESC', 'ATIVO'],
      [Trim(AObj.Nome), Trim(AObj.Descricao), AObj.Ativo],
      []);
    LogOperacao('GRUPO', 'I', Result);
    Conexao.Confirmar;
  except
    Conexao.Cancelar;
    raise;
  end;
end;

function TGrupoService.Atualizar(AObj: TGrupo): Boolean;
const
  CAMPOS_PARAM = 'NOME = :NOME, DESCRICAO = :DESC, ATIVO = :ATIVO';
begin
  ValidarId(AObj.Id, 'Grupo');
  Validar(AObj);
  Conexao.IniciarTransacao;
  try
    Result := FRepo.AtualizarParamNNaTransacao(
      AObj.Id, CAMPOS_PARAM,
      ['NOME', 'DESC', 'ATIVO'],
      [Trim(AObj.Nome), Trim(AObj.Descricao), AObj.Ativo],
      []);
    LogOperacao('GRUPO', 'U', AObj.Id);
    Conexao.Confirmar;
  except
    Conexao.Cancelar;
    raise;
  end;
end;

function TGrupoService.Excluir(AId: Int64): Boolean;
begin
  ValidarId(AId, 'Grupo');
  if PossuiVinculos(AId) then
    raise Exception.Create(
      'Este grupo possui permissões ou usuários vinculados e não pode ser excluído.');
  Conexao.IniciarTransacao;
  try
    Result := FRepo.ExcluirNaTransacao(AId);
    LogOperacao('GRUPO', 'D', AId);
    Conexao.Confirmar;
  except
    Conexao.Cancelar;
    raise;
  end;
end;

end.

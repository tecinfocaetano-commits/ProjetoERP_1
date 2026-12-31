unit uEmpresaService;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - F4 - Service: Empresa
  Descrição: Regras de negócio para o cadastro de Empresas.
             EMPRESA é a tabela dona do tenant (não possui
             EMPRESA_ID). Exclusão bloqueada para a empresa da
             sessão e para empresas com registros vinculados
             (o banco não tem FK). SQL parametrizado e gravação
             em transação + auditoria.
  ============================================================ }

interface

uses
  Classes, SysUtils, SQLDB, uServiceBase, uRepositoryBase, uEmpresa, uSessao;

type
  { TEmpresaService }
  TEmpresaService = class(TServiceBase)
  private
    FRepo: TRepositoryBase;
    procedure Validar(AObj: TEmpresa);
    procedure ValidarTamanho(const AValor, ACampo: string; AMaximo: Integer);
    function RazaoSocialExiste(const ARazaoSocial: string;
      AExcluirId: Int64): Boolean;
    function CNPJExiste(const ACNPJ: string; AExcluirId: Int64): Boolean;
    function PossuiVinculos(AId: Int64): Boolean;
  public
    constructor Create;
    destructor Destroy; override;

    function BuscarPorId(AId: Int64): TEmpresa;
    function BuscarTodos(const AFiltro: string = ''): TSQLQuery;
    function Inserir(AObj: TEmpresa): Int64;
    function Atualizar(AObj: TEmpresa): Boolean;
    function Excluir(AId: Int64): Boolean;
  end;

implementation

const
  { Tabelas que referenciam EMPRESA_ID (sem FK no banco) }
  TABELAS_EMPRESA: array[0..32] of string = (
    'CAIXA', 'CONFIGURACAO', 'CONSUMO_MATERIAL', 'CONTA_PAGAR',
    'CONTA_RECEBER', 'COR', 'ESTOQUE', 'ESTOQUE_MATERIAL',
    'FICHA_TECNICA', 'FINANCEIRO', 'GRADE', 'IA_CONHECIMENTO',
    'IA_INTERACAO', 'IA_UI_PREF', 'IMPORTACAO_XML_ITEM', 'LOG_SISTEMA',
    'MAPA_PRODUCAO', 'MATERIAL', 'MOVIMENTO_CAIXA', 'MOVIMENTO_ESTOQUE',
    'MOVIMENTO_FINANCEIRO', 'MOVIMENTO_MATERIAL', 'NOTA_ENTRADA',
    'NOTA_SAIDA', 'NOTA_SAIDA_SERVICO', 'PAGAMENTO', 'PEDIDO_COMPRA',
    'PEDIDO_VENDA', 'PESSOA', 'PRODUTO', 'PRODUTO_FISCAL', 'TALAO',
    'USUARIO');

{ TEmpresaService }

constructor TEmpresaService.Create;
begin
  FRepo := TRepositoryBase.Create('EMPRESA');
  inherited Create(FRepo);
end;

destructor TEmpresaService.Destroy;
begin
  FRepo.Free;
  inherited Destroy;
end;

procedure TEmpresaService.ValidarTamanho(const AValor, ACampo: string;
  AMaximo: Integer);
begin
  if Length(AValor) > AMaximo then
    raise Exception.CreateFmt(
      'O campo "%s" deve ter no máximo %d caracteres.', [ACampo, AMaximo]);
end;

procedure TEmpresaService.Validar(AObj: TEmpresa);
var
  LUF: string;
begin
  ValidarCampoObrigatorio(AObj.RazaoSocial, 'Razão Social');
  ValidarCampoObrigatorio(AObj.NomeFantasia, 'Nome Fantasia');
  ValidarTamanho(AObj.RazaoSocial, 'Razão Social', 100);
  ValidarTamanho(AObj.NomeFantasia, 'Nome Fantasia', 100);
  ValidarTamanho(AObj.CNPJ, 'CNPJ', 18);
  ValidarTamanho(AObj.IE, 'IE', 20);
  ValidarTamanho(AObj.Endereco, 'Endereço', 200);
  ValidarTamanho(AObj.Numero, 'Número', 20);
  ValidarTamanho(AObj.Complemento, 'Complemento', 100);
  ValidarTamanho(AObj.Bairro, 'Bairro', 100);
  ValidarTamanho(AObj.Cidade, 'Cidade', 100);
  ValidarTamanho(AObj.UF, 'UF', 2);
  ValidarTamanho(AObj.CEP, 'CEP', 10);
  ValidarTamanho(AObj.Telefone, 'Telefone', 20);
  ValidarTamanho(AObj.Email, 'E-mail', 150);
  ValidarTamanho(AObj.IM, 'Inscrição Municipal', 20);
  ValidarTamanho(AObj.Logo, 'Logo', 255);

  LUF := UpperCase(Trim(AObj.UF));
  if (LUF <> '') and (Length(LUF) <> 2) then
    raise Exception.Create('A UF deve ter 2 letras (ex.: SP).');
  AObj.UF := LUF;

  if (AObj.RegimeTributario < 1) or (AObj.RegimeTributario > 3) then
    raise Exception.Create(
      'Regime Tributário inválido (1-Simples, 2-Simples com excesso, 3-Normal).');
  if (AObj.CRT < 1) or (AObj.CRT > 3) then
    raise Exception.Create(
      'CRT inválido (1-Simples Nacional, 2-Simples com excesso, 3-Regime Normal).');

  AObj.Ativo := UpperCase(Trim(AObj.Ativo));
  if AObj.Ativo = '' then
    AObj.Ativo := 'A';
  if (AObj.Ativo <> 'A') and (AObj.Ativo <> 'I') then
    raise Exception.Create('Situação inválida (use A ou I).');

  if RazaoSocialExiste(AObj.RazaoSocial, AObj.Id) then
    raise Exception.Create('Já existe uma empresa com esta Razão Social.');
  if CNPJExiste(AObj.CNPJ, AObj.Id) then
    raise Exception.Create('Já existe uma empresa com este CNPJ.');
end;

function TEmpresaService.RazaoSocialExiste(const ARazaoSocial: string;
  AExcluirId: Int64): Boolean;
begin
  if Trim(ARazaoSocial) = '' then
    Exit(False);
  Result := FRepo.ContarParam(
    'UPPER(RAZAO_SOCIAL) = UPPER(:NOME) AND ID <> :EXC',
    ['NOME', 'EXC'],
    [Trim(ARazaoSocial), IntToStr(AExcluirId)]) > 0;
end;

function TEmpresaService.CNPJExiste(const ACNPJ: string;
  AExcluirId: Int64): Boolean;
var
  LDigitos: string;
  I: Integer;
  LQuery: TSQLQuery;
begin
  LDigitos := '';
  for I := 1 to Length(ACNPJ) do
    if ACNPJ[I] in ['0'..'9'] then
      LDigitos := LDigitos + ACNPJ[I];
  if LDigitos = '' then
    Exit(False);

  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := Conexao.Connection;
    LQuery.Transaction := Conexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT COUNT(*) FROM EMPRESA WHERE ID <> :EXC AND ' +
      'REPLACE(REPLACE(REPLACE(COALESCE(CNPJ, ''''), ''.'', ''''), ' +
      '''/'', ''''), ''-'', '''') = :CNPJ';
    LQuery.ParamByName('EXC').AsLargeInt := AExcluirId;
    LQuery.ParamByName('CNPJ').AsString := LDigitos;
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

function TEmpresaService.PossuiVinculos(AId: Int64): Boolean;
var
  I: Integer;
  LQuery: TSQLQuery;
begin
  Result := False;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := Conexao.Connection;
    LQuery.Transaction := Conexao.Transaction;
    for I := Low(TABELAS_EMPRESA) to High(TABELAS_EMPRESA) do
    begin
      LQuery.Close;
      LQuery.SQL.Text := Format(
        'SELECT COUNT(*) FROM %s WHERE EMPRESA_ID = :ID',
        [TABELAS_EMPRESA[I]]);
      LQuery.ParamByName('ID').AsLargeInt := AId;
      LQuery.Open;
      if LQuery.Fields[0].AsLargeInt > 0 then
      begin
        LQuery.Close;
        Exit(True);
      end;
    end;
  finally
    LQuery.Free;
  end;
end;

function TEmpresaService.BuscarPorId(AId: Int64): TEmpresa;
var
  LQuery: TSQLQuery;
begin
  Result := nil;
  LQuery := FRepo.BuscarPorId(AId);
  try
    if not LQuery.IsEmpty then
    begin
      Result := TEmpresa.Create;
      Result.Id := LQuery.FieldByName('ID').AsLargeInt;
      Result.RazaoSocial := LQuery.FieldByName('RAZAO_SOCIAL').AsString;
      Result.NomeFantasia := LQuery.FieldByName('NOME_FANTASIA').AsString;
      Result.CNPJ := LQuery.FieldByName('CNPJ').AsString;
      Result.IE := LQuery.FieldByName('IE').AsString;
      Result.Endereco := LQuery.FieldByName('ENDERECO').AsString;
      Result.Numero := LQuery.FieldByName('NUMERO').AsString;
      Result.Complemento := LQuery.FieldByName('COMPLEMENTO').AsString;
      Result.Bairro := LQuery.FieldByName('BAIRRO').AsString;
      Result.Cidade := LQuery.FieldByName('CIDADE').AsString;
      Result.UF := Trim(LQuery.FieldByName('UF').AsString);
      Result.CEP := LQuery.FieldByName('CEP').AsString;
      Result.Telefone := LQuery.FieldByName('TELEFONE').AsString;
      Result.Email := LQuery.FieldByName('EMAIL').AsString;
      Result.IM := LQuery.FieldByName('IM').AsString;
      Result.Logo := LQuery.FieldByName('LOGO').AsString;
      if not LQuery.FieldByName('REGIME_TRIBUTARIO').IsNull then
        Result.RegimeTributario :=
          LQuery.FieldByName('REGIME_TRIBUTARIO').AsInteger
      else
        Result.RegimeTributario := 1;
      if not LQuery.FieldByName('CRT').IsNull then
        Result.CRT := LQuery.FieldByName('CRT').AsInteger
      else
        Result.CRT := 1;
      Result.Ativo := Trim(LQuery.FieldByName('ATIVO').AsString);
      if Result.Ativo = '' then
        Result.Ativo := 'A';
    end;
  finally
    if LQuery.Active then
      LQuery.Close;
  end;
end;

function TEmpresaService.BuscarTodos(const AFiltro: string): TSQLQuery;
begin
  if Trim(AFiltro) = '' then
    Result := FRepo.BuscarTodosParam('', [], [], 'RAZAO_SOCIAL')
  else
    Result := FRepo.BuscarTodosParam(
      'UPPER(CAST(RAZAO_SOCIAL AS VARCHAR(1000))) CONTAINING UPPER(:T) OR ' +
      'UPPER(CAST(NOME_FANTASIA AS VARCHAR(1000))) CONTAINING UPPER(:T) OR ' +
      'UPPER(CAST(COALESCE(CNPJ, '''') AS VARCHAR(1000))) CONTAINING UPPER(:T)',
      ['T'], [AFiltro], 'RAZAO_SOCIAL');
end;

function TEmpresaService.Inserir(AObj: TEmpresa): Int64;
const
  CAMPOS = 'RAZAO_SOCIAL, NOME_FANTASIA, CNPJ, IE, ENDERECO, NUMERO, ' +
           'COMPLEMENTO, BAIRRO, CIDADE, UF, CEP, TELEFONE, EMAIL, IM, ' +
           'LOGO, REGIME_TRIBUTARIO, CRT, ATIVO';
  VALORES_PARAM = ':RAZAO, :FANTASIA, :CNPJ, :IE, :ENDERECO, :NUMERO, ' +
                  ':COMPL, :BAIRRO, :CIDADE, :UF, :CEP, :FONE, :EMAIL, ' +
                  ':IM, :LOGO, :REGIME, :CRT, :ATIVO';
begin
  Validar(AObj);
  Conexao.IniciarTransacao;
  try
    Result := FRepo.InserirParamNNaTransacao(
      CAMPOS, VALORES_PARAM,
      ['RAZAO', 'FANTASIA', 'CNPJ', 'IE', 'ENDERECO', 'NUMERO',
       'COMPL', 'BAIRRO', 'CIDADE', 'UF', 'CEP', 'FONE', 'EMAIL',
       'IM', 'LOGO', 'REGIME', 'CRT', 'ATIVO'],
      [Trim(AObj.RazaoSocial), Trim(AObj.NomeFantasia), Trim(AObj.CNPJ),
       Trim(AObj.IE), Trim(AObj.Endereco), Trim(AObj.Numero),
       Trim(AObj.Complemento), Trim(AObj.Bairro), Trim(AObj.Cidade),
       AObj.UF, Trim(AObj.CEP), Trim(AObj.Telefone), Trim(AObj.Email),
       Trim(AObj.IM), Trim(AObj.Logo),
       IntToStr(AObj.RegimeTributario), IntToStr(AObj.CRT), AObj.Ativo],
      []);
    LogOperacao('EMPRESA', 'I', Result);
    Conexao.Confirmar;
  except
    Conexao.Cancelar;
    raise;
  end;
end;

function TEmpresaService.Atualizar(AObj: TEmpresa): Boolean;
const
  CAMPOS_PARAM = 'RAZAO_SOCIAL = :RAZAO, NOME_FANTASIA = :FANTASIA, ' +
                 'CNPJ = :CNPJ, IE = :IE, ENDERECO = :ENDERECO, ' +
                 'NUMERO = :NUMERO, COMPLEMENTO = :COMPL, ' +
                 'BAIRRO = :BAIRRO, CIDADE = :CIDADE, UF = :UF, ' +
                 'CEP = :CEP, TELEFONE = :FONE, EMAIL = :EMAIL, ' +
                 'IM = :IM, LOGO = :LOGO, REGIME_TRIBUTARIO = :REGIME, ' +
                 'CRT = :CRT, ATIVO = :ATIVO';
begin
  ValidarId(AObj.Id, 'Empresa');
  Validar(AObj);
  Conexao.IniciarTransacao;
  try
    Result := FRepo.AtualizarParamNNaTransacao(
      AObj.Id, CAMPOS_PARAM,
      ['RAZAO', 'FANTASIA', 'CNPJ', 'IE', 'ENDERECO', 'NUMERO',
       'COMPL', 'BAIRRO', 'CIDADE', 'UF', 'CEP', 'FONE', 'EMAIL',
       'IM', 'LOGO', 'REGIME', 'CRT', 'ATIVO'],
      [Trim(AObj.RazaoSocial), Trim(AObj.NomeFantasia), Trim(AObj.CNPJ),
       Trim(AObj.IE), Trim(AObj.Endereco), Trim(AObj.Numero),
       Trim(AObj.Complemento), Trim(AObj.Bairro), Trim(AObj.Cidade),
       AObj.UF, Trim(AObj.CEP), Trim(AObj.Telefone), Trim(AObj.Email),
       Trim(AObj.IM), Trim(AObj.Logo),
       IntToStr(AObj.RegimeTributario), IntToStr(AObj.CRT), AObj.Ativo],
      []);
    LogOperacao('EMPRESA', 'U', AObj.Id);
    Conexao.Confirmar;
  except
    Conexao.Cancelar;
    raise;
  end;
end;

function TEmpresaService.Excluir(AId: Int64): Boolean;
begin
  ValidarId(AId, 'Empresa');
  if AId = TSessao.GetInstance.EmpresaId then
    raise Exception.Create(
      'Não é possível excluir a empresa da sessão atual.');
  if PossuiVinculos(AId) then
    raise Exception.Create(
      'Esta empresa possui registros vinculados e não pode ser excluída.');
  Conexao.IniciarTransacao;
  try
    Result := FRepo.ExcluirNaTransacao(AId);
    LogOperacao('EMPRESA', 'D', AId);
    Conexao.Confirmar;
  except
    Conexao.Cancelar;
    raise;
  end;
end;

end.

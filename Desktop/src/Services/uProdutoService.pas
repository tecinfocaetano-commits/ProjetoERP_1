unit uProdutoService;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Service: Produto
  Descrição: Regras de negócio para o cadastro de Produtos
             (produto de produção/venda; CATEGORIA_ID e
             UNIDADE_ID são obrigatórios — domínio DM_ID NOT NULL;
             GRADE_ID, FORNECEDOR_ID, PRODUTO_FISCAL_ID e IMAGEM
             são anuláveis; F13 valida pesos/Alíquotas não negativos,
             fornecedor ativo da empresa, produto fiscal ativo da
             empresa, imagem até 255 caracteres e persiste também
             CFOP_COMPRA/CST/ALIQ; TIPO 'P' produto / 'S' serviço,
             com serviço forçando CONTROLA_ESTOQUE='N').
  ============================================================ }

interface

uses
  Classes, SysUtils, SQLDB, uServiceBase, uRepositoryBase, uProduto,
  uSessao;

type
  { TProdutoService }
  TProdutoService = class(TServiceBase)
  private
    FRepo: TRepositoryBase;
    procedure Validar(AObj: TProduto);
    procedure ValidarFornecedor(AFornecedorId, AEmpresaId: Int64);
    procedure ValidarProdutoFiscal(AProdutoFiscalId, AEmpresaId: Int64);
    procedure GarantirDaEmpresa(AId: Int64);
  public
    constructor Create;
    destructor Destroy; override;

    function BuscarPorId(AId: Int64): TProduto;
    function BuscarTodos(const AFiltro: string = ''): TSQLQuery;
    function Inserir(AObj: TProduto): Int64;
    function Atualizar(AObj: TProduto): Boolean;
    function Excluir(AId: Int64): Boolean;
    function Pesquisar(const ATermo: string): TSQLQuery;
  end;

implementation

{ TProdutoService }

constructor TProdutoService.Create;
begin
  FRepo := TRepositoryBase.Create('PRODUTO');
  inherited Create(FRepo);
end;

destructor TProdutoService.Destroy;
begin
  FRepo.Free;
  inherited Destroy;
end;

procedure TProdutoService.Validar(AObj: TProduto);
var
  LEmpresaId: Int64;
begin
  AObj.Tipo := UpperCase(Trim(AObj.Tipo));
  if AObj.Tipo = '' then
    AObj.Tipo := 'P';
  if (AObj.Tipo <> 'P') and (AObj.Tipo <> 'S') then
    raise Exception.Create(
      'Tipo do produto inválido (use P para produto ou S para serviço).');
  { serviço nunca controla estoque (CK_PRODUTO_SERV_ESTOQUE) }
  if AObj.Tipo = 'S' then
    AObj.ControlaEstoque := False;

  ValidarCampoObrigatorio(AObj.Descricao, 'Descrição');
  if AObj.CategoriaId <= 0 then
    raise Exception.Create('Selecione a Categoria do produto.');
  if AObj.UnidadeId <= 0 then
    raise Exception.Create('Selecione a Unidade do produto.');
  if AObj.PrecoVenda <= 0 then
    raise Exception.Create('O Preço de Venda deve ser maior que zero.');
  if AObj.PesoLiquido < 0 then
    raise Exception.Create('O Peso Líquido não pode ser negativo.');
  if AObj.PesoBruto < 0 then
    raise Exception.Create('O Peso Bruto não pode ser negativo.');
  if AObj.AliqIcms < 0 then
    raise Exception.Create('A Alíquota de ICMS não pode ser negativa.');
  if AObj.AliqPis < 0 then
    raise Exception.Create('A Alíquota de PIS não pode ser negativa.');
  if AObj.AliqCofins < 0 then
    raise Exception.Create('A Alíquota de COFINS não pode ser negativa.');
  if Length(Trim(AObj.Imagem)) > 255 then
    raise Exception.Create('O caminho da imagem deve ter no máximo 255 caracteres.');

  LEmpresaId := AObj.EmpresaId;
  if LEmpresaId <= 0 then
    LEmpresaId := TSessao.GetInstance.EmpresaId;

  if AObj.FornecedorId < 0 then
    raise Exception.Create('Fornecedor inválido.');
  if AObj.FornecedorId > 0 then
    ValidarFornecedor(AObj.FornecedorId, LEmpresaId);

  if AObj.ProdutoFiscalId < 0 then
    raise Exception.Create('Produto fiscal inválido.');
  if AObj.ProdutoFiscalId > 0 then
    ValidarProdutoFiscal(AObj.ProdutoFiscalId, LEmpresaId);
end;

procedure TProdutoService.ValidarFornecedor(AFornecedorId, AEmpresaId: Int64);
var
  LQuery: TSQLQuery;
begin
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := Conexao.Connection;
    LQuery.Transaction := Conexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT FIRST 1 ID FROM PESSOA ' +
      'WHERE ID = :ID AND EMPRESA_ID = :EMP AND TIPO = ''F'' AND ATIVO = ''A''';
    LQuery.ParamByName('ID').AsLargeInt := AFornecedorId;
    LQuery.ParamByName('EMP').AsLargeInt := AEmpresaId;
    LQuery.Open;
    if LQuery.IsEmpty then
      raise Exception.Create(
        'Fornecedor não encontrado ou inativo para a empresa atual.');
  finally
    LQuery.Free;
  end;
end;

procedure TProdutoService.ValidarProdutoFiscal(AProdutoFiscalId,
  AEmpresaId: Int64);
var
  LQuery: TSQLQuery;
begin
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := Conexao.Connection;
    LQuery.Transaction := Conexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT FIRST 1 ID FROM PRODUTO_FISCAL ' +
      'WHERE ID = :ID AND EMPRESA_ID = :EMP AND ATIVO = ''A''';
    LQuery.ParamByName('ID').AsLargeInt := AProdutoFiscalId;
    LQuery.ParamByName('EMP').AsLargeInt := AEmpresaId;
    LQuery.Open;
    if LQuery.IsEmpty then
      raise Exception.Create(
        'Produto fiscal não encontrado ou inativo para a empresa atual.');
  finally
    LQuery.Free;
  end;
end;

function TProdutoService.BuscarPorId(AId: Int64): TProduto;
var
  LQuery: TSQLQuery;
begin
  Result := nil;
  LQuery := FRepo.BuscarPorId(AId);
  try
    if not LQuery.IsEmpty then
    begin
      Result := TProduto.Create;
      Result.Id := LQuery.FieldByName('ID').AsLargeInt;
      Result.EmpresaId := LQuery.FieldByName('EMPRESA_ID').AsLargeInt;
      Result.CategoriaId := LQuery.FieldByName('CATEGORIA_ID').AsLargeInt;
      Result.UnidadeId := LQuery.FieldByName('UNIDADE_ID').AsLargeInt;
      Result.Codigo := LQuery.FieldByName('CODIGO').AsString;
      Result.CodigoBarras := LQuery.FieldByName('CODIGO_BARRAS').AsString;
      Result.Descricao := LQuery.FieldByName('DESCRICAO').AsString;
      Result.DescricaoPDV := LQuery.FieldByName('DESCRICAO_PDV').AsString;
      Result.Ncm := LQuery.FieldByName('NCM').AsString;
      Result.Cest := LQuery.FieldByName('CEST').AsString;
      Result.CfopVenda := LQuery.FieldByName('CFOP_VENDA').AsString;
      if LQuery.FindField('CFOP_COMPRA') <> nil then
        Result.CfopCompra := LQuery.FieldByName('CFOP_COMPRA').AsString;
      if LQuery.FindField('CST_ICMS') <> nil then
        Result.CstIcms := LQuery.FieldByName('CST_ICMS').AsString;
      if LQuery.FindField('CST_PIS') <> nil then
        Result.CstPis := LQuery.FieldByName('CST_PIS').AsString;
      if LQuery.FindField('CST_COFINS') <> nil then
        Result.CstCofins := LQuery.FieldByName('CST_COFINS').AsString;
      if LQuery.FindField('ALIQ_ICMS') <> nil then
        Result.AliqIcms := LQuery.FieldByName('ALIQ_ICMS').AsFloat;
      if LQuery.FindField('ALIQ_PIS') <> nil then
        Result.AliqPis := LQuery.FieldByName('ALIQ_PIS').AsFloat;
      if LQuery.FindField('ALIQ_COFINS') <> nil then
        Result.AliqCofins := LQuery.FieldByName('ALIQ_COFINS').AsFloat;
      Result.PrecoCusto := LQuery.FieldByName('PRECO_CUSTO').AsCurrency;
      Result.PrecoVenda := LQuery.FieldByName('PRECO_VENDA').AsCurrency;
      Result.MargemLucro := LQuery.FieldByName('MARGEM_LUCRO').AsFloat;
      Result.EstoqueMinimo := LQuery.FieldByName('ESTOQUE_MINIMO').AsFloat;
      Result.EstoqueMaximo := LQuery.FieldByName('ESTOQUE_MAXIMO').AsFloat;
      if LQuery.FindField('PESO_LIQUIDO') <> nil then
        Result.PesoLiquido := LQuery.FieldByName('PESO_LIQUIDO').AsFloat;
      if LQuery.FindField('PESO_BRUTO') <> nil then
        Result.PesoBruto := LQuery.FieldByName('PESO_BRUTO').AsFloat;
      if LQuery.FindField('IMAGEM') <> nil then
        Result.Imagem := LQuery.FieldByName('IMAGEM').AsString;
      Result.ControlaEstoque :=
        LQuery.FieldByName('CONTROLA_ESTOQUE').AsString = 'S';
      if LQuery.FindField('TIPO') <> nil then
      begin
        Result.Tipo := Trim(LQuery.FieldByName('TIPO').AsString);
        if Result.Tipo = '' then
          Result.Tipo := 'P';
      end;
      Result.Ativo := LQuery.FieldByName('ATIVO').AsString[1];
      Result.Observacoes := LQuery.FieldByName('OBSERVACOES').AsString;
      if (LQuery.FindField('FORNECEDOR_ID') <> nil) and
         (not LQuery.FieldByName('FORNECEDOR_ID').IsNull) then
        Result.FornecedorId := LQuery.FieldByName('FORNECEDOR_ID').AsLargeInt;
      if (LQuery.FindField('GRADE_ID') <> nil) and
         (not LQuery.FieldByName('GRADE_ID').IsNull) then
        Result.GradeId := LQuery.FieldByName('GRADE_ID').AsLargeInt;
      if (LQuery.FindField('PRODUTO_FISCAL_ID') <> nil) and
         (not LQuery.FieldByName('PRODUTO_FISCAL_ID').IsNull) then
        Result.ProdutoFiscalId :=
          LQuery.FieldByName('PRODUTO_FISCAL_ID').AsLargeInt;
    end;
  finally
    if LQuery.Active then
      LQuery.Close;
  end;
end;

function TProdutoService.BuscarTodos(const AFiltro: string): TSQLQuery;
begin
  Result := FRepo.BuscarTodosParam(
    'EMPRESA_ID = :EMP',
    ['EMP'],
    [IntToStr(TSessao.GetInstance.EmpresaId)],
    'DESCRICAO');
end;

function TProdutoService.Inserir(AObj: TProduto): Int64;
const
  CAMPOS = 'EMPRESA_ID, CATEGORIA_ID, UNIDADE_ID, CODIGO, ' +
           'CODIGO_BARRAS, DESCRICAO, DESCRICAO_PDV, NCM, CEST, ' +
           'CFOP_VENDA, CFOP_COMPRA, CST_ICMS, CST_PIS, CST_COFINS, ' +
           'ALIQ_ICMS, ALIQ_PIS, ALIQ_COFINS, PRECO_CUSTO, PRECO_VENDA, ' +
           'MARGEM_LUCRO, ESTOQUE_MINIMO, ESTOQUE_MAXIMO, ' +
           'CONTROLA_ESTOQUE, ATIVO, FORNECEDOR_ID, PESO_LIQUIDO, ' +
           'PESO_BRUTO, IMAGEM, OBSERVACOES, PRODUTO_FISCAL_ID, GRADE_ID, TIPO';
  VALORES_PARAM = ':EMP, :CAT, :UNID, :COD, :BAR, :DESC, :PDV, ' +
                  ':NCM, :CEST, :CFOP, :CFOPC, :CSTI, :CSTP, :CSTC, ' +
                  ':ALII, :ALIP, :ALIC, :CUSTO, :VENDA, :MARGEM, ' +
                  ':MIN, :MAX, :CTRL, :ATIVO, :FORN, :PESOL, :PESOB, ' +
                  ':IMG, :OBS, :PFISCAL, :GRADE, :TIPO';
var
  LNulls: array of string;
  LCtrl: string;

  procedure AddNull(const ANome: string);
  begin
    SetLength(LNulls, Length(LNulls) + 1);
    LNulls[High(LNulls)] := ANome;
  end;

begin
  Validar(AObj);
  if AObj.ControlaEstoque then LCtrl := 'S' else LCtrl := 'N';
  { vínculos opcionais e anuláveis: 0/vazio vira NULL }
  if AObj.FornecedorId <= 0 then
    AddNull('FORN');
  if AObj.ProdutoFiscalId <= 0 then
    AddNull('PFISCAL');
  if Trim(AObj.Imagem) = '' then
    AddNull('IMG');
  if AObj.GradeId <= 0 then
    AddNull('GRADE');

  { F1: a auditoria entra na MESMA transação do INSERT. As variantes
    antigas do Repository confirmavam antes do LogOperacao e a API
    perdia o log silenciosamente. }
  Conexao.IniciarTransacao;
  try
    Result := FRepo.InserirParamNNaTransacao(
      CAMPOS, VALORES_PARAM,
      ['EMP', 'CAT', 'UNID', 'COD', 'BAR', 'DESC', 'PDV',
       'NCM', 'CEST', 'CFOP', 'CFOPC', 'CSTI', 'CSTP', 'CSTC',
       'ALII', 'ALIP', 'ALIC', 'CUSTO', 'VENDA', 'MARGEM',
       'MIN', 'MAX', 'CTRL', 'ATIVO', 'FORN', 'PESOL', 'PESOB',
       'IMG', 'OBS', 'PFISCAL', 'GRADE', 'TIPO'],
      [IntToStr(AObj.EmpresaId), IntToStr(AObj.CategoriaId),
       IntToStr(AObj.UnidadeId), AObj.Codigo, AObj.CodigoBarras,
       AObj.Descricao, AObj.DescricaoPDV, AObj.Ncm, AObj.Cest,
       AObj.CfopVenda, AObj.CfopCompra, AObj.CstIcms, AObj.CstPis,
       AObj.CstCofins, FloatToStr(AObj.AliqIcms), FloatToStr(AObj.AliqPis),
       FloatToStr(AObj.AliqCofins), CurrToStr(AObj.PrecoCusto),
       CurrToStr(AObj.PrecoVenda), FloatToStr(AObj.MargemLucro),
       FloatToStr(AObj.EstoqueMinimo), FloatToStr(AObj.EstoqueMaximo),
       LCtrl, AObj.Ativo, IntToStr(AObj.FornecedorId),
       FloatToStr(AObj.PesoLiquido), FloatToStr(AObj.PesoBruto),
       Trim(AObj.Imagem), AObj.Observacoes,
       IntToStr(AObj.ProdutoFiscalId), IntToStr(AObj.GradeId), AObj.Tipo],
      LNulls);

    LogOperacao('PRODUTO', 'I', Result);
    Conexao.Confirmar;
  except
    Conexao.Cancelar;
    raise;
  end;
end;

procedure TProdutoService.GarantirDaEmpresa(AId: Int64);
var
  LQuery: TSQLQuery;
begin
  { escrita/leitura por ID só vale para registro da empresa da sessão }
  LQuery := FRepo.BuscarPorId(AId);
  try
    if LQuery.IsEmpty or
       (LQuery.FieldByName('EMPRESA_ID').AsLargeInt <>
        TSessao.GetInstance.EmpresaId) then
      raise Exception.Create('Produto não encontrado para a empresa atual.');
  finally
    if LQuery.Active then
      LQuery.Close;
  end;
end;

function TProdutoService.Atualizar(AObj: TProduto): Boolean;
const
  CAMPOS_PARAM = 'CATEGORIA_ID = :CAT, UNIDADE_ID = :UNID, ' +
                 'CODIGO = :COD, CODIGO_BARRAS = :BAR, ' +
                 'DESCRICAO = :DESC, DESCRICAO_PDV = :PDV, ' +
                 'NCM = :NCM, CEST = :CEST, CFOP_VENDA = :CFOP, ' +
                 'CFOP_COMPRA = :CFOPC, CST_ICMS = :CSTI, CST_PIS = :CSTP, ' +
                 'CST_COFINS = :CSTC, ALIQ_ICMS = :ALII, ALIQ_PIS = :ALIP, ' +
                 'ALIQ_COFINS = :ALIC, PRECO_CUSTO = :CUSTO, ' +
                 'PRECO_VENDA = :VENDA, MARGEM_LUCRO = :MARGEM, ' +
                 'ESTOQUE_MINIMO = :MIN, ESTOQUE_MAXIMO = :MAX, ' +
                 'CONTROLA_ESTOQUE = :CTRL, ATIVO = :ATIVO, ' +
                 'FORNECEDOR_ID = :FORN, PESO_LIQUIDO = :PESOL, ' +
                 'PESO_BRUTO = :PESOB, IMAGEM = :IMG, ' +
                 'OBSERVACOES = :OBS, PRODUTO_FISCAL_ID = :PFISCAL, ' +
                 'GRADE_ID = :GRADE, TIPO = :TIPO';
var
  LNulls: array of string;
  LCtrl: string;

  procedure AddNull(const ANome: string);
  begin
    SetLength(LNulls, Length(LNulls) + 1);
    LNulls[High(LNulls)] := ANome;
  end;

begin
  ValidarId(AObj.Id, 'Produto');
  GarantirDaEmpresa(AObj.Id);
  Validar(AObj);
  if AObj.ControlaEstoque then LCtrl := 'S' else LCtrl := 'N';
  if AObj.FornecedorId <= 0 then
    AddNull('FORN');
  if AObj.ProdutoFiscalId <= 0 then
    AddNull('PFISCAL');
  if Trim(AObj.Imagem) = '' then
    AddNull('IMG');
  if AObj.GradeId <= 0 then
    AddNull('GRADE');

  Conexao.IniciarTransacao;
  try
    Result := FRepo.AtualizarParamNNaTransacao(
      AObj.Id, CAMPOS_PARAM,
      ['CAT', 'UNID', 'COD', 'BAR', 'DESC', 'PDV',
       'NCM', 'CEST', 'CFOP', 'CFOPC', 'CSTI', 'CSTP', 'CSTC',
       'ALII', 'ALIP', 'ALIC', 'CUSTO', 'VENDA', 'MARGEM',
       'MIN', 'MAX', 'CTRL', 'ATIVO', 'FORN', 'PESOL', 'PESOB',
       'IMG', 'OBS', 'PFISCAL', 'GRADE', 'TIPO'],
      [IntToStr(AObj.CategoriaId), IntToStr(AObj.UnidadeId),
       AObj.Codigo, AObj.CodigoBarras, AObj.Descricao, AObj.DescricaoPDV,
       AObj.Ncm, AObj.Cest, AObj.CfopVenda, AObj.CfopCompra,
       AObj.CstIcms, AObj.CstPis, AObj.CstCofins,
       FloatToStr(AObj.AliqIcms), FloatToStr(AObj.AliqPis),
       FloatToStr(AObj.AliqCofins), CurrToStr(AObj.PrecoCusto),
       CurrToStr(AObj.PrecoVenda), FloatToStr(AObj.MargemLucro),
       FloatToStr(AObj.EstoqueMinimo), FloatToStr(AObj.EstoqueMaximo),
       LCtrl, AObj.Ativo, IntToStr(AObj.FornecedorId),
       FloatToStr(AObj.PesoLiquido), FloatToStr(AObj.PesoBruto),
       Trim(AObj.Imagem), AObj.Observacoes,
       IntToStr(AObj.ProdutoFiscalId), IntToStr(AObj.GradeId), AObj.Tipo],
      LNulls);

    LogOperacao('PRODUTO', 'U', AObj.Id);
    Conexao.Confirmar;
  except
    Conexao.Cancelar;
    raise;
  end;
end;

function TProdutoService.Excluir(AId: Int64): Boolean;
begin
  ValidarId(AId, 'Produto');
  GarantirDaEmpresa(AId);

  Conexao.IniciarTransacao;
  try
    Result := FRepo.ExcluirNaTransacao(AId);
    LogOperacao('PRODUTO', 'D', AId);
    Conexao.Confirmar;
  except
    Conexao.Cancelar;
    raise;
  end;
end;

function TProdutoService.Pesquisar(const ATermo: string): TSQLQuery;
begin
  { CAST + CONTAINING: o termo pode ser maior que CODIGO/CODIGO_BARRAS
    e o CONTAINING direto estoura com "string right truncation". }
  Result := FRepo.BuscarTodosParam(
    'EMPRESA_ID = :EMP AND ' +
    '(UPPER(CAST(DESCRICAO AS VARCHAR(1000))) CONTAINING UPPER(:T) OR ' +
    'UPPER(CAST(CODIGO AS VARCHAR(200))) CONTAINING UPPER(:T) OR ' +
    'UPPER(CAST(CODIGO_BARRAS AS VARCHAR(200))) CONTAINING UPPER(:T))',
    ['EMP', 'T'],
    [IntToStr(TSessao.GetInstance.EmpresaId), ATermo],
    'DESCRICAO');
end;

end.

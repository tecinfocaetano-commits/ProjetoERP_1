unit uFrmProdutos;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - FASE 2 - Formulário de Produtos
  Descrição: CRUD completo de Produtos
  ============================================================ }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls,
  ExtCtrls, Buttons, DBGrids, DB, SQLDB, ComCtrls,
  uFrmCadastroBase, uConexao, uSessao, uGradeService, uFrmCoresProduto,
  uProdutoService, uProduto;

type
  { TfrmProdutos }
  TfrmProdutos = class(TfrmCadastroBase)
    lblCodigo: TLabel;
    edtCodigo: TEdit;
    lblCodigoBarras: TLabel;
    edtCodigoBarras: TEdit;
    lblDescricao: TLabel;
    edtDescricao: TEdit;
    lblDescricaoPDV: TLabel;
    edtDescricaoPDV: TEdit;
    lblCategoria: TLabel;
    cmbCategoria: TComboBox;
    lblUnidade: TLabel;
    cmbUnidade: TComboBox;
    lblGrade: TLabel;
    cmbGrade: TComboBox;
    lblNcm: TLabel;
    edtNcm: TEdit;
    lblCest: TLabel;
    edtCest: TEdit;
    lblCfopVenda: TLabel;
    edtCfopVenda: TEdit;
    lblTipo: TLabel;
    cmbTipo: TComboBox;
    lblPrecoCusto: TLabel;
    edtPrecoCusto: TEdit;
    lblPrecoVenda: TLabel;
    edtPrecoVenda: TEdit;
    lblMargemLucro: TLabel;
    edtMargemLucro: TEdit;
    lblEstoqueMin: TLabel;
    edtEstoqueMin: TEdit;
    lblEstoqueMax: TLabel;
    edtEstoqueMax: TEdit;
    lblStatus: TLabel;
    cmbStatus: TComboBox;
    chkControlaEstoque: TCheckBox;
    lblCoresInfo: TLabel;
    btnCores: TButton;
    lblObservacoes: TLabel;
    mmoObservacoes: TMemo;
    lblFornecedor: TLabel;
    cmbFornecedor: TComboBox;
    lblProdutoFiscal: TLabel;
    cmbProdutoFiscal: TComboBox;
    lblPesoLiquido: TLabel;
    edtPesoLiquido: TEdit;
    lblPesoBruto: TLabel;
    edtPesoBruto: TEdit;
    lblImagem: TLabel;
    edtImagem: TEdit;
    btnSelecionarImagem: TButton;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure edtPrecoCustoExit(Sender: TObject);
    procedure edtMargemLucroExit(Sender: TObject);
    procedure btnCoresClick(Sender: TObject);
    procedure btnSelecionarImagemClick(Sender: TObject);
    procedure cmbTipoChange(Sender: TObject);
  protected
    procedure HabilitarCampos(AHabilitar: Boolean); override;
    procedure LimparCampos; override;
    procedure PreencherCampos; override;
    procedure PreencherObjeto; override;
    function Validar: Boolean; override;
    procedure CarregarDados(const AFiltro: string = ''); override;
    function Salvar: Boolean; override;
    function Excluir: Boolean; override;
  private
    FQuery: TSQLQuery;
    FGradeService: TGradeService;
    FProdutoService: TProdutoService;
    procedure ConfigurarGrid;
    procedure CarregarCategorias;
    procedure CarregarUnidades;
    procedure CarregarGrades;
    procedure CarregarFornecedores;
    procedure CarregarProdutosFiscais;
    function IdDoItemSelecionado(ACombo: TComboBox): Int64;
    procedure SelecionarItemPorId(ACombo: TComboBox; AId: Int64);
    procedure CalcularPrecoVenda;
    procedure AtualizarInfoCores;
  end;

var
  frmProdutos: TfrmProdutos;

implementation

{$R *.lfm}

{ TfrmProdutos }

procedure TfrmProdutos.FormCreate(Sender: TObject);
begin
  try
    // Inicializar FConexao primeiro (como faz a classe base)
    FConexao := TConexao.GetInstance;

    // Iniciar conexão com o banco
    if not FConexao.Conectado then
      FConexao.Conectar;

    FQuery := TSQLQuery.Create(Self);
    FQuery.DataBase := FConexao.Connection;
    FQuery.Transaction := FConexao.Transaction;

    FGradeService := TGradeService.Create;
    FProdutoService := TProdutoService.Create;

    // Criar DataSource1 se não existir
    if DataSource1 = nil then
      DataSource1 := TDataSource.Create(Self);

    lblTitulo.Caption := 'Cadastro de Produtos';
    Caption := 'Produtos';
    ConfigurarGrid;
    CarregarCategorias;
    CarregarUnidades;
    CarregarGrades;
    CarregarFornecedores;
    CarregarProdutosFiscais;

    // Inicializar ComboBox de status
    cmbStatus.Items.Clear;
    cmbStatus.Items.Add('Ativo');
    cmbStatus.Items.Add('Inativo');
    cmbStatus.ItemIndex := 0;

    // Tipo do produto: 'P' produto (comportamento padrao) ou 'S' servico
    cmbTipo.Items.Clear;
    cmbTipo.Items.Add('Produto');
    cmbTipo.Items.Add('Serviço');
    cmbTipo.ItemIndex := 0;
    cmbTipoChange(nil);

    // Permissões e estado inicial (mesmo contrato da classe base)
    CarregarPermissoesDaTela;
    ConfigurarEstado(efNavegando);
    Position := poScreenCenter;
    BorderStyle := bsSizeable;

    // Agora carregar os dados
    CarregarDados;
  except
    on E: Exception do
      MessageDlg('Erro ao inicializar formulário: ' + E.Message, mtError, [mbOK], 0);
  end;
end;

procedure TfrmProdutos.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FProdutoService);
  FreeAndNil(FGradeService);
  inherited;
end;

procedure TfrmProdutos.ConfigurarGrid;
begin
  dbGrid.Columns.Clear;
  with dbGrid.Columns.Add do begin Title.Caption := 'ID'; FieldName := 'ID'; Width := 50; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Código'; FieldName := 'CODIGO'; Width := 80; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Descrição'; FieldName := 'DESCRICAO'; Width := 250; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Tipo'; FieldName := 'TIPO_DESC'; Width := 70; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Preço Venda'; FieldName := 'PRECO_VENDA'; Width := 100; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'NCM'; FieldName := 'NCM'; Width := 80; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Ativo'; FieldName := 'ATIVO'; Width := 50; end;
end;

procedure TfrmProdutos.CarregarCategorias;
var
  LQuery: TSQLQuery;
begin
  cmbCategoria.Items.Clear;
  cmbCategoria.Items.Add(''); // vazio
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text := 'SELECT ID, NOME FROM CATEGORIA WHERE ATIVO = ''A'' ORDER BY NOME';
    LQuery.Open;
    while not LQuery.EOF do
    begin
      cmbCategoria.Items.AddObject(LQuery.FieldByName('NOME').AsString,
        TObject(PtrInt(LQuery.FieldByName('ID').AsLargeInt)));
      LQuery.Next;
    end;
  finally
    LQuery.Free;
  end;
end;

procedure TfrmProdutos.CarregarUnidades;
var
  LQuery: TSQLQuery;
begin
  cmbUnidade.Items.Clear;
  cmbUnidade.Items.Add(''); // vazio
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text := 'SELECT ID, SIGLA FROM UNIDADE ORDER BY SIGLA';
    LQuery.Open;
    while not LQuery.EOF do
    begin
      cmbUnidade.Items.AddObject(LQuery.FieldByName('SIGLA').AsString,
        TObject(PtrInt(LQuery.FieldByName('ID').AsLargeInt)));
      LQuery.Next;
    end;
  finally
    LQuery.Free;
  end;
end;

procedure TfrmProdutos.CarregarGrades;
var
  LQuery: TSQLQuery;
begin
  cmbGrade.Items.Clear;
  cmbGrade.Items.Add('');   { sem grade padrao }
  if FGradeService = nil then
    Exit;

  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    FGradeService.Carregar(LQuery);
    while not LQuery.EOF do
    begin
      if LQuery.FieldByName('ATIVO').AsString = 'A' then
        cmbGrade.Items.AddObject(LQuery.FieldByName('NOME').AsString,
          TObject(PtrInt(LQuery.FieldByName('ID').AsLargeInt)));
      LQuery.Next;
    end;
  finally
    LQuery.Free;
  end;
end;

procedure TfrmProdutos.CarregarFornecedores;
var
  LQuery: TSQLQuery;
begin
  cmbFornecedor.Items.Clear;
  cmbFornecedor.Items.AddObject('', TObject(PtrInt(0)));
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT ID, NOME FROM PESSOA ' +
      'WHERE EMPRESA_ID = :EMP AND TIPO = ''F'' AND ATIVO = ''A'' ' +
      'ORDER BY NOME';
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.Open;
    while not LQuery.EOF do
    begin
      cmbFornecedor.Items.AddObject(LQuery.FieldByName('NOME').AsString,
        TObject(PtrInt(LQuery.FieldByName('ID').AsLargeInt)));
      LQuery.Next;
    end;
  finally
    LQuery.Free;
  end;
end;

procedure TfrmProdutos.CarregarProdutosFiscais;
var
  LQuery: TSQLQuery;
begin
  cmbProdutoFiscal.Items.Clear;
  cmbProdutoFiscal.Items.AddObject('', TObject(PtrInt(0)));
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT ID, DESCRICAO FROM PRODUTO_FISCAL ' +
      'WHERE EMPRESA_ID = :EMP AND ATIVO = ''A'' ORDER BY DESCRICAO';
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.Open;
    while not LQuery.EOF do
    begin
      cmbProdutoFiscal.Items.AddObject(LQuery.FieldByName('DESCRICAO').AsString,
        TObject(PtrInt(LQuery.FieldByName('ID').AsLargeInt)));
      LQuery.Next;
    end;
  finally
    LQuery.Free;
  end;
end;

function TfrmProdutos.IdDoItemSelecionado(ACombo: TComboBox): Int64;
begin
  Result := 0;
  if (ACombo.ItemIndex >= 0) and
     (ACombo.Items.Objects[ACombo.ItemIndex] <> nil) then
    Result := Int64(PtrInt(ACombo.Items.Objects[ACombo.ItemIndex]));
end;

procedure TfrmProdutos.SelecionarItemPorId(ACombo: TComboBox; AId: Int64);
var
  LIdx: Integer;
begin
  ACombo.ItemIndex := 0;
  for LIdx := 0 to ACombo.Items.Count - 1 do
    if (ACombo.Items.Objects[LIdx] <> nil) and
       (Int64(PtrInt(ACombo.Items.Objects[LIdx])) = AId) then
    begin
      ACombo.ItemIndex := LIdx;
      Break;
    end;
end;

procedure TfrmProdutos.CalcularPrecoVenda;var
  LCusto, LMargem: Double;
begin
  LCusto := StrToFloatDef(edtPrecoCusto.Text, 0);
  LMargem := StrToFloatDef(edtMargemLucro.Text, 0);
  if (LCusto > 0) and (LMargem > 0) then
    edtPrecoVenda.Text := FormatFloat('#,##0.00', LCusto * (1 + LMargem / 100));
end;

procedure TfrmProdutos.edtPrecoCustoExit(Sender: TObject);
begin
  CalcularPrecoVenda;
end;

procedure TfrmProdutos.edtMargemLucroExit(Sender: TObject);
begin
  CalcularPrecoVenda;
end;

procedure TfrmProdutos.AtualizarInfoCores;
var
  LQuery: TSQLQuery;
begin
  if lblCoresInfo = nil then
    Exit;
  lblCoresInfo.Caption := 'Cores ativas: -';
  if FIdSelecionado <= 0 then
    Exit;

  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text :=
      'SELECT COUNT(*) AS TOTAL FROM COR ' +
      'WHERE PRODUTO_ID = :ID AND ATIVO = ''A''';
    LQuery.ParamByName('ID').AsLargeInt := FIdSelecionado;
    LQuery.Open;
    lblCoresInfo.Caption := 'Cores ativas: ' +
      IntToStr(LQuery.FieldByName('TOTAL').AsInteger);
  finally
    LQuery.Free;
  end;
end;

procedure TfrmProdutos.btnCoresClick(Sender: TObject);
var
  LForm: TfrmCoresProduto;
begin
  if FIdSelecionado <= 0 then
  begin
    MessageDlg('Selecione um produto já gravado para cadastrar as cores.',
      mtInformation, [mbOK], 0);
    Exit;
  end;

  LForm := TfrmCoresProduto.Create(Self);
  try
    LForm.ProdutoId := FIdSelecionado;
    LForm.ProdutoDescricao := Trim(edtDescricao.Text);
    LForm.ShowModal;
  finally
    LForm.Free;
  end;

  AtualizarInfoCores;
end;

procedure TfrmProdutos.CarregarDados(const AFiltro: string);
var
  LSQL: string;
begin
  LSQL := 'SELECT ID, CODIGO, DESCRICAO, ' +
    'CASE TIPO WHEN ''S'' THEN ''Serviço'' ELSE ''Produto'' END AS TIPO_DESC, ' +
    'PRECO_VENDA, NCM, ATIVO FROM PRODUTO WHERE EMPRESA_ID = :EMP';
  if AFiltro <> '' then
    LSQL := LSQL + ' AND (UPPER(DESCRICAO) CONTAINING UPPER(:FILTRO) OR CODIGO CONTAINING :FILTRO2 OR CODIGO_BARRAS CONTAINING :FILTRO3)';
  LSQL := LSQL + ' ORDER BY DESCRICAO';

  if FQuery.Active then
    FQuery.Close;
  FQuery.SQL.Text := LSQL;
  FQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
  if AFiltro <> '' then
  begin
    FQuery.ParamByName('FILTRO').AsString := AFiltro;
    FQuery.ParamByName('FILTRO2').AsString := AFiltro;
    FQuery.ParamByName('FILTRO3').AsString := AFiltro;
  end;
  FQuery.Open;
  DataSource1.DataSet := FQuery;
end;

procedure TfrmProdutos.HabilitarCampos(AHabilitar: Boolean);
begin
  edtCodigo.Enabled := AHabilitar;
  edtCodigoBarras.Enabled := AHabilitar;
  edtDescricao.Enabled := AHabilitar;
  edtDescricaoPDV.Enabled := AHabilitar;
  cmbCategoria.Enabled := AHabilitar;
  cmbUnidade.Enabled := AHabilitar;
  cmbGrade.Enabled := AHabilitar;
  edtNcm.Enabled := AHabilitar;
  edtCest.Enabled := AHabilitar;
  edtCfopVenda.Enabled := AHabilitar;
  edtPrecoCusto.Enabled := AHabilitar;
  edtPrecoVenda.Enabled := AHabilitar;
  edtMargemLucro.Enabled := AHabilitar;
  edtEstoqueMin.Enabled := AHabilitar;
  edtEstoqueMax.Enabled := AHabilitar;
  cmbStatus.Enabled := AHabilitar;
  cmbTipo.Enabled := AHabilitar;
  chkControlaEstoque.Enabled := AHabilitar and (cmbTipo.ItemIndex <> 1);
  mmoObservacoes.Enabled := AHabilitar;
  cmbFornecedor.Enabled := AHabilitar;
  cmbProdutoFiscal.Enabled := AHabilitar;
  edtPesoLiquido.Enabled := AHabilitar;
  edtPesoBruto.Enabled := AHabilitar;
  edtImagem.Enabled := AHabilitar;
  btnSelecionarImagem.Enabled := AHabilitar;
end;

procedure TfrmProdutos.cmbTipoChange(Sender: TObject);
begin
  if cmbTipo.ItemIndex = 1 then
    chkControlaEstoque.Checked := False;
  chkControlaEstoque.Enabled := cmbTipo.Enabled and (cmbTipo.ItemIndex <> 1);
end;

procedure TfrmProdutos.btnSelecionarImagemClick(Sender: TObject);
var
  LDlg: TOpenDialog;
begin
  LDlg := TOpenDialog.Create(Self);
  try
    LDlg.Title := 'Selecionar imagem do produto';
    LDlg.Filter :=
      'Imagens (*.png;*.jpg;*.jpeg;*.bmp;*.gif)|*.png;*.jpg;*.jpeg;*.bmp;*.gif|' +
      'Todos os arquivos (*.*)|*.*';
    LDlg.Options := LDlg.Options + [ofFileMustExist, ofPathMustExist];
    if Trim(edtImagem.Text) <> '' then
      LDlg.InitialDir := ExtractFileDir(edtImagem.Text);
    if LDlg.Execute then
      edtImagem.Text := LDlg.FileName;
  finally
    LDlg.Free;
  end;
end;

procedure TfrmProdutos.LimparCampos;
begin
  edtCodigo.Clear;
  edtCodigoBarras.Clear;
  edtDescricao.Clear;
  edtDescricaoPDV.Clear;
  cmbCategoria.ItemIndex := 0;
  cmbUnidade.ItemIndex := 0;
  cmbGrade.ItemIndex := 0;
  edtNcm.Clear;
  edtCest.Clear;
  edtCfopVenda.Clear;
  edtPrecoCusto.Text := '0,00';
  edtPrecoVenda.Text := '0,00';
  edtMargemLucro.Text := '0,00';
  edtEstoqueMin.Text := '0';
  edtEstoqueMax.Text := '0';
  cmbStatus.ItemIndex := 0;
  cmbTipo.ItemIndex := 0;
  chkControlaEstoque.Checked := True;
  cmbTipoChange(nil);
  mmoObservacoes.Clear;
  cmbFornecedor.ItemIndex := 0;
  cmbProdutoFiscal.ItemIndex := 0;
  edtPesoLiquido.Text := '0';
  edtPesoBruto.Text := '0';
  edtImagem.Clear;
  AtualizarInfoCores;
end;

procedure TfrmProdutos.PreencherCampos;
var
  LQuery: TSQLQuery;
  I: Integer;
  LGradeId, LCategoriaId, LUnidadeId, LFornecedorId, LProdutoFiscalId: Int64;
begin
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text := 'SELECT * FROM PRODUTO WHERE ID = :ID AND EMPRESA_ID = :EMP';
    LQuery.ParamByName('ID').AsLargeInt := FIdSelecionado;
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.Open;

    if not LQuery.IsEmpty then
    begin
      edtCodigo.Text := LQuery.FieldByName('CODIGO').AsString;
      edtCodigoBarras.Text := LQuery.FieldByName('CODIGO_BARRAS').AsString;
      edtDescricao.Text := LQuery.FieldByName('DESCRICAO').AsString;
      edtDescricaoPDV.Text := LQuery.FieldByName('DESCRICAO_PDV').AsString;
      edtNcm.Text := LQuery.FieldByName('NCM').AsString;
      edtCest.Text := LQuery.FieldByName('CEST').AsString;
      edtCfopVenda.Text := LQuery.FieldByName('CFOP_VENDA').AsString;
      edtPrecoCusto.Text := FormatFloat('#,##0.0000', LQuery.FieldByName('PRECO_CUSTO').AsFloat);
      edtPrecoVenda.Text := FormatFloat('#,##0.0000', LQuery.FieldByName('PRECO_VENDA').AsFloat);
      edtMargemLucro.Text := FormatFloat('#,##0.00', LQuery.FieldByName('MARGEM_LUCRO').AsFloat);
      edtEstoqueMin.Text := FormatFloat('#,##0.0000', LQuery.FieldByName('ESTOQUE_MINIMO').AsFloat);
      edtEstoqueMax.Text := FormatFloat('#,##0.0000', LQuery.FieldByName('ESTOQUE_MAXIMO').AsFloat);
      chkControlaEstoque.Checked := LQuery.FieldByName('CONTROLA_ESTOQUE').AsString = 'S';
      if LQuery.FindField('TIPO') <> nil then
      begin
        if Trim(LQuery.FieldByName('TIPO').AsString) = 'S' then
          cmbTipo.ItemIndex := 1
        else
          cmbTipo.ItemIndex := 0;
      end
      else
        cmbTipo.ItemIndex := 0;
      cmbTipoChange(nil);

      if LQuery.FieldByName('ATIVO').AsString = 'A' then
        cmbStatus.ItemIndex := 0
      else
        cmbStatus.ItemIndex := 1;

      cmbCategoria.ItemIndex := 0;
      LCategoriaId := LQuery.FieldByName('CATEGORIA_ID').AsLargeInt;
      if LCategoriaId > 0 then
        for I := 1 to cmbCategoria.Items.Count - 1 do
          if (cmbCategoria.Items.Objects[I] <> nil) and
             (PtrInt(cmbCategoria.Items.Objects[I]) = LCategoriaId) then
          begin
            cmbCategoria.ItemIndex := I;
            Break;
          end;

      cmbUnidade.ItemIndex := 0;
      LUnidadeId := LQuery.FieldByName('UNIDADE_ID').AsLargeInt;
      if LUnidadeId > 0 then
        for I := 1 to cmbUnidade.Items.Count - 1 do
          if (cmbUnidade.Items.Objects[I] <> nil) and
             (PtrInt(cmbUnidade.Items.Objects[I]) = LUnidadeId) then
          begin
            cmbUnidade.ItemIndex := I;
            Break;
          end;

      cmbGrade.ItemIndex := 0;
      LGradeId := 0;
      if not LQuery.FieldByName('GRADE_ID').IsNull then
        LGradeId := LQuery.FieldByName('GRADE_ID').AsLargeInt;
      if LGradeId > 0 then
        for I := 1 to cmbGrade.Items.Count - 1 do
          if (cmbGrade.Items.Objects[I] <> nil) and
             (PtrInt(cmbGrade.Items.Objects[I]) = LGradeId) then
          begin
            cmbGrade.ItemIndex := I;
            Break;
          end;

      if not LQuery.FieldByName('PESO_LIQUIDO').IsNull then
        edtPesoLiquido.Text := FormatFloat('#,##0.0000',
          LQuery.FieldByName('PESO_LIQUIDO').AsFloat)
      else
        edtPesoLiquido.Text := '0';
      if not LQuery.FieldByName('PESO_BRUTO').IsNull then
        edtPesoBruto.Text := FormatFloat('#,##0.0000',
          LQuery.FieldByName('PESO_BRUTO').AsFloat)
      else
        edtPesoBruto.Text := '0';
      if not LQuery.FieldByName('IMAGEM').IsNull then
        edtImagem.Text := LQuery.FieldByName('IMAGEM').AsString
      else
        edtImagem.Clear;

      LFornecedorId := 0;
      if not LQuery.FieldByName('FORNECEDOR_ID').IsNull then
        LFornecedorId := LQuery.FieldByName('FORNECEDOR_ID').AsLargeInt;
      SelecionarItemPorId(cmbFornecedor, LFornecedorId);

      LProdutoFiscalId := 0;
      if not LQuery.FieldByName('PRODUTO_FISCAL_ID').IsNull then
        LProdutoFiscalId := LQuery.FieldByName('PRODUTO_FISCAL_ID').AsLargeInt;
      SelecionarItemPorId(cmbProdutoFiscal, LProdutoFiscalId);

      mmoObservacoes.Text := LQuery.FieldByName('OBSERVACOES').AsString;
    end;
  finally
    LQuery.Free;
  end;
  AtualizarInfoCores;
end;

procedure TfrmProdutos.PreencherObjeto;
begin
  // montado direto no Salvar
end;

function TfrmProdutos.Validar: Boolean;
begin
  Result := False;

  if Trim(edtDescricao.Text) = '' then
  begin
    MessageDlg('O campo Descrição é obrigatório.', mtWarning, [mbOK], 0);
    edtDescricao.SetFocus;
    Exit;
  end;

  if (cmbCategoria.ItemIndex <= 0) or
     (cmbCategoria.Items.Objects[cmbCategoria.ItemIndex] = nil) then
  begin
    MessageDlg('Selecione a Categoria do produto.', mtWarning, [mbOK], 0);
    cmbCategoria.SetFocus;
    Exit;
  end;

  if (cmbUnidade.ItemIndex <= 0) or
     (cmbUnidade.Items.Objects[cmbUnidade.ItemIndex] = nil) then
  begin
    MessageDlg('Selecione a Unidade do produto.', mtWarning, [mbOK], 0);
    cmbUnidade.SetFocus;
    Exit;
  end;

  if StrToFloatDef(edtPrecoVenda.Text, 0) <= 0 then
  begin
    MessageDlg('O Preço de Venda deve ser maior que zero.', mtWarning, [mbOK], 0);
    edtPrecoVenda.SetFocus;
    Exit;
  end;

  if StrToFloatDef(edtPesoLiquido.Text, 0) < 0 then
  begin
    MessageDlg('O Peso Líquido não pode ser negativo.', mtWarning, [mbOK], 0);
    edtPesoLiquido.SetFocus;
    Exit;
  end;

  if StrToFloatDef(edtPesoBruto.Text, 0) < 0 then
  begin
    MessageDlg('O Peso Bruto não pode ser negativo.', mtWarning, [mbOK], 0);
    edtPesoBruto.SetFocus;
    Exit;
  end;

  if Length(Trim(edtImagem.Text)) > 255 then
  begin
    MessageDlg('O caminho da imagem deve ter no máximo 255 caracteres.',
      mtWarning, [mbOK], 0);
    edtImagem.SetFocus;
    Exit;
  end;

  Result := True;
end;

function TfrmProdutos.Salvar: Boolean;
var
  LProduto: TProduto;
begin
  Result := False;
  LProduto := nil;
  try
    if FEstado = efInserindo then
      LProduto := TProduto.Create
    else
    begin
      { preserva campos fiscais que a tela não expõe (CFOP compra,
        CST e alíquotas) ao editar um produto já gravado }
      LProduto := FProdutoService.BuscarPorId(FIdSelecionado);
      if LProduto = nil then
        LProduto := TProduto.Create;
    end;

    if FEstado = efInserindo then
      LProduto.Id := 0
    else
      LProduto.Id := FIdSelecionado;
    LProduto.EmpresaId := TSessao.GetInstance.EmpresaId;

    { categoria e unidade sao obrigatorias (dominio DM_ID NOT NULL) }
    if (cmbCategoria.ItemIndex > 0) and
       (cmbCategoria.Items.Objects[cmbCategoria.ItemIndex] <> nil) then
      LProduto.CategoriaId :=
        PtrInt(cmbCategoria.Items.Objects[cmbCategoria.ItemIndex])
    else
      LProduto.CategoriaId := 0;

    if (cmbUnidade.ItemIndex > 0) and
       (cmbUnidade.Items.Objects[cmbUnidade.ItemIndex] <> nil) then
      LProduto.UnidadeId :=
        PtrInt(cmbUnidade.Items.Objects[cmbUnidade.ItemIndex])
    else
      LProduto.UnidadeId := 0;

    { grade padrao do produto (usada para preencher a grade no pedido) }
    if (cmbGrade.ItemIndex > 0) and
       (cmbGrade.Items.Objects[cmbGrade.ItemIndex] <> nil) then
      LProduto.GradeId :=
        PtrInt(cmbGrade.Items.Objects[cmbGrade.ItemIndex])
    else
      LProduto.GradeId := 0;

    LProduto.Codigo := Trim(edtCodigo.Text);
    LProduto.CodigoBarras := Trim(edtCodigoBarras.Text);
    LProduto.Descricao := Trim(edtDescricao.Text);
    LProduto.DescricaoPDV := Trim(edtDescricaoPDV.Text);
    LProduto.Ncm := Trim(edtNcm.Text);
    LProduto.Cest := Trim(edtCest.Text);
    LProduto.CfopVenda := Trim(edtCfopVenda.Text);
    LProduto.FornecedorId := IdDoItemSelecionado(cmbFornecedor);
    LProduto.ProdutoFiscalId := IdDoItemSelecionado(cmbProdutoFiscal);
    LProduto.PesoLiquido := StrToFloatDef(edtPesoLiquido.Text, 0);
    LProduto.PesoBruto := StrToFloatDef(edtPesoBruto.Text, 0);
    LProduto.Imagem := Trim(edtImagem.Text);
    LProduto.PrecoCusto := StrToFloatDef(edtPrecoCusto.Text, 0);
    LProduto.PrecoVenda := StrToFloatDef(edtPrecoVenda.Text, 0);
    LProduto.MargemLucro := StrToFloatDef(edtMargemLucro.Text, 0);
    LProduto.EstoqueMinimo := StrToFloatDef(edtEstoqueMin.Text, 0);
    LProduto.EstoqueMaximo := StrToFloatDef(edtEstoqueMax.Text, 0);
    if cmbTipo.ItemIndex = 1 then
      LProduto.Tipo := 'S'
    else
      LProduto.Tipo := 'P';
    LProduto.ControlaEstoque := chkControlaEstoque.Checked and
      (LProduto.Tipo <> 'S');
    LProduto.Observacoes := mmoObservacoes.Text;
    if cmbStatus.ItemIndex = 0 then
      LProduto.Ativo := 'A'
    else
      LProduto.Ativo := 'I';

    if LProduto.Id = 0 then
      LProduto.Id := FProdutoService.Inserir(LProduto)
    else
      FProdutoService.Atualizar(LProduto);
    Result := True;
  except
    on E: Exception do
      MessageDlg('Erro ao salvar: ' + E.Message, mtError, [mbOK], 0);
  end;
  LProduto.Free;
end;

function TfrmProdutos.Excluir: Boolean;
begin
  Result := False;
  try
    FProdutoService.Excluir(FIdSelecionado);
    Result := True;
  except
    on E: Exception do
      MessageDlg('Erro ao excluir: ' + E.Message, mtError, [mbOK], 0);
  end;
end;

end.

unit uFrmEmpresa;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - F4 - Formulário: Empresa
  CRUD do cadastro EMPRESA (tabela dona do tenant).
  Regras no TEmpresaService; a tela só monta e valida campos.
  ============================================================ }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls,
  ExtCtrls, Buttons, DBGrids, DB, SQLDB, ComCtrls,
  uFrmCadastroBase, uConexao, uEmpresaService, uEmpresa;

type
  { TfrmEmpresa }
  TfrmEmpresa = class(TfrmCadastroBase)
    lblRazaoSocial: TLabel;
    edtRazaoSocial: TEdit;
    lblStatus: TLabel;
    cmbStatus: TComboBox;
    lblNomeFantasia: TLabel;
    edtNomeFantasia: TEdit;
    lblCnpj: TLabel;
    edtCnpj: TEdit;
    lblIe: TLabel;
    edtIe: TEdit;
    lblIm: TLabel;
    edtIm: TEdit;
    lblTelefone: TLabel;
    edtTelefone: TEdit;
    lblEmail: TLabel;
    edtEmail: TEdit;
    lblEndereco: TLabel;
    edtEndereco: TEdit;
    lblNumero: TLabel;
    edtNumero: TEdit;
    lblComplemento: TLabel;
    edtComplemento: TEdit;
    lblBairro: TLabel;
    edtBairro: TEdit;
    lblCidade: TLabel;
    edtCidade: TEdit;
    lblUf: TLabel;
    edtUf: TEdit;
    lblCep: TLabel;
    edtCep: TEdit;
    lblRegime: TLabel;
    cmbRegime: TComboBox;
    lblCrt: TLabel;
    cmbCrt: TComboBox;
    lblLogo: TLabel;
    edtLogo: TEdit;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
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
    FService: TEmpresaService;
    procedure ConfigurarGrid;
    procedure SelecionarCombo(ACombo: TComboBox; AValor: Integer);
  end;

var
  frmEmpresa: TfrmEmpresa;

implementation

{$R *.lfm}

{ TfrmEmpresa }

procedure TfrmEmpresa.FormCreate(Sender: TObject);
begin
  try
    FConexao := TConexao.GetInstance;
    if not FConexao.Conectado then
      FConexao.Conectar;

    FQuery := TSQLQuery.Create(Self);
    FQuery.DataBase := FConexao.Connection;
    FQuery.Transaction := FConexao.Transaction;
    FService := TEmpresaService.Create;

    lblTitulo.Caption := 'Cadastro de Empresas';
    Caption := 'Empresas';
    ConfigurarGrid;

    cmbStatus.Items.Clear;
    cmbStatus.Items.Add('Ativo');
    cmbStatus.Items.Add('Inativo');
    cmbStatus.ItemIndex := 0;

    cmbRegime.Items.Clear;
    cmbRegime.Items.Add('1 - Simples Nacional');
    cmbRegime.Items.Add('2 - Simples Nacional (excesso)');
    cmbRegime.Items.Add('3 - Regime Normal');
    cmbRegime.ItemIndex := 0;

    cmbCrt.Items.Clear;
    cmbCrt.Items.Add('1 - Simples Nacional');
    cmbCrt.Items.Add('2 - Simples Nacional (excesso)');
    cmbCrt.Items.Add('3 - Regime Normal');
    cmbCrt.ItemIndex := 0;

    CarregarPermissoesDaTela;
    ConfigurarEstado(efNavegando);
    Position := poScreenCenter;
    BorderStyle := bsSizeable;
    CarregarDados;
  except
    on E: Exception do
      MessageDlg('Erro ao inicializar formulário: ' + E.Message, mtError, [mbOK], 0);
  end;
end;

procedure TfrmEmpresa.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FService);
  inherited;
end;

procedure TfrmEmpresa.ConfigurarGrid;
begin
  dbGrid.Columns.Clear;
  with dbGrid.Columns.Add do begin Title.Caption := 'ID'; FieldName := 'ID'; Width := 50; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Razão Social'; FieldName := 'RAZAO_SOCIAL'; Width := 250; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Nome Fantasia'; FieldName := 'NOME_FANTASIA'; Width := 200; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'CNPJ'; FieldName := 'CNPJ'; Width := 130; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Cidade'; FieldName := 'CIDADE'; Width := 130; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'UF'; FieldName := 'UF'; Width := 40; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Ativo'; FieldName := 'ATIVO'; Width := 50; end;
end;

procedure TfrmEmpresa.SelecionarCombo(ACombo: TComboBox; AValor: Integer);
begin
  if (AValor >= 1) and (AValor <= ACombo.Items.Count) then
    ACombo.ItemIndex := AValor - 1
  else
    ACombo.ItemIndex := 0;
end;

procedure TfrmEmpresa.CarregarDados(const AFiltro: string);
var
  LSQL: string;
begin
  LSQL := 'SELECT * FROM EMPRESA';
  if AFiltro <> '' then
    LSQL := LSQL +
      ' WHERE UPPER(CAST(RAZAO_SOCIAL AS VARCHAR(1000))) CONTAINING UPPER(:FILTRO)' +
      ' OR UPPER(CAST(NOME_FANTASIA AS VARCHAR(1000))) CONTAINING UPPER(:FILTRO)' +
      ' OR UPPER(CAST(COALESCE(CNPJ, '''') AS VARCHAR(1000))) CONTAINING UPPER(:FILTRO)';
  LSQL := LSQL + ' ORDER BY RAZAO_SOCIAL';

  if FQuery.Active then
    FQuery.Close;
  FQuery.SQL.Text := LSQL;
  if AFiltro <> '' then
    FQuery.ParamByName('FILTRO').AsString := AFiltro;
  FQuery.Open;
  DataSource1.DataSet := FQuery;
end;

procedure TfrmEmpresa.HabilitarCampos(AHabilitar: Boolean);
begin
  edtRazaoSocial.Enabled := AHabilitar;
  edtNomeFantasia.Enabled := AHabilitar;
  edtCnpj.Enabled := AHabilitar;
  edtIe.Enabled := AHabilitar;
  edtIm.Enabled := AHabilitar;
  edtTelefone.Enabled := AHabilitar;
  edtEmail.Enabled := AHabilitar;
  edtEndereco.Enabled := AHabilitar;
  edtNumero.Enabled := AHabilitar;
  edtComplemento.Enabled := AHabilitar;
  edtBairro.Enabled := AHabilitar;
  edtCidade.Enabled := AHabilitar;
  edtUf.Enabled := AHabilitar;
  edtCep.Enabled := AHabilitar;
  cmbRegime.Enabled := AHabilitar;
  cmbCrt.Enabled := AHabilitar;
  edtLogo.Enabled := AHabilitar;
  cmbStatus.Enabled := AHabilitar;
end;

procedure TfrmEmpresa.LimparCampos;
begin
  edtRazaoSocial.Clear;
  edtNomeFantasia.Clear;
  edtCnpj.Clear;
  edtIe.Clear;
  edtIm.Clear;
  edtTelefone.Clear;
  edtEmail.Clear;
  edtEndereco.Clear;
  edtNumero.Clear;
  edtComplemento.Clear;
  edtBairro.Clear;
  edtCidade.Clear;
  edtUf.Clear;
  edtCep.Clear;
  edtLogo.Clear;
  cmbRegime.ItemIndex := 0;
  cmbCrt.ItemIndex := 0;
  cmbStatus.ItemIndex := 0;
end;

procedure TfrmEmpresa.PreencherCampos;
begin
  if DataSource1.DataSet.Active and (not DataSource1.DataSet.IsEmpty) then
  begin
    edtRazaoSocial.Text := DataSource1.DataSet.FieldByName('RAZAO_SOCIAL').AsString;
    edtNomeFantasia.Text := DataSource1.DataSet.FieldByName('NOME_FANTASIA').AsString;
    edtCnpj.Text := DataSource1.DataSet.FieldByName('CNPJ').AsString;
    edtIe.Text := DataSource1.DataSet.FieldByName('IE').AsString;
    edtIm.Text := DataSource1.DataSet.FieldByName('IM').AsString;
    edtTelefone.Text := DataSource1.DataSet.FieldByName('TELEFONE').AsString;
    edtEmail.Text := DataSource1.DataSet.FieldByName('EMAIL').AsString;
    edtEndereco.Text := DataSource1.DataSet.FieldByName('ENDERECO').AsString;
    edtNumero.Text := DataSource1.DataSet.FieldByName('NUMERO').AsString;
    edtComplemento.Text := DataSource1.DataSet.FieldByName('COMPLEMENTO').AsString;
    edtBairro.Text := DataSource1.DataSet.FieldByName('BAIRRO').AsString;
    edtCidade.Text := DataSource1.DataSet.FieldByName('CIDADE').AsString;
    edtUf.Text := Trim(DataSource1.DataSet.FieldByName('UF').AsString);
    edtCep.Text := DataSource1.DataSet.FieldByName('CEP').AsString;
    edtLogo.Text := DataSource1.DataSet.FieldByName('LOGO').AsString;
    if not DataSource1.DataSet.FieldByName('REGIME_TRIBUTARIO').IsNull then
      SelecionarCombo(cmbRegime,
        DataSource1.DataSet.FieldByName('REGIME_TRIBUTARIO').AsInteger)
    else
      cmbRegime.ItemIndex := 0;
    if not DataSource1.DataSet.FieldByName('CRT').IsNull then
      SelecionarCombo(cmbCrt, DataSource1.DataSet.FieldByName('CRT').AsInteger)
    else
      cmbCrt.ItemIndex := 0;
    if Trim(DataSource1.DataSet.FieldByName('ATIVO').AsString) = 'A' then
      cmbStatus.ItemIndex := 0
    else
      cmbStatus.ItemIndex := 1;
  end;
end;

procedure TfrmEmpresa.PreencherObjeto;
begin
  { lido direto no Salvar }
end;

function TfrmEmpresa.Validar: Boolean;
begin
  Result := False;
  if Trim(edtRazaoSocial.Text) = '' then
  begin
    MessageDlg('O campo Razão Social é obrigatório.', mtWarning, [mbOK], 0);
    edtRazaoSocial.SetFocus;
    Exit;
  end;
  if Trim(edtNomeFantasia.Text) = '' then
  begin
    MessageDlg('O campo Nome Fantasia é obrigatório.', mtWarning, [mbOK], 0);
    edtNomeFantasia.SetFocus;
    Exit;
  end;
  Result := True;
end;

function TfrmEmpresa.Salvar: Boolean;
var
  LEmpresa: TEmpresa;
begin
  Result := False;
  LEmpresa := TEmpresa.Create;
  try
    try
      if FEstado = efInserindo then
        LEmpresa.Id := 0
      else
        LEmpresa.Id := FIdSelecionado;
      LEmpresa.RazaoSocial := Trim(edtRazaoSocial.Text);
      LEmpresa.NomeFantasia := Trim(edtNomeFantasia.Text);
      LEmpresa.CNPJ := Trim(edtCnpj.Text);
      LEmpresa.IE := Trim(edtIe.Text);
      LEmpresa.IM := Trim(edtIm.Text);
      LEmpresa.Telefone := Trim(edtTelefone.Text);
      LEmpresa.Email := Trim(edtEmail.Text);
      LEmpresa.Endereco := Trim(edtEndereco.Text);
      LEmpresa.Numero := Trim(edtNumero.Text);
      LEmpresa.Complemento := Trim(edtComplemento.Text);
      LEmpresa.Bairro := Trim(edtBairro.Text);
      LEmpresa.Cidade := Trim(edtCidade.Text);
      LEmpresa.UF := UpperCase(Trim(edtUf.Text));
      LEmpresa.CEP := Trim(edtCep.Text);
      LEmpresa.Logo := Trim(edtLogo.Text);
      LEmpresa.RegimeTributario := cmbRegime.ItemIndex + 1;
      LEmpresa.CRT := cmbCrt.ItemIndex + 1;
      if cmbStatus.ItemIndex = 0 then
        LEmpresa.Ativo := 'A'
      else
        LEmpresa.Ativo := 'I';

      if LEmpresa.Id = 0 then
        LEmpresa.Id := FService.Inserir(LEmpresa)
      else
        FService.Atualizar(LEmpresa);
      Result := True;
    except
      on E: Exception do
        MessageDlg('Erro ao salvar: ' + E.Message, mtError, [mbOK], 0);
    end;
  finally
    LEmpresa.Free;
  end;
end;

function TfrmEmpresa.Excluir: Boolean;
begin
  Result := False;
  try
    FService.Excluir(FIdSelecionado);
    Result := True;
  except
    on E: Exception do
      MessageDlg('Erro ao excluir: ' + E.Message, mtError, [mbOK], 0);
  end;
end;

end.

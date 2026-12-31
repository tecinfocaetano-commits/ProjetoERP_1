unit uFrmUnidade;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - F4 - Formulário: Unidade
  CRUD de UNIDADE (unidades de medida, tabela global).
  Regras no TUnidadeService; a tela só monta e valida campos.
  ============================================================ }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls,
  ExtCtrls, Buttons, DBGrids, DB, SQLDB, ComCtrls,
  uFrmCadastroBase, uConexao, uUnidadeService, uUnidade;

type
  { TfrmUnidade }
  TfrmUnidade = class(TfrmCadastroBase)
    lblNome: TLabel;
    edtNome: TEdit;
    lblStatus: TLabel;
    cmbStatus: TComboBox;
    lblSigla: TLabel;
    edtSigla: TEdit;
    lblAbreviatura: TLabel;
    edtAbreviatura: TEdit;
    lblDescricao: TLabel;
    memDescricao: TMemo;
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
    FService: TUnidadeService;
    procedure ConfigurarGrid;
  end;

var
  frmUnidade: TfrmUnidade;

implementation

{$R *.lfm}

{ TfrmUnidade }

procedure TfrmUnidade.FormCreate(Sender: TObject);
begin
  try
    FConexao := TConexao.GetInstance;
    if not FConexao.Conectado then
      FConexao.Conectar;

    FQuery := TSQLQuery.Create(Self);
    FQuery.DataBase := FConexao.Connection;
    FQuery.Transaction := FConexao.Transaction;
    FService := TUnidadeService.Create;

    lblTitulo.Caption := 'Cadastro de Unidades';
    Caption := 'Unidades';
    ConfigurarGrid;

    cmbStatus.Items.Clear;
    cmbStatus.Items.Add('Ativo');
    cmbStatus.Items.Add('Inativo');
    cmbStatus.ItemIndex := 0;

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

procedure TfrmUnidade.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FService);
  inherited;
end;

procedure TfrmUnidade.ConfigurarGrid;
begin
  dbGrid.Columns.Clear;
  with dbGrid.Columns.Add do begin Title.Caption := 'ID'; FieldName := 'ID'; Width := 50; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Nome'; FieldName := 'NOME'; Width := 250; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Sigla'; FieldName := 'SIGLA'; Width := 70; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Abreviatura'; FieldName := 'ABREVIATURA'; Width := 100; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Ativo'; FieldName := 'ATIVO'; Width := 50; end;
end;

procedure TfrmUnidade.CarregarDados(const AFiltro: string);
var
  LSQL: string;
begin
  LSQL := 'SELECT ID, NOME, ABREVIATURA, SIGLA, DESCRICAO, ATIVO FROM UNIDADE';
  if AFiltro <> '' then
    LSQL := LSQL +
      ' WHERE UPPER(CAST(NOME AS VARCHAR(1000))) CONTAINING UPPER(:FILTRO)' +
      ' OR UPPER(CAST(COALESCE(SIGLA, '''') AS VARCHAR(1000))) CONTAINING UPPER(:FILTRO)' +
      ' OR UPPER(CAST(COALESCE(ABREVIATURA, '''') AS VARCHAR(1000))) CONTAINING UPPER(:FILTRO)';
  LSQL := LSQL + ' ORDER BY NOME';

  if FQuery.Active then
    FQuery.Close;
  FQuery.SQL.Text := LSQL;
  if AFiltro <> '' then
    FQuery.ParamByName('FILTRO').AsString := AFiltro;
  FQuery.Open;
  DataSource1.DataSet := FQuery;
end;

procedure TfrmUnidade.HabilitarCampos(AHabilitar: Boolean);
begin
  edtNome.Enabled := AHabilitar;
  edtSigla.Enabled := AHabilitar;
  edtAbreviatura.Enabled := AHabilitar;
  memDescricao.Enabled := AHabilitar;
  cmbStatus.Enabled := AHabilitar;
end;

procedure TfrmUnidade.LimparCampos;
begin
  edtNome.Clear;
  edtSigla.Clear;
  edtAbreviatura.Clear;
  memDescricao.Clear;
  cmbStatus.ItemIndex := 0;
end;

procedure TfrmUnidade.PreencherCampos;
begin
  if DataSource1.DataSet.Active and (not DataSource1.DataSet.IsEmpty) then
  begin
    edtNome.Text := DataSource1.DataSet.FieldByName('NOME').AsString;
    edtSigla.Text := DataSource1.DataSet.FieldByName('SIGLA').AsString;
    edtAbreviatura.Text := DataSource1.DataSet.FieldByName('ABREVIATURA').AsString;
    memDescricao.Text := DataSource1.DataSet.FieldByName('DESCRICAO').AsString;
    if Trim(DataSource1.DataSet.FieldByName('ATIVO').AsString) = 'A' then
      cmbStatus.ItemIndex := 0
    else
      cmbStatus.ItemIndex := 1;
  end;
end;

procedure TfrmUnidade.PreencherObjeto;
begin
  { lido direto no Salvar }
end;

function TfrmUnidade.Validar: Boolean;
begin
  Result := False;
  if Trim(edtNome.Text) = '' then
  begin
    MessageDlg('O campo Nome é obrigatório.', mtWarning, [mbOK], 0);
    edtNome.SetFocus;
    Exit;
  end;
  Result := True;
end;

function TfrmUnidade.Salvar: Boolean;
var
  LUnidade: TUnidade;
begin
  Result := False;
  LUnidade := TUnidade.Create;
  try
    try
      if FEstado = efInserindo then
        LUnidade.Id := 0
      else
        LUnidade.Id := FIdSelecionado;
      LUnidade.Nome := Trim(edtNome.Text);
      LUnidade.Sigla := UpperCase(Trim(edtSigla.Text));
      LUnidade.Abreviatura := UpperCase(Trim(edtAbreviatura.Text));
      LUnidade.Descricao := Trim(memDescricao.Text);
      if cmbStatus.ItemIndex = 0 then
        LUnidade.Ativo := 'A'
      else
        LUnidade.Ativo := 'I';

      if LUnidade.Id = 0 then
        LUnidade.Id := FService.Inserir(LUnidade)
      else
        FService.Atualizar(LUnidade);
      Result := True;
    except
      on E: Exception do
        MessageDlg('Erro ao salvar: ' + E.Message, mtError, [mbOK], 0);
    end;
  finally
    LUnidade.Free;
  end;
end;

function TfrmUnidade.Excluir: Boolean;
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

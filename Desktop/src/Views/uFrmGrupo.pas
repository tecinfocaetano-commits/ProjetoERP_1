unit uFrmGrupo;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - F4 - Formulário: Grupo
  CRUD de GRUPO (grupos de usuários/permissões, tabela global).
  Regras no TGrupoService; a tela só monta e valida campos.
  ============================================================ }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls,
  ExtCtrls, Buttons, DBGrids, DB, SQLDB, ComCtrls,
  uFrmCadastroBase, uConexao, uGrupoService, uGrupo;

type
  { TfrmGrupo }
  TfrmGrupo = class(TfrmCadastroBase)
    lblNome: TLabel;
    edtNome: TEdit;
    lblStatus: TLabel;
    cmbStatus: TComboBox;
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
    FService: TGrupoService;
    procedure ConfigurarGrid;
  end;

var
  frmGrupo: TfrmGrupo;

implementation

{$R *.lfm}

{ TfrmGrupo }

procedure TfrmGrupo.FormCreate(Sender: TObject);
begin
  try
    FConexao := TConexao.GetInstance;
    if not FConexao.Conectado then
      FConexao.Conectar;

    FQuery := TSQLQuery.Create(Self);
    FQuery.DataBase := FConexao.Connection;
    FQuery.Transaction := FConexao.Transaction;
    FService := TGrupoService.Create;

    lblTitulo.Caption := 'Cadastro de Grupos';
    Caption := 'Grupos';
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

procedure TfrmGrupo.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FService);
  inherited;
end;

procedure TfrmGrupo.ConfigurarGrid;
begin
  dbGrid.Columns.Clear;
  with dbGrid.Columns.Add do begin Title.Caption := 'ID'; FieldName := 'ID'; Width := 50; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Nome'; FieldName := 'NOME'; Width := 220; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Descrição'; FieldName := 'DESCRICAO'; Width := 350; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Ativo'; FieldName := 'ATIVO'; Width := 50; end;
end;

procedure TfrmGrupo.CarregarDados(const AFiltro: string);
var
  LSQL: string;
begin
  LSQL := 'SELECT ID, NOME, DESCRICAO, ATIVO FROM GRUPO';
  if AFiltro <> '' then
    LSQL := LSQL +
      ' WHERE UPPER(CAST(NOME AS VARCHAR(1000))) CONTAINING UPPER(:FILTRO)' +
      ' OR UPPER(CAST(COALESCE(DESCRICAO, '''') AS VARCHAR(1000))) CONTAINING UPPER(:FILTRO)';
  LSQL := LSQL + ' ORDER BY NOME';

  if FQuery.Active then
    FQuery.Close;
  FQuery.SQL.Text := LSQL;
  if AFiltro <> '' then
    FQuery.ParamByName('FILTRO').AsString := AFiltro;
  FQuery.Open;
  DataSource1.DataSet := FQuery;
end;

procedure TfrmGrupo.HabilitarCampos(AHabilitar: Boolean);
begin
  edtNome.Enabled := AHabilitar;
  memDescricao.Enabled := AHabilitar;
  cmbStatus.Enabled := AHabilitar;
end;

procedure TfrmGrupo.LimparCampos;
begin
  edtNome.Clear;
  memDescricao.Clear;
  cmbStatus.ItemIndex := 0;
end;

procedure TfrmGrupo.PreencherCampos;
begin
  if DataSource1.DataSet.Active and (not DataSource1.DataSet.IsEmpty) then
  begin
    edtNome.Text := DataSource1.DataSet.FieldByName('NOME').AsString;
    memDescricao.Text := DataSource1.DataSet.FieldByName('DESCRICAO').AsString;
    if Trim(DataSource1.DataSet.FieldByName('ATIVO').AsString) = 'A' then
      cmbStatus.ItemIndex := 0
    else
      cmbStatus.ItemIndex := 1;
  end;
end;

procedure TfrmGrupo.PreencherObjeto;
begin
  { lido direto no Salvar }
end;

function TfrmGrupo.Validar: Boolean;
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

function TfrmGrupo.Salvar: Boolean;
var
  LGrupo: TGrupo;
begin
  Result := False;
  LGrupo := TGrupo.Create;
  try
    try
      if FEstado = efInserindo then
        LGrupo.Id := 0
      else
        LGrupo.Id := FIdSelecionado;
      LGrupo.Nome := Trim(edtNome.Text);
      LGrupo.Descricao := Trim(memDescricao.Text);
      if cmbStatus.ItemIndex = 0 then
        LGrupo.Ativo := 'A'
      else
        LGrupo.Ativo := 'I';

      if LGrupo.Id = 0 then
        LGrupo.Id := FService.Inserir(LGrupo)
      else
        FService.Atualizar(LGrupo);
      Result := True;
    except
      on E: Exception do
        MessageDlg('Erro ao salvar: ' + E.Message, mtError, [mbOK], 0);
    end;
  finally
    LGrupo.Free;
  end;
end;

function TfrmGrupo.Excluir: Boolean;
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

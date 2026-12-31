unit uFrmCondicaoPagamento;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - F4 - Formulário: Condição de Pagamento
  CRUD de CONDICAO_PAGAMENTO (tabela global).
  Regras no TCondicaoPagamentoService; STATUS/ATIVO são mantidos
  sincronizados pelo service.
  ============================================================ }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls,
  ExtCtrls, Buttons, DBGrids, DB, SQLDB, ComCtrls,
  uFrmCadastroBase, uConexao, uCondicaoPagamentoService,
  uCondicaoPagamento;

type
  { TfrmCondicaoPagamento }
  TfrmCondicaoPagamento = class(TfrmCadastroBase)
    lblDescricao: TLabel;
    edtDescricao: TEdit;
    lblStatus: TLabel;
    cmbStatus: TComboBox;
    lblParcelas: TLabel;
    edtParcelas: TEdit;
    lblDias: TLabel;
    edtDias: TEdit;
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
    FService: TCondicaoPagamentoService;
    procedure ConfigurarGrid;
  end;

var
  frmCondicaoPagamento: TfrmCondicaoPagamento;

implementation

{$R *.lfm}

{ TfrmCondicaoPagamento }

procedure TfrmCondicaoPagamento.FormCreate(Sender: TObject);
begin
  try
    FConexao := TConexao.GetInstance;
    if not FConexao.Conectado then
      FConexao.Conectar;

    FQuery := TSQLQuery.Create(Self);
    FQuery.DataBase := FConexao.Connection;
    FQuery.Transaction := FConexao.Transaction;
    FService := TCondicaoPagamentoService.Create;

    lblTitulo.Caption := 'Cadastro de Condições de Pagamento';
    Caption := 'Condições de Pagamento';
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

procedure TfrmCondicaoPagamento.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FService);
  inherited;
end;

procedure TfrmCondicaoPagamento.ConfigurarGrid;
begin
  dbGrid.Columns.Clear;
  with dbGrid.Columns.Add do begin Title.Caption := 'ID'; FieldName := 'ID'; Width := 50; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Descrição'; FieldName := 'DESCRICAO'; Width := 300; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Parcelas'; FieldName := 'PARCELAS'; Width := 70; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Dias entre parcelas'; FieldName := 'DIAS_ENTRE_PARCELAS'; Width := 130; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Status'; FieldName := 'STATUS'; Width := 50; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Ativo'; FieldName := 'ATIVO'; Width := 50; end;
end;

procedure TfrmCondicaoPagamento.CarregarDados(const AFiltro: string);
var
  LSQL: string;
begin
  LSQL := 'SELECT ID, DESCRICAO, PARCELAS, DIAS_ENTRE_PARCELAS, STATUS, ATIVO ' +
    'FROM CONDICAO_PAGAMENTO';
  if AFiltro <> '' then
    LSQL := LSQL +
      ' WHERE UPPER(CAST(DESCRICAO AS VARCHAR(1000))) CONTAINING UPPER(:FILTRO)';
  LSQL := LSQL + ' ORDER BY DESCRICAO';

  if FQuery.Active then
    FQuery.Close;
  FQuery.SQL.Text := LSQL;
  if AFiltro <> '' then
    FQuery.ParamByName('FILTRO').AsString := AFiltro;
  FQuery.Open;
  DataSource1.DataSet := FQuery;
end;

procedure TfrmCondicaoPagamento.HabilitarCampos(AHabilitar: Boolean);
begin
  edtDescricao.Enabled := AHabilitar;
  edtParcelas.Enabled := AHabilitar;
  edtDias.Enabled := AHabilitar;
  cmbStatus.Enabled := AHabilitar;
end;

procedure TfrmCondicaoPagamento.LimparCampos;
begin
  edtDescricao.Clear;
  edtParcelas.Text := '1';
  edtDias.Text := '30';
  cmbStatus.ItemIndex := 0;
end;

procedure TfrmCondicaoPagamento.PreencherCampos;
begin
  if DataSource1.DataSet.Active and (not DataSource1.DataSet.IsEmpty) then
  begin
    edtDescricao.Text := DataSource1.DataSet.FieldByName('DESCRICAO').AsString;
    if not DataSource1.DataSet.FieldByName('PARCELAS').IsNull then
      edtParcelas.Text := DataSource1.DataSet.FieldByName('PARCELAS').AsString
    else
      edtParcelas.Text := '1';
    if not DataSource1.DataSet.FieldByName('DIAS_ENTRE_PARCELAS').IsNull then
      edtDias.Text := DataSource1.DataSet.FieldByName('DIAS_ENTRE_PARCELAS').AsString
    else
      edtDias.Text := '30';
    if Trim(DataSource1.DataSet.FieldByName('STATUS').AsString) = 'A' then
      cmbStatus.ItemIndex := 0
    else
      cmbStatus.ItemIndex := 1;
  end;
end;

procedure TfrmCondicaoPagamento.PreencherObjeto;
begin
  { lido direto no Salvar }
end;

function TfrmCondicaoPagamento.Validar: Boolean;
var
  LValor: Integer;
begin
  Result := False;
  if Trim(edtDescricao.Text) = '' then
  begin
    MessageDlg('O campo Descrição é obrigatório.', mtWarning, [mbOK], 0);
    edtDescricao.SetFocus;
    Exit;
  end;
  if not TryStrToInt(Trim(edtParcelas.Text), LValor) or (LValor < 1) then
  begin
    MessageDlg('O número de parcelas deve ser um inteiro maior ou igual a 1.',
      mtWarning, [mbOK], 0);
    edtParcelas.SetFocus;
    Exit;
  end;
  if not TryStrToInt(Trim(edtDias.Text), LValor) or (LValor < 0) then
  begin
    MessageDlg('Os dias entre parcelas devem ser um inteiro maior ou igual a 0.',
      mtWarning, [mbOK], 0);
    edtDias.SetFocus;
    Exit;
  end;
  Result := True;
end;

function TfrmCondicaoPagamento.Salvar: Boolean;
var
  LCondicao: TCondicaoPagamento;
  LStatus: string;
begin
  Result := False;
  LCondicao := TCondicaoPagamento.Create;
  try
    try
      if FEstado = efInserindo then
        LCondicao.Id := 0
      else
        LCondicao.Id := FIdSelecionado;
      LCondicao.Descricao := Trim(edtDescricao.Text);
      LCondicao.Parcelas := StrToIntDef(Trim(edtParcelas.Text), 1);
      LCondicao.DiasEntreParcelas := StrToIntDef(Trim(edtDias.Text), 0);
      if cmbStatus.ItemIndex = 0 then
        LStatus := 'A'
      else
        LStatus := 'I';
      LCondicao.Status := LStatus;
      LCondicao.Ativo := LStatus;

      if LCondicao.Id = 0 then
        LCondicao.Id := FService.Inserir(LCondicao)
      else
        FService.Atualizar(LCondicao);
      Result := True;
    except
      on E: Exception do
        MessageDlg('Erro ao salvar: ' + E.Message, mtError, [mbOK], 0);
    end;
  finally
    LCondicao.Free;
  end;
end;

function TfrmCondicaoPagamento.Excluir: Boolean;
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

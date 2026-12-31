unit uFrmFormaPagamento;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - F4 - Formulário: Forma de Pagamento
  CRUD de FORMA_PAGAMENTO (tabela global).
  TIPO usa 2 caracteres (DI/CC/CD/PI/BO/CH/TR), TEF S/N.
  Regras no TFormaPagamentoService; STATUS/ATIVO sincronizados.
  ============================================================ }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls,
  ExtCtrls, Buttons, DBGrids, DB, SQLDB, ComCtrls,
  uFrmCadastroBase, uConexao, uFormaPagamentoService, uFormaPagamento;

type
  { TfrmFormaPagamento }
  TfrmFormaPagamento = class(TfrmCadastroBase)
    lblDescricao: TLabel;
    edtDescricao: TEdit;
    lblStatus: TLabel;
    cmbStatus: TComboBox;
    lblTipo: TLabel;
    cmbTipo: TComboBox;
    lblTef: TLabel;
    cmbTef: TComboBox;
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
    FService: TFormaPagamentoService;
    procedure ConfigurarGrid;
    function TipoSelecionado: string;
    procedure SelecionarTipo(const ACodigo: string);
  end;

var
  frmFormaPagamento: TfrmFormaPagamento;

implementation

{$R *.lfm}

const
  TIPOS_CODIGO: array[0..6] of string =
    ('DI', 'CC', 'CD', 'PI', 'BO', 'CH', 'TR');
  TIPOS_DESCRICAO: array[0..6] of string =
    ('DI - Dinheiro', 'CC - Cartão de Crédito', 'CD - Cartão de Débito',
     'PI - PIX', 'BO - Boleto', 'CH - Cheque', 'TR - Transferência');

{ TfrmFormaPagamento }

procedure TfrmFormaPagamento.FormCreate(Sender: TObject);
var
  I: Integer;
begin
  try
    FConexao := TConexao.GetInstance;
    if not FConexao.Conectado then
      FConexao.Conectar;

    FQuery := TSQLQuery.Create(Self);
    FQuery.DataBase := FConexao.Connection;
    FQuery.Transaction := FConexao.Transaction;
    FService := TFormaPagamentoService.Create;

    lblTitulo.Caption := 'Cadastro de Formas de Pagamento';
    Caption := 'Formas de Pagamento';
    ConfigurarGrid;

    cmbStatus.Items.Clear;
    cmbStatus.Items.Add('Ativo');
    cmbStatus.Items.Add('Inativo');
    cmbStatus.ItemIndex := 0;

    cmbTipo.Items.Clear;
    for I := Low(TIPOS_CODIGO) to High(TIPOS_CODIGO) do
      cmbTipo.Items.Add(TIPOS_DESCRICAO[I]);
    cmbTipo.ItemIndex := 0;

    cmbTef.Items.Clear;
    cmbTef.Items.Add('Não');
    cmbTef.Items.Add('Sim');
    cmbTef.ItemIndex := 0;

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

procedure TfrmFormaPagamento.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FService);
  inherited;
end;

procedure TfrmFormaPagamento.ConfigurarGrid;
begin
  dbGrid.Columns.Clear;
  with dbGrid.Columns.Add do begin Title.Caption := 'ID'; FieldName := 'ID'; Width := 50; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Descrição'; FieldName := 'DESCRICAO'; Width := 300; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Tipo'; FieldName := 'TIPO'; Width := 60; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'TEF'; FieldName := 'TEF'; Width := 50; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Status'; FieldName := 'STATUS'; Width := 50; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Ativo'; FieldName := 'ATIVO'; Width := 50; end;
end;

function TfrmFormaPagamento.TipoSelecionado: string;
begin
  if (cmbTipo.ItemIndex >= Low(TIPOS_CODIGO)) and
     (cmbTipo.ItemIndex <= High(TIPOS_CODIGO)) then
    Result := TIPOS_CODIGO[cmbTipo.ItemIndex]
  else
    Result := 'DI';
end;

procedure TfrmFormaPagamento.SelecionarTipo(const ACodigo: string);
var
  I: Integer;
begin
  cmbTipo.ItemIndex := 0;
  for I := Low(TIPOS_CODIGO) to High(TIPOS_CODIGO) do
    if TIPOS_CODIGO[I] = UpperCase(Trim(ACodigo)) then
    begin
      cmbTipo.ItemIndex := I;
      Break;
    end;
end;

procedure TfrmFormaPagamento.CarregarDados(const AFiltro: string);
var
  LSQL: string;
begin
  LSQL := 'SELECT ID, DESCRICAO, TIPO, TEF, STATUS, ATIVO FROM FORMA_PAGAMENTO';
  if AFiltro <> '' then
    LSQL := LSQL +
      ' WHERE UPPER(CAST(DESCRICAO AS VARCHAR(1000))) CONTAINING UPPER(:FILTRO)' +
      ' OR UPPER(CAST(COALESCE(TIPO, '''') AS VARCHAR(1000))) CONTAINING UPPER(:FILTRO)';
  LSQL := LSQL + ' ORDER BY DESCRICAO';

  if FQuery.Active then
    FQuery.Close;
  FQuery.SQL.Text := LSQL;
  if AFiltro <> '' then
    FQuery.ParamByName('FILTRO').AsString := AFiltro;
  FQuery.Open;
  DataSource1.DataSet := FQuery;
end;

procedure TfrmFormaPagamento.HabilitarCampos(AHabilitar: Boolean);
begin
  edtDescricao.Enabled := AHabilitar;
  cmbTipo.Enabled := AHabilitar;
  cmbTef.Enabled := AHabilitar;
  cmbStatus.Enabled := AHabilitar;
end;

procedure TfrmFormaPagamento.LimparCampos;
begin
  edtDescricao.Clear;
  cmbTipo.ItemIndex := 0;
  cmbTef.ItemIndex := 0;
  cmbStatus.ItemIndex := 0;
end;

procedure TfrmFormaPagamento.PreencherCampos;
begin
  if DataSource1.DataSet.Active and (not DataSource1.DataSet.IsEmpty) then
  begin
    edtDescricao.Text := DataSource1.DataSet.FieldByName('DESCRICAO').AsString;
    SelecionarTipo(DataSource1.DataSet.FieldByName('TIPO').AsString);
    if Trim(DataSource1.DataSet.FieldByName('TEF').AsString) = 'S' then
      cmbTef.ItemIndex := 1
    else
      cmbTef.ItemIndex := 0;
    if Trim(DataSource1.DataSet.FieldByName('STATUS').AsString) = 'A' then
      cmbStatus.ItemIndex := 0
    else
      cmbStatus.ItemIndex := 1;
  end;
end;

procedure TfrmFormaPagamento.PreencherObjeto;
begin
  { lido direto no Salvar }
end;

function TfrmFormaPagamento.Validar: Boolean;
begin
  Result := False;
  if Trim(edtDescricao.Text) = '' then
  begin
    MessageDlg('O campo Descrição é obrigatório.', mtWarning, [mbOK], 0);
    edtDescricao.SetFocus;
    Exit;
  end;
  Result := True;
end;

function TfrmFormaPagamento.Salvar: Boolean;
var
  LForma: TFormaPagamento;
  LStatus: string;
begin
  Result := False;
  LForma := TFormaPagamento.Create;
  try
    try
      if FEstado = efInserindo then
        LForma.Id := 0
      else
        LForma.Id := FIdSelecionado;
      LForma.Descricao := Trim(edtDescricao.Text);
      LForma.Tipo := TipoSelecionado;
      if cmbTef.ItemIndex = 1 then
        LForma.Tef := 'S'
      else
        LForma.Tef := 'N';
      if cmbStatus.ItemIndex = 0 then
        LStatus := 'A'
      else
        LStatus := 'I';
      LForma.Status := LStatus;
      LForma.Ativo := LStatus;

      if LForma.Id = 0 then
        LForma.Id := FService.Inserir(LForma)
      else
        FService.Atualizar(LForma);
      Result := True;
    except
      on E: Exception do
        MessageDlg('Erro ao salvar: ' + E.Message, mtError, [mbOK], 0);
    end;
  finally
    LForma.Free;
  end;
end;

function TfrmFormaPagamento.Excluir: Boolean;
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

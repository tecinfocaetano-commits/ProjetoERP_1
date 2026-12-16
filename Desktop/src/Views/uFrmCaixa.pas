unit uFrmCaixa;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Financeiro > Caixa
  Descrição: consulta dos caixas abertos/fechados e dos
  movimentos de cada um (entradas e saídas). Também permite
  abrir caixa, lançar sangria/suprimento e fechar caixa,
  reutilizando as regras de TPDVService.

  A consulta fica em TCaixaService; este form carrega, mostra,
  navega e chama os serviços.
  ============================================================ }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls,
  ExtCtrls, Buttons, DBGrids, DB, SQLDB, ComCtrls, uConexao,
  uCaixaService, uPDVService, uPermissao, uPermissaoUI;

type
  { TfrmCaixa }
  TfrmCaixa = class(TForm)
    pnlTopo: TPanel;
    pnlAcoes: TPanel;
    lblTitulo: TLabel;
    lblPesquisa: TLabel;
    edtPesquisa: TEdit;
    btnPesquisar: TBitBtn;
    btnAtualizar: TBitBtn;
    btnFechar: TBitBtn;
    btnAbrirCaixa: TBitBtn;
    btnSangria: TBitBtn;
    btnSuprimento: TBitBtn;
    btnFecharCaixa: TBitBtn;
    lblCaixaUsuario: TLabel;
    dbGridCaixas: TDBGrid;
    pnlResumo: TPanel;
    lblEntradas: TLabel;
    lblSaidas: TLabel;
    lblSaldo: TLabel;
    dbGridMovimentos: TDBGrid;
    DataSource1: TDataSource;
    DataSource2: TDataSource;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure btnAtualizarClick(Sender: TObject);
    procedure btnPesquisarClick(Sender: TObject);
    procedure btnFecharClick(Sender: TObject);
    procedure btnAbrirCaixaClick(Sender: TObject);
    procedure btnSangriaClick(Sender: TObject);
    procedure btnSuprimentoClick(Sender: TObject);
    procedure btnFecharCaixaClick(Sender: TObject);
    procedure dbGridCaixasCellClick(Column: TColumn);
    procedure edtPesquisaKeyPress(Sender: TObject; var Key: char);
  private
    FConexao: TConexao;
    FService: TCaixaService;
    FPDVService: TPDVService;
    FQueryCaixas: TSQLQuery;
    FQueryMovimentos: TSQLQuery;
    FQueryResumo: TSQLQuery;
    procedure ConfigurarGrades;
    procedure CarregarCaixas;
    procedure CarregarMovimentosDoSelecionado;
    procedure AtualizarResumo(ACaixaId: Int64);
    procedure AtualizarCaixaUsuario;
    procedure RecarregarCaixas(AManterCaixaId: Int64 = 0);
    procedure LancarMovimentoCaixa(const ATipo: Char; const ACaption,
      ALabel, ADescricaoPadrao: string);
    function  CaixaSelecionado: Int64;
    function  CaixaSelecionadoAberto: Boolean;
    function  Dinheiro(AValor: Double): string;
  public
    destructor Destroy; override;
  end;

var
  frmCaixa: TfrmCaixa;

implementation

{$R *.lfm}

type
  { F11 desktop: dialogo modal de abertura/movimento de caixa, criado por
    codigo para nao virar tela nova no catalogo de permissoes. }
  TfrmMovimentoCaixa = class(TForm)
  private
    FEdtValor: TEdit;
    FEdtDescricao: TEdit;
    FMostrarDescricao: Boolean;
    FExigePositivo: Boolean;
    procedure Confirmar(Sender: TObject);
  public
    constructor CreateNew(AOwner: TComponent; const ACaption, ALabel,
      ADescricaoPadrao: string; AMostrarDescricao, AExigePositivo: Boolean);
      reintroduce;
    function Valor(out AValor: Double): Boolean;
    function Descricao: string;
  end;

constructor TfrmMovimentoCaixa.CreateNew(AOwner: TComponent;
  const ACaption, ALabel, ADescricaoPadrao: string; AMostrarDescricao,
  AExigePositivo: Boolean);
var
  LOk, LCancelar: TBitBtn;
  LTopBotoes: Integer;
begin
  inherited CreateNew(AOwner);
  Caption := ACaption;
  Position := poScreenCenter;
  BorderStyle := bsDialog;
  ClientWidth := 440;
  FMostrarDescricao := AMostrarDescricao;
  FExigePositivo := AExigePositivo;

  with TLabel.Create(Self) do
  begin
    Parent := Self;
    SetBounds(12, 26, 110, 20);
    Caption := ALabel;
  end;

  FEdtValor := TEdit.Create(Self);
  FEdtValor.Parent := Self;
  FEdtValor.SetBounds(130, 22, 120, 25);
  FEdtValor.Text := '0.00';

  if FMostrarDescricao then
  begin
    with TLabel.Create(Self) do
    begin
      Parent := Self;
      SetBounds(12, 64, 110, 20);
      Caption := 'Descrição:';
    end;
    FEdtDescricao := TEdit.Create(Self);
    FEdtDescricao.Parent := Self;
    FEdtDescricao.SetBounds(130, 60, 290, 25);
    FEdtDescricao.MaxLength := 255;
    FEdtDescricao.Text := ADescricaoPadrao;
    LTopBotoes := 116;
  end
  else
    LTopBotoes := 84;
  ClientHeight := LTopBotoes + 54;

  LOk := TBitBtn.Create(Self);
  LOk.Parent := Self;
  LOk.Kind := bkCustom;
  LOk.Caption := 'Confirmar';
  LOk.SetBounds(ClientWidth - 214, LTopBotoes, 96, 32);
  LOk.OnClick := @Confirmar;

  LCancelar := TBitBtn.Create(Self);
  LCancelar.Parent := Self;
  LCancelar.Kind := bkCancel;
  LCancelar.Caption := 'Cancelar';
  LCancelar.SetBounds(ClientWidth - 108, LTopBotoes, 96, 32);
  LCancelar.ModalResult := mrCancel;
  LCancelar.Cancel := True;
end;

procedure TfrmMovimentoCaixa.Confirmar(Sender: TObject);
var
  LValor: Double;
begin
  if not Valor(LValor) then
  begin
    MessageDlg('Informe um valor válido.', mtWarning, [mbOK], 0);
    FEdtValor.SetFocus;
    Exit;
  end;
  if FExigePositivo and (LValor <= 0) then
  begin
    MessageDlg('O valor deve ser maior que zero.', mtWarning, [mbOK], 0);
    FEdtValor.SetFocus;
    Exit;
  end;
  ModalResult := mrOk;
end;

function TfrmMovimentoCaixa.Valor(out AValor: Double): Boolean;
var
  LTexto: string;
  LFormato: TFormatSettings;
begin
  AValor := 0;
  LTexto := Trim(FEdtValor.Text);
  if LTexto = '' then
    Exit(False);

  { aceita 1234,56 (pt-BR) e 1234.56 (campo inicial), sem depender do
    separador decimal do Windows }
  if Pos(',', LTexto) > 0 then
  begin
    LTexto := StringReplace(LTexto, '.', '', [rfReplaceAll]);
    LTexto := StringReplace(LTexto, ',', '.', [rfReplaceAll]);
  end;
  LFormato := DefaultFormatSettings;
  LFormato.DecimalSeparator := '.';
  LFormato.ThousandSeparator := #0;
  Result := TryStrToFloat(LTexto, AValor, LFormato) and (AValor >= 0);
end;

function TfrmMovimentoCaixa.Descricao: string;
begin
  if FEdtDescricao <> nil then
    Result := Trim(FEdtDescricao.Text)
  else
    Result := '';
end;

{ TfrmCaixa }

destructor TfrmCaixa.Destroy;
begin
  FService.Free;
  FPDVService.Free;
  inherited Destroy;
end;

procedure TfrmCaixa.FormCreate(Sender: TObject);
begin
  try
    FConexao := TConexao.GetInstance;
    if not FConexao.Conectado then
      FConexao.Conectar;

    FService := TCaixaService.Create;
    FPDVService := TPDVService.Create;

    FQueryCaixas := TSQLQuery.Create(Self);
    FQueryCaixas.DataBase := FConexao.Connection;
    FQueryCaixas.Transaction := FConexao.Transaction;

    FQueryMovimentos := TSQLQuery.Create(Self);
    FQueryMovimentos.DataBase := FConexao.Connection;
    FQueryMovimentos.Transaction := FConexao.Transaction;

    FQueryResumo := TSQLQuery.Create(Self);
    FQueryResumo.DataBase := FConexao.Connection;
    FQueryResumo.Transaction := FConexao.Transaction;

    if DataSource1 = nil then
      DataSource1 := TDataSource.Create(Self);
    if DataSource2 = nil then
      DataSource2 := TDataSource.Create(Self);

    lblTitulo.Caption := 'Caixas da Empresa';
    Caption := 'Caixa';
    ConfigurarGrades;

    Position := poScreenCenter;
    BorderStyle := bsSizeable;

    RecarregarCaixas;
  except
    on E: Exception do
      MessageDlg('Erro ao inicializar formulário: ' + E.Message, mtError, [mbOK], 0);
  end;
end;

procedure TfrmCaixa.FormShow(Sender: TObject);
begin
  { Permissoes do grupo (T1): Financeiro/Caixa }
  AplicarPermissaoAcao(Self, PERM_INSERIR,
    ['btnAbrirCaixa', 'btnSangria', 'btnSuprimento']);
  AplicarPermissaoAcao(Self, PERM_EDITAR, ['btnFecharCaixa']);
end;

procedure TfrmCaixa.ConfigurarGrades;
begin
  dbGridCaixas.ReadOnly := True;
  dbGridCaixas.Columns.Clear;
  with dbGridCaixas.Columns.Add do begin Title.Caption := 'ID'; FieldName := 'ID'; Width := 45; end;
  with dbGridCaixas.Columns.Add do begin Title.Caption := 'Número'; FieldName := 'NUMERO'; Width := 80; end;
  with dbGridCaixas.Columns.Add do begin Title.Caption := 'Usuário'; FieldName := 'USUARIO'; Width := 140; end;
  with dbGridCaixas.Columns.Add do begin Title.Caption := 'Abertura'; FieldName := 'DATA_ABERTURA'; Width := 130; end;
  with dbGridCaixas.Columns.Add do begin Title.Caption := 'Valor abertura'; FieldName := 'VALOR_ABERTURA'; Width := 100; end;
  with dbGridCaixas.Columns.Add do begin Title.Caption := 'Status'; FieldName := 'STATUS'; Width := 55; end;
  with dbGridCaixas.Columns.Add do begin Title.Caption := 'Fechamento'; FieldName := 'DATA_FECHAMENTO'; Width := 130; end;
  with dbGridCaixas.Columns.Add do begin Title.Caption := 'Saldo'; FieldName := 'SALDO'; Width := 90; end;

  dbGridMovimentos.ReadOnly := True;
  dbGridMovimentos.Columns.Clear;
  with dbGridMovimentos.Columns.Add do begin Title.Caption := 'ID'; FieldName := 'ID'; Width := 45; end;
  with dbGridMovimentos.Columns.Add do begin Title.Caption := 'Tipo'; FieldName := 'TIPO'; Width := 90; end;
  with dbGridMovimentos.Columns.Add do begin Title.Caption := 'Valor'; FieldName := 'VALOR'; Width := 90; end;
  with dbGridMovimentos.Columns.Add do begin Title.Caption := 'Descrição'; FieldName := 'DESCRICAO'; Width := 260; end;
  with dbGridMovimentos.Columns.Add do begin Title.Caption := 'Data'; FieldName := 'DATA_MOVIMENTO'; Width := 130; end;
  with dbGridMovimentos.Columns.Add do begin Title.Caption := 'Usuário'; FieldName := 'USUARIO'; Width := 140; end;
end;

function TfrmCaixa.Dinheiro(AValor: Double): string;
begin
  Result := FormatFloat('0.00', AValor);
end;

function TfrmCaixa.CaixaSelecionado: Int64;
begin
  Result := 0;
  if (DataSource1.DataSet <> nil) and (not DataSource1.DataSet.IsEmpty) then
    Result := DataSource1.DataSet.FieldByName('ID').AsLargeInt;
end;

procedure TfrmCaixa.CarregarCaixas;
begin
  FService.CarregarCaixas(FQueryCaixas, Trim(edtPesquisa.Text));
  DataSource1.DataSet := FQueryCaixas;
end;

procedure TfrmCaixa.AtualizarResumo(ACaixaId: Int64);
begin
  lblEntradas.Caption := 'Entradas: ' + Dinheiro(0);
  lblSaidas.Caption := 'Saídas: ' + Dinheiro(0);
  lblSaldo.Caption := 'Saldo: ' + Dinheiro(0);
  if ACaixaId <= 0 then
    Exit;

  FService.CarregarResumo(FQueryResumo, ACaixaId);
  if not FQueryResumo.IsEmpty then
  begin
    lblEntradas.Caption := 'Entradas: ' + Dinheiro(FQueryResumo.FieldByName('ENTRADAS').AsFloat);
    lblSaidas.Caption := 'Saídas: ' + Dinheiro(FQueryResumo.FieldByName('SAIDAS').AsFloat);
    lblSaldo.Caption := 'Saldo: ' + Dinheiro(FQueryResumo.FieldByName('SALDO').AsFloat);
  end;
end;

procedure TfrmCaixa.CarregarMovimentosDoSelecionado;
var
  LCaixa: Int64;
begin
  LCaixa := CaixaSelecionado;
  if LCaixa <= 0 then
  begin
    if FQueryMovimentos.Active then
      FQueryMovimentos.Close;
    DataSource2.DataSet := FQueryMovimentos;
    AtualizarResumo(0);
    Exit;
  end;

  FService.CarregarMovimentos(FQueryMovimentos, LCaixa, Trim(edtPesquisa.Text));
  DataSource2.DataSet := FQueryMovimentos;
  AtualizarResumo(LCaixa);
end;

procedure TfrmCaixa.AtualizarCaixaUsuario;
var
  LCaixa: Int64;
begin
  if FPDVService = nil then
    Exit;
  LCaixa := FPDVService.CaixaAberto;
  if LCaixa > 0 then
    lblCaixaUsuario.Caption := 'Caixa aberto do usuário: ID ' +
      IntToStr(LCaixa)
  else
    lblCaixaUsuario.Caption := 'Caixa do usuário: fechado';
end;

procedure TfrmCaixa.RecarregarCaixas(AManterCaixaId: Int64);
begin
  CarregarCaixas;
  if (AManterCaixaId > 0) and FQueryCaixas.Active then
    FQueryCaixas.Locate('ID', AManterCaixaId, []);
  CarregarMovimentosDoSelecionado;
  AtualizarCaixaUsuario;
end;

function TfrmCaixa.CaixaSelecionadoAberto: Boolean;
begin
  Result := (DataSource1.DataSet <> nil) and
    (not DataSource1.DataSet.IsEmpty) and
    (Trim(DataSource1.DataSet.FieldByName('STATUS').AsString) = 'A');
end;

procedure TfrmCaixa.LancarMovimentoCaixa(const ATipo: Char;
  const ACaption, ALabel, ADescricaoPadrao: string);
var
  LDialogo: TfrmMovimentoCaixa;
  LCaixa: Int64;
  LValor: Double;
begin
  if not CaixaSelecionadoAberto then
  begin
    MessageDlg('Selecione um caixa aberto para lançar o movimento.',
      mtWarning, [mbOK], 0);
    Exit;
  end;

  LCaixa := CaixaSelecionado;
  LDialogo := TfrmMovimentoCaixa.CreateNew(Self, ACaption, ALabel,
    ADescricaoPadrao, True, True);
  try
    if LDialogo.ShowModal <> mrOk then
      Exit;
    if not LDialogo.Valor(LValor) then
      Exit;
    try
      FPDVService.RegistrarMovimento(LCaixa, ATipo, LValor,
        LDialogo.Descricao);
    except
      on E: Exception do
      begin
        MessageDlg('Erro ao registrar o movimento: ' + E.Message,
          mtError, [mbOK], 0);
        Exit;
      end;
    end;
  finally
    LDialogo.Free;
  end;

  MessageDlg('Movimento lançado: R$ ' + Dinheiro(LValor),
    mtInformation, [mbOK], 0);
  RecarregarCaixas(LCaixa);
end;

procedure TfrmCaixa.btnAbrirCaixaClick(Sender: TObject);
var
  LDialogo: TfrmMovimentoCaixa;
  LValor: Double;
  LCaixa: Int64;
begin
  if FPDVService.CaixaAberto > 0 then
  begin
    MessageDlg('Já existe um caixa aberto para este usuário.',
      mtWarning, [mbOK], 0);
    Exit;
  end;

  LDialogo := TfrmMovimentoCaixa.CreateNew(Self, 'Abertura de Caixa',
    'Valor inicial:', '', False, False);
  try
    if LDialogo.ShowModal <> mrOk then
      Exit;
    if not LDialogo.Valor(LValor) then
      Exit;
    try
      LCaixa := FPDVService.AbrirCaixa(LValor);
    except
      on E: Exception do
      begin
        MessageDlg('Erro ao abrir o caixa: ' + E.Message,
          mtError, [mbOK], 0);
        Exit;
      end;
    end;
  finally
    LDialogo.Free;
  end;

  MessageDlg('Caixa aberto com sucesso! Número: ' + IntToStr(LCaixa),
    mtInformation, [mbOK], 0);
  RecarregarCaixas(LCaixa);
end;

procedure TfrmCaixa.btnSangriaClick(Sender: TObject);
begin
  LancarMovimentoCaixa('S', 'Sangria de Caixa', 'Valor da sangria:',
    'Sangria');
end;

procedure TfrmCaixa.btnSuprimentoClick(Sender: TObject);
begin
  LancarMovimentoCaixa('E', 'Suprimento de Caixa', 'Valor do suprimento:',
    'Suprimento');
end;

procedure TfrmCaixa.btnFecharCaixaClick(Sender: TObject);
var
  LCaixa: Int64;
  LNumero: string;
  LSaldo: Double;
begin
  if not CaixaSelecionadoAberto then
  begin
    MessageDlg('Selecione um caixa aberto para fechar.',
      mtWarning, [mbOK], 0);
    Exit;
  end;

  LCaixa := CaixaSelecionado;
  LNumero := Trim(DataSource1.DataSet.FieldByName('NUMERO').AsString);
  if MessageDlg('Fechar o caixa ' + LNumero + '?', mtConfirmation,
    [mbYes, mbNo], 0) <> mrYes then
    Exit;

  try
    LSaldo := FPDVService.FecharCaixa(LCaixa);
    MessageDlg('Caixa fechado! Saldo: R$ ' + Dinheiro(LSaldo),
      mtInformation, [mbOK], 0);
    RecarregarCaixas(LCaixa);
  except
    on E: Exception do
      MessageDlg('Erro ao fechar o caixa: ' + E.Message,
        mtError, [mbOK], 0);
  end;
end;

procedure TfrmCaixa.dbGridCaixasCellClick(Column: TColumn);
begin
  try
    CarregarMovimentosDoSelecionado;
  except
    on E: Exception do
      MessageDlg('Erro ao carregar os movimentos: ' + E.Message, mtError, [mbOK], 0);
  end;
end;

procedure TfrmCaixa.btnAtualizarClick(Sender: TObject);
var
  LCaixa: Int64;
begin
  try
    LCaixa := CaixaSelecionado;
    RecarregarCaixas(LCaixa);
  except
    on E: Exception do
      MessageDlg('Erro ao atualizar: ' + E.Message, mtError, [mbOK], 0);
  end;
end;

procedure TfrmCaixa.btnFecharClick(Sender: TObject);
begin
  Close;
end;

procedure TfrmCaixa.btnPesquisarClick(Sender: TObject);
begin
  try
    RecarregarCaixas;
  except
    on E: Exception do
      MessageDlg('Erro ao pesquisar: ' + E.Message, mtError, [mbOK], 0);
  end;
end;

procedure TfrmCaixa.edtPesquisaKeyPress(Sender: TObject; var Key: char);
begin
  if Key = #13 then
  begin
    Key := #0;
    btnPesquisarClick(Sender);
  end;
end;

end.

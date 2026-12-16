unit uFrmInventario;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - FASE 3 - Inventário de Estoque
  Descrição: Posição atual de estoque de todos os produtos
  ============================================================ }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls,
  ExtCtrls, Buttons, DBGrids, DB, SQLDB, ComCtrls,
  uConexao, uInventarioService, uPermissao, uPermissaoUI;

type
  { TfrmInventario }
  TfrmInventario = class(TForm)
    pnlTopo: TPanel;
    lblTitulo: TLabel;
    pnlFiltro: TPanel;
    edtPesquisa: TEdit;
    btnPesquisar: TBitBtn;
    chkApenasComEstoque: TCheckBox;
    chkAbaixoMinimo: TCheckBox;
    btnContar: TBitBtn;
    btnFechar: TBitBtn;
    dbGrid: TDBGrid;
    DataSource1: TDataSource;
    pnlResumo: TPanel;
    lblTotalItens: TLabel;
    lblValorTotal: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure btnPesquisarClick(Sender: TObject);
    procedure btnContarClick(Sender: TObject);
    procedure btnFecharClick(Sender: TObject);
    procedure chkApenasComEstoqueChange(Sender: TObject);
    procedure chkAbaixoMinimoChange(Sender: TObject);
  private
    FConexao: TConexao;
    FQuery: TSQLQuery;
    FService: TInventarioService;
    procedure CarregarInventario;
  end;

var
  frmInventario: TfrmInventario;

implementation

{$R *.lfm}

type
  { F10 desktop: dialogo modal de contagem fisica do produto selecionado.
    Criado por codigo para nao virar tela nova no catalogo de permissoes. }
  TfrmContagemInventario = class(TForm)
  private
    FEdtQuantidade: TEdit;
    FEdtDocumento: TEdit;
    FEdtObservacao: TEdit;
    procedure Confirmar(Sender: TObject);
  public
    constructor CreateNew(AOwner: TComponent; const ADescricao: string;
      ASaldoAtual: Double); reintroduce;
    function QuantidadeContada(out AValor: Double): Boolean;
    function Documento: string;
    function Observacao: string;
  end;

constructor TfrmContagemInventario.CreateNew(AOwner: TComponent;
  const ADescricao: string; ASaldoAtual: Double);
var
  LOk: TBitBtn;
  LCancelar: TBitBtn;
begin
  inherited CreateNew(AOwner);
  Caption := 'Contagem de inventario';
  Position := poScreenCenter;
  BorderStyle := bsDialog;
  ClientWidth := 480;
  ClientHeight := 248;

  with TLabel.Create(Self) do
  begin
    Parent := Self;
    SetBounds(12, 10, 456, 32);
    AutoSize := False;
    WordWrap := True;
    Caption := 'Produto: ' + ADescricao;
  end;

  with TLabel.Create(Self) do
  begin
    Parent := Self;
    SetBounds(12, 50, 456, 20);
    Caption := 'Saldo atual: ' + FormatFloat('0.0000', ASaldoAtual);
  end;

  with TLabel.Create(Self) do
  begin
    Parent := Self;
    SetBounds(12, 86, 140, 20);
    Caption := 'Quantidade contada:';
  end;

  FEdtQuantidade := TEdit.Create(Self);
  FEdtQuantidade.Parent := Self;
  FEdtQuantidade.SetBounds(160, 82, 120, 25);
  FEdtQuantidade.Text := FormatFloat('0.0000', ASaldoAtual);

  with TLabel.Create(Self) do
  begin
    Parent := Self;
    SetBounds(12, 120, 140, 20);
    Caption := 'Documento (opcional):';
  end;

  FEdtDocumento := TEdit.Create(Self);
  FEdtDocumento.Parent := Self;
  FEdtDocumento.SetBounds(160, 116, 200, 25);
  FEdtDocumento.MaxLength := 50;

  with TLabel.Create(Self) do
  begin
    Parent := Self;
    SetBounds(12, 154, 140, 20);
    Caption := 'Observacao (opcional):';
  end;

  FEdtObservacao := TEdit.Create(Self);
  FEdtObservacao.Parent := Self;
  FEdtObservacao.SetBounds(160, 150, 304, 25);
  FEdtObservacao.MaxLength := 255;

  LOk := TBitBtn.Create(Self);
  LOk.Parent := Self;
  LOk.Kind := bkCustom;
  LOk.Caption := 'Confirmar';
  LOk.SetBounds(264, 202, 96, 32);
  LOk.OnClick := @Confirmar;

  LCancelar := TBitBtn.Create(Self);
  LCancelar.Parent := Self;
  LCancelar.Kind := bkCancel;
  LCancelar.Caption := 'Cancelar';
  LCancelar.SetBounds(368, 202, 96, 32);
  LCancelar.ModalResult := mrCancel;
  LCancelar.Cancel := True;
end;

procedure TfrmContagemInventario.Confirmar(Sender: TObject);
var
  LValor: Double;
begin
  if not QuantidadeContada(LValor) then
  begin
    MessageDlg('Informe uma quantidade contada valida (zero ou maior).',
      mtWarning, [mbOK], 0);
    FEdtQuantidade.SetFocus;
    Exit;
  end;
  ModalResult := mrOk;
end;

function TfrmContagemInventario.QuantidadeContada(out AValor: Double): Boolean;
var
  LTexto: string;
begin
  LTexto := StringReplace(Trim(FEdtQuantidade.Text), ',', '.',
    [rfReplaceAll]);
  Result := (LTexto <> '') and TryStrToFloat(LTexto, AValor) and (AValor >= 0);
end;

function TfrmContagemInventario.Documento: string;
begin
  Result := Trim(FEdtDocumento.Text);
end;

function TfrmContagemInventario.Observacao: string;
begin
  Result := Trim(FEdtObservacao.Text);
end;

procedure TfrmInventario.FormCreate(Sender: TObject);
begin
  try
    FConexao := TConexao.GetInstance;
    if not FConexao.Conectado then
      FConexao.Conectar;

    FService := TInventarioService.Create;

    { T1/F10: contagem e ajuste exigem permissao de insercao no inventario. }
    AplicarPermissaoAcao(Self, PERM_INSERIR, ['btnContar']);

    FQuery := TSQLQuery.Create(Self);
    FQuery.DataBase := FConexao.Connection;
    FQuery.Transaction := FConexao.Transaction;

    if DataSource1 = nil then
      DataSource1 := TDataSource.Create(Self);

    CarregarInventario;
  except
    on E: Exception do
      MessageDlg('Erro ao inicializar formulário: ' + E.Message, mtError, [mbOK], 0);
  end;
end;

procedure TfrmInventario.CarregarInventario;
var
  LTotal: Double;
begin
  FService.CarregarInventario(FQuery, edtPesquisa.Text,
    chkApenasComEstoque.Checked, chkAbaixoMinimo.Checked);
  DataSource1.DataSet := FQuery;

  // Resumo
  FQuery.Last;
  lblTotalItens.Caption := Format('Total Itens: %d', [FQuery.RecordCount]);
  FQuery.First;

  // Calcular valor total usando o Service
  LTotal := FService.ValorTotalEstoque;
  lblValorTotal.Caption := Format('Valor Total Estoque: R$ %s', [FormatFloat('#,##0.00', LTotal)]);
end;

procedure TfrmInventario.btnPesquisarClick(Sender: TObject);
begin
  CarregarInventario;
end;

procedure TfrmInventario.chkApenasComEstoqueChange(Sender: TObject);
begin
  CarregarInventario;
end;

procedure TfrmInventario.chkAbaixoMinimoChange(Sender: TObject);
begin
  CarregarInventario;
end;

procedure TfrmInventario.btnContarClick(Sender: TObject);
var
  LDialogo: TfrmContagemInventario;
  LProdutoId: Int64;
  LDescricao, LMensagem: string;
  LSaldo, LQuantidade: Double;
  LResultado: TResultadoContagemInventario;
begin
  if (DataSource1.DataSet = nil) or DataSource1.DataSet.IsEmpty then
  begin
    MessageDlg('Selecione um produto na lista para contar.',
      mtInformation, [mbOK], 0);
    Exit;
  end;

  LProdutoId := DataSource1.DataSet.FieldByName('ID').AsLargeInt;
  LDescricao := DataSource1.DataSet.FieldByName('DESCRICAO').AsString;
  LSaldo := DataSource1.DataSet.FieldByName('QTD_ATUAL').AsFloat;

  LDialogo := TfrmContagemInventario.CreateNew(Self, LDescricao, LSaldo);
  try
    if LDialogo.ShowModal <> mrOk then
      Exit;
    if not LDialogo.QuantidadeContada(LQuantidade) then
      Exit;
    try
      LResultado := FService.RegistrarContagem(LProdutoId, LQuantidade,
        LDialogo.Documento, LDialogo.Observacao);
    except
      on E: Exception do
      begin
        MessageDlg('Erro ao registrar contagem: ' + E.Message,
          mtError, [mbOK], 0);
        Exit;
      end;
    end;
  finally
    LDialogo.Free;
  end;

  if LResultado.Diferenca > 0 then
    LMensagem := Format('Contagem registrada. Ajuste de entrada: +%s',
      [FormatFloat('0.0000', LResultado.Diferenca)])
  else if LResultado.Diferenca < 0 then
    LMensagem := Format('Contagem registrada. Ajuste de saida: %s',
      [FormatFloat('0.0000', LResultado.Diferenca)])
  else
    LMensagem := 'Contagem registrada sem diferenca para o saldo atual.';
  MessageDlg(LMensagem + LineEnding +
    Format('Saldo anterior: %s | Contado: %s',
      [FormatFloat('0.0000', LResultado.SaldoAnterior),
       FormatFloat('0.0000', LResultado.QuantidadeContada)]),
    mtInformation, [mbOK], 0);

  try
    CarregarInventario;
  except
    on E: Exception do
      MessageDlg('Erro ao atualizar o inventario: ' + E.Message,
        mtError, [mbOK], 0);
  end;
end;

procedure TfrmInventario.btnFecharClick(Sender: TObject);
begin
  Close;
end;

end.

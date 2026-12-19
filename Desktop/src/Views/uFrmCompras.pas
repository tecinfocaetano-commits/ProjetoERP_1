unit uFrmCompras;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Fase 1 (redesenho) - Formulário: Compras
  Descrição: Pedido de compra de materiais (cabeçalho + itens).
             Ao confirmar, pode gerar Nota de Entrada.
  F6 desktop: listagem (Abrir...), edição de pedido em aberto
              e cancelamento do pedido.
  ============================================================ }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls,
  ExtCtrls, Buttons, DBGrids, DB, SQLDB, Grids, DateUtils,
  uConexao, uSessao, uNotaEntradaService, uPedidoCompraService,
  uPermissao, uPermissaoUI;

type
  { F6 desktop: seletor modal de pedidos de compra salvos (criado por código). }
  TfrmSelecaoPedidoCompra = class(TForm)
  private
    FLista: TListBox;
    FPedidos: TPedidosCompraResumo;
    procedure Confirmar(Sender: TObject);
    procedure DuploClique(Sender: TObject);
  public
    constructor CreateNew(AOwner: TComponent); reintroduce;
    procedure Preencher(const APedidos: TPedidosCompraResumo);
    function IdSelecionado: Int64;
  end;

  { TfrmCompras }
  TfrmCompras = class(TForm)
    pnlTopo: TPanel;
    lblTitulo: TLabel;
    pnlCabecalho: TPanel;
    lblNumero: TLabel;
    edtNumero: TEdit;
    lblFornecedor: TLabel;
    cmbFornecedor: TComboBox;
    lblDataEmissao: TLabel;
    edtDataEmissao: TEdit;
    lblDataEntrega: TLabel;
    edtDataEntrega: TEdit;
    lblStatus: TLabel;
    cmbStatus: TComboBox;
    pnlItens: TPanel;
    lblItens: TLabel;
    pnlAddItem: TPanel;
    lblMaterial: TLabel;
    edtMaterial: TEdit;
    btnBuscarMaterial: TBitBtn;
    lblMaterialDesc: TLabel;
    lblQtd: TLabel;
    edtQtd: TEdit;
    lblVlrUnit: TLabel;
    edtVlrUnit: TEdit;
    btnAddItem: TBitBtn;
    sgItens: TStringGrid;
    btnRemoverItem: TBitBtn;
    pnlTotais: TPanel;
    lblSubtotal: TLabel;
    edtSubtotal: TEdit;
    lblTotal: TLabel;
    edtTotal: TEdit;
    lblDesconto: TLabel;
    edtDesconto: TEdit;
    pnlBotoes: TPanel;
    btnAbrir: TBitBtn;
    btnSalvar: TBitBtn;
    btnConfirmar: TBitBtn;
    btnCancelarPedido: TBitBtn;
    btnCancelar: TBitBtn;
    btnFechar: TBitBtn;
    lblObs: TLabel;
    mmoObs: TMemo;
    procedure FormCreate(Sender: TObject);
    procedure btnBuscarMaterialClick(Sender: TObject);
    procedure btnAddItemClick(Sender: TObject);
    procedure btnRemoverItemClick(Sender: TObject);
    procedure edtDescontoExit(Sender: TObject);
    procedure btnSalvarClick(Sender: TObject);
    procedure btnConfirmarClick(Sender: TObject);
    procedure btnCancelarClick(Sender: TObject);
    procedure btnFecharClick(Sender: TObject);
    procedure btnAbrirClick(Sender: TObject);
    procedure btnCancelarPedidoClick(Sender: TObject);
  private
    FConexao: TConexao;
    FMaterialId: Int64;
    FPedidoId: Int64;
    FEditando: Boolean;
    FStatusCarregado: string;
    FPodeInserir: Boolean;
    FPodeEditar: Boolean;
    procedure CarregarFornecedores;
    procedure ConfigurarGridItens;
    procedure RecalcularTotais;
    procedure LimparFormulario;
    procedure AplicarPermissoes;
    procedure AtualizarEstadoEdicao;
    procedure CarregarPedidoNaTela(const APedido: TPedidoCompraCarregado);
    function ProximoNumero: Integer;
    function IndiceFornecedor(AId: Int64): Integer;
    function MontarItens: TItensCompraEntrada;
    function SalvarPedido: Boolean;
  public
    property PedidoId: Int64 read FPedidoId write FPedidoId;
  end;

var
  frmCompras: TfrmCompras;

implementation

{$R *.lfm}

{ TfrmSelecaoPedidoCompra }

constructor TfrmSelecaoPedidoCompra.CreateNew(AOwner: TComponent);
var
  LOk: TBitBtn;
  LCancelar: TBitBtn;
begin
  inherited CreateNew(AOwner);
  Caption := 'Abrir pedido de compra';
  Position := poScreenCenter;
  BorderStyle := bsDialog;
  ClientWidth := 760;
  ClientHeight := 400;

  FLista := TListBox.Create(Self);
  FLista.Parent := Self;
  FLista.SetBounds(8, 8, 744, 342);
  FLista.Anchors := [akLeft, akTop, akRight, akBottom];
  FLista.OnDblClick := @DuploClique;

  LOk := TBitBtn.Create(Self);
  LOk.Parent := Self;
  LOk.Kind := bkCustom;
  LOk.Caption := 'Abrir';
  LOk.SetBounds(568, 360, 88, 30);
  LOk.Anchors := [akRight, akBottom];
  LOk.OnClick := @Confirmar;

  LCancelar := TBitBtn.Create(Self);
  LCancelar.Parent := Self;
  LCancelar.Kind := bkCancel;
  LCancelar.Caption := 'Cancelar';
  LCancelar.SetBounds(664, 360, 88, 30);
  LCancelar.Anchors := [akRight, akBottom];
  LCancelar.ModalResult := mrCancel;
  LCancelar.Cancel := True;
end;

procedure TfrmSelecaoPedidoCompra.Preencher(
  const APedidos: TPedidosCompraResumo);
var
  I: Integer;
  LNumero, LData, LTexto: string;
begin
  FPedidos := APedidos;
  FLista.Items.BeginUpdate;
  try
    FLista.Items.Clear;
    for I := 0 to High(FPedidos) do
    begin
      LNumero := FPedidos[I].Numero;
      if LNumero = '' then
        LNumero := 'S/N';
      if FPedidos[I].DataEmissao > 0 then
        LData := FormatDateTime('dd/mm/yyyy', FPedidos[I].DataEmissao)
      else
        LData := '--/--/----';
      LTexto := Format('Nº %s  |  %s  |  %s  |  %s  |  R$ %s',
        [LNumero, LData, FPedidos[I].FornecedorNome,
         DescricaoStatusCompra(FPedidos[I].Status),
         FormatFloat('#,##0.00', FPedidos[I].Total)]);
      FLista.Items.Add(LTexto);
    end;
    if FLista.Items.Count > 0 then
      FLista.ItemIndex := 0;
  finally
    FLista.Items.EndUpdate;
  end;
end;

procedure TfrmSelecaoPedidoCompra.Confirmar(Sender: TObject);
begin
  if FLista.ItemIndex < 0 then
  begin
    MessageDlg('Selecione um pedido de compra.', mtWarning, [mbOK], 0);
    Exit;
  end;
  ModalResult := mrOk;
end;

procedure TfrmSelecaoPedidoCompra.DuploClique(Sender: TObject);
begin
  if FLista.ItemIndex >= 0 then
    ModalResult := mrOk;
end;

function TfrmSelecaoPedidoCompra.IdSelecionado: Int64;
begin
  if (FLista.ItemIndex >= 0) and
     (FLista.ItemIndex <= High(FPedidos)) then
    Result := FPedidos[FLista.ItemIndex].Id
  else
    Result := 0;
end;

{ TfrmCompras }

procedure TfrmCompras.FormCreate(Sender: TObject);
begin
  FConexao := TConexao.GetInstance;
  if not FConexao.Conectado then
    FConexao.Conectar;
  FMaterialId := 0;
  FPedidoId := 0;
  FEditando := False;
  FStatusCarregado := 'ABERTO';

  { Permissoes do grupo (T1): SUPRIMENTOS/COMPRAS }
  AplicarPermissoes;

  CarregarFornecedores;
  ConfigurarGridItens;

  edtDataEmissao.Text := FormatDateTime('dd/mm/yyyy', Now);
  edtDataEntrega.Text := FormatDateTime('dd/mm/yyyy', IncDay(Now, 7));
  edtNumero.Text := IntToStr(ProximoNumero);
  cmbStatus.ItemIndex := 0;
  edtSubtotal.Text := '0,00';
  edtDesconto.Text := '0,00';
  edtTotal.Text := '0,00';
  AtualizarEstadoEdicao;
end;

procedure TfrmCompras.AplicarPermissoes;
begin
  { btnAbrir (listagem) exige VISUALIZAR; btnSalvar/btnAddItem sao
    reaplicados em AtualizarEstadoEdicao conforme o modo (novo usa
    INSERIR; editando usa EDITAR). }
  AplicarPermissaoAcao(Self, PERM_VISUALIZAR, ['btnAbrir']);
  FPodeInserir := AplicarPermissaoAcao(Self, PERM_INSERIR,
    ['btnSalvar', 'btnAddItem']);
  FPodeEditar := AplicarPermissaoAcao(Self, PERM_EDITAR,
    ['btnConfirmar', 'btnRemoverItem', 'btnCancelarPedido']);
end;

procedure TfrmCompras.AtualizarEstadoEdicao;
var
  LPodeAlterar: Boolean;
begin
  LPodeAlterar := (not FEditando) or (FStatusCarregado = 'ABERTO');

  cmbFornecedor.Enabled := LPodeAlterar;
  edtDataEmissao.Enabled := LPodeAlterar;
  edtDataEntrega.Enabled := LPodeAlterar;
  edtDesconto.Enabled := LPodeAlterar;
  mmoObs.Enabled := LPodeAlterar;
  edtMaterial.Enabled := LPodeAlterar;
  btnBuscarMaterial.Enabled := LPodeAlterar;
  edtQtd.Enabled := LPodeAlterar;
  edtVlrUnit.Enabled := LPodeAlterar;
  cmbStatus.Enabled := (not FEditando);

  if FEditando then
    lblTitulo.Caption := 'Pedido de Compra - Edição'
  else
    lblTitulo.Caption := 'Pedido de Compra de Materiais';

  if FEditando then
  begin
    btnSalvar.Enabled := LPodeAlterar and FPodeEditar;
    btnAddItem.Enabled := LPodeAlterar and FPodeEditar;
  end
  else
  begin
    btnSalvar.Enabled := FPodeInserir;
    btnAddItem.Enabled := FPodeInserir;
  end;
  btnRemoverItem.Enabled := LPodeAlterar and FPodeEditar;
  btnConfirmar.Enabled := LPodeAlterar and FPodeEditar;
  btnCancelarPedido.Enabled := FEditando and
    (FStatusCarregado = 'ABERTO') and FPodeEditar;
end;

procedure TfrmCompras.CarregarFornecedores;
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
      'WHERE TIPO = ''F'' AND EMPRESA_ID = :EMP AND ATIVO = ''A'' ORDER BY NOME';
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

procedure TfrmCompras.ConfigurarGridItens;
begin
  sgItens.ColCount := 6;
  sgItens.RowCount := 1;
  sgItens.FixedRows := 1;
  sgItens.Cells[0, 0] := 'Mat.ID';
  sgItens.Cells[1, 0] := 'Descrição';
  sgItens.Cells[2, 0] := 'Qtd';
  sgItens.Cells[3, 0] := 'Vlr Unit.';
  sgItens.Cells[4, 0] := 'Total';
  sgItens.Cells[5, 0] := 'Desconto';
  sgItens.ColWidths[0] := 60;
  sgItens.ColWidths[1] := 300;
  sgItens.ColWidths[2] := 80;
  sgItens.ColWidths[3] := 90;
  sgItens.ColWidths[4] := 90;
  sgItens.ColWidths[5] := 80;
  sgItens.Options := sgItens.Options + [goRowSelect];
end;

function TfrmCompras.ProximoNumero: Integer;
var
  LPedido: TPedidoCompraService;
begin
  LPedido := TPedidoCompraService.Create;
  try
    Result := LPedido.ProximoNumero;
  finally
    LPedido.Free;
  end;
end;

function TfrmCompras.IndiceFornecedor(AId: Int64): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to cmbFornecedor.Items.Count - 1 do
    if Int64(PtrInt(cmbFornecedor.Items.Objects[I])) = AId then
    begin
      Result := I;
      Break;
    end;
end;

procedure TfrmCompras.btnBuscarMaterialClick(Sender: TObject);
var
  LQuery: TSQLQuery;
  LId: Int64;
begin
  LId := StrToInt64Def(Trim(edtMaterial.Text), 0);
  if LId <= 0 then
  begin
    MessageDlg('Informe o ID do material (ou consulte o cadastro).', mtWarning, [mbOK], 0);
    edtMaterial.SetFocus;
    Exit;
  end;

  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := FConexao.Connection;
    LQuery.Transaction := FConexao.Transaction;
    LQuery.SQL.Text := 'SELECT ID, DESCRICAO, PRECO_CUSTO FROM MATERIAL WHERE ID = :ID AND EMPRESA_ID = :EMP';
    LQuery.ParamByName('ID').AsLargeInt := LId;
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.Open;
    if LQuery.IsEmpty then
    begin
      MessageDlg('Material não encontrado.', mtWarning, [mbOK], 0);
      Exit;
    end;
    lblMaterialDesc.Caption := LQuery.FieldByName('DESCRICAO').AsString;
    FMaterialId := LId;
    edtQtd.Text := '1,0000';
    edtVlrUnit.Text := FormatFloat('#,##0.0000',
      LQuery.FieldByName('PRECO_CUSTO').AsFloat);
    edtQtd.SetFocus;
  finally
    LQuery.Free;
  end;
end;

procedure TfrmCompras.btnAddItemClick(Sender: TObject);
var
  LRow: Integer;
  LQtd, LVlr, LTotal: Double;
begin
  if FMaterialId <= 0 then
  begin
    MessageDlg('Busque um material antes de adicionar.', mtWarning, [mbOK], 0);
    Exit;
  end;

  LQtd := StrToFloatDef(edtQtd.Text, 0);
  if LQtd <= 0 then
  begin
    MessageDlg('Quantidade deve ser maior que zero.', mtWarning, [mbOK], 0);
    edtQtd.SetFocus;
    Exit;
  end;

  LVlr := StrToFloatDef(edtVlrUnit.Text, 0);
  LTotal := TotalItemCompra(LQtd, LVlr, 0);

  LRow := sgItens.RowCount;
  sgItens.RowCount := LRow + 1;
  sgItens.Cells[0, LRow] := IntToStr(FMaterialId);
  sgItens.Cells[1, LRow] := lblMaterialDesc.Caption;
  sgItens.Cells[2, LRow] := FormatFloat('#,##0.0000', LQtd);
  sgItens.Cells[3, LRow] := FormatFloat('#,##0.0000', LVlr);
  sgItens.Cells[4, LRow] := FormatFloat('#,##0.00', LTotal);
  sgItens.Cells[5, LRow] := '0,00';

  RecalcularTotais;
  edtMaterial.Clear;
  lblMaterialDesc.Caption := '';
  FMaterialId := 0;
  edtQtd.Text := '1,0000';
  edtVlrUnit.Text := '0,0000';
end;

procedure TfrmCompras.btnRemoverItemClick(Sender: TObject);
var
  I: Integer;
begin
  if sgItens.Row < 1 then Exit;
  if sgItens.RowCount <= 1 then Exit;

  for I := sgItens.Row to sgItens.RowCount - 2 do
    sgItens.Rows[I].Assign(sgItens.Rows[I + 1]);
  sgItens.RowCount := sgItens.RowCount - 1;
  RecalcularTotais;
end;

procedure TfrmCompras.edtDescontoExit(Sender: TObject);
begin
  RecalcularTotais;
end;

procedure TfrmCompras.RecalcularTotais;
var
  I: Integer;
  LSub, LDesc: Double;
begin
  LSub := 0;
  for I := 1 to sgItens.RowCount - 1 do
    LSub := LSub + StrToFloatDef(sgItens.Cells[4, I], 0);
  LDesc := StrToFloatDef(edtDesconto.Text, 0);

  edtSubtotal.Text := FormatFloat('#,##0.00', LSub);
  edtTotal.Text := FormatFloat('#,##0.00',
    TotalDoPedidoCompra(LSub, LDesc));
end;

function TfrmCompras.MontarItens: TItensCompraEntrada;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, sgItens.RowCount - 1);
  for I := 1 to sgItens.RowCount - 1 do
  begin
    Result[I - 1].MaterialId := StrToInt64Def(sgItens.Cells[0, I], 0);
    Result[I - 1].Quantidade := StrToFloatDef(sgItens.Cells[2, I], 0);
    Result[I - 1].ValorUnitario := StrToFloatDef(sgItens.Cells[3, I], 0);
    Result[I - 1].Desconto := StrToFloatDef(sgItens.Cells[5, I], 0);
  end;
end;

function TfrmCompras.SalvarPedido: Boolean;
var
  LFornId: Int64;
  LStatus: string;
  LItens: TItensCompraEntrada;
  LService: TPedidoCompraService;
  LDesconto: Double;
  LDataEmissao, LDataEntrega: TDateTime;
begin
  Result := False;

  if cmbFornecedor.ItemIndex < 0 then
  begin
    MessageDlg('Selecione um fornecedor.', mtWarning, [mbOK], 0);
    Exit;
  end;
  LFornId := Int64(PtrInt(cmbFornecedor.Items.Objects[cmbFornecedor.ItemIndex]));
  if LFornId <= 0 then
  begin
    MessageDlg('Selecione um fornecedor.', mtWarning, [mbOK], 0);
    Exit;
  end;

  if sgItens.RowCount <= 1 then
  begin
    MessageDlg('Adicione pelo menos um material.', mtWarning, [mbOK], 0);
    Exit;
  end;

  case cmbStatus.ItemIndex of
    1: LStatus := 'CONFIRMADO';
    2: LStatus := 'CANCELADO';
  else
    LStatus := 'ABERTO';
  end;
  LDesconto := StrToFloatDef(Trim(edtDesconto.Text), 0);
  LDataEmissao := StrToDateDef(Trim(edtDataEmissao.Text), 0);
  LDataEntrega := StrToDateDef(Trim(edtDataEntrega.Text), 0);

  { monta os itens do grid para o Service: a regra de total, validação
    e gravação fica toda no TPedidoCompraService }
  LItens := MontarItens;

  LService := TPedidoCompraService.Create;
  try
    try
      if FEditando and (FPedidoId > 0) then
        LService.AtualizarPedido(FPedidoId, LFornId, LItens, LDesconto,
          mmoObs.Text, LDataEmissao, LDataEntrega)
      else
        FPedidoId := LService.SalvarPedido(LFornId, edtNumero.Text, LItens,
          LDesconto, mmoObs.Text, LStatus, LDataEmissao, LDataEntrega);
      Result := True;
    except
      on E: Exception do
        MessageDlg('Erro ao salvar pedido de compra: ' + E.Message, mtError,
          [mbOK], 0);
    end;
  finally
    LService.Free;
  end;
end;

procedure TfrmCompras.btnSalvarClick(Sender: TObject);
var
  LService: TPedidoCompraService;
  LCarregado: TPedidoCompraCarregado;
  LId: Int64;
begin
  if not SalvarPedido then
    Exit;
  if FEditando then
  begin
    LId := FPedidoId;
    MessageDlg('Pedido de compra atualizado com sucesso! Nº ' + edtNumero.Text,
      mtInformation, [mbOK], 0);
    LService := TPedidoCompraService.Create;
    try
      try
        LCarregado := LService.CarregarPedido(LId);
        CarregarPedidoNaTela(LCarregado);
      except
        on E: Exception do
          MessageDlg('Erro ao recarregar pedido de compra: ' + E.Message,
            mtError, [mbOK], 0);
      end;
    finally
      LService.Free;
    end;
  end
  else
  begin
    MessageDlg('Pedido de compra salvo com sucesso! Nº ' + edtNumero.Text,
      mtInformation, [mbOK], 0);
    LimparFormulario;
  end;
end;

procedure TfrmCompras.btnConfirmarClick(Sender: TObject);
var
  LService: TNotaEntradaService;
  LNotaId: Int64;
begin
  if FEditando and (FStatusCarregado <> 'ABERTO') then
  begin
    MessageDlg('Somente pedidos de compra em aberto podem ser confirmados.',
      mtWarning, [mbOK], 0);
    Exit;
  end;
  if not SalvarPedido then Exit;
  if FPedidoId <= 0 then
  begin
    MessageDlg('Não foi possível identificar o pedido salvo para gerar a nota.',
      mtError, [mbOK], 0);
    Exit;
  end;

  LService := TNotaEntradaService.Create;
  try
    try
      LNotaId := LService.CriarDoPedidoCompra(FPedidoId);
      MessageDlg('Pedido de compra confirmado. Nota de entrada nº ' +
        IntToStr(LNotaId) + ' gerada em aberto — processe-a na tela ' +
        '"Nota de Entrada" para dar entrada no estoque e gerar as contas a pagar.',
        mtInformation, [mbOK], 0);
    except
      on E: Exception do
        MessageDlg('O pedido foi salvo, mas a nota de entrada não foi gerada: ' +
          E.Message + sLineBreak + sLineBreak +
          'Ajuste o pedido e confirme novamente.', mtWarning, [mbOK], 0);
    end;
  finally
    LService.Free;
  end;

  LimparFormulario;
end;

procedure TfrmCompras.btnAbrirClick(Sender: TObject);
var
  LService: TPedidoCompraService;
  LLista: TPedidosCompraResumo;
  LCarregado: TPedidoCompraCarregado;
  LDialogo: TfrmSelecaoPedidoCompra;
  LId: Int64;
begin
  LService := TPedidoCompraService.Create;
  try
    try
      LLista := LService.ListarPedidos;
    except
      on E: Exception do
      begin
        MessageDlg('Erro ao listar pedidos de compra: ' + E.Message,
          mtError, [mbOK], 0);
        Exit;
      end;
    end;

    if Length(LLista) = 0 then
    begin
      MessageDlg('Nenhum pedido de compra cadastrado para esta empresa.',
        mtInformation, [mbOK], 0);
      Exit;
    end;

    LDialogo := TfrmSelecaoPedidoCompra.CreateNew(Self);
    try
      LDialogo.Preencher(LLista);
      if LDialogo.ShowModal <> mrOk then
        Exit;
      LId := LDialogo.IdSelecionado;
    finally
      LDialogo.Free;
    end;

    try
      LCarregado := LService.CarregarPedido(LId);
      CarregarPedidoNaTela(LCarregado);
    except
      on E: Exception do
        MessageDlg('Erro ao abrir pedido de compra: ' + E.Message,
          mtError, [mbOK], 0);
    end;
  finally
    LService.Free;
  end;
end;

procedure TfrmCompras.CarregarPedidoNaTela(
  const APedido: TPedidoCompraCarregado);
var
  I, LRow, LIdx: Integer;
begin
  FEditando := True;
  FPedidoId := APedido.Id;
  FStatusCarregado := UpperCase(Trim(APedido.Status));
  if FStatusCarregado = '' then
    FStatusCarregado := 'ABERTO';
  FMaterialId := 0;
  lblMaterialDesc.Caption := '';
  edtMaterial.Clear;
  edtQtd.Text := '1,0000';
  edtVlrUnit.Text := '0,0000';

  edtNumero.Text := APedido.Numero;
  if APedido.DataEmissao > 0 then
    edtDataEmissao.Text := FormatDateTime('dd/mm/yyyy', APedido.DataEmissao)
  else
    edtDataEmissao.Clear;
  if APedido.DataEntrega > 0 then
    edtDataEntrega.Text := FormatDateTime('dd/mm/yyyy', APedido.DataEntrega)
  else
    edtDataEntrega.Clear;

  LIdx := IndiceFornecedor(APedido.FornecedorId);
  if (LIdx < 0) and (APedido.FornecedorId > 0) then
  begin
    { fornecedor pode ter sido inativado depois do pedido: mantém visível
      para o usuário ver o vínculo original (o Service revalida ao salvar) }
    cmbFornecedor.Items.AddObject(APedido.FornecedorNome + ' (inativo)',
      TObject(PtrInt(APedido.FornecedorId)));
    LIdx := cmbFornecedor.Items.Count - 1;
  end;
  if LIdx >= 0 then
    cmbFornecedor.ItemIndex := LIdx
  else
    cmbFornecedor.ItemIndex := 0;

  if FStatusCarregado = 'CONFIRMADO' then
    cmbStatus.ItemIndex := 1
  else if FStatusCarregado = 'CANCELADO' then
    cmbStatus.ItemIndex := 2
  else
    cmbStatus.ItemIndex := 0;

  edtDesconto.Text := FormatFloat('#,##0.00', APedido.Desconto);
  mmoObs.Text := APedido.Observacoes;

  sgItens.RowCount := 1;
  for I := 0 to High(APedido.Itens) do
  begin
    LRow := sgItens.RowCount;
    sgItens.RowCount := LRow + 1;
    sgItens.Cells[0, LRow] := IntToStr(APedido.Itens[I].MaterialId);
    sgItens.Cells[1, LRow] := APedido.Itens[I].Descricao;
    sgItens.Cells[2, LRow] := FormatFloat('#,##0.0000',
      APedido.Itens[I].Quantidade);
    sgItens.Cells[3, LRow] := FormatFloat('#,##0.0000',
      APedido.Itens[I].ValorUnitario);
    sgItens.Cells[4, LRow] := FormatFloat('#,##0.00',
      APedido.Itens[I].Total);
    sgItens.Cells[5, LRow] := FormatFloat('#,##0.00',
      APedido.Itens[I].Desconto);
  end;
  RecalcularTotais;
  AtualizarEstadoEdicao;
end;

procedure TfrmCompras.btnCancelarPedidoClick(Sender: TObject);
var
  LService: TPedidoCompraService;
  LCarregado: TPedidoCompraCarregado;
begin
  if (not FEditando) or (FPedidoId <= 0) then
  begin
    MessageDlg('Abra um pedido de compra salvo para cancelar.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  if MessageDlg('Cancelar o pedido de compra Nº ' + edtNumero.Text + '?',
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    Exit;

  LService := TPedidoCompraService.Create;
  try
    try
      LService.CancelarPedido(FPedidoId);
      MessageDlg('Pedido de compra cancelado.', mtInformation, [mbOK], 0);
      LCarregado := LService.CarregarPedido(FPedidoId);
      CarregarPedidoNaTela(LCarregado);
    except
      on E: Exception do
        MessageDlg('Erro ao cancelar pedido de compra: ' + E.Message,
          mtError, [mbOK], 0);
    end;
  finally
    LService.Free;
  end;
end;

procedure TfrmCompras.LimparFormulario;
begin
  FEditando := False;
  FPedidoId := 0;
  FStatusCarregado := 'ABERTO';
  edtNumero.Text := IntToStr(ProximoNumero);
  edtDataEmissao.Text := FormatDateTime('dd/mm/yyyy', Now);
  edtDataEntrega.Text := FormatDateTime('dd/mm/yyyy', IncDay(Now, 7));
  cmbFornecedor.ItemIndex := 0;
  cmbStatus.ItemIndex := 0;
  sgItens.RowCount := 1;
  edtSubtotal.Text := '0,00';
  edtDesconto.Text := '0,00';
  edtTotal.Text := '0,00';
  mmoObs.Clear;
  edtMaterial.Clear;
  lblMaterialDesc.Caption := '';
  edtQtd.Text := '1,0000';
  edtVlrUnit.Text := '0,0000';
  FMaterialId := 0;
  AtualizarEstadoEdicao;
end;

procedure TfrmCompras.btnCancelarClick(Sender: TObject);
begin
  LimparFormulario;
end;

procedure TfrmCompras.btnFecharClick(Sender: TObject);
begin
  Close;
end;

end.

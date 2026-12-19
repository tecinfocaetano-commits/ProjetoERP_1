unit uFrmListaPedidos;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - FASE 4 - Lista de Pedidos de Venda
  Descrição: Consulta e gerenciamento de pedidos
  ============================================================ }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls,
  ExtCtrls, Buttons, DBGrids, DB, SQLDB, DateUtils,
  LR_Class, LR_DBSet,
  uConexao, uSessao, uFrmPedidoVenda, uPedidoStatus, uPermissao,
  uPermissaoUI, uPedidoVendaService, uFrmMapaProducao, uFrmPedidoDetalhe;

type
  { TfrmListaPedidos }
  TfrmListaPedidos = class(TForm)
    pnlTopo: TPanel;
    lblTitulo: TLabel;
    pnlFiltro: TPanel;
    lblDataInicio: TLabel;
    edtDataInicio: TEdit;
    lblDataFim: TLabel;
    edtDataFim: TEdit;
    lblStatusFiltro: TLabel;
    cmbStatusFiltro: TComboBox;
    btnFiltrar: TBitBtn;
    pnlBotoes: TPanel;
    btnNovoPedido: TBitBtn;
    btnVisualizar: TBitBtn;
    btnEditar: TBitBtn;
    btnAlterarStatus: TBitBtn;
    btnCancelarPedido: TBitBtn;
    btnExcluir: TBitBtn;
    btnMapaProducao: TBitBtn;
    btnImprimir: TBitBtn;
    btnFechar: TBitBtn;
    dbGrid: TDBGrid;
    DataSource1: TDataSource;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure btnNovoPedidoClick(Sender: TObject);
    procedure btnVisualizarClick(Sender: TObject);
    procedure btnEditarClick(Sender: TObject);
    procedure btnAlterarStatusClick(Sender: TObject);
    procedure btnCancelarPedidoClick(Sender: TObject);
    procedure btnExcluirClick(Sender: TObject);
    procedure btnMapaProducaoClick(Sender: TObject);
    procedure btnImprimirClick(Sender: TObject);
    procedure btnFiltrarClick(Sender: TObject);
    procedure btnFecharClick(Sender: TObject);
  private
    FConexao: TConexao;
    FQuery: TSQLQuery;
    FRelPedidos: TSQLQuery;      { query do relatório (mesmo filtro da grade) }
    FFrDBPedidos: TfrDBDataSet;  { DatasetStr 'frDBPedidos' do pedidos_venda.lrf }
    FFrReport: TfrReport;
    function  SqlPedidos(AComDataStr: Boolean): string;
    procedure VincularParamsPedidos(AQuery: TSQLQuery);
    procedure PrepararRelatorio;
    procedure CarregarPedidos;
    procedure ConfigurarGrid;
    function  IdSelecionado: Int64;
    function  NumeroSelecionado: string;
    function  StatusSelecionado: string;
    function  TemTransicaoPermitida(const AStatusAtual: string): Boolean;
  end;

var
  frmListaPedidos: TfrmListaPedidos;

implementation

{$R *.lfm}

type
  { F5 desktop: diálogo modal de alteração de status (criado por código
    para não virar tela nova no catálogo de permissões). }
  TfrmStatusPedido = class(TForm)
  private
    FCombo: TComboBox;
    FCodigos: TStringList;
    FLblAtual: TLabel;
    procedure Confirmar(Sender: TObject);
  public
    constructor CreateNew(AOwner: TComponent); reintroduce;
    destructor Destroy; override;
    procedure Carregar(const AStatusAtual: string);
    function StatusSelecionado: string;
  end;

constructor TfrmStatusPedido.CreateNew(AOwner: TComponent);
var
  LOk, LCancelar: TBitBtn;
  LLblNovo: TLabel;
begin
  inherited CreateNew(AOwner);
  Caption := 'Alterar status do pedido';
  Position := poScreenCenter;
  BorderStyle := bsDialog;
  ClientWidth := 380;
  ClientHeight := 140;

  FLblAtual := TLabel.Create(Self);
  FLblAtual.Parent := Self;
  FLblAtual.SetBounds(12, 12, 356, 20);
  FLblAtual.Caption := 'Status atual:';

  LLblNovo := TLabel.Create(Self);
  LLblNovo.Parent := Self;
  LLblNovo.SetBounds(12, 44, 120, 20);
  LLblNovo.Caption := 'Novo status:';

  FCombo := TComboBox.Create(Self);
  FCombo.Parent := Self;
  FCombo.SetBounds(12, 66, 356, 25);
  FCombo.Style := csDropDownList;

  LOk := TBitBtn.Create(Self);
  LOk.Parent := Self;
  LOk.Kind := bkCustom;
  LOk.Caption := 'Confirmar';
  LOk.SetBounds(184, 102, 90, 30);
  LOk.OnClick := @Confirmar;

  LCancelar := TBitBtn.Create(Self);
  LCancelar.Parent := Self;
  LCancelar.Kind := bkCancel;
  LCancelar.Caption := 'Cancelar';
  LCancelar.SetBounds(282, 102, 86, 30);
  LCancelar.ModalResult := mrCancel;
  LCancelar.Cancel := True;

  FCodigos := TStringList.Create;
end;

destructor TfrmStatusPedido.Destroy;
begin
  FCodigos.Free;
  inherited Destroy;
end;

procedure TfrmStatusPedido.Carregar(const AStatusAtual: string);
var
  LStatus: TPedidoStatus;
  LCodigo: string;
begin
  FCodigos.Clear;
  FCombo.Items.Clear;
  FLblAtual.Caption := 'Status atual: ' + DescricaoDoStatus(AStatusAtual) +
    ' (' + UpperCase(Trim(AStatusAtual)) + ')';
  for LStatus := Low(TPedidoStatus) to High(TPedidoStatus) do
  begin
    LCodigo := CodigoDoStatus(LStatus);
    if (LCodigo <> UpperCase(Trim(AStatusAtual))) and
       TransicaoPermitida(AStatusAtual, LCodigo) then
    begin
      FCodigos.Add(LCodigo);
      FCombo.Items.Add(DescricaoDoStatus(LCodigo));
    end;
  end;
  if FCombo.Items.Count > 0 then
    FCombo.ItemIndex := 0;
end;

function TfrmStatusPedido.StatusSelecionado: string;
begin
  if (FCombo.ItemIndex >= 0) and (FCombo.ItemIndex < FCodigos.Count) then
    Result := FCodigos[FCombo.ItemIndex]
  else
    Result := '';
end;

procedure TfrmStatusPedido.Confirmar(Sender: TObject);
begin
  if StatusSelecionado = '' then
  begin
    MessageDlg('Selecione o novo status.', mtWarning, [mbOK], 0);
    Exit;
  end;
  ModalResult := mrOk;
end;

procedure TfrmListaPedidos.FormCreate(Sender: TObject);
begin
  try
    FConexao := TConexao.GetInstance;
    if FConexao = nil then
      raise Exception.Create('FConexao não foi inicializado');

    // Iniciar conexão com o banco
    if not FConexao.Conectado then
      FConexao.Conectar;

    FQuery := TSQLQuery.Create(Self);
    if FQuery = nil then
      raise Exception.Create('FQuery não foi criado');

    FQuery.DataBase := FConexao.Connection;
    FQuery.Transaction := FConexao.Transaction;

    { Relatório LazReport: a query do relatório repete o filtro da
      grade e adiciona DATA_EMISSAO_STR (dd/mm/yyyy) para o .lrf }
    FRelPedidos := TSQLQuery.Create(Self);
    FRelPedidos.Name := 'qryPedidosRel';
    FRelPedidos.DataBase := FConexao.Connection;
    FRelPedidos.Transaction := FConexao.Transaction;
    FFrDBPedidos := TfrDBDataSet.Create(Self);
    FFrDBPedidos.Name := 'frDBPedidos';
    FFrDBPedidos.DataSet := FRelPedidos;
    FFrReport := TfrReport.Create(Self);
    FFrReport.ShowProgress := False;

    // Criar DataSource1 se não existir
    if DataSource1 = nil then
      DataSource1 := TDataSource.Create(Self);

    ConfigurarGrid;
    { Permissoes do grupo (T1): VENDAS/LISTA_PEDIDOS }
    AplicarPermissaoAcao(Self, PERM_VISUALIZAR,
      ['btnVisualizar', 'btnMapaProducao']);
    AplicarPermissaoAcao(Self, PERM_INSERIR, ['btnNovoPedido']);
    AplicarPermissaoAcao(Self, PERM_EDITAR,
      ['btnEditar', 'btnAlterarStatus', 'btnCancelarPedido']);
    AplicarPermissaoAcao(Self, PERM_EXCLUIR, ['btnExcluir']);
    AplicarPermissaoAcao(Self, PERM_IMPRIMIR, ['btnImprimir']);
  except
    on E: Exception do
      MessageDlg('Erro ao inicializar formulário: ' + E.Message, mtError, [mbOK], 0);
  end;
end;

procedure TfrmListaPedidos.FormShow(Sender: TObject);
var
  LStatusEnum: TPedidoStatus;
begin
  try
    edtDataInicio.Text := FormatDateTime('dd/mm/yyyy', IncMonth(Now, -1));
    edtDataFim.Text := FormatDateTime('dd/mm/yyyy', Now);

    // Inicializar ComboBox de filtro (rótulos vêm de uPedidoStatus)
    cmbStatusFiltro.Items.Clear;
    cmbStatusFiltro.Items.Add('Todos');
    for LStatusEnum := Low(TPedidoStatus) to High(TPedidoStatus) do
      cmbStatusFiltro.Items.Add(DescricaoDoStatusEnum(LStatusEnum));
    cmbStatusFiltro.ItemIndex := 0;

    CarregarPedidos;
  except
    on E: Exception do
      MessageDlg('Erro ao inicializar componentes: ' + E.Message, mtError, [mbOK], 0);
  end;
end;

function TfrmListaPedidos.SqlPedidos(AComDataStr: Boolean): string;
var
  LStatus: string;
begin
  Result :=
    'SELECT PV.ID, PV.NUMERO, PV.DATA_EMISSAO, C.NOME AS CLIENTE, ' +
    'PV.TOTAL, PV.STATUS AS STATUS_COD, ' +
    SqlCaseStatusPedido('PV.STATUS') + ' AS STATUS_DESC ';

  if AComDataStr then
    Result := Result +
      ', SUBSTRING(CAST(CAST(PV.DATA_EMISSAO AS DATE) AS VARCHAR(10)) FROM 9 FOR 2) || ''/'' || ' +
      'SUBSTRING(CAST(CAST(PV.DATA_EMISSAO AS DATE) AS VARCHAR(10)) FROM 6 FOR 2) || ''/'' || ' +
      'SUBSTRING(CAST(CAST(PV.DATA_EMISSAO AS DATE) AS VARCHAR(10)) FROM 1 FOR 4) AS DATA_EMISSAO_STR ';

  Result := Result +
    'FROM PEDIDO_VENDA PV ' +
    'JOIN PESSOA C ON C.ID = PV.CLIENTE_ID AND C.TIPO = ''C'' ' +
    'WHERE PV.DATA_EMISSAO BETWEEN :DI AND :DF AND PV.EMPRESA_ID = :EMP';

  if cmbStatusFiltro.ItemIndex > 0 then
  begin
    // índice 1..6 na mesma ordem do tipo TPedidoStatus (uPedidoStatus)
    LStatus := CodigoDoStatus(
      TPedidoStatus(cmbStatusFiltro.ItemIndex - 1));
    Result := Result + ' AND PV.STATUS = :STATUS';
  end;

  Result := Result + ' ORDER BY PV.NUMERO DESC';
end;

procedure TfrmListaPedidos.VincularParamsPedidos(AQuery: TSQLQuery);
var
  LStatus: string;
begin
  AQuery.ParamByName('DI').AsDate := StrToDateDef(edtDataInicio.Text, Now);
  AQuery.ParamByName('DF').AsDate := StrToDateDef(edtDataFim.Text, Now) + 1;
  AQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
  if cmbStatusFiltro.ItemIndex > 0 then
  begin
    LStatus := CodigoDoStatus(
      TPedidoStatus(cmbStatusFiltro.ItemIndex - 1));
    AQuery.ParamByName('STATUS').AsString := LStatus;
  end;
end;

procedure TfrmListaPedidos.CarregarPedidos;
begin
  if FQuery.Active then
    FQuery.Close;
  FQuery.SQL.Text := SqlPedidos(False);
  VincularParamsPedidos(FQuery);
  FQuery.Open;
  DataSource1.DataSet := FQuery;
end;

procedure TfrmListaPedidos.ConfigurarGrid;
begin
  dbGrid.Columns.Clear;
  with dbGrid.Columns.Add do begin Title.Caption := 'Nº'; FieldName := 'NUMERO'; Width := 90; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Emissão'; FieldName := 'DATA_EMISSAO'; Width := 100; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Cliente'; FieldName := 'CLIENTE'; Width := 360; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Total'; FieldName := 'TOTAL'; Width := 110; end;
  with dbGrid.Columns.Add do begin Title.Caption := 'Status'; FieldName := 'STATUS_DESC'; Width := 130; end;
end;

function TfrmListaPedidos.IdSelecionado: Int64;
begin
  Result := 0;
  if (FQuery = nil) or (not FQuery.Active) or FQuery.IsEmpty then
    Exit;
  Result := FQuery.FieldByName('ID').AsLargeInt;
end;

function TfrmListaPedidos.NumeroSelecionado: string;
begin
  Result := '';
  if (FQuery = nil) or (not FQuery.Active) or FQuery.IsEmpty then
    Exit;
  Result := Trim(FQuery.FieldByName('NUMERO').AsString);
end;

function TfrmListaPedidos.StatusSelecionado: string;
begin
  Result := '';
  if (FQuery = nil) or (not FQuery.Active) or FQuery.IsEmpty then
    Exit;
  Result := UpperCase(Trim(FQuery.FieldByName('STATUS_COD').AsString));
end;

function TfrmListaPedidos.TemTransicaoPermitida(
  const AStatusAtual: string): Boolean;
var
  LStatus: TPedidoStatus;
  LCodigo: string;
begin
  Result := False;
  for LStatus := Low(TPedidoStatus) to High(TPedidoStatus) do
  begin
    LCodigo := CodigoDoStatus(LStatus);
    if (LCodigo <> UpperCase(Trim(AStatusAtual))) and
       TransicaoPermitida(AStatusAtual, LCodigo) then
      Exit(True);
  end;
end;

procedure TfrmListaPedidos.btnNovoPedidoClick(Sender: TObject);
var
  LForm: TfrmPedidoVenda;
begin
  if not PodeExecutarAcao(Self, PERM_INSERIR,
    'Seu usuário não tem permissão para incluir pedidos.', []) then
    Exit;
  LForm := TfrmPedidoVenda.Create(Application);
  try
    LForm.ShowModal;
  finally
    LForm.Free;
  end;
  CarregarPedidos;
end;

procedure TfrmListaPedidos.btnVisualizarClick(Sender: TObject);
var
  LForm: TfrmPedidoDetalhe;
  LId: Int64;
begin
  if not PodeExecutarAcao(Self, PERM_VISUALIZAR,
    'Seu usuário não tem permissão para visualizar pedidos.', []) then
    Exit;
  LId := IdSelecionado;
  if LId <= 0 then
  begin
    MessageDlg('Selecione um pedido na lista.', mtWarning, [mbOK], 0);
    Exit;
  end;
  LForm := TfrmPedidoDetalhe.Create(Application);
  try
    LForm.PedidoId := LId;
    LForm.ShowModal;
  finally
    LForm.Free;
  end;
end;

procedure TfrmListaPedidos.btnEditarClick(Sender: TObject);
var
  LForm: TfrmPedidoVenda;
  LId: Int64;
  LStatus: string;
begin
  if not PodeExecutarAcao(Self, PERM_EDITAR,
    'Seu usuário não tem permissão para editar pedidos.', []) then
    Exit;
  LId := IdSelecionado;
  if LId <= 0 then
  begin
    MessageDlg('Selecione um pedido na lista.', mtWarning, [mbOK], 0);
    Exit;
  end;
  LStatus := StatusSelecionado;
  if LStatus = 'O' then
  begin
    MessageDlg('Orçamentos devem ser editados na tela de Orçamento.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  if (LStatus <> PEDIDO_STATUS_PENDENTE) and
     (LStatus <> PEDIDO_STATUS_APROVADO) then
  begin
    MessageDlg('Somente pedidos pendentes ou aprovados podem ser alterados.',
      mtWarning, [mbOK], 0);
    Exit;
  end;
  LForm := TfrmPedidoVenda.Create(Application);
  try
    LForm.PedidoId := LId;
    LForm.ShowModal;
  finally
    LForm.Free;
  end;
  CarregarPedidos;
end;

procedure TfrmListaPedidos.btnAlterarStatusClick(Sender: TObject);
var
  LId: Int64;
  LStatus, LNovo: string;
  LDialog: TfrmStatusPedido;
  LService: TPedidoVendaService;
begin
  if not PodeExecutarAcao(Self, PERM_EDITAR,
    'Seu usuário não tem permissão para alterar status de pedidos.', []) then
    Exit;
  LId := IdSelecionado;
  if LId <= 0 then
  begin
    MessageDlg('Selecione um pedido na lista.', mtWarning, [mbOK], 0);
    Exit;
  end;
  LStatus := StatusSelecionado;
  if LStatus = 'O' then
  begin
    MessageDlg('Orçamentos não têm status de pedido; use a tela de Orçamento.',
      mtInformation, [mbOK], 0);
    Exit;
  end;
  if LStatus = PEDIDO_STATUS_CANCELADO then
  begin
    MessageDlg('Pedido cancelado não permite alteração de status.',
      mtWarning, [mbOK], 0);
    Exit;
  end;
  if not TemTransicaoPermitida(LStatus) then
  begin
    MessageDlg('Não há transição de status permitida a partir de ' +
      DescricaoDoStatus(LStatus) + '.', mtInformation, [mbOK], 0);
    Exit;
  end;

  LNovo := '';
  LDialog := TfrmStatusPedido.CreateNew(Application);
  try
    LDialog.Carregar(LStatus);
    if LDialog.ShowModal <> mrOk then
      Exit;
    LNovo := LDialog.StatusSelecionado;
  finally
    LDialog.Free;
  end;

  LService := TPedidoVendaService.Create;
  try
    try
      LService.AlterarStatus(LId, LNovo);
      MessageDlg('Status alterado para ' + DescricaoDoStatus(LNovo) + '.',
        mtInformation, [mbOK], 0);
    except
      on E: Exception do
        MessageDlg('Erro ao alterar status: ' + E.Message, mtError, [mbOK], 0);
    end;
  finally
    LService.Free;
  end;
  CarregarPedidos;
end;

procedure TfrmListaPedidos.btnCancelarPedidoClick(Sender: TObject);
var
  LId: Int64;
  LStatus, LNumero: string;
  LService: TPedidoVendaService;
begin
  if not PodeExecutarAcao(Self, PERM_EDITAR,
    'Seu usuário não tem permissão para cancelar pedidos.', []) then
    Exit;
  LId := IdSelecionado;
  if LId <= 0 then
  begin
    MessageDlg('Selecione um pedido na lista.', mtWarning, [mbOK], 0);
    Exit;
  end;
  LStatus := StatusSelecionado;
  LNumero := NumeroSelecionado;
  if LStatus = PEDIDO_STATUS_CANCELADO then
  begin
    MessageDlg('Este pedido já está cancelado.', mtInformation, [mbOK], 0);
    Exit;
  end;
  if not PodeCancelar(LStatus) then
  begin
    MessageDlg('Este pedido não pode ser cancelado no status ' +
      DescricaoDoStatus(LStatus) + '.', mtWarning, [mbOK], 0);
    Exit;
  end;
  if MessageDlg('Cancelar o pedido Nº ' + LNumero + '?', mtConfirmation,
    [mbYes, mbNo], 0) <> mrYes then
    Exit;

  LService := TPedidoVendaService.Create;
  try
    try
      LService.AlterarStatus(LId, PEDIDO_STATUS_CANCELADO);
      MessageDlg('Pedido cancelado.', mtInformation, [mbOK], 0);
    except
      on E: Exception do
        MessageDlg('Erro ao cancelar pedido: ' + E.Message, mtError, [mbOK], 0);
    end;
  finally
    LService.Free;
  end;
  CarregarPedidos;
end;

procedure TfrmListaPedidos.btnExcluirClick(Sender: TObject);
var
  LId: Int64;
  LStatus, LNumero: string;
  LService: TPedidoVendaService;
begin
  if not PodeExecutarAcao(Self, PERM_EXCLUIR,
    'Seu usuário não tem permissão para excluir pedidos.', []) then
    Exit;
  LId := IdSelecionado;
  if LId <= 0 then
  begin
    MessageDlg('Selecione um pedido na lista.', mtWarning, [mbOK], 0);
    Exit;
  end;
  LStatus := StatusSelecionado;
  LNumero := NumeroSelecionado;
  if (LStatus <> PEDIDO_STATUS_PENDENTE) and
     (LStatus <> PEDIDO_STATUS_APROVADO) and
     (LStatus <> PEDIDO_STATUS_CANCELADO) then
  begin
    MessageDlg('Somente pedidos pendentes, aprovados ou cancelados podem ser excluídos.',
      mtWarning, [mbOK], 0);
    Exit;
  end;
  if MessageDlg('Excluir definitivamente o pedido Nº ' + LNumero + '?',
    mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    Exit;

  LService := TPedidoVendaService.Create;
  try
    try
      LService.ExcluirPedido(LId);
      MessageDlg('Pedido excluído.', mtInformation, [mbOK], 0);
    except
      on E: Exception do
        MessageDlg('Erro ao excluir pedido: ' + E.Message, mtError, [mbOK], 0);
    end;
  finally
    LService.Free;
  end;
  CarregarPedidos;
end;

procedure TfrmListaPedidos.btnMapaProducaoClick(Sender: TObject);
begin
  if not TemPermissao(MODULO_VENDAS, 'LISTA_PEDIDOS', PERM_VISUALIZAR) then
  begin
    MessageDlg('Seu usuário não tem permissão para acessar o Mapa de Produção.',
      mtWarning, [mbOK], 0);
    Exit;
  end;
  with TfrmMapaProducao.Create(Application) do
    try
      ShowModal;
    finally
      Free;
    end;
  CarregarPedidos;
end;

procedure TfrmListaPedidos.PrepararRelatorio;
var
  LCaminho: string;
begin
  { mesmo filtro da grade, com a coluna de data formatada para o .lrf }
  if FRelPedidos.Active then
    FRelPedidos.Close;
  FRelPedidos.SQL.Text := SqlPedidos(True);
  VincularParamsPedidos(FRelPedidos);
  FRelPedidos.Open;
  try
    { padrão: o exe roda de Desktop\bin\ e relatorios\<arquivo> }
    LCaminho := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) +
      'relatorios' + PathDelim + 'pedidos_venda.lrf';
    if not FileExists(LCaminho) then
      raise Exception.Create(
        'Relatório não encontrado: ' + LCaminho);
    FFrReport.LoadFromFile(LCaminho);   { .lrf = XML do LazReport }
    FFrReport.ShowReport;               { pré-visualização }
  finally
    FRelPedidos.Close;
  end;
end;

procedure TfrmListaPedidos.btnImprimirClick(Sender: TObject);
begin
  if not PodeExecutarAcao(Self, PERM_IMPRIMIR,
    'Seu usuário não tem permissão para imprimir pedidos.', []) then
    Exit;
  try
    PrepararRelatorio;
  except
    on E: Exception do
      MessageDlg('Erro ao gerar relatório: ' + E.Message,
        mtError, [mbOK], 0);
  end;
end;

procedure TfrmListaPedidos.btnFiltrarClick(Sender: TObject);
begin
  CarregarPedidos;
end;

procedure TfrmListaPedidos.btnFecharClick(Sender: TObject);
begin
  Close;
end;

end.

unit uFrmCentralRelatorios;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Relatórios > Central de Relatórios (F7)
  Descrição: executa os relatórios operacionais (pedidos de venda,
  vendas por produto, contas a receber/pagar, estoque atual, produtos
  e clientes) com filtros de período, status e pesquisa, exibe o
  resultado em grade e exporta CSV/Excel (XLSX). Mantém a lista de
  diagnóstico dos modelos .lrf (talão/mapa) e o atalho para a tela do
  Mapa de Produção, onde os modelos I/II são escolhidos e impressos.

  Regras de consulta e exportação ficam em TRelatorioService.
  ============================================================ }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls,
  ExtCtrls, Buttons, Grids, DBGrids, DB, SQLDB,
  uConexao, uPermissao, uPermissaoUI, uPedidoStatus, uRelatorioService,
  uProducaoService, uFrmMapaProducao;

type
  { TfrmCentralRelatorios }
  TfrmCentralRelatorios = class(TForm)
    pnlTopo: TPanel;
    lblTitulo: TLabel;
    lblModelos: TLabel;
    pnlFiltro: TPanel;
    lblRelatorio: TLabel;
    cmbRelatorio: TComboBox;
    lblDataInicio: TLabel;
    edtDataInicio: TEdit;
    lblDataFim: TLabel;
    edtDataFim: TEdit;
    lblStatusFiltro: TLabel;
    cmbStatusFiltro: TComboBox;
    lblPesquisa: TLabel;
    edtPesquisa: TEdit;
    btnGerar: TBitBtn;
    lblRegistros: TLabel;
    dbGridResultados: TDBGrid;
    pnlRodape: TPanel;
    pnlModelos: TPanel;
    lblModelosGrid: TLabel;
    gridRelatorios: TStringGrid;
    pnlBotoes: TPanel;
    btnAtualizar: TBitBtn;
    btnAbrirMapa: TBitBtn;
    btnExportarCSV: TBitBtn;
    btnExportarXLSX: TBitBtn;
    btnFechar: TBitBtn;
    DataSource1: TDataSource;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure cmbRelatorioChange(Sender: TObject);
    procedure btnGerarClick(Sender: TObject);
    procedure btnAtualizarClick(Sender: TObject);
    procedure btnAbrirMapaClick(Sender: TObject);
    procedure btnExportarCSVClick(Sender: TObject);
    procedure btnExportarXLSXClick(Sender: TObject);
    procedure btnFecharClick(Sender: TObject);
    procedure edtPesquisaKeyPress(Sender: TObject; var Key: Char);
  private
    FConexao: TConexao;
    FService: TRelatorioService;
    FProducao: TProducaoService;
    FQuery: TSQLQuery;
    FStatusCodigos: TStringList;
    FInicializando: Boolean;
    function  TipoAtual: TRelatorioTipo;
    function  StatusSelecionado: string;
    function  TentarData(const ATexto: string; out AData: TDateTime): Boolean;
    function  LerFiltro(out AFiltro: TRelatorioFiltro): Boolean;
    procedure ConfigurarGradeModelos;
    function  VersaoModelo(AModelo: Integer): string;
    function  SituacaoArquivo(const ACaminho: string; AAtivo: Boolean): string;
    procedure PreencherListaModelos;
    procedure PreencherStatusRelatorio;
    procedure AtualizarCamposFiltro;
    procedure ConfigurarColunasResultado;
    procedure CarregarRelatorioAtual;
    function  NomeArquivoSugerido(const AExtensao: string): string;
    function  GarantirExtensao(const AArquivo, AExtensao: string): string;
    procedure Exportar(AXLSX: Boolean);
  public
  end;

var
  frmCentralRelatorios: TfrmCentralRelatorios;

implementation

{$R *.lfm}

{ TfrmCentralRelatorios }

function TfrmCentralRelatorios.TipoAtual: TRelatorioTipo;
begin
  if (cmbRelatorio.ItemIndex < Ord(Low(TRelatorioTipo))) or
     (cmbRelatorio.ItemIndex > Ord(High(TRelatorioTipo))) then
    Result := rtPedidosVenda
  else
    Result := TRelatorioTipo(cmbRelatorio.ItemIndex);
end;

function TfrmCentralRelatorios.StatusSelecionado: string;
begin
  Result := '';
  if (FStatusCodigos <> nil) and (cmbStatusFiltro.ItemIndex >= 0) and
     (cmbStatusFiltro.ItemIndex < FStatusCodigos.Count) then
    Result := FStatusCodigos[cmbStatusFiltro.ItemIndex];
end;

function TfrmCentralRelatorios.TentarData(const ATexto: string;
  out AData: TDateTime): Boolean;
var
  LTexto, LResto: string;
  P1, P2, LDia, LMes, LAno, LDias: Integer;
begin
  Result := False;
  AData := 0;
  LTexto := Trim(ATexto);
  P1 := Pos('/', LTexto);
  if P1 <= 1 then
    Exit;
  LResto := Copy(LTexto, P1 + 1, Length(LTexto));
  P2 := Pos('/', LResto);
  if P2 <= 1 then
    Exit;
  LDia := StrToIntDef(Copy(LTexto, 1, P1 - 1), 0);
  LMes := StrToIntDef(Copy(LResto, 1, P2 - 1), 0);
  LAno := StrToIntDef(Copy(LResto, P2 + 1, Length(LResto)), 0);
  if (LAno < 1900) or (LAno > 9999) or (LMes < 1) or (LMes > 12) then
    Exit;
  case LMes of
    1, 3, 5, 7, 8, 10, 12: LDias := 31;
    4, 6, 9, 11: LDias := 30;
    2: if ((LAno mod 4 = 0) and ((LAno mod 100 <> 0) or (LAno mod 400 = 0))) then
         LDias := 29
       else
         LDias := 28;
  else
    LDias := 0;
  end;
  if (LDia < 1) or (LDia > LDias) then
    Exit;
  AData := EncodeDate(LAno, LMes, LDia);
  Result := True;
end;

function TfrmCentralRelatorios.LerFiltro(out AFiltro: TRelatorioFiltro): Boolean;
begin
  Result := False;
  AFiltro.DataInicio := 0;
  AFiltro.DataFim := 0;
  AFiltro.Status := '';
  AFiltro.Pesquisa := Trim(edtPesquisa.Text);

  if RelatorioUsaPeriodo(TipoAtual) then
  begin
    if not TentarData(edtDataInicio.Text, AFiltro.DataInicio) then
    begin
      MessageDlg('Data inicial inválida. Use o formato dd/mm/aaaa.',
        mtWarning, [mbOK], 0);
      edtDataInicio.SetFocus;
      Exit;
    end;
    if not TentarData(edtDataFim.Text, AFiltro.DataFim) then
    begin
      MessageDlg('Data final inválida. Use o formato dd/mm/aaaa.',
        mtWarning, [mbOK], 0);
      edtDataFim.SetFocus;
      Exit;
    end;
    if AFiltro.DataFim < AFiltro.DataInicio then
    begin
      MessageDlg('A data final não pode ser anterior à inicial.',
        mtWarning, [mbOK], 0);
      edtDataFim.SetFocus;
      Exit;
    end;
  end;

  if RelatorioUsaStatus(TipoAtual) then
    AFiltro.Status := StatusSelecionado;

  Result := True;
end;

procedure TfrmCentralRelatorios.FormCreate(Sender: TObject);
var
  LTipo: TRelatorioTipo;
begin
  FInicializando := True;
  try
    try
      FConexao := TConexao.GetInstance;
      if not FConexao.Conectado then
        FConexao.Conectar;

      FService := TRelatorioService.Create;
      FProducao := TProducaoService.Create;

      FQuery := TSQLQuery.Create(Self);
      FQuery.DataBase := FConexao.Connection;
      FQuery.Transaction := FConexao.Transaction;
      DataSource1.DataSet := FQuery;

      FStatusCodigos := TStringList.Create;

      lblTitulo.Caption := 'Central de Relatórios';
      Caption := 'Central de Relatórios';
      Position := poScreenCenter;
      BorderStyle := bsSizeable;

      cmbRelatorio.Items.Clear;
      for LTipo := Low(TRelatorioTipo) to High(TRelatorioTipo) do
        cmbRelatorio.Items.Add(NomeRelatorio(LTipo));
      cmbRelatorio.ItemIndex := Ord(rtPedidosVenda);

      edtDataInicio.Text := FormatDateTime('dd/mm/yyyy', IncMonth(Now, -1));
      edtDataFim.Text := FormatDateTime('dd/mm/yyyy', Now);

      ConfigurarGradeModelos;
      PreencherListaModelos;
      AtualizarCamposFiltro;
    finally
      FInicializando := False;
    end;
    CarregarRelatorioAtual;
  except
    on E: Exception do
      MessageDlg('Erro ao inicializar formulário: ' + E.Message, mtError, [mbOK], 0);
  end;
end;

procedure TfrmCentralRelatorios.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FQuery);
  FreeAndNil(FStatusCodigos);
  FreeAndNil(FProducao);
  FreeAndNil(FService);
end;

procedure TfrmCentralRelatorios.FormShow(Sender: TObject);
begin
  AplicarPermissaoAcao(Self, PERM_VISUALIZAR,
    ['btnExportarCSV', 'btnExportarXLSX']);
end;

procedure TfrmCentralRelatorios.cmbRelatorioChange(Sender: TObject);
begin
  if FInicializando then
    Exit;
  AtualizarCamposFiltro;
  CarregarRelatorioAtual;
end;

procedure TfrmCentralRelatorios.btnGerarClick(Sender: TObject);
begin
  CarregarRelatorioAtual;
end;

procedure TfrmCentralRelatorios.btnAtualizarClick(Sender: TObject);
begin
  try
    PreencherListaModelos;
    CarregarRelatorioAtual;
  except
    on E: Exception do
      MessageDlg('Erro ao atualizar a lista: ' + E.Message, mtError, [mbOK], 0);
  end;
end;

procedure TfrmCentralRelatorios.btnAbrirMapaClick(Sender: TObject);
var
  LForm: TfrmMapaProducao;
begin
  if not TemPermissao(MODULO_RELATORIOS, TELA_CENTRAL_RELATORIOS, PERM_VISUALIZAR) then
  begin
    MessageDlg('Seu usuário não tem permissão para acessar o Módulo de Produção.',
      mtWarning, [mbOK], 0);
    Exit;
  end;

  LForm := TfrmMapaProducao.Create(Application);
  try
    LForm.ShowModal;
  finally
    LForm.Free;
  end;

  { voltou da tela do Mapa: o modelo pode ter sido trocado lá }
  try
    PreencherListaModelos;
  except
    on E: Exception do
      MessageDlg('Erro ao atualizar a lista: ' + E.Message, mtError, [mbOK], 0);
  end;
end;

procedure TfrmCentralRelatorios.edtPesquisaKeyPress(Sender: TObject;
  var Key: Char);
begin
  if Key = #13 then
  begin
    Key := #0;
    CarregarRelatorioAtual;
  end;
end;

procedure TfrmCentralRelatorios.btnFecharClick(Sender: TObject);
begin
  Close;
end;

procedure TfrmCentralRelatorios.ConfigurarGradeModelos;
begin
  gridRelatorios.FixedCols := 0;
  gridRelatorios.FixedRows := 1;
  gridRelatorios.RowCount := 5;
  gridRelatorios.ColCount := 4;
  gridRelatorios.Options := [goFixedVertLine, goFixedHorzLine, goVertLine,
    goHorzLine, goRangeSelect, goThumbTracking];
  gridRelatorios.ColWidths[0] := 200;
  gridRelatorios.ColWidths[1] := 90;
  gridRelatorios.ColWidths[2] := 520;
  gridRelatorios.ColWidths[3] := 150;

  gridRelatorios.Cells[0, 0] := 'Relatório';
  gridRelatorios.Cells[1, 0] := 'Versão';
  gridRelatorios.Cells[2, 0] := 'Arquivo .lrf';
  gridRelatorios.Cells[3, 0] := 'Situação';
end;

function TfrmCentralRelatorios.VersaoModelo(AModelo: Integer): string;
begin
  if AModelo = 2 then
    Result := 'Modelo II'
  else
    Result := 'Modelo I';
end;

function TfrmCentralRelatorios.SituacaoArquivo(const ACaminho: string;
  AAtivo: Boolean): string;
begin
  if FileExists(ACaminho) then
  begin
    if AAtivo then
      Result := 'OK (ativo)'
    else
      Result := 'OK';
  end
  else
    Result := 'AUSENTE';
end;

procedure TfrmCentralRelatorios.PreencherListaModelos;
var
  LTalaoAtivo, LMapaAtivo: Integer;
  LCaminho: string;

  procedure Linha(ARow: Integer; const ANome: string; AModelo: Integer;
    const ACaminho: string; AAtivo: Boolean);
  begin
    gridRelatorios.Cells[0, ARow] := ANome;
    gridRelatorios.Cells[1, ARow] := VersaoModelo(AModelo);
    gridRelatorios.Cells[2, ARow] := ACaminho;
    gridRelatorios.Cells[3, ARow] := SituacaoArquivo(ACaminho, AAtivo);
  end;

begin
  if FProducao = nil then
    Exit;
  LTalaoAtivo := FProducao.ModeloAtivo(CFG_TALAO_MODELO);
  LMapaAtivo := FProducao.ModeloAtivo(CFG_MAPA_MODELO);

  Linha(1, 'Talão de produção', LTalaoAtivo,
    FProducao.CaminhoRelatorioTalaoModelo(LTalaoAtivo), True);

  { os dois arquivos do talão, para conferir a troca de modelo }
  if LTalaoAtivo = 2 then
    LCaminho := FProducao.CaminhoRelatorioTalaoModelo(1)
  else
    LCaminho := FProducao.CaminhoRelatorioTalaoModelo(2);
  Linha(2, 'Talão de produção', 3 - LTalaoAtivo, LCaminho, False);

  Linha(3, 'Mapa de Produção', LMapaAtivo,
    FProducao.CaminhoRelatorioMapaModelo(LMapaAtivo), True);

  if LMapaAtivo = 2 then
    LCaminho := FProducao.CaminhoRelatorioMapaModelo(1)
  else
    LCaminho := FProducao.CaminhoRelatorioMapaModelo(2);
  Linha(4, 'Mapa de Produção', 3 - LMapaAtivo, LCaminho, False);

  lblModelos.Caption :=
    'Modelo ativo: talão = ' + VersaoModelo(LTalaoAtivo) +
    '   |   mapa = ' + VersaoModelo(LMapaAtivo) +
    '   (trocar na tela do Mapa: Relatório > Modelo I/II)';
end;

procedure TfrmCentralRelatorios.PreencherStatusRelatorio;
var
  LStatus: TPedidoStatus;

  procedure Adicionar(const ACodigo, ARotulo: string);
  begin
    FStatusCodigos.Add(ACodigo);
    cmbStatusFiltro.Items.Add(ARotulo);
  end;

begin
  if FStatusCodigos = nil then
    Exit;
  FStatusCodigos.Clear;
  cmbStatusFiltro.Items.Clear;
  Adicionar('', 'Todos');

  case TipoAtual of
    rtPedidosVenda:
      for LStatus := Low(TPedidoStatus) to High(TPedidoStatus) do
        Adicionar(CodigoDoStatus(LStatus), DescricaoDoStatusEnum(LStatus));
    rtVendasPorProduto:
      for LStatus := Low(TPedidoStatus) to High(TPedidoStatus) do
      begin
        if LStatus = psCancelado then
          Continue;
        Adicionar(CodigoDoStatus(LStatus), DescricaoDoStatusEnum(LStatus));
      end;
    rtContasReceber, rtContasPagar:
      begin
        Adicionar('A', 'Aberta');
        Adicionar('P', 'Paga');
        Adicionar('C', 'Cancelada');
      end;
    rtProdutos, rtClientes:
      begin
        Adicionar('A', 'Ativos');
        Adicionar('I', 'Inativos');
      end;
  end;

  if cmbStatusFiltro.Items.Count > 0 then
    cmbStatusFiltro.ItemIndex := 0;
end;

procedure TfrmCentralRelatorios.AtualizarCamposFiltro;
var
  LUsaPeriodo, LUsaStatus: Boolean;
begin
  LUsaPeriodo := RelatorioUsaPeriodo(TipoAtual);
  LUsaStatus := RelatorioUsaStatus(TipoAtual);

  lblDataInicio.Enabled := LUsaPeriodo;
  edtDataInicio.Enabled := LUsaPeriodo;
  lblDataFim.Enabled := LUsaPeriodo;
  edtDataFim.Enabled := LUsaPeriodo;

  lblStatusFiltro.Enabled := LUsaStatus;
  cmbStatusFiltro.Enabled := LUsaStatus;

  PreencherStatusRelatorio;
end;

procedure TfrmCentralRelatorios.ConfigurarColunasResultado;
var
  I: Integer;
  LField: TField;
  LCol: TColumn;
begin
  if (FQuery = nil) or (not FQuery.Active) then
  begin
    if dbGridResultados <> nil then
      dbGridResultados.Columns.Clear;
    Exit;
  end;

  dbGridResultados.Columns.BeginUpdate;
  try
    dbGridResultados.Columns.Clear;
    for I := 0 to FQuery.FieldCount - 1 do
    begin
      LField := FQuery.Fields[I];
      LCol := dbGridResultados.Columns.Add;
      LCol.FieldName := LField.FieldName;
      LCol.Title.Caption := LField.DisplayLabel;
      case LField.DataType of
        ftDate, ftDateTime, ftTimeStamp:
          LCol.Width := 96;
        ftFloat, ftCurrency, ftBCD, ftFMTBcd:
          LCol.Width := 115;
        ftSmallint, ftInteger, ftWord, ftLargeint, ftAutoInc:
          LCol.Width := 80;
      else
        if UpperCase(LField.FieldName) = 'DESCRICAO' then
          LCol.Width := 230
        else if (UpperCase(LField.FieldName) = 'CLIENTE') or
          (UpperCase(LField.FieldName) = 'FORNECEDOR') or
          (UpperCase(LField.FieldName) = 'PRODUTO') or
          (UpperCase(LField.FieldName) = 'NOME') then
          LCol.Width := 240
        else
          LCol.Width := 150;
      end;
    end;
  finally
    dbGridResultados.Columns.EndUpdate;
  end;
end;

procedure TfrmCentralRelatorios.CarregarRelatorioAtual;
var
  LFiltro: TRelatorioFiltro;
begin
  if (FQuery = nil) or (FService = nil) then
    Exit;
  if not LerFiltro(LFiltro) then
    Exit;

  try
    FService.CarregarRelatorio(FQuery, TipoAtual, LFiltro);
    ConfigurarColunasResultado;
    lblRegistros.Caption := 'Registros: ' + IntToStr(FQuery.RecordCount);
  except
    on E: Exception do
    begin
      if FQuery.Active then
        FQuery.Close;
      dbGridResultados.Columns.Clear;
      lblRegistros.Caption := 'Registros: 0';
      MessageDlg('Erro ao carregar relatório: ' + E.Message, mtError, [mbOK], 0);
    end;
  end;
end;

function TfrmCentralRelatorios.NomeArquivoSugerido(const AExtensao: string): string;
begin
  Result := 'relatorio_' + CodigoRelatorioParaArquivo(TipoAtual) + '_' +
    FormatDateTime('yyyymmdd_hhnnss', Now) + AExtensao;
end;

function TfrmCentralRelatorios.GarantirExtensao(const AArquivo,
  AExtensao: string): string;
var
  LTamanho: Integer;
begin
  Result := AArquivo;
  LTamanho := Length(AExtensao);
  if (LTamanho = 0) or (Length(Result) < LTamanho) or
     (LowerCase(Copy(Result, Length(Result) - LTamanho + 1, LTamanho)) <>
      LowerCase(AExtensao)) then
    Result := Result + AExtensao;
end;

procedure TfrmCentralRelatorios.Exportar(AXLSX: Boolean);
var
  LDlg: TSaveDialog;
  LExtensao, LFiltro, LTitulo, LArquivo: string;
  LLinhas: Integer;
begin
  if not PodeExecutarAcao(Self, PERM_VISUALIZAR,
    'Seu usuário não tem permissão para exportar relatórios.', []) then
    Exit;
  if (FQuery = nil) or (not FQuery.Active) then
  begin
    MessageDlg('Gere o relatório antes de exportar.', mtWarning, [mbOK], 0);
    Exit;
  end;
  if FQuery.IsEmpty then
  begin
    MessageDlg('Não há registros para exportar.', mtInformation, [mbOK], 0);
    Exit;
  end;

  if AXLSX then
  begin
    LExtensao := '.xlsx';
    LFiltro := 'Planilha Excel (*.xlsx)|*.xlsx';
    LTitulo := 'Exportar relatório em Excel (XLSX)';
  end
  else
  begin
    LExtensao := '.csv';
    LFiltro := 'Arquivo CSV (*.csv)|*.csv';
    LTitulo := 'Exportar relatório em CSV';
  end;

  LDlg := TSaveDialog.Create(Self);
  try
    try
      LDlg.Title := LTitulo;
      LDlg.Filter := LFiltro;
      LDlg.DefaultExt := Copy(LExtensao, 2, Length(LExtensao));
      LDlg.Options := LDlg.Options + [ofOverwritePrompt];
      LDlg.FileName := NomeArquivoSugerido(LExtensao);
      if not LDlg.Execute then
        Exit;

      LArquivo := GarantirExtensao(LDlg.FileName, LExtensao);
      if AXLSX then
        LLinhas := FService.ExportarXLSX(FQuery, LArquivo)
      else
        LLinhas := FService.ExportarCSV(FQuery, LArquivo);

      MessageDlg('Relatório exportado com sucesso.' + LineEnding + LArquivo +
        LineEnding + IntToStr(LLinhas) + ' registro(s).', mtInformation,
        [mbOK], 0);
    except
      on E: Exception do
        MessageDlg('Erro ao exportar: ' + E.Message, mtError, [mbOK], 0);
    end;
  finally
    LDlg.Free;
  end;
end;

procedure TfrmCentralRelatorios.btnExportarCSVClick(Sender: TObject);
begin
  Exportar(False);
end;

procedure TfrmCentralRelatorios.btnExportarXLSXClick(Sender: TObject);
begin
  Exportar(True);
end;

end.

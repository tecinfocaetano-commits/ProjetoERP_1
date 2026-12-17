unit uFrmBackup;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Sistema > Backup e Restauração (F15)
  ------------------------------------------------------------
  Tela de backup/restauração do banco pela aplicação:
    - configura pasta de destino, backup automático (enquanto o
      ERP estiver aberto), intervalo em horas e retenção;
    - "Fazer backup agora" chama TBackupService.ExecutarBackup
      (gbak -b -g) e mostra o arquivo gerado;
    - lista os DADOS_*.fbk encontrados e restaura o selecionado
      para um NOVO arquivo .fdb (nunca sobre o banco em uso);
    - ações protegidas pelas permissões SISTEMA/BACKUP
      (INSERIR para backup, EDITAR para configurar/restaurar).
  ============================================================ }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls,
  ExtCtrls, Buttons, uConexao, uPermissao, uPermissaoUI, uBackupService;

type
  { TfrmBackup }
  TfrmBackup = class(TForm)
    pnlTopo: TPanel;
    lblTitulo: TLabel;
    pnlConfig: TPanel;
    lblPasta: TLabel;
    edtPasta: TEdit;
    btnPasta: TBitBtn;
    chkAutomatico: TCheckBox;
    lblIntervalo: TLabel;
    edtIntervalo: TEdit;
    lblManter: TLabel;
    edtManter: TEdit;
    btnSalvarConfig: TBitBtn;
    lblUltimo: TLabel;
    lblAgendamento: TLabel;
    btnBackupAgora: TBitBtn;
    btnAtualizar: TBitBtn;
    lblStatus: TLabel;
    pnlRestauro: TPanel;
    lblDestino: TLabel;
    edtDestino: TEdit;
    btnDestino: TBitBtn;
    chkForcar: TCheckBox;
    btnRestaurar: TBitBtn;
    btnFechar: TBitBtn;
    lblRestauroAviso: TLabel;
    pnlLista: TPanel;
    lblLista: TLabel;
    lstBackups: TListBox;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure btnPastaClick(Sender: TObject);
    procedure btnDestinoClick(Sender: TObject);
    procedure btnSalvarConfigClick(Sender: TObject);
    procedure btnBackupAgoraClick(Sender: TObject);
    procedure btnAtualizarClick(Sender: TObject);
    procedure btnRestaurarClick(Sender: TObject);
    procedure btnFecharClick(Sender: TObject);
  private
    FConexao: TConexao;
    FService: TBackupService;
    FCaminhos: array of string;
    procedure AplicarPermissoesTela;
    procedure CarregarConfiguracao;
    procedure AtualizarStatus;
    procedure CarregarLista;
    function CaminhoSelecionado: string;
  end;

var
  frmBackup: TfrmBackup;

implementation

{$R *.lfm}

{ TfrmBackup }

procedure TfrmBackup.FormCreate(Sender: TObject);
begin
  try
    FConexao := TConexao.GetInstance;
    if not FConexao.Conectado then
      FConexao.Conectar;

    FService := TBackupService.Create;

    lblTitulo.Caption := 'Backup e Restauração do Banco';
    Caption := 'Backup e Restauração';
    edtPasta.MaxLength := 255;
    edtIntervalo.MaxLength := 4;
    edtManter.MaxLength := 3;
    edtDestino.MaxLength := 255;
    edtDestino.Text := FService.CaminhoRestauracaoPadrao;

    Position := poScreenCenter;
    BorderStyle := bsSingle;

    AplicarPermissoesTela;
    CarregarConfiguracao;
    CarregarLista;
  except
    on E: Exception do
      MessageDlg('Erro ao inicializar formulário: ' + E.Message,
        mtError, [mbOK], 0);
  end;
end;

procedure TfrmBackup.FormDestroy(Sender: TObject);
begin
  FreeAndNil(FService);
end;

procedure TfrmBackup.AplicarPermissoesTela;
begin
  btnBackupAgora.Enabled := TemPermissao(MODULO_SISTEMA, TELA_BACKUP,
    PERM_INSERIR);
  btnSalvarConfig.Enabled := TemPermissao(MODULO_SISTEMA, TELA_BACKUP,
    PERM_EDITAR);
  btnRestaurar.Enabled := TemPermissao(MODULO_SISTEMA, TELA_BACKUP,
    PERM_EDITAR);
end;

procedure TfrmBackup.CarregarConfiguracao;
begin
  edtPasta.Text := FService.PastaBackup;
  chkAutomatico.Checked := FService.BackupsAutomaticoAtivo;
  edtIntervalo.Text := IntToStr(FService.IntervaloHoras);
  edtManter.Text := IntToStr(FService.ManterUltimos);
  AtualizarStatus;
end;

procedure TfrmBackup.AtualizarStatus;
var
  LUltimo: TDateTime;
  LIntervalo: Integer;
  LProximo: string;
begin
  LUltimo := FService.UltimoBackup;
  if LUltimo <= 0 then
    lblUltimo.Caption := 'Último backup: nenhum backup registrado'
  else
    lblUltimo.Caption := 'Último backup: ' +
      FormatDateTime('dd/mm/yyyy hh:nn:ss', LUltimo);

  if FService.BackupsAutomaticoAtivo then
  begin
    LIntervalo := FService.IntervaloHoras;
    if LUltimo <= 0 then
      LProximo := 'pendente'
    else
      LProximo := FormatDateTime('dd/mm/yyyy hh:nn',
        LUltimo + LIntervalo / 24);
    lblAgendamento.Caption := Format(
      'Backup automático: ativo (a cada %d h; próximo: %s)',
      [LIntervalo, LProximo]);
  end
  else
    lblAgendamento.Caption := 'Backup automático: desativado';
end;

procedure TfrmBackup.CarregarLista;
var
  LItens: TBackupItens;
  I: Integer;
begin
  SetLength(FCaminhos, 0);
  lstBackups.Items.BeginUpdate;
  try
    lstBackups.Items.Clear;
    LItens := FService.ListarBackups;
    SetLength(FCaminhos, Length(LItens));
    for I := 0 to High(LItens) do
    begin
      FCaminhos[I] := LItens[I].Caminho;
      lstBackups.Items.Add(Format('%s   (%s)   %s',
        [LItens[I].Nome,
         TBackupService.FormatarTamanho(LItens[I].Tamanho),
         FormatDateTime('dd/mm/yyyy hh:nn', LItens[I].DataHora)]));
    end;
    if Length(LItens) = 0 then
      lblStatus.Caption := 'Nenhum backup encontrado em ' + FService.PastaBackup
    else
      lblStatus.Caption := Format('%d backup(s) em %s',
        [Length(LItens), FService.PastaBackup]);
  finally
    lstBackups.Items.EndUpdate;
  end;
end;

function TfrmBackup.CaminhoSelecionado: string;
var
  LIndice: Integer;
begin
  Result := '';
  LIndice := lstBackups.ItemIndex;
  if (LIndice >= 0) and (LIndice <= High(FCaminhos)) then
    Result := FCaminhos[LIndice];
end;

procedure TfrmBackup.btnPastaClick(Sender: TObject);
var
  LDlg: TSelectDirectoryDialog;
begin
  LDlg := TSelectDirectoryDialog.Create(Self);
  try
    LDlg.Title := 'Escolher pasta de backup';
    if DirectoryExists(Trim(edtPasta.Text)) then
      LDlg.InitialDir := Trim(edtPasta.Text);
    if LDlg.Execute then
      edtPasta.Text := LDlg.FileName;
  finally
    LDlg.Free;
  end;
end;

procedure TfrmBackup.btnDestinoClick(Sender: TObject);
var
  LDlg: TSaveDialog;
begin
  LDlg := TSaveDialog.Create(Self);
  try
    LDlg.Title := 'Escolher destino da restauração';
    LDlg.Filter := 'Banco Firebird (*.fdb)|*.fdb|Todos os arquivos (*.*)|*.*';
    LDlg.DefaultExt := 'fdb';
    LDlg.FileName := ExtractFileName(Trim(edtDestino.Text));
    if DirectoryExists(ExtractFileDir(Trim(edtDestino.Text))) then
      LDlg.InitialDir := ExtractFileDir(Trim(edtDestino.Text));
    if LDlg.Execute then
      edtDestino.Text := LDlg.FileName;
  finally
    LDlg.Free;
  end;
end;

procedure TfrmBackup.btnSalvarConfigClick(Sender: TObject);
var
  LIntervalo, LManter: Integer;
begin
  if not PodeExecutarAcao(Self, PERM_EDITAR,
    'Seu usuário não tem permissão para alterar as configurações de backup.',
    []) then
    Exit;

  LIntervalo := StrToIntDef(Trim(edtIntervalo.Text), -1);
  if LIntervalo < 1 then
  begin
    MessageDlg('Informe um intervalo em horas entre 1 e 720.',
      mtWarning, [mbOK], 0);
    edtIntervalo.SetFocus;
    Exit;
  end;
  LManter := StrToIntDef(Trim(edtManter.Text), -1);
  if LManter < 0 then
  begin
    MessageDlg('Informe a retenção (0 = manter todos, até 999).',
      mtWarning, [mbOK], 0);
    edtManter.SetFocus;
    Exit;
  end;

  try
    FService.SalvarConfiguracao(edtPasta.Text, chkAutomatico.Checked,
      LIntervalo, LManter);
    CarregarConfiguracao;
    CarregarLista;
    MessageDlg('Configurações de backup salvas.', mtInformation, [mbOK], 0);
  except
    on E: Exception do
      MessageDlg('Erro ao salvar as configurações de backup: ' + E.Message,
        mtError, [mbOK], 0);
  end;
end;

procedure TfrmBackup.btnBackupAgoraClick(Sender: TObject);
var
  LCaminho: string;
begin
  if not PodeExecutarAcao(Self, PERM_INSERIR,
    'Seu usuário não tem permissão para executar backups.', []) then
    Exit;

  try
    Screen.Cursor := crHourGlass;
    try
      LCaminho := FService.ExecutarBackup;
    finally
      Screen.Cursor := crDefault;
    end;
    CarregarConfiguracao;
    CarregarLista;
    MessageDlg('Backup concluído com sucesso!' + sLineBreak + sLineBreak +
      LCaminho, mtInformation, [mbOK], 0);
  except
    on E: Exception do
      MessageDlg('Erro ao executar o backup: ' + E.Message,
        mtError, [mbOK], 0);
  end;
end;

procedure TfrmBackup.btnAtualizarClick(Sender: TObject);
begin
  try
    CarregarConfiguracao;
    CarregarLista;
  except
    on E: Exception do
      MessageDlg('Erro ao atualizar a lista de backups: ' + E.Message,
        mtError, [mbOK], 0);
  end;
end;

procedure TfrmBackup.btnRestaurarClick(Sender: TObject);
var
  LArquivo, LGerado: string;
begin
  if not PodeExecutarAcao(Self, PERM_EDITAR,
    'Seu usuário não tem permissão para restaurar backups.', []) then
    Exit;

  LArquivo := CaminhoSelecionado;
  if LArquivo = '' then
  begin
    MessageDlg('Selecione um backup na lista para restaurar.',
      mtWarning, [mbOK], 0);
    lstBackups.SetFocus;
    Exit;
  end;
  if Trim(edtDestino.Text) = '' then
  begin
    MessageDlg('Informe o arquivo de destino da restauração.',
      mtWarning, [mbOK], 0);
    edtDestino.SetFocus;
    Exit;
  end;

  if MessageDlg('Restaurar backup',
    'Restaurar o backup:' + sLineBreak + ExtractFileName(LArquivo) +
    sLineBreak + 'Para: ' + Trim(edtDestino.Text) + sLineBreak + sLineBreak +
    'A restauração gera um novo banco; o banco em uso não é alterado. ' +
    'Continuar?', mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    Exit;

  try
    Screen.Cursor := crHourGlass;
    try
      LGerado := FService.Restaurar(LArquivo, edtDestino.Text,
        chkForcar.Checked);
    finally
      Screen.Cursor := crDefault;
    end;
    MessageDlg('Restauração concluída!' + sLineBreak + sLineBreak + LGerado +
      sLineBreak +
      'Para usar o banco restaurado, feche o ERP e a API, renomeie o banco ' +
      'atual e aponte a configuração para o novo arquivo.',
      mtInformation, [mbOK], 0);
  except
    on E: Exception do
      MessageDlg('Erro ao restaurar o backup: ' + E.Message,
        mtError, [mbOK], 0);
  end;
end;

procedure TfrmBackup.btnFecharClick(Sender: TObject);
begin
  Close;
end;

end.

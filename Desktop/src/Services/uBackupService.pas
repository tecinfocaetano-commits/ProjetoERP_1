unit uBackupService;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Backup e restauração do banco (gbak) - F15
  ------------------------------------------------------------
  Regras:
    - backup online com o gbak (-b -g), mesmo formato do
      Scripts\backup_banco.bat: DADOS_AAAAMMDD_HHNNSS.fbk;
    - pasta de destino e agendamento lidos da CONFIGURACAO da
      empresa (BACKUP_PASTA, BACKUP_AUTOMATICO,
      BACKUP_INTERVALO_HORAS, BACKUP_MANTER, BACKUP_ULTIMO), com
      padrões seguros (automático desligado, 24 h, sem retenção);
    - retenção opcional: BACKUP_MANTER > 0 apaga os backups mais
      antigos (DADOS_*.fbk) depois de um backup concluído;
    - restauração (-c) sempre gera um NOVO arquivo .fdb; nunca
      sobrescreve o banco em uso (Banco\DADOS.FDB) e, sem AForcar,
      não sobrescreve destino existente;
    - auditoria em LOG_SISTEMA (tabela BACKUP) e na CONFIGURACAO;
    - o gbak roda via TProcess (sem shell e sem interpolação de
      linha de comando); requer banco local (sem host remoto).
  ============================================================ }

interface

uses
  Classes, SysUtils, uConexao, uConfiguracaoService;

type
  EBackup = class(Exception);

  TBackupItem = record
    Nome: string;
    Caminho: string;
    Tamanho: Int64;
    DataHora: TDateTime;
  end;
  TBackupItens = array of TBackupItem;

  TBackupService = class
  private
    FConexao: TConexao;
    FConfig: TConfiguracaoService;
    function LerConfig(const AChave, APadrao: string): string;
    function RaizProjeto: string;
    function ResolverCaminho(const ACaminho: string): string;
    function CaminhoGbak: string;
    function CaminhoOrigemFirebird: string;
    procedure ValidarBancoLocal;
    function NomesBackupsOrdenados(const APasta: string): TStringList;
    function TamanhoArquivo(const ACaminho: string): Int64;
    procedure AplicarRetencao(const APasta: string; AManter: Integer);
    procedure RegistrarAuditoriaBackup(const AOperacao, AAnteriores,
      ANovos: string);
    function ExecutarGbAk(const AArgumentos: array of string;
      out ASaida: string): Integer;
  public
    constructor Create;
    destructor Destroy; override;

    function PastaBackupPadrao: string;
    function PastaBackup: string;
    function CaminhoRestauracaoPadrao: string;
    function BancoEmUso: string;
    function BackupsAutomaticoAtivo: Boolean;
    function IntervaloHoras: Integer;
    function ManterUltimos: Integer;
    function UltimoBackup: TDateTime;
    function PrecisaBackupAutomatico(const AAgora: TDateTime = 0): Boolean;

    { Executa o backup e devolve o caminho completo do .fbk gerado. }
    function ExecutarBackup(const AAgora: TDateTime = 0): string;

    { Restaura o backup para um NOVO arquivo .fdb e devolve o caminho. }
    function Restaurar(const AArquivoBackup, ADestino: string;
      AForcar: Boolean = False): string;

    { Backups DADOS_*.fbk da pasta configurada, do mais novo ao mais antigo. }
    function ListarBackups: TBackupItens;

    { Valida e grava as chaves de backup na CONFIGURACAO (com auditoria). }
    procedure SalvarConfiguracao(const APasta: string; AAutomatico: Boolean;
      AIntervaloHoras, AManter: Integer);

    class function FormatarTamanho(ABytes: Int64): string;
  end;

implementation

uses
  Process, uAuditoria;

const
  CHAVE_PASTA = 'BACKUP_PASTA';
  CHAVE_AUTOMATICO = 'BACKUP_AUTOMATICO';
  CHAVE_INTERVALO = 'BACKUP_INTERVALO_HORAS';
  CHAVE_MANTER = 'BACKUP_MANTER';
  CHAVE_ULTIMO = 'BACKUP_ULTIMO';
  TABELA_AUDITORIA = 'BACKUP';
  PASTA_BACKUP_PADRAO = 'Backups';
  INTERVALO_PADRAO_HORAS = 24;
  INTERVALO_MIN_HORAS = 1;
  INTERVALO_MAX_HORAS = 720;
  MANTER_MAX = 999;
  FB_BIN_PADRAO = 'C:\Program Files\Firebird\Firebird_5_0';
  FORMATO_STAMP = 'yyyymmdd_hhnnss';
  FORMATO_DATA_HORA = 'yyyy-mm-dd hh:nn:ss';

function DecodificarDataHora(const ATexto: string; out AValor: TDateTime): Boolean;
var
  LAno, LMes, LDia, LHora, LMin, LSeg: Integer;
  LData, LHoraDT: TDateTime;
begin
  Result := False;
  AValor := 0;
  if Length(ATexto) < 19 then
    Exit;
  if (ATexto[5] <> '-') or (ATexto[8] <> '-') or (ATexto[11] <> ' ') or
     (ATexto[14] <> ':') or (ATexto[17] <> ':') then
    Exit;
  LAno := StrToIntDef(Copy(ATexto, 1, 4), -1);
  LMes := StrToIntDef(Copy(ATexto, 6, 2), -1);
  LDia := StrToIntDef(Copy(ATexto, 9, 2), -1);
  LHora := StrToIntDef(Copy(ATexto, 12, 2), -1);
  LMin := StrToIntDef(Copy(ATexto, 15, 2), -1);
  LSeg := StrToIntDef(Copy(ATexto, 18, 2), -1);
  if not TryEncodeDate(LAno, LMes, LDia, LData) then
    Exit;
  if not TryEncodeTime(LHora, LMin, LSeg, 0, LHoraDT) then
    Exit;
  AValor := LData + LHoraDT;
  Result := True;
end;

{ TBackupService }

constructor TBackupService.Create;
begin
  inherited Create;
  FConexao := TConexao.GetInstance;
  FConfig := TConfiguracaoService.Create;
end;

destructor TBackupService.Destroy;
begin
  FreeAndNil(FConfig);
  inherited Destroy;
end;

function TBackupService.LerConfig(const AChave, APadrao: string): string;
begin
  Result := Trim(FConfig.LerValor(AChave));
  if Result = '' then
    Result := APadrao;
end;

function TBackupService.RaizProjeto: string;
begin
  Result := ExpandFileName(
    IncludeTrailingPathDelimiter(ExtractFileDir(ParamStr(0))) +
    '..' + PathDelim + '..');
end;

function TBackupService.ResolverCaminho(const ACaminho: string): string;
var
  LCaminho: string;
begin
  LCaminho := Trim(ACaminho);
  if LCaminho = '' then
    Exit('');
  if ((Length(LCaminho) >= 2) and (LCaminho[2] = ':')) or
     (LCaminho[1] = PathDelim) or (LCaminho[1] = '/') then
    Result := ExpandFileName(LCaminho)
  else
    Result := ExpandFileName(IncludeTrailingPathDelimiter(RaizProjeto) +
      LCaminho);
end;

function TBackupService.PastaBackupPadrao: string;
begin
  Result := RaizProjeto + PathDelim + PASTA_BACKUP_PADRAO;
end;

function TBackupService.PastaBackup: string;
var
  LValor: string;
begin
  LValor := Trim(FConfig.LerValor(CHAVE_PASTA));
  if LValor = '' then
    Result := PastaBackupPadrao
  else
    Result := ExcludeTrailingPathDelimiter(ResolverCaminho(LValor));
end;

function TBackupService.CaminhoRestauracaoPadrao: string;
begin
  Result := RaizProjeto + PathDelim + 'Banco' + PathDelim +
    'DADOS_RESTAURADO.FDB';
end;

function TBackupService.BancoEmUso: string;
begin
  Result := ExpandFileName(FConexao.Database);
end;

function TBackupService.CaminhoGbak: string;
var
  LBin: string;
begin
  LBin := Trim(GetEnvironmentVariable('ERP_FB_BIN'));
  if LBin = '' then
    LBin := FB_BIN_PADRAO;
  Result := IncludeTrailingPathDelimiter(ExpandFileName(LBin)) + 'gbak.exe';
end;

function TBackupService.CaminhoOrigemFirebird: string;
begin
  Result := FConexao.Database;
end;

procedure TBackupService.ValidarBancoLocal;
var
  LHost: string;
begin
  LHost := Trim(FConexao.Host);
  if (LHost <> '') and (not SameText(LHost, 'localhost')) and
     (LHost <> '127.0.0.1') then
    raise EBackup.Create(
      'O backup pela aplicação requer o banco local ' +
      '(ERP_DB_HOST vazio ou localhost). Em servidor remoto execute o ' +
      'backup no próprio servidor.');
end;

function TBackupService.TamanhoArquivo(const ACaminho: string): Int64;
var
  LBusca: TSearchRec;
begin
  Result := 0;
  if FindFirst(ACaminho, faAnyFile, LBusca) = 0 then
  begin
    if (LBusca.Attr and faDirectory) = 0 then
      Result := LBusca.Size;
    FindClose(LBusca);
  end;
end;

function TBackupService.BackupsAutomaticoAtivo: Boolean;
begin
  Result := UpperCase(LerConfig(CHAVE_AUTOMATICO, 'N')) = 'S';
end;

function TBackupService.IntervaloHoras: Integer;
begin
  Result := StrToIntDef(LerConfig(CHAVE_INTERVALO,
    IntToStr(INTERVALO_PADRAO_HORAS)), INTERVALO_PADRAO_HORAS);
  if Result < INTERVALO_MIN_HORAS then
    Result := INTERVALO_MIN_HORAS;
  if Result > INTERVALO_MAX_HORAS then
    Result := INTERVALO_MAX_HORAS;
end;

function TBackupService.ManterUltimos: Integer;
begin
  Result := StrToIntDef(LerConfig(CHAVE_MANTER, '0'), 0);
  if Result < 0 then
    Result := 0;
  if Result > MANTER_MAX then
    Result := MANTER_MAX;
end;

function TBackupService.UltimoBackup: TDateTime;
begin
  if not DecodificarDataHora(LerConfig(CHAVE_ULTIMO, ''), Result) then
    Result := 0;
end;

function TBackupService.PrecisaBackupAutomatico(
  const AAgora: TDateTime): Boolean;
var
  LAgora: TDateTime;
  LUltimo: TDateTime;
begin
  Result := False;
  if not BackupsAutomaticoAtivo then
    Exit;
  LUltimo := UltimoBackup;
  if LUltimo <= 0 then
    Exit(True);
  LAgora := AAgora;
  if LAgora <= 0 then
    LAgora := Now;
  Result := (LAgora - LUltimo) >= (IntervaloHoras / 24) - 1E-9;
end;

function TBackupService.NomesBackupsOrdenados(
  const APasta: string): TStringList;
var
  LBusca: TSearchRec;
  LMascara: string;
begin
  Result := TStringList.Create;
  try
    Result.Sorted := True;
    Result.CaseSensitive := False;
    LMascara := IncludeTrailingPathDelimiter(APasta) + 'DADOS_*.fbk';
    if FindFirst(LMascara, faAnyFile, LBusca) = 0 then
    begin
      repeat
        if (LBusca.Attr and faDirectory) = 0 then
          Result.Add(LBusca.Name);
      until FindNext(LBusca) <> 0;
      FindClose(LBusca);
    end;
  except
    Result.Free;
    raise;
  end;
end;

procedure TBackupService.AplicarRetencao(const APasta: string;
  AManter: Integer);
var
  LNomes: TStringList;
  LExcedente, I: Integer;
begin
  if AManter <= 0 then
    Exit;
  LNomes := NomesBackupsOrdenados(APasta);
  try
    LExcedente := LNomes.Count - AManter;
    for I := 0 to LExcedente - 1 do
      DeleteFile(IncludeTrailingPathDelimiter(APasta) + LNomes[I]);
  finally
    LNomes.Free;
  end;
end;

procedure TBackupService.RegistrarAuditoriaBackup(const AOperacao,
  AAnteriores, ANovos: string);
begin
  FConexao.IniciarTransacao;
  try
    RegistrarAuditoria(TABELA_AUDITORIA, AOperacao, 0, AAnteriores, ANovos);
    FConexao.Confirmar;
  except
    FConexao.Cancelar;
    raise;
  end;
end;

function TBackupService.ExecutarGbAk(const AArgumentos: array of string;
  out ASaida: string): Integer;
var
  LProcesso: TProcess;
  LTexto: TStringList;
  I: Integer;
begin
  ASaida := '';
  LProcesso := TProcess.Create(nil);
  LTexto := TStringList.Create;
  try
    LProcesso.Executable := CaminhoGbak;
    for I := Low(AArgumentos) to High(AArgumentos) do
      LProcesso.Parameters.Add(AArgumentos[I]);
    { poStderrToOutPut: mensagens de erro do gbak também vão para a
      saída lida na exceção; poNoConsole evita janela de console. }
    LProcesso.Options := [poNoConsole, poUsePipes, poWaitOnExit,
      poStderrToOutPut];
    try
      LProcesso.Execute;
    except
      on E: Exception do
        raise EBackup.Create('Não foi possível executar o gbak: ' + E.Message);
    end;
    if LProcesso.Output <> nil then
    begin
      LTexto.LoadFromStream(LProcesso.Output);
      ASaida := Trim(LTexto.Text);
    end;
    Result := LProcesso.ExitStatus;
  finally
    LTexto.Free;
    LProcesso.Free;
  end;
end;

function TBackupService.ExecutarBackup(const AAgora: TDateTime): string;
var
  LPasta, LArquivo, LGbak, LOrigem, LSaida, LStamp: string;
  LStatus, LSequencia: Integer;
  LQuando: TDateTime;
begin
  ValidarBancoLocal;
  LGbak := CaminhoGbak;
  if not FileExists(LGbak) then
    raise EBackup.Create('gbak.exe não encontrado em "' + LGbak +
      '". Defina a variável ERP_FB_BIN com a pasta bin do Firebird.');
  LOrigem := CaminhoOrigemFirebird;
  if not FileExists(LOrigem) then
    raise EBackup.Create('Banco de dados não encontrado: ' + LOrigem);

  LPasta := PastaBackup;
  if not ForceDirectories(LPasta) then
    raise EBackup.Create('Não foi possível criar a pasta de backup: ' + LPasta);

  LQuando := AAgora;
  if LQuando <= 0 then
    LQuando := Now;
  LStamp := FormatDateTime(FORMATO_STAMP, LQuando);
  LArquivo := IncludeTrailingPathDelimiter(LPasta) + 'DADOS_' + LStamp + '.fbk';
  LSequencia := 1;
  while FileExists(LArquivo) do
  begin
    LArquivo := IncludeTrailingPathDelimiter(LPasta) + 'DADOS_' + LStamp +
      '_' + IntToStr(LSequencia) + '.fbk';
    Inc(LSequencia);
  end;

  LStatus := ExecutarGbAk(['-b', '-g', '-user', FConexao.User,
    '-password', FConexao.Password, LOrigem, LArquivo], LSaida);
  if (LStatus <> 0) or (not FileExists(LArquivo)) or
     (TamanhoArquivo(LArquivo) <= 0) then
  begin
    if FileExists(LArquivo) then
      DeleteFile(LArquivo);
    raise EBackup.Create('O gbak falhou (código ' + IntToStr(LStatus) +
      '). Backup NÃO concluído.' + sLineBreak + LSaida);
  end;

  AplicarRetencao(LPasta, ManterUltimos);

  { registra data/hora (com auditoria da CONFIGURACAO) e o evento BACKUP }
  FConfig.Gravar(CHAVE_ULTIMO, FormatDateTime(FORMATO_DATA_HORA, LQuando),
    'Data/hora do último backup concluído');
  RegistrarAuditoriaBackup('BACKUP', '', ExtractFileName(LArquivo));

  Result := LArquivo;
end;

function TBackupService.Restaurar(const AArquivoBackup, ADestino: string;
  AForcar: Boolean): string;
var
  LBackup, LDestino, LGbak, LSaida: string;
  LStatus: Integer;
begin
  ValidarBancoLocal;
  LBackup := ResolverCaminho(AArquivoBackup);
  if LBackup = '' then
    raise EBackup.Create('Informe o arquivo de backup (.fbk).');
  if not FileExists(LBackup) then
    raise EBackup.Create('Backup não encontrado: ' + LBackup);

  if Trim(ADestino) = '' then
    LDestino := CaminhoRestauracaoPadrao
  else
    LDestino := ResolverCaminho(ADestino);

  if SameText(ExcludeTrailingPathDelimiter(ExpandFileName(LDestino)),
    ExcludeTrailingPathDelimiter(ExpandFileName(BancoEmUso))) then
    raise EBackup.Create('Não é permitido restaurar sobre o banco em uso: ' +
      LDestino + sLineBreak +
      'Feche o ERP/API e restaure manualmente, ou escolha outro destino.');

  LGbak := CaminhoGbak;
  if not FileExists(LGbak) then
    raise EBackup.Create('gbak.exe não encontrado em "' + LGbak +
      '". Defina a variável ERP_FB_BIN com a pasta bin do Firebird.');

  if not ForceDirectories(ExtractFileDir(LDestino)) then
    raise EBackup.Create('Não foi possível criar a pasta do destino: ' +
      ExtractFileDir(LDestino));

  if FileExists(LDestino) then
  begin
    if not AForcar then
      raise EBackup.Create('O destino já existe: ' + LDestino + sLineBreak +
        'Escolha outro arquivo ou marque "Sobrescrever se existir".');
    if not DeleteFile(LDestino) then
      raise EBackup.Create('Não foi possível sobrescrever o destino ' +
        '(arquivo em uso?): ' + LDestino);
  end;

  LStatus := ExecutarGbAk(['-c', '-user', FConexao.User,
    '-password', FConexao.Password, LBackup, LDestino], LSaida);
  if (LStatus <> 0) or (not FileExists(LDestino)) or
     (TamanhoArquivo(LDestino) <= 0) then
  begin
    if FileExists(LDestino) then
      DeleteFile(LDestino);
    raise EBackup.Create('O gbak falhou ao restaurar (código ' +
      IntToStr(LStatus) + '). Banco NÃO restaurado.' + sLineBreak + LSaida);
  end;

  RegistrarAuditoriaBackup('RESTAURACAO', ExtractFileName(LBackup),
    ExtractFileName(LDestino));

  Result := LDestino;
end;

function TBackupService.ListarBackups: TBackupItens;
var
  LNomes: TStringList;
  LPasta: string;
  LBusca: TSearchRec;
  I, LTotal: Integer;
begin
  Result := nil;
  LPasta := PastaBackup;
  LNomes := NomesBackupsOrdenados(LPasta);
  try
    LTotal := LNomes.Count;
    SetLength(Result, LTotal);
    for I := 0 to LTotal - 1 do
    begin
      { a lista vem em ordem crescente de nome; devolve do mais novo }
      Result[I].Nome := LNomes[LTotal - 1 - I];
      Result[I].Caminho := IncludeTrailingPathDelimiter(LPasta) +
        Result[I].Nome;
      Result[I].Tamanho := 0;
      Result[I].DataHora := 0;
      if FindFirst(Result[I].Caminho, faAnyFile, LBusca) = 0 then
      begin
        Result[I].Tamanho := LBusca.Size;
        Result[I].DataHora := LBusca.Time;
        FindClose(LBusca);
      end;
    end;
  finally
    LNomes.Free;
  end;
end;

procedure TBackupService.SalvarConfiguracao(const APasta: string;
  AAutomatico: Boolean; AIntervaloHoras, AManter: Integer);
var
  LPasta: string;
begin
  LPasta := Trim(APasta);
  if Length(LPasta) > 255 then
    raise EBackup.Create('A pasta de backup pode ter no máximo 255 caracteres.');
  if AIntervaloHoras < INTERVALO_MIN_HORAS then
    raise EBackup.Create('O intervalo deve ser de no mínimo ' +
      IntToStr(INTERVALO_MIN_HORAS) + ' hora.');
  if AIntervaloHoras > INTERVALO_MAX_HORAS then
    raise EBackup.Create('O intervalo deve ser de no máximo ' +
      IntToStr(INTERVALO_MAX_HORAS) + ' horas.');
  if AManter < 0 then
    raise EBackup.Create('A retenção não pode ser negativa (0 = manter todos).');
  if AManter > MANTER_MAX then
    raise EBackup.Create('A retenção deve ser de no máximo ' +
      IntToStr(MANTER_MAX) + ' backups (0 = manter todos).');

  FConfig.Gravar(CHAVE_PASTA, LPasta,
    'Pasta de destino dos backups (vazio = Backups na raiz)');
  if AAutomatico then
    FConfig.Gravar(CHAVE_AUTOMATICO, 'S',
      'Backup automático enquanto o ERP estiver aberto')
  else
    FConfig.Gravar(CHAVE_AUTOMATICO, 'N',
      'Backup automático enquanto o ERP estiver aberto');
  FConfig.Gravar(CHAVE_INTERVALO, IntToStr(AIntervaloHoras),
    'Intervalo entre backups automáticos (horas)');
  FConfig.Gravar(CHAVE_MANTER, IntToStr(AManter),
    'Quantidade de backups a manter (0 = todos)');
end;

class function TBackupService.FormatarTamanho(ABytes: Int64): string;
begin
  if ABytes >= Int64(1024) * 1024 * 1024 then
    Result := FormatFloat('0.00', ABytes / (1024 * 1024 * 1024)) + ' GB'
  else if ABytes >= 1024 * 1024 then
    Result := FormatFloat('0.00', ABytes / (1024 * 1024)) + ' MB'
  else if ABytes >= 1024 then
    Result := FormatFloat('0.0', ABytes / 1024) + ' KB'
  else
    Result := IntToStr(ABytes) + ' bytes';
end;

end.

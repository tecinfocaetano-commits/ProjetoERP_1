unit uBackupTest;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Testes do backup/restauração pela aplicação (F15)
  ------------------------------------------------------------
  Cobre:
    - configuração BACKUP_* (salvar/ler/padrões/validações);
    - agendamento (PrecisaBackupAutomatico) com intervalo em horas;
    - execução real do gbak (-b -g), padrão do nome, lista, sufixo
      no mesmo segundo e auditoria em LOG_SISTEMA;
    - restauração real (-c) para novo arquivo .fdb, abertura do
      banco restaurado e auditoria RESTAURACAO;
    - segurança da restauração: nunca sobre o banco em uso, backup
      inexistente, destino existente sem forçar e com forçar;
    - retenção BACKUP_MANTER (apaga os mais antigos) e 0 = manter
      todos;
    - recusa de backup/restauração com banco em host remoto.
  Os arquivos de teste ficam em %TEMP%\erp2026_backup_test e são
  apagados; CONFIGURACAO e LOG_SISTEMA são restaurados ao final.
  ============================================================ }

interface

uses
  Classes, SysUtils, uAssert, uConexao, uSessao, uBackupService;

type
  TBackupTest = class
  public
    class procedure RunAllTests(ASuite: TTestSuite);
  end;

implementation

uses
  DB, SQLDB, IBConnection, DateUtils, uConfiguracaoService;

type
  TConfigSalva = record
    Chave: string;
    Valor: string;
    Descricao: string;
    EmpresaId: Int64;
    TemEmpresa: Boolean;
  end;

const
  PASTA_TESTE = 'erp2026_backup_test';
  CHAVE_PASTA = 'BACKUP_PASTA';
  CHAVE_AUTO = 'BACKUP_AUTOMATICO';
  CHAVE_INTERVALO = 'BACKUP_INTERVALO_HORAS';
  CHAVE_MANTER = 'BACKUP_MANTER';
  CHAVE_ULTIMO = 'BACKUP_ULTIMO';
  FORMATO_DATA_HORA = 'yyyy-mm-dd hh:nn:ss';

function PastaBase: string;
begin
  Result := IncludeTrailingPathDelimiter(GetTempDir) + PASTA_TESTE;
end;

function PastaTeste(const ANome: string): string;
begin
  Result := IncludeTrailingPathDelimiter(PastaBase) + ANome;
end;

procedure LimparPasta(const ADir: string);
var
  LBusca: TSearchRec;
begin
  if DirectoryExists(ADir) then
  begin
    if FindFirst(IncludeTrailingPathDelimiter(ADir) + '*', faAnyFile,
      LBusca) = 0 then
    begin
      repeat
        if (LBusca.Name <> '.') and (LBusca.Name <> '..') and
           ((LBusca.Attr and faDirectory) = 0) then
          DeleteFile(IncludeTrailingPathDelimiter(ADir) + LBusca.Name);
      until FindNext(LBusca) <> 0;
      FindClose(LBusca);
    end;
    RemoveDir(ADir);
  end;
end;

function TamanhoDoArquivo(const ACaminho: string): Int64;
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

procedure CriarArquivo(const ACaminho, AConteudo: string);
var
  LTexto: TStringList;
begin
  ForceDirectories(ExtractFileDir(ACaminho));
  LTexto := TStringList.Create;
  try
    LTexto.Text := AConteudo;
    LTexto.SaveToFile(ACaminho);
  finally
    LTexto.Free;
  end;
end;

function LerArquivo(const ACaminho: string): string;
var
  LTexto: TStringList;
begin
  LTexto := TStringList.Create;
  try
    LTexto.LoadFromFile(ACaminho);
    Result := LTexto.Text;
  finally
    LTexto.Free;
  end;
end;

class procedure TBackupTest.RunAllTests(ASuite: TTestSuite);
var
  LConexao: TConexao;
  LSessao: TSessao;
  LQuery: TSQLQuery;
  LTopoLog: Int64;
  LSalvos: array of TConfigSalva;

  function TopoDoLog: Int64;
  begin
    Result := 0;
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT FIRST 1 ID FROM LOG_SISTEMA ORDER BY ID DESC';
    LQuery.Open;
    if not LQuery.IsEmpty then
      Result := LQuery.FieldByName('ID').AsLargeInt;
    LQuery.Close;
  end;

  procedure SalvarConfigAtual;
  var
    LI: Integer;
  begin
    SetLength(LSalvos, 0);
    LQuery.Close;
    LQuery.SQL.Text :=
      'SELECT CHAVE, VALOR, DESCRICAO, EMPRESA_ID FROM CONFIGURACAO ' +
      'WHERE CHAVE STARTING WITH ''BACKUP_'' ' +
      'AND (EMPRESA_ID = :EMP OR EMPRESA_ID IS NULL) ORDER BY ID';
    LQuery.ParamByName('EMP').AsLargeInt := LSessao.EmpresaId;
    LQuery.Open;
    while not LQuery.EOF do
    begin
      LI := Length(LSalvos);
      SetLength(LSalvos, LI + 1);
      LSalvos[LI].Chave := LQuery.FieldByName('CHAVE').AsString;
      LSalvos[LI].Valor := LQuery.FieldByName('VALOR').AsString;
      LSalvos[LI].Descricao := LQuery.FieldByName('DESCRICAO').AsString;
      LSalvos[LI].TemEmpresa :=
        not LQuery.FieldByName('EMPRESA_ID').IsNull;
      if LSalvos[LI].TemEmpresa then
        LSalvos[LI].EmpresaId :=
          LQuery.FieldByName('EMPRESA_ID').AsLargeInt
      else
        LSalvos[LI].EmpresaId := 0;
      LQuery.Next;
    end;
    LQuery.Close;
  end;

  procedure RestaurarConfigAtual;
  var
    LI: Integer;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'DELETE FROM CONFIGURACAO WHERE CHAVE STARTING WITH ''BACKUP_'' ' +
      'AND (EMPRESA_ID = :EMP OR EMPRESA_ID IS NULL)';
    LQuery.ParamByName('EMP').AsLargeInt := LSessao.EmpresaId;
    LQuery.ExecSQL;

    for LI := 0 to High(LSalvos) do
    begin
      LQuery.Close;
      if LSalvos[LI].TemEmpresa then
      begin
        LQuery.SQL.Text :=
          'INSERT INTO CONFIGURACAO (EMPRESA_ID, CHAVE, VALOR, DESCRICAO) ' +
          'VALUES (:EMP, :CHAVE, :VALOR, :DESCR)';
        LQuery.ParamByName('EMP').AsLargeInt := LSalvos[LI].EmpresaId;
      end
      else
      begin
        LQuery.SQL.Text :=
          'INSERT INTO CONFIGURACAO (EMPRESA_ID, CHAVE, VALOR, DESCRICAO) ' +
          'VALUES (NULL, :CHAVE, :VALOR, :DESCR)';
      end;
      LQuery.ParamByName('CHAVE').AsString := LSalvos[LI].Chave;
      LQuery.ParamByName('VALOR').AsString := LSalvos[LI].Valor;
      LQuery.ParamByName('DESCR').AsString := LSalvos[LI].Descricao;
      LQuery.ExecSQL;
    end;
    LConexao.Confirmar;
  end;

  procedure LimparLogDeTeste;
  begin
    LQuery.Close;
    LQuery.SQL.Text :=
      'DELETE FROM LOG_SISTEMA WHERE ID > :ID ' +
      'AND TABELA IN (''BACKUP'', ''CONFIGURACAO'')';
    LQuery.ParamByName('ID').AsLargeInt := LTopoLog;
    LQuery.ExecSQL;
    LConexao.Confirmar;
  end;

  { Configuração BACKUP_*: round-trip, validações e padrões. }
  procedure TestBackupConfiguracaoSalvarELer;
  var
    LService: TBackupService;
    LConfig: TConfiguracaoService;
    LDir, LPastaLonga: string;
    LRecusou: Boolean;
  begin
    LDir := PastaTeste('cfg');
    LService := TBackupService.Create;
    LConfig := TConfiguracaoService.Create;
    try
      LService.SalvarConfiguracao(LDir, True, 6, 3);
      AssertEquals(LDir, LService.PastaBackup,
        'a pasta configurada deve ser lida de volta');
      AssertTrue(LService.BackupsAutomaticoAtivo,
        'BACKUP_AUTOMATICO=S deve deixar o agendamento ativo');
      AssertEquals('6', IntToStr(LService.IntervaloHoras),
        'intervalo deve ser lido de volta');
      AssertEquals('3', IntToStr(LService.ManterUltimos),
        'retenção deve ser lida de volta');

      LRecusou := False;
      try
        LService.SalvarConfiguracao(LDir, False, 0, 0);
      except
        on E: EBackup do LRecusou := True;
      end;
      AssertTrue(LRecusou, 'intervalo 0 deve ser recusado');

      LRecusou := False;
      try
        LService.SalvarConfiguracao(LDir, False, 721, 0);
      except
        on E: EBackup do LRecusou := True;
      end;
      AssertTrue(LRecusou, 'intervalo acima de 720 deve ser recusado');

      LRecusou := False;
      try
        LService.SalvarConfiguracao(LDir, False, 24, -1);
      except
        on E: EBackup do LRecusou := True;
      end;
      AssertTrue(LRecusou, 'retenção negativa deve ser recusada');

      LRecusou := False;
      try
        LService.SalvarConfiguracao(LDir, False, 24, 1000);
      except
        on E: EBackup do LRecusou := True;
      end;
      AssertTrue(LRecusou, 'retenção acima de 999 deve ser recusada');

      LPastaLonga := StringOfChar('A', 256);
      LRecusou := False;
      try
        LService.SalvarConfiguracao(LPastaLonga, False, 24, 0);
      except
        on E: EBackup do LRecusou := True;
      end;
      AssertTrue(LRecusou, 'pasta com mais de 255 caracteres deve ser recusada');

      { sem chaves gravadas, valem os padrões seguros }
      LConfig.Gravar(CHAVE_PASTA, '', '');
      LConfig.Gravar(CHAVE_AUTO, '', '');
      LConfig.Gravar(CHAVE_INTERVALO, '', '');
      LConfig.Gravar(CHAVE_MANTER, '', '');
      LConfig.Gravar(CHAVE_ULTIMO, '', '');

      AssertEquals(ExcludeTrailingPathDelimiter(LService.PastaBackupPadrao),
        ExcludeTrailingPathDelimiter(LService.PastaBackup),
        'sem configuração, a pasta padrão é Backups na raiz');
      AssertFalse(LService.BackupsAutomaticoAtivo,
        'sem configuração, o backup automático fica desligado');
      AssertEquals('24', IntToStr(LService.IntervaloHoras),
        'intervalo padrão deve ser 24 h');
      AssertEquals('0', IntToStr(LService.ManterUltimos),
        'retenção padrão deve ser 0 (manter todos)');

      ASuite.AddResult('TestBackupConfiguracaoSalvarELer', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestBackupConfiguracaoSalvarELer', False, E.Message);
    end;
    LConfig.Free;
    LService.Free;
  end;

  { Agendamento: automático desligado, sem último backup, intervalo. }
  procedure TestBackupAgendamentoPrecisa;
  var
    LService: TBackupService;
    LConfig: TConfiguracaoService;
    LDir: string;
    LBase: TDateTime;
  begin
    LDir := PastaTeste('sched');
    LService := TBackupService.Create;
    LConfig := TConfiguracaoService.Create;
    try
      LBase := EncodeDate(2026, 12, 17) + EncodeTime(10, 0, 0, 0);

      LService.SalvarConfiguracao(LDir, False, 2, 0);
      LConfig.Gravar(CHAVE_ULTIMO, '', '');
      AssertFalse(LService.PrecisaBackupAutomatico(LBase),
        'com automático desligado nunca precisa');

      LService.SalvarConfiguracao(LDir, True, 2, 0);
      AssertTrue(LService.PrecisaBackupAutomatico(LBase),
        'automático ligado sem último backup precisa');

      LConfig.Gravar(CHAVE_ULTIMO,
        FormatDateTime(FORMATO_DATA_HORA, LBase), 'último backup do teste');
      AssertTrue(LService.UltimoBackup > 0,
        'BACKUP_ULTIMO deve ser lido como data/hora');
      AssertFalse(LService.PrecisaBackupAutomatico(IncHour(LBase, 1)),
        '1 h depois ainda não venceu (intervalo de 2 h)');
      AssertTrue(LService.PrecisaBackupAutomatico(IncHour(LBase, 2)),
        '2 h depois o backup está vencido');
      AssertTrue(LService.PrecisaBackupAutomatico(IncHour(LBase, 7)),
        'muito depois do intervalo também está vencido');

      LService.SalvarConfiguracao(LDir, False, 2, 0);
      AssertFalse(LService.PrecisaBackupAutomatico(IncHour(LBase, 7)),
        'desligar novamente impede o agendamento');

      ASuite.AddResult('TestBackupAgendamentoPrecisa', True, '');
    except
      on E: Exception do
        ASuite.AddResult('TestBackupAgendamentoPrecisa', False, E.Message);
    end;
    LConfig.Free;
    LService.Free;
  end;

  { Backup real via gbak: nome, conteúdo, lista, sufixo e auditoria. }
  procedure TestBackupExecutarGeraArquivoEAuditoria;
  var
    LService: TBackupService;
    LDir, LArquivo, LArquivo2, LNome: string;
    LQuando: TDateTime;
    LItens: TBackupItens;
  begin
    LDir := PastaTeste('exec');
    LimparPasta(LDir);
    try
      LService := TBackupService.Create;
      try
        LService.SalvarConfiguracao(LDir, False, 24, 0);
        LQuando := EncodeDate(2026, 12, 17) + EncodeTime(11, 22, 33, 0);
        LArquivo := LService.ExecutarBackup(LQuando);
        LNome := ExtractFileName(LArquivo);
        AssertEquals('DADOS_20261217_112233.fbk', LNome,
          'nome do backup deve seguir o padrão do .bat');
        AssertTrue(FileExists(LArquivo), 'o arquivo .fbk deve existir');
        AssertTrue(TamanhoDoArquivo(LArquivo) > 0,
          'o backup não pode ser vazio');
        AssertEquals('2026-12-17 11:22:33',
          FormatDateTime(FORMATO_DATA_HORA, LService.UltimoBackup),
          'BACKUP_ULTIMO deve registrar a data do backup');

        LItens := LService.ListarBackups;
        AssertEquals('1', IntToStr(Length(LItens)),
          'ListarBackups deve devolver o backup gerado');
        AssertEquals(LArquivo, LItens[0].Caminho,
          'o caminho listado deve ser o arquivo gerado');
        AssertTrue(LItens[0].Tamanho > 0, 'o tamanho listado deve ser > 0');
        AssertTrue(LItens[0].DataHora > 0, 'a data listada deve ser válida');

        LQuery.Close;
        LQuery.SQL.Text :=
          'SELECT COUNT(*) FROM LOG_SISTEMA WHERE ID > :ID ' +
          'AND TABELA = ''BACKUP'' AND OPERACAO = ''BACKUP'' ' +
          'AND DADOS_NOVOS CONTAINING :ARQ';
        LQuery.ParamByName('ID').AsLargeInt := LTopoLog;
        LQuery.ParamByName('ARQ').AsString := LNome;
        LQuery.Open;
        AssertTrue(LQuery.Fields[0].AsInteger >= 1,
          'auditoria BACKUP/BACKUP deve ser gravada');
        LQuery.Close;

        { mesmo segundo: gera _1.fbk e não sobrescreve o primeiro }
        LArquivo2 := LService.ExecutarBackup(LQuando);
        AssertTrue(LArquivo2 <> LArquivo,
          'backup no mesmo segundo deve gerar outro arquivo');
        AssertTrue(FileExists(LArquivo), 'o primeiro backup deve permanecer');
        AssertEquals('DADOS_20261217_112233_1.fbk',
          ExtractFileName(LArquivo2),
          'o segundo backup do mesmo segundo recebe sufixo _1');
        LItens := LService.ListarBackups;
        AssertEquals('2', IntToStr(Length(LItens)),
          'ListarBackups deve trazer os dois backups');

        ASuite.AddResult('TestBackupExecutarGeraArquivoEAuditoria', True, '');
      finally
        LService.Free;
      end;
    except
      on E: Exception do
        ASuite.AddResult('TestBackupExecutarGeraArquivoEAuditoria', False,
          E.Message);
    end;
    LimparPasta(LDir);
  end;

  { Restauração real: gera novo .fdb, abre o banco e audita. }
  procedure TestBackupRestaurarParaNovoBanco;
  var
    LService: TBackupService;
    LDir, LBackup, LDestino, LRestaurado: string;
    LConn: TIBConnection;
    LTrans: TSQLTransaction;
    LCheck: TSQLQuery;
    LQtd: Integer;
  begin
    LDir := PastaTeste('rest');
    LimparPasta(LDir);
    try
      LService := TBackupService.Create;
      try
        LService.SalvarConfiguracao(LDir, False, 24, 0);
        LBackup := LService.ExecutarBackup(
          EncodeDate(2026, 1, 2) + EncodeTime(3, 4, 5, 0));
        LDestino := IncludeTrailingPathDelimiter(LDir) + 'restaurado.fdb';
        LRestaurado := LService.Restaurar(LBackup, LDestino);
        AssertEquals(ExpandFileName(LDestino), LRestaurado,
          'Restaurar deve devolver o destino informado');
        AssertTrue(FileExists(LRestaurado), 'o banco restaurado deve existir');
        AssertTrue(TamanhoDoArquivo(LRestaurado) > 0,
          'o banco restaurado não pode ser vazio');

        LConn := TIBConnection.Create(nil);
        LTrans := TSQLTransaction.Create(nil);
        LCheck := TSQLQuery.Create(nil);
        try
          LConn.DatabaseName := LRestaurado;
          LConn.UserName := LConexao.User;
          LConn.Password := LConexao.Password;
          LConn.CharSet := 'UTF8';
          LConn.LoginPrompt := False;
          LTrans.DataBase := LConn;
          LConn.Transaction := LTrans;
          LConn.Connected := True;
          LCheck.DataBase := LConn;
          LCheck.Transaction := LTrans;
          LCheck.SQL.Text :=
            'SELECT COUNT(*) FROM PERMISSAO WHERE GRUPO_ID = 1 ' +
            'AND MODULO = ''SISTEMA'' AND TELA = ''BACKUP''';
          LTrans.StartTransaction;
          LCheck.Open;
          LQtd := LCheck.Fields[0].AsInteger;
          LCheck.Close;
          LTrans.Commit;
          AssertEquals('1', IntToStr(LQtd),
            'o banco restaurado deve conter o seed de SISTEMA/BACKUP');
          LConn.Connected := False;
        finally
          LCheck.Free;
          LTrans.Free;
          LConn.Free;
        end;

        LQuery.Close;
        LQuery.SQL.Text :=
          'SELECT COUNT(*) FROM LOG_SISTEMA WHERE ID > :ID ' +
          'AND TABELA = ''BACKUP'' AND OPERACAO = ''RESTAURACAO'' ' +
          'AND DADOS_NOVOS CONTAINING :DEST';
        LQuery.ParamByName('ID').AsLargeInt := LTopoLog;
        LQuery.ParamByName('DEST').AsString := 'restaurado.fdb';
        LQuery.Open;
        AssertTrue(LQuery.Fields[0].AsInteger >= 1,
          'auditoria BACKUP/RESTAURACAO deve ser gravada');
        LQuery.Close;

        ASuite.AddResult('TestBackupRestaurarParaNovoBanco', True, '');
      finally
        LService.Free;
      end;
    except
      on E: Exception do
        ASuite.AddResult('TestBackupRestaurarParaNovoBanco', False, E.Message);
    end;
    LimparPasta(LDir);
  end;

  { Segurança: banco em uso, backup inexistente, destino existente. }
  procedure TestBackupRestauracaoSegura;
  var
    LService: TBackupService;
    LDir, LBackup, LDestino, LRestaurado: string;
    LRecusou: Boolean;
  begin
    LDir := PastaTeste('safe');
    LimparPasta(LDir);
    try
      LService := TBackupService.Create;
      try
        LService.SalvarConfiguracao(LDir, False, 24, 0);
        LBackup := LService.ExecutarBackup(
          EncodeDate(2026, 1, 3) + EncodeTime(4, 5, 6, 0));

        { 1) nunca restaurar sobre o banco em uso, mesmo com forçar }
        LRecusou := False;
        try
          LService.Restaurar(LBackup, LService.BancoEmUso, True);
        except
          on E: EBackup do
            LRecusou := Pos('banco em uso', LowerCase(E.Message)) > 0;
        end;
        AssertTrue(LRecusou,
          'restaurar sobre o banco em uso deve ser recusado');

        { 2) backup inexistente }
        LRecusou := False;
        try
          LService.Restaurar(
            IncludeTrailingPathDelimiter(LDir) + 'nao_existe.fbk',
            IncludeTrailingPathDelimiter(LDir) + 'x.fdb');
        except
          on E: EBackup do LRecusou := True;
        end;
        AssertTrue(LRecusou, 'backup inexistente deve ser recusado');

        { 3) destino existente sem forçar: recusa e preserva o arquivo }
        LDestino := IncludeTrailingPathDelimiter(LDir) + 'existente.fdb';
        CriarArquivo(LDestino, 'CONTEUDO ORIGINAL');
        LRecusou := False;
        try
          LService.Restaurar(LBackup, LDestino, False);
        except
          on E: EBackup do
            LRecusou := Pos('destino', LowerCase(E.Message)) > 0;
        end;
        AssertTrue(LRecusou,
          'destino existente sem forçar deve ser recusado');
        AssertTrue(Pos('CONTEUDO ORIGINAL', LerArquivo(LDestino)) > 0,
          'o arquivo existente não pode ser apagado sem forçar');

        { 4) com forçar: sobrescreve com o banco restaurado }
        LRestaurado := LService.Restaurar(LBackup, LDestino, True);
        AssertEquals(ExpandFileName(LDestino), LRestaurado,
          'com forçar deve devolver o destino');
        AssertTrue(TamanhoDoArquivo(LDestino) > 1024,
          'com forçar o destino deve conter o banco restaurado');

        ASuite.AddResult('TestBackupRestauracaoSegura', True, '');
      finally
        LService.Free;
      end;
    except
      on E: Exception do
        ASuite.AddResult('TestBackupRestauracaoSegura', False, E.Message);
    end;
    LimparPasta(LDir);
  end;

  { Retenção: BACKUP_MANTER > 0 apaga os mais antigos; 0 mantém todos. }
  procedure TestBackupRetencao;
  var
    LService: TBackupService;
    LDir, LArquivo1, LArquivo2, LArquivo3: string;
    LItens: TBackupItens;
  begin
    LDir := PastaTeste('ret');
    LimparPasta(LDir);
    try
      LService := TBackupService.Create;
      try
        ForceDirectories(LDir);
        CriarArquivo(IncludeTrailingPathDelimiter(LDir) +
          'DADOS_20260101_010101.fbk', 'antigo 1');
        CriarArquivo(IncludeTrailingPathDelimiter(LDir) +
          'DADOS_20260102_010101.fbk', 'antigo 2');

        LService.SalvarConfiguracao(LDir, False, 24, 2);
        LArquivo1 := LService.ExecutarBackup(
          EncodeDate(2026, 2, 1) + EncodeTime(1, 0, 0, 0));
        LItens := LService.ListarBackups;
        AssertEquals('2', IntToStr(Length(LItens)),
          'com manter=2 devem sobrar 2 backups');
        AssertFalse(FileExists(IncludeTrailingPathDelimiter(LDir) +
          'DADOS_20260101_010101.fbk'),
          'o backup mais antigo deve ser apagado');
        AssertTrue(FileExists(LArquivo1), 'o backup novo deve existir');

        LArquivo2 := LService.ExecutarBackup(
          EncodeDate(2026, 2, 1) + EncodeTime(2, 0, 0, 0));
        LItens := LService.ListarBackups;
        AssertEquals('2', IntToStr(Length(LItens)),
          'novo backup com manter=2 continua deixando 2');
        AssertFalse(FileExists(IncludeTrailingPathDelimiter(LDir) +
          'DADOS_20260102_010101.fbk'),
          'o segundo mais antigo deve ser apagado');
        AssertTrue(FileExists(LArquivo1) and FileExists(LArquivo2),
          'os dois backups mais novos devem permanecer');

        { manter=0 desliga a retenção (mantém todos) }
        LService.SalvarConfiguracao(LDir, False, 24, 0);
        CriarArquivo(IncludeTrailingPathDelimiter(LDir) +
          'DADOS_20250101_000000.fbk', 'dummy antigo');
        LArquivo3 := LService.ExecutarBackup(
          EncodeDate(2026, 2, 1) + EncodeTime(3, 0, 0, 0));
        AssertTrue(FileExists(IncludeTrailingPathDelimiter(LDir) +
          'DADOS_20250101_000000.fbk'),
          'manter=0 não pode apagar nenhum backup');
        AssertTrue(FileExists(LArquivo3),
          'o terceiro backup real deve existir');
        LItens := LService.ListarBackups;
        AssertEquals('4', IntToStr(Length(LItens)),
          'manter=0 deve conservar todos os backups');

        ASuite.AddResult('TestBackupRetencao', True, '');
      finally
        LService.Free;
      end;
    except
      on E: Exception do
        ASuite.AddResult('TestBackupRetencao', False, E.Message);
    end;
    LimparPasta(LDir);
  end;

  { Banco em host remoto: backup/restauração pela app são recusados. }
  procedure TestBackupRecusaHostRemoto;
  var
    LService: TBackupService;
    LHostAntes: string;
    LRecusou: Boolean;
  begin
    LHostAntes := LConexao.Host;
    LService := nil;
    try
      LService := TBackupService.Create;
      try
        LConexao.Host := '192.168.0.10';
        LRecusou := False;
        try
          LService.ExecutarBackup(Now);
        except
          on E: EBackup do
            LRecusou := Pos('local', LowerCase(E.Message)) > 0;
        end;
        AssertTrue(LRecusou,
          'backup pela aplicação deve exigir banco local');
        ASuite.AddResult('TestBackupRecusaHostRemoto', True, '');
      finally
        LConexao.Host := LHostAntes;
      end;
    except
      on E: Exception do
        ASuite.AddResult('TestBackupRecusaHostRemoto', False, E.Message);
    end;
    LService.Free;
  end;

begin
  LConexao := TConexao.GetInstance;
  LSessao := TSessao.GetInstance;
  LQuery := TSQLQuery.Create(nil);
  try
    LQuery.DataBase := LConexao.Connection;
    LQuery.Transaction := LConexao.Transaction;

    WriteLn('========================================');
    WriteLn('EXECUTANDO TESTES DE BACKUP E RESTAURACAO');
    WriteLn('========================================');

    LTopoLog := TopoDoLog;
    SalvarConfigAtual;
    LimparPasta(PastaBase);
    try
      TestBackupConfiguracaoSalvarELer;
      TestBackupAgendamentoPrecisa;
      TestBackupExecutarGeraArquivoEAuditoria;
      TestBackupRestaurarParaNovoBanco;
      TestBackupRestauracaoSegura;
      TestBackupRetencao;
      TestBackupRecusaHostRemoto;
    finally
      try
        RestaurarConfigAtual;
      except
        { não derruba a suíte }
      end;
      try
        LimparLogDeTeste;
      except
        { não derruba a suíte }
      end;
      LimparPasta(PastaBase);
    end;
  finally
    LQuery.Free;
  end;
end;

end.

program ERP2026;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Programa Principal
  Descrição: Aplicação ERP Desktop Completa (Fases 1-9)
  IDE: Lazarus
  Banco: Firebird 5
  ============================================================ }

uses
  {$IFDEF UNIX}
  cthreads,
  {$ENDIF}
  {$IFDEF MSWINDOWS}
  Windows,
  {$ENDIF}
  Interfaces, // this includes the LCL widgetset
  Forms, Controls, Classes, SysUtils, SQLDB,
  // Config
  uConexao,
  uIniServidor,
  uFrmConfigServidor,
  uSessao,
  // Models
  uModelBase,
  uEmpresa,
  uUsuario,
  uGrupo,
  uPessoa,
  uProduto,
  uCategoria,
  uUnidade,
  uEstoque,
  uPedidoVenda,
  uPedidoStatus,
  uMapaProducaoStatus,
  uPais,
  uEstado,
  uCidade,
  uGrade,
  uCondicaoPagamento,
  uFormaPagamento,
  // Models - fase 1 redesenho (suprimentos/fiscal/financeiro)
  uProdutoFiscal,
  uMaterial,
  uCor,
  // Repositories
  uRepositoryBase,
  // Services
  uServiceBase,
  uPessoaService,
  uMovimentoFinanceiroService,
  uInventarioService,
  uKardexService,
  uProdutoFiscalService,
  uMaterialService,
  uCorService,
  uPaisService,
  uEstadoService,
  uCidadeService,
  uGradeService,
  uEmpresaService,
  uGrupoService,
  uUnidadeService,
  uCondicaoPagamentoService,
  uFormaPagamentoService,
  uAssistenteIAService, uBackupService,
  uACBrHelper,
  // Utils
  uValidacoes,
  uTraducao,
  // Views - Fase 2
  uFrmLogin,
  uFrmPrincipal,
  uFrmCadastroBase,
  uFrmPessoas,
  uFrmProdutos,
  uFrmCategorias,
  uFrmUsuarios,
  // Views - fase 1 (redesenho): cadastros novos
  uFrmProdutoFiscal,
  uFrmMaterial,
  uFrmMovimentoFinanceiro,
  uFrmCompras,
  uFrmPais,
  uFrmEstado,
  uFrmCidade,
  uFrmEmpresa,
  uFrmGrupo,
  uFrmUnidade,
  uFrmCondicaoPagamento,
  uFrmFormaPagamento,
  uFrmGrade,
  uFrmGradeQuantidades,
  uFrmMapearProdutoXML,
  // Views - Fase 3
  uFrmMovEstoque,
  uFrmKardex,
  uFrmInventario,
  // Views - Fase 4
  uFrmPedidoVenda,
  uFrmListaPedidos,
  uFrmMapaProducao,
  uFrmBipagem,
  // Views - Produção Fase 5
  uFrmFichaTecnica,
  uFrmConsumoMaterial,
  uFrmOrcamento,
  // Views - Fase 5
  uFrmPDV,
  uFrmContasReceber,
  uFrmContasPagar,
  // Views - Fase 6
  uFrmNFe,
  // Views - Fase 3.93: nota de serviço resumida (NFS-e)
  uFrmNotaSaidaServico,
  // Views - Fase 9
  uFrmCopiloto, uAssistenteWidget, uFrmIAConhecimento,
  // Views - telas de administração (menu Sistema / Financeiro / Relatórios)
  uFrmCaixa,
  uFrmConfiguracoes,
  uFrmPermissoes,
  uFrmBackup,
  uFrmCentralRelatorios;

{$R *.res}

{ Validação local da NF-e/NFC-e (sem SEFAZ):
    ERP2026.exe --validar-nfe=<id do pedido|todos> [--cert=<pfx>] [--senha=<senha>]
    ERP2026.exe --validar-nfce=<id do pedido|todos> [--cert=<pfx>] [--senha=<senha>]
      [--idcsc=<id>] [--csc=<csc>]
  Monta o XML e valida contra os schemas. Com um certificado (mesmo
  autoassinado de teste) a nota é assinada e o XML completo é validado;
  sem certificado apenas os dados fiscais são conferidos. O resultado
  vai para bin\nfe\validacao_<id>.txt (NF-e) ou validacao_nfce_<id>.txt
  (NFC-e). Nada é enviado à SEFAZ.
  O certificado e a senha também podem vir das variáveis de ambiente
  ERP_NFE_CERT e ERP_NFE_SENHA. Na NFC-e, IdCSC/CSC podem vir de
  --idcsc/--csc ou ERP_NFCE_ID_CSC/ERP_NFCE_CSC; sem eles, a validação
  local usa ID-TESTE/CSC-TESTE apenas em memória.

  Reimpressão do DANFE/cupom (off-line, a partir do XML autorizado):
    ERP2026.exe --danfe=<chave de 44 dígitos> }
function ParametroOuAmbiente(const APrefixo, AVariavel: string): string;
var
  LIndice: Integer;
begin
  for LIndice := 1 to ParamCount do
    if Pos(APrefixo, ParamStr(LIndice)) = 1 then
      Exit(Copy(ParamStr(LIndice), Length(APrefixo) + 1, MaxInt));

  Result := GetEnvironmentVariable(AVariavel);
end;

{ Encerra o processo devolvendo o código ao shell. No Windows, o Halt
  da LCL pode terminar com 217 (exceção não tratada na finalização),
  mesmo quando a validação deu certo; por isso usamos ExitProcess. }
procedure Finalizar(const ACodigo: Integer);
begin
{$IFDEF MSWINDOWS}
  ExitProcess(ACodigo);
{$ELSE}
  ExitCode := ACodigo;
  Halt;
{$ENDIF}
end;

{ Em aplicativo GUI o stdout pode não existir; uma falha no WriteLn
  não pode impedir o encerramento com o código correto. }
procedure EscreverConsole(const ATexto: string);
begin
  try
    WriteLn(ATexto);
  except
  end;
end;

function NomeModeloFiscal(AModelo: Integer): string;
begin
  if AModelo = 65 then
    Result := 'NFC-e'
  else
    Result := 'NF-e';
end;

function NomeValidacaoFiscal(AModelo: Integer; AId: Int64;
  ATodos: Boolean): string;
begin
  if AModelo = 65 then
    Result := 'validacao_nfce_'
  else
    Result := 'validacao_';
  if ATodos then
    Result := Result + 'todos.txt'
  else
    Result := Result + IntToStr(AId) + '.txt';
end;

{ Valida todos os pedidos da empresa e grava um relatório único.
  Cada pedido é validado isoladamente: um erro não interrompe os
  demais. AModelo: 55 = NF-e, 65 = NFC-e. }
procedure ValidarTodosFiscais(const ABase: string; AHelper: TACBrHelper;
  AModelo: Integer; out AOk: Boolean; out AErro: string);
var
  LQuery: TSQLQuery;
  LIds, LRelatorio: TStringList;
  LIndice, LOkCount, LErroCount: Integer;
  LId: Int64;
  LNumero: string;
  LDados: TACBrDadosNFe;
  LCaminho: string;
begin
  AOk := False;
  AErro := '';
  LCaminho := ABase + 'nfe' + PathDelim +
    NomeValidacaoFiscal(AModelo, 0, True);

  LQuery := TSQLQuery.Create(nil);
  LIds := TStringList.Create;
  LRelatorio := TStringList.Create;
  try
    LQuery.DataBase := TConexao.GetInstance.Connection;
    LQuery.Transaction := TConexao.GetInstance.Transaction;
    LQuery.SQL.Text :=
      'SELECT ID, NUMERO FROM PEDIDO_VENDA WHERE EMPRESA_ID = :EMP ' +
      'ORDER BY ID';
    LQuery.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
    LQuery.Open;
    while not LQuery.EOF do
    begin
      LIds.Add(IntToStr(LQuery.FieldByName('ID').AsLargeInt) + '=' +
        LQuery.FieldByName('NUMERO').AsString);
      LQuery.Next;
    end;
    LQuery.Close;

    LRelatorio.Add('VALIDACAO DA ' + NomeModeloFiscal(AModelo) +
      ' - TODOS OS PEDIDOS');
    LRelatorio.Add('Empresa: ' + IntToStr(TSessao.GetInstance.EmpresaId));
    LRelatorio.Add('Data: ' + FormatDateTime('dd/mm/yyyy hh:nn:ss', Now));
    LRelatorio.Add('');

    LOkCount := 0;
    LErroCount := 0;
    for LIndice := 0 to LIds.Count - 1 do
    begin
      LId := StrToInt64Def(
        Copy(LIds[LIndice], 1, Pos('=', LIds[LIndice]) - 1), 0);
      LNumero := Copy(LIds[LIndice], Pos('=', LIds[LIndice]) + 1, MaxInt);
      try
        if AModelo = 65 then
          LDados := AHelper.ValidarNFCe(LId)
        else
          LDados := AHelper.ValidarNFe(LId);
        Inc(LOkCount);
        LRelatorio.Add(Format(
          'Pedido %d (%s): OK - Numero=%d Serie=%d Chave=%s',
          [LId, LNumero, LDados.Numero, LDados.Serie, LDados.ChaveAcesso]));
      except
        on E: Exception do
        begin
          Inc(LErroCount);
          LRelatorio.Add(Format('Pedido %d (%s): ERRO - %s',
            [LId, LNumero, E.Message]));
        end;
      end;
    end;

    LRelatorio.Add('');
    LRelatorio.Add(Format('Resumo: %d OK, %d ERRO', [LOkCount, LErroCount]));
    LRelatorio.SaveToFile(LCaminho);

    AOk := LErroCount = 0;
    if not AOk then
      AErro := Format('%d pedido(s) com erro; veja %s',
        [LErroCount, LCaminho]);
  finally
    LQuery.Free;
    LIds.Free;
    LRelatorio.Free;
  end;
end;

procedure ValidarFiscalPorLinhaDeComando(const AArg: string);
var
  LPrefixo, LValor, LModeloNome, LUso: string;
  LModelo: Integer;
  LId: Int64;
  LTodos: Boolean;
  LHelper: TACBrHelper;
  LDados: TACBrDadosNFe;
  LArquivo: TextFile;
  LCaminho, LBase, LErro: string;
  LOk: Boolean;
begin
  if Pos('--validar-nfce=', AArg) = 1 then
  begin
    LPrefixo := '--validar-nfce=';
    LModelo := 65;
    LUso := 'Uso: ERP2026.exe --validar-nfce=<id do pedido|todos> ' +
      '[--cert=<pfx>] [--senha=<senha>] [--idcsc=<id>] [--csc=<csc>]';
  end
  else
  begin
    LPrefixo := '--validar-nfe=';
    LModelo := 55;
    LUso := 'Uso: ERP2026.exe --validar-nfe=<id do pedido|todos> ' +
      '[--cert=<pfx>] [--senha=<senha>]';
  end;
  LValor := Copy(AArg, Length(LPrefixo) + 1, MaxInt);
  LTodos := SameText(LValor, 'todos');
  LId := 0;
  if not LTodos then
  begin
    LId := StrToInt64Def(LValor, 0);
    if LId <= 0 then
    begin
      EscreverConsole(LUso);
      Finalizar(2);
    end;
  end;

  LBase := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  ForceDirectories(LBase + 'nfe');
  LCaminho := LBase + 'nfe' + PathDelim +
    NomeValidacaoFiscal(LModelo, LId, LTodos);
  LOk := False;
  LErro := '';

  TConexao.GetInstance.Conectar;
  if LModelo = 65 then
    LModeloNome := 'Validador NFCe'
  else
    LModeloNome := 'Validador NFe';
  TSessao.GetInstance.Logar(1, 1, 1, LModeloNome, 'validador', True);
  LHelper := TACBrHelper.Create;
  try
    try
      LHelper.ModoSimulado := False;
      LHelper.CaminhoSchemas := LBase + 'schemas';
      LHelper.CaminhoSalvar := LBase + 'nfe';
      LHelper.Configurar(
        ParametroOuAmbiente('--cert=', 'ERP_NFE_CERT'),
        ParametroOuAmbiente('--senha=', 'ERP_NFE_SENHA'),
        'SP', 2);
      if LModelo = 65 then
      begin
        { CSC/IdCSC só montam o QR Code na validação local; nada é enviado
          à SEFAZ. Sem valores informados, usa fictícios em memória. }
        LHelper.IdCSC := ParametroOuAmbiente('--idcsc=', 'ERP_NFCE_ID_CSC');
        if LHelper.IdCSC = '' then
          LHelper.IdCSC := 'ID-TESTE';
        LHelper.CSC := ParametroOuAmbiente('--csc=', 'ERP_NFCE_CSC');
        if LHelper.CSC = '' then
          LHelper.CSC := 'CSC-TESTE';
      end;
      if LTodos then
        ValidarTodosFiscais(LBase, LHelper, LModelo, LOk, LErro)
      else
      begin
        if LModelo = 65 then
          LDados := LHelper.ValidarNFCe(LId)
        else
          LDados := LHelper.ValidarNFe(LId);
        LOk := True;

        AssignFile(LArquivo, LCaminho);
        Rewrite(LArquivo);
        try
          WriteLn(LArquivo, 'OK');
          WriteLn(LArquivo, 'Numero=' + IntToStr(LDados.Numero));
          WriteLn(LArquivo, 'Serie=' + IntToStr(LDados.Serie));
          WriteLn(LArquivo, 'Chave=' + LDados.ChaveAcesso);
          WriteLn(LArquivo, 'Motivo=' + LDados.Motivo);
        finally
          CloseFile(LArquivo);
        end;
      end;
    except
      on E: Exception do
      begin
        LErro := E.Message;
        AssignFile(LArquivo, LCaminho);
        Rewrite(LArquivo);
        try
          WriteLn(LArquivo, 'ERRO=' + LErro);
        finally
          CloseFile(LArquivo);
        end;
      end;
    end;
  finally
    { O resultado já foi gravado; falhas na finalização do ACBr/LCL não
      podem mudar o código de saída da validação. }
    try
      LHelper.Free;
    except
    end;
    try
      TSessao.GetInstance.Deslogar;
    except
    end;
    try
      TConexao.GetInstance.Desconectar;
    except
    end;
  end;

  if LOk then
  begin
    EscreverConsole('OK: XML valido. Veja ' + LCaminho);
    Finalizar(0);
  end
  else
  begin
    EscreverConsole('ERRO: ' + LErro);
    Finalizar(1);
  end;
end;

{ Reimpressão do DANFE (modelo 55) ou do cupom (modelo 65) em PDF a partir
  do XML autorizado já salvo em bin\nfe. Uso:
    ERP2026.exe --danfe=<chave de 44 dígitos> }
procedure GerarDANFEPorLinhaDeComando(const AArg: string);
const
  PREFIXO = '--danfe=';
var
  LChave, LArquivo, LBase, LRelatorio: string;
  LHelper: TACBrHelper;
  LTexto: TStringList;
begin
  LChave := Trim(Copy(AArg, Length(PREFIXO) + 1, MaxInt));
  if Length(LChave) <> 44 then
  begin
    EscreverConsole('Uso: ERP2026.exe --danfe=<chave de 44 digitos>');
    Finalizar(2);
  end;

  LBase := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  ForceDirectories(LBase + 'nfe');
  LRelatorio := LBase + 'nfe' + PathDelim + 'danfe_' + LChave + '.txt';
  TConexao.GetInstance.Conectar;
  TSessao.GetInstance.Logar(1, 1, 1, 'DANFE', 'danfe', True);

  LTexto := TStringList.Create;
  LHelper := TACBrHelper.Create;
  try
    try
      LHelper.ModoSimulado := False;
      LHelper.CaminhoSchemas := LBase + 'schemas';
      LHelper.CaminhoSalvar := LBase + 'nfe';
      LArquivo := LHelper.GerarDANFEPDF(LChave);
      LTexto.Add('OK: DANFE gerado em ' + LArquivo);
      LTexto.SaveToFile(LRelatorio);
      EscreverConsole(LTexto.Text);
      Finalizar(0);
    except
      on E: Exception do
      begin
        LTexto.Add('ERRO: ' + E.Message);
        LTexto.SaveToFile(LRelatorio);
        EscreverConsole(LTexto.Text);
        Finalizar(1);
      end;
    end;
  finally
    LHelper.Free;
    LTexto.Free;
  end;
end;

begin
  // Todo o sistema trata AnsiString como UTF-8 (fonte, LCL e Firebird com
  // CharSet=UTF8). Sem isto, o SQLDB converte os literais acentuados de
  // CP1252 para UTF-8 e grava "NF de saÃ­da".
  SetMultiByteConversionCodePage(CP_UTF8);
  RequireDerivedFormResource := True;
  Application.Scaled := True;
  Application.Initialize;
  AplicarIdiomaPortugues;   // diálogos do LCL em português (Sim/Não, títulos)

  // Ferramenta de diagnóstico: valida o XML da NF-e/NFC-e sem enviar à SEFAZ.
  if (ParamCount >= 1) and
     ((Pos('--validar-nfe=', ParamStr(1)) = 1) or
      (Pos('--validar-nfce=', ParamStr(1)) = 1)) then
    ValidarFiscalPorLinhaDeComando(ParamStr(1));

  // Reimpressão do DANFE/cupom a partir do XML autorizado.
  if (ParamCount >= 1) and (Pos('--danfe=', ParamStr(1)) = 1) then
    GerarDANFEPorLinhaDeComando(ParamStr(1));

  // Primeira execução: sem erp2026.ini o usuário configura onde está
  // o banco/API ANTES do login (o ini guia a conexão — CONFIGURACAO
  // fica dentro do banco e não pode guiar a primeira conexão).
  if not ServidorConfigurado then
  begin
    TfrmConfigServidor.CreateNew(Application).ShowModal;
    if not ServidorConfigurado then
    begin
      Application.Terminate;
      Halt(0);
    end;
  end;

  // Login
  Application.CreateForm(TfrmLogin, frmLogin);
  if frmLogin.ShowModal = mrOk then
  begin
    frmLogin.Free;
    // Tela principal
    Application.CreateForm(TfrmPrincipal, frmPrincipal);
    Application.Run;
  end
  else
    Application.Terminate;
end.

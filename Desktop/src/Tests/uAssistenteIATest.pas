unit uAssistenteIATest;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Testes do Assistente IA (marco 3.100, ampliado no 3.107)
  ------------------------------------------------------------
  Cobre o provedor LLM externo OPCIONAL (uAssistenteIALlm), o
  fallback local e o ciclo do TAssistenteIAService:

    - parsing da resposta JSON OpenAI-compatible (valida/cerca/invalida);
    - validacao da whitelist de intencoes (LLM nao executa SQL);
    - default SIMULADO quando IA_MODO nao esta configurado;
    - fallback local quando o LLM falha (URL inacessivel);
    - modo local respondendo VENDAS_HOJE sem chamada externa;
    - corpo da requisicao sem a chave (chave so vai no header);
    - ensino local compacto (frase=INTENCAO) e uso da frase;
    - feedback util/nao util gravado em IA_INTERACAO;
    - preferencia de UI por tela (insercao e atualizacao).

  Padrao da suite: limpeza/restauro de CONFIGURACAO no finally e
  remocao das linhas de teste (tela F12_TESTE) em IA_*.
  ============================================================ }

interface

uses
  Classes, SysUtils, SQLDB, uAssert, uConexao, uSessao,
  uConfiguracaoService, uAssistenteIAService, uAssistenteIALlm;

type
  TAssistenteIATest = class
  public
    class procedure RunAllTests(ASuite: TTestSuite);
  end;

implementation

class procedure TAssistenteIATest.RunAllTests(ASuite: TTestSuite);
var
  LConfig: TConfiguracaoService;
  LService: TAssistenteIAService;
  LResp: TIAResposta;
  LPref: TIAUIPref;
  LIntencao, LErro: string;
  LConfianca: Double;
  LOk: Boolean;
  LCorpo: string;
  LCfg: TIALLMConfig;
  LOldModo, LOldUrl, LOldModelo, LOldChave, LOldTimeout: string;
  LConfigSalva: Boolean;

  procedure Testar(const ANome: string; ACondicao: Boolean; const AMensagem: string);
  begin
    if ACondicao then
      ASuite.AddResult(ANome, True, '')
    else
      ASuite.AddResult(ANome, False, AMensagem);
  end;

  procedure RestaurarChave(const AChave, AValorAnterior: string);
  begin
    LConfig.Gravar(AChave, AValorAnterior, 'restauro teste IA');
  end;

  procedure DeletarLinhasTeste(const ASQL: string);
  var
    LQ: TSQLQuery;
  begin
    LQ := TSQLQuery.Create(nil);
    try
      try
        LQ.DataBase := TConexao.GetInstance.Connection;
        LQ.Transaction := TConexao.GetInstance.Transaction;
        LQ.SQL.Text := ASQL;
        LQ.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
        LQ.ExecSQL;
        TConexao.GetInstance.Transaction.CommitRetaining;
      except
        try
          TConexao.GetInstance.Transaction.RollbackRetaining;
        except
        end;
      end;
    finally
      LQ.Free;
    end;
  end;

  procedure LimparDadosF12;
  begin
    DeletarLinhasTeste('DELETE FROM IA_CONHECIMENTO WHERE TELA = ''F12_TESTE'' AND EMPRESA_ID = :EMP');
    DeletarLinhasTeste('DELETE FROM IA_INTERACAO WHERE TELA = ''F12_TESTE'' AND EMPRESA_ID = :EMP');
    DeletarLinhasTeste('DELETE FROM IA_UI_PREF WHERE TELA = ''F12_TESTE'' AND EMPRESA_ID = :EMP');
  end;

  function LerUtil(AInteracaoId: Int64): string;
  var
    LQ: TSQLQuery;
  begin
    Result := '';
    LQ := TSQLQuery.Create(nil);
    try
      LQ.DataBase := TConexao.GetInstance.Connection;
      LQ.Transaction := TConexao.GetInstance.Transaction;
      LQ.SQL.Text := 'SELECT COALESCE(UTIL, ''-'') AS UTIL FROM IA_INTERACAO ' +
        'WHERE ID = :ID AND EMPRESA_ID = :EMP';
      LQ.ParamByName('ID').AsLargeInt := AInteracaoId;
      LQ.ParamByName('EMP').AsLargeInt := TSessao.GetInstance.EmpresaId;
      LQ.Open;
      if not LQ.EOF then
        Result := Trim(LQ.FieldByName('UTIL').AsString);
    finally
      LQ.Free;
    end;
  end;

  procedure TestarIntencaoLocal(const ANome, AFrase, AIntencao: string);
  var
    LR: TIAResposta;
  begin
    try
      LR := LService.Responder('TESTE_IA', AFrase);
      Testar(ANome,
        (LR.Intencao = AIntencao) and (LR.Modo = IA_MODO_SIMULADO) and
        (Trim(LR.Texto) <> '') and (Pos('Nao entendi', LR.Texto) = 0),
        'intencao=' + LR.Intencao + ' modo=' + LR.Modo + ' texto=' + LR.Texto);
    except
      on E: Exception do
        Testar(ANome, False, 'excecao: ' + E.Message);
    end;
  end;

begin
  LConfig := TConfiguracaoService.Create;
  LService := nil;
  LOldModo := '';
  LOldUrl := '';
  LOldModelo := '';
  LOldChave := '';
  LOldTimeout := '';
  LConfigSalva := False;
  try
    try
      // 1. JSON valido
      LCorpo := '{"choices":[{"message":{"role":"assistant",' +
        '"content":"{\"intencao\":\"VENDAS_HOJE\",\"confianca\":0.95}"}}]}';
      LOk := InterpretarRespostaLLM(LCorpo, LIntencao, LConfianca, LErro);
      Testar('IA LLM: parse JSON valido',
        LOk and (LIntencao = 'VENDAS_HOJE') and (Abs(LConfianca - 0.95) < 0.001),
        'ok=' + BoolToStr(LOk, True) + ' intencao=' + LIntencao +
        ' conf=' + FloatToStr(LConfianca) + ' erro=' + LErro);

      // 2. Cerca markdown
      LCorpo := '{"choices":[{"message":{"role":"assistant",' +
        '"content":"```json\n{\"intencao\":\"MAPA_PRODUTOS\",\"confianca\":0.88}\n```"}}]}';
      LOk := InterpretarRespostaLLM(LCorpo, LIntencao, LConfianca, LErro);
      Testar('IA LLM: parse cerca markdown',
        LOk and (LIntencao = 'MAPA_PRODUTOS') and (Abs(LConfianca - 0.88) < 0.001),
        'ok=' + BoolToStr(LOk, True) + ' intencao=' + LIntencao +
        ' conf=' + FloatToStr(LConfianca) + ' erro=' + LErro);

      // 3. Intencao fora da whitelist
      LCorpo := '{"choices":[{"message":{"role":"assistant",' +
        '"content":"{\"intencao\":\"DROP_TABLE\",\"confianca\":1.0}"}}]}';
      LOk := InterpretarRespostaLLM(LCorpo, LIntencao, LConfianca, LErro);
      Testar('IA LLM: whitelist rejeita intencao invalida',
        (not LOk) and (LIntencao = '') and (Pos('whitelist', LErro) > 0),
        'ok=' + BoolToStr(LOk, True) + ' intencao=' + LIntencao + ' erro=' + LErro);

      // 4. Conteudo textual com codigo valido (fallback tolerante)
      LCorpo := '{"choices":[{"message":{"role":"assistant",' +
        '"content":"A intencao correta e ORCAMENTOS_PENDENTES."}}]}';
      LOk := InterpretarRespostaLLM(LCorpo, LIntencao, LConfianca, LErro);
      Testar('IA LLM: conteudo textual com intencao valida',
        LOk and (LIntencao = 'ORCAMENTOS_PENDENTES') and (LConfianca > 0),
        'ok=' + BoolToStr(LOk, True) + ' intencao=' + LIntencao + ' erro=' + LErro);

      // 5. Resposta sem choices
      LCorpo := '{"error":"invalid_api_key"}';
      LOk := InterpretarRespostaLLM(LCorpo, LIntencao, LConfianca, LErro);
      Testar('IA LLM: resposta sem choices falha',
        (not LOk) and (LErro <> ''), 'ok=' + BoolToStr(LOk, True) + ' erro=' + LErro);

      // 6. Corpo da requisicao nao inclui a chave (vai so no header)
      LCfg.Modo := IA_MODO_LLM;
      LCfg.Url := 'https://exemplo.invalido/v1/chat/completions';
      LCfg.Modelo := 'modelo-teste';
      LCfg.Chave := 'segredo-nao-deve-ir-no-corpo';
      LCfg.TimeoutMs := 5000;
      LCorpo := MontarCorpoRequisicaoLLM(LCfg, 'quanto vendi hoje');
      Testar('IA LLM: corpo da requisicao sem chave',
        (Pos('modelo-teste', LCorpo) > 0) and (Pos('quanto vendi hoje', LCorpo) > 0) and
        (Pos('segredo-nao-deve-ir-no-corpo', LCorpo) = 0),
        'corpo inesperado: ' + Copy(LCorpo, 1, 200));

      // 7. Default SIMULADO (sem IA_MODO configurado)
      LOldModo := LConfig.LerValor('IA_MODO');
      LOldUrl := LConfig.LerValor('IA_LLM_URL');
      LOldModelo := LConfig.LerValor('IA_LLM_MODELO');
      LOldChave := LConfig.LerValor('IA_LLM_CHAVE');
      LOldTimeout := LConfig.LerValor('IA_LLM_TIMEOUT_MS');
      LConfigSalva := True;
      LConfig.Gravar('IA_MODO', '', 'teste IA');
      LConfig.Gravar('IA_LLM_URL', '', 'teste IA');
      LConfig.Gravar('IA_LLM_MODELO', '', 'teste IA');
      LConfig.Gravar('IA_LLM_CHAVE', '', 'teste IA');
      LConfig.Gravar('IA_LLM_TIMEOUT_MS', '', 'teste IA');
      LCfg := CarregarConfigLLM;
      Testar('IA LLM: default SIMULADO sem configuracao',
        (LCfg.Modo = IA_MODO_SIMULADO) and (not LLMAtivo(LCfg)) and
        (LCfg.TimeoutMs = IA_LLM_TIMEOUT_PADRAO_MS),
        'modo=' + LCfg.Modo + ' ativo=' + BoolToStr(LLMAtivo(LCfg), True) +
        ' timeout=' + IntToStr(LCfg.TimeoutMs));

      // 8. Modo local responde VENDAS_HOJE
      LService := TAssistenteIAService.Create;
      LResp := LService.Responder('TESTE_IA', 'quanto vendi hoje');
      Testar('IA LLM: modo local responde VENDAS_HOJE',
        (LResp.Intencao = 'VENDAS_HOJE') and (LResp.Modo = IA_MODO_SIMULADO) and
        (Trim(LResp.Texto) <> ''),
        'intencao=' + LResp.Intencao + ' modo=' + LResp.Modo);

      // 8.1 Todas as intencoes whitelisted executam SQL valido no banco real
      TestarIntencaoLocal('IA local: FATURAMENTO_MES executa consulta',
        'faturamento do mes', 'FATURAMENTO_MES');
      TestarIntencaoLocal('IA local: ORCAMENTOS_PENDENTES executa consulta',
        'orcamentos pendentes', 'ORCAMENTOS_PENDENTES');
      TestarIntencaoLocal('IA local: INADIMPLENTES executa consulta',
        'contas a receber vencidas', 'INADIMPLENTES');
      TestarIntencaoLocal('IA local: ESTOQUE_BAIXO executa consulta',
        'estoque baixo', 'ESTOQUE_BAIXO');
      TestarIntencaoLocal('IA local: MAPA_PRODUTOS executa consulta',
        'produtos do mapa 1', 'MAPA_PRODUTOS');

      // 8.2 Ensino local no formato compacto frase=INTENCAO e uso da frase
      LimparDadosF12;
      LResp := LService.Responder('F12_TESTE', 'ensinar: f12 teste compacto=ORCAMENTOS_PENDENTES');
      Testar('IA local: ensinar aceita frase=INTENCAO sem espaco',
        (LResp.Intencao = 'ENSINAR') and (Pos('Aprendido', LResp.Texto) > 0),
        'intencao=' + LResp.Intencao + ' texto=' + LResp.Texto);
      LResp := LService.Responder('F12_TESTE', 'f12 teste compacto');
      Testar('IA local: frase ensinada responde a intencao',
        (LResp.Intencao = 'ORCAMENTOS_PENDENTES') and (LResp.Modo = IA_MODO_SIMULADO) and
        (Pos('Orcamentos pendentes', LResp.Texto) > 0),
        'intencao=' + LResp.Intencao + ' modo=' + LResp.Modo + ' texto=' + LResp.Texto);

      // 8.3 Feedback util/nao util gravado na interacao da empresa
      LResp := LService.Responder('F12_TESTE', 'quanto vendi hoje');
      LService.RegistrarFeedback(LResp.InteracaoId, True);
      Testar('IA local: feedback UTIL gravado em IA_INTERACAO',
        (LResp.InteracaoId > 0) and (LerUtil(LResp.InteracaoId) = 'S'),
        'id=' + IntToStr(LResp.InteracaoId) + ' util=' + LerUtil(LResp.InteracaoId));
      LService.RegistrarFeedback(LResp.InteracaoId, False);
      Testar('IA local: feedback NAO UTIL atualiza IA_INTERACAO',
        LerUtil(LResp.InteracaoId) = 'N',
        'util=' + LerUtil(LResp.InteracaoId));

      // 8.4 Preferencia de UI por tela (insercao e atualizacao)
      LService.SalvarPreferenciaUI('F12_TESTE', 123, 45, False);
      LPref := LService.CarregarPreferenciaUI('F12_TESTE');
      Testar('IA local: preferencia de UI salva e carregada',
        LPref.Encontrou and (LPref.PosX = 123) and (LPref.PosY = 45) and (not LPref.Visivel),
        Format('encontrou=%s x=%d y=%d vis=%s', [BoolToStr(LPref.Encontrou, True),
          LPref.PosX, LPref.PosY, BoolToStr(LPref.Visivel, True)]));
      LService.SalvarPreferenciaUI('F12_TESTE', 67, 89, True);
      LPref := LService.CarregarPreferenciaUI('F12_TESTE');
      Testar('IA local: preferencia de UI atualiza registro unico',
        LPref.Encontrou and (LPref.PosX = 67) and (LPref.PosY = 89) and LPref.Visivel,
        Format('encontrou=%s x=%d y=%d vis=%s', [BoolToStr(LPref.Encontrou, True),
          LPref.PosX, LPref.PosY, BoolToStr(LPref.Visivel, True)]));
      LimparDadosF12;

      LService.Free;
      LService := nil;

      // 9. Fallback local quando LLM falha
      LConfig.Gravar('IA_MODO', 'LLM', 'teste IA');
      LConfig.Gravar('IA_LLM_URL', 'http://127.0.0.1:1/v1/chat/completions', 'teste IA');
      LConfig.Gravar('IA_LLM_MODELO', 'modelo-teste', 'teste IA');
      LConfig.Gravar('IA_LLM_TIMEOUT_MS', '500', 'teste IA');
      LCfg := CarregarConfigLLM;
      Testar('IA LLM: config LLM ativa lida',
        (LCfg.Modo = IA_MODO_LLM) and LLMAtivo(LCfg) and (LCfg.TimeoutMs = 500),
        'modo=' + LCfg.Modo + ' ativo=' + BoolToStr(LLMAtivo(LCfg), True));
      LService := TAssistenteIAService.Create;
      LResp := LService.Responder('TESTE_IA', 'quanto vendi hoje');
      Testar('IA LLM: fallback local em falha do provedor',
        (LResp.Intencao = 'VENDAS_HOJE') and (LResp.Modo = IA_MODO_SIMULADO) and
        (Trim(LResp.Texto) <> ''),
        'intencao=' + LResp.Intencao + ' modo=' + LResp.Modo);
    except
      on E: Exception do
        Testar('IA LLM: excecao inesperada nos testes', False, E.Message);
    end;
  finally
    if Assigned(LService) then
      LService.Free;
    if LConfigSalva then
    begin
      RestaurarChave('IA_MODO', LOldModo);
      RestaurarChave('IA_LLM_URL', LOldUrl);
      RestaurarChave('IA_LLM_MODELO', LOldModelo);
      RestaurarChave('IA_LLM_CHAVE', LOldChave);
      RestaurarChave('IA_LLM_TIMEOUT_MS', LOldTimeout);
    end;
    LimparDadosF12;
    LConfig.Free;
  end;
end;

end.

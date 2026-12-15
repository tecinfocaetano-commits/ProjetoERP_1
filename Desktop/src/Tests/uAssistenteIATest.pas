unit uAssistenteIATest;

{$mode objfpc}{$H+}

{ ============================================================
  ERP 2026 - Testes do Assistente IA (marco 3.100)
  ------------------------------------------------------------
  Cobre o provedor LLM externo OPCIONAL (uAssistenteIALlm) e o
  fallback local do TAssistenteIAService:

    - parsing da resposta JSON OpenAI-compatible (valida/cerca/invalida);
    - validacao da whitelist de intencoes (LLM nao executa SQL);
    - default SIMULADO quando IA_MODO nao esta configurado;
    - fallback local quando o LLM falha (URL inacessivel);
    - modo local respondendo VENDAS_HOJE sem chamada externa;
    - corpo da requisicao sem a chave (chave so vai no header).

  Padrao da suite: limpeza/restauro de CONFIGURACAO no finally.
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
    LConfig.Free;
  end;
end;

end.

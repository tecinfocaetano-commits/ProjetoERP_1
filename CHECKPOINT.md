# CHECKPOINT - último ponto de parada (01/01/2027, F17 UI - marco 3.126)

> Documento de retomada. **Leia só este arquivo para continuar.**
> O log vivo (decisões + backlog + executado) fica em
> `Documentacao\PLANO_E_LOG.md`.

---

## COMO RETOMAR (qualquer agente, qualquer sessão)

0. Se você é um agente: leia também `Documentacao\INSTRUCOES_AGENTE.md`
   (regras de condução: checkpoint por marco, comandos, o que não fazer).
1. `cd C:\Users\Charles\Documents\ProjetoERP_1`
2. `git log --oneline -3` e `git status --short` — **o disco é a verdade**,
   este texto pode estar um passo atrás.
3. Ler "Estado atual" abaixo e abrir os arquivos citados.
4. `Scripts\build_desktop.bat` (deve linkar) e `Scripts\run_tests.bat`
   (deve dar **498/498**). Ruído conhecido: `InitializeFppkg failed`.
   Para o Android: `Scripts\run_tests_android.bat` (**21/21** no `:app`,
   `:bipe`/`:pdv` sem testes JVM; cobre `:app`, `:bipe` e `:pdv`),
   `Scripts\build_pdv.bat` (APK do PDV) e `Scripts\build_bipe.bat` (APK do Bipe).
4.1. Para validar o XML da NF-e **sem SEFAZ**:
   `powershell -ExecutionPolicy Bypass -File Scripts\gerar_certificado_teste.ps1`
   (uma vez, gera `C:\certificados\teste.pfx`) e `Scripts\validar_nfe.bat 1003`
   (ou `Scripts\validar_nfe.bat todos` para todos os pedidos).
   O resultado fica em `Desktop\bin\nfe\validacao_1003.txt` (ou
   `validacao_todos.txt`); nada é enviado à SEFAZ. Para NFC-e (modelo 65):
   `Scripts\validar_nfce.bat 1003` (ou `todos`; resultado em
   `validacao_nfce_1003.txt`/`validacao_nfce_todos.txt`). Validade do
   certificado: `Scripts\testes\fiscal_certificado.ps1` (6 casos NF-e/NFC-e,
   certificados temporários; `Scripts\gerar_certificado_teste.ps1 -Vencido`
   gera um vencido fora do repo).
5. Executar o **Próximo passo** e atualizar este arquivo ao fechar cada marco.

Regras do projeto: português; regra de negócio em Services; SQL sempre
parametrizado; transação + auditoria (`LogOperacao`); LazReport apenas;
Firebird: **31 chars** por identificador e `DEFAULT` **antes** de `NOT NULL`;
**todo commit de marco deve ser seguido de `git push`** para `origin`
(GitHub privado — `tecinfocaetano-commits/ProjetoERP_1`).

---

## PONTO DE PARADA — save para retomada (01/01/2027, F17 UI - marco 3.126)

- **ESTADO ATUAL (01/01/2027): HEAD = commit deste bloco (ver `git log -1`),
  sincronizado com `origin/master`. Árvore limpa: só `tmp_shots/` untracked
  (nunca commitar).
- Antes de qualquer edição, **ler o canal** `Documentacao\COMUNICACAO_AGENTES.md`
  e avisar antes de mexer em arquivo compartilhado ou reiniciar a API.
- API 9000 online com F10 + exposição dos campos de serviço da nota de
  entrada (PID **2548**, health ok/banco ok/pool 8). `Scripts\testes\api_todos.ps1` **9/9 OK**,
  `Scripts\testes\api_clientes_crud.ps1` **OK**, `api_cors.ps1` **OK**,
  `api_rate_limit.ps1` **OK** (instâncias temporárias 9002) e
  `Scripts\monitorar_api.ps1` **OK** (exit 0). Ao retomar, conferir
  listener/health antes dos smokes; se reiniciar a API, avisar no canal antes.
- Baseline ao voltar: `Scripts\build_desktop.bat` **0/0**,
  `Scripts\run_tests.bat` **498/498**, `Scripts\testes\fiscal_certificado.ps1`
  **6/6 OK**, `Scripts\run_tests_android.bat`
  **BUILD SUCCESSFUL** (`:app` 21/21 = 3 Dashboard + 9 Sincronizacao + 9 F3),
  `Scripts\build_bipe.bat` **BUILD SUCCESSFUL**,
  `Scripts\build_pdv.bat` **BUILD SUCCESSFUL**.
  `Scripts\testes\api_todos.ps1` **9/9 OK** (inclui `api_assistente.ps1`,
  `api_financeiro_baixa.ps1` e `api_f2.ps1`), `Scripts\testes\api_cors.ps1`
  **OK**, `Scripts\testes\api_rate_limit.ps1` **OK** e
  `Scripts\monitorar_api.ps1` **OK** (online exit 0 / offline exit 1).
  `schema_roundtrip.ps1`/`banco_fresco.ps1` reexecutados OK: 701 campos,
  55 tabelas, 54 generators.
- T5 (cobertura de testes) CONCLUIDO (marco 3.115): E2E permanente completo `Scripts\testes\relatorios_ui.ps1` da Central de Relatórios (F7) na bateria `.github\workflows\bateria.yml`: menu por caption (sem ID fixo), 7 relatórios/matriz de filtros e status, período invertido, geração de Produtos filtrada, exportação CSV/XLSX pela tela conferida (BOM/cabeçalho/escape/CRLF; PK/6 partes OpenXML/XML/números/cabeçalho congelado), limpeza de produto/arquivos e fechamento com confirmação. Validado localmente 2x (exit 0, 0 sobras); `TESTE_TELAS_DESKTOP.md` restaurado (smoke 40/40). Sem mudança em API/Android/schema/produto; API 9000 não reiniciada.
- F3 Android CONCLUIDO (marco 3.116): estoque e financeiro operacionais no app e baixas de título na API. API: `POST /api/financeiro/receber/:id/baixa` e `POST /api/financeiro/pagar/:id/baixa` (corpo opcional valor_pago/juros/multa, `valor_pago<=0` quita o saldo via `TContasService.BaixarContaReceber/Pagar` com transação/auditoria `BAIXA`; respostas 200 com status/saldo/valor_pago/juros/multa, validação 400, 401 sem token/empresa); GETs financeiros expõem `status`/`valor_pago`/`juros`/`multa`/`saldo` e GET de estoque `preco_custo` (aditivos). Android: `EstoqueActivity` com "Movimento" (E/S/A/I, quantidade, custo, documento/observação via `POST /api/estoque/movimento`) e `FinanceiroActivity` com "Dar baixa" (valor/juros/multa via `.../baixa`), diálogos com confirmação/erro/401, POST online e recarga do cache; `ErpDbHelper.VERSAO=5` (`preco_custo`, `saldo`, `valor_pago`, `juros`, `multa`; migração v3/v4 com fallback saldo=valor); `android:id` existentes preservados. Testes: `F3OperacoesTest` (9) + `SincronizacaoTest` (9) + `DashboardActivityTest` (3) = `:app` **21/21**; `build_android.bat` OK; smoke `api_financeiro_baixa.ps1` (GET, baixas parciais/totais, 400, isolamento, 6 logs BAIXA, cleanup) e `api_todos.ps1` **8/8 OK**; 0 sobras F3 no banco; desktop 490/490 preservado. Sem mudança de schema.
- F2 API CONCLUIDO (marco 3.117): espelhos de leitura na API para caixa (`GET /api/caixa`, `/:id`, `/:id/resumo`, `/:id/movimentos`, saldo E+V-S e filtros status/de/ate/tipo), vendas PDV (`GET /api/pdv/vendas`, `/:id`, somente vendas com `MOVIMENTO_CAIXA.TIPO='V'` em caixa da empresa/legado), produção (`GET /api/producao/mapas`, `/:id` com progresso total/produzido/em_producao/pendente, `/:id/taloes`) e notas fiscais (`GET /api/notas/saida`, `/:id`, `entrada`, `/:id`, `servico`, `/:id`, `tem_xml` sem expor XML). Novos `uRotasComum`/`uRotasCaixa`/`uRotasNotas` + extensões em `uRotasPDV`/`uRotasProducao` e `ERP2026API.lpr`; isolamento pela empresa do JWT (404 para outra empresa), paginação opcional via `uPaginacao` (sem parâmetros mantém array até 100), 401/400/404 padronizados. Smoke `Scripts\testes\api_f2.ps1` (ASCII, 401/400/404, filtros, paginação, isolamento, totais/progresso, `tem_xml`, limpeza em `finally`) agregado em `api_todos.ps1` (**9/9 OK**); API 9000 recompilada e no ar com PID **8232** (health ok/banco ok/pool 8), 0 sobras. Sem mudança de schema/desktop/Android (baseline desktop 490/490 e Android `:app` 21/21 preservados).
- Operação/HTTPS/rate limit CONCLUIDO (marco 3.118): middleware `uMiddlewareRateLimit.pas` (janela fixa por IP; `ERP_RATE_LIMIT_MAX` padrão 600, `ERP_RATE_LIMIT_JANELA_SEG` padrão 60, `ERP_RATE_LIMIT_LOGIN_MAX` padrão 30 para `POST /api/login`, `ERP_PROXY_CONFIAVEL` para último IP de `X-Forwarded-For`/`X-Real-IP`; `/api/health` isento; `X-RateLimit-*` nas respostas, 429 com `Retry-After` e JSON; descrição no log de inicialização e aviso em produção se desativado) registrado em `ERP2026API.lpr` após o CORS; exemplos de proxy TLS `Documentacao\Exemplos\nginx-erp2026.conf`/`iis-web.config`; manual `Documentacao\MANUAL_DEPLOY_PRODUCAO.md` (deploy, serviço Windows, monitoramento, backup/atualização, go-live) e `CONFIGURACAO_AMBIENTE.md` atualizado; `Scripts\monitorar_api.ps1` (health/banco/pool, exit 0/1/2) e smoke `Scripts\testes\api_rate_limit.ps1` (instâncias temporárias na 9002: limite geral/login, 429/`Retry-After`, health isento, XFF confiável) adicionados à bateria junto com `api_cors.ps1`. API recompilada e reiniciada após AVISO (PID **15508**, health ok/banco ok/pool 8); `api_todos.ps1` 9/9 OK, `api_cors.ps1`/`api_rate_limit.ps1`/`monitorar_api.ps1` OK; 0 sobras; sem mudança de schema/desktop/Android.
- F10 API CONCLUIDO (marco 3.119): `DELETE /api/clientes/:id` agora é exclusão lógica via `TPessoaService.ExcluirLogicamente` (`ATIVO='I'`, sem apagar histórico, idempotente, 200 `{id, message, status:"I"}` com `Cliente inativado (exclusão lógica)`/`Cliente já está inativo`), com 404 para inexistente/outra empresa/não cliente e 400 para ID inválido; `PUT` com `{"status":"A"}` reativa; `GET /api/clientes` inclui inativos com `status` normalizado (`Trim`); CPF continua único mesmo inativo; auditoria `PESSOA/D` com `ATIVO=I` somente na transição A→I (transação no Service). Smokes: `api_clientes_crud.ps1` estendido (inativação, idempotência, reativação, 2 logs D) e `api_auditoria.ps1` com limpeza física da linha via isql (6 logs mantidos). Validação: `build_api.bat` 0 erros, `build_desktop.bat` 0/0, desktop 490/490, API 9000 recompilada/reiniciada após AVISO com PID **10200** (health ok/banco ok/pool 8), `api_todos.ps1` **9/9 OK**, `api_cors.ps1`/`api_rate_limit.ps1`/`monitorar_api.ps1` OK, 0 sobras. Sem mudança de schema/Android/desktop.
- Validade do certificado digital CONCLUIDO (marco 3.120): novo `Desktop\src\Services\uCertificadoDigital.pas` com `PeriodoCertificadoValido` (função pura: vencido/ainda não válido/sem validade/limite exato) e `VerificarValidadeCertificadoPFX` (em `-dACBR` lê o PFX via `TDFeSSL`/OpenSSL; sem `-dACBR` informa indisponibilidade, mantendo `Tests.lpi` compilando); `TACBrHelper.ValidarValidadeCertificado` chamado em `ConfigurarACBr(True)` (emissão real, antes de qualquer envio) e no ramo `ASomenteValidar` de `EmitirReal` antes de `LNota.Assinar` (cobre `ValidarNFe`/`ValidarNFCe`), recusando certificado vencido, ainda não válido, senha vazia/incorreta, PFX inválido ou arquivo ausente sem assinar; `TestNFeCertificadoPeriodoValido` em `uNFeTest.pas` (suíte **491/491**); `Scripts\gerar_certificado_teste.ps1 -Vencido` (padrão `C:\certificados\teste_vencido.pfx`, sem sobrescrever o válido); novo smoke `Scripts\testes\fiscal_certificado.ps1` **4/4 OK** (válido/vencido/senha incorreta/ausente, restaura artefatos) incluído na bateria `.github\workflows\bateria.yml`; `ERP2026.lpi` atualizado. `build_desktop.bat` **0/0**, `run_tests.bat` **491/491**. `PROMPT_TESTES_FISCAIS_GRATUITOS.md` §3.2 atualizado (gap fechado); sem mudança em API/Android/banco; API 9000 (PID 10200) não reiniciada; nenhum certificado/artefato no repo.
- CLI `--validar-nfce` CONCLUIDA (marco 3.121): `Desktop\ERP2026.lpr` generalizado (`ValidarFiscalPorLinhaDeComando`, `ValidarTodosFiscais` com `AModelo`) aceita `--validar-nfe=<id|todos>` e `--validar-nfce=<id|todos>` (chama `ValidarNFe`/`ValidarNFCe`), gravando `validacao_<id>.txt`/`validacao_todos.txt` (NF-e, contrato preservado) ou `validacao_nfce_<id>.txt`/`validacao_nfce_todos.txt` (NFC-e) com `OK/Numero/Serie/Chave/Motivo` ou `ERRO=...`; uso inválido exit 2. Na NFC-e, `IdCSC`/`CSC` vêm de `--idcsc`/`--csc` ou `ERP_NFCE_ID_CSC`/`ERP_NFCE_CSC`, com fallback `ID-TESTE`/`CSC-TESTE` apenas em memória; nada é enviado à SEFAZ. Novo `Scripts\validar_nfce.bat`; smoke `Scripts\testes\fiscal_certificado.ps1` ampliado para **6/6 OK** (NF-e válido/vencido/senha incorreta/ausente + NFC-e válido/vencido; restaura `validacao_1003.txt` e `validacao_nfce_1003.txt`, limpa XMLs novos) e mantido na bateria; `PROMPT_TESTES_FISCAIS_GRATUITOS.md` §3.2/§3.3/§3.6/§4 atualizados. Validação: `build_desktop.bat` **0/0** (RC 0), `run_tests.bat` **491/491**, `fiscal_certificado.ps1` **6/6 OK**, CLI manual `--validar-nfce=1003` RC 0 (`Chave=...65...`) e `--validar_nfce.bat 1003` RC 0, `--validar-nfce=abc` RC 2; artefatos removidos. Sem mudança em API/Android/banco; API 9000 (PID 10200) não reiniciada.
- Parser de NFS-e/RPS municipal CONCLUIDO (marco 3.122): `Desktop\src\Services\uNFeXmlService.pas` detecta NFS-e nacional 1.01 (`infNFSe`, provedor `NACIONAL`) e XML municipal legado ABRASF 1.0/2.0x/2.04, Sigcorp, Beta e alias `infNFS-e`: `InfNfse`/`infNFS-e` -> `TipoDocumento='NFS-e'`/`Modelo='NFS'`; `InfDeclaracaoPrestacaoServico`/`InfRps`/`Rps`/`infDPS`/`DPS` -> `TipoDocumento='RPS'`/`Modelo='RPS'`; provedor pelo `xmlns` (`SIGCORP`/`BETA`, padrao `MUNICIPAL`); leitura CI de prestador (CNPJ/CPF/IM/razão social), data ISO ou DD/MM/AAAA, município IBGE, código de serviço, descrição, valores/desconto, ISS (calculado pela alíquota quando ausente; alíquota fracionária normalizada para %) e retenções PIS/COFINS/INSS; item de serviço sem NCM/CFOP; chave interna determinística `NFS`+SHA-1 (43) com prefixo de tipo/provedor, identidade `SEMID|...` quando não há `Id`, `ChaveOriginal` na auditoria; campo novo `TNFeXml.AliquotaISS`; erros claros para número/valor/descrição/prestador. `TNFeImportService` trata `NFS-e` e `RPS` como serviço (`DocumentoServico`: sem estoque/custo, classificação `SERVICO <código>`) e grava `Provedor=` no `LOG_SISTEMA/IMPORTACAO_XML`; rastro `IMPORTACAO_XML_ITEM` já tinha `TIPO_DOCUMENTO`/`PROVEDOR` (migration 023). 5 testes novos em `uNFeTest.pas` (`TestParserMunicipalNFS_eSemBanco`, `TestParserMunicipalRPSBetaSemIss`, `TestParserMunicipalSigcorpRpsAntigo`, `TestParserMunicipalValidacoes`, `TestImportacaoMunicipalRPSRastro`), suite **496/496**; `build_desktop.bat` **0/0**. Sem mudança em API/Android/banco; API 9000 (PID 10200) não reiniciada; docs ROADMAP §F17/§6, PROMPT_TESTES_FISCAIS_GRATUITOS §3.5/§5/§6, PLANO_E_LOG 3.122.
- Persistência dos campos de serviço na nota de entrada CONCLUÍDA (marco 3.123): migração aditiva `Banco\027_nota_entrada_servico.sql` (+ rollback `027_nota_entrada_servico_rollback.sql`) aplicada no `DADOS.FDB` e `schema_canonico.sql` regenerado: `NOTA_ENTRADA` ganhou `TIPO_DOCUMENTO VARCHAR(12) DEFAULT '55' NOT NULL` e `PROVEDOR VARCHAR(20) DEFAULT 'NACIONAL' NOT NULL`; `NOTA_ENTRADA_ITEM` ganhou `TIPO VARCHAR(12) DEFAULT 'PRODUTO' NOT NULL` (CHECK `PRODUTO`/`SERVICO`), `CODIGO_SERVICO VARCHAR(20)`, `MUNICIPIO_ID BIGINT`, `MUNICIPIO_IBGE VARCHAR(7)`, `ALIQUOTA_ISS NUMERIC(9,2) DEFAULT 0 NOT NULL`, `VALOR_ISS NUMERIC(15,4) DEFAULT 0 NOT NULL` e índice `IX_NEI_MUNICIPIO`; rollback testado em banco descartável. `uNotaEntradaService.pas`: `TNotaEntradaCabecalho.TipoDocumento/Provedor` (default modelo/`55`, `NACIONAL` no INSERT; UPDATE só altera quando informado, preservando na tela manual); `SalvarItem` com parâmetros opcionais `ATipo`/`ACodigoServico`/`AMunicipioIBGE`/`AAliquotaISS`/`AValorISS`, validações de tipo/alíquota/ISS, resolução de `MUNICIPIO_ID` por `CIDADE.CODIGO_IBGE`, cálculo do ISS sobre o líquido quando ausente, `ATUALIZA_ESTOQUE/CUSTO='N'` em serviço, limpeza dos campos em produto e preservação no UPDATE sem tipo. `uNFeXmlService.pas` repassa tipo/provedor do parser e os campos de serviço de NFS-e/RPS. Testes: novo `TestEntradaServicoPersistencia` (`uNotasFiscaisTest.pas`) e asserções das novas colunas em `uNFeTest.pas` (NFS-e nacional e RPS municipal); suíte **497/497**; build desktop 0/0; `banco_fresco.ps1`/`schema_roundtrip.ps1` OK (700 campos, 55 tabelas, 54 generators); `api_todos.ps1` 9/9 OK; API 9000 (PID 10200) não reiniciada; sem mudança em API/Android; 0 sobras.
- API dos campos de serviço da nota de entrada CONCLUÍDA (marco 3.124): `API\src\Rotas\uRotasNotas.pas` passou a devolver `tipo_documento`/`provedor` no cabeçalho de `GET /api/notas/entrada` e `GET /api/notas/entrada/:id` e, nos itens do detalhe, `tipo`, `codigo_servico`, `municipio_id`, `municipio_ibge`, `aliquota_iss` e `valor_iss` (nulos => vazio/0; aditivo, contrato anterior e isolamento preservados, XML só como `tem_xml`). `Scripts\testes\api_f2.ps1` ampliado com nota `RPS`/`BETA`, item `SERVICO` com código/IBGE/ISS e defaults `55`/`NACIONAL`/`PRODUTO`; API recompilada (`build_api.bat` **0 erros**) e reiniciada após AVISO com PID **2548** (health ok/banco ok/pool 8); `api_f2.ps1` OK e `api_todos.ps1` **9/9 OK**; 0 sobras; sem mudança em schema/Desktop/Android (baselines 497/497 e 700 campos/55 tabelas/54 generators preservados).
- Tipo de produto serviço CONCLUÍDO (marco 3.125): migração aditiva `Banco\028_produto_tipo.sql` (+ `028_produto_tipo_rollback.sql`) aplicada no `DADOS.FDB` adiciona `PRODUTO.TIPO CHAR(1) DEFAULT 'P' NOT NULL` (`CK_PRODUTO_TIPO` `P`/`S` e `CK_PRODUTO_SERV_ESTOQUE` exigindo `CONTROLA_ESTOQUE='N'` em `S`); `schema_canonico.sql` regenerado (701 campos, 55 tabelas, 54 generators, 283 constraints, 81 índices, 64 triggers); rollback testado em banco descartável. `TProduto.Tipo` (default `'P'`); `TProdutoService.Validar` normaliza/valida e força estoque `N` em serviço; `BuscarPorId` lê `TIPO`; `Inserir`/`Atualizar` gravam `TIPO`; `uFrmProdutos.pas/.lfm` ganhou combo Tipo (desmarca/desabilita estoque em serviço), coluna Tipo no grid (`TIPO_DESC`), carga e gravação do campo. `TestProdutoTipoServico` em `uCadastrosFase1Test.pas` (suíte **498/498**). `build_desktop.bat` **0/0**, `run_tests.bat` **498/498**, `banco_fresco.ps1`/`schema_roundtrip.ps1` OK (701 campos); API 9000 (PID 2548) não reiniciada; sem mudança em API/Android; 0 sobras.
- F17 UI - tela de Nota de Entrada com campos de serviço CONCLUÍDO (marco 3.126): `uFrmNotaEntrada.pas/.lfm` ganhou campos de serviço no cabeçalho (`edtTipoDocumento`/`edtProvedor`, ReadOnly, carregados/gravados) e no painel de itens (`edtItemTipo`/`edtItemCodigoServico`/`edtItemMunicipioIBGE`/`edtItemAliquotaISS`/`edtItemValorISS`, editáveis, carregados do grid e limpos). `CarregarItens` traga `TIPO`/`CODIGO_SERVICO`/`MUNICIPIO_IBGE`/`ALIQUOTA_ISS`/`VALOR_ISS`; `SalvarCabecalho` grava `TipoDocumento`/`Provedor`; `InserirItem` usa assinatura completa de `SalvarItem`. Build desktop 0/0, suíte 498/498; API 9000 (PID 2548) não reiniciada; baseline schema 701 campos/55 tabelas/54 generators preservado. Sem mudança em API/Android/schema.
- **Próximo passo:** F17 totalmente CONCLUÍDO (marcos 3.93, 3.122, 3.123, 3.124, 3.125 e 3.126 — parser municipal, persistência, API, tipo de produto e UI); seguir com itens externos aguardando decisão/credenciais do usuário (F16 NFS-e, Mercado Pago sandbox/webhook, scripts administrativos Firebird e validação de máquina limpa do deploy) ou melhorias locais desbloqueadas.
- **F8 Android CONCLUIDO (marco 3.102):** `ConsultarClientesActivity`
  acessivel pelo menu do Dashboard ("Consulta de clientes (online)");
  `cardFaturamento`/`cardAReceber`/`cardAPagar` abrem o `FinanceiroActivity`;
  3 testes novos `DashboardActivityTest` (Android 12/12 no `:app`).
- **F8 desktop CONCLUIDO (marco 3.103):** botao "Abrir..." em `uFrmOrcamento`
  lista os orcamentos em aberto da empresa (`TOrcamentoService.ListarAbertos`)
  num seletor modal, carrega cabecalho/itens (`CarregarOrcamento`), salvar usa
  `AtualizarOrcamento` sem duplicar e "Gerar Pedido" converte o orcamento
  carregado; 3 testes novos em `uOrcamentoTest` (suite **418/418**; E2E de UI
  temporario OK e banco limpo).
- **F10 desktop CONCLUIDO (marco 3.104):** botao "Contar..." em
  `uFrmInventario` (permissao de insercao) grava a contagem 'I' e o ajuste
  'A'/'S' pela diferenca via `TInventarioService.RegistrarContagem`
  (transacao + auditoria em `LOG_SISTEMA`); 4 testes novos (suite **422/422**;
  E2E de UI temporario OK e banco limpo).
- **F11 desktop CONCLUIDO (marco 3.105):** botoes "Abrir Caixa", "Sangria",
  "Suprimento" e "Fechar Caixa" em `uFrmCaixa` (permissoes de insercao/edicao)
  usam `TPDVService` com transacao e auditoria em `LOG_SISTEMA`; dialogo modal
  criado por codigo aceita valor com virgula/ponto; 4 testes novos em
  `uCaixaTest` e limpeza dos caixas de teste corrigida em `uPDVTest`
  (suite **426/426**; E2E de UI temporario OK e banco limpo).
- **F14 desktop/API CONCLUIDO (marco 3.106):** desconto/acrescimo
  (frete/encargos) no pedido e nos itens em `TPedidoVendaService` (totais
  `qtd*valor - desconto + acrescimo` e `subtotal - desconto + acrescimo`,
  validacao de negativos, gravacao de `PEDIDO_VENDA.ACRESCIMO`/
  `ITEM_PEDIDO.ACRESCIMO` e auditoria `ACRESCIMO=`), `uOrcamentoService`,
  `uFrmPedidoVenda` (campos item/pedido + coluna `Acresc.`), `uFrmPedidoDetalhe`,
  `uRotasVendas`/`uRotasOrcamentos` (`acrescimo` no POST/GET e 400 para
  negativos); 2 testes novos em `uPedidoVendaTest` (suite **428/428**; E2E UI
  temporario OK e banco limpo; API temp na 9001 com api_f1 + smoke F14 OK).
  API 9000 recompilada e no ar com o F14 (PID 12976); api_todos 7/7 e smoke
  F14 na 9000 OK.
- **F12 desktop CONCLUIDO (marco 3.107):** Copiloto IA revisado/fechado:
  `uFrmCopiloto` usa `TAssistenteIAService` local/simulado (base
  `IA_CONHECIMENTO`, 7 intencoes whitelisted por empresa, feedback em
  `IA_INTERACAO`, LLM externo opcional com fallback), widget flutuante e
  `uFrmIAConhecimento`; no fechamento exibe `modo=SIMULADO|LLM`, usa `COPILOTO`
  como contexto padrao, avisa pergunta vazia e corrige `ensinar: frase=INTENCAO`
  sem espaco; 6 testes novos em `uAssistenteIATest` (suite **434/434**; smoke
  da tela 44 e E2E de UI OK, banco limpo; API 9000 nao reiniciada).
- **F13 desktop CONCLUIDO (marco 3.108):** cadastro de produto passou a
  expor/persistir peso liquido/bruto, fornecedor (`PESSOA` tipo 'F' ativo da
  empresa), `PRODUTO_FISCAL_ID` (ativo da empresa), `IMAGEM` (ate 255
  caracteres) e os campos fiscais completos (`CFOP_COMPRA`,
  `CST_ICMS/PIS/COFINS`, `ALIQ_ICMS/PIS/COFINS`), gravando NULL para
  vinculos/imagem vazios; `uFrmProdutos` ganhou os campos/seletor de imagem e
  valida pesos/aliquotas negativos; `FormCreate` passou a carregar
  permissoes/estado (corrige o "sem permissao para incluir" no botao Novo);
  5 testes novos em `uCadastrosFase1Test` (suite **439/439**; smoke da tela 6
  e E2E de UI OK, banco limpo; API 9000 nao reiniciada).
- **F15 desktop CONCLUIDO (marco 3.109):** backup/restauracao pela aplicacao:
  `TBackupService` (`gbak -b -g`/`-c` via `TProcess`, retencao `BACKUP_MANTER`,
  restauracao sempre para novo `.fdb`, recusa banco remoto/banco em uso/destino
  existente sem forcar, auditoria `BACKUP/BACKUP` e `BACKUP/RESTAURACAO`,
  chaves `BACKUP_*` na `CONFIGURACAO`), tela `uFrmBackup` em Sistema > Backup
  (menu 48, permissao `SISTEMA/BACKUP`, catalogo com 35 telas e seeds em
  007/020 + DADOS.FDB) e agendamento via `TTimer` no `TfrmPrincipal`;
  7 testes novos em `uBackupTest` (suite **446/446**; smoke 35/35 e E2E de
  UI temporario OK com backup/restauracao reais, banco limpo e
  `MAPA_IDS_MENU.md` regenerado; API 9000 nao reiniciada).
- **F5 desktop CONCLUIDO (marco 3.110):** ciclo de vida do pedido de venda no
  desktop: `TPedidoVendaService.CarregarPedido` (cabecalho/itens/grade por
  empresa), `AtualizarPedido` (so P/A, bloqueia mapa/nota ativos, substitui
  itens/grade preservando numero/emissao/status, auditoria `U`),
  `AlterarStatus` (maquina de estados de `uPedidoStatus`, bloqueia cancelar
  com mapa/nota ativos, auditoria `STATUS`) e `ExcluirPedido` (so P/A/C, sem
  vinculos mapa/nota/caixa/financeiro/pagamento, remove itens/grade, auditoria
  `D`); `uFrmPedidoVenda` em modo edicao e `uFrmListaPedidos` com botoes
  Editar/Alterar Status/Cancelar/Excluir, permissoes e dialogo modal
  `TfrmStatusPedido`; 4 testes novos em `uPedidoVendaTest` (suite **450/450**;
  build 0/0, smoke 35/35 e E2E de UI temporario OK com banco limpo).
- **F6 desktop CONCLUIDO (marco 3.111):** listagem, edicao e cancelamento do
  pedido de compra: `TPedidoCompraService` ganhou `ListarPedidos` (empresa,
  mais recentes primeiro, nome do fornecedor), `CarregarPedido` (cabecalho/
  itens por empresa com descricao do material), `AtualizarPedido` (so ABERTO
  sem nota de entrada; revalida fornecedor/itens/desconto/observacoes; preserva
  numero/status e substitui itens na mesma transacao; auditoria `U`),
  `CancelarPedido` (ABERTO/CONFIRMADO -> CANCELADO; bloqueia ja cancelado ou
  nota vinculada nao cancelada; auditoria `STATUS`) e `DescricaoStatusCompra`;
  `uFrmCompras` ganhou "Abrir..." com seletor modal `TfrmSelecaoPedidoCompra`,
  modo edicao (campos bloqueados fora de ABERTO), desconto do pedido/coluna no
  grid, "Cancelar Pedido" com confirmacao, "Limpar" no lugar de Cancelar e
  permissoes `VISUALIZAR`/`INSERIR`/`EDITAR`; 6 testes novos em
  `uPedidoCompraTest` (suite **456/456**; build 0/0, smoke 35/35 e E2E de UI
  temporario OK com banco limpo).
- **F9 desktop CONCLUIDO (marco 3.112):** financeiro (uContasService +
  uFrmContasPagar/Receber): baixa parcial (acumula VALOR_PAGO, mantem A
  ate quitar saldo VALOR+JUROS+MULTA-VALOR_PAGO), juros/multa informados na
  baixa (colunas VALOR_JUROS/VALOR_MULTA em CONTA_PAGAR/RECEBER,
  migration  26_contas_juros_multa.sql aplicada no DADOS.FDB + rollback;
  schema_canonico.sql regenerado), estorno total/parcial (reabre A e zera
  valores/data de pagamento; em receber limpa tambem DATA_RECEBIMENTO/
  VALOR_RECEBIDO), e lancamento com cliente/fornecedor opcional (nome/CPF-CNPJ,
  validado por empresa/tipo/ativo via ResolverPessoaId/ValidarPessoaVinculo).
  UI: botao Estornar + baixa com valor/juros/multa + vinculo opcional no Novo.
  7 testes novos em uContasTest (suite **463/463**); build 0/0; smoke das
  telas 16/17 OK (14 controles). Sem mudanca em API/Android; API 9000 nao
  reiniciada.
- **F4 desktop CONCLUIDO (marco 3.113):** CRUDs de Empresa, Grupo, Unidade,
  Condicao de Pagamento e Forma de Pagamento em Cadastros: 5 telas no padrao
  TfrmCadastroBase (`uFrmEmpresa/Grupo/Unidade/CondicaoPagamento/FormaPagamento`)
  ligadas ao menu (IDs 33-37) e ao catalogo de permissoes (40 telas, seeds
  007/020 aplicados no DADOS.FDB), com 5 Services transacionais e auditoria em
  `LOG_SISTEMA`, validacoes, unicidade e bloqueio de exclusao por vinculos
  (sem FK no banco, checagens nos Services); filtros com CAST padronizado em
  `VARCHAR(1000)` (corrige truncamento em filtro longo, com regressao em
  Unidade/Forma); 16 testes novos em `uCadastrosF4Test` (suite **479/479**;
  build 0/0, smoke 40/40 e E2E de UI temporario OK com banco limpo).
- **F7 desktop CONCLUIDO (marco 3.114):** relatorios operacionais e exportacao
  CSV/XLSX: novo `uRelatorioService.pas` (`TRelatorioService`) com 7 relatorios
  isolados por `EMPRESA_ID` (pedidos de venda, vendas por produto, contas a
  receber, contas a pagar, estoque atual, produtos e clientes), SQL
  parametrizado, filtros de periodo inclusivo/status/pesquisa, validacao de
  periodo no service, agregacao de vendas por produto (pedidos nao cancelados)
  e de estoque atual (quantidade/minimo/maximo/custo medio/valor/situacao),
  exportacao CSV (UTF-8 com BOM, `;`, CRLF, aspas, datas dd/mm/aaaa e decimais
  com virgula) e XLSX OpenXML real via `zipper` (6 partes, cabecalho congelado,
  strings inline e escape XML); `uFrmCentralRelatorios.pas/.lfm` ganharam
  combo de relatorio, periodo, status dependente do relatorio, pesquisa,
  Gerar, `DBGrid` de resultados e Exportar CSV/Excel com `TSaveDialog`
  protegidos por `PERM_VISUALIZAR`, mantendo o diagnostico dos modelos `.lrf`
  e o atalho do Mapa; 11 testes novos em `uRelatorioTest.pas` registrados em
  `Tests.lpi`/`uTestRunner.pas` (suite **490/490**; build 0/0, smoke 40/40 com
  a Central em 18 controles e E2E de UI temporario OK com exportacao CSV/XLSX
  conferida, banco limpo e arquivos removidos; `TESTE_TELAS_DESKTOP.md`
  regenerado). Sem mudanca em API/Android/schema/menu; API 9000 nao reiniciada
  (PID 7344, health ok/banco ok/pool 8).
- Proximo: itens restantes do roadmap (T5 cobertura de testes; F10 API/
  exclusao logica - definir abordagem), operacao/HTTPS real (proxy reverso na
  frente da API); provedor LLM externo pago segue opcional quando o usuario
  fornecer chave (nunca commitar).
- Bloqueios externos: credenciais sandbox MP + `PAG_WEBHOOK_SECRET` (nunca
  commitar), homologacao NFS-e real (CNPJ/IE/e-CNPJ/prefeitura/CSC), bats admin
  Firebird, teste do pacote `Deploy\ERP2026_Cliente.zip` em maquina limpa.

---

## Atualizacao 16/12/2026 (F8 desktop: reabrir orcamento salvo e converter)

- **F8 desktop (marco 3.103):** `TOrcamentoService.ListarAbertos` lista os
  orcamentos `STATUS='O'` da empresa e `CarregarOrcamento` carrega cabecalho e
  itens conferindo empresa/status (recusa ID inexistente ou fechado).
  `uFrmOrcamento` ganhou o botao "Abrir..." e um seletor modal criado por
  codigo (numero, data, cliente e total); ao abrir, preenche numero, data,
  cliente, itens, subtotal, desconto, total e observacoes. Com orcamento
  carregado, "Salvar" usa `AtualizarOrcamento` (preserva numero/data e nao
  duplica); "Gerar Pedido" converte o ID atual; "Cancelar" volta para novo.
- **Testes/validacao:** 3 testes novos em `uOrcamentoTest`
  (`TestOrcamentoListarECarregar`, `TestOrcamentoCarregarRecusas`,
  `TestOrcamentoReabrirAtualizarConverter`); `build_desktop.bat` **0/0**;
  `run_tests.bat` **418/418**. Smoke `telas_todas_ui.ps1 -ApenasId 8
  -SemEvidencia` 1/1 (27 controles); E2E temporario fora do repo abriu o app,
  clicou "Abrir...", confirmou o dialogo e viu o numero `F8UI*` no formulario,
  com limpeza conferida (0 sobras) e `TESTE_TELAS_DESKTOP.md` restaurado.
- **Escopo:** so desktop (`uOrcamentoService.pas`, `uFrmOrcamento.pas/.lfm`,
  `uOrcamentoTest.pas`); sem mudanca em API/Android/banco/schema; API 9000
  nao foi reiniciada.
- **Docs:** `ROADMAP_PRODUCAO.md` (F8 desktop concluido), `PLANO_E_LOG.md`
  3.103 e `COMUNICACAO_AGENTES.md`.

---

## Atualizacao 15/12/2026 (F8 Android: dashboard navegavel + consulta de clientes)

- **F8 Android (marco 3.102):** `DashboardActivity` agora abre
  `FinanceiroActivity` ao tocar no card de faturamento (e nos cards A receber
  e A pagar, que ganharam ids `cardAReceber`/`cardAPagar` e ripple);
  `ConsultarClientesActivity` deixou de ser orfa e virou o item de menu
  "Consulta de clientes (online)" (`action_consultar_clientes`).
- **Testes:** novo `DashboardActivityTest` (Robolectric, 3 casos: card
  faturamento -> Financeiro, cards A receber/A pagar -> Financeiro, item de
  menu -> ConsultarClientesActivity). `Scripts\run_tests_android.bat`
  BUILD SUCCESSFUL (app 12/12, 0 falhas); `Scripts\build_android.bat` OK.
- **Escopo:** so app Android (`DashboardActivity.java`, `menu_dashboard.xml`,
  `activity_dashboard.xml` e o teste novo); sem mudanca de API/banco/desktop.
- **Docs:** `ROADMAP_PRODUCAO.md` (F8 Android concluido), `PLANO_E_LOG.md`
  3.102 e `COMUNICACAO_AGENTES.md`.

---

## Atualizacao 15/12/2026 (D11 concluido + LLM local/HTTPS + bugs SQL)

- **D11 Android (`b486b99`):** `usesCleartextTraffic` como placeholder nos 3
  manifests (debug=true/release=false) no `build.gradle`; `values-night`
  corrigido para o lint release; `assembleDebug`/`assembleRelease` OK nos 3
  modulos; manifests mesclados conferidos; APKs release unsigned gerados.
- **D11 API (`d4b9762`):** `uMiddlewareCORS` com `ERP_CORS_ORIGEM` (lista
  ecoa so origem permitida com credentials e `Vary: Origin`; `*` em dev;
  vazio em producao fecha o CORS com aviso); `OPTIONS` 204;
  `ValidarConfiguracaoCORS`; `ERP_API_PORTA` (default 9000);
  `Scripts\testes\api_cors.ps1` (instancia temporaria 9001) OK;
  `api_assistente.ps1` valida `Vary`/origem; API 9000 reiniciada com aviso
  previo (PID 7616); `api_todos.ps1` 7/7.
- **IA (`80653a9`, `57089da`):** SQL de `ESTOQUE_BAIXO`/`MAPA_PRODUTOS`
  corrigido (`DESCRICAO`/`MAPA_PRODUCAO`); 5 testes novos (suite 415/415);
  HTTPS com `opensslsockets` e `DLLSSLName`/`DLLUtilName` apontando para
  `libssl-3.dll`/`libcrypto-3.dll` do pacote. Validado E2E com Ollama local
  (4 intencoes em `modo=LLM`), TLS contra api.openai.com sem chave (fallback
  por 401) e fallback com Pollinations; config temporaria removida.
- **Bateria final:** desktop 0/0; suite 415/415; Android BUILD SUCCESSFUL;
  api_todos 7/7; api_cors OK; schema_roundtrip/banco_fresco OK; API 7616
  health ok/pool 8.
- **Docs:** `CONFIGURACAO_AMBIENTE.md` (CORS, `ERP_API_PORTA`, Android
  debug/release, exemplos Ollama/Pollinations), `PLANO_E_LOG.md` 3.101,
  `ROADMAP_PRODUCAO.md` (D11 concluido), `COMUNICACAO_AGENTES.md`.

---

## Atualizacao 15/12/2026 (LLM externo opcional + icone IA no Bipe)

- **Bipe:** `AssistenteFlutuante.java` no pacote `erp2026_bipe`, instalado em
  `BipagemActivity` (tela BIPE) e `HistoricoActivity` (BIPE_HISTORICO); login
  sem icone; posicao por tela em SharedPreferences; chama
  `POST /api/assistente/perguntar`. `build_bipe.bat` BUILD SUCCESSFUL;
  `run_tests_android.bat` BUILD SUCCESSFUL.
- **LLM externo opcional:** `Desktop\src\Services\uAssistenteIALlm.pas`
  (OpenAI-compativel/chat completions; fphttpclient; timeout 500..30000ms;
  default `IA_MODO=SIMULADO`). Config por `CONFIGURACAO` ou env `ERP_IA_*`
  (env tem precedencia). Apenas classifica a pergunta em intencao
  whitelisted; SQL continua no `ExecutarIntencao` filtrado por `EMPRESA_ID`;
  falha/timeout/resposta invalida/fora da whitelist -> fallback local
  (`modo=SIMULADO`). Chave somente no header `Authorization`; corpo/erros/logs
  nao expoem a chave.
- **API:** `uRotasAssistente.pas` devolve `modo`; smoke valida
  `modo=SIMULADO`. API 9000 reiniciada com aviso previo no canal (PID 11544);
  `api_todos.ps1` 7/7 OK.
- **Validacao:** build desktop 0/0; suite 410/410 (novo
  `uAssistenteIATest.pas`); teste E2E com mock local OpenAI-compativel
  (sem token externo): API enviou Authorization/modelo corretos, retornou
  INADIMPLENTES/LLM e, apos limpar config, voltou a SIMULADO.
- **Docs:** `CONFIGURACAO_AMBIENTE.md` (secao Assistente de IA opcional),
  `PLANO_E_LOG.md` 3.100 e `COMUNICACAO_AGENTES.md`.

---

## Atualizacao 14/12/2026 (IA assistente + D11 parcial + API reiniciada)

- HEAD atualizado no git log -1; arvore limpa exceto tmp_shots/ (untracked, nunca commitar).
- API 9000 reiniciada com autorizacao do usuario: novo processo API\\bin\\ERP2026API.exe (PID 16456 na retomada), /api/health ok/pool 8. Ativos: POST /api/assistente/perguntar (JWT/sessao, JSON com decimal ponto) e CORS por ERP_CORS_ORIGEM (default *, Vary: Origin; credentials so com origem especifica). api_todos.ps1 7/7 OK apos o restart.
- IA MVP local/simulado (sem token externo): migration 025 (IA_CONHECIMENTO, IA_INTERACAO, IA_UI_PREF, 7 seeds globais) aplicada em DADOS.FDB; uAssistenteIAService com SQL whitelisted por EMPRESA_ID, feedback util/nao util, comando ensinar: frase = INTENCAO; uAssistenteWidget (botao IA flutuante, arrastavel, posicao/visibilidade em IA_UI_PREF por usuario+tela) instalado automaticamente nas telas ativadas via hook Screen.OnActiveFormChange (ignora login/splash/dialogos pequenos/Copiloto) e anexado explicitamente em Principal/PDV/Pedido/Mapa; Copiloto com botao Base de Conhecimento abrindo uFrmIAConhecimento (CRUD da empresa, globais somente leitura, resumo de interacoes); app Android com icone IA flutuante/arrastavel em todas as telas de BaseActivity e PDV Android com o mesmo icone (posicao em SharedPreferences).
- Validacao: build_desktop.bat 0/0; suite 400/400; run_tests_android.bat BUILD SUCCESSFUL; build_android.bat/build_pdv.bat BUILD SUCCESSFUL; schema_roundtrip.ps1 e banco_fresco.ps1 OK (55 tabelas/54 generators); api_todos.ps1 7/7 (novo api_assistente.ps1).
- Pendencias: D11 producao (HTTPS, ERP_CORS_ORIGEM real, remover cleartext por build), homologacao NFS-e/MP, bats admin Firebird, validacao do pacote em maquina limpa.

## Estado atual da sessão (22/11/2026)

**Últimos marcos:** 3.93 (tela resumida de nota de serviço + NFS-e no parser,
**abaixo**), 3.92 (NFS-e nacional + DPS off-line),
3.91 (`:pdv` na bateria/CI/docs), 3.90 (pagamentos MP
do outro agente), 3.89-fiscal (rastro de importação XML + mapeamento de
produto — §3.89 no `PLANO_E_LOG.md` por colisão de numeração), 3.87
(prompt completo de retomada + novos requisitos fiscais), 3.86
(pool/health da API — **a API caindo toda hora**), 3.85 (pagamentos PDV),
3.84 (cupom PDF), 3.83 (D10), 3.81 (homologação) e 3.80 (`:bipe`); 3.82 é
o app PDV mobile. O marco 3.86 está em `9fa4a87` (código + docs). Pode
haver commit de outro agente acima. Build: desktop **0/0** ·
suíte desktop **400/400** · `build_api.bat` **OK** (pare a API antes de
compilar, senão o `.exe` fica travado) · testes Android **9/9** ·
`build_bipe.bat` e `build_pdv.bat` **OK** (APKs de bipagem e PDV) · smoke de
telas **34/34** (inclui `Fiscal > Nota de Serviço`) · `permissoes_menu.ps1` **0 falhas** · `schema_roundtrip.ps1`
e `banco_fresco.ps1` **OK** (659 campos nos dois, diff vazio,
**52 tabelas / 51 generators**, acentos conferidos — reexecutados no 3.93) · na
API 9000: `api_todos.ps1` **6 smokes OK** (`api_clientes_crud.ps1`,
`api_auditoria.ps1` 6 logs, `api_estoque_service.ps1`,
`api_numeracao_empresa.ps1`, `api_paginacao.ps1`, `api_f1.ps1` 7 logs).
API no ar em **PID 4856** (rebuild do outro agente; não foi reiniciada
neste bloco) com o fix do pool, a Fase 0,
o fix de idempotência e o adapter Mercado Pago dele. `/api/health` =
`{"status":"ok","servico":"ERP2026API","banco":"ok","pool":"pool=8 conexoes, 1 em uso"}`;
com `ERP_DB_PATH` inválido devolve **503**. Carga final: 60/60 logins
sequenciais e **60/60 concorrentes (20 simultâneos, `KeepAlive=false`)**,
0 exceções, PID estável. `tmp_shots/` permanece untracked e não foi tocada.

> Se `git log -1` mostrar um hash diferente, o disco vence, como sempre.

### Em andamento (não commitado)

- Nada de código deste agente nesta retomada. Apenas leitura, verificação de
  baseline e atualização de docs/canal. `tmp_shots/` continua untracked.
  `Desktop\ERP2026.lps` e `Desktop\src\Views\uFrmNFe.lfm` seguem artefatos
  locais de outros agentes (não tocados).

### O que fechou nesta sessão (marco 3.93 — tela de serviço + NFS-e no parser)

| Item | Entrega |
|---|---|
| **Escopo** | Frente 5.3 do `PROMPT_RETOMADA_COMPLETO.md`: tela resumida de nota de serviço ligada a `TNotaSaidaServicoService` e ampliação do parser de XML de entrada para NFS-e nacional 1.01, integrada ao rastro/mapeamento do 3.89. Nenhum envio fiscal; `NFSE_MODO=SIMULADO` segue o padrão. |
| **Parser/importador** | `uNFeXmlService.pas` detecta `infNFSe`, lê `emit/DPS/serv/valores`, sintetiza 1 item de serviço (sem NCM/CFOP) e reaproveita `TNFeImportService.Importar`. Chave interna determinística `NFS` + SHA-1 (43 posições) cabe em `CHAVE_ACESSO`/`IMPORTACAO_XML_ITEM.CHAVE`; a chave original de 53 posições fica no log de auditoria. **Sem DDL nova.** |
| **Estoque/custo** | `TNotaEntradaService.SalvarItem` ganhou parâmetro opcional `AAtualizaEstoque=True`; itens de serviço gravam `ATUALIZA_ESTOQUE='N'` e `ATUALIZA_CUSTO='N'` somente no `INSERT`. Assinatura antiga continua válida. Nenhuma conta a receber é criada. |
| **Tela/permissões** | Nova `uFrmNotaSaidaServico.pas/.lfm` (criar/gerar XML/cancelar/listar, senha do PFX só em memória), item `Fiscal > Nota de Serviço`, catálogo `FISCAL / NOTA_SAIDA_SERVICO`, seeds idempotentes em `007_initial_data.sql` e `020_permissoes_telas.sql` (também aplicado em `DADOS.FDB`). Units registradas em `ERP2026.lpr/.lpi`; `MAPA_IDS_MENU.md` regenerado (ID 25). |
| **Validação** | Desktop `build_desktop.bat` **0/0**; suíte **400/400** (3 testes novos: parser NFS-e, rastro/importação sem estoque, reimportação recusada); `api_todos.ps1` **6 smokes OK**; ID do Mapa de Produção alinhado para **11** no smoke da Fase 6 e no mapa de menu; telas **34/34** (nova tela OK); `permissoes_menu.ps1`, `telas_adm_ui.ps1`, `schema_roundtrip.ps1` e `banco_fresco.ps1` **OK**. API 9000 em PID `4856`, `/api/health` `ok/banco=ok` — não foi parada, recompilada nem reiniciada. |
| **Fora do escopo** | Protocolo/adapters municipais, certificado real, Android/PDV/Bipe, rotas/middlewares, NF-e/NFC-e existentes, cenário fiscal 533/1014/3581, certificados/senhas/PDFs, `tmp_shots/` e arquivos sujos de outros agentes. Dependência nova: nenhuma. |

### O que fechou nesta sessão (marco 3.92 — NFS-e nacional + nota de serviço)

| Item | Entrega |
|---|---|
| **Escopo** | Frente 5.1 do `PROMPT_RETOMADA_COMPLETO.md`: nota de serviço "diverso"/resumida, DPS da NFS-e Nacional 1.01 off-line, modo de teste do desenvolvedor. Nenhum envio à prefeitura/SEFAZ em `SIMULADO`. |
| **Banco** | `Banco\024_nota_saida_servico.sql` (+ rollback): tabela `NOTA_SAIDA_SERVICO`, 2 índices únicos, generator e trigger; aplicada só em `DADOS.FDB`. Sementes `NFSE_*` também em `007_initial_data.sql` para banco fresco. `schema_canonico.sql` regenerado: 6 domains, 51 generators, 52 tabelas, 247 constraints, 78 índices, 61 triggers. |
| **Código** | `uNFSeXmlCrypto.pas` (única porta ACBr, `IFDEF ACBR`, `TDFeSSL` local com `cryOpenSSL`/`httpNone`/`xsLibXml2`/SHA256), `uTNFSeHelper.pas` (DPS 1.01, Id `DPS`+42 dígitos, retenções, validação estrutural), `uNotaSaidaServicoService.pas` (criar/gerar XML/cancelar, dedupe, auditoria `LOG_SISTEMA/NFSE`, sem estoque e sem contas a receber). |
| **Modo de teste** | `NFSE_MODO=SIMULADO` (padrão) gera e valida sem certificado e sem assinatura; `REAL` exige `-dACBr`, PFX e validação XSD. Senha de certificado **nunca** gravada no banco. Preferências lidas com `TConfiguracaoService.LerValor`. |
| **Ajuste Firebird 5** | Índice `UNIQUE` trata `NULL` como repetido; por isso `ID_DPS` é gerado já no `INSERT`, evitando que a segunda nota pendente estoure `UQ_NSS_EMP_ID_DPS`. |
| **Validação** | Desktop build **0/0** (com `-dACBr` nas units, verificado em projeto temporário fora do repo), suíte **397/397** (9 testes NFS-e novos), `schema_roundtrip.ps1`/`banco_fresco.ps1` **659 campos/diff vazio**, `api_todos.ps1` **6 smokes OK**, `/api/health` `ok/banco=ok` (PID `19612`, sem restart). Telas/permissões não reexecutadas: nenhuma alteração de menu/UI neste marco. |
| **Fora do escopo** | Tela de cadastro de nota de serviço, emissão/protocolo e integração com prefeitura ficam para o próximo marco; homologação real exige CNPJ/IE regulares, e-CNPJ A1, prefeitura habilitada e CSC próprios. Nada em `:pdv/**`, `:bipe/**`, NF-e/NFC-e existente, rotas/middlewares, cenário 533/1014/3581, `tmp_shots/` ou arquivos sujos do outro agente. |

### O que fechou nesta sessão (marco 3.91 — `:pdv` incluído na rotina)

| Item | Entrega |
|---|---|
| **Autorização** | Usuário confirmou explicitamente "pode fazer este procedimento no pdv", liberando a inclusão do app em build/CI/bateria/docs. O outro agente já havia avisado no canal (3.82) que o módulo estava fechado e testado no Samsung A55. |
| **Build** | Novo `Scripts\build_pdv.bat` (`gradlew :pdv:assembleDebug`), validado com `BUILD SUCCESSFUL`; APK em `Android\android\pdv\build\outputs\apk\debug\pdv-debug.apk` (7,05 MB). Nenhum `.java`/XML ou `settings.gradle` alterado. |
| **CI/bateria** | `.github\workflows\bateria.yml` (job `desktop-e-android`, self-hosted) passou a ter o passo "Build do app PDV (`:pdv`)" e o teste Android cobre `:app`, `:bipe` e `:pdv`; `Scripts\run_tests_android.bat` teve só o cabeçalho ajustado. CI continua sem recompilar/reiniciar a API. |
| **Docs** | `CHECKPOINT.md`, `PLANO_E_LOG.md` §3.91, `PROMPT_RETOMADA_COMPLETO.md`, `PROMPT_AMANHA.md` e `PROMPT_TESTES_FISCAIS_GRATUITOS.md` atualizados: a inclusão do `:pdv` não é mais "suspensa"; segue proibido editar o código dele sem pedido específico. |
| **Bateria** | `build_pdv.bat` **OK**, Android **9/9** (relatório JVM, 0 falhas), `api_todos.ps1` **6 smokes OK**, desktop build **0/0**, suíte **388/388**, telas **33/33**, permissões **0 falhas**, `schema_roundtrip.ps1` e `banco_fresco.ps1` **OK** (630 campos/diff vazio, 51 tabelas/50 generators). API `/api/health` `ok/banco=ok`, PID `10136`, sem restart. |
| **Escopo/numeração** | 3.90 foi tomado pelo outro agente (Mercado Pago), então este marco é 3.91. Nada em `Android\android\pdv\**`, `uRotasPDV.pas`, `uPagamentoService.pas`, migrações do PDV, cenário fiscal 533/1014/3581 ou arquivos do outro agente. `tmp_shots/` segue untracked. |

### O que fechou nesta sessão (marco 3.88-fiscal — rastro de XML + mapeamento de produto)

| Item | Entrega |
|---|---|
| **Motivo** | Requisito B/C do usuário: importar XML na nota de entrada verificando se o produto existe; se não existir, abrir tela para escolher compatível ou cadastrar novo; tabela com CNPJ do fornecedor, descrição original, produto da nota e classificação fiscal. |
| **Banco** | `Banco\023_importacao_xml.sql` + `023_importacao_xml_rollback.sql` aplicados no `DADOS.FDB`; `IMPORTACAO_XML_ITEM` com generator, índice único `(EMPRESA_ID, CHAVE, CODIGO_PRODUTO_NOTA)` e trigger. `schema_canonico.sql` regenerado pelo gerador oficial: **51 tabelas / 50 generators**; contagens ajustadas em `banco_fresco.ps1` e `executar_banco.bat`. |
| **Service** | `Desktop\src\Services\uImportacaoXmlMapService.pas`: grava o rastro por item (UPSERT reaproveita mapeamento anterior), lista pendências, busca compatíveis por descrição/NCM, escolhe produto existente (`Origem=XML`), cria produto pré-preenchido (`Origem=CADASTRO_MANUAL`, `SITUACAO=NOVO`) e ignora item. Toda escrita em transação com `IMPORTACAO_XML/MAPEAMENTO_PRODUTO` + `NOTA_ENTRADA_ITEM/U`. |
| **Integração** | `uNFeXmlService.Importar` grava o rastro de cada item (PENDENTE ou MAPEADO) e limpa o rastro em caso de compensação. `uFrmNotaEntrada` abre a nova tela modal `uFrmMapearProdutoXML` para as pendências após a importação; units registradas no `.lpr`/`.lpi`. |
| **Regras preservadas** | Nenhum produto é criado automaticamente pela importação; CATEGORIA/UNIDADE vêm do cadastro; isolamento por `EMPRESA_ID`; chave repetida continua recusada; nada em `:pdv/**`, `:bipe/**`, `uRotasPDV.pas`, cenário fiscal 533/1014/3581. |
| **Bateria** | Desktop `0/0` · suíte **388/388** (3 testes novos: rastro, compatível, produto novo/reprocessamento) · `api_todos.ps1` **6 smokes OK** · `schema_roundtrip.ps1` **630 campos/diff vazio** · `banco_fresco.ps1` **OK** · health `ok/banco=ok`. |
| **Numeração** | O outro agente já tinha tomado o §3.88 do log com o fix de idempotência (`b3dc8b6`); este marco fiscal é registrado como **§3.89 no `PLANO_E_LOG.md`**. A ordem futura passou a ser: 3.90 pagamentos Mercado Pago (outro agente) → 3.91 `:pdv` na bateria → **3.92 nota de serviço + XML → 3.93 nota de entrada ampliada**. |

### O que fechou nesta sessão (marco 3.87 — prompt de retomada + requisitos fiscais)

| Item | Entrega |
|---|---|
| **Motivo** | Usuário vai reiniciar a máquina e pediu um prompt para continuar depois, "lembrando de tudo que solicitei". |
| **Arquivo** | `PROMPT_RETOMADA_COMPLETO.md` — autocontido: regras de condução, estado do git/API, checklist pós-reboot, decisões já tomadas, bateria, limites e os novos requisitos fiscais. `PROMPT_AMANHA.md` passa a apontar para ele. |
| **Novos requisitos registrados** | (1) nota de serviço diverso + geração de XML (NFS-e nacional + provedores Sigcorp/Beta/NACIONAL, `TNFSeHelper`, `NFSE_*`, validação off-line); (2) nota de entrada com importação de XML que **verifica se o produto existe** e, se não existir, **abre tela para escolher compatível ou cadastrar novo**; (3) tabela `IMPORTACAO_XML_ITEM` com **CNPJ do fornecedor, descrição original da nota, produto da nota e classificação fiscal que veio** (migração aditiva `023`, `DEFAULT` antes de `NOT NULL`, ≤31 chars). |
| **Escopo** | Somente documentação/prompt. Nenhum código, migração, tela, build ou restart de API neste marco. Nada em `:pdv/**`, `uRotasPDV.pas`, `uConexao.pas`, cenário fiscal 533/1014/3581. `tmp_shots/` segue untracked. |
| **Ordem futura** | 3.88 tabela + mapeamento de produto; 3.89 nota de serviço + XML; 3.90 nota de entrada ampliada — cada um com bateria + commit + push. |

### O que fechou nesta sessão (marco 3.86 — API estável: pool/health)

| Item | Entrega |
|---|---|
| **Sintoma** | `/api/health` dizia `ok`, mas `POST /api/login` devolvia `TIBConnection : DoInternalConnect : -connection shutdown`; `isql` conectava normal. Aparecia "toda hora", inclusive no celular (outro agente relatou 3ª vez no canal). |
| **Causa raiz** | `TConexaoPool.Devolver` **destruía** a `TIBConnection` a cada requisição; com ~20 threads o fbclient local entrava em `connection shutdown` e derrubava as requisições. |
| **Correção** | `Devolver` só cancela a transação e **devolve a conexão viva** à vaga. `Obter` faz ping real (`SELECT 1 FROM RDB$DATABASE`) e renova os objetos Firebird se o socket morreu. `Conectar` tem retry com renovação. `/api/health` consulta o banco, devolve `"banco":"ok"` e **503** com a mensagem do erro quando falha. |
| **Arquivos** | `API\src\Config\uConexao.pas`, `API\ERP2026API.lpr`, `API\src\Middleware\uMiddlewareConexao.pas` (só comentário). Nenhum arquivo do outro agente foi tocado. |
| **Validação** | 3 janelas de restart avisadas no canal. Build OK. 20/20 e 60/60 logins sequenciais; 60/60 concorrentes com 20 simultâneos e `KeepAlive=false`, 0 exceções, PID 18576 estável; health 503 com banco inválido; `api_todos.ps1` 6 smokes OK; suíte desktop 385/385. |
| **Prompt fiscal** | `PROMPT_TESTES_FISCAIS_GRATUITOS.md` — bateria local/gratuita sem MEI e sem SEFAZ (pedido 1003, certificado autoassinado, validação XML, DANFE, importação de nota de entrada). Anota NFS-e futura com **Código do provedor** (Sigcorp/Beta/NACIONAL + padrão nacional) e nota de entrada de serviços/comunicação/internet/notas municipais — só documentação. |

### O que fechou nesta sessão (marco 3.83 — D10: CI e smokes unificados)

| Item | Entrega |
|---|---|
| **Canal** | Rotina formal de comunicação em `COMUNICACAO_AGENTES.md`: escrever ao iniciar/concluir cada bloco, ler antes de arquivo compartilhado, avisar antes de reiniciar a API e registrar "sem novidades". `PROMPT_AMANHA.md` reforça a regra. |
| **CI** | `.github\workflows\bateria.yml` (self-hosted): desktop/suíte/`:bipe`/`:app`/telas/permissões num job e `api_todos.ps1` noutro. Não recompila a API. |
| **API** | `Scripts\testes\api_todos.ps1` checa `/api/health`, executa os 6 smokes em ordem e falha na primeira erro; resultado local **6 smokes OK**. |
| **Escopo** | Nada em `uRotasPDV.pas`, `ERP2026API.lpr`, `:pdv/**`, manifest dele ou `Android\android\bipe\**`. API não foi reiniciada. |
| **Numeração** | 3.82 reservado ao PDV mobile do outro agente; este marco é 3.83. |

### O que fechou nesta sessão (marco 3.81 — preferência de homologação)

| Item | Entrega |
|---|---|
| **Onde fica** | Tabela `CONFIGURACAO`, campos `CHAVE`/`VALOR` da empresa da sessão: `NFE_AMBIENTE='2'` + `NFE_MODO='REAL'` liga; `NFE_MODO='SIMULADO'` desliga. |
| **Tela** | Checkbox em *Sistema > Configurações* ("Modo homologação (NF-e/NFC-e e PDV)"), lido das chaves reais e com mensagem de confirmação. |
| **Service** | `TConfiguracaoService.LerValor`, `HomologacaoAtiva`, `DefinirModoHomologacao`; auditoria `CONFIGURACAO/ALTERACAO` mantida. |
| **Efeito** | `TACBrHelper` e o PDV já lia as chaves: `Ambiente=2` + `ModoSimulado=False` envia para a SEFAZ de homologação; NF-e/NFC-e e cupom do PDV usam a mesma preferência. |
| **Teste** | `TestNFeModoHomologacao` valida ativação/desativação e restaura chaves, descrições e logs no `finally`. `build_tests.bat` passou a usar `-B` para não reaproveitar `.ppu` antigo. |
| **Verificação** | Desktop **385/385**, telas **33/33**, permissões **0 falhas**, schema/banco fresco **OK**, Android **9/9**, `build_bipe.bat` **OK**, 6 smokes da API **OK**. |
| **Bipe incluído** | A pedido do usuário, o app `:bipe` (marco 3.80, validado no Samsung A55) entra na bateria via `Scripts\build_bipe.bat`. Nenhum código de `Android\android\bipe\**` foi alterado; cenário fiscal preservado. |

### O que fechou nesta sessão (marco 3.79 — F1: CRUD completo na API)

| Item | Entrega |
|---|---|
| **Produtos** | `PUT/DELETE /api/produtos/:id` usam `TProdutoService`: validação do desktop, isolamento por empresa e logs `PRODUTO/U`/`PRODUTO/D`. |
| **Orçamentos** | Novos `TOrcamentoService.AtualizarOrcamento`/`ExcluirOrcamento`: só STATUS 'O', itens recalculados/substituídos na mesma transação e logs `PEDIDO_VENDA/U`/`D`. |
| **Vendas** | `POST /api/vendas` usa `TPedidoVendaService` com STATUS 'P', numeração e totais pelo Service, resposta 201 com `id`/`numero`/`subtotal`/`desconto`/`total` e log `PEDIDO_VENDA/INSERT`. |
| **Auditoria** | `TProdutoService` passou a auditar antes do `Commit`: novas variantes em `TRepositoryBase` mantêm I/U/D atômicos também na API. |
| **Smoke** | `Scripts\testes\api_f1.ps1` cobre os 5 endpoints e as 7 auditorias, com limpeza no `finally`. |
| **Verificação** | Desktop **384/384**, telas **33/33**, permissões **0 falhas**, schema/banco fresco **OK**, Android **9/9**, 6 smokes da API **OK**. |

### O que fechou nesta sessão (marco 3.78 — F9: fila offline com backoff e dead-letter)

| Item | Entrega |
|---|---|
| **F9 (Android)** | Migração v4 da outbox (`status`, `proxima_tentativa`); backoff 1/2/4/8/16 min, dead-letter após 5 falhas ou 4xx; `pendentes()` filtra o que pode enviar e `fila()` mostra tudo. |
| **Tela** | Card "Fila de envio" em `activity_sincronizacao.xml` com resumo, lista de itens, `Tentar novamente` e `Limpar falhas`. IDs antigos preservados. |
| **Controller** | `Sincronizacao.java` classifica falha transitória/permanente; `Resultado.resumo()` informa a fila. Sem retry em POST (não idempotente). |
| **Testes** | Android **9/9** (3 novos de retry/dead-letter + 1 de inflação da tela). |
| **Verificação** | Desktop **384/384**, telas **33/33**, permissões **0 falhas**, schema/banco fresco **OK**, `build_api.bat` **OK**, 5 smokes da API **OK**. |
| **Escopo** | Nenhum arquivo de `Android\android\bipe\**` tocado; canal avisado antes da parada da API. |

### O que fechou nesta sessão (marco 3.77 — D7 + D8 + F6)

| Item | Entrega |
|---|---|
| **D7 (banco)** | `Banco\script_completo.sql` reescrito com 2 `INPUT` relativos (`schema_canonico.sql` + `007_initial_data.sql`); sem migrations 002..008 nem caminhos absolutos. Teste isolado confirmou banco novo com acento correto. |
| **D8 (banco)** | `SET NAMES UTF8` no seed **e** `-ch UTF8` no isql (`executar_banco.bat` + `banco_fresco.ps1`); teste confere `Peça` = 4 caracteres / 5 bytes. |
| **F6 (API)** | `uPaginacao.pas`: `?pagina`/`?por_pagina` em vendas e financeiro devolvem `total`/`total_paginas`/`itens`; sem parâmetros, array de até 100 (contrato do app preservado). |
| **Smoke** | `api_paginacao.ps1`: contrato legado, páginas, total, página além do fim, parâmetros inválidos e isolamento por empresa. |
| **Verificação** | Desktop **384/384**, telas **33/33**, permissões **0 falhas**, schema/banco fresco **OK**, Android **OK**, 5 smokes da API **OK**. |

### O que fechou nesta sessão (marco 3.76 — D5 + F5: estoque e numeração)

| Item | Entrega |
|---|---|
| **D5 (API)** | `POST /api/estoque/movimento` usa `TEstoqueService.RegistrarMovimento`: validação de produto por empresa, saldo atualizado pela trigger `TRG_MOVEST_AI`, auditoria atômica `MOVIMENTO_ESTOQUE/INSERT` e HTTP 400 para erros de validação. Resposta 201 agora devolve o `id`. |
| **F5 (API)** | `ProximoNumero` filtra por `EMPRESA_ID`, igual ao desktop; número 990000 de outra empresa não interfere na sequência da empresa 1. |
| **Smokes** | `api_estoque_service.ps1` (201, saldo 0→3, 1 log, 400 para outra empresa/quantidade zero) e `api_numeracao_empresa.ps1` (2 → fantasma 990000 → 3), todos com limpeza no `finally`. `api_auditoria.ps1` ajustado ao `INSERT` do Service e mantido em 6 registros. |
| **Verificação** | Desktop **384/384**, telas **33/33**, permissões **0 falhas**, schema/banco fresco **OK** (585 campos), Android **OK**, API recompilada e 4 smokes **OK** na 9000. |

### O que fechou nesta sessão (marco 3.75 — testes dos apps Android no emulador)

| Item | Entrega |
|---|---|
| **`:bipe` no emulador** | AVD Pixel_9 + API na 9000 via `10.0.2.2`: login, bipagem `DUPLICADO`, **fila offline validada na prática** (API reiniciou no meio e o app reenviou sozinho), histórico do servidor com 95 registros. Falta só aparelho físico com leitor/câmera. |
| **`:app` no emulador** | Login → dashboard com dados reais da API e aba Vendas funcionando. |
| **Coordenação** | `Documentacao\COMUNICACAO_AGENTES.md` para os dois agentes registrarem o que fazem em paralelo. |

### O que fechou nesta sessão (marco 3.74 — D4: auditoria nas rotas da API)

| Item | Entrega |
|---|---|
| **D4 (API)** | `DELETE /api/clientes` auditado (`PESSOA/D`); `POST /api/produtos`, `POST /api/estoque/movimento`, `POST /api/orcamentos` e `/:id/converter` gravam `LOG_SISTEMA` com empresa/usuário do JWT na mesma transação. IDs de produto/movimento lidos do generator e ligados por parâmetro ao log. |
| **Service** | `TPessoaService.Inserir/Atualizar` passaram a auditar **antes** do `Confirmar` (o log ficava depois do commit e podia sumir); sem duplicação nas rotas, porque o middleware JWT já preenche a sessão por thread. |
| **Smoke** | API temporária na 9010: cliente → produto → estoque → orçamento → converter → excluir cliente. `isql` confirmou 6 logs (cliente I/D, produto I, estoque I, orçamento I/converter); limpeza de dados e logs no `finally`. |
| **Regressão** | `TestBiparFluxoCompleto` trocou o código fixo `T999999` por `NovoCodigo('INV')`: o smoke do `:bipe` tinha criado um talão real com aquele código e a suíte via `DUPLICADO` onde esperava `INVALIDO`. |
| **Verificação** | Desktop **384/384**, telas **33/33**, permissões **0 falhas**, schema/banco fresco **OK** (585 campos), Android **OK**, API recompilada e `api_clientes_crud.ps1` **OK** na 9000. |

### O que fechou nesta sessão (marco 3.72 — F4 + D9: API de clientes e índices únicos)

| Item | Entrega |
|---|---|
| **F4 (API)** | `POST /api/clientes` usa `TPessoaService` e devolve `{"id":...}` (201); novo `PUT /api/clientes/:id` edita campos parciais (confere empresa + `TIPO='C'`, validação e auditoria no Service); `GET /:id` passou a devolver `telefone`. `DELETE` segue parametrizado e no escopo da empresa. |
| **D9 (banco)** | `Banco\021_indices_unicos.sql` + rollback com `UQ_USUARIO_EMPRESA_LOGIN`, `UQ_PESSOA_EMPRESA_TIPO_CPF` (composto com `TIPO`, para não quebrar `TestPermitirMesmoCpfTiposDiferentes`) e `UQ_PEDIDO_VENDA_EMPRESA_NUMERO`. A migration remove duplicatas sem vínculo antes de criar os índices; backup `Backups\DADOS_20261121_164032.fbk`. Aplicada e conferida no `DADOS.FDB` real; `schema_canonico.sql` acompanha. |
| **Android** | `Sincronizacao.java` usa o `id` devolvido pelo POST (não casa mais nome+CPF); servidor falso do teste devolve `id:77`. `run_tests_android.bat` OK. |
| **Verificação** | Novo `Scripts\testes\api_clientes_crud.ps1`: POST→ID, GET/PUT, CPF duplicado 400 e limpeza no `finally`. `uPessoaTest` ajustado ao piso de 8 clientes após a limpeza D9; `banco_fresco.ps1` ajustado a 48 generators (D3 fundiu CLIENTE+FORNECEDOR). Suíte **384/384**, telas **33/33**, permissões **0 falhas**. |
| **Ajuste `:bipe`** | Alterações pendentes no app de bipagem (campo Empresa no login, limpeza do histórico ao trocar de empresa, leitor com Tab e mensagem de erro da API) foram lidas, compiladas e incluídas. |

> O rollback de D9 remove só os índices: as duplicatas eliminadas não voltam
> (restaure o backup gbak se precisar delas).

### O que fechou nesta sessão (marco 3.71 — app Android de bipagem)

| Item | Entrega |
|---|---|
| **Motor compartilhado** | `uProducaoBipagem.ExecutarBipagemTalao` concentra a máquina de estados (GERADO/IMPRESSO→EM_PRODUCAO→CONCLUIDO), auditoria `TALAO_BIPAGEM` e transação; `TProducaoService.BiparTalao` e a API chamam a mesma unit — regra única, sem duplicação. |
| **API** | `POST /api/producao/bipar {codigo, origem?}` em `uRotasProducao.pas`, JWT + `EMPRESA_ID`/`USUARIO_ID` do token via `uMiddlewareSessao`; retorna `resultado` (OK/DUPLICADO/INVALIDO), descrição do talão e novo status. |
| **App `:bipe`** | Novo módulo Gradle `Android/android/bipe` (`com.example.erp2026_bipe`): login com URL do servidor, bipagem por teclado (leitor USB/BT ou digitação + Enter), câmera via ZXing (`zxing-android-embedded`), bipe sonoro distinto por resultado, contadores do turno e histórico SQLite (50). Sessão expirada volta ao login. |
| **Verificação** | `:bipe:assembleDebug` OK → `bipe/build/outputs/apk/debug/bipe-debug.apk`; testes Android do app base **OK**; desktop **0/0** e suíte **384/384** mantidos. README do app em `Android/android/bipe/README.md`. |

> Ainda falta teste de ponta a ponta do app num aparelho/emulador com a API
> no ar — o contrato foi validado por compilação e pelo smoke da API.

### O que fechou nesta sessão (marco 3.70 — D3: API com Services)

| Item | Entrega |
|---|---|
| **Build (D3)** | `Scripts\build_api.bat` passou a incluir `Desktop\src\Repositories` e `Desktop\src\Services`. `API\src\Config` continua na frente para não trocar o pool da API pelo singleton do desktop; sem ACBr/LazReport. |
| **Sessão por thread** | `uSessao` ganhou `DefinirContexto`/`LimparContexto` com `threadvar`: `GetInstance` prefere o contexto da thread; o desktop segue no singleton. Novo `uMiddlewareSessao` (depois do JWT) preenche empresa/usuário com as claims do token e limpa no `finally`; `/api/health` e `/api/login` ficam isentos. |
| **Rotas** | `GET /api/clientes` e `GET /api/clientes/:id` usam `TPessoaService` em vez de SQL inline; a rota só confirma que o registro é cliente da empresa autenticada. |
| **Verificação** | API compila; health `ok`, login empresa 1, 10 clientes e detalhe OK; desktop **0/0**; suíte **384/384**. Commit `f1b19ef` (junto com os arquivos do módulo Android de bipagem que estavam no working tree). |

> Também entraram no histórico os commits do app de bipagem: extração do motor
> compartilhado `uProducaoBipagem` (`f651c0f`) e endpoint
> `POST /api/producao/bipar` (`9dee0fd`).

### O que fechou nesta sessão (marco 3.69 — isolamento por empresa, T4)

| Item | Entrega |
|---|---|
| **Copiloto (T4)** | `uCopilotoERP`: todas as 12 consultas filtram `EMPRESA_ID = :EMP` (incluindo subconsultas, `UNION` e `LEFT JOIN` de estoque); o parâmetro é ligado em `ExecutarSQL` com a empresa da sessão. |
| **Produção (T4)** | `uProducaoService`: mapa, pedido, item, talão, bipagem, consumo e ficha técnica filtram/verificam a empresa em consultas e gravações por ID. `CriarMapa` recusa pedido de outra empresa (mudança de comportamento em relação ao marco 3.50). |
| **Bipagem e caixa (T4)** | `uFrmBipagem` isola o histórico por `TALAO.EMPRESA_ID` (ou `USUARIO.EMPRESA_ID` quando `TALAO_ID = 0`, pois `TALAO_BIPAGEM` não tem `EMPRESA_ID`); `uCaixaService` isola movimentos/resumo via `JOIN CAIXA`. |
| **Testes** | `TestMapaEscopoEmpresa` passou a exigir recusa; novo `TestIsolamentoEmpresaProducao` cria mapa/talão de outra empresa e verifica que não são vistos nem alterados, com limpeza no `finally`; teste do Copiloto liga `:EMP`. Suíte **384/384**. |
| **Verificação** | desktop **0/0**, API compilada, Android OK, telas **33/33**, permissões de menu **0 falhas**. Commit `5d17e17`. |

### O que fechou nesta sessão (marco 3.68 — permissões em todas as telas, T1)

| Item | Entrega |
|---|---|
| **Catálogo** | `uPermissao.CATALOGO_TELAS` com as 33 telas do menu (classe, módulo, tela, descrição); `PermissaoDaTela` e acesso ao catálogo para testes/seed. |
| **Falha fechada** | `uFrmPrincipal.AbrirFormulario` consulta o catálogo e bloqueia tela sem permissão de visualizar; o menu desabilita itens não permitidos. `uFrmCadastroBase` aplica permissão a Novo/Editar/Excluir e gravação; `uPermissaoUI.AplicarPermissaoAcao` cobre ações de PDV, NF-e, notas, compras, pedidos, orçamento, contas e estoque. |
| **Módulos** | Consumo → `SUPRIMENTOS`, Lista de Pedidos → `VENDAS`, Central de Relatórios → `RELATORIOS`. |
| **Banco** | `Banco\020_permissoes_telas.sql` semeia o grupo 1 em todas as telas de forma idempotente; `007_initial_data.sql` acompanha. |
| **Testes** | catálogo completo, seed e falha fechada (383 no total) + `Scripts\testes\permissoes_menu.ps1` (0 falhas). Commit `cddf5c6`; docs dos prompts mobile em `fca106c`. |

### O que fechou em 15/11 (marco 3.67 — NFC-e no PDV)

| Item | Entrega |
|---|---|
| **Service (F3)** | `TACBrHelper.CamposFaltandoDestinatario(pedido, modelo)` concentra a regra do destinatário **fora** do bloco `{$IFDEF ACBR}`: na NF-e (55) destinatário e endereço completo são obrigatórios; na NFC-e (65) o destinatário é opcional (só é exigido com CPF/CNPJ) e o endereço não é cobrado. `EmitirReal` usa essa função (sem regra duplicada) e `ValidarNFe`/`ValidarNFCe` conferem o destinatário antes do ACBr. |
| **Modelo 65** | `Dest`/`EnderDest` só são preenchidos quando existem; sem identificação, `idDest` fica `doInterna` e o bloco `Dest` sai vazio no XML do cupom. |
| **Configuração fiscal** | `CarregarConfiguracaoFiscal` lê da `CONFIGURACAO` as chaves `NFE_CERTIFICADO`, `NFE_AMBIENTE`, `NFE_MODO`, `NFCE_ID_CSC`, `NFCE_CSC` (empresa antes da global) e a UF da `EMPRESA`. `NFE_MODO=REAL` desliga a simulação; qualquer outro valor mantém. **A senha do certificado nunca fica no banco** — é pedida na hora da emissão. |
| **Tela** | `uFrmPDV`: checkbox **"Emitir NFC-e ao finalizar"** no painel de ações; `btnFinalizar` guarda o ID de `SalvarVenda` e emite **depois** de gravar a venda. Modo real: senha via `InputQuery`, transmissão, aviso se não autorizou e cupom em PDF (`GerarDANFEPDF` + `OpenDocument`). Modo simulado: mostra a chave e avisa que nada foi à SEFAZ. Falha na emissão **não desfaz a venda** (a mensagem orienta reemitir pela tela de NF-e). O `pnlDireita` ganhou altura para o checkbox não cortar os botões. |
| **Teste** | `TestNFeDestinatarioOpcionalNFCe` (cliente com CPF e sem endereço: NFC-e não acusa falta; NF-e aponta `ENDERECO`/`CIDADE`) e `TestNFeCarregarConfiguracaoFiscal` (5 chaves lidas, originais restauradas no `finally`). Suíte **380/380**. Smoke de telas **33/33** com o checkbox visível na evidência do PDV. |
| **Aviso eliminado** | "Function result does not seem to be set" em `ValidarNFe`/`ValidarNFCe` — o `Result` passa a ser inicializado. Build desktop **0/0** sem avisos do compilador. |

> O **F3 fiscal está fechado**: CC-e + inutilização + manifestação (3.65),
> DANFE/cupom em PDF (3.66) e NFC-e no PDV (3.67).

### O que fechou nesta sessão (marco 3.66 — DANFE/cupom em PDF)

| Item | Entrega |
|---|---|
| **DANFE (F3)** | `TACBrHelper.GerarDANFEPDF(chave)` gera o DANFE (modelo 55) ou o cupom (modelo 65) a partir do XML autorizado: procura `NOTA_SAIDA.XML_ARQUIVO`, depois `<chave>.xml`, `<chave>-nfe.xml` e `<chave>-nfce.xml` em `CaminhoSalvar`; usa `TACBrNFeDANFeFPDF`/`TACBrNFCeDANFeFPDF` e devolve o caminho do PDF (`<chave>-nfe.pdf`/`-nfce.pdf`). Em modo simulado devolve `''`. |
| **Sem pacote novo** | As units FPDF entraram em `OtherUnitFiles` do `ERP2026.lpi` (`C:/ACBr/Fontes/ACBrDFe/ACBrNFe/DANFE/NFe/FPDF` e `.../NFCe/FPDF`), sem registrar/instalar pacote no Lazarus; `ACBr_fpdf*` vêm do `ACBrComum`, já dependência do `ACBr_NFe`. |
| **Tela** | Botão **DANFE** na segunda linha de `uFrmNFe`: exige chave de 44 dígitos do pedido, avisa em modo simulado e, no modo real, gera o PDF, mostra o caminho e abre no leitor padrão (`OpenDocument`). |
| **CLI** | `ERP2026.exe --danfe=<chave>` reimprime off-line a partir do XML salvo; grava `bin\nfe\danfe_<chave>.txt` com OK/ERRO e retorna 0/1/2. |
| **Teste** | `TestNFeDANFEChaveInvalida` (chave curta) e `TestNFeDANFEModoSimulado` (não gera arquivo). Suíte **378/378**. Verificação manual: `--danfe=35261100000000000191550010000000051021906712` gerou um PDF válido de 7.155 bytes a partir do XML existente. |

### O que fechou nesta sessão (marco 3.65 — CC-e, inutilização e manifestação)

| Item | Entrega |
|---|---|
| **Service (F3)** | `TACBrHelper.EnviarCartaCorrecao(chave, correção, sequência)`, `InutilizarNumeracao(modelo, série, inicial, final, ano, justificativa)` e `ProximaSequenciaCce(chave)`. Validação antes do envio: chave de 44 dígitos, correção 15..1000, sequência 1..20, modelo 55/65, faixa final ≥ inicial, justificativa 15..255. |
| **Modo real** | `CartaCorrecaoReal` (evento `teCCe`, sucesso `cStat` 135/136/155) e `InutilizarReal` (`cStat` 102/563) sob `{$IFDEF ACBR}`; ambos auditam em `LOG_SISTEMA` (`NFE/CCE` e `NFE/INUTILIZACAO`) com chave, sequência, protocolo e `cStat`. Em simulação devolvem `False`, como o cancelamento. |
| **Sequência da CC-e** | Derivada de `LOG_SISTEMA` (`TABELA='NFE'`, `OPERACAO='CCE'`, `DADOS_NOVOS CONTAINING <chave>`), limitada a 20 — sem coluna nova no banco. |
| **Tela** | Segunda linha na toolbar de `uFrmNFe` (`pnlBotoes.Height=72`): **Carta de Correção** (chave do pedido selecionado), **Inutilizar** (modelo + `série/ano/inicial/final` + justificativa) e **Manifestar** (chave digitada + tipo 1..4). `PrepararEnvioReal` centraliza certificado/senha. |
| **Teste** | 7 testes novos em `uNFeTest`: correção curta, chave inválida, CC-e simulada, justificativa curta, faixa/modelo inválidos, inutilização simulada e sequência da CC-e (2 eventos → 3). Suíte **376/376**. |
| **Limpeza** | `LOG_SISTEMA` sem resíduo de `CCE`; warning de range check (`cStat 563`) corrigido com comparação explícita; `LNotaId` em `Int64`/`AsLargeInt`. |

### O que fechou nesta sessão (marco 3.64 — materialização da NF-e autorizada)

| Item | Entrega |
|---|---|
| **Service (F2)** | `TNotaSaidaService.MaterializarAutorizada` cria/reaproveita a `NOTA_SAIDA` do pedido, grava número/série/modelo/chave/protocolo/XML da SEFAZ e fatura (estoque + contas a receber). `Faturar` preserva a chave/protocolo já gravados em vez de gerar uma chave de homologação. Recusa materializar duas vezes o mesmo pedido. |
| **Pré-envio** | `VerificarSaldoPedido` confere o estoque antes de transmitir; sem saldo, nada é enviado à SEFAZ. |
| **XML** | `EmitirReal` salva o XML em `CaminhoSalvar\<chave>.xml` e grava o nome em `NOTA_SAIDA.XML_ARQUIVO`; auditoria `NOTA_SAIDA/NFE_AUTORIZADA`. |
| **Tela** | `uFrmNFe` mostra o número da nota de saída materializada. |
| **Teste** | `TestSaidaMaterializarAutorizada` (chave/protocolo, estoque, financeiro, pedido Faturado e recusa de dupla materialização). Suíte **369/369**. |

### O que fechou nesta sessão (marco 3.63 — importação real de XML)

| Item | Entrega |
|---|---|
| **Service (F1)** | `uNFeXmlService` lê o XML sem fcl-xml (BOM/namespace/entidades), localiza fornecedor por CNPJ e produto por código, grava a nota via `TNotaEntradaService` e recusa chave repetida; falha no meio remove a nota parcial. |
| **Fiscal** | `SalvarItem` aceita NCM/CFOP/CST do documento, que prevalecem sobre o cadastro. |
| **Telas** | `uFrmNotaEntrada.ImportarXML` e `TACBrHelper.ImportarXML` usam o Service; a View perdeu os auxiliares de tag. |
| **Teste** | `TestNFeImportarXmlNotaEntrada` (XML prefixado, entidades, fiscal, auditoria e duplicidade) e `TestImportarXmlRecusaInvalido`. Suíte **368/368**. Commit `0c539c3`. |

### O que fechou nesta sessão (marco 3.62 — login por empresa)

| Item | Entrega |
|---|---|
| **Credenciais (T2)** | `uFrmLogin` não pré-preenche mais `admin`/`admin123`. |
| **Login desktop (T3)** | `BuscarPorLogin(login, empresa_id)`; sem empresa, login repetido em duas empresas levanta `ELoginAmbiguo` e a tela pede o código. |
| **Login API (F7)** | `POST /api/login` aceita `empresa_id` (número ou string); sem ele, ambiguidade devolve 400 com a lista de empresas; com ele, filtra `EMPRESA_ID`. |
| **Teste** | `TestLoginAmbiguoPorEmpresa` cria/limpa usuários temporários em duas empresas. Suíte **367/367**. Validação manual: 200/200/401 na API e 400 `(1, 2)` no cenário ambíguo. Commit `1cec868`. |

### O que fechou nesta sessão (marco 3.61 — API: pool e health check)

| Item | Entrega |
|---|---|
| **Conexões (D6)** | `uMiddlewareConexao` devolve a conexão da thread ao pool no fim de cada requisição; transação pendente sofre `Rollback` e a conexão é fechada. Health confirmou `0 em uso` após login e três GETs. |
| **Health** | `GET /api/health` público devolve `status`, serviço e descrição do pool. O thread principal libera a vaga após a checagem inicial. |
| **Android (D12)** | `ApiClient.ping` consulta `/api/health`; a tela de configuração só aceita 2xx, sem falso positivo de 404. |
| **Teste** | API compila; health 200; suíte desktop 366/366; testes Android OK. Commit `7bffb94`. |

### O que fechou nesta sessão (marco 3.60 — configuração por ambiente)

| Item | Entrega |
|---|---|
| **Banco (Desktop/API)** | `uConexao` lê `ERP_DB_HOST`, `ERP_DB_PATH`, `ERP_DB_USER`, `ERP_DB_PASSWORD`, `ERP_DB_PORT`; `Conectar` usa os campos em vez de valores fixos. Sem `ERP_DB_PATH`, usa `<pasta do exe>\..\..\Banco\dados.fdb`. |
| **JWT (API)** | `ERP_JWT_SECRET` (mín. 32 chars) e `ERP_JWT_EXPIRACAO_HORAS` (1..720, padrão 8). Em produção (`ERP_AMBIENTE=producao`/`ERP_PRODUCAO=1`) a API não sobe com o segredo padrão: erro claro e saída com código 2. Em dev, aviso único no `stderr`. |
| **Documentação** | `Documentacao\CONFIGURACAO_AMBIENTE.md` com todas as variáveis e exemplo de produção. |
| **Teste** | Conexão padrão resolveu `Banco\dados.fdb`; `ERP_DB_PATH` inválido derrubou só a conexão; produção sem segredo saiu com código 2 e com segredo subiu. Build desktop 0/0 e suíte 366/366. Commit `0e0d245`. |

### O que fechou nesta sessão (marco 3.59 — backup e restauração do banco)

| Item | Entrega |
|---|---|
| **Backup** | `Scripts\backup_banco.bat [pasta]` usa `gbak -b -g` e grava `DADOS_AAAAMMDD_HHMMSS.fbk` em `Backups\` (ou pasta informada), sem apagar backups antigos. |
| **Restauração** | `Scripts\restaurar_banco.bat <arquivo.fbk> [destino.fdb] [forcar]` usa `gbak -c`; destino padrão `Banco\DADOS_RESTAURADO.FDB` e só sobrescreve com `forcar`. |
| **Configuração** | `ERP_DB_USER`, `ERP_DB_PASSWORD` e `ERP_FB_BIN`; padrões `SYSDBA`/`masterkey` e `C:\Program Files\Firebird\Firebird_5_0`. |
| **Teste** | Backup de 362.496 bytes; restauração em `%TEMP%` concluída; banco restaurado respondeu 5 pedidos; temporário removido. `Backups/` e `*.fbk` no `.gitignore`. Commit `66efaa7`. |

### O que fechou nesta sessão (marco 3.58 — cenário fiscal de teste completo)

| Item | Entrega |
|---|---|
| **Script idempotente** | `Scripts\preparar_cenario_fiscal.sql` cria ou reutiliza cliente, produto fiscal, produto, pedido e item completos na empresa 1, com marcadores fixos (CPF `529.982.247-25`, `CEN-FISCAL`, `CEN-FISCAL-01`); rodar de novo devolve o mesmo pedido e não duplica. |
| **Cenário** | Cliente em MG (`RG_IE='ISENTO'`, endereço completo); `PRODUTO_FISCAL` com NCM `61091000`, CEST `2806300`, CFOP `6102`, CST 00/01/01 e alíquotas 12/1,65/7,6; produto a R$ 50,00; pedido `CEN-FISCAL-01` com 2 × R$ 50,00 = R$ 100,00. Exercita operação interestadual sem tocar no produto 1 nem nos pedidos legados. |
| **Resultado** | Pedido **3581**: `Scripts\validar_nfe.bat 3581` → `OK` (XML assinado/validado localmente); `... todos` → **2 OK, 3 ERRO** (1003 e 3581 OK; 997/998/1000 seguem legados incompletos). `NUMERO_NFE`/`CHAVE_NFE` do 3581 permanecem nulos. |
| **Teste ajustado** | `TestIntegridade018` exigia exatamente 9 clientes/2 fornecedores globais; agora exige **ao menos** esses totais, tolerando dados reais persistentes. Demais checagens (órfãos e tabelas antigas) inalteradas. Build **0/0** e suíte **366/366**. Commit `90e583c`. |

### O que fechou nesta sessão (marco 3.57 — validação da NF-e em lote)

| Item | Entrega |
|---|---|
| **CLI em lote** | `--validar-nfe=todos` percorre os pedidos da empresa em ordem de ID, valida cada um isoladamente (um erro não interrompe os demais) e grava um relatório único em `Desktop\bin\nfe\validacao_todos.txt` com cabeçalho, linha por pedido (OK com número/série/chave ou ERRO com a mensagem) e o resumo `N OK, M ERRO`. |
| **Exit code** | O modo lote retorna **0** só se todos passarem e **1** se houver qualquer erro; uso inválido continua **2**. |
| **Wrapper** | `Scripts\validar_nfe.bat` aceita `todos` e agora propaga o `ERRORLEVEL` com `exit /b %RC%` (antes o `endlocal` descartava o código). |
| **Resultado** | **1 OK, 3 ERRO**: 1003 OK; 997 sem `NUMERO`; 998 e 1000 sem `NUMERO`/`BAIRRO`. São pedidos legados com cadastro incompleto, fora do cenário fiscal; nada é persistido. Build **0/0** e suíte **366/366**. Commit `3a475cf`. |

### O que fechou nesta sessão (marco 3.56 — validação local da NF-e)

| Item | Entrega |
|---|---|
| **Validação sem SEFAZ** | `uACBrHelper.ValidarNFe(APedidoId)` chama `EmitirReal(..., ASomenteValidar=True)`, que monta o XML, assina (se houver certificado), valida contra os schemas e **não envia nada**. `ConfigurarACBr(AExigirCertificado)` permite validar sem A1. Sem certificado, os dados fiscais são conferidos e a mensagem explica que o schema exige `Signature`. |
| **CLI** | `ERP2026.exe --validar-nfe=<id> [--cert=<pfx>] [--senha=<senha>]` grava `Desktop\bin\nfe\validacao_<id>.txt` e retorna **0** (ok), **1** (erro) ou **2** (uso). Aceita `ERP_NFE_CERT`/`ERP_NFE_SENHA`; `Scripts\validar_nfe.bat` embrulha a chamada e mostra o resultado. |
| **Tela** | Botão **Validar dados** em `uFrmNFe` pede certificado/senha, mostra número, série e chave e avisa que nada foi enviado à SEFAZ. |
| **Certificado de teste** | `Scripts\gerar_certificado_teste.ps1` gera PFX autoassinado (CNPJ no subject; padrão `00000000000191`/`teste123`) só para validação local; **não vale para a SEFAZ**. |
| **Dados de homologação** | `Scripts\preparar_dados_nfe.sql` preenche só campos vazios da `EMPRESA` id 1 (CNPJ de teste) e usa `CRT=3` (Regime Normal) para combinar com o CST 00 do produto. Pedido 1003, cliente 1340 e produto 1066 já estavam completos. |
| **Correções de mapeamento** | `dEmi := Now` (antes `Date`, gerava `dhEmi` 00:00:00) e `indIEDest=inIsento`/`IE='ISENTO'` quando a IE do cliente é ISENTO (antes caía em não contribuinte). |
| **Resultado** | Build desktop **0/0**; suíte **366/366**; `Scripts\validar_nfe.bat 1003` retornou `OK` (XML assinado e validado localmente) e o pedido 1003 permaneceu com `NUMERO_NFE=4` (validação não persiste). Commits `81f63ab` (código/scripts) e `9937966` (código de saída do CLI). |

### O que fechou nesta sessão (marco 3.55 — integração real da NF-e)

| Item | Entrega |
|---|---|
| **ACBr instalado** | Clone em `C:\ACBr`; pacotes `ideintf`, `laz_synapse`, `PCNComum`, `ACBrComum`, `ACBrOpenSSL`, `ACBrDiversos`, `ACBrTCP`, `ACBrSerial`, `ACBr_Integrador`, `ACBrDFeComum` e `ACBr_NFe` compilados com `lazbuild`; `ACBr_NFe` registrado no Lazarus. |
| **Helper real** | `uACBrHelper` ganhou `ModoSimulado` (padrão `True`, preserva os testes), `CaminhoSchemas`, `CaminhoSalvar`, `IdCSC`/`CSC` e, sob `{$IFDEF ACBR}`, `EmitirReal`/`ConsultarReal`/`CancelarReal`/`ManifestarReal`. Emissão mapeia empresa/cliente/itens (NCM, CEST, CFOP, CST/CSOSN, alíquotas, pesos, unidade, cidade IBGE), valida dados fiscais com mensagens claras, calcula ICMS/PIS/COFINS e totais, envia síncrono (`Enviar(1, False, True)`) e só persiste/audita após autorização (`cStat` 100/150). Consulta/cancelamento/manifestação usam a chave de 44 dígitos e o protocolo obtido na consulta. |
| **Tela** | `uFrmNFe` ganhou `chkSimulado` (desmarcado = modo real), UF lida de `EMPRESA`, paths `bin\schemas`/`bin\nfe`, senha do certificado via `InputQuery` e `FormDestroy` com `FreeAndNil(FACBr)`. Em simulação, passa certificado/senha fictícios para satisfazer `ValidarConfiguracao`. |
| **Projeto/recursos** | `ERP2026.lpi` com `ACBr_NFe` em `RequiredPackages` e `-dACBR`; `Tests.lpi` sem ACBr e com saída própria (`lib/tests/...`) para não reutilizar o `.ppu` do desktop. `Scripts\preparar_acbr.bat` copia schemas (`C:\ACBr\Exemplos\ACBrDFe\Schemas\NFe`) e DLLs x86 (OpenSSL/LibXml2) para `Desktop\bin`. |
| **Validação** | Build desktop **0/0**, suíte **366/366**, banco sem resíduos. Emissão real contra a SEFAZ depende de certificado A1 válido e de dados fiscais/endereço preenchidos em `EMPRESA`, `PESSOA` e `PRODUTO`/`PRODUTO_FISCAL`. |

### O que fechou nesta sessão (marco 3.54 — testes da NF-e)

| Item | Entrega |
|---|---|
| **Suíte da NF-e** | `uNFeTest` (17 testes, banco real) cobre `TACBrHelper`: configuração (certificado/senha/UF/ambiente), emissão simulada (exige certificado e senha, só pedido da empresa, grava `NUMERO_NFE`/`CHAVE_NFE` e audita `PEDIDO_VENDA`/`NFE`), numeração `MAX(NUMERO_NFE)` por empresa, NFC-e, consulta, cancelamento (justificativa ≥15) e manifestação. Registrada no `uTestRunner`/`Tests.lpi`. Suíte **366/366**. Commit `162be42`. |

### O que fechou nesta sessão (marco 3.53)

| Item | Entrega |
|---|---|
| **Relatório LazReport** | Botão "Imprimir" em `uFrmListaPedidos` + `relatorios\pedidos_venda.lrf`; mesmo filtro da grade com `EMPRESA_ID`. Commits `5525e4f`. |
| **Melhoria de tela** | `uFrmPedidoDetalhe` (somente leitura) substitui o `MessageDlg` provisório do botão Visualizar. Commit `d2dae8c`. |
| **Android** | Diálogo do orçamento lista os itens (off-line). |

### O que fechou nesta sessão (marco 3.52 — auditoria Android + Services)

Android já era isolado por empresa (coluna `empresa` em todas as
tabelas locais, `empresaAtual()` em toda query, token descartado na
troca de empresa). Varredura final dos Services de estoque,
financeiro, PDV, pedidos e configuração: nenhuma escrita por ID sem
validação de empresa. Padrão `(EMPRESA_ID = :EMP OR EMPRESA_ID IS
NULL)` em CONFIGURACAO/CAIXA confirmado como deliberado (padrão
global/legado). Nenhum defeito novo.

### O que fechou nesta sessão (marco 3.51 — auditoria da API)

Varredura de `API\src\Rotas`: todas as consultas já filtram
`EMPRESA_ID` do JWT; única correção — segunda passada de
`uRotasOrcamentos` agora filtra empresa ao rebuscar `PRECO_VENDA`
(commit `2417241`). Itens de `ITEM_PEDIDO` seguros via validação do
cabeçalho pai.

### O que fechou nesta sessão (marco 3.50)

| Item | Entrega |
|---|---|
| **Guarda de empresa nos services de nota** | `uServiceBase` ganhou `GarantirEmpresaBanco` (função reutilizável para services que não herdam da base) + métodos `GarantirDaEmpresa`/`GarantirDaEmpresaSql`. `TNotaEntradaService` e `TNotaSaidaService` validam empresa em todos os métodos públicos por ID (cabeçalho, itens via pai, processar/faturar/cancelar, contas, XML); `CriarDoPedidoCompra`/`CriarDoPedido` validam o pedido. `TCorService` ganhou `GarantirDaEmpresa` em Atualizar/Excluir. `TProducaoService` **mantém desenho próprio** (deriva `EMPRESA_ID` do registro pai — `TestMapaEscopoEmpresa`). Commits `7114bab` + `839fefd`. |
| **Leitura por ID nas telas** | `PreencherCampos`/`NumeroDoMapa` de Material, Produto Fiscal, Produtos, Usuários, Cores do Produto e Mapa de Produção passaram a filtrar `EMPRESA_ID = :EMP`. Globais mantidos: CATEGORIA, CONDICAO_PAGAMENTO, FORMA_PAGAMENTO, geográficos, GRUPO/PERMISSAO. Commit `1098221`. |

### O que fechou nesta sessão (marco 3.49)

| Item | Entrega |
|---|---|
| **Escopo de empresa nas telas** | Varredura completa dos `SELECT` de `Desktop\src\Views` e `Desktop\src\Services`: listagens de pedidos (`uFrmListaPedidos`, `uFrmMapaProducao`, `uFrmNotaSaida`), notas de entrada/saída (lista + abertura por ID), buscas de cliente/fornecedor (`uFrmNotaEntrada`, `uFrmNotaSaida`, `uFrmPedidoVenda`) não filtravam `EMPRESA_ID` — todos ganharam `:EMP` da sessão. Consultas por ID de item (`NOTA_*_ID`, `MAPA_*`, `TALAO`) permanecem escopadas pelo registro pai já validado. Commit `41719b9`. |

### O que fechou nesta sessão (marco 3.48)

| Item | Entrega |
|---|---|
| **Guarda de empresa nas escritas** | `Atualizar`/`Excluir` de `TProdutoService`, `TMaterialService`, `TProdutoFiscalService`, `TUsuarioService` e `TPessoaService` não verificavam a empresa do registro — ID de outra empresa podia ser alterado/excluído. Cada service ganhou `GarantirDaEmpresa` (ou `AND EMPRESA_ID = :EMP` no UPDATE/DELETE do Pessoa). `TGradeService`: `Atualizar`/`Excluir` com guarda, contagens de `PRODUTO` filtradas por empresa, `GradeDoProduto` e `DefinirGradeDoProduto` com `EMPRESA_ID = :EMP` (produto **e** grade validados). Commit `2b588d1`. |
| **Numeração da nota de saída** | `TNotaSaidaService.ProximoNumero` fazia `MAX(NUMERO)` sobre **todas** as empresas — agora `WHERE EMPRESA_ID = :EMP` (mesmo padrão de Pedido/PedidoCompra/PDV). |

### O que fechou nesta sessão (marco 3.47)

| Item | Entrega |
|---|---|
| **Escopo de empresa nas consultas** | `Pesquisar` de `TMaterialService`/`TProdutoFiscalService`/`TProdutoService` e `CarregarDados` de `uFrmMaterial`/`uFrmProdutoFiscal`/`uFrmProdutos`/`uFrmUsuarios` listavam registros de **todas** as empresas. Todos ganharam `EMPRESA_ID = :EMP` (`TSessao.GetInstance.EmpresaId`, parametrizado). `CATEGORIA`/geográficos permanecem globais (sem `EMPRESA_ID`). Lookups de produto/material nas telas de Compras, Movimento de Estoque, Nota de Entrada, Pedido de Venda e Ficha Técnica também filtrados. Destructors movidos para `public` (warnings 3019). Commit `759fae7`. |

### O que fechou nesta sessão (marcos 3.44–3.46)

| Item | Entrega |
|---|---|
| **Produto via Service** | `uProdutoService` criado; `uFrmProdutos` sem INSERT/UPDATE/DELETE. Model ganhou `GradeId`/`ProdutoFiscalId`; `GRADE_ID` 0 → NULL via `InserirParamN`. Valida descrição, categoria/unidade (>0, `DM_ID` NOT NULL) e preço de venda > 0. +4 testes. Commit `69b6e71`. |
| **Usuário via Service** | `uUsuarioService` criado; `uFrmUsuarios` sem SQL. Senha hasheada no Service (SHA-256); **`GRUPO_ID` agora gravado** (a tela tinha o combo mas o INSERT/UPDATE antigo não gravava a coluna — `DM_ID` NOT NULL, cadastro quebrava); login único por empresa; telefone; auto-exclusão bloqueada no Service. +4 testes. Commit `c7e67b9`. |
| **Login via Service** | `uFrmLogin.Autenticar` usa `BuscarPorLogin` + `SenhaConfere` + `RegistrarAcesso` (último acesso + migração de senha legada). Commit `a13f106`. |
| **Varredura final** | Nenhuma tela (`Desktop\src\Views\*.pas`) tem mais INSERT/UPDATE/DELETE — **toda escrita passa por Service**. Suíte **349/349**. |

### O que fechou nesta sessão (marco 3.43)

| Item | Entrega |
|---|---|
| **Material + Produto Fiscal via Service** | Trabalho encontrado não commitado na árvore; revisado, build 0/0 e suíte verde. `uFrmMaterial`/`uFrmProdutoFiscal` sem INSERT/UPDATE/DELETE. `TProdutoFiscal` ganhou `Tipo`/`Valor` (colunas da migração 014); `TRepositoryBase` ganhou `InserirParamN`/`AtualizarParamN`/`AplicarParamsN` (parâmetro gravado como NULL — TIPO vazio → NULL pois o CHECK só aceita 'S'/'O'). Commit `a62868a`. |
| **Categoria via Service (novo)** | `uFrmCategorias` inseria `EMPRESA_ID`, coluna **inexistente** em `CATEGORIA` (tabela global, sem empresa — INSERT falhava com "column unknown"). Criado `TCategoriaService` (`Desktop\src\Services\uCategoriaService.pas`): nome obrigatório, nome único global case-insensitive, `LogOperacao` I/U/D, `Pesquisar` com CAST+CONTAINING. Unit registrada no `ERP2026.lpi`. Commit `0b1eb2d`. |
| **Migração 019** | `USUARIO.TELEFONE` — a tela de usuários já lia/grava a coluna, que não existia. SQL + rollback commitados (`7e8d706`); já aplicada no banco real. |
| **Testes** | `uCadastrosFase1Test` +4: `TestProdutoFiscalTipoValor` (TIPO ''→NULL / 'S' em insert e update, VALOR), `TestCategoriaCicloCompleto`, `TestCategoriaSemNome`, `TestCategoriaNomeDuplicado`. Suíte **341/341**. |

### Varredura de telas (08/11) — resultado

- **Produção limpa:** `uFrmConsumoMaterial`, `uFrmFichaTecnica`,
  `uFrmBipagem`, `uFrmCoresProduto` não têm nenhum INSERT/UPDATE/DELETE —
  100% delegado a `TProducaoService`/`TCorService`.
- **Nota de Entrada — RESOLVIDO (marco 3.41):** `SalvarCabecalho` e
  `SalvarItem` criados em `TNotaEntradaService` (transação própria +
  `RegistrarAuditoria`); o form só coleta campos e delega. Update do
  cabeçalho ganhou guarda `STATUS <> 'P'` + `EMPRESA_ID` e update do item
  exige `NOTA_ENTRADA_ID` (anti-IDOR). Build 0/0, suíte **337/337**.
  Commit `6e6b707`.
- **Geográficos — RESOLVIDO (marco 3.42):** `uFrmPais`/`uFrmEstado`/
  `uFrmCidade` não têm mais INSERT/UPDATE/DELETE — montam o model e
  chamam `Inserir`/`Atualizar`/`Excluir` do Service. Models ganharam
  `Ativo` (+`CepPadrao` em `TCidade`); Services passaram a gravar
  `ATIVO`/`CEP_PADRAO`, auditar via `LogOperacao` e validar filhos no
  delete (país→estados, estado→cidades). Build 0/0, suíte **337/337**.
  Commit `70e946c`.
- **Material/ProdutoFiscal/Categoria — RESOLVIDO (marco 3.43):**
  ver tabela acima. Commits `a62868a`, `7e8d706`, `0b1eb2d`.
- **Escrita direta nas telas — ZERADA (08/11):** `grep -iE
  "insert into|update |delete from"` em `Desktop\src\Views\*.pas`
  não retorna nada. Cadastros (Categorias, Material, Produto Fiscal,
  Produtos, Usuários), geográficos, Nota de Entrada e Login estão
  todos delegados aos Services. Marcos 3.41–3.46.

### Próximo passo (executável)

1. **Antes de qualquer commit:** ler/escrever
   `Documentacao\COMUNICACAO_AGENTES.md`; `Scripts\build_desktop.bat` (0/0)
   e `Scripts\run_tests.bat` (**385/385** ou mais; o build usa `lazbuild -B`);
   API `Scripts\build_api.bat` (pare a API antes); Android
   `Scripts\run_tests_android.bat` (**9/9**) e `Scripts\build_bipe.bat`
   (APK do talão); `Scripts\testes\api_todos.ps1` (6 smokes). Configuração
   de banco/JWT por ambiente já está no marco 3.60 (ver
   `Documentacao\CONFIGURACAO_AMBIENTE.md`).
2. **NF-e real (ACBr/SEFAZ)** implementada no código (marco 3.55) e com
   validação local em lote (marco 3.57). Para emitir de verdade:
   preencher os dados fiscais/endereço de `EMPRESA`, do cliente
   (`PESSOA`) e dos produtos (`PRODUTO`/`PRODUTO_FISCAL`), rodar
   `Scripts\preparar_acbr.bat` e usar um certificado A1 válido com a
   senha na tela. Sem certificado, mantenha **Modo simulado** marcado.
   NFC-e real também exige `IdCSC`/`CSC`. No PDV, a emissão usa as chaves
   da `CONFIGURACAO` (`NFE_CERTIFICADO`, `NFE_AMBIENTE`, `NFE_MODO`,
   `NFCE_ID_CSC`, `NFCE_CSC`) — ver marco 3.67. Para homologação, use o
   checkbox em *Sistema > Configurações* (marco 3.81): grava
   `NFE_AMBIENTE=2` + `NFE_MODO=REAL` e a emissão vai para a SEFAZ de
   testes; desmarcar volta a `NFE_MODO=SIMULADO`.
3. **Cenário fiscal de teste** criado no marco 3.58
   (`Scripts\preparar_cenario_fiscal.sql`, pedido 3581). Use os pedidos
   **1003** e **3581** para validar; os legados 997/998/1000 continuam
   fora do cenário fiscal (cliente sem `NUMERO`/`BAIRRO`), sem plano de
   correção até que o usuário peça.
4. **Operação em produção:** rotina de backup/restauração entregue no
   marco 3.59 (`Scripts\backup_banco.bat` e `restaurar_banco.bat`).
   Agendar o backup diário e testar a restauração periodicamente.
5. **Roadmap de produção (auditorias de 11/11):** as duas auditorias
   (desktop e API/Android/banco) retornaram 40 itens priorizados. Ordem
   acordada para atacar:
   - **Fiscal (F3) — CONCLUÍDO:** F1 no 3.63 (importação real de XML),
     F2 no 3.64 (materialização de `NOTA_SAIDA`, estoque, financeiro e
     XML após a autorização), F3 no 3.65 (CC-e, inutilização e
     manifestação), 3.66 (DANFE/cupom em PDF) e 3.67 (NFC-e no PDV).
   - **Acesso e empresa — CONCLUÍDO:** T1 (permissões em todas as telas)
     no marco 3.68 e T4 (consultas por `EMPRESA_ID`) no 3.69.
     T2/T3/F7 (login) fechados no marco 3.62.
   - **API:** D3 CONCLUÍDO no marco 3.70 (Services + sessão por thread).
     Próximos: F4+D9 (ID na resposta + índices únicos), D4 (auditoria
     `LOG_SISTEMA`), D5/F5 (estoque e numeração via Services), D7/D8
     (schema reproduzível e `SET NAMES UTF8`), F6/F9 (paginação e erros
     visíveis).
   - **Gestão:** F5/F6/F9 (ciclo de vida de pedidos e financeiro com baixa
     parcial), F4/F13 (cadastros estruturantes e fiscal do produto), F7/F15
     (relatórios/exportação e backup pela aplicação).
6. **Opcional:** fazer `EmitirReal` acumular todos os campos fiscais
   faltantes (empresa + cliente + produtos) antes de levantar a
   exceção, em vez de parar no primeiro grupo.

### O que fechou nesta sessão (marco 3.39)

| Item | Entrega |
|---|---|
| **Testes MF/Inventário/Kardex** | Os 3 arquivos de teste criados antes estavam em **fpcunit** (nunca executados — o runner não os chamava) e faziam `DELETE` em `PRODUTO`/`ESTOQUE`/`MOVIMENTO_ESTOQUE`/`MOVIMENTO_FINANCEIRO` da empresa inteira. Reescritos no framework `uAssert` (`RunAllTests`/`AddResult`), com sufixo de timestamp e limpeza só dos IDs criados; registrados de fato no `uTestRunner.pas`. Suíte subiu de 288 para **325**. |
| **Correções de Service achadas pelos testes** | `uInventarioService`: coluna `CONTROLE_ESTOQUE` não existe (é `CONTROLA_ESTOQUE`) — a tela de Inventário estava quebrada; `CAST` em `PESQ`/`FILTRO2` (string right truncation). `uKardexService`: período `BETWEEN` virou `>= :DI AND < :DF` (vazava o dia seguinte) e `CAST(... AS DOUBLE PRECISION)` em `VALOR_TOTAL` e no resumo — **multiplicação/soma de `NUMERIC(15,4)` retornava NULL no Firebird 5** (mesmo problema já visto no resumo financeiro da API, §3.18). `uMovimentoFinanceiroService`: `CAST` em `PESQ3` (documento). |
| **NF-e / empresa** | `uFrmNFe.CarregarPedidos` não filtrava `EMPRESA_ID` — agora `PV.EMPRESA_ID = :EMP`. `TACBrHelper.GerarNFe`: pedido, sequencia de `NUMERO_NFE` e `UPDATE` passaram a respeitar a empresa; join `PESSOA` por empresa; escrita em transação com auditoria `LOG_SISTEMA`. |

### O que fechou nesta sessão (marco 3.40)

| Item | Entrega |
|---|---|
| **Suíte do fluxo de produção** | `uProducaoFluxoTest` (12 testes) cobre o `TProducaoService` com banco real — antes só havia testes de estrutura/permissão/auditoria (`uProducaoTest`). Cobre: validações e upsert de `GravarFichaTecnica`, `CriarMapa` (pendente/parcial, status do pedido `P`→`E`, empresa herdada do pedido), `GerarTaloes` (`ITEM`/`UNIDADE`, código `T`+6 dígitos, transições `PENDENTE`→`EM_PRODUCAO`), `BiparTalao` (`INICIO`→`CONCLUSAO`, `DUPLICADO`/`INVALIDO`, mapa `CONCLUIDO` e pedido `D`), `CancelarMapa`/`CancelarTalao` e o ciclo de consumo (`GerarConsumoMaterial` planejado × produzido, ficha obrigatória, `QTD_PREVISTA` com perda, `QTD_REAL`, saldo insuficiente, movimentos `S`/`E` e estorno). Registrado no `uTestRunner`/`Tests.lpi`. Suíte **337/337**. Commit `c57cb90`. |

### O que fechou nesta sessão

| Item | Entrega |
|---|---|
| **PDV (Service + testes)** | `uPDVService` tirou as regras de `uFrmPDV`: um caixa aberto por empresa/usuário, abertura com número automático e auditoria `INSERT`, venda como `PEDIDO_VENDA` com `STATUS='F'`, cliente informado ou **"Consumidor Final"** da empresa, itens em `ITEM_PEDIDO` (com `PRECO_UNITARIO`/`VALOR_UNITARIO` e CFOP `5102`) e movimento de caixa `V` na **mesma transação**, além de sangria/suprimento, saldo e fechamento. Corrigiu o PDV antigo, que gravava em `ITEM_PEDIDO_VENDA` (tabela inexistente), omitia `CLIENTE_ID`, `EMPRESA_ID`/`USUARIO_ID` do movimento e confirmava no meio da venda. O `TCaixaService` passou a contar `TIPO='V'` como entrada (venda do PDV aparecia fora do saldo). `uPDVTest` com **34 testes**. Suíte **288/288**. Detalhes em `PLANO_E_LOG.md` §3.35 |
| **Orçamento (Service + testes)** | `uOrcamentoService` tirou as regras de `uFrmOrcamento`: o orçamento é um `PEDIDO_VENDA` com `STATUS='O'`, então a gravação delega ao `TPedidoVendaService` (numeração por empresa, totais nunca negativos, `PRECO_UNITARIO`/`VALOR_UNITARIO`, CFOP `5102`, itens na mesma transação e auditoria `INSERT`). `ConverterEmPedido` só aceita orçamento da empresa com status `O`, usa `STATUS='O'` no `WHERE` (conversão dupla bloqueada) e audita `CONVERSAO`. A tela passou a filtrar clientes/produtos pela empresa, buscar produto por `:COD1/:COD2/:COD3` e manter o ID após salvar para o botão **Gerar Pedido**. `uOrcamentoTest` com **23 testes**. Suíte **254/254**. Detalhes em `PLANO_E_LOG.md` §3.34 |
| **Compras (Service + testes)** | `uPedidoCompraService` tirou as regras de `uFrmCompras`: numeração **por empresa** (maior `NUMERO` numérico + 1, ignorando textos como `PC-TESTE-8`), total do item = quantidade × valor − desconto e total do pedido = subtotal − desconto (ambos nunca negativos), status `ABERTO`/`CONFIRMADO`/`CANCELADO`, datas opcionais, cabeçalho + itens na **mesma transação** com auditoria `INSERT` e ID por `RETURNING ID`. A tela passou a listar só fornecedores ativos da empresa. `uPedidoCompraTest` com **22 testes** cobre totais, numeração, gravação, status, datas e todas as validações. Suíte **231/231**. Detalhes em `PLANO_E_LOG.md` §3.33 |
| **Pedido de venda (Service + testes)** | `uPedidoVendaService` tirou as regras de `uFrmPedidoVenda`: numeração **por empresa** (maior `NUMERO` numérico + 1, ignorando textos), totais de item/pedido nunca negativos, gravação de cabeçalho e itens na **mesma transação** com `PRECO_UNITARIO` e `VALOR_UNITARIO`, CFOP padrão `5102`, `DATA_ENTREGA` opcional e auditoria `INSERT`; a quantidade do item com grade passa a ser a soma dos tamanhos e a grade efetiva entra na transação do pedido. `uPedidoVendaTest` com **25 testes** cobre totais, numeração, gravação, grade, desconto maior que o subtotal, data de entrega, campos opcionais nulos e todas as validações. Suíte **209/209**. Detalhes em `PLANO_E_LOG.md` §3.32 |
| **Estoque (Service + testes)** | `uEstoqueService` tirou as regras de `uFrmMovEstoque`: registro com produto da empresa da sessão, tipo `E/S/A/I`, quantidade > 0, custo não negativo, limites de documento (50) e observação (255) e auditoria `INSERT`; a listagem passou a filtrar a empresa e usa `CAST` no texto (evita `string right truncation` em `CODIGO`/`DOCUMENTO`). `SaldoProduto` usa `CAST` no `SUM` (sem ele `AsFloat` volta 0). `uEstoqueTest` com **18 testes** cobre a trigger `TRG_MOVEST_AI` (E/A somam, S subtrai, I não altera), criação da linha de `ESTOQUE`, escopo da empresa e validações. Suíte **184/184**. Detalhes em `PLANO_E_LOG.md` §3.31 |
| **Contas a pagar/receber (Service + testes)** | `uContasService` tirou as regras de dentro das telas: plano financeiro por tipo, criação com `FINANCEIRO_ID` obrigatório, baixa só de conta aberta, listagem por período/status/texto no escopo da empresa e auditoria `INSERT`/`BAIXA`. Corrigiu a inclusão de **conta a receber**, que não gravava `FINANCEIRO_ID` (`DM_ID NOT NULL`). `uContasTest` com **16 testes**. Suíte **166/166**. Detalhes em `PLANO_E_LOG.md` §3.30 |
| **Testes unitários do caixa (desktop)** | `uCaixaTest` (17 testes) cobre `TCaixaService`: saldo por caixa (E−S; G/P fora do saldo), número como texto, usuário do `LEFT JOIN`, status/datas de fechamento, escopo da empresa, ordenação por ID decrescente, filtros por número/usuário/descrição/tipo e o resumo ENTRADAS/SAIDAS/SALDO, além das validações de query nula e caixa inválido. Suíte **150/150**. Revelou que o filtro por número estourava `string right truncation` acima de 20 caracteres — corrigido no Service. Detalhes em `PLANO_E_LOG.md` §3.29 |
| **Correção do cadastro de produto** | `uFrmProdutos` não gravava `CATEGORIA_ID`/`UNIDADE_ID` no `INSERT`/`UPDATE`, mas o domínio `DM_ID` é `NOT NULL` — incluir produto pela tela falhava. Agora os combos são **obrigatórios** na validação, entram no `INSERT`/`UPDATE` e são reselecionados em `PreencherCampos`. Build **0/0**, suíte **133/133**. Detalhes em `PLANO_E_LOG.md` §3.28 |
| **Testes unitários das notas fiscais (desktop)** | `uNotasFiscaisTest` (34 testes: 15 de entrada + 19 de saída) cobre criação a partir do pedido, processamento/faturamento, estoque e custo médio, contas a pagar/receber, chave de acesso de 44 dígitos com DV, cancelamento/estorno, itens, classificação fiscal e XML, com banco real. Suíte **133/133**. Revelou que `PRODUTO` exige `CATEGORIA_ID`/`UNIDADE_ID` (domínio `DM_ID` NOT NULL). Detalhes em `PLANO_E_LOG.md` §3.27 |
| **Testes unitários dos cadastros (desktop)** | `uGeograficoTest` (11) + `uCadastrosFase1Test` (23) cobrem País/Estado/Cidade, Cor, Material, Produto Fiscal e Grade com banco real. Suíte **99/99**. Revelaram e corrigiram 3 bugs: *double free* em `BuscarPorId` (País/Estado/Cidade/Grade), `string right truncation` no `Pesquisar` (Material/Produto Fiscal) e validação de produto na tabela errada (`DefinirGradeDoProduto`). Detalhes em `PLANO_E_LOG.md` §3.26 |
| **Testes unitários da sincronização (Android)** | `SincronizacaoTest` (JUnit 4 + Robolectric 4.13, apenas `testImplementation` — não entra no APK) roda na JVM com SQLite real e servidor HTTP falso: download dos 6 conjuntos, envio da outbox e id do servidor, snapshots isolados por empresa e 401 (no envio e no download). **5/5** verdes; a rodada agora para no primeiro 401. Detalhes em `PLANO_E_LOG.md` §3.25 |
| **Sincronização total (Android + API)** | Menu **⋮ › Sincronizar dados** abre `SincronizacaoActivity`: empresa/usuário do token, contagem e última sincronização de cada conjunto, pendências e **Baixar tudo**. A API passou a filtrar **todas** as consultas por `EMPRESA_ID` do JWT (clientes, produtos, vendas, estoque e financeiro) e os POSTs usam a empresa do token. Android: schema local **v3** com `venda_local`, `estoque_local`, `conta_receber_local` e `conta_pagar_local`; Vendas/Estoque/Financeiro e Dashboard leem do banco local e sincronizam em segundo plano. Detalhes em `PLANO_E_LOG.md` §3.24 |
| **Modo off-line (Android)** | Banco SQLite local `erp2026.db` (schema v2) + fila `outbox` + `Sincronizacao`: **clientes** e **orçamentos** funcionam sem rede (cache local, cadastro salvo no aparelho, "Sincronizar (N pendentes)") e sobem sozinhos quando a conexão volta. Sem dependência nova (só `SQLiteOpenHelper`). Detalhes em `PLANO_E_LOG.md` §3.23 |
| **Teste de todas as telas (desktop)** | `Scripts\testes\telas_todas_ui.ps1` percorre os **33 itens do menu** por `WM_COMMAND`, valida janela + controles, lê/fecha avisos e gera `Documentacao\TESTE_TELAS_DESKTOP.md` + evidências. Resultado **33/33 OK**. Encontrou e corrigiu 3 bugs: geo (`... WHERE ORDER BY NOME`), NF-e (campos `edtInicio/edtFim` sem componente no `.lfm` → AV) e Compras (`MAX(NUMERO)` sobre texto `PC-TESTE-8`). Detalhes em §3.22 |
| **D3 — PESSOA unificada** | `CLIENTE` + `FORNECEDOR` → `PESSOA` (`TIPO` C/F). Tela única **Cadastros > Pessoas** (`uFrmPessoas`) com filtro Todos/Clientes/Fornecedores; tipo imutável após salvo; exclusão bloqueada quando referenciada. API `/api/clientes` mantém o contrato e filtra `TIPO='C'`. Suíte **65/65** (§3.19) |
| **Dashboard de vendas (Android)** | `activity_dashboard.xml` sem botões: faturamento do mês + vendas, A receber / A pagar, orçamentos abertos, clientes e as 3 últimas vendas; cards abrem `OrcamentosActivity`, `ClientesActivity` e `VendasActivity`. Configuração e saída foram para o menu **⋮** (Atualizar resumo / Configuração / Sair). Validado no emulador — §3.18 |
| **Seta de voltar + busca** | `BaseActivity` centraliza a seta em todas as telas; `BaseListaActivity` coloca a barra de pesquisa ao lado dela (Clientes e Vendas), filtrando sem diferenciar caixa/acentos. Commit `1a1c719` |
| **Resumo financeiro da API** | `SUM(CASE ...)` vinha como BCD nulo no driver e zerava `a_receber`/`a_pagar`/`faturamento_mes`; somas agora com `CAST(... AS DOUBLE PRECISION)`. `ApiClient.get` repete GET até 3× em queda de conexão. Detalhes em §3.18 |
| **Orçamentos (item 11)** | API `GET/POST /api/orcamentos`, `GET /api/orcamentos/:id` e `POST /api/orcamentos/:id/converter`; telas `OrcamentosActivity` e `InserirOrcamentoActivity`; card **Orçamentos abertos** no Dashboard e botão em Vendas. Validado no emulador (criar e converter). Detalhes em `PLANO_E_LOG.md` §3.17 |
| **Menu inferior (item 11)** | `include_bottom_nav.xml` + `menu_bottom_nav.xml` com Início/Clientes/Estoque/Vendas/Financeiro; `Navegacao.java` reaproveita as Activities; ícones vetoriais próprios (`ic_nav_*`), sem dependências novas |
| **D9 (Android)** | Configuração **por empresa**: URL do servidor + código de usuário em `SharedPreferences`; tela com **Testar conexão / Salvar / Usar esta empresa / Excluir**. Commit `67d26f4` — §3.13 |
| **Geo (correção)** | `uEstadoService`/`uCidadeService` com `BuscarTodos` simples. Commit `5075a06` — §3.14 |
| **Schema canônico (item 13)** | `Banco\schema_canonico.sql` regenerado do banco real (**49 tabelas / 602 campos**) + sementes (Brasil + 27 UFs, `USA_GRADE`) no `007_initial_data.sql`. Round-trip e banco novo verdes — §3.15 |
| **Encoding (item 14)** | `SetMultiByteConversionCodePage(CP_UTF8)` no início do app e dos testes; **sem `-FcUTF8`** (a flag gerava 213 warnings e corrompia concatenações). Contorno local removido; banco sem mojibake — §3.16 |
| **Backlog 5–9** | fechado em 01/11 (ver "Estado anterior" abaixo) |

- **Modo off-line validado no emulador `Pixel_9` (API local no ar):** em modo
  avião, cliente "Cliente Offline Teste" foi salvo no aparelho e apareceu como
  "(aguardando sincronização)" com o botão **Sincronizar (1 pendente)**;
  orçamento #1 (1 × R$ 35,00) para esse cliente levou o contador a **2
  pendentes**. Religando a rede e tocando **Sincronizar**, o servidor recebeu
  o cliente (id 1396) e o orçamento (id 1007 / número 2 / R$ 35,00 / 1 item), e
  o app passou a mostrar **Orçamento 2** com contador **0**. `force-stop` +
  relançamento ainda em modo avião carregou clientes e orçamento do banco
  (`clientes=10 pendentes=0 produtos=4 orcamentos=1 outbox=0`).
- **Dashboard validado no emulador `Pixel_9` (Android 16)** com a API local no
  ar: faturamento **R$ 70,00** (1 venda no mês), **A receber R$ 170,00**,
  **A pagar R$ 1.595,00**, **0 orçamentos**, **9 clientes** e as 3 últimas
  vendas; menu ⋮ com os 3 itens; **Atualizar resumo** recarregou 4× sem erro;
  os cards e a configuração abrem as telas certas e a seta volta; **Sair**
  pede confirmação.
- **Sincronização total validada no emulador `Pixel_9` (03/11):** com a API
  local no ar, o menu ⋮ abriu **Sincronizar dados** mostrando Empresa 1 /
  Administrador e as contagens (9 clientes, 4 produtos, 0 orçamentos, 4 vendas,
  4 itens de estoque, 5 contas). **Baixar tudo** respondeu "Salvo no aparelho:
  9 cliente(s), 4 produto(s), 0 orçamento(s), 4 venda(s), 4 item(ns) de estoque,
  2 conta(s) a receber e 3 a pagar."; o Dashboard passou a exibir faturamento
  R$ 70,00, A receber R$ 170,00 e A pagar R$ 1.595,00, e as telas Vendas,
  Estoque e Financeiro mostraram os dados do cache. Em **modo avião**, após
  `force-stop`, as mesmas telas continuaram abrindo com os dados locais e o
  botão exibiu "Sem conexão. Os dados continuam salvos no aparelho.".
- **Item 11 validado no emulador `Pixel_9` (Android 16)** com a API local no
  ar: criar orçamento com 2 × R$ 35 e desconto R$ 5 → lista mostra
  **Orçamento 3 / R$ 65,00 / 1 item(ns)**; converter pela confirmação → some
  da lista e o banco fica `STATUS = 'P'`. Repetir a conversão pela API dá
  **HTTP 409**; criação via `curl` deu **201** (id 1004). Dados de teste
  removidos do banco ao final.
- Uso do Android documentado em `Android\README.md` (dashboard, busca e
  orçamentos) e `Android\CONFIGURACAO_POR_EMPRESA.md` (D9).
- Banco **sem migração nova** nesta sessão (orçamento reusa `PEDIDO_VENDA`).

- **D3 validado (02/11):** migração `018` aplicada no banco real (backup
  `Banco\DADOS_backup_antes_018.fdb`); **9 clientes / 2 fornecedores** em
  `PESSOA`, zero órfãos, tabelas antigas removidas. Build desktop **0/0**,
  suíte **65/65**, build API OK, Android `BUILD SUCCESSFUL`, schema canônico
  regenerado (49 tabelas / 584 campos) com round-trip vazio. Emulador
  `Pixel_9`: 9 clientes, faturamento R$ 70,00, a receber R$ 170,00, a pagar
  R$ 1.595,00. Smoke de runtime instanciou as 11 telas alteradas (0 falhas).

- **Filtros + incluir cliente (02/11):** telas de Estoque (Movimentação e
  Kardex; Inventário já tinha) e Financeiro (Contas a Pagar/Receber,
  Movimento Financeiro e Caixa) com pesquisa; app Android com FAB
  **Incluir cliente** na lista de Clientes. Build desktop **0/0**, suíte
  **65/65**, Android `BUILD SUCCESSFUL`; smoke de runtime dos filtros com
  0 falhas e inclusão real validada no emulador (§3.20).

### Próximo passo (executável)

**A definir com o usuário** — a suíte dos pedidos de venda fechou em 08/11
(ver "Estado atual" no topo). Ao fechar cada marco: build 0/0, suíte verde,
atualizar este checkpoint, `PLANO_E_LOG.md` e commitar.

---

## Estado anterior (01/11/2026) — itens 5–9 do backlog desktop

| Item | Entrega |
|---|---|
| 5 | Notas de saída e de entrada leem `PRODUTO_FISCAL` (NCM/CFOP/CST/alíquotas) e gravam `PRODUTO_FISCAL_ID` no item |
| 6 | Consumo de materiais: itens do mapa no topo (`sgMapaItens`), materiais do consumo no rodapé (`sgItens` em `alClient`) |
| 7 | Diálogo **Cores do produto** (`uFrmCoresProduto`) com a ficha técnica da cor |
| 8 | **Compras → Nota de Entrada**: `CriarDoPedidoCompra` + `Processar` com material (estoque, movimento, custo, contas a pagar) |
| 9 | Vínculo geográfico em CLIENTE/FORNECEDOR (`CIDADE_ID`, migração `017`, `uGeoCombos`) |

- Detalhes técnicos: `Documentacao\PLANO_E_LOG.md` §3.7 a §3.12.
- Migração `017` aplicada no real (backup `Banco\DADOS_backup_antes_017.fdb`);
  nenhuma migração pendente.
- Teste de ponta a ponta (harness temporário, já removido): **38/38** — compra
  → nota de entrada → processamento e venda → nota de saída → faturamento.
  Um smoke também instanciou as 7 telas alteradas e todas carregaram o `.lfm`
  (o build não valida `.lfm`).
- Banco deixado com **um exemplo completo de cada fluxo** e os cadastros de
  apoio (`FISC-TESTE`, `MAT-TESTE8`, `PROD-TESTE8`, `PC-TESTE-8`,
  `PV-TESTE-5`, saldos 15 e 98) — nada de lixo das rodadas do harness.

---

## Estado anterior (31/10/2026) — GRADE concluída

**HEAD na época:** `879db53` + commit da grade no pedido/mapa.
Build **0 erros / 0 warnings** · suíte **62/62**.


### GRADE — COMPLETA (D5/D6/D7)

- **Cadastro** (`uGrade`, `uGradeService`, `uFrmGrade`, menu
  **Cadastros → Grades**, checkbox `USA_GRADE` em Configurações) — commit
  `87b6246`.
- **Grade no item do pedido** (`uFrmPedidoVenda`):
  - coluna **Grade** no `sgItens` (oculta com `USA_GRADE='N'`);
  - botão **"Grade do item..."** em `pnlItens` (visível só com `UsaGrade`);
  - ao adicionar produto com `PRODUTO.GRADE_ID`, abre o diálogo de
    quantidades já com os tamanhos da grade padrão;
  - a quantidade do item passa a ser `SomarQuantidades(grade)` e o total é
    recalculado;
  - no save, cada `ITEM_PEDIDO` grava `ITEM_PEDIDO_GRADE` na **mesma
    transação** (ID via `GEN_ID(GEN_ITEM_PEDIDO_ID, 0)`).
- **Grade no mapa** (`uFrmMapaProducao`):
  - painel **"Grade do item"** à direita de `dbGridItensMapa` (só com
    `UsaGrade`; sem a preferência o grid volta à largura cheia);
  - botões **"Editar grade..."** (diálogo editável) e **"Copiar do pedido"**
    (`CopiarGradeDoPedidoParaMapa`);
  - resumo/total atualizado ao selecionar o item (`OnDataChange` do
    `DataSourceItensMapa`);
  - gravação via `SalvarGradeMapaItem` + `CarregarMapas` após o commit.
- **Diálogo reutilizável** `Desktop\src\Views\uFrmGradeQuantidades.pas/.lfm`
  (`TStringGrid` com `FixedCols=1`: tamanho não editável, quantidade
  editável, total no rodapé).
- **Produto**: combo **Grade** em `uFrmProdutos` (`PRODUTO.GRADE_ID`), usado
  como grade padrão na inserção do item.
- **Transação composta**: `uGradeService.GravarGradeEfetiva` só
  inicia/commita/rollback quando `not Conexao.EmTransacao`; com transação
  aberta pelo chamador, a grade entra nela.

### Próximo passo na época (já executado em 01/11)

1. Backlog do `PLANO_E_LOG.md` §2: itens **5 a 10** (notas lendo
   `PRODUTO_FISCAL`, re-layout do Consumo, Produto com Cores, Compras → Nota
   de Entrada, vínculo geo em CLIENTE/FORNECEDOR).
2. **D9 (Android, depois do backlog):** tela de configuração com **caminho
   do servidor + código de usuário, salvos por empresa** — cada empresa
   usada tem a sua própria configuração.
3. Ao fechar cada marco: build 0/0 + suíte 65/65; atualizar este checkpoint
   e o `PLANO_E_LOG.md`; commitar.

### Último marco concluído — migração `016` GRADE (commit `17be6ff`)

- `Banco\016_grade.sql` (+ `_rollback.sql`): `GRADE`, `GRADE_TAMANHO`,
  `ITEM_PEDIDO_GRADE`, `MAPA_PRODUCAO_ITEM_GRADE`, `PRODUTO.GRADE_ID`,
  `CONFIGURACAO.USA_GRADE='N'`; 4 generators, 5 triggers, 5 índices.
- Testada em cópia (aplica → rollback limpo) e aplicada no `DADOS.FDB` real
  (backup `DADOS_backup_antes_016.fdb`).

### Módulo geográfico — CONCLUÍDO (decisão D2, commit `63782eb`)

- Models `uPais` (`NOME`/`CODIGO`/`DDI`), `uEstado` (`PAIS_ID`/`NOME`/`UF`/`CODIGO_IBGE`),
  `uCidade` (`ESTADO_ID`/`NOME`/`CODIGO_IBGE`) — colunas reais do banco.
- Services `uPaisService`/`uEstadoService`/`uCidadeService` com SQL parametrizado
  (`InserirParam`/`AtualizarParam`/`BuscarTodosParam`), filtros por país/estado.
- Telas `uFrmPais`, `uFrmEstado`, `uFrmCidade` (`.pas` + `.lfm`) no padrão
  `TfrmCadastroBase`: CRUD, validação (UF 2 letras, país/estado obrigatórios),
  status Ativo/Inativo e bloqueio de exclusão com vínculos (país→estado, estado→cidade).
- Menu **Cadastros → Países / Estados / Cidades** (`uFrmPrincipal` + `.lfm`).
- `Desktop\ERP2026.lpi` com as 9 units novas; `Desktop\ERP2026.lpr` atualizado.

### Próximo passo na época (backlog — superado em 01/11)

Ver `Documentacao\PLANO_E_LOG.md` §2. **GRADE** está em andamento: migração
`016` aplicada, model + service escritos (com stubs). Depois: grade no item do
pedido + subgrid editável no mapa sob `USA_GRADE`. Demais itens: notas lendo
`PRODUTO_FISCAL`; re-layout do Consumo; Produto com Cores; Compras → Nota de
Entrada; vínculo geo em CLIENTE/FORNECEDOR; unificação CLIENTE+FORNECEDOR
(adiada); Android (deferido).

---

## Estado (histórico)

- **Redesenho em 4 abas + cadastros da fase 1 concluído (31/10)** — ver seção
  própria abaixo: migração `014` (9 tabelas + 4 colunas), 4 models, 5 services,
  5 telas novas, o menu reorganizado em **Suprimentos · Produção · Financeiro ·
  Fiscal** e o **consumo automático** (base planejada). Verde: build **0/0**,
  suíte **62/62**. Pendências da fase listadas na mesma seção.
- **Módulo de Produção: 8 fases COMPLETAS e commitadas** — última: FASE 8 = `40bbd8b`.
- **Modelos I/II dos relatórios concluídos e commitados (30/10)** — `74df45a`
  (Talão e Mapa com Modelo I e Modelo II, mesmos datasets; escolha na
  `CONFIGURACAO`; seção própria abaixo + `TESTES_EXECUTADOS.md`).
- **Pool de conexões da API concluído e commitado (30/10)** — `f9df7d7` (seção
  própria abaixo + `TESTES_EXECUTADOS.md`): cada thread de requisição passou a ter
  a **sua** `TConexao` (o Horse atende em thread própria; conexão única era
  corrida), `TConexao.GetInstance` **não mudou** (as 6 rotas intocadas), tamanho
  via `ERP_API_POOL` (padrão 8) e reciclagem de vagas por detecção de thread
  morta.
- **Pendência "itens de menu inertes" concluída e commitada (30/10)** — `f746c12`:
  as 4 telas novas (Financeiro ▸ Caixa, Sistema ▸ Configurações, Sistema ▸
  Permissões, Relatórios ▸ Central de Relatórios) estão implementadas e ligadas ao
  menu — seção própria abaixo + `TESTES_EXECUTADOS.md`. Os itens deixaram de ser
  inertes (todos têm `OnClick`).
- **Redesenho do layout Android (Material You) concluído e commitado (30/10)** —
  `d16500e`: tema Material 3 com cores dinâmicas (Android 12+) + paleta estática
  claro/escuro como fallback; 8 layouts redesenhados com IDs intactos — seção
  própria abaixo + `TESTES_EXECUTADOS.md`.
- **Pendência SHA-256 concluída (19/10)**: senhas em hash SHA-256 no Desktop,
  API e semente (`uSenhaHash.pas`, migração progressiva no login) — ver
  `Documentacao\TESTES_EXECUTADOS.md` §8.
- **Pendência parametrização do `uClienteService` concluída (19/10)**: o service
  não monta mais SQL com `Format`. Métodos novos no `uRepositoryBase`
  (`InserirParam`, `AtualizarParam`, `BuscarTodosParam`, `ContarParam`) recebem
  os valores por `ParamByName`. Corrigidos junto: `CpfCnpjExiste` e `Pesquisar`
  (que interpolavam o texto do usuário — vetor de apóstrofo/injeção) e
  `BuscarTodos` (filtrava por `Connection.Tag`, sempre 0 → lista vazia; agora
  filtra pela empresa da sessão).
- Verificação final verde (**19/10, após o Modelo I/II**):
  - `Scripts\build_desktop.bat` → compila, **0 warning / 0 erro** (rebuild
    forçado das unidades alteradas).
  - `Scripts\build_api.bat` → compila (sem mudança de API nesta rodada).
  - `Scripts\run_tests.bat` → **58/58** (56 anteriores + 2 do Modelo I/II).
  - `Scripts\testes\fase6_01.ps1` → **FASE6-01 CONCLUIDO** (tela, menu ▼, preview,
    `taloes_mapa_1.pdf`, `mapa_1.pdf`, editor abre/fecha/reabre, `.lrf` intocado) —
    rodada **de dentro do projeto** (sem depender do `%TEMP%`).
- Verificação final verde (**30/10, após o pool da API**):
  - `Scripts\build_api.bat` → compila, **0 warning / 0 erro** (API reescrita).
  - `Scripts\testes\pool_api.ps1` → **POOL-TEST CONCLUIDO** (API com
    `ERP_API_POOL=3`; 40 req / 20 simultâneas = **200=40, 401=0, outros=0** nas
    duas fases — keep-alive e **TCP nova por requisição/thread nova**, que é o que
    exercita a reciclagem de vagas — e 401 sem token).
  - Desktop inalterado nesta rodada (build/testes verdes na verificação do
    Modelo I/II acima).
- Verificação final verde (**30/10, após as 4 telas de administração**):
  - `Scripts\build_desktop.bat` → compila, **0 warning / 0 erro** (2 Notes
    inofensivas: 1 pré-existente em `uFrmMapaProducao`, 1 de `Locate` Int64→Variant
    em `uFrmConfiguracoes`).
  - `Scripts\run_tests.bat` → **62/62** (58 anteriores + 4 novos de
    `uTelasAdmTest`).
  - `Scripts\testes\telas_adm_ui.ps1` → **TELAS-ADM-UI CONCLUIDO** (as 4 telas
    abrem pelo menu — IDs lidos por caption, não fixos —, têm botões, tiram
    evidência e fecham). `Scripts\dump_menu_ids.ps1` regenerado: `Mapa de Produção`
    continua = **21** (a suíte da Fase 6 segue válida); novos IDs 31/35/39/40.

### Commits do módulo Produção

| Fase | Commit |
|---|---|
| 0+1 | `fce74f7` |
| 2 | `bdad0a8` |
| 3 | `091b7f8` |
| 4 | `a3d5832` |
| 5 | `2954420` |
| 6 | `2eeb642` |
| 7 | `90fdd44` |
| 8 | `40bbd8b` |
| Modelos I/II dos relatórios | `74df45a` |
| Pool de conexões da API | `f9df7d7` |

(Anteriores, já commitados: Android `40bd164`, Módulo 1 `ea32594`, Módulo 2 `c776076`.)

---

## Modelos I e II dos relatórios (concluído em 30/10)

Pedido: no "visualizar" dos relatórios de **Talão** e **Mapa**, ter **Modelo I e
Modelo II com os mesmos links (mesmos datasets)**, para o usuário configurar como
preferir. Modelo II = cópia do Modelo I, que o usuário edita no designer LazReport.

**O que foi feito:**

- `Desktop\src\Services\uProducaoService.pas`
  - Constantes na interface: `CFG_TALAO_RELATORIO`, `CFG_TALAO_RELATORIO_M2`,
    `CFG_TALAO_MODELO`, `CFG_MAPA_MODELO` (chaves da tabela `CONFIGURACAO`).
  - Privados: `ResolverCaminhoRelatorio(configurado, arquivoPadrao)` (lógica que
    era só do talão) e `GravarChaveConfig(chave, valor, descricao)` — valor vazio
    = DELETE (restaura padrão), senão UPDATE/INSERT; **uma transação** com
    `RegistrarAuditoria` e `Confirmar`/`Cancelar`.
  - Públicos novos: `CaminhoRelatorioTalaoModelo(1|2)`,
    `DefinirCaminhoRelatorioTalaoModelo`, `CaminhoRelatorioMapaModelo(1|2)`,
    `ModeloAtivo(chave)` (ausente/inválido = 1) e
    `DefinirModeloAtivo(chave, modelo): Boolean` (**False = não gravou** → a tela
    não recarrega, evitando COMMIT à toa).
  - `CaminhoRelatorioTalao`/`DefinirCaminhoRelatorioTalao` agora **delegam ao
    Modelo I** (comportamento antigo preservado; única diferença: na *primeira*
    gravação o texto de auditoria passou a mostrar o valor cru da chave em vez do
    caminho padrão resolvido).
- `Desktop\src\Views\uFrmMapaProducao.pas`
  - `PrepararRelatorioTalaoModelo(1|2)` / `PrepararRelatorioMapaModelo(1|2)` —
    MESMOS datasets para os dois modelos: `frDBTalao`/`frDBMapa`/`qryMapaRel` são
    criados no `FormCreate` e compartilhados; só o `.lrf` carregado muda.
  - `PrepararRelatorioTalao`/`PrepararRelatorioMapa` (usados por visualizar,
    imprimir e exportar PDF) passaram a usar o **modelo ativo**.
  - `CaminhoRelatorioMapa` agora delega ao service (era caminho fixo no form).
  - `VisualizarModeloTalao/Mapa`: valida → grava o modelo ativo → se gravou chama
    `CarregarMapas` (o COMMIT invalida os cursores SQLDB) → carrega → `ShowReport`.
  - `MarcarModelosNoMenu` marca o modelo ativo antes do `PopUp` (try/except: falha
    de leitura não impede o menu de abrir).
- `Desktop\src\Views\uFrmMapaProducao.lfm` — 4 itens **puramente aditivos**:
  `Modelo I/II - visualizar talões` logo após `Visualizar talões` e
  `Modelo I/II - visualizar mapa` logo após `Relatório do mapa (visualizar)`.
  **Nenhum item existente mudou de legenda nem virou submenu**: a suíte de UI só
  enxerga itens de nível superior (MSAA no HMENU) e exige que `'(visualizar)'`,
  `'Exportar talões'`, `'mapa (exportar PDF)'` e `'abrir editor'` continuem
  ações diretas (clique que abre janela).
- `Desktop\relatorios\talao_modelo2.lrf` e `mapa_producao_modelo2.lrf` — cópias
  **byte a byte** dos Modelos I (SHA-256 idêntico); `build_desktop.bat` já copia
  `*.lrf` para `bin\relatorios`.
- `Scripts\build_tests.bat` — passou a copiar os `.lrf` também (os testes
  conferem que os 4 arquivos existem ao lado do `Tests.exe`).
- `Desktop\src\Tests\uProducaoTest.pas` — 2 testes novos:
  `TestModelosRelatorioApontamArquivosDiferentes` (nomes, arquivos distintos,
  existência) e `TestEscolhaDoModeloFicaNaConfiguracao` (round-trip na
  `CONFIGURACAO`, sem regravar quando a escolha não muda, **restauração do estado
  original no `finally`**).

**Fechado em 30/10:**

1. **Origem dos audits 134/147 esclarecida — não eram das suítes.** A suíte de UI
   (`fase6_01.ps1`) e a de unit, ambas rodadas do zero a partir de banco limpo,
   deixam `RESTOS = 0` e a auditoria estável (15 linhas, inalteradas). Eram
   cliques numa instância do `ERP2026.exe` deixada aberta pela suíte de UI (ela
   **não mata o processo** no fim — confirmado e encerrado pid 13220).
2. **Rastro removido**: as 2 chaves (`PRODUCAO_TALAO_MODELO`,
   `PRODUCAO_MAPA_MODELO`) e os audits de teste (134, 141–147, 154–157). Sobraram
   só os 3 registros legítimos de 18/10 (IDs 52/58/59 — histórico do app).
3. **Teste passou a limpar também a própria auditoria**: o `finally` de
   `TestEscolhaDoModeloFicaNaConfiguracao` apaga as chaves e as linhas de
   `LOG_SISTEMA` acima do topo capturado no início (convenção "teste não deixa
   rastro"); antes ele deixava 4 linhas por rodada.
4. **Docs**: `TESTES_EXECUTADOS.md` ganhou a seção "Modelos I e II dos relatórios
   de Talão e de Mapa (30/10/2026)" e o título foi atualizado.
5. **Verificação final verde (30/10)**: `build_desktop.bat` **0 warning / 0 erro**;
   `run_tests.bat` **58/58** (inclusive de banco limpo); `fase6_01.ps1`
   **FASE6-01 CONCLUIDO**.

**Não é desta rodada**: **itens de menu inertes** — ver "Pendências (fora do
módulo Produção)".

---

## Pool de conexões da API (concluído em 30/10)

Pendência: *"API usa conexão única → pool de conexões (produção)"*.

**O problema.** O Horse (provider `FPC.HTTPApplication`) atende cada requisição em
**thread própria** (`THTTPApplication.Threaded := True`, `TFPHTTPConnectionThread`,
com keep-alive). Com uma única `TIBConnection` para o servidor inteiro, duas
requisições simultâneas disputariam a **mesma** conexão e a **mesma** transação.

**O que foi feito:**

- `API\src\Config\uConexao.pas` reescrito: **pool com afinidade por thread** —
  cada thread de requisição recebe a **sua** `TConexao` (conexão + transação).
  `TConexaoPool` com `Obter`, `Devolver`, `LiberarThreadsMortas` e `Descricao`.
- **API pública não mudou** (`GetInstance`, `ReleaseInstance`, `Conectar`,
  `Confirmar`/`Cancelar`…) → as **6 unidades de rota (15 pontos** de
  `TConexao.GetInstance`) **não foram tocadas**.
- Conexões já saem **conectadas** (reconectam sozinhas se o Firebird reiniciar) e
  `Desconectar` faz `Rollback` antes de fechar (nada fica transação pendurada).
- **Reciclagem de vagas por thread morta** (Windows: `OpenThread` +
  `GetExitCodeThread` = `STILL_ACTIVE`): a thread keep-alive morreu → a vaga
  volta ao pool e a conexão do Firebird é fechada; sem isso o servidor esgotaria
  o pool com o tempo. Fora do Windows `ThreadViva` assume viva (`{$ELSE}` perde só
  a reciclagem, o limite continua valendo).
- **Espera em vez de compartilhar**: sem vaga livre, `Obter` espera ~5 s
  (250 × 20 ms) e só então falha apontando `ERP_API_POOL` — **nunca** entrega a
  mesma conexão a duas threads.
- Tamanho via variável de ambiente **`ERP_API_POOL`** (padrão **8**, limitada a
  2..64); o pool nasce no `initialization` e morre no `finalization`.
- `TConexao.PoolDescricao` impresso no startup (`ERP2026API.lpr`), ex.:
  `Pool de conexoes: pool=3 conexoes, 1 em uso`.
- `DevolverAtual` existe como opção, mas **nenhuma rota o chama**: a reciclagem é
  pela morte da thread — e é justamente isso que o teste comprova.

**Teste de concorrência** (`Scripts\testes\pool_api.ps1`):

1. API subida com **`ERP_API_POOL=3`** de propósito (força o caminho de espera).
2. `POST /api/login` → token.
3. **Fase 1 (keep-alive)**: 40 requisições / 20 simultâneas em `GET /api/clientes`.
4. **Fase 2 (TCP nova por requisição)**: no servidor cada request roda numa
   **thread nova** — com só 3 conexões no pool as 40 passam **só** reciclando vagas
   de thread morta.
5. `GET /api/clientes` sem token; encerra a API no fim.

**Verificação (30/10):**

- `Scripts\build_api.bat` → **0 warning / 0 erro**.
- `Scripts\testes\pool_api.ps1` → **POOL-TEST CONCLUIDO**: fase 1
  **200=40, 401=0, outros=0, exceções=0**; fase 2 idem; sem token **401**.
- **Rastro no banco: nenhum** — a API não grava em `LOG_SISTEMA` e o teste só lê.
  Conferido depois do run: `LOG_SISTEMA` = 63 linhas **todas de 18/10** (história
  legítima do módulo, incluindo os 3 audits de `CONFIGURACAO` 52/58/59) e
  `CONFIGURACAO` = só as 3 chaves de produção (os modelos seguem ausentes =
  Modelo I, que é o padrão).
- Desktop **não foi tocado** nesta rodada (build/testes verdes na verificação do
  Modelo I/II acima).

**Docs**: `TESTES_EXECUTADOS.md` ganhou a seção "Pool de conexões da API
(30/10/2026)" e o título foi atualizado.

---

## Telas de administração (concluído e commitado em 30/10 — `f746c12`)

Os 4 itens que eram inertes no menu principal foram implementados e ligados
(`OnClick`): **Financeiro ▸ Caixa**, **Sistema ▸ Configurações**,
**Sistema ▸ Permissões** e **Relatórios ▸ Central de Relatórios**.

**Services novos** (`Desktop\src\Services\`, regra de negócio fora dos forms):

- `uCaixaService.pas` — `CarregarCaixas` / `CarregarMovimentos` /
  `CarregarResumo`. **Só leitura** (o PDV é quem abre/fecha caixa);
  `SALDO`/`ENTRADAS`/`SAIDAS` usam `CAST(... AS NUMERIC(18,4))` na subconsulta
  `COALESCE` (sem isso o SQLDB devolve `ftUnknown`).
- `uConfiguracaoService.pas` — `Carregar` / `Gravar` / `Excluir` da
  `CONFIGURACAO` da empresa, com auditoria na mesma transação. **Valor vazio =
  apagar a chave** (ela volta ao padrão do código).
- `uPermissaoService.pas` — `CarregarGrupos` / `CarregarPermissoes` /
  `Gravar` (**UPSERT** por `GRUPO_ID`+`MODULO`+`TELA`, comparados em
  MAIÚSCULAS, igual ao `TemPermissao`) / `Excluir`; tudo com auditoria.

**Telas novas** (`Desktop\src\Views\`): `uFrmCaixa` (2 grades + resumo),
`uFrmConfiguracoes` (herda `TfrmCadastroBase`), `uFrmPermissoes` (matriz
grupo × tela + gates `PODE_*`), `uFrmCentralRelatorios` (`.lrf` com caminho,
modelo ativo e situação + atalho para a tela do Mapa — a **execução** do
relatório continua na tela do Mapa, porque depende do mapa selecionado).

**Permissões**: as 4 telas têm gate de **abrir** (`VISUALIZAR`) no menu e gates
de **INSERIR/EXCLUIR** nos botões de gravar/excluir da própria tela de
Permissões (`uPermissao` ganhou `MODULO_SISTEMA/TELA_CONFIGURACOES/
TELA_PERMISSOES/MODULO_FINANCEIRO/TELA_CAIXA/MODULO_RELATORIOS/
TELA_CENTRAL_RELATORIOS`). Seed em dois lugares, como no precedente do 012:
`Banco\007_initial_data.sql` (banco novo) + `Banco\013_telas_administracao.sql`
(idempotente, já executado no `DADOS.FDB`; `PERMISSAO` = 8 linhas).

**Bug visual corrigido na tela Permissões**: a grade ficava **em branco** (sem a
linha de títulos) — as colunas existiam (`cols=8`) mas a linha de títulos saía
com altura zero. Fix: colunas **persistentes no `.lfm`** (mesmo padrão da tela
do Mapa), em vez de criadas só em runtime; `ConfigurarGrid` ficou só com
`ReadOnly := True`.

**Validação (30/10)**: `build_desktop.bat` 0/0; `run_tests.bat` **62/62** (4
testes novos em `uTelasAdmTest`, que limpam todo o rastro — `LOG_SISTEMA`
voltou a 63, nenhum resíduo); `Scripts\testes\telas_adm_ui.ps1` **CONCLUIDO**
(abre as 4 telas pelo menu lendo os IDs por caption); `dump_menu_ids.ps1`
regenerado (Mapa de Produção segue = 21). Evidências em
`Documentacao\evidencias\telas_adm_0*.png`.

---

## Redesenho do layout Android — Material You (concluído e commitado em 30/10 — `d16500e`)

Pedido explícito: modernizar o visual do app Android. Escopo acordado: **só
visual** (nenhuma lógica de Activity/ViewModel/API foi tocada), direção
**Material You + cores dinâmicas**, validado com **APK + screenshots** no
emulador `Pixel_9`.

**Bases novas** (`Android\android\app\src\main\`):

- `res\values\themes.xml` + `res\values-night\themes.xml` — `Theme.Erp2026`
  sobre `Theme.Material3.DayNight` (**com** ActionBar, para os títulos das
  telas de lista continuarem aparecendo como antes), status/nav bar no tom de
  fundo.
- `res\values\colors.xml` + `res\values-night\colors.xml` — paleta estática
  (azul `#4F6BED`) com variantes clara/escura; verde/vermelho semânticos para
  o Financeiro.
- `java\...\App.java` (novo, registrado no Manifest) —
  `DynamicColors.applyToActivitiesIfAvailable`: no **Android 12+** a paleta
  inteira vem do papel de parede (Material You); abaixo do 12 fica a paleta
  estática. Nenhuma Activity foi alterada.
- `app\build.gradle` — material `1.9.0` → `1.12.0`.
- `AndroidManifest.xml` — `android:theme=@style/Theme.Erp2026` +
  `android:name=.App`.

**Os 8 layouts redesenhados** (`res\layout\`), todos com **os mesmos
`android:id`** (o Java os lê por `findViewById`; nada mudou de comportamento):

| Layout | O que mudou no visual |
|---|---|
| `activity_main` (login) | selo circular "ERP", `TextInputLayout` outlined com cantos 16dp, password toggle, botão filled 56dp |
| `activity_dashboard` | botões `MaterialButton` (1 filled + 5 tonal + "Sair" outlined vermelho), cantos 20dp |
| `activity_clientes` / `_estoque` / `_vendas` | lista dentro de `MaterialCardView` (cantos 20dp), divisores com cor do tema, "Tentar novamente" tonal |
| `activity_financeiro` | cartão de totais em `colorPrimaryContainer` (verde/vermelho semânticos) + lista em card |
| `activity_inserir_cliente` | formulário em card com `TextInputLayout` outlined (UF+CEP lado a lado) |
| `activity_consultar_clientes` | texto monoespaçado dentro de card |

**Validação (30/10)**: `Scripts\build_android.bat` → **BUILD SUCCESSFUL**;
APK instalado no emulador `Pixel_9` (login `admin`/`admin123` via API no ar);
as 8 telas abrem e listam **dados reais** da API (8 clientes, 3 produtos);
evidências em `Documentacao\evidencias\android_0*_*.png`.

---

## Redesenho em 4 abas + cadastros da fase 1 (concluído em 31/10)

Redesenho de navegação do Desktop e cadastros novos (ver
`Documentacao\DESENHO_NOVAS_ABAS.md`, a fonte do desenho).

### Banco — migração `014`

- `Banco\014_suprimentos_fiscal.sql` (+ `014_..._rollback.sql`), aplicada e
  **testada em cópia** (aplica → rollback limpo) antes de ir para o
  `DADOS.FDB` real.
  - **9 tabelas novas:** `PRODUTO_FISCAL`, `MATERIAL`, `COR`,
    `PRODUTO_FINANCEIRO`, `PEDIDO_COMPRA`(+`_ITEM`), `ESTOQUE_MATERIAL`,
    `MOVIMENTO_MATERIAL`, `MOVIMENTO_FINANCEIRO`.
  - **4 colunas aditivas:** `PRODUTO.PRODUTO_FISCAL_ID`,
    `FICHA_TECNICA.TIPO_BASE`/`ID_BASE`, `CONSUMO_MATERIAL_ITEM.STATUS_PRODUCAO`.
  - permissões de `SUPRIMENTOS`/`FINANCEIRO` (grupo 1) sem duplicar.
- **`PRODUTO` NÃO foi renomeada** — o Firebird não suporta
  `ALTER TABLE ... RENAME` (erro "Token unknown - RENAME", testado). Como
  `PRODUTO` **já é** a tabela usada em pedido/venda (produto de produção),
  mantivemos o nome físico e o `PRODUTO_PRODUCAO` ficou como nome **conceitual**
  do modelo. Aditivo apenas `PRODUTO_FISCAL_ID` — os 524 pontos de código que
  citam `PRODUTO` ficaram intactos. Registro no desenho §5.

### Código (models, services, telas, menu)

- **4 models:** `uProdutoFiscal`, `uMaterial`, `uProdutoFinanceiro`, `uCor`.
- **5 services:** `uProdutoFiscalService`, `uMaterialService`,
  `uProdutoFinanceiroService`, `uCorService` (padrão `TServiceBase`/
  `TRepositoryBase`, SQL parametrizado, auditoria via `LogOperacao`).
- **5 telas novas** (herdam `TfrmCadastroBase`, exceto Compras que é
  master-detail no padrão da `uFrmPedidoVenda`): `uFrmProdutoFiscal`,
  `uFrmMaterial`, `uFrmProdutoFinanceiro`, `uFrmMovimentoFinanceiro`,
  `uFrmCompras` (cabeçalho + itens `sgItens`, gera `PEDIDO_COMPRA`).
- **Menu reorganizado em 4 abas de negócio** (`uFrmPrincipal`): a barra começa
  por **Suprimentos · Produção · Financeiro · Fiscal**; vêm depois os utilitários
  (Cadastros, Estoque, PDV, Relatórios, IA, Sistema). Movimentos:
  - `Consumo de Materiais` → **Suprimentos**;
  - `Produto Produção` (era "Produtos" em Cadastros), `Novo Pedido`,
    `Novo Orçamento`, `Lista de Pedidos` → **Produção**;
  - `Nota de Saída` (de Vendas) e `Nota de Entrada` (de Compras) → **Fiscal**;
  - seções de topo `Compras`/`Vendas` **removidas** (conteúdo redistribuído);
  - itens novos: Materiais, Compras, Produtos Financeiros, Produto Fiscal,
    Movimentação Financeira — todos com `OnClick`.

### Verificação verde (31/10)

- `Scripts\build_desktop.bat` → compila, **0 warning / 0 erro** (só hints
  "Sender não usado" inofensivos).
- `Scripts\run_tests.bat` → **62/62** (nenhum teste quebrou; nenhum novo ainda).
- Cruzamento estático (evita crash em runtime que o compilador não pega):
  campos `.pas` × objetos `.lfm` conferem nas 6 telas mexidas; todos os
  `OnClick` do `.lfm` existem como método.
- Smoke visual em runtime **não foi capturável** neste ambiente (a janela do
  app fica em sessão/desktop isolado — `GetWindowRect` devolve 0×0); a
  confiança vem da verificação estática + build + suíte acima.

### Consumo automático no mapa (concluído em 31/10)

O consumo passou a ter duas **bases de cálculo**, escolhidas ao gerar:

- **Produzido** (padrão, manual): só os talões **CONCLUÍDOS** entram —
  comportamento antigo, preservado;
- **Planejado** (automático): usa a **quantidade planejada do item do mapa**
  (`MAPA_PRODUCAO_ITEM.QUANTIDADE`), gerando o consumo já no início da
  produção, sem depender de talão concluído.

`TProducaoService.GerarConsumoMaterial` ganhou o parâmetro opcional
`APorPlanejado: Boolean = False` (quem já chamava continua igual). A fórmula é
a mesma nos dois casos — só muda a base (numerador):

    QTD_PREVISTA = (base / QUANTIDADE_BASE) × insumo × (1 + perda%)

`base` = produzido (talões concluídos) ou planejado (item do mapa). A auditoria
passou a registrar `BASE=PLANEJADO|PRODUZIDO`. **Confirmar** (baixa no estoque)
e **Estorno** continuam iguais para as duas bases.

Na tela **Mapa de Produção → Novo Mapa** há o checkbox **"Consumo automático"**
(`chkConsumoAutomatico`, em `pnlRodapeCriar`): marcado, ao gerar o mapa o
sistema chama `GerarConsumoMaterial(..., APorPlanejado=True)` na sequência.
Falha na geração do consumo **não desfaz** o mapa já criado (só avisa).

**Verificação manual sugerida** (sem teste automatizado — a fixture de
PRODUTO/FICHA/MAPA é pesada e poderia ser frágil; anotado como follow-up):
criar um produto com ficha técnica ativa; criar um mapa com quantidade
planejada e **nenhum** talão concluído; marcar "Consumo automático"; gerar. O
`CONSUMO_MATERIAL_ITEM` deve gravar `QTD_PREVISTA = (planejada / base) × insumo
× (1 + perda)`. Repetir **sem** marcar: deve falhar com "o mapa ainda não tem
produção concluída".

### Banco da fase 1 — PRONTO (migration `015_completar_fase1.sql`)

Aplicado no `DADOS.FDB` real (backup `DADOS_backup_antes_015.fdb`), testado antes
em cópia. Build 0 erros · suíte **62/62**. Conteúdo:
- **`STATUS_PRODUCAO`** ganhou CHECK (`ABERTO`/`PARCIALMENTE_CONCLUIDO`/`CONCLUIDO`).
- **Fusão Fiscal+Financeiro** (decisão: "produto fiscal e financeiro é o mesmo"):
  `PRODUTO_FISCAL` absorveu `TIPO` (S/O) + `VALOR`; `PRODUTO_FINANCEIRO` (vazia)
  **removida**; tela de Produto Fiscal virou a única (ganhou Tipo/Valor); menu e
  build limpos.
- **Itens de nota → `PRODUTO_FISCAL`** (B2): `NOTA_ENTRADA_ITEM` + `MATERIAL_ID`
  + `PRODUTO_FISCAL_ID`; `NOTA_SAIDA_ITEM` + `PRODUTO_FISCAL_ID`.
- **Rename** `MOVIMENTO_FINANCEIRO.CONTAPRODUCAO_ID` → `CONTA_ID` (pend. 7).
- **Cadastros geográficos (novos):** `PAIS`→`ESTADO`→`CIDADE`; seed Brasil + 27 UFs.

### Pendências desta fase (próximos passos)

- **`STATUS_PRODUCAO` por talão**: a regra (recalcular a cada talão concluído) —
  coluna e CHECK prontos, falta o hook no service de bipagem/conclusão.
- **Notas lerem o `PRODUTO_FISCAL`**: colunas prontas; falta o Service preencher
  NCM/CFOP/CST/alíquotas a partir do produto fiscal vinculado.
- **Unificar CLIENTE + FORNECEDOR** (novo, decidido): tabela única com `TIPO`
  (C=cliente/F=fornecedor). **Alto risco — adiado para etapa própria:** 49 refs
  de `CLIENTE_ID`/`FORNECEDOR_ID` (NF-e, contas a receber/pagar, pedidos, API) e
  estruturas diferentes (`NOME` vs `RAZAO_SOCIAL`/`NOME_FANTASIA`/`TIPO_PESSOA`/
  `IE`). Precisa de plano detalhado + aprovação antes de mexer no núcleo fiscal.
- **CRUD de País/Estado/Cidade** (telas) + eventual vínculo em CLIENTE/FORNECEDOR
  (hoje ainda em texto).
- **Re-layout da tela de Consumo** (topo = lista de mapas + item; rodapé = grid
  dos materiais com prevista/real/custo/status).
- **Produto Produção com Cores**: expor `COR` + Ficha Técnica da Cor na tela de
  produto (`uFrmProdutos`) — models/services já prontos.
- **Compras → Nota de Entrada**: o botão Confirmar hoje só grava o pedido;
  falta gerar a `NOTA_ENTRADA` a partir dele.
- **Android** (deferido): API `POST /api/orcamentos` + bottom nav Material +
  telas.

---

## O que foi feito nas últimas rodadas (FASEs 6–8)

- **Bug "editar relatório" (reportado) — resolvido e commitado na FASE 6**: a unit
  `lr_desgn` não estava linkada — sem ela `TfrReport.DesignReport` retorna **em
  silêncio** (sem janela, sem erro). Fix: `lr_desgn` no uses de implementação de
  `uFrmMapaProducao.pas`. Editor agora abre "Designer - talao.lrf", fecha (WM_CLOSE),
  reabre, e salva no `.lrf` certo (caminho vem do `LoadFromFile`).
- **FASE 7**: `uACBrHelper.ImportarXML` (INSERT com colunas inexistentes → *Column
  unknown*) e `uServiceBase.LogOperacao` (concatenação + `USUARIO_ID=0`) passaram a
  delegar ao `uAuditoria` (parametrizado, usuário/empresa da sessão); `CAST` nos
  `COALESCE((subquery),0)` de `uCopilotoERP` (o SQLDB lia 0); 10 testes novos.
- **FASE 8**: docs (`TESTES_EXECUTADOS.md` §7, `AMBIENTE_RODANDO.md`), mapa de IDs de
  menu (`Documentacao\MAPA_IDS_MENU.md`, regenerável por `Scripts\dump_menu_ids.ps1`;
  **ID 21 = Mapa de Produção**) e regressão final completa.

---

## Onde estão as coisas

| O quê | Onde |
|---|---|
| Suíte de **UI** (autônoma) | `Scripts\testes\{erpui, fase5lib, fase6_01, fase6_pdftext}.ps1` |
| Suíte de **unit tests** | `Scripts\build_tests.bat` / `Scripts\run_tests.bat` → `Desktop\bin\Tests.exe` |
| Testes do app **Android** (JVM) | `Android\android\app\src\test\java\com\example\erp2026_mobile\SincronizacaoTest.java` (`Scripts\run_tests_android.bat`) |
| Testes de Produção | `Desktop\src\Tests\uProducaoTest.pas` (+ `uTestRunner.pas`, `Tests.lpi`) |
| Testes das telas de administração | `Desktop\src\Tests\uTelasAdmTest.pas` (+ `uTestRunner.pas`, `Tests.lpi`) |
| Suíte de UI das telas novas | `Scripts\testes\telas_adm_ui.ps1` (abre as 4 telas pelo menu) |
| App Android (tema Material You) | `Android\android\app\src\main\res\{values,values-night}\` + `java\...\App.java` (cores dinâmicas 12+) |
| App Android (configuração por empresa) | `Android\CONFIGURACAO_POR_EMPRESA.md` + `java\...\Configuracao.java` / `ConfiguracaoActivity.java` |
| IDs de menu | `Documentacao\MAPA_IDS_MENU.md` (+ gerador `Scripts\dump_menu_ids.ps1`) |
| Evidências PNG (gitignored) | `Documentacao\evidencias\fase6_01..06_*.png`, `telas_adm_0*.png`, `android_0*_*.png` |
| PDFs gerados | `Desktop\bin\relatorios\taloes_mapa_1.pdf`, `mapa_1.pdf` |

---

## Para continuar (ao ligar o PC)

0. **Próximo marco:** a suíte desktop das áreas cobertas fechou (cadastros,
   notas fiscais, caixa, contas, estoque, pedidos de venda, compras, orçamento
   e PDV). O próximo passo é **Movimento Financeiro**; depois
   Inventário/Kardex, Consumo/Ficha/Bipagem/Cores e NFe.
1. Firebird 5 ativo (serviço) — o banco é `Banco\DADOS.FDB`.
2. Abrir o app: `Desktop\bin\ERP2026.exe` (login `admin` / `admin123`).
3. Build: `Scripts\build_desktop.bat` (matar `ERP2026.exe` antes, se estiver aberto).
4. Testes unit: `Scripts\run_tests.bat` → esperado **288/288**.
5. Testes UI: `powershell -NoProfile -ExecutionPolicy Bypass -File Scripts\testes\telas_todas_ui.ps1`
   → esperado **TELAS-DESKTOP-UI CONCLUIDO** (33/33); `... Scripts\testes\fase6_01.ps1`
   → esperado **FASE6-01 CONCLUIDO**; e
   `... Scripts\testes\telas_adm_ui.ps1`
   → esperado **TELAS-ADM-UI CONCLUIDO**.
6. Teste da API: `powershell -NoProfile -ExecutionPolicy Bypass -File Scripts\testes\pool_api.ps1`
   → esperado **POOL-TEST CONCLUIDO** (sobe a API com `ERP_API_POOL=3`; se a porta
   9000 estiver ocupada, mate `ERP2026API.exe` antes).
7. APK Android: `Scripts\build_android.bat` → esperado **BUILD SUCCESSFUL**
   (visual Material You — conferir no emulador `Pixel_9`; o app consome a API
   em `10.0.2.2:9000`, então a API precisa estar no ar). Para apontar para
   outro servidor/empresa, use o menu **⋮ ▸ Configuração (servidor e empresa)**
   dentro do app (ver `Android\CONFIGURACAO_POR_EMPRESA.md`).
8. Testes Android (JVM, sem emulador): `Scripts\run_tests_android.bat`
   → esperado **5/5** (`SincronizacaoTest`, JUnit + Robolectric).

---

## Pendências (fora do módulo Produção — próximo trabalho)

- ~~Senhas em **SHA-256**~~ — **concluído (19/10)**.
- ~~`uClienteService.pas` monta SQL com `Format` → parametrizar.~~ — **concluído (19/10)**.
- ~~`uMiddlewareJWT.pas` rotula HS256 mas usa HMAC próprio~~ **concluído (19/10)**: HS256 real em `uHMAC.pas` (HMAC-SHA256 RFC 2104, sobre `SHA256Raw`) + assinatura em tempo constante.
- ~~API usa conexão única → pool de conexões (produção).~~ — **concluído (30/10)**:
  pool com afinidade por thread em `uConexao.pas` (seção própria acima);
  `Scripts\testes\pool_api.ps1` prova 40 req / 20 simultâneas com pool de 3.
- ~~Consolidar `Banco\004_tables.sql` / `banco_simplificado.sql` vs banco real.~~ —
  **concluído (19/10)**. Gerador `Desktop\src\Tools\GerarSchema.lpr` lê o metadata
  `RDB$*` do banco real e emite `Banco\schema_canonico.sql` (34 tabelas, 34 generators,
  6 domains, 111 constraints — 34 PK + 65 NOT NULL + 12 CHECK —, 34 índices, 36 triggers).
  Validação: `Scripts\testes\schema_roundtrip.ps1` (banco novo × real → 450 campos,
  diff vazio) e `Scripts\testes\banco_fresco.ps1` (banco novo completo com sementes).
  `004_tables.sql`/`banco_simplificado.sql` ficaram marcados como `[SUPERADO]`
  (conteúdo intacto); `executar_banco.bat` passou a usar `schema_canonico.sql`
  + `007_initial_data.sql` (antes gerava só 22 das 34 tabelas).
- ~~Itens de menu inertes (sem `OnClick`): Financeiro > Caixa, Sistema > Configurações,
  Sistema > Permissões, grupo Relatórios.~~ — **concluído (30/10)**: as 4 telas foram
  implementadas e ligadas ao menu (seção própria abaixo).
- ~~Redesenhar o layout do app Android para visual mais moderno.~~ — **concluído
  (30/10)**: Material You (cores dinâmicas no 12+) + Material 3 claro/escuro,
  8 layouts redesenhados com IDs intactos (seção própria acima). Sem pendências
  abertas do usuário — o próximo passo é o que for pedido.
- ~~Android: configuração por empresa (URL do servidor + código de usuário).~~ —
  **concluído (02/11)**: commit `67d26f4`, tela `ConfiguracaoActivity`, dados em
  `SharedPreferences`, validado no emulador `Pixel_9` (ver "Estado atual da
  sessão"); uso em `Android\CONFIGURACAO_POR_EMPRESA.md`.
- ~~Encoding dos literais acentuados (`NF de saÃ­da` no `CONTA_RECEBER`).~~ —
  **concluído (02/11)**: `SetMultiByteConversionCodePage(CP_UTF8)` no app/testes,
  sem `-FcUTF8`; contorno local removido e banco sem mojibake (§3.16).
- ~~**Cadastro de produto não grava `CATEGORIA_ID`/`UNIDADE_ID`**~~ —
  **concluído (07/11)**: `uFrmProdutos.Salvar` passou a gravar as duas colunas
  no `INSERT`/`UPDATE`, `PreencherCampos` reseleciona os combos e `Validar`
  exige categoria/unidade (domínio `DM_ID` é `NOT NULL`). Commit `fed1cbd`
  (§3.28).

---

## Avisos e suposições (NÃO reabrir — já resolvido/decidido)

- **Nenhum pacote novo foi instalado** no Lazarus: `lazreport`/`lr_pdfexport` já
  existentes são só *requeridos* no `.lpi`; `lr_desgn` entrou por `uses`.
- **Impressora padrão permanece "Microsoft Print to PDF"** — os testes só geram PDF
  (`TlrPdfExportFilter`); nunca chamar `PrintPreparedReport` num teste.
- Erros FASE 6 já resolvidos (não investigar de novo): `TIBConnection Fetch` (datas →
  duplo `CAST(CAST(x AS DATE) AS VARCHAR(10))`), `Undefined symbol: frDBMapa."..."`
  (expressões do `.lrf` usam a query `qryMapaRel`, definida no `FormCreate`), clique em
  `Aj&uda` no SaveDialog (comparar removendo `&`), nome do arquivo do diálogo Vista
  (lê o sugerido; detecta o PDF novo por `LastWriteTime`).
- Estado do banco: 1 mapa (NUMERO 1), 4 talões todos com código de barras, seed de
  `PERMISSAO` com as 4 telas do módulo (grupo 1, tudo `S`); os testes limpam as linhas
  de `LOG_SISTEMA` que criam (0 remanescentes).
- Suposições FASEs 6–8: editor modeless (padrão LazReport); `ImportarXML` continua stub
  (só a auditoria foi corrigida); testes rodam no **mesmo** `DADOS.FDB` de desenvolvimento;
  IDs de menu estáveis para o mesmo executável (regenerar com o script se o menu mudar);
  "FASE 8" = encerramento/documentação (não havia plano persistido).
- **Transação em teste que chama um service**: o `Confirmar` do service faz `Commit`
  na `TSQLTransaction` compartilhada do singleton. Qualquer `DELETE`/`UPDATE` de
  limpeza logo depois precisa abrir transação própria (`Transaction.StartTransaction`),
  senão o SQLDB descarta o comando em silêncio e o teste deixa rastro — foi o caso
  do `TestServiceClienteApostrofo` (3 linhas de `LOG_SISTEMA` órfãs, já removidas).

---

## Atualizacao 16/12/2026 (F10 desktop: contagem e ajuste de inventario)

- **F10 desktop (marco 3.104):** `TInventarioService.RegistrarContagem` valida
  produto ativo, com `CONTROLA_ESTOQUE='S'` e da empresa da sessão, quantidade
  contada não negativa e limites de documento (50) e observação (255); grava o
  movimento 'I' da contagem (a trigger não altera o saldo) e, se houver
  diferença para o saldo atual, o ajuste 'A' (maior) ou 'S' (menor) na mesma
  transação, com auditoria em `LOG_SISTEMA`; devolve saldo anterior, contado,
  diferença e IDs dos movimentos.
- **Tela:** `uFrmInventario` ganhou o botão "Contar..." (permissão de inserção)
  e o diálogo modal `TfrmContagemInventario` criado por código (quantidade
  contada, documento e observação); ao confirmar mostra o resumo do ajuste e
  recarrega a grade.
- **Testes/validação:** 4 testes novos em `uInventarioTest`
  (`TestInvContagemAjustePositivo`, `TestInvContagemAjusteNegativo`,
  `TestInvContagemSemDiferenca`, `TestInvContagemRecusas`); `build_desktop.bat`
  **0/0**; `run_tests.bat` **422/422**. Smoke `telas_todas_ui.ps1 -ApenasId 37
  -SemEvidencia` 1/1 (10 controles); E2E temporário fora do repo abriu o app,
  pesquisou produto `F10UI*`, clicou "Contar...", informou 9 unidades e viu a
  mensagem de confirmação; banco conferido (saldo 9, movimentos 'I' 9 e 'A' 4),
  limpeza conferida (0 sobras) e `TESTE_TELAS_DESKTOP.md` restaurado.
- **Escopo:** só desktop (`uInventarioService.pas`, `uFrmInventario.pas/.lfm`,
  `uInventarioTest.pas`); sem mudança em API/Android/banco/schema; API 9000
  não foi reiniciada.

---

## Atualizacao 16/12/2026 (F11 desktop: operacoes de caixa)

- **F11 desktop (marco 3.105):** `uFrmCaixa` ganhou a faixa de ações com
  "Abrir Caixa", "Sangria", "Suprimento" e "Fechar Caixa" (e o rótulo do caixa
  aberto do usuário); `FormShow` aplica `PERM_INSERIR` em abrir/sangria/
  suprimento e `PERM_EDITAR` em fechar caixa. O diálogo modal
  `TfrmMovimentoCaixa` é criado por código (fora do catálogo de permissões) e
  aceita valor com vírgula ou ponto; sangria/suprimento exigem caixa
  selecionado aberto.
- **Regras:** a tela reutiliza `TPDVService.AbrirCaixa`, `RegistrarMovimento` e
  `FecharCaixa` (transação + auditoria em `LOG_SISTEMA`); `TCaixaService`
  continua somente leitura. Recusa caixa aberto duplicado, movimento fora de
  'E'/'S', valor inválido/negativo, caixa fechado, caixa inexistente e caixa de
  outra empresa.
- **Testes/validação:** 4 testes novos em `uCaixaTest`
  (`TestCaixaF11FluxoCompleto`, `TestCaixaF11Recusas`,
  `TestCaixaF11FechamentoUnico`, `TestCaixaF11EscopoEmpresa`); `uPDVTest` teve
  a limpeza dos caixas de teste corrigida para o prefixo `PDV` + data/hora;
  `build_desktop.bat` **0/0**; `run_tests.bat` **426/426**. Smoke
  `telas_todas_ui.ps1 -ApenasId 18 -SemEvidencia` 1/1 (13 controles); E2E
  temporário fora do repo abriu o app, abriu caixa com 100,50, lançou
  suprimento 50,25 e sangria 20,00, fechou com saldo 130,75 e conferiu status,
  valores e auditoria no banco; limpeza conferida (0 sobras) e
  `TESTE_TELAS_DESKTOP.md` restaurado. Os 456 caixas `PDV*` antigos deixados
  pela limpeza anterior no `DADOS.FDB` foram removidos (restaram os 3 caixas
  originais; 0 logs de caixa associados).
- **Escopo:** só desktop (`uCaixaService.pas`, `uFrmCaixa.pas/.lfm`,
  `uCaixaTest.pas`, `uPDVTest.pas`); sem mudança em API/Android/banco/schema;
  API 9000 não foi reiniciada.

---

## Atualizacao 16/12/2026 (F14: acrescimo no pedido de venda e itens)

- **F14 desktop/API (marco 3.106):** `TPedidoVendaService` passou a aceitar
  `TItemPedidoEntrada.Acrescimo` e `AAcrescimo = 0` em `TotalItemPedido`,
  `TotalDoPedidoVenda`, `TotalDoPedido` e `SalvarPedido` (10o arg, apos
  `ADataEntrega`), mantendo compatibilidade com os chamadores existentes.
  Totais: item = `qtd*valor - desconto + acrescimo`; pedido =
  `subtotal - desconto + acrescimo`, nunca negativos; acrescimo negativo do
  item/pedido e recusado. Gravacao de `PEDIDO_VENDA.ACRESCIMO` e
  `ITEM_PEDIDO.ACRESCIMO` (colunas ja existentes) e auditoria com
  `ACRESCIMO=`.
- **Orcamento/telas:** `uOrcamentoService` valida acrescimo negativo do item e
  `AtualizarOrcamento` calcula/grava `ACRESCIMO`; `uFrmOrcamento` e
  `uOrcamentoTest` inicializam `Acrescimo := 0`. `uFrmPedidoVenda` ganhou
  `edtAcrescItem`, `edtAcrescimo` (OnExit recalcula) e coluna `Acresc.` na grade
  (9 colunas, indices ajustados); `uFrmPedidoDetalhe` le `PV.ACRESCIMO` e
  `I.ACRESCIMO` e exibe o acrescimo.
- **API:** `uRotasVendas` le `acrescimo` do item e do pedido, recusa negativos
  com 400, calcula os totais com acrescimo, chama `SalvarPedido(..., 'P', 0,
  LAcrescimo)` e devolve `acrescimo` no POST/GET (e `desconto`/`acrescimo` no
  item do GET); `uRotasOrcamentos` inicializa `Acrescimo := 0` e
  `Tamanhos := nil`.
- **Testes/validacao:** `uPedidoVendaTest` ganhou `TestPedidoSalvarComAcrescimo`
  e `TestPedidoSalvarAcrescimoComGrade`, alem de asserts de totais/recusas
  negativas; `build_desktop.bat` **0/0**; `run_tests.bat` **428/428**. Smoke
  `telas_todas_ui.ps1 -ApenasId 7 -SemEvidencia` 1/1 (29 controles); E2E de UI
  temporario (fora do repo) salvou pedido com item 2*10-1+3=22 e pedido
  desconto 2 + acrescimo 5 = 25, conferiu banco (ACRESCIMO 5/3, totais,
  auditoria ACRESCIMO=5), 0 sobras e `TESTE_TELAS_DESKTOP.md` restaurado.
  API compilada em diretorio temporario e testada em instancia temporaria na
  9001: `api_f1.ps1` OK + smoke F14 OK (POST/GET, totais, 400 negativos,
  auditoria, 0 sobras).
- **Escopo:** desktop + API (Services/Rotas) + testes; sem mudanca em
  Android/banco/schema (colunas `ACRESCIMO` ja existiam). API 9000
  **recompilada e reiniciada** com aviso previo no canal: PID **12976**,
  health ok/banco ok/pool 8, `api_todos.ps1` 7/7 OK e smoke F14 na 9000 OK.

---

## Atualizacao 17/12/2026 (F12: Copiloto IA consolidado e testado)

- **F12 desktop (marco 3.107):** o Copiloto IA (`uFrmCopiloto`) foi revisado e
  fechado: usa `TAssistenteIAService` em modo local/simulado (7 intencoes
  whitelisted filtradas por `EMPRESA_ID`, base `IA_CONHECIMENTO`, feedback
  Util/Nao util em `IA_INTERACAO`, LLM externo opcional com fallback),
  widget flutuante e tela `uFrmIAConhecimento`. No fechamento passou a exibir
  `modo=SIMULADO|LLM` na resposta, usar `COPILOTO` como contexto padrao, avisar
  pergunta vazia e aceitar o ensino compacto `frase=INTENCAO` sem espaco
  (corrigido em `TAssistenteIAService.Responder`).
- **Testes/validacao:** 6 testes novos em `uAssistenteIATest` (ensino compacto,
  frase ensinada, feedback util/nao util e preferencia de UI por tela, com
  limpeza de `F12_TESTE`); `build_desktop.bat` **0/0**; `run_tests.bat`
  **434/434**. Smoke `telas_todas_ui.ps1 -ApenasId 44 -SemEvidencia` 1/1 e E2E
  temporario fora do repo (pergunta vazia, `quanto vendi hoje` com
  `modo=SIMULADO`, feedback UTIL, Base de Conhecimento, ensino compacto, frase
  ensinada e feedback NAO UTIL) OK, com 0 sobras e
  `TESTE_TELAS_DESKTOP.md` restaurado. `api_assistente.ps1` OK na API 9000
  (`modo=SIMULADO`, health ok/banco ok/pool 8).
- **Escopo:** apenas desktop (`uFrmCopiloto.pas`, `uAssistenteIAService.pas`,
  `uAssistenteIATest.pas`) + docs; sem mudanca em Android/banco/schema/rotas
  da API; API 9000 nao foi reiniciada (binario segue com o F14).

---

## Atualizacao 17/12/2026 (F13: cadastro de produto com peso, fiscal, fornecedor e imagem)

- **F13 desktop (marco 3.108):** `TProdutoService` passou a ler/gravar
  `FORNECEDOR_ID`, `PESO_LIQUIDO`, `PESO_BRUTO`, `IMAGEM`,
  `PRODUTO_FISCAL_ID` e os campos fiscais completos (`CFOP_COMPRA`,
  `CST_ICMS/PIS/COFINS`, `ALIQ_ICMS/PIS/COFINS`); valida pesos/aliquotas nao
  negativos, imagem ate 255 caracteres, fornecedor `PESSOA` tipo 'F' ativo da
  empresa e produto fiscal ativo da empresa; vinculos/imagem vazios gravam
  NULL na mesma transacao com auditoria em `LOG_SISTEMA`.
- **Tela:** `uFrmProdutos.pas/.lfm` ganhou combos de Fornecedor/Produto Fiscal,
  campos de Peso Liquido/Bruto, Imagem e botao "Selecionar imagem..."
  (`TOpenDialog`); no UPDATE os campos fiscais ocultos sao preservados via
  `BuscarPorId`. Corrigida a carga de permissoes/estado no `FormCreate`
  (`CarregarPermissoesDaTela` + `ConfigurarEstado(efNavegando)`), que deixava
  `FPodeInserir` falso e bloqueava o botao Novo para o admin.
- **Testes/validacao:** 5 testes novos em `uCadastrosFase1Test`
  (`TestProdutoF13Completo`, `TestProdutoF13PesoNegativo`,
  `TestProdutoF13FornecedorInvalido`, `TestProdutoF13ProdutoFiscalInvalido`,
  `TestProdutoF13ImagemLonga`), com fixtures temporarias de
  `PESSOA`/`PRODUTO_FISCAL` e limpeza de `LOG_SISTEMA`; `build_desktop.bat`
  **0/0**; `run_tests.bat` **439/439**. Smoke
  `telas_todas_ui.ps1 -ApenasId 6 -SemEvidencia` 1/1 (40 controles) e E2E
  temporario fora do repo (Novo, peso negativo recusado, cadastro completo com
  fornecedor/produto fiscal/pesos/imagem, salvar, editar alterando peso/preco e
  limpando imagem/fornecedor para NULL preservando campos fiscais ocultos,
  excluir) OK, com 0 sobras no banco e `TESTE_TELAS_DESKTOP.md` restaurado.
- **Escopo:** apenas desktop (`uProdutoService.pas`, `uFrmProdutos.pas/.lfm`,
  `uCadastrosFase1Test.pas`) + docs; sem mudanca em API/Android/banco/schema;
  API 9000 nao foi reiniciada (binario segue com o F14).

---

## Atualizacao 18/12/2026 (F5 desktop: ciclo de vida do pedido de venda)

- **F5 desktop (marco 3.110):** `TPedidoVendaService` ganhou
  `CarregarPedido` (cabecalho com LEFT JOIN em `PESSOA`, itens com LEFT JOIN
  em `PRODUTO` e grade efetiva via `TGradeService.GradeDoItemPedido`, filtrado
  por `EMPRESA_ID`), `AtualizarPedido` (somente 'P'/'A', bloqueia mapa/nota
  ativos, revalida cliente/itens/produtos/descontos/observacoes, preserva
  `NUMERO`/`DATA_EMISSAO`/`STATUS`, remove e regrava itens/grade na mesma
  transacao, auditoria `PEDIDO_VENDA/U` com resumo antes/depois),
  `AlterarStatus` (valida codigo/transicao via `uPedidoStatus`, mesmo status
  e no-op, cancelar bloqueia mapa/nota ativos, UPDATE guardado pelo status
  atual, auditoria `STATUS`) e `ExcluirPedido` (somente 'P'/'A'/'C', bloqueia
  vinculos em `MAPA_PRODUCAO`/`NOTA_SAIDA`/`MOVIMENTO_CAIXA`/`FINANCEIRO`/
  `PAGAMENTO`, remove grades/itens/cabecalho, auditoria `D`).
- **Telas:** `uFrmPedidoVenda.pas/.lfm` ganhou modo edicao (`PedidoId` ativa
  `FormShow`: titulo "Pedido de Venda - Edicao", carrega cabecalho/itens/grade,
  combo de status de `TPedidoStatus` desabilitado, cliente inativo com sufixo
  "(inativo)"; salvar usa `AtualizarPedido` preservando a data de entrega, sem
  alterar o fluxo de novo pedido). `uFrmListaPedidos.pas/.lfm` foi alargada
  para 1120x520 e ganhou os botoes Editar, Alterar Status, Cancelar e Excluir
  (permissoes via `AplicarPermissaoAcao`/`PodeExecutarAcao`), SQL com
  `STATUS_COD` e dialogo modal `TfrmStatusPedido` (criado por codigo) listando
  somente as transicoes permitidas; a lista recarrega apos cada acao.
- **Testes/validacao:** 4 testes novos em `uPedidoVendaTest`
  (`TestCarregarPedido`, `TestAtualizarPedido`, `TestAlterarStatus`,
  `TestExcluirPedido`) e `LimparSobraPorSufixo` ampliada para remover
  mapas/notas/itens/grade/vinculos; `build_desktop.bat` **0/0**;
  `run_tests.bat` **450/450**; smoke `telas_todas_ui.ps1` **35/35 OK**; E2E
  temporario fora do repo OK (abriu a Lista de Pedidos, clicou Editar, conferiu
  numero/totais, adicionou item 001 2x75=150, alterou desconto para 5 e salvou
  com total 175, alterou status P->A pelo dialogo "Aprovado", cancelou e
  excluiu; auditoria U/STATUS x2/D conferida, 0 sobras no banco e
  `TESTE_TELAS_DESKTOP.md` restaurado).
- **Escopo:** apenas desktop (`uPedidoVendaService.pas`, `uFrmPedidoVenda.pas/
  .lfm`, `uFrmListaPedidos.pas/.lfm`, `uPedidoVendaTest.pas`) + docs; sem
  mudanca em API/Android/banco/schema; API 9000 nao foi reiniciada (PID 12976
  segue com o F14).

---

## Atualizacao 19/12/2026 (F6 desktop: pedido de compra)

- **F6 desktop (marco 3.111):** `TPedidoCompraService` ganhou
  `ListarPedidos` (pedidos da empresa da sessao, mais recentes primeiro, com
  nome do fornecedor via LEFT JOIN em `PESSOA`, status normalizado),
  `CarregarPedido` (cabecalho com LEFT JOIN em `PESSOA` e itens com LEFT JOIN
  em `MATERIAL`/fallback `Material <id>`, filtrado por `EMPRESA_ID`; recusa
  pedido inexistente/de outra empresa), `AtualizarPedido` (somente `ABERTO` e
  `COALESCE(NOTA_ENTRADA_ID,0)=0`, revalida fornecedor ativo/materiais da
  empresa/quantidades/valores/descontos/observacoes, preserva
  `NUMERO`/`STATUS`/emissao quando nao informada, remove e regrava
  `PEDIDO_COMPRA_ITEM` na mesma transacao, auditoria `PEDIDO_COMPRA/U` com
  resumo antes/depois) e `CancelarPedido` (`ABERTO`/`CONFIRMADO` ->
  `CANCELADO`, bloqueia ja cancelado ou nota de entrada vinculada em status
  diferente de 'C', UPDATE guardado pelo status atual, auditoria
  `PEDIDO_COMPRA/STATUS`); exportada `DescricaoStatusCompra`
  (Aberto/Confirmado/Cancelado).
- **Tela:** `uFrmCompras.pas/.lfm` ganhou o botao "Abrir..." (permissao
  `VISUALIZAR`) com seletor modal `TfrmSelecaoPedidoCompra` criado por codigo
  (linhas `Nº | data | fornecedor | status | total`, Abrir/Cancelar, duplo
  clique), modo edicao (titulo "Pedido de Compra - Edicao", campos bloqueados
  fora de `ABERTO`, fornecedor inativo com "(inativo)", combo de status
  desabilitado), campo `edtDesconto` no painel de totais e coluna Desconto no
  grid, botao "Cancelar Pedido" com confirmacao, "Limpar" no lugar do antigo
  Cancelar e permissoes `VISUALIZAR`/`INSERIR`/`EDITAR` (Salvar/Adicionar no
  modo novo usa `INSERIR`; editar/confirmar/remover/cancelar usa `EDITAR`);
  salvar em edicao chama `AtualizarPedido` e recarrega o pedido; Confirmar
  salva e gera a nota via `TNotaEntradaService.CriarDoPedidoCompra`.
- **Testes/validacao:** helpers de pedido/fornecedor/material/nota/log e 6
  testes novos em `uPedidoCompraTest` (`TestF6DescricaoStatusCompra`,
  `TestF6ListarPedidos`, `TestF6CarregarPedido`, `TestF6AtualizarPedido`,
  `TestF6AtualizarRecusas`, `TestF6CancelarPedido`); `build_desktop.bat`
  **0/0**; `run_tests.bat` **456/456**; smoke `telas_todas_ui.ps1` **35/35 OK**
  (Compras com 28 controles); E2E temporario fora do repo OK (abriu Compras,
  "Abrir..." carregou o pedido semeado com numero/datas/fornecedor/status/
  totais, adicionou item qtd 2 -> subtotal 100,00, desconto 5,00 -> total
  95,00, salvou com itens recriados/auditoria `PEDIDO_COMPRA/U`, cancelou com
  confirmacao e conferiu `STATUS='CANCELADO'`/auditoria `STATUS` e "Cancelado"
  na tela; 0 sobras no banco e `TESTE_TELAS_DESKTOP.md` restaurado).
- **Escopo:** apenas desktop (`uPedidoCompraService.pas`, `uFrmCompras.pas/.lfm`,
  `uPedidoCompraTest.pas`) + docs; sem mudanca em API/Android/banco/schema;
  API 9000 nao foi reiniciada neste bloco (PID 15316 segue no ar, health
  ok/banco ok).

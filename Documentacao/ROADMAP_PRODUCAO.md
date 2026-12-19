# Roadmap de produção — comércio/indústria

Consolidação das auditorias de completude feitas em 11/11/2026 (desktop e
API/Android/banco). É um documento de priorização, não um backlog fechado:
cada item deve ser confirmado com o usuário antes de virar código.

Legenda de prioridade: **A** = risco de conformidade/segurança ou bloqueia
operação real; **M** = funcionalidade esperada em produção; **B** =
polimento/dívida.

## 1. Fiscal (maior risco)

| # | Prior. | Item | Onde |
|---|---|---|---|
| F3 | A | **Fechado nos marcos 3.65–3.67:** CC-e, inutilização e manifestação (3.65), DANFE/cupom em PDF (3.66) e NFC-e no PDV com destinatário opcional (3.67). | `uFrmNFe.pas`, `uFrmPDV.pas` |
| F13 | M | **CONCLUÍDO (marco 3.108):** cadastro de produto passou a expor/persistir peso líquido/bruto, fornecedor (`PESSOA` tipo 'F' ativo da empresa), `PRODUTO_FISCAL_ID` (ativo da empresa), `IMAGEM` até 255 caracteres e os campos fiscais completos (`CFOP_COMPRA`, `CST_ICMS/PIS/COFINS`, `ALIQ_ICMS/PIS/COFINS`); vínculos/imagem vazios gravam NULL; `uFrmProdutos` ganhou os campos e o seletor de imagem, valida pesos/alíquotas negativos e corrigiu a carga de permissões no `FormCreate` (Novo/Editar/Excluir); 5 testes novos (suíte 439/439). | `uProdutoService.pas`, `uFrmProdutos.pas/.lfm`, `uCadastrosFase1Test.pas` |
| F14 | M | **CONCLUÍDO (marco 3.106):** `ACRESCIMO` de pedido/item (frete/encargos) lido/gravado no desktop e na API, com totais `qtd*valor - desconto + acréscimo` e `subtotal - desconto + acréscimo` (nunca negativos), validação de negativos, persistência de `PEDIDO_VENDA.ACRESCIMO`/`ITEM_PEDIDO.ACRESCIMO` e auditoria com `ACRESCIMO=`; `uFrmPedidoVenda` ganhou campo de acréscimo do item/pedido e coluna `Acresc.`, `uFrmPedidoDetalhe` exibe o acréscimo e a API aceita `acrescimo` no POST e devolve no POST/GET; 2 testes novos (suíte 428/428). | `uPedidoVendaService.pas`, `uFrmPedidoVenda.pas/.lfm`, `uFrmPedidoDetalhe.pas/.lfm`, `uOrcamentoService.pas`, `uRotasVendas.pas`, `uRotasOrcamentos.pas`, `uPedidoVendaTest.pas`, `uOrcamentoTest.pas` |
| F16 | M | **PLANO (marco 3.86, não implementado): NFS-e de prefeitura.** Preferência por **Código do provedor** (`SIGCORP`, `BETA`, `NACIONAL`, `OUTRO`) em `CONFIGURACAO`, adapter do padrão nacional 2026 como principal e adapters legados por provedor; sem envio em testes locais. Detalhes em `PROMPT_TESTES_FISCAIS_GRATUITOS.md` §5. | `CONFIGURACAO`, `TNFSeHelper` (futuro) |
| F17 | M | **PLANO (marco 3.86, não implementado): nota de entrada aceitar serviços/comunicação/internet e notas municipais.** Detectar `infNFS-e`/`RPS`/`InfDeclaracaoPrestacaoServico`, item sem NCM/CFOP/estoque, migração aditiva com `TIPO_DOCUMENTO`/`PROVEDOR` e dedupe por tipo. Detalhes no `PROMPT_TESTES_FISCAIS_GRATUITOS.md` §6 e no `PROMPT_RETOMADA_COMPLETO.md` §5. | `uNFeXmlParser`, `uNFeImportService`, `NOTA_ENTRADA` |
| F18 | A | **PLANO (marco 3.87, não implementado): importação de XML com resolução de produto.** Verificar se o produto do XML já existe; se não existir, abrir tela para o usuário escolher um compatível ou cadastrar novo (pré-preenchido), sem criação automática. Tabela aditiva `IMPORTACAO_XML_ITEM` guarda CNPJ do fornecedor, descrição original da nota, produto da nota e classificação fiscal que veio, com dedupe por empresa+chave+código. | `uNFeImportService`, tela de mapeamento, `Banco\023_importacao_xml.sql` |

## 2. Acesso e isolamento por empresa

| # | Prior. | Item | Onde |
|---|---|---|---|
| T1 | A | **CONCLUÍDO (marco 3.68):** catálogo canônico de 33 telas, falha fechada na abertura, menu desabilitado e ações protegidas em todas as telas. | `uPermissao.pas`, `uPermissaoUI.pas`, `uFrmPrincipal.pas`, `uFrmCadastroBase.pas` |
| T4 | A | **CONCLUÍDO (marco 3.69):** copiloto, produção, bipagem e caixa filtram/verificam `EMPRESA_ID`; `CriarMapa` recusa pedido de outra empresa. | `uFrmBipagem.pas`, `uProducaoService.pas`, `uCopilotoERP.pas`, `uCaixaService.pas` |

## 3. API REST

| # | Prior. | Item | Onde |
|---|---|---|---|
| D3 | A | **CONCLUÍDO (marco 3.70):** build linka Services/Repositories, sessão por thread via JWT e rotas de clientes migradas para `TPessoaService`. | `Scripts\build_api.bat`, `uMiddlewareSessao.pas`, `uRotasClientes.pas` |
| F4 | A | **CONCLUÍDO (marco 3.72):** `POST /api/clientes` devolve o ID (201), novo `PUT /:id`, `GET /:id` com telefone; app usa o ID do POST em vez de casar nome+CPF. | `uRotasClientes.pas`, `Sincronizacao.java` |
| D9 | A | **CONCLUÍDO (marco 3.72):** migration 021 com `UQ_USUARIO_EMPRESA_LOGIN`, `UQ_PESSOA_EMPRESA_TIPO_CPF` (TIPO faz parte da chave) e `UQ_PEDIDO_VENDA_EMPRESA_NUMERO`, aplicadas ao banco real e ao canônico. | `Banco\021_indices_unicos.sql`, `Banco\schema_canonico.sql` |
| D4 | A | **CONCLUÍDO (marco 3.74):** escritas da API auditadas em `LOG_SISTEMA` com empresa/usuário do JWT e na mesma transação; `TPessoaService` audita antes do commit. | `API\src\Rotas\*`, `uPessoaService.pas` |
| D5 | A | **CONCLUÍDO (marco 3.76):** rota usa `TEstoqueService.RegistrarMovimento`, valida produto por empresa, saldo pela trigger e erros 400. | `uRotasEstoque.pas` |
| F5 | A | **CONCLUÍDO (marco 3.76):** `ProximoNumero` filtra por `EMPRESA_ID`, igual ao desktop. | `uRotasOrcamentos.pas` |
| F1 | A | **CONCLUÍDO (marco 3.79):** `PUT/DELETE /api/produtos/:id`, `PUT/DELETE /api/orcamentos/:id` (só STATUS 'O') e `POST /api/vendas` (STATUS 'P'), todos via Services com validação, isolamento e auditoria atômica. | `uRotasProdutos.pas`, `uRotasOrcamentos.pas`, `uRotasVendas.pas`, `uOrcamentoService.pas`, `uProdutoService.pas` |
| F6 | M | **CONCLUÍDO (marco 3.77):** paginação opcional com `total`/`total_paginas` em vendas e financeiro; sem parâmetros o array de até 100 é mantido. | `uPaginacao.pas`, rotas de vendas/financeiro |
| D10 | M | **CONCLUÍDO (marco 3.83):** `.github\workflows\bateria.yml` (self-hosted) e `Scripts\testes\api_todos.ps1` com os 6 smokes e checagem de `/api/health`. | repositório |
| D13 | A | **CONCLUÍDO (marco 3.86):** instabilidade da API eliminada — pool devolve a conexão viva (não destrói a `TIBConnection` por request), ping real ao retirar a vaga, renovação do socket e `/api/health` com 503 quando o banco falha. 60/60 logins concorrentes, 0 exceções. | `uConexao.pas`, `ERP2026API.lpr` |
| D11 | B | **CONCLUÍDO (marco 3.101):** token valida `exp` localmente nos 3 apps; `usesCleartextTraffic` só em debug (`true`) e bloqueado em release (`false`, exige HTTPS); CORS por origem via `ERP_CORS_ORIGEM` (lista ou fechado em produção sem a env); `ERP_API_PORTA`; documentação de HTTPS/proxy e do teste `api_cors.ps1`. | `AndroidManifest.xml`, `build.gradle`, `Sessao.java`, `uMiddlewareCORS.pas`, `ERP2026API.lpr` |
| F10 | B | `DELETE /api/clientes` físico (a auditoria `PESSOA/D` já foi fechada em 3.74; falta decidir exclusão lógica). | `uRotasClientes.pas` |

## 4. Android

| # | Prior. | Item | Onde |
|---|---|---|---|
| F3 | M | Vendas, estoque e financeiro somente leitura; sem baixa de título nem movimento de estoque. | `VendasActivity`, `EstoqueActivity`, `FinanceiroActivity` |
| F2 | M | Sem espelho de caixa, PDV, produção e notas fiscais na API. | `API\src\Rotas\*` |
| F9 | M | **CONCLUÍDO (marco 3.78):** outbox com status/backoff/dead-letter, tela de diagnóstico e botões "Tentar novamente"/"Limpar falhas"; 4xx vai direto para dead-letter. | `BancoLocal.java`, `Sincronizacao.java`, `SincronizacaoActivity.java` |
| F8 | B | **CONCLUÍDO (marco 3.102):** `ConsultarClientesActivity` deixou de ser órfã (item "Consulta de clientes (online)" no menu do Dashboard); `cardFaturamento`, `cardAReceber` e `cardAPagar` agora abrem o `FinanceiroActivity`; 3 testes Robolectric em `DashboardActivityTest`. | `AndroidManifest.xml`, `DashboardActivity`, `menu_dashboard.xml`, `activity_dashboard.xml` |

## 5. Banco e operação

| # | Prior. | Item | Onde |
|---|---|---|---|
| D7 | A | **CONCLUÍDO (marco 3.77):** `script_completo.sql` reescrito para o fluxo canônico com `INPUT` relativos; banco novo validado isoladamente. | `Banco\script_completo.sql`, `Scripts\testes\banco_fresco.ps1` |
| D8 | M | **CONCLUÍDO (marco 3.77):** `SET NAMES UTF8` no seed + `-ch UTF8` no isql; acentos conferidos (`Peça` = 4/5). | `Banco\007_initial_data.sql`, `Scripts\executar_banco.bat` |
| F15 | M | **CONCLUÍDO (marco 3.109):** backup/restauração pela aplicação: tela Sistema > Backup (`uFrmBackup`) com pasta, backup automático (intervalo/retenção), "Fazer backup agora", lista de `DADOS_*.fbk` e restauração para novo `.fdb`; `TBackupService` executa `gbak -b -g`/`-c` via `TProcess`, recusa banco remoto, restauração sobre o banco em uso e destino existente sem forçar, aplica retenção e audita `BACKUP/BACKUP`/`BACKUP/RESTAURACAO`; agendamento no `TfrmPrincipal`; permissão `SISTEMA/BACKUP` (seeds 007/020 + catálogo de 35 telas); 7 testes novos (suíte 446/446). | `uBackupService.pas`, `uFrmBackup.pas/.lfm`, `uFrmPrincipal.pas`, `uPermissao.pas`, `uBackupTest.pas` |
| — | M | HTTPS/rate limiting, monitoramento e manual de deploy. | operação |

## 6. Gestão (desktop)

| # | Prior. | Item | Onde |
|---|---|---|---|
| F5 | M | **CONCLUÍDO (marco 3.110):** ciclo de vida do pedido de venda no desktop: `TPedidoVendaService.CarregarPedido/AtualizarPedido/AlterarStatus/ExcluirPedido` (carrega cabeçalho/itens/grade por empresa; atualização somente em P/A sem mapa/nota ativos, preservando número/emissão/status e substituindo itens/grade; máquina de estados de `uPedidoStatus` com bloqueio de cancelar por mapa/nota ativos; exclusão somente P/A/C e sem vínculos mapa/nota/caixa/financeiro/pagamento; auditoria `U`/`STATUS`/`D`); `uFrmPedidoVenda` ganhou modo edição e `uFrmListaPedidos` os botões Editar/Alterar Status/Cancelar/Excluir com permissões e diálogo de transições; 4 testes novos em `uPedidoVendaTest` (suíte 450/450; smoke 35/35 e E2E de UI OK, banco limpo). | `uPedidoVendaService.pas`, `uFrmPedidoVenda.pas/.lfm`, `uFrmListaPedidos.pas/.lfm`, `uPedidoVendaTest.pas` |
| F6 | M | **CONCLUÍDO (marco 3.111):** listagem, edição e cancelamento do pedido de compra no desktop: `TPedidoCompraService` ganhou `ListarPedidos` (pedidos da empresa, mais recentes primeiro, com nome do fornecedor), `CarregarPedido` (cabeçalho e itens por empresa, com descrição do material), `AtualizarPedido` (somente ABERTO e sem nota de entrada; revalida fornecedor/itens/desconto/observações; preserva número/status e substitui os itens na mesma transação; auditoria `PEDIDO_COMPRA/U` antes/depois) e `CancelarPedido` (ABERTO/CONFIRMADO para CANCELADO; bloqueia pedido já cancelado ou com nota de entrada não cancelada; auditoria `PEDIDO_COMPRA/STATUS`); exportada `DescricaoStatusCompra`. `uFrmCompras` ganhou o botão "Abrir..." com seletor modal (`TfrmSelecaoPedidoCompra`), modo edição com campos bloqueados fora de ABERTO, desconto do pedido, coluna Desconto no grid, botão "Cancelar Pedido" com confirmação e permissões (`VISUALIZAR`/`INSERIR`/`EDITAR`). 6 testes novos em `uPedidoCompraTest` (suíte 456/456; build 0/0; smoke 35/35 e E2E de UI OK, banco limpo). | `uPedidoCompraService.pas`, `uFrmCompras.pas/.lfm`, `uPedidoCompraTest.pas` |
| F9 | M | **CONCLUIDO (marco 3.112):** baixa parcial (acumula `VALOR_PAGO`, quita quando saldo zera), juros/multa informados na baixa (`VALOR_JUROS`/`VALOR_MULTA`, migration 026), estorno total/parcial (reabre e zera valores) e lancamento com cliente/fornecedor opcional (validado por empresa/tipo/ativo); UI com Estornar e baixa com valor/juros/multa; 7 testes novos (suite 463/463). | `uContasService.pas`, `uFrmContas*`, `026_contas_juros_multa.sql` |
| F4 | M | Sem CRUD de empresa, grupo, unidade, condição/forma de pagamento. | `Desktop\src\Views\` |
| F7 (desktop) | M | Relatórios limitados a talão/mapa/pedidos; sem exportação CSV/Excel. | `Desktop\relatorios\`, `uFrmCentralRelatorios.pas` |
| F8 | B | **CONCLUÍDO (marco 3.103):** botão "Abrir..." lista os orçamentos em aberto da empresa (`TOrcamentoService.ListarAbertos`) e carrega cabeçalho/itens (`CarregarOrcamento`); salvar com orçamento aberto atualiza o mesmo registro (preserva número/data) e "Gerar Pedido" converte; 3 testes novos (suíte 418/418). | `uOrcamentoService.pas`, `uFrmOrcamento.pas`, `uOrcamentoTest.pas` |
| F10 | B | **CONCLUÍDO (marco 3.104):** botão "Contar..." na tela de inventário registra a contagem física (movimento 'I') e, quando há diferença para o saldo atual, gera o ajuste ('A' para acréscimo ou 'S' para redução) na mesma transação com auditoria em `LOG_SISTEMA`; recusa produto inválido/inativo/sem controle/outra empresa, quantidade negativa e documento/observação acima do limite; 4 testes novos (suíte 422/422). | `uInventarioService.pas`, `uFrmInventario.pas`, `uInventarioTest.pas` |
| F11 | B | **CONCLUÍDO (marco 3.105):** a tela Financeiro > Caixa ganhou "Abrir Caixa", "Sangria", "Suprimento" e "Fechar Caixa" (permissões de inserção/edição), com diálogo modal criado por código, reutilizando `TPDVService` (transação + auditoria em `LOG_SISTEMA`); recusa caixa aberto duplicado, movimento inválido, caixa de outra empresa e fechamento duplicado; 4 testes novos (suíte 426/426). | `uFrmCaixa.pas/.lfm`, `uCaixaTest.pas` |
| F12 | B | **CONCLUÍDO (marco 3.107):** Copiloto IA deixou de ser placeholder: `uFrmCopiloto` usa `TAssistenteIAService` local/simulado (base `IA_CONHECIMENTO` + consultas whitelisted por empresa, com LLM externo opcional/fallback), atalhos de perguntas, feedback Util/Não útil em `IA_INTERACAO`, Base de Conhecimento em `uFrmIAConhecimento`, widget flutuante nas telas e `POST /api/assistente/perguntar`; no fechamento exibe o modo na resposta, usa `COPILOTO` como contexto padrão, avisa pergunta vazia e corrige o ensino compacto `frase=INTENCAO`; 6 testes novos em `uAssistenteIATest` (suíte 434/434; smoke da tela 44 e E2E de UI OK, banco limpo). | `uFrmCopiloto.pas`, `uFrmIAConhecimento.pas`, `uAssistenteIAService.pas`, `uAssistenteWidget.pas`, `uAssistenteIALlm.pas`, `uAssistenteIATest.pas`, `uRotasAssistente.pas` |
| T5 | B | Testes dependem de banco real, empresa fixa em 1, sem cobertura de UI. | `Desktop\src\Tests\` |

## Ordem de execução acordada

1. **F3 — CONCLUÍDO** (F1 no marco 3.63, F2 no 3.64, CC-e/inutilização/manifestação no 3.65, DANFE/cupom em PDF no 3.66 e NFC-e no PDV no 3.67).
2. **T1 + T4 + F7 (login da API) — CONCLUÍDO** (T1 no marco 3.68, T4 no 3.69 e F7 no 3.62) — controle de acesso e isolamento por empresa.
3. **D3 + F4 + D9 + D4 + D5 + F5** — API com Services e auditoria concluída (D3 no 3.70; F4+D9 no 3.72; D4 no 3.74; D5+F5 no 3.76).
4. **D7 + D8** — banco novo confiável a partir do repositório (concluído no 3.77).
5. **F6 + F9 + F1 + bipe + preferência de homologação** — paginação no 3.77; F9 no 3.78; F1 no 3.79; app `:bipe` fechado e testado no 3.80; interruptor único de NF-e/NFC-e e PDV em homologação no 3.81. `:bipe` agora entra na bateria padrão.
6. **D10 (concluído 3.83), app `:pdv` (3.82, outro agente), D11 (concluído 3.101), F3/F2/F8 (Android - F8 concluído 3.102), F5/F6/F9 + F4/F13 + F7 (relatórios)/F15** — HTTPS/CORS/token, ciclo de vida de pedidos, cadastros estruturantes, relatórios, deploy e backup pela aplicação.
7. **F8 (desktop) — CONCLUÍDO (3.103)**, **F10 (desktop) — CONCLUÍDO (3.104)**, **F11 (desktop) — CONCLUÍDO (3.105)**, **F14 (desktop/API) — CONCLUÍDO (3.106)**, **F12 (desktop) — CONCLUÍDO (3.107)**, **F13 (desktop) — CONCLUÍDO (3.108)**, **F15 (desktop) — CONCLUÍDO (3.109)**, **F5 (desktop) — CONCLUÍDO (3.110)**, **T5** — completudes e dívida (D11 fechado no 3.101; F8 Android no 3.102; F8 desktop no 3.103; F10 desktop no 3.104; F11 desktop no 3.105; F14 no 3.106; F12 no 3.107; F13 no 3.108; F15 no 3.109; F5 desktop no 3.110).
8. **D13 — CONCLUÍDO (3.86)** — estabilidade da API (pool/health), pedido
   explícito do usuário. **F16/F17** — NFS-e e nota de entrada de serviços:
   apenas plano registrado no `PROMPT_TESTES_FISCAIS_GRATUITOS.md`, aguardando
   decisão de provedor e prazos do padrão nacional antes de virar código.
9. **F18 (marco 3.87)** — tabela `IMPORTACAO_XML_ITEM` + tela de escolha/cadastro
   de produto na importação de XML, depois integrada ao parser ampliado (F17).
   Sequência prevista: 3.88 tabela/mapeamento → 3.89 nota de serviço + XML →
   3.90 nota de entrada ampliada, conforme `PROMPT_RETOMADA_COMPLETO.md` §6.

## Já resolvido (não reabrir)

- **D1/D2** — banco e JWT por variáveis de ambiente (marco 3.60).
- **F1 (fiscal)** — importação real de XML de NF-e em `uNFeXmlService`, com fornecedor/produto, fiscal do documento, recusa de chave repetida e limpeza de nota parcial (marco 3.63).
- **F2 (fiscal)** — NF-e autorizada materializa `NOTA_SAIDA` (chave/protocolo da SEFAZ), baixa estoque, gera contas a receber e salva o XML; saldo conferido antes do envio (marco 3.64).
- **F3 parcial (fiscal)** — CC-e (com sequência derivada do `LOG_SISTEMA`), inutilização de numeração e manifestação do destinatário na tela de NF-e, com validação, auditoria e 7 testes novos (marco 3.65).
- **F3 parcial (fiscal)** - DANFE (modelo 55) e cupom (modelo 65) em PDF a partir do XML autorizado, com botão na tela de NF-e e `--danfe=<chave>` para reimpressão; units FPDF no path do projeto, sem pacote novo (marco 3.66).
- **F3 completo (fiscal)** - NFC-e emitida ao finalizar a venda no PDV, com destinatário opcional no modelo 65 (regra única em `CamposFaltandoDestinatario`), configuração fiscal lida da `CONFIGURACAO` (`NFE_CERTIFICADO`, `NFE_AMBIENTE`, `NFE_MODO`, `NFCE_ID_CSC`, `NFCE_CSC`) e cupom em PDF aberto no leitor padrão (marco 3.67).
- **T1** — permissões nas 33 telas via catálogo canônico, abertura em falha fechada, menu/ações por permissão e seed idempotente; teste de UI `permissoes_menu.ps1` com 0 falhas (marco 3.68).
- **T4** — isolamento por empresa no copiloto (12 consultas com `:EMP`), produção (mapa/pedido/talão/consumo), bipagem (via `TALAO`/`USUARIO`) e caixa (via `JOIN CAIXA`); `CriarMapa` recusa pedido de outra empresa (marco 3.69).
- **D3** — API compila com `Desktop\src\Services` + `Repositories`; `uSessao` por thread e `uMiddlewareSessao` levam `empresa_id` do JWT aos Services, sem singleton compartilhado; clientes passaram a usar `TPessoaService` (marco 3.70).
- **F4 + D9** — `POST /api/clientes` devolve o ID, `PUT /:id` edita e o sync Android usa o ID do POST; migration 021 cria 3 índices únicos e remove duplicatas sem vínculo, com backup gbak (marco 3.72).
- **D4** — auditoria `LOG_SISTEMA` nas escritas da API (empresa/usuário do JWT); `TPessoaService` passou a auditar antes do commit; smoke com 6 logs conferidos (marco 3.74).
- **D5 + F5** — estoque pelo Service (validação por empresa, saldo pela trigger, log atômico, 400) e numeração de orçamento por empresa (marco 3.76).
- **D7 + D8 + F6** — banco novo pelo fluxo canônico (script sem caminhos absolutos, seed com `SET NAMES UTF8` e isql `-ch UTF8`) e paginação opcional sem quebrar o contrato do app (marco 3.77).
- **F8 (desktop)** — orçamento salvo reaberto pelo botão "Abrir..." (seletor modal com número, data, cliente e total), carrega cabeçalho e itens, salvar atualiza o mesmo registro em vez de duplicar, "Gerar Pedido" converte o orçamento carregado; `ListarAbertos`/`CarregarOrcamento` isolam por empresa e só aceitam STATUS 'O' (marco 3.103).
- **F10 (desktop)** — inventário com contagem e ajuste automático (marco 3.104): botão "Contar..." (permissão de inserção) abre diálogo modal com quantidade contada, documento e observação; `TInventarioService.RegistrarContagem` grava o movimento 'I' (que não altera o saldo pela trigger) e, se houver diferença, o ajuste 'A' (contagem maior) ou 'S' (contagem menor) na mesma transação, com auditoria em `LOG_SISTEMA`; recusa produto inválido/inativo/sem controle/outra empresa, quantidade negativa e documento/observação acima do limite; 4 testes novos em `uInventarioTest` (suíte 422/422).
- **F14** — desconto/acréscimo (frete/encargos) no pedido e nos itens (marco 3.106): `TPedidoVendaService` somou `Acrescimo` ao item e ao pedido (`qtd*valor - desconto + acrescimo` e `subtotal - desconto + acrescimo`, nunca negativos), recusa valores negativos, grava `PEDIDO_VENDA.ACRESCIMO`/`ITEM_PEDIDO.ACRESCIMO` e inclui `ACRESCIMO=` na auditoria; `TOrcamentoService`/`AtualizarOrcamento` também validam/gravam o acréscimo do item; telas `uFrmPedidoVenda`/`uFrmPedidoDetalhe` editam/exibem o campo; API aceita `acrescimo` no item e no pedido (`uRotasVendas`) e devolve no POST/GET, com 400 para negativos; 2 testes novos em `uPedidoVendaTest` (suíte 428/428; E2E UI/API temporários OK, banco limpo).
- **F12 (Copiloto IA)** — concluído no marco 3.107 (base local/simulada desde os marcos 3.96-3.101): chat por tela com `TAssistenteIAService` e consultas whitelisted filtradas por `EMPRESA_ID`, atalhos, feedback em `IA_INTERACAO`, Base de Conhecimento (`uFrmIAConhecimento`), widget flutuante, endpoint `POST /api/assistente/perguntar` e LLM externo opcional com fallback `SIMULADO`; no fechamento exibe o modo na resposta, contexto padrão `COPILOTO`, aviso de pergunta vazia, corrige `ensinar: frase=INTENCAO` sem espaço e cobre ensino/feedback/preferência de UI com 6 testes novos (`uAssistenteIATest`, suíte 434/434; smoke da tela 44 e E2E de UI OK, banco limpo).
- **F13 (desktop)** — concluído no marco 3.108: cadastro de produto ganhou peso líquido/bruto, fornecedor ativo da empresa, produto fiscal ativo da empresa, imagem (até 255 caracteres) e campos fiscais completos (`CFOP_COMPRA`, `CST_ICMS/PIS/COFINS`, `ALIQ_ICMS/PIS/COFINS`) em `uProdutoService`/`uFrmProdutos`; valida pesos/alíquotas não negativos e vínculos de outra empresa/inativos, grava NULL para vínculos/imagem vazios, corrige a carga de permissões no `FormCreate` de `uFrmProdutos` e cobre o fluxo com 5 testes novos (`uCadastrosFase1Test`, suíte 439/439; E2E de UI OK, banco limpo).
- **F15 (desktop)** — concluído no marco 3.109: backup/restauração pela aplicação com `TBackupService` (`gbak -b -g` para `DADOS_AAAAMMDD_HHNNSS.fbk` com sufixo em colisão, retenção `BACKUP_MANTER`, `gbak -c` sempre para novo `.fdb`, recusa banco remoto/banco em uso/destino existente sem forçar e auditoria `BACKUP/BACKUP` e `BACKUP/RESTAURACAO`), tela `uFrmBackup` em Sistema > Backup (permissão `SISTEMA/BACKUP`, catálogo de 35 telas e seeds 007/020 + DADOS.FDB) e agendamento por `TTimer` no `TfrmPrincipal` (`BACKUP_AUTOMATICO`/`BACKUP_INTERVALO_HORAS`/`BACKUP_ULTIMO`); 7 testes novos em `uBackupTest` (suíte 446/446; smoke 35/35 e E2E de UI com backup/restauração reais OK, banco limpo).
- **F5 (desktop)** — ciclo de vida do pedido de venda concluído no marco 3.110: `TPedidoVendaService.CarregarPedido/AtualizarPedido/AlterarStatus/ExcluirPedido` (carrega cabeçalho/itens/grade por empresa; atualiza somente P/A sem mapa/nota ativos, preservando número/emissão/status e substituindo itens/grade; máquina de estados de `uPedidoStatus` com bloqueio de cancelar por mapa/nota ativos; exclui somente P/A/C sem vínculos mapa/nota/caixa/financeiro/pagamento; auditoria `U`/`STATUS`/`D`), `uFrmPedidoVenda` em modo edição e `uFrmListaPedidos` com botões Editar/Alterar Status/Cancelar/Excluir, permissões e diálogo de transições; 4 testes novos em `uPedidoVendaTest` (suíte 450/450; build 0/0, smoke 35/35 e E2E de UI OK, banco limpo).
- **F9 (Android)** — fila offline com backoff 1/2/4/8/16 min, dead-letter após 5 falhas ou 4xx, tela de diagnóstico e ação manual de retry/limpeza (marco 3.78).
- **F1 (API)** — CRUD completo de produtos/orçamentos e criação de venda pela API, com regra nos Services, STATUS 'O' protegido na edição/exclusão de orçamento, STATUS 'P' na venda e auditoria atômica corrigida em `TProdutoService` (marco 3.79).
- **Preferência de homologação (pedido do usuário)** — checkbox em *Sistema > Configurações* grava `NFE_AMBIENTE=2` + `NFE_MODO=REAL` na `CONFIGURACAO` da empresa; desativar volta a `NFE_MODO=SIMULADO`. `TACBrHelper` e o PDV leem as mesmas chaves, sem estado redundante (marco 3.81).
- **App `:bipe` de talão — CONCLUÍDO** (marco 3.80, outro agente): feedback visual/vibração/código lido e resultado acima do teclado; ciclo validado no Samsung A55. Incluído na bateria via `Scripts\build_bipe.bat`; código de `Android\android\bipe\**` não é alterado por esta sessão.
- **D10 — CI local e smokes unificados** (marco 3.83): `.github\workflows\bateria.yml` roda desktop/testes/`:bipe`/`:app`/telas/permissões e, em job separado, `Scripts\testes\api_todos.ps1` (6 smokes com `/api/health`). API não é recompilada nem reiniciada pela pipeline.
- **D6** — conexões da API devolvidas ao pool ao fim de cada requisição (marco 3.61).
- **D12 (health)** — `GET /api/health` público; teste de conexão do Android exige 2xx (marco 3.61). Reforçado no marco 3.86: passou a checar o banco de verdade (`"banco":"ok"`) e a devolver 503 quando ele falha, em vez de mentir dizendo `ok`.
- **D13 (estabilidade da API)** — pool devolve a conexão viva (o `Conexao.Free` por request causava `connection shutdown` com 20 threads), ping real na retirada, renovação do socket e retry; 60/60 logins concorrentes sem exceções (marco 3.86).
- **T2/T3/F7 (login da API)** — login sem credenciais padrão, desambiguado por empresa no desktop e na API (marco 3.62).
- Backup/restauração por `gbak` (marco 3.59).
- Cenário fiscal de teste e validação local/em lote da NF-e (marcos 3.55–3.58).
- Menu desktop sem itens inertes; DML só em Services; SQL parametrizado nos filtros.
- CRUD dos descendentes de `uFrmCadastroBase` (categorias, cidades, estados, produtos, usuários etc.).

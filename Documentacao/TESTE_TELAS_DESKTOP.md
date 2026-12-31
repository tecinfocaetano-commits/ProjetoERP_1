# Teste de UI em todas as telas do desktop

Gerado por `Scripts\testes\telas_todas_ui.ps1` em 31/12/2026 20:42 (HEAD `daf59f7`).

**Resultado: 40 OK, 0 aviso(s), 0 falha(s)** - 40 telas do menu.

Criterio: o item de menu foi acionado por `WM_COMMAND`; a tela precisa abrir uma
janela visivel com pelo menos um controle. Avisos de negocio (ex.: caixa fechado)
sao lidos e fechados, e a tela por tras continua sendo validada.

| # | ID | Tela (menu) | Janela | Controles | Status | Evidencia |
|---:|---:|---|---|---:|---|---|
| 1 | 2 | Suprimentos > Materiais | Materiais | 25 | **OK** | - |
| 2 | 3 | Suprimentos > Compras | Compras - Pedido de Compra | 28 | **OK** | - |
| 3 | 4 | Suprimentos > Consumo de Materiais | Produção - Consumo de Materiais | 14 | **OK** | - |
| 4 | 6 | Produção > Produto Produção | Produtos | 40 | **OK** | - |
| 5 | 7 | Produção > Novo Pedido | Pedido de Venda | 29 | **OK** | - |
| 6 | 8 | Produção > Novo Orçamento | Orçamento | 27 | **OK** | - |
| 7 | 9 | Produção > Lista de Pedidos | Pedidos de Venda | 17 | **OK** | - |
| 8 | 11 | Produção > Mapa de Produção | Produção - Mapa de Produção | 21 | **OK** | - |
| 9 | 12 | Produção > Bipagem de Talões | Produção - Bipagem de Talões | 11 | **OK** | - |
| 10 | 14 | Produção > Ficha Técnica | Produção - Ficha Técnica | 18 | **OK** | - |
| 11 | 16 | Financeiro > Contas a Receber | Contas a Receber | 14 | **OK** | - |
| 12 | 17 | Financeiro > Contas a Pagar | Contas a Pagar | 14 | **OK** | - |
| 13 | 18 | Financeiro > Caixa | Caixa | 13 | **OK** | - |
| 14 | 19 | Financeiro > Produto Fiscal | Produto Fiscal | 34 | **OK** | - |
| 15 | 20 | Financeiro > Movimentação Financeira | Movimentação Financeira | 22 | **OK** | - |
| 16 | 22 | Fiscal > Nota de Saída | Nota de Saída (Faturamento de Venda) | 16 | **OK** | - |
| 17 | 23 | Fiscal > Nota de Entrada | Nota de Entrada (Compra de Mercadoria) | 18 | **OK** | - |
| 18 | 24 | Fiscal > NF-e / NFC-e | NF-e / NFC-e - Notas Fiscais Eletrônicas | 22 | **OK** | - |
| 19 | 25 | Fiscal > Nota de Serviço | Nota de Serviço (NFS-e resumida) | 24 | **OK** | - |
| 20 | 27 | Cadastros > Pessoas | Pessoas | 39 | **OK** | - |
| 21 | 28 | Cadastros > Categorias | Categorias | 18 | **OK** | - |
| 22 | 29 | Cadastros > Grades | Grades | 22 | **OK** | - |
| 23 | 30 | Cadastros > Países | Países | 19 | **OK** | - |
| 24 | 31 | Cadastros > Estados | Estados | 20 | **OK** | - |
| 25 | 32 | Cadastros > Cidades | Cidades | 20 | **OK** | - |
| 26 | 33 | Cadastros > Empresas | Empresas | 33 | **OK** | - |
| 27 | 34 | Cadastros > Grupos | Grupos | 18 | **OK** | - |
| 28 | 35 | Cadastros > Unidades | Unidades | 20 | **OK** | - |
| 29 | 36 | Cadastros > Condições de Pagamento | Condições de Pagamento | 19 | **OK** | - |
| 30 | 37 | Cadastros > Formas de Pagamento | Formas de Pagamento | 19 | **OK** | - |
| 31 | 39 | Cadastros > Usuários | Usuários | 24 | **OK** | - |
| 32 | 41 | Estoque > Movimentação | Movimentação de Estoque | 11 | **OK** | - |
| 33 | 42 | Estoque > Inventário | Inventário de Estoque | 10 | **OK** | - |
| 34 | 43 | Estoque > Kardex | Kardex do Produto | 12 | **OK** | - |
| 35 | 45 | PDV > Abrir PDV | Abertura de Caixa | 4 | **OK** | - |
| 36 | 47 | Relatórios > Central de Relatórios... | Central de Relatórios | 18 | **OK** | - |
| 37 | 49 | IA Copiloto > Abrir Copiloto ERP | Copiloto ERP - Assistente Inteligente | 19 | **OK** | - |
| 38 | 51 | Sistema > Configurações | Configurações | 20 | **OK** | - |
| 39 | 52 | Sistema > Permissões | Permissões | 16 | **OK** | - |
| 40 | 53 | Sistema > Backup | Backup e Restauração | 18 | **OK** | - |

Telas fora do menu cobertas em outros testes: **Login** (fluxo do `Start-ERPApp`),
dialogos `uFrmCoresProduto` e `uFrmGradeQuantidades` (abertos por botao nas telas
de Produto Producao e Grades) e `uFrmCadastroBase` (classe base, nao instanciavel).

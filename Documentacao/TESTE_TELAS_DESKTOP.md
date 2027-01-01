# Teste de UI em todas as telas do desktop

Gerado por `Scripts\testes\telas_todas_ui.ps1` em 31/12/2026 21:04 (HEAD `12791b5`).

**Resultado: 1 OK, 0 aviso(s), 0 falha(s)** - 1 telas do menu.

Criterio: o item de menu foi acionado por `WM_COMMAND`; a tela precisa abrir uma
janela visivel com pelo menos um controle. Avisos de negocio (ex.: caixa fechado)
sao lidos e fechados, e a tela por tras continua sendo validada.

| # | ID | Tela (menu) | Janela | Controles | Status | Evidencia |
|---:|---:|---|---|---:|---|---|
| 1 | 47 | Relatórios > Central de Relatórios... | Central de Relatórios | 18 | **OK** | - |

Telas fora do menu cobertas em outros testes: **Login** (fluxo do `Start-ERPApp`),
dialogos `uFrmCoresProduto` e `uFrmGradeQuantidades` (abertos por botao nas telas
de Produto Producao e Grades) e `uFrmCadastroBase` (classe base, nao instanciavel).

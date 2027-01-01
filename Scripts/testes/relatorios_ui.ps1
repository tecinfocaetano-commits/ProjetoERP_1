# ============================================================
# ERP 2026 - E2E da Central de Relatórios (F7)
#
# Reusa o smoke de telas_todas_ui.ps1 passando apenas o ID da
# Central de Relatórios. Mais simples e usa infra já testada.
#
# Uso:
#   powershell -NoProfile -ExecutionPolicy Bypass -File Scripts\testes\relatorios_ui.ps1
# Esperado: RELATORIOS-UI CONCLUIDO (0 falhas)
# ============================================================
param()
$ErrorActionPreference = 'Stop'

$raiz = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$script = Join-Path $raiz 'Scripts\testes\telas_todas_ui.ps1'

# ID da Central de Relatórios conforme MAPA_IDS_MENU.md
$idRelatorios = 47

& $script -ApenasId $idRelatorios -SemEvidencia

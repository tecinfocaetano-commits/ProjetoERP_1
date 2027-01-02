# ============================================================
# ERP 2026 - Monitoramento da API (health check)
# Consulta /api/health e valida status, banco e uso do pool.
#
# Uso:
#   powershell -NoProfile -ExecutionPolicy Bypass -File Scripts\monitorar_api.ps1
#   ... -Url http://127.0.0.1:9000/api/health -TimeoutSec 10 -LimitePoolPercentual 80
#
# Codigos de saida:
#   0 = API saudavel (status ok, banco ok e pool abaixo do alerta)
#   1 = API indisponivel, resposta invalida ou status/banco diferente de ok
#   2 = API ok, mas uso do pool >= LimitePoolPercentual (alerta)
# ============================================================
param(
    [string]$Url = 'http://127.0.0.1:9000/api/health',
    [int]$TimeoutSec = 10,
    [int]$LimitePoolPercentual = 80
)

$ErrorActionPreference = 'Stop'

try {
    $h = Invoke-RestMethod -Uri $Url -TimeoutSec $TimeoutSec
} catch {
    Write-Host ("API FALHOU: {0} ({1})" -f $Url, $_.Exception.Message)
    exit 1
}

if ($h.status -ne 'ok') {
    Write-Host ("API FALHOU: status='{0}' banco='{1}' pool='{2}'" -f $h.status, $h.banco, $h.pool)
    exit 1
}
if ($h.banco -ne 'ok') {
    Write-Host ("API FALHOU: banco='{0}' pool='{1}'" -f $h.banco, $h.pool)
    exit 1
}

$total = 0
$emUso = 0
if ([string]$h.pool -match 'pool=(\d+)\s+conexoes?,\s*(\d+)\s+em\s+uso') {
    $total = [int]$Matches[1]
    $emUso = [int]$Matches[2]
}

if ($total -gt 0) {
    $percentual = [math]::Round(($emUso * 100.0) / $total, 1)
    if ($percentual -ge $LimitePoolPercentual) {
        Write-Host ("API ALERTA: pool {0}/{1} em uso ({2}% >= {3}%)" -f $emUso, $total, $percentual, $LimitePoolPercentual)
        exit 2
    }
    Write-Host ("API OK: status=ok banco=ok pool={0}/{1} ({2}%)" -f $emUso, $total, $percentual)
} else {
    Write-Host ("API OK: status=ok banco=ok pool='{0}'" -f $h.pool)
}
exit 0

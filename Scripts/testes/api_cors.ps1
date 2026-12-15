# ============================================================
# ERP 2026 - teste do CORS configuravel (D11)
# Sobe uma instancia TEMPORARIA da API em porta alternativa
# (ERP_API_PORTA, padrao 9001) sem tocar na API da porta 9000.
# Valida:
#   1) ERP_CORS_ORIGEM com lista: ecoa somente origem permitida,
#      com Access-Control-Allow-Credentials e Vary: Origin;
#      origem fora da lista / sem Origin nao recebe ACAO;
#      preflight OPTIONS permitido responde 204 com ACAO.
#   2) Producao sem ERP_CORS_ORIGEM: CORS fechado (sem ACAO).
# ============================================================
$ErrorActionPreference = 'Stop'

$raiz = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$exe = Join-Path $raiz 'API\bin\ERP2026API.exe'
if (-not (Test-Path $exe)) { throw "API nao compilada: $exe" }

$porta = 9001

function Testar-Requisicao([string]$Metodo, [string]$Caminho, [string]$Origin, [hashtable]$ExtraHeaders) {
    $headers = @{}
    if ($Origin) { $headers['Origin'] = $Origin }
    if ($ExtraHeaders) { foreach ($k in $ExtraHeaders.Keys) { $headers[$k] = $ExtraHeaders[$k] } }
    $params = @{
        Method = $Metodo
        Uri = "http://127.0.0.1:$porta$Caminho"
        Headers = $headers
        UseBasicParsing = $true
        TimeoutSec = 10
    }
    $r = Invoke-WebRequest @params
    return $r
}

function Iniciar-Api([hashtable]$Variaveis) {
    $salvos = @{}
    foreach ($k in $Variaveis.Keys) {
        $salvos[$k] = [Environment]::GetEnvironmentVariable($k, 'Process')
        [Environment]::SetEnvironmentVariable($k, [string]$Variaveis[$k], 'Process')
    }
    $out = Join-Path $env:TEMP "erp2026_api_cors_$porta.out.log"
    $err = Join-Path $env:TEMP "erp2026_api_cors_$porta.err.log"
    $p = Start-Process -FilePath $exe -WorkingDirectory $raiz -WindowStyle Hidden -PassThru -RedirectStandardOutput $out -RedirectStandardError $err
    foreach ($k in $Variaveis.Keys) {
        [Environment]::SetEnvironmentVariable($k, $salvos[$k], 'Process')
    }
    $ok = $false
    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Milliseconds 500
        try {
            $h = Invoke-RestMethod "http://127.0.0.1:$porta/api/health" -TimeoutSec 2
            if ($h.status -eq 'ok') { $ok = $true; break }
        } catch { }
    }
    if (-not $ok) {
        if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
        $texto = ''
        if (Test-Path $err) { $texto = Get-Content $err -Raw -ErrorAction SilentlyContinue }
        throw "API temporaria nao subiu na porta $porta. stderr: $texto"
    }
    return $p
}

function Parar-Api($processo) {
    if ($processo -and -not $processo.HasExited) {
        Stop-Process -Id $processo.Id -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 500
    }
}

$permitida1 = 'https://erp.exemplo.com'
$permitida2 = 'https://adm.exemplo.com'
$proibida = 'https://evil.example.net'
$proc = $null
try {
    $proc = Iniciar-Api @{
        ERP_API_PORTA = $porta
        ERP_API_POOL = '2'
        ERP_CORS_ORIGEM = "$permitida1, $permitida2/"
    }

    $r = Testar-Requisicao 'GET' '/api/health' $permitida1 $null
    if ([string]$r.Headers['Access-Control-Allow-Origin'] -ne $permitida1) {
        throw "origem permitida 1 nao ecoada: '$($r.Headers['Access-Control-Allow-Origin'])'"
    }
    if ([string]$r.Headers['Access-Control-Allow-Credentials'] -ne 'true') {
        throw 'Allow-Credentials deveria ser true para origem especifica'
    }
    if ([string]$r.Headers['Vary'] -notmatch 'Origin') { throw 'Vary sem Origin' }

    $r = Testar-Requisicao 'GET' '/api/health' $permitida2 $null
    if ([string]$r.Headers['Access-Control-Allow-Origin'] -ne $permitida2) {
        throw "origem permitida 2 (com barra no config) nao ecoada: '$($r.Headers['Access-Control-Allow-Origin'])'"
    }

    $r = Testar-Requisicao 'GET' '/api/health' $proibida $null
    if ($r.Headers['Access-Control-Allow-Origin']) {
        throw "origem proibida recebeu ACAO: $($r.Headers['Access-Control-Allow-Origin'])"
    }

    $r = Testar-Requisicao 'GET' '/api/health' '' $null
    if ($r.Headers['Access-Control-Allow-Origin']) {
        throw "requisicao sem Origin recebeu ACAO: $($r.Headers['Access-Control-Allow-Origin'])"
    }

    $r = Testar-Requisicao 'OPTIONS' '/api/health' $permitida1 @{ 'Access-Control-Request-Method' = 'POST' }
    if ([int]$r.StatusCode -ne 204) { throw "preflight deveria dar 204, veio $($r.StatusCode)" }
    if ([string]$r.Headers['Access-Control-Allow-Origin'] -ne $permitida1) {
        throw "preflight permitido sem ACAO correto: '$($r.Headers['Access-Control-Allow-Origin'])'"
    }
    if ([string]$r.Headers['Access-Control-Allow-Methods'] -notmatch 'POST') {
        throw 'preflight sem Allow-Methods com POST'
    }

    Parar-Api $proc
    $proc = $null

    # Producao sem ERP_CORS_ORIGEM: precisa subir com segredo JWT forte e CORS fechado.
    $proc = Iniciar-Api @{
        ERP_API_PORTA = $porta
        ERP_API_POOL = '2'
        ERP_AMBIENTE = 'producao'
        ERP_JWT_SECRET = 'segredo-de-teste-com-mais-de-32-caracteres-123456'
        ERP_CORS_ORIGEM = ''
    }
    $r = Testar-Requisicao 'GET' '/api/health' $permitida1 $null
    if ($r.Headers['Access-Control-Allow-Origin']) {
        throw "em producao sem ERP_CORS_ORIGEM o CORS deveria ficar fechado: $($r.Headers['Access-Control-Allow-Origin'])"
    }
    if ([string]$r.Headers['Vary'] -notmatch 'Origin') { throw 'Vary sem Origin (producao)' }
} finally {
    Parar-Api $proc
}

Write-Host 'API-CORS CONCLUIDO: lista de origens permitidas, bloqueio de origem externa, preflight 204 e producao fechada sem ERP_CORS_ORIGEM OK.'

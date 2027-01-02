# ============================================================
# ERP 2026 - teste do rate limiting da API (operacao)
# Sobe instancias TEMPORARIAS da API na porta 9002 (ERP_API_PORTA)
# sem tocar na API da porta 9000.
# Valida:
#   1) Janela fixa por IP: 5 permitidas, 6a devolve 429 com
#      Retry-After/JSON, cabecalhos X-RateLimit-*, /api/health isento
#      e X-Forwarded-For ignorado sem ERP_PROXY_CONFIAVEL.
#   2) Limite extra de login (POST /api/login) e confianca no proxy:
#      ERP_PROXY_CONFIAVEL=1 usa o ultimo IP de X-Forwarded-For.
# ============================================================
$ErrorActionPreference = 'Stop'

$raiz = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$exe = Join-Path $raiz 'API\bin\ERP2026API.exe'
if (-not (Test-Path $exe)) { throw "API nao compilada: $exe" }

$porta = 9002

function Iniciar-Api([hashtable]$Variaveis) {
    $salvos = @{}
    foreach ($k in $Variaveis.Keys) {
        $salvos[$k] = [Environment]::GetEnvironmentVariable($k, 'Process')
        [Environment]::SetEnvironmentVariable($k, [string]$Variaveis[$k], 'Process')
    }
    $out = Join-Path $env:TEMP "erp2026_api_rate_$porta.out.log"
    $err = Join-Path $env:TEMP "erp2026_api_rate_$porta.err.log"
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

function Requisicao([string]$Metodo, [string]$Caminho, [string]$Body, [hashtable]$ExtraHeaders) {
    $req = [System.Net.HttpWebRequest]::Create("http://127.0.0.1:$porta$Caminho")
    $req.Method = $Metodo
    $req.Timeout = 10000
    $req.ReadWriteTimeout = 10000
    $req.AllowAutoRedirect = $false
    $req.KeepAlive = $false
    if ($ExtraHeaders) {
        foreach ($k in $ExtraHeaders.Keys) { $req.Headers[$k] = [string]$ExtraHeaders[$k] }
    }
    if (-not [string]::IsNullOrEmpty($Body)) {
        $bytes = [Text.Encoding]::UTF8.GetBytes($Body)
        $req.ContentType = 'application/json'
        $req.ContentLength = $bytes.Length
        $stream = $req.GetRequestStream()
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Close()
    } elseif ($Metodo -eq 'POST') {
        $req.ContentLength = 0
    }
    try {
        $resp = $req.GetResponse()
    } catch [System.Net.WebException] {
        $resp = $_.Exception.Response
        if ($null -eq $resp) { throw }
    }
    try {
        $reader = New-Object System.IO.StreamReader($resp.GetResponseStream(), [Text.Encoding]::UTF8)
        $texto = $reader.ReadToEnd()
        $reader.Close()
        $headers = @{}
        foreach ($chave in $resp.Headers.AllKeys) {
            $headers[$chave.ToLowerInvariant()] = $resp.Headers[$chave]
        }
        return [pscustomobject]@{ Status = [int]$resp.StatusCode; Headers = $headers; Body = $texto }
    } finally {
        $resp.Close()
    }
}

function Verificar([bool]$Condicao, [string]$Mensagem) {
    if (-not $Condicao) { throw $Mensagem }
}

$proc = $null
try {
    # ---------- Fase 1: limite geral, health isento, XFF nao confiavel ----------
    $proc = Iniciar-Api @{
        ERP_API_PORTA = $porta
        ERP_API_POOL = '2'
        ERP_RATE_LIMIT_MAX = '5'
        ERP_RATE_LIMIT_JANELA_SEG = '60'
        ERP_RATE_LIMIT_LOGIN_MAX = '0'
    }

    for ($i = 0; $i -lt 8; $i++) {
        $r = Requisicao 'GET' '/api/health' $null $null
        Verificar ($r.Status -eq 200) "health deveria ficar isento do limite (req $i): $($r.Status) $($r.Body)"
    }

    $esperados = @(4, 3, 2, 1, 0)
    for ($i = 0; $i -lt 5; $i++) {
        $r = Requisicao 'GET' '/api/clientes' '' $null
        Verificar ($r.Status -eq 401) "req $($i+1) sem token deveria dar 401, veio $($r.Status): $($r.Body)"
        Verificar ([string]$r.Headers['x-ratelimit-limit'] -eq '5') "X-RateLimit-Limit esperado 5, veio '$($r.Headers['x-ratelimit-limit'])'"
        Verificar ([string]$r.Headers['x-ratelimit-remaining'] -eq [string]$esperados[$i]) "X-RateLimit-Remaining esperado $($esperados[$i]), veio '$($r.Headers['x-ratelimit-remaining'])'"
        $reset = 0
        Verificar ([int]::TryParse([string]$r.Headers['x-ratelimit-reset'], [ref]$reset)) 'X-RateLimit-Reset ausente/invalido'
        Verificar ($reset -ge 1 -and $reset -le 60) "X-RateLimit-Reset fora de 1..60: $reset"
    }

    $r = Requisicao 'GET' '/api/clientes' '' $null
    Verificar ($r.Status -eq 429) "6a requisicao deveria dar 429, veio $($r.Status): $($r.Body)"
    Verificar ([string]$r.Headers['x-ratelimit-remaining'] -eq '0') '429 deveria ter X-RateLimit-Remaining=0'
    $retry = 0
    Verificar ([int]::TryParse([string]$r.Headers['retry-after'], [ref]$retry)) 'Retry-After ausente/invalido'
    Verificar ($retry -ge 1 -and $retry -le 60) "Retry-After fora de 1..60: $retry"
    Verificar ($r.Body -match 'Muitas') "JSON do 429 inesperado: $($r.Body)"

    # Sem ERP_PROXY_CONFIAVEL o X-Forwarded-For nao pode furar o limite.
    $r = Requisicao 'GET' '/api/clientes' '' @{ 'X-Forwarded-For' = '203.0.113.99' }
    Verificar ($r.Status -eq 429) "X-Forwarded-For sem proxy confiavel deveria continuar 429, veio $($r.Status)"

    $r = Requisicao 'GET' '/api/health' $null $null
    Verificar ($r.Status -eq 200) "health deveria continuar 200 apos esgotar o limite: $($r.Status)"

    Parar-Api $proc
    $proc = $null

    # ---------- Fase 2: limite de login e proxy confiavel ----------
    $proc = Iniciar-Api @{
        ERP_API_PORTA = $porta
        ERP_API_POOL = '2'
        ERP_RATE_LIMIT_MAX = '3'
        ERP_RATE_LIMIT_JANELA_SEG = '60'
        ERP_RATE_LIMIT_LOGIN_MAX = '2'
        ERP_PROXY_CONFIAVEL = '1'
    }

    $ipA = '203.0.113.10'
    $ipB = '203.0.113.20'
    $loginRuim = '{"login":"naoexiste_rate","senha":"errado","empresa_id":1}'

    for ($i = 0; $i -lt 2; $i++) {
        $r = Requisicao 'POST' '/api/login' $loginRuim @{ 'X-Forwarded-For' = $ipA }
        Verificar ($r.Status -eq 401) "login ruim $($i+1) deveria dar 401, veio $($r.Status): $($r.Body)"
    }

    $r = Requisicao 'POST' '/api/login' $loginRuim @{ 'X-Forwarded-For' = $ipA }
    Verificar ($r.Status -eq 429) "3o login do IP A deveria dar 429 pelo limite de login, veio $($r.Status): $($r.Body)"
    Verificar ([string]$r.Headers['x-ratelimit-limit'] -eq '2') "limite de login esperado 2 no header, veio '$($r.Headers['x-ratelimit-limit'])'"

    $r = Requisicao 'GET' '/api/clientes' '' @{ 'X-Forwarded-For' = $ipA }
    Verificar ($r.Status -eq 429) "IP A ja tinha 3 requisicoes gerais; deveria dar 429, veio $($r.Status)"

    $r = Requisicao 'GET' '/api/clientes' '' @{ 'X-Forwarded-For' = $ipB }
    Verificar ($r.Status -eq 401) "IP B (X-Forwarded-For confiavel) deveria ser permitido (401), veio $($r.Status): $($r.Body)"
} finally {
    Parar-Api $proc
}

Write-Host 'API-RATE-LIMIT CONCLUIDO: limite por IP, 429 com Retry-After, health isento, limite de login e proxy confiavel OK.'

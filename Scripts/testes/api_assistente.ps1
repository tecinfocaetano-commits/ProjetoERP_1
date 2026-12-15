# ============================================================
# ERP 2026 - smoke do Assistente IA (API ja ativa na 9000)
# Valida login, POST /api/assistente/perguntar e erro 400 sem pergunta.
# Nao inicia nem reinicia a API.
# ============================================================
param(
  [string]$BaseUrl = 'http://127.0.0.1:9000'
)
$ErrorActionPreference = 'Stop'

function Chamada([string]$Metodo, [string]$Caminho, [string]$Body, [string]$Bearer) {
    $headers = @{ 'Content-Type' = 'application/json' }
    if ($Bearer) { $headers['Authorization'] = "Bearer $Bearer" }
    $args = @{ Method = $Metodo; Uri = ($BaseUrl + $Caminho); Headers = $headers; UseBasicParsing = $true; TimeoutSec = 30 }
    if ($Body) { $args['Body'] = $Body }
    try {
        $r = Invoke-WebRequest @args
        return [pscustomobject]@{ Status = [int]$r.StatusCode; Body = [string]$r.Content; Headers = $r.Headers }
    } catch {
        $resp = $_.Exception.Response
        $status = 0
        $conteudo = ''
        if ($resp) {
            $status = [int]$resp.StatusCode
            $stream = $resp.GetResponseStream()
            if ($stream) {
                $reader = New-Object System.IO.StreamReader($stream)
                $conteudo = $reader.ReadToEnd()
            }
        }
        return [pscustomobject]@{ Status = $status; Body = $conteudo; Headers = @{} }
    }
}

$login = Chamada 'POST' '/api/login' '{ "login":"admin", "senha":"admin123", "empresa_id":1 }' ''
if ($login.Status -ne 200) { throw "login falhou: $($login.Status) $($login.Body)" }
$token = ($login.Body | ConvertFrom-Json).token
if ([string]::IsNullOrEmpty($token)) { throw 'login nao devolveu token' }

$ok = Chamada 'POST' '/api/assistente/perguntar' '{ "tela":"SMOKE", "pergunta":"quanto vendi hoje" }' $token
if ($ok.Status -ne 200) { throw "perguntar falhou: $($ok.Status) $($ok.Body)" }
$json = $ok.Body | ConvertFrom-Json
if ($json.intencao -ne 'VENDAS_HOJE') { throw "intencao inesperada: $($json.intencao)" }
if ([string]::IsNullOrWhiteSpace($json.resposta)) { throw 'resposta vazia' }
if ($null -eq $json.confianca) { throw 'confianca ausente' }
if ($json.modo -ne 'SIMULADO') { throw "modo padrao deveria ser SIMULADO: $($json.modo)" }

$vazio = Chamada 'POST' '/api/assistente/perguntar' '{ "tela":"SMOKE", "pergunta":"   " }' $token
if ($vazio.Status -ne 400) { throw "pergunta vazia deveria dar 400, veio $($vazio.Status)" }

$cors = $ok.Headers['Access-Control-Allow-Origin']
if ([string]::IsNullOrWhiteSpace([string]$cors)) { throw 'CORS Access-Control-Allow-Origin ausente' }
$vary = [string]$ok.Headers['Vary']
if ($vary -notmatch 'Origin') { throw "Vary deveria conter Origin: $vary" }
Write-Host "API-ASSISTENTE CONCLUIDO: intencao=$($json.intencao), modo=$($json.modo), confianca=$($json.confianca), CORS=$cors, Vary=$vary, 400 para pergunta vazia."

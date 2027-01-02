# ============================================================
# ERP 2026 - smoke da API de clientes (F4/D9 + F10)
# Sobe contra uma API ja rodando, cria/edita/le/apaga um cliente
# com dados timestamp e limpa tudo no finally.
# F10: DELETE e exclusao logica (ATIVO='I'): confere GET/lista com
# status I, idempotencia, PUT status=A reativando, 404 em
# inexistente, bloqueio de CPF duplicado mesmo inativo e 2 logs
# PESSOA/D em LOG_SISTEMA; limpeza fisica via isql no finally.
# ============================================================
$ErrorActionPreference = 'Stop'
$BaseUrl = 'http://127.0.0.1:9000'
$Db = 'C:\Users\Charles\Documents\ProjetoERP_1\Banco\DADOS.FDB'
$Isql = 'C:\Program Files\Firebird\Firebird_5_0\isql.exe'
$Stamp = Get-Date -Format 'yyyyMMddHHmmss'
$Nome = "Cliente API CRUD $Stamp"
$Cpf = '9' + $Stamp          # 15 digitos, unico por execucao
$Token = ''
$IdCriado = 0
$Topo = 0

function Chamada([string]$Metodo, [string]$Caminho, [string]$Body, [string]$Bearer) {
    $headers = @{ 'Content-Type' = 'application/json' }
    if ($Bearer) { $headers['Authorization'] = "Bearer $Bearer" }
    $args = @{
        Method = $Metodo
        Uri = $BaseUrl + $Caminho
        Headers = $headers
        UseBasicParsing = $true
    }
    if ($Body) { $args['Body'] = $Body }
    try {
        $r = Invoke-WebRequest @args
        return [pscustomobject]@{ Status = [int]$r.StatusCode; Body = [string]$r.Content }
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
        return [pscustomobject]@{ Status = $status; Body = $conteudo }
    }
}

function Verificar([bool]$Condicao, [string]$Mensagem) {
    if (-not $Condicao) { throw $Mensagem }
}

function Sql([string[]]$Comandos) {
    $script = ($Comandos -join "`n") + "`n"
    $anterior = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        return ($script | & $Isql -q -user SYSDBA -password masterkey $Db 2>&1 | Out-String)
    } finally { $ErrorActionPreference = $anterior }
}

function UltimoNumero([string]$Texto) {
    $nums = [regex]::Matches($Texto, '(?m)^\s*(\d+)\s*$') | ForEach-Object { [int64]$_.Groups[1].Value }
    if ($nums.Count -eq 0) { throw "SQL nao devolveu numero: $Texto" }
    return $nums[-1]
}

try {
    $Topo = UltimoNumero (Sql @('SELECT COALESCE(MAX(ID), 0) FROM LOG_SISTEMA;'))

    $login = Chamada 'POST' '/api/login' "{`"login`":`"admin`",`"senha`":`"admin123`",`"empresa_id`":1}" ''
    Verificar ($login.Status -eq 200) "login falhou: $($login.Status) $($login.Body)"
    $Token = (($login.Body | ConvertFrom-Json).token)
    Verificar (-not [string]::IsNullOrEmpty($Token)) 'login nao devolveu token'

    $body = @{
        nome = $Nome
        cpf_cnpj = $Cpf
        email = "crud$Stamp@exemplo.com"
        telefone = '11999990000'
        cidade = 'Sao Paulo'
        uf = 'SP'
    } | ConvertTo-Json -Compress

    $post = Chamada 'POST' '/api/clientes' $body $Token
    Verificar ($post.Status -eq 201) "POST falhou: $($post.Status) $($post.Body)"
    $json = $post.Body | ConvertFrom-Json
    $IdCriado = [int64]$json.id
    Verificar ($IdCriado -gt 0) "POST nao devolveu id: $($post.Body)"

    $get = Chamada 'GET' "/api/clientes/$IdCriado" '' $Token
    Verificar ($get.Status -eq 200) "GET falhou: $($get.Status) $($get.Body)"
    Verificar (((($get.Body | ConvertFrom-Json).nome) -eq $Nome)) 'GET devolveu nome diferente'
    Verificar (((($get.Body | ConvertFrom-Json).status) -eq 'A')) "GET nao devolveu status A: $($get.Body)"

    $putBody = @{ nome = "$Nome EDITADO"; telefone = '11888880000' } | ConvertTo-Json -Compress
    $put = Chamada 'PUT' "/api/clientes/$IdCriado" $putBody $Token
    Verificar ($put.Status -eq 200) "PUT falhou: $($put.Status) $($put.Body)"

    $get2 = Chamada 'GET' "/api/clientes/$IdCriado" '' $Token
    Verificar ($get2.Status -eq 200) "GET apos PUT falhou: $($get2.Status)"
    $editado = $get2.Body | ConvertFrom-Json
    Verificar ($editado.nome -eq "$Nome EDITADO") 'PUT nao persistiu o nome'
    Verificar ($editado.telefone -eq '11888880000') "PUT nao persistiu o telefone: $($get2.Body)"
    Verificar ($editado.status -eq 'A') 'PUT sem status nao pode inativar o cliente'

    $dup = Chamada 'POST' '/api/clientes' $body $Token
    Verificar ($dup.Status -eq 400) "CPF duplicado deveria dar 400, veio $($dup.Status)"

    # F10: DELETE inexistente -> 404; DELETE valido -> exclusao logica
    $delInexistente = Chamada 'DELETE' '/api/clientes/99999999' '' $Token
    Verificar ($delInexistente.Status -eq 404) "DELETE inexistente deveria dar 404, veio $($delInexistente.Status)"

    $del = Chamada 'DELETE' "/api/clientes/$IdCriado" '' $Token
    Verificar ($del.Status -eq 200) "DELETE falhou: $($del.Status) $($del.Body)"
    $delJson = $del.Body | ConvertFrom-Json
    Verificar ([int64]$delJson.id -eq $IdCriado) "DELETE devolveu id diferente: $($del.Body)"
    Verificar ($delJson.status -eq 'I') "DELETE deveria devolver status I: $($del.Body)"
    Verificar ($delJson.message -match 'inativ') "Mensagem inesperada do DELETE: $($del.Body)"

    $getInativo = Chamada 'GET' "/api/clientes/$IdCriado" '' $Token
    Verificar ($getInativo.Status -eq 200) "GET apos DELETE deveria manter o registro: $($getInativo.Status) $($getInativo.Body)"
    $inativo = $getInativo.Body | ConvertFrom-Json
    Verificar ($inativo.status -eq 'I') "GET apos DELETE deveria ter status I: $($getInativo.Body)"
    Verificar ($inativo.nome -eq "$Nome EDITADO") 'Exclusao logica alterou o nome do cliente'

    $lista = Chamada 'GET' '/api/clientes' '' $Token
    Verificar ($lista.Status -eq 200) "GET lista falhou: $($lista.Status)"
    $listaJson = $lista.Body | ConvertFrom-Json
    $achados = @($listaJson | Where-Object { [int64]$_.id -eq $IdCriado })
    Verificar ($achados.Count -eq 1) "Cliente inativo deveria aparecer 1x na lista (achou $($achados.Count))"
    Verificar ($achados[0].status -eq 'I') "Cliente na lista deveria estar com status I: $($achados[0].status)"

    $dupInativo = Chamada 'POST' '/api/clientes' $body $Token
    Verificar ($dupInativo.Status -eq 400) "CPF de cliente inativo deveria continuar bloqueado (400), veio $($dupInativo.Status)"

    $del2 = Chamada 'DELETE' "/api/clientes/$IdCriado" '' $Token
    Verificar ($del2.Status -eq 200) "DELETE repetido deveria ser idempotente (200), veio $($del2.Status)"
    Verificar ((($del2.Body | ConvertFrom-Json).status) -eq 'I') "DELETE repetido deveria manter status I: $($del2.Body)"

    # PUT status=A reativa o cliente
    $putReativa = Chamada 'PUT' "/api/clientes/$IdCriado" '{"status":"A"}' $Token
    Verificar ($putReativa.Status -eq 200) "PUT reativacao falhou: $($putReativa.Status) $($putReativa.Body)"
    $getReativado = Chamada 'GET' "/api/clientes/$IdCriado" '' $Token
    Verificar ($getReativado.Status -eq 200) "GET apos reativacao falhou: $($getReativado.Status)"
    Verificar ((($getReativado.Body | ConvertFrom-Json).status) -eq 'A') "PUT status=A deveria reativar: $($getReativado.Body)"

    $del3 = Chamada 'DELETE' "/api/clientes/$IdCriado" '' $Token
    Verificar ($del3.Status -eq 200) "DELETE apos reativacao falhou: $($del3.Status) $($del3.Body)"

    $logsD = UltimoNumero (Sql @(
        "SELECT COUNT(*) FROM LOG_SISTEMA WHERE ID > $Topo AND TABELA = 'PESSOA' AND REGISTRO_ID = $IdCriado AND OPERACAO = 'D';"
    ))
    Verificar ($logsD -eq 2) "Esperados 2 logs PESSOA/D (inativacao inicial e pos-reativacao), veio $logsD"
    $logsDados = UltimoNumero (Sql @(
        "SELECT COUNT(*) FROM LOG_SISTEMA WHERE ID > $Topo AND TABELA = 'PESSOA' AND REGISTRO_ID = $IdCriado AND OPERACAO = 'D' AND DADOS_NOVOS CONTAINING 'ATIVO=I';"
    ))
    Verificar ($logsDados -eq 2) "Logs PESSOA/D deveriam registrar ATIVO=I, veio $logsDados"

    Write-Host 'API-CRUD CONCLUIDO: POST/GET/PUT OK, duplicata bloqueada, DELETE logico (ATIVO=I, idempotente, reativacao e 2 logs D) OK.'
    exit 0
} catch {
    Write-Host "API-CRUD FALHOU: $($_.Exception.Message)"
    exit 1
} finally {
    if ($IdCriado -gt 0 -and $Topo -gt 0) {
        $limpeza = @()
        $limpeza += "DELETE FROM LOG_SISTEMA WHERE ID > $Topo AND TABELA = 'PESSOA' AND REGISTRO_ID = $IdCriado;"
        $limpeza += "DELETE FROM PESSOA WHERE ID = $IdCriado;"
        $limpeza += 'COMMIT;'
        $null = Sql $limpeza
    }
}

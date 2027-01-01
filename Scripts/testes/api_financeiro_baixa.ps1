# ============================================================
# ERP 2026 - smoke F3: baixa de titulos pela API
# Sobe contra uma API ja rodando (padrao porta 9000) e verifica:
#   1) GET financeiro devolve saldo/valor_pago/juros/multa/status;
#   2) baixa parcial e total em CONTA_RECEBER (valor padrao = saldo);
#   3) baixa parcial e total em CONTA_PAGAR;
#   4) validacoes 400 (saldo excedido, negativos, id inexistente, quitada);
#   5) isolamento por empresa (conta da empresa 2 recusada com token da 1);
#   6) auditoria LOG_SISTEMA CONTA_RECEBER/CONTA_PAGAR BAIXA (6 registros).
# Dados com timestamp e limpeza explicita no finally.
# ============================================================
param(
  [string]$BaseUrl = 'http://127.0.0.1:9000'
)
$ErrorActionPreference = 'Stop'
$Db = 'C:\Users\Charles\Documents\ProjetoERP_1\Banco\DADOS.FDB'
$Isql = 'C:\Program Files\Firebird\Firebird_5_0\isql.exe'
$Stamp = Get-Date -Format 'yyyyMMddHHmmss'
$Token = ''
$Topo = 0
$ReceberIds = @()
$PagarIds = @()

function Chamada([string]$Metodo, [string]$Caminho, [string]$Body, [string]$Bearer) {
    $headers = @{ 'Content-Type' = 'application/json' }
    if ($Bearer) { $headers['Authorization'] = "Bearer $Bearer" }
    $args = @{ Method=$Metodo; Uri=($BaseUrl + $Caminho); Headers=$headers; UseBasicParsing=$true; TimeoutSec=30 }
    if ($Body) { $args['Body'] = $Body }
    try {
        $r = Invoke-WebRequest @args
        return [pscustomobject]@{ Status=[int]$r.StatusCode; Body=[string]$r.Content }
    } catch {
        $resp = $_.Exception.Response
        $status = 0; $conteudo = ''
        if ($resp) {
            $status = [int]$resp.StatusCode
            $stream = $resp.GetResponseStream()
            if ($stream) {
                if ($stream.CanSeek) { $stream.Position = 0 }
                $reader = New-Object System.IO.StreamReader($stream)
                $conteudo = $reader.ReadToEnd()
            }
        }
        return [pscustomobject]@{ Status=$status; Body=$conteudo }
    }
}

function Verificar([bool]$Condicao, [string]$Mensagem) {
    if (-not $Condicao) { throw $Mensagem }
}

function Perto([double]$A, [double]$B) {
    return ([math]::Abs($A - $B) -lt 0.001)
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
    $nums = @([regex]::Matches($Texto, '(?m)^\s*(\d+)\s*$') | ForEach-Object { [int64]$_.Groups[1].Value })
    if ($nums.Count -eq 0) { throw "SQL nao devolveu numero: $Texto" }
    return $nums[$nums.Count - 1]
}

function CriarConta([string]$Tipo, [int]$Empresa, [double]$Valor, [string]$Descricao) {
    if ($Tipo -eq 'R') {
        $tabela = 'CONTA_RECEBER'
        $generator = 'GEN_CONTA_RECEBER_ID'
        $tipoFin = 'R'
        $colPessoa = 'CLIENTE_ID'
        $tipoPessoa = 'C'
    } else {
        $tabela = 'CONTA_PAGAR'
        $generator = 'GEN_CONTA_PAGAR_ID'
        $tipoFin = 'P'
        $colPessoa = 'FORNECEDOR_ID'
        $tipoPessoa = 'F'
    }
    $fin = [int64](UltimoNumero (Sql @("SELECT FIRST 1 ID FROM FINANCEIRO WHERE EMPRESA_ID = $Empresa AND TIPO = '$tipoFin' ORDER BY ID;")))
    $pessoa = [int64](UltimoNumero (Sql @("SELECT FIRST 1 ID FROM PESSOA WHERE EMPRESA_ID = $Empresa AND TIPO = '$tipoPessoa' ORDER BY ID;")))
    $id = [int64](UltimoNumero (Sql @("SELECT GEN_ID($generator, 1) FROM RDB`$DATABASE;")))
    $valorTexto = $Valor.ToString([Globalization.CultureInfo]::InvariantCulture)
    $insert = "INSERT INTO $tabela (ID, EMPRESA_ID, FINANCEIRO_ID, $colPessoa, DESCRICAO, VALOR, DATA_VENCIMENTO, STATUS, PARCELA, VALOR_PAGO, VALOR_JUROS, VALOR_MULTA) " +
              "VALUES ($id, $Empresa, $fin, $pessoa, '$Descricao', $valorTexto, CURRENT_DATE, 'A', 1, 0, 0, 0);"
    $saida = Sql @($insert, 'COMMIT;')
    Verificar ($saida -notmatch 'Statement failed|SQLSTATE|Dynamic SQL Error') "insert $tabela falhou: $saida"
    if ($Tipo -eq 'R') {
        $script:ReceberIds += $id
    } else {
        $script:PagarIds += $id
    }
    return $id
}

function ContaDoJson([string]$Rota, [int64]$Id) {
    $r = Chamada 'GET' $Rota '' $Token
    Verificar ($r.Status -eq 200) "GET $Rota falhou: $($r.Status) $($r.Body)"
    $lista = $r.Body | ConvertFrom-Json
    $achados = @($lista | Where-Object { [int64]$_.id -eq $Id })
    Verificar ($achados.Count -eq 1) "conta $Id nao apareceu uma vez em GET $Rota ($($achados.Count))"
    return $achados[0]
}

function ContarConta([string]$Tabela, [int64]$Id, [string]$Condicao) {
    return [int](UltimoNumero (Sql @("SELECT COUNT(*) FROM $Tabela WHERE ID = $Id AND $Condicao;")))
}

function EsperarErro([string]$Metodo, [string]$Caminho, [string]$Body, [int]$Codigo, [string]$Trecho) {
    $r = Chamada $Metodo $Caminho $Body $Token
    Verificar ($r.Status -eq $Codigo) "esperado $Codigo em $Caminho, veio $($r.Status): $($r.Body)"
    Verificar ($r.Body -match $Trecho) "mensagem inesperada em $Caminho`: $($r.Body)"
    Write-Host "Validacao $Caminho -> $($r.Status): $($r.Body)"
}

try {
    $login = Chamada 'POST' '/api/login' '{"login":"admin","senha":"admin123","empresa_id":1}' ''
    Verificar ($login.Status -eq 200) "login falhou: $($login.Status) $($login.Body)"
    $Token = (($login.Body | ConvertFrom-Json).token)
    Verificar (-not [string]::IsNullOrEmpty($Token)) 'login nao devolveu token'

    $R1 = CriarConta 'R' 1 100 "F3-$Stamp-R1"
    $R2 = CriarConta 'R' 1 80  "F3-$Stamp-R2"
    $P1 = CriarConta 'P' 1 200 "F3-$Stamp-P1"
    $P2 = CriarConta 'P' 1 150 "F3-$Stamp-P2"
    $XR = CriarConta 'R' 1 50  "F3-$Stamp-XR"
    $XP = CriarConta 'P' 1 60  "F3-$Stamp-XP"
    $mover = Sql @("UPDATE CONTA_RECEBER SET EMPRESA_ID = 2 WHERE ID = $XR;",
                   "UPDATE CONTA_PAGAR SET EMPRESA_ID = 2 WHERE ID = $XP;", 'COMMIT;')
    Verificar ($mover -notmatch 'Statement failed|SQLSTATE|Dynamic SQL Error') "mover contas para empresa 2 falhou: $mover"

    $Topo = [int64](UltimoNumero (Sql @('SELECT MAX(ID) FROM LOG_SISTEMA;')))

    # 1) GET com campos novos para o app calcular a baixa
    $receber = ContaDoJson '/api/financeiro/receber' $R1
    Verificar ($receber.status -eq 'A') "status inicial receber: $($receber.status)"
    Verificar (Perto ([double]$receber.valor) 100) "valor inicial receber: $($receber.valor)"
    Verificar (Perto ([double]$receber.saldo) 100) "saldo inicial receber: $($receber.saldo)"
    Verificar (Perto ([double]$receber.valor_pago) 0) "valor_pago inicial receber: $($receber.valor_pago)"
    Verificar (Perto ([double]$receber.juros) 0) "juros inicial receber: $($receber.juros)"
    Verificar (Perto ([double]$receber.multa) 0) "multa inicial receber: $($receber.multa)"

    $pagar = ContaDoJson '/api/financeiro/pagar' $P1
    Verificar ($pagar.status -eq 'A') "status inicial pagar: $($pagar.status)"
    Verificar (Perto ([double]$pagar.saldo) 200) "saldo inicial pagar: $($pagar.saldo)"
    Verificar (Perto ([double]$pagar.valor_pago) 0) "valor_pago inicial pagar: $($pagar.valor_pago)"
    Write-Host 'GET financeiro/receber e financeiro/pagar: campos status/saldo/valor_pago/juros/multa OK'

    # 2) Validacoes 400 sem efeito colateral
    EsperarErro 'POST' "/api/financeiro/pagar/$P2/baixa" '{"valor_pago":999}' 400 'saldo em aberto'
    EsperarErro 'POST' "/api/financeiro/pagar/$P2/baixa" '{"valor_pago":10,"juros":-1}' 400 'juros'
    EsperarErro 'POST' "/api/financeiro/pagar/$P2/baixa" '{"valor_pago":10,"multa":-1}' 400 'multa'
    $idInexistente = [int64](UltimoNumero (Sql @('SELECT COALESCE(MAX(ID),0) FROM CONTA_RECEBER;'))) + 999999
    EsperarErro 'POST' "/api/financeiro/receber/$idInexistente/baixa" '{}' 400 'encontrada'

    # 3) Isolamento por empresa: token da empresa 1 nao baixa conta da empresa 2
    EsperarErro 'POST' "/api/financeiro/receber/$XR/baixa" '{"valor_pago":10}' 400 'encontrada'
    EsperarErro 'POST' "/api/financeiro/pagar/$XP/baixa" '{"valor_pago":10}' 400 'encontrada'
    Verificar ((ContarConta 'CONTA_RECEBER' $XR "EMPRESA_ID = 2 AND STATUS = 'A' AND COALESCE(VALOR_PAGO,0) = 0") -eq 1) 'conta a receber da empresa 2 foi alterada'
    Verificar ((ContarConta 'CONTA_PAGAR' $XP "EMPRESA_ID = 2 AND STATUS = 'A' AND COALESCE(VALOR_PAGO,0) = 0") -eq 1) 'conta a pagar da empresa 2 foi alterada'
    Write-Host 'Isolamento por empresa: contas da empresa 2 recusadas e intactas'

    # 4) Receber: baixa parcial com juros/multa e depois quitacao pelo saldo
    $r = Chamada 'POST' "/api/financeiro/receber/$R1/baixa" '{"valor_pago":40,"juros":5,"multa":2}' $Token
    Verificar ($r.Status -eq 200) "baixa parcial receber falhou: $($r.Status) $($r.Body)"
    $obj = $r.Body | ConvertFrom-Json
    Verificar ($obj.status -eq 'A') "status parcial receber: $($obj.status)"
    Verificar (Perto ([double]$obj.valor_pago) 40) "valor_pago parcial receber: $($obj.valor_pago)"
    Verificar (Perto ([double]$obj.juros) 5) "juros parcial receber: $($obj.juros)"
    Verificar (Perto ([double]$obj.multa) 2) "multa parcial receber: $($obj.multa)"
    Verificar (Perto ([double]$obj.saldo) 67) "saldo parcial receber: $($obj.saldo)"
    Verificar ((ContarConta 'CONTA_RECEBER' $R1 "STATUS = 'A' AND VALOR_PAGO = 40 AND VALOR_JUROS = 5 AND VALOR_MULTA = 2 AND VALOR_RECEBIDO = 40 AND DATA_RECEBIMENTO IS NOT NULL") -eq 1) 'conta a receber parcial nao persistiu'
    Write-Host 'Receber parcial: 200, saldo 67, juros 5, multa 2, auditoria pendente'

    $receber = ContaDoJson '/api/financeiro/receber' $R1
    Verificar (Perto ([double]$receber.saldo) 67) "saldo parcial no GET: $($receber.saldo)"
    Verificar (Perto ([double]$receber.valor_pago) 40) "valor_pago parcial no GET: $($receber.valor_pago)"

    $r = Chamada 'POST' "/api/financeiro/receber/$R1/baixa" '{"juros":5,"multa":2}' $Token
    Verificar ($r.Status -eq 200) "quitacao receber falhou: $($r.Status) $($r.Body)"
    $obj = $r.Body | ConvertFrom-Json
    Verificar ($obj.status -eq 'P') "status quitacao receber: $($obj.status)"
    Verificar (Perto ([double]$obj.valor_pago) 107) "valor_pago quitacao receber: $($obj.valor_pago)"
    Verificar (Perto ([double]$obj.saldo) 0) "saldo quitacao receber: $($obj.saldo)"
    Verificar ((ContarConta 'CONTA_RECEBER' $R1 "STATUS = 'P' AND VALOR_PAGO = 107 AND VALOR_JUROS = 5 AND VALOR_MULTA = 2 AND VALOR_RECEBIDO = 107 AND DATA_RECEBIMENTO IS NOT NULL") -eq 1) 'quitacao receber nao persistiu'
    EsperarErro 'POST' "/api/financeiro/receber/$R1/baixa" '{"valor_pago":1}' 400 'Apenas contas'
    Write-Host 'Receber quitacao pelo saldo em aberto: status P, valor_pago 107, saldo 0'

    # 5) Receber: quitacao direta com corpo vazio (usa saldo total)
    $r = Chamada 'POST' "/api/financeiro/receber/$R2/baixa" '{}' $Token
    Verificar ($r.Status -eq 200) "quitacao direta receber falhou: $($r.Status) $($r.Body)"
    $obj = $r.Body | ConvertFrom-Json
    Verificar ($obj.status -eq 'P') "status direto receber: $($obj.status)"
    Verificar (Perto ([double]$obj.valor_pago) 80) "valor_pago direto receber: $($obj.valor_pago)"
    Verificar (Perto ([double]$obj.saldo) 0) "saldo direto receber: $($obj.saldo)"
    Verificar ((ContarConta 'CONTA_RECEBER' $R2 "STATUS = 'P' AND VALOR_PAGO = 80 AND VALOR_JUROS = 0 AND VALOR_MULTA = 0") -eq 1) 'quitacao direta receber nao persistiu'
    Write-Host 'Receber quitacao direta: status P, valor_pago 80'

    # 6) Pagar: baixa parcial com juros/multa e depois quitacao pelo saldo
    $r = Chamada 'POST' "/api/financeiro/pagar/$P1/baixa" '{"valor_pago":50,"juros":10,"multa":5}' $Token
    Verificar ($r.Status -eq 200) "baixa parcial pagar falhou: $($r.Status) $($r.Body)"
    $obj = $r.Body | ConvertFrom-Json
    Verificar ($obj.status -eq 'A') "status parcial pagar: $($obj.status)"
    Verificar (Perto ([double]$obj.valor_pago) 50) "valor_pago parcial pagar: $($obj.valor_pago)"
    Verificar (Perto ([double]$obj.juros) 10) "juros parcial pagar: $($obj.juros)"
    Verificar (Perto ([double]$obj.multa) 5) "multa parcial pagar: $($obj.multa)"
    Verificar (Perto ([double]$obj.saldo) 165) "saldo parcial pagar: $($obj.saldo)"
    Verificar ((ContarConta 'CONTA_PAGAR' $P1 "STATUS = 'A' AND VALOR_PAGO = 50 AND VALOR_JUROS = 10 AND VALOR_MULTA = 5") -eq 1) 'conta a pagar parcial nao persistiu'
    Write-Host 'Pagar parcial: 200, saldo 165, juros 10, multa 5'

    $pagar = ContaDoJson '/api/financeiro/pagar' $P1
    Verificar (Perto ([double]$pagar.saldo) 165) "saldo parcial no GET pagar: $($pagar.saldo)"
    Verificar (Perto ([double]$pagar.valor_pago) 50) "valor_pago parcial no GET pagar: $($pagar.valor_pago)"

    $r = Chamada 'POST' "/api/financeiro/pagar/$P1/baixa" '{"juros":10,"multa":5}' $Token
    Verificar ($r.Status -eq 200) "quitacao pagar falhou: $($r.Status) $($r.Body)"
    $obj = $r.Body | ConvertFrom-Json
    Verificar ($obj.status -eq 'P') "status quitacao pagar: $($obj.status)"
    Verificar (Perto ([double]$obj.valor_pago) 215) "valor_pago quitacao pagar: $($obj.valor_pago)"
    Verificar (Perto ([double]$obj.saldo) 0) "saldo quitacao pagar: $($obj.saldo)"
    Verificar ((ContarConta 'CONTA_PAGAR' $P1 "STATUS = 'P' AND VALOR_PAGO = 215 AND VALOR_JUROS = 10 AND VALOR_MULTA = 5 AND DATA_PAGAMENTO IS NOT NULL") -eq 1) 'quitacao pagar nao persistiu'
    EsperarErro 'POST' "/api/financeiro/pagar/$P1/baixa" '{"valor_pago":1}' 400 'Apenas contas'
    Write-Host 'Pagar quitacao pelo saldo em aberto: status P, valor_pago 215, saldo 0'

    # 7) Pagar: quitacao direta informando o valor
    $r = Chamada 'POST' "/api/financeiro/pagar/$P2/baixa" '{"valor_pago":150}' $Token
    Verificar ($r.Status -eq 200) "quitacao direta pagar falhou: $($r.Status) $($r.Body)"
    $obj = $r.Body | ConvertFrom-Json
    Verificar ($obj.status -eq 'P') "status direto pagar: $($obj.status)"
    Verificar (Perto ([double]$obj.valor_pago) 150) "valor_pago direto pagar: $($obj.valor_pago)"
    Verificar (Perto ([double]$obj.saldo) 0) "saldo direto pagar: $($obj.saldo)"
    Verificar ((ContarConta 'CONTA_PAGAR' $P2 "STATUS = 'P' AND VALOR_PAGO = 150 AND VALOR_JUROS = 0 AND VALOR_MULTA = 0") -eq 1) 'quitacao direta pagar nao persistiu'
    Write-Host 'Pagar quitacao direta: status P, valor_pago 150'

    # 8) Auditoria: 6 BAIXA (R1=2, R2=1, P1=2, P2=1) e nenhuma nas recusadas
    $filtro = "(TABELA = 'CONTA_RECEBER' AND REGISTRO_ID IN ($($ReceberIds -join ','))) OR " +
              "(TABELA = 'CONTA_PAGAR' AND REGISTRO_ID IN ($($PagarIds -join ',')))"
    $out = Sql @("SELECT CAST(ID AS VARCHAR(20)) || '|' || TABELA || '|' || OPERACAO || '|' || CAST(REGISTRO_ID AS VARCHAR(20)) FROM LOG_SISTEMA WHERE ID > $Topo AND ($filtro) ORDER BY ID;")
    $linhas = @($out -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^\d+\|' })
    $contagem = @{}
    foreach ($linha in $linhas) {
        $p = $linha -split '\|'
        $chave = "$($p[1].Trim()):$($p[3].Trim())"
        Verificar ($p[2].Trim() -eq 'BAIXA') "operacao inesperada no log: $linha"
        if ($contagem.ContainsKey($chave)) { $contagem[$chave] = $contagem[$chave] + 1 } else { $contagem[$chave] = 1 }
        Write-Host "LOG: $linha"
    }
    Verificar ($linhas.Count -eq 6) "auditoria inesperada: $($linhas.Count) registros (esperado 6)"
    Verificar ($contagem["CONTA_RECEBER:$R1"] -eq 2) "logs de $R1 deveriam ser 2"
    Verificar ($contagem["CONTA_RECEBER:$R2"] -eq 1) "logs de $R2 deveriam ser 1"
    Verificar ($contagem["CONTA_PAGAR:$P1"] -eq 2) "logs de $P1 deveriam ser 2"
    Verificar ($contagem["CONTA_PAGAR:$P2"] -eq 1) "logs de $P2 deveriam ser 1"
    Verificar (-not $contagem.ContainsKey("CONTA_RECEBER:$XR")) "conta da empresa 2 nao deveria ter log"
    Verificar (-not $contagem.ContainsKey("CONTA_PAGAR:$XP")) "conta da empresa 2 nao deveria ter log"
    Write-Host 'Auditoria: 6 registros BAIXA (receber 2+1, pagar 2+1), 0 nas recusadas'

    Write-Host 'API-FINANCEIRO-BAIXA CONCLUIDO: GET com saldo, baixas parciais/totais receber e pagar, 400 e isolamento, 6 logs BAIXA.'
    exit 0
} catch {
    Write-Host "API-FINANCEIRO-BAIXA FALHOU: $($_.Exception.Message)"
    Write-Host "STACK: $($_.ScriptStackTrace)"
    exit 1
} finally {
    $limpeza = @()
    $todosIds = @($ReceberIds + $PagarIds)
    if ($ReceberIds.Count -gt 0 -or $PagarIds.Count -gt 0) {
        $partes = @()
        if ($ReceberIds.Count -gt 0) { $partes += "(TABELA = 'CONTA_RECEBER' AND REGISTRO_ID IN ($($ReceberIds -join ',')))" }
        if ($PagarIds.Count -gt 0) { $partes += "(TABELA = 'CONTA_PAGAR' AND REGISTRO_ID IN ($($PagarIds -join ',')))" }
        $filtroLimpeza = $partes -join ' OR '
        $outLogs = Sql @("SELECT CAST(ID AS VARCHAR(20)) FROM LOG_SISTEMA WHERE $filtroLimpeza;")
        foreach ($ln in ($outLogs -split "`r?`n")) {
            $t = $ln.Trim()
            if ($t -match '^\d+$') { $limpeza += "DELETE FROM LOG_SISTEMA WHERE ID = $t;" }
        }
    }
    foreach ($id in $ReceberIds) { $limpeza += "DELETE FROM CONTA_RECEBER WHERE ID = $id;" }
    foreach ($id in $PagarIds) { $limpeza += "DELETE FROM CONTA_PAGAR WHERE ID = $id;" }
    if ($limpeza.Count -gt 0) {
        $limpeza += 'COMMIT;'
        $null = Sql $limpeza
    }
}

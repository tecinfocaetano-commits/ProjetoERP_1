# ============================================================
# ERP 2026 - smoke F2: espelhos de leitura na API
# Cobre caixa, vendas PDV, producao e notas fiscais:
#   1) caixa: lista/detalhe/resumo/movimentos, saldo E+V-S,
#      filtros status/de/ate/tipo, paginacao e isolamento;
#   2) PDV: somente vendas com MOVIMENTO_CAIXA TIPO='V' em caixa
#      da empresa (ou legado), lista, detalhe + itens, filtros;
#   3) producao: mapas, progresso (total/produzido/em_producao/
#      pendente), itens, taloes e filtros de status/data;
#   4) notas: saida, entrada e servico (+ itens/detalhe), filtros,
#      campos de servico da entrada (tipo_documento/provedor/tipo/
#      codigo_servico/municipio_id/municipio_ibge/aliquota_iss/valor_iss),
#      paginacao e indicador tem_xml (sem expor XML);
#   5) isolamento por empresa (registros da empresa 2 ocultos e 404);
#   6) 401 sem token, 404 em inexistentes e 400 em filtros invalidos.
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

# IDs reservados para os dados do teste (limpeza no finally)
$CaixaA = 0; $CaixaF = 0; $CaixaX = 0
$MovE = 0; $MovV = 0; $MovS = 0; $MovV2 = 0; $MovX = 0
$PvA = 0; $PvB = 0; $PvC = 0; $PvZ = 0; $PvX = 0
$ItemPvA1 = 0; $ItemPvA2 = 0; $ItemPvB1 = 0; $ItemPvB2 = 0
$MapaA = 0; $MapaB = 0; $MapaX = 0
$ItemMapaA1 = 0; $ItemMapaA2 = 0; $ItemMapaA3 = 0
$Talao1 = 0; $Talao2 = 0; $Talao3 = 0; $Talao4 = 0
$NsA = 0; $NsB = 0; $NsX = 0; $NsItem1 = 0; $NsItem2 = 0
$NeA = 0; $NeB = 0; $NeX = 0; $NeItem1 = 0; $NeItem2 = 0
$NssA = 0; $NssB = 0; $NssX = 0

function Chamada([string]$Metodo, [string]$Caminho, [string]$Body, [string]$Bearer) {
    $headers = @{ 'Content-Type' = 'application/json' }
    if ($Bearer) { $headers['Authorization'] = "Bearer $Bearer" }
    $params = @{ Method=$Metodo; Uri=($BaseUrl + $Caminho); Headers=$headers; UseBasicParsing=$true; TimeoutSec=30 }
    if ($Body) { $params['Body'] = $Body }
    try {
        $r = Invoke-WebRequest @params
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
        return ($script | & $Isql -q -u SYSDBA -password masterkey $Db 2>&1 | Out-String)
    } finally { $ErrorActionPreference = $anterior }
}

function UltimoNumero([string]$Texto) {
    $nums = @([regex]::Matches($Texto, '(?m)^\s*(\d+)\s*$') | ForEach-Object { [int64]$_.Groups[1].Value })
    if ($nums.Count -eq 0) { throw "SQL nao devolveu numero: $Texto" }
    return $nums[$nums.Count - 1]
}

function NovoId([string]$Generator) {
    return [int64](UltimoNumero (Sql @("SELECT GEN_ID($Generator, 1) FROM RDB`$DATABASE;")))
}

function PrimeiroId([string]$Tabela, [string]$Where = '') {
    $q = "SELECT FIRST 1 ID FROM $Tabela "
    if ($Where) { $q += "WHERE $Where " }
    $q += "ORDER BY ID;"
    return [int64](UltimoNumero (Sql @($q)))
}

function ExecutarSql([string[]]$Comandos, [string]$Contexto) {
    $saida = Sql $Comandos
    Verificar ($saida -notmatch 'Statement failed|SQLSTATE|Dynamic SQL Error') "$Contexto falhou: $saida"
}

function GetJson([string]$Caminho) {
    $r = Chamada 'GET' $Caminho '' $Token
    Verificar ($r.Status -eq 200) "GET $Caminho falhou: $($r.Status) $($r.Body)"
    return ,($r.Body | ConvertFrom-Json)
}

function EsperarErro([string]$Metodo, [string]$Caminho, [string]$Body, [int]$Codigo, [string]$Trecho, [string]$Bearer = $Token) {
    $r = Chamada $Metodo $Caminho $Body $Bearer
    Verificar ($r.Status -eq $Codigo) "esperado $Codigo em $Caminho, veio $($r.Status): $($r.Body)"
    Verificar ($r.Body -match $Trecho) "mensagem inesperada em $Caminho`: $($r.Body)"
    Write-Host "Validacao $Caminho -> $($r.Status): $($r.Body)"
}

try {
    $login = Chamada 'POST' '/api/login' '{"login":"admin","senha":"admin123","empresa_id":1}' ''
    Verificar ($login.Status -eq 200) "login falhou: $($login.Status) $($login.Body)"
    $Token = (($login.Body | ConvertFrom-Json).token)
    Verificar (-not [string]::IsNullOrEmpty($Token)) 'login nao devolveu token'

    # 1) IDs e numeros reservados (via generators, como os outros smokes)
    $ProdutoId = PrimeiroId 'PRODUTO'
    $ClienteId = PrimeiroId 'PESSOA' "EMPRESA_ID = 1 AND TIPO = 'C'"
    $SemCliente = 99999999
    $CaixaA = NovoId 'GEN_CAIXA_ID'; $CaixaF = NovoId 'GEN_CAIXA_ID'
    $CaixaX = NovoId 'GEN_CAIXA_ID'
    $MovE = NovoId 'GEN_MOVIMENTO_CAIXA_ID'; $MovV = NovoId 'GEN_MOVIMENTO_CAIXA_ID'
    $MovS = NovoId 'GEN_MOVIMENTO_CAIXA_ID'; $MovV2 = NovoId 'GEN_MOVIMENTO_CAIXA_ID'
    $MovX = NovoId 'GEN_MOVIMENTO_CAIXA_ID'
    $PvA = NovoId 'GEN_PEDIDO_VENDA_ID'; $PvB = NovoId 'GEN_PEDIDO_VENDA_ID'
    $PvC = NovoId 'GEN_PEDIDO_VENDA_ID'; $PvZ = NovoId 'GEN_PEDIDO_VENDA_ID'
    $PvX = NovoId 'GEN_PEDIDO_VENDA_ID'
    $ItemPvA1 = NovoId 'GEN_ITEM_PEDIDO_ID'; $ItemPvA2 = NovoId 'GEN_ITEM_PEDIDO_ID'
    $ItemPvB1 = NovoId 'GEN_ITEM_PEDIDO_ID'; $ItemPvB2 = NovoId 'GEN_ITEM_PEDIDO_ID'
    $MapaA = NovoId 'GEN_MAPA_PRODUCAO_ID'; $MapaB = NovoId 'GEN_MAPA_PRODUCAO_ID'
    $MapaX = NovoId 'GEN_MAPA_PRODUCAO_ID'
    $ItemMapaA1 = NovoId 'GEN_MAPA_PRODUCAO_ITEM_ID'
    $ItemMapaA2 = NovoId 'GEN_MAPA_PRODUCAO_ITEM_ID'
    $ItemMapaA3 = NovoId 'GEN_MAPA_PRODUCAO_ITEM_ID'
    $Talao1 = NovoId 'GEN_TALAO_ID'; $Talao2 = NovoId 'GEN_TALAO_ID'
    $Talao3 = NovoId 'GEN_TALAO_ID'; $Talao4 = NovoId 'GEN_TALAO_ID'
    $NsA = NovoId 'GEN_NOTA_SAIDA_ID'; $NsB = NovoId 'GEN_NOTA_SAIDA_ID'
    $NsX = NovoId 'GEN_NOTA_SAIDA_ID'
    $NsItem1 = NovoId 'GEN_NOTA_SAIDA_ITEM_ID'; $NsItem2 = NovoId 'GEN_NOTA_SAIDA_ITEM_ID'
    $NeA = NovoId 'GEN_NOTA_ENTRADA_ID'; $NeB = NovoId 'GEN_NOTA_ENTRADA_ID'
    $NeX = NovoId 'GEN_NOTA_ENTRADA_ID'
    $NeItem1 = NovoId 'GEN_NOTA_ENTRADA_ITEM_ID'; $NeItem2 = NovoId 'GEN_NOTA_ENTRADA_ITEM_ID'
    $NssA = NovoId 'GEN_NOTA_SAIDA_SERVICO_ID'; $NssB = NovoId 'GEN_NOTA_SAIDA_SERVICO_ID'
    $NssX = NovoId 'GEN_NOTA_SAIDA_SERVICO_ID'

    $NumMapaBase = [int](UltimoNumero (Sql @('SELECT COALESCE(MAX(NUMERO),0) + 1000 FROM MAPA_PRODUCAO;')))
    $MapaANum = $NumMapaBase + 1; $MapaBNum = $NumMapaBase + 2; $MapaXNum = $NumMapaBase + 3
    $NumTalaoBase = [int](UltimoNumero (Sql @('SELECT COALESCE(MAX(NUMERO),0) + 1000 FROM TALAO;')))
    $TalaoNum1 = $NumTalaoBase + 1; $TalaoNum2 = $NumTalaoBase + 2
    $TalaoNum3 = $NumTalaoBase + 3; $TalaoNum4 = $NumTalaoBase + 4
    $NssNumA = [int](UltimoNumero (Sql @("SELECT COALESCE(MAX(NUMERO),0) + 1 FROM NOTA_SAIDA_SERVICO WHERE EMPRESA_ID = 1 AND SERIE = 'F2';")))
    $NssNumB = $NssNumA + 1
    $NssNumX = [int](UltimoNumero (Sql @("SELECT COALESCE(MAX(NUMERO),0) + 1 FROM NOTA_SAIDA_SERVICO WHERE EMPRESA_ID = 2 AND SERIE = 'F2';")))

    $CaixaANum = "F2$Stamp-A"; $CaixaFNum = "F2$Stamp-F"
    $CaixaXNum = "F2$Stamp-X"
    $PvANum = "F2P$Stamp-A"; $PvBNum = "F2P$Stamp-B"; $PvCNum = "F2P$Stamp-C"
    $PvZNum = "F2P$Stamp-Z"; $PvXNum = "F2P$Stamp-X"
    $NsANum = "F2S$Stamp-A"; $NsBNum = "F2S$Stamp-B"; $NsXNum = "F2S$Stamp-X"
    $NeANum = "F2E$Stamp-A"; $NeBNum = "F2E$Stamp-B"; $NeXNum = "F2E$Stamp-X"
    $DpsA = "F2DPS$Stamp-A"; $DpsB = "F2DPS$Stamp-B"; $DpsX = "F2DPS$Stamp-X"
    $ChaveA = "F2CHAVE$Stamp-A"; $ChaveB = "F2CHAVE$Stamp-B"; $ChaveX = "F2CHAVE$Stamp-X"

    # 2) Caixas: empresa 1 (A e F) e empresa 2
    $sqlCaixas = @"
INSERT INTO CAIXA (ID, EMPRESA_ID, USUARIO_ID, NUMERO, DATA_ABERTURA, VALOR_ABERTURA, STATUS, DATA_FECHAMENTO, VALOR_FECHAMENTO, OBSERVACOES)
VALUES ($CaixaA, 1, 1, '$CaixaANum', '2031-06-10', 100, 'A', NULL, NULL, 'F2 caixa A $Stamp');
INSERT INTO CAIXA (ID, EMPRESA_ID, USUARIO_ID, NUMERO, DATA_ABERTURA, VALOR_ABERTURA, STATUS, DATA_FECHAMENTO, VALOR_FECHAMENTO, OBSERVACOES)
VALUES ($CaixaF, 1, 1, '$CaixaFNum', '2031-06-11', 20, 'F', '2031-06-11 18:00:00', 35, 'F2 caixa F $Stamp');
INSERT INTO CAIXA (ID, EMPRESA_ID, USUARIO_ID, NUMERO, DATA_ABERTURA, VALOR_ABERTURA, STATUS, DATA_FECHAMENTO, VALOR_FECHAMENTO, OBSERVACOES)
VALUES ($CaixaX, 2, 1, '$CaixaXNum', '2031-06-10', 50, 'A', NULL, NULL, 'F2 caixa X $Stamp');
"@
    ExecutarSql @($sqlCaixas, 'COMMIT;') 'insert caixas'

    # 3) Pedidos: PvA/PvC/Z vendas PDV (empresa 1), PvB venda comum, PvX empresa 2
    $sqlPedidos = @"
INSERT INTO PEDIDO_VENDA (ID, EMPRESA_ID, CLIENTE_ID, NUMERO, DATA_EMISSAO, STATUS, SUBTOTAL, DESCONTO, ACRESCIMO, TOTAL, OBSERVACOES, USUARIO_ID)
VALUES ($PvA, 1, $ClienteId, '$PvANum', '2031-06-10', 'F', 30, 0, 0, 30, 'F2 PDV A $Stamp', 1);
INSERT INTO PEDIDO_VENDA (ID, EMPRESA_ID, CLIENTE_ID, NUMERO, DATA_EMISSAO, STATUS, SUBTOTAL, DESCONTO, ACRESCIMO, TOTAL, OBSERVACOES, USUARIO_ID)
VALUES ($PvB, 1, $SemCliente, '$PvBNum', '2031-06-11', 'A', 99, 0, 0, 99, 'F2 NAO-PDV B $Stamp', 1);
INSERT INTO PEDIDO_VENDA (ID, EMPRESA_ID, CLIENTE_ID, NUMERO, DATA_EMISSAO, STATUS, SUBTOTAL, DESCONTO, ACRESCIMO, TOTAL, OBSERVACOES, USUARIO_ID)
VALUES ($PvC, 1, $SemCliente, '$PvCNum', '2031-06-11', 'F', 15, 0, 0, 15, 'F2 PDV C $Stamp', 1);
INSERT INTO PEDIDO_VENDA (ID, EMPRESA_ID, CLIENTE_ID, NUMERO, DATA_EMISSAO, STATUS, SUBTOTAL, DESCONTO, ACRESCIMO, TOTAL, OBSERVACOES, USUARIO_ID)
VALUES ($PvZ, 1, $SemCliente, '$PvZNum', '2031-06-10', 'F', 77, 0, 0, 77, 'F2 PDV Z caixa empresa 2 $Stamp', 1);
INSERT INTO PEDIDO_VENDA (ID, EMPRESA_ID, CLIENTE_ID, NUMERO, DATA_EMISSAO, STATUS, SUBTOTAL, DESCONTO, ACRESCIMO, TOTAL, OBSERVACOES, USUARIO_ID)
VALUES ($PvX, 2, $SemCliente, '$PvXNum', '2031-06-10', 'F', 12, 0, 0, 12, 'F2 PV empresa 2 $Stamp', 1);
INSERT INTO ITEM_PEDIDO (ID, PEDIDO_VENDA_ID, PRODUTO_ID, QUANTIDADE, PRECO_UNITARIO, VALOR_UNITARIO, VALOR_TOTAL, DESCONTO, CFOP)
VALUES ($ItemPvA1, $PvA, $ProdutoId, 2, 10, 10, 20, 0, '5102');
INSERT INTO ITEM_PEDIDO (ID, PEDIDO_VENDA_ID, PRODUTO_ID, QUANTIDADE, PRECO_UNITARIO, VALOR_UNITARIO, VALOR_TOTAL, DESCONTO, CFOP)
VALUES ($ItemPvA2, $PvA, $ProdutoId, 1, 10, 10, 10, 0, '5102');
INSERT INTO ITEM_PEDIDO (ID, PEDIDO_VENDA_ID, PRODUTO_ID, QUANTIDADE, PRECO_UNITARIO, VALOR_UNITARIO, VALOR_TOTAL, DESCONTO, CFOP)
VALUES ($ItemPvB1, $PvB, $ProdutoId, 2, 5, 5, 10, 0, '5102');
INSERT INTO ITEM_PEDIDO (ID, PEDIDO_VENDA_ID, PRODUTO_ID, QUANTIDADE, PRECO_UNITARIO, VALOR_UNITARIO, VALOR_TOTAL, DESCONTO, CFOP)
VALUES ($ItemPvB2, $PvB, $ProdutoId, 3, 3, 3, 9, 0, '5102');
"@
    ExecutarSql @($sqlPedidos, 'COMMIT;') 'insert pedidos/itens'

    # 4) Movimentos de caixa (E/V/S na CaixaA; V na CaixaF; V na CaixaX empresa 2)
    $sqlMov = @"
INSERT INTO MOVIMENTO_CAIXA (ID, EMPRESA_ID, CAIXA_ID, TIPO, VALOR, DESCRICAO, DATA_MOVIMENTO, USUARIO_ID, PEDIDO_VENDA_ID)
VALUES ($MovE, 1, $CaixaA, 'E', 50.25, 'F2 entrada $Stamp', '2031-06-10', 1, NULL);
INSERT INTO MOVIMENTO_CAIXA (ID, EMPRESA_ID, CAIXA_ID, TIPO, VALOR, DESCRICAO, DATA_MOVIMENTO, USUARIO_ID, PEDIDO_VENDA_ID)
VALUES ($MovV, 1, $CaixaA, 'V', 30, 'F2 venda PDV A $Stamp', '2031-06-10', 1, $PvA);
INSERT INTO MOVIMENTO_CAIXA (ID, EMPRESA_ID, CAIXA_ID, TIPO, VALOR, DESCRICAO, DATA_MOVIMENTO, USUARIO_ID, PEDIDO_VENDA_ID)
VALUES ($MovS, 1, $CaixaA, 'S', 10.10, 'F2 saida $Stamp', '2031-06-11', 1, NULL);
INSERT INTO MOVIMENTO_CAIXA (ID, EMPRESA_ID, CAIXA_ID, TIPO, VALOR, DESCRICAO, DATA_MOVIMENTO, USUARIO_ID, PEDIDO_VENDA_ID)
VALUES ($MovV2, 1, $CaixaF, 'V', 15, 'F2 venda PDV C $Stamp', '2031-06-11', 1, $PvC);
INSERT INTO MOVIMENTO_CAIXA (ID, EMPRESA_ID, CAIXA_ID, TIPO, VALOR, DESCRICAO, DATA_MOVIMENTO, USUARIO_ID, PEDIDO_VENDA_ID)
VALUES ($MovX, 2, $CaixaX, 'V', 77, 'F2 venda PDV Z $Stamp', '2031-06-10', 1, $PvZ);
"@
    ExecutarSql @($sqlMov, 'COMMIT;') 'insert movimentos'

    # 5) Producao: MapaA (EM_PRODUCAO, 3 itens, 4 taloes), MapaB (ABERTO), MapaX (empresa 2)
    $sqlProducao = @"
INSERT INTO MAPA_PRODUCAO (ID, EMPRESA_ID, NUMERO, PEDIDO_VENDA_ID, STATUS, DATA_CRIACAO, DATA_PREVISTA, OBSERVACAO, USUARIO_ID)
VALUES ($MapaA, 1, $MapaANum, $PvB, 'EM_PRODUCAO', '2031-06-10 09:30:00', '2031-06-20', 'F2 mapa A $Stamp', 1);
INSERT INTO MAPA_PRODUCAO (ID, EMPRESA_ID, NUMERO, PEDIDO_VENDA_ID, STATUS, DATA_CRIACAO, DATA_PREVISTA, OBSERVACAO, USUARIO_ID)
VALUES ($MapaB, 1, $MapaBNum, $PvB, 'ABERTO', '2031-06-11 08:00:00', '2031-06-25', 'F2 mapa B $Stamp', 1);
INSERT INTO MAPA_PRODUCAO (ID, EMPRESA_ID, NUMERO, PEDIDO_VENDA_ID, STATUS, DATA_CRIACAO, DATA_PREVISTA, OBSERVACAO, USUARIO_ID)
VALUES ($MapaX, 2, $MapaXNum, $PvX, 'ABERTO', '2031-06-10 09:30:00', NULL, 'F2 mapa X $Stamp', 1);
INSERT INTO MAPA_PRODUCAO_ITEM (ID, MAPA_PRODUCAO_ID, ITEM_PEDIDO_ID, PRODUTO_ID, QUANTIDADE, STATUS)
VALUES ($ItemMapaA1, $MapaA, $ItemPvB1, $ProdutoId, 10, 'EM_PRODUCAO');
INSERT INTO MAPA_PRODUCAO_ITEM (ID, MAPA_PRODUCAO_ID, ITEM_PEDIDO_ID, PRODUTO_ID, QUANTIDADE, STATUS)
VALUES ($ItemMapaA2, $MapaA, $ItemPvB2, $ProdutoId, 5, 'PENDENTE');
INSERT INTO MAPA_PRODUCAO_ITEM (ID, MAPA_PRODUCAO_ID, ITEM_PEDIDO_ID, PRODUTO_ID, QUANTIDADE, STATUS)
VALUES ($ItemMapaA3, $MapaA, $ItemPvB1, $ProdutoId, 100, 'CANCELADO');
INSERT INTO TALAO (ID, EMPRESA_ID, NUMERO, MAPA_PRODUCAO_ITEM_ID, SEQUENCIA, QUANTIDADE, CODIGO_BARRAS, STATUS, QTD_IMPRESSOES, DATA_GERACAO)
VALUES ($Talao1, 1, $TalaoNum1, $ItemMapaA1, 1, 4, 'F2B$Stamp-1', 'CONCLUIDO', 2, '2031-06-10 10:00:00');
INSERT INTO TALAO (ID, EMPRESA_ID, NUMERO, MAPA_PRODUCAO_ITEM_ID, SEQUENCIA, QUANTIDADE, CODIGO_BARRAS, STATUS, QTD_IMPRESSOES, DATA_GERACAO)
VALUES ($Talao2, 1, $TalaoNum2, $ItemMapaA1, 2, 3, 'F2B$Stamp-2', 'EM_PRODUCAO', 0, '2031-06-10 11:00:00');
INSERT INTO TALAO (ID, EMPRESA_ID, NUMERO, MAPA_PRODUCAO_ITEM_ID, SEQUENCIA, QUANTIDADE, CODIGO_BARRAS, STATUS, QTD_IMPRESSOES, DATA_GERACAO)
VALUES ($Talao3, 1, $TalaoNum3, $ItemMapaA1, 3, 2, 'F2B$Stamp-3', 'CANCELADO', 0, '2031-06-10 12:00:00');
INSERT INTO TALAO (ID, EMPRESA_ID, NUMERO, MAPA_PRODUCAO_ITEM_ID, SEQUENCIA, QUANTIDADE, CODIGO_BARRAS, STATUS, QTD_IMPRESSOES, DATA_GERACAO)
VALUES ($Talao4, 1, $TalaoNum4, $ItemMapaA2, 1, 2, 'F2B$Stamp-4', 'GERADO', 0, '2031-06-10 13:00:00');
"@
    ExecutarSql @($sqlProducao, 'COMMIT;') 'insert producao'

    # 6) Notas de saida: NsA (com 2 itens e XML), NsB (sem cliente/XML), NsX (empresa 2)
    $sqlNs = @"
INSERT INTO NOTA_SAIDA (ID, EMPRESA_ID, CLIENTE_ID, PEDIDO_VENDA_ID, NUMERO, SERIE, MODELO, CHAVE_ACESSO, PROTOCOLO, NATUREZA_OPERACAO, CFOP, DATA_EMISSAO, DATA_SAIDA, VALOR_PRODUTOS, VALOR_FRETE, VALOR_SEGURO, VALOR_OUTRAS, VALOR_DESCONTO, VALOR_ICMS, VALOR_TOTAL, STATUS, TRANSPORTADORA, PESO_BRUTO, PESO_LIQUIDO, MODALIDADE_FRETE, XML_ARQUIVO, OBSERVACOES, USUARIO_ID, DATA_CADASTRO)
VALUES ($NsA, 1, $ClienteId, $PvB, '$NsANum', '1', '55', '$ChaveA', 'F2P$($Stamp.Substring(8))A', 'VENDA', '5102', '2031-06-10', '2031-06-10', 100, 5, 1, 2, 3, 10, 105, 'P', 'Transp F2', 10, 9, '0', 'C:\temp\f2-saida.xml', 'Obs F2 S A $Stamp', 1, '2031-06-10 09:00:00');
INSERT INTO NOTA_SAIDA (ID, EMPRESA_ID, CLIENTE_ID, NUMERO, SERIE, MODELO, DATA_SAIDA, VALOR_TOTAL, STATUS, OBSERVACOES)
VALUES ($NsB, 1, NULL, '$NsBNum', '1', '55', '2031-06-11', 20, 'A', 'Obs F2 S B $Stamp');
INSERT INTO NOTA_SAIDA (ID, EMPRESA_ID, NUMERO, SERIE, MODELO, DATA_SAIDA, VALOR_TOTAL, STATUS)
VALUES ($NsX, 2, '$NsXNum', '1', '55', '2031-06-10', 30, 'P');
INSERT INTO NOTA_SAIDA_ITEM (ID, NOTA_SAIDA_ID, PRODUTO_ID, DESCRICAO, UNIDADE, QUANTIDADE, VALOR_UNITARIO, DESCONTO, CFOP, SALDO_APOS)
VALUES ($NsItem1, $NsA, $ProdutoId, 'Item F2 S1', 'UN', 2, 50, 0, '5102', 8);
INSERT INTO NOTA_SAIDA_ITEM (ID, NOTA_SAIDA_ID, PRODUTO_ID, DESCRICAO, UNIDADE, QUANTIDADE, VALOR_UNITARIO, DESCONTO, CFOP, SALDO_APOS)
VALUES ($NsItem2, $NsA, NULL, 'Item F2 S2 sem produto', 'UN', 1, 10, 0, '5102', NULL);
"@
    ExecutarSql @($sqlNs, 'COMMIT;') 'insert notas de saida'

    # 7) Notas de entrada: NeA (2 itens e XML), NeB (sem fornecedor/XML), NeX (empresa 2)
    $sqlNe = @"
INSERT INTO NOTA_ENTRADA (ID, EMPRESA_ID, FORNECEDOR_ID, NUMERO, SERIE, MODELO, TIPO_DOCUMENTO, PROVEDOR, CHAVE_ACESSO, DATA_EMISSAO, DATA_ENTRADA, NATUREZA_OPERACAO, CFOP, VALOR_PRODUTOS, VALOR_FRETE, VALOR_SEGURO, VALOR_DESCONTO, VALOR_OUTRAS, VALOR_ICMS, VALOR_IPI, VALOR_PIS, VALOR_COFINS, VALOR_TOTAL, STATUS, XML_ARQUIVO, OBSERVACOES, USUARIO_ID, DATA_CADASTRO)
VALUES ($NeA, 1, NULL, '$NeANum', '1', '55', 'RPS', 'BETA', '$ChaveB', '2031-06-10', '2031-06-10', 'COMPRA', '1102', 80, 2, 1, 3, 0, 5, 1, 0.5, 1, 81, 'P', 'C:\temp\f2-entrada.xml', 'Obs F2 E A $Stamp', 1, '2031-06-10 09:00:00');
INSERT INTO NOTA_ENTRADA (ID, EMPRESA_ID, FORNECEDOR_ID, NUMERO, SERIE, MODELO, DATA_EMISSAO, DATA_ENTRADA, VALOR_TOTAL, STATUS, OBSERVACOES)
VALUES ($NeB, 1, NULL, '$NeBNum', '1', '55', '2031-06-10', '2031-06-11', 10, 'A', 'Obs F2 E B $Stamp');
INSERT INTO NOTA_ENTRADA (ID, EMPRESA_ID, NUMERO, SERIE, MODELO, DATA_ENTRADA, VALOR_TOTAL, STATUS)
VALUES ($NeX, 2, '$NeXNum', '1', '55', '2031-06-10', 40, 'P');
INSERT INTO NOTA_ENTRADA_ITEM (ID, NOTA_ENTRADA_ID, PRODUTO_ID, DESCRICAO, NCM, CFOP, QUANTIDADE, VALOR_UNITARIO, DESCONTO, VALOR_TOTAL)
VALUES ($NeItem1, $NeA, $ProdutoId, 'Item F2 E1', '12345678', '1102', 4, 20, 5, 75);
INSERT INTO NOTA_ENTRADA_ITEM (ID, NOTA_ENTRADA_ID, PRODUTO_ID, MATERIAL_ID, TIPO, CODIGO_SERVICO, MUNICIPIO_IBGE, ALIQUOTA_ISS, VALOR_ISS, DESCRICAO, NCM, CFOP, QUANTIDADE, VALOR_UNITARIO, DESCONTO, VALOR_TOTAL)
VALUES ($NeItem2, $NeA, NULL, NULL, 'SERVICO', '01.07', '4106902', 2, 0.2, 'Item F2 E2 sem produto', '87654321', '1102', 1, 10, 0, 10);
"@
    ExecutarSql @($sqlNe, 'COMMIT;') 'insert notas de entrada'

    # 8) Notas de servico (NFS-e): NssA (GERADA, XML), NssB (VALIDADA), NssX (empresa 2)
    $sqlNss = @"
INSERT INTO NOTA_SAIDA_SERVICO (ID, EMPRESA_ID, PESSOA_ID, NUMERO, SERIE, DATA_EMISSAO, DATA_COMPETENCIA, MUNICIPIO_IBGE, UF, INSCRICAO_MUNICIPAL, CODIGO_SERVICO, DESCRICAO_SERVICO, VALOR_SERVICO, DESCONTO, ALIQUOTA_ISS, VALOR_ISS, TIPO_RETENCAO_ISS, VALOR_RET_PIS, VALOR_RET_COFINS, VALOR_RET_INSS, PROVEDOR, ID_DPS, CHAVE_NFSE, PROTOCOLO, SITUACAO, XML_ARQUIVO, OBSERVACAO, USUARIO_ID, DATA_CRIACAO)
VALUES ($NssA, 1, NULL, $NssNumA, 'F2', '2031-06-10 14:30:45', '2031-06-01', '3550308', 'SP', '12345', '14.01', 'Servico F2 A $Stamp', 200, 10, 5, 9.5, '1', 1.2, 2.3, 3.4, 'NACIONAL', '$DpsA', '$ChaveA', 'F2P$($Stamp.Substring(8))A', 'GERADA', 'C:\temp\f2-nfse.xml', 'Obs F2 Nss A $Stamp', 1, '2031-06-10 14:31:00');
INSERT INTO NOTA_SAIDA_SERVICO (ID, EMPRESA_ID, PESSOA_ID, NUMERO, SERIE, DATA_EMISSAO, DATA_COMPETENCIA, MUNICIPIO_IBGE, UF, INSCRICAO_MUNICIPAL, CODIGO_SERVICO, DESCRICAO_SERVICO, VALOR_SERVICO, DESCONTO, ALIQUOTA_ISS, VALOR_ISS, TIPO_RETENCAO_ISS, VALOR_RET_PIS, VALOR_RET_COFINS, VALOR_RET_INSS, PROVEDOR, ID_DPS, SITUACAO, OBSERVACAO, USUARIO_ID, DATA_CRIACAO)
VALUES ($NssB, 1, NULL, $NssNumB, 'F2', '2031-06-11 09:00:00', '2031-06-01', '3550308', 'SP', '12345', '14.01', 'Servico F2 B $Stamp', 50, 0, 2, 1, '1', 0, 0, 0, 'NACIONAL', '$DpsB', 'VALIDADA', 'Obs F2 Nss B $Stamp', 1, '2031-06-11 09:00:05');
INSERT INTO NOTA_SAIDA_SERVICO (ID, EMPRESA_ID, PESSOA_ID, NUMERO, SERIE, DATA_EMISSAO, DATA_COMPETENCIA, MUNICIPIO_IBGE, UF, CODIGO_SERVICO, DESCRICAO_SERVICO, VALOR_SERVICO, DESCONTO, ALIQUOTA_ISS, VALOR_ISS, TIPO_RETENCAO_ISS, PROVEDOR, ID_DPS, SITUACAO)
VALUES ($NssX, 2, NULL, $NssNumX, 'F2', '2031-06-10 15:00:00', '2031-06-01', '3550308', 'SP', '14.01', 'Servico F2 X $Stamp', 30, 0, 0, 0, '1', 'NACIONAL', '$DpsX', 'GERADA');
"@
    ExecutarSql @($sqlNss, 'COMMIT;') 'insert notas de servico'

    # ========================================================
    # 9) 401 sem token nas rotas novas
    # ========================================================
    EsperarErro 'GET' '/api/caixa' '' 401 'Token' ''
    EsperarErro 'GET' '/api/pdv/vendas' '' 401 'Token' ''
    EsperarErro 'GET' '/api/producao/mapas' '' 401 'Token' ''
    EsperarErro 'GET' '/api/notas/saida' '' 401 'Token' ''
    EsperarErro 'GET' '/api/notas/entrada' '' 401 'Token' ''
    EsperarErro 'GET' '/api/notas/servico' '' 401 'Token' ''

    # ========================================================
    # 10) CAIXA: lista, filtros, paginacao, legado, detalhe
    # ========================================================
    $lista = GetJson '/api/caixa?de=2031-06-10&ate=2031-06-11'
    Verificar (@($lista).Count -eq 2) "caixa 10..11 deveria ter 2, veio $(@($lista).Count): $($lista | ConvertTo-Json -Compress)"
    $lista = GetJson '/api/caixa?de=2031-06-10&ate=2031-06-10'
    Verificar (@($lista).Count -eq 1) "caixa 10 deveria ter 1, veio $(@($lista).Count)"
    $cx = @($lista)[0]
    Verificar ($cx.id -eq $CaixaA) "caixa 10 deveria ser CaixaA ($CaixaA), veio $($cx.id)"
    Verificar ($cx.numero -eq $CaixaANum) "numero CaixaA: $($cx.numero)"
    Verificar (-not [string]::IsNullOrEmpty($cx.usuario)) 'usuario CaixaA vazio'
    Verificar ($cx.data_abertura -eq '2031-06-10') "data_abertura CaixaA: $($cx.data_abertura)"
    Verificar (Perto ([double]$cx.valor_abertura) 100) "valor_abertura CaixaA: $($cx.valor_abertura)"
    Verificar ($cx.status -eq 'A' -and $cx.status_desc -eq 'Aberto') "status CaixaA: $($cx.status)/$($cx.status_desc)"
    Verificar (Perto ([double]$cx.saldo) 70.15) "saldo CaixaA: $($cx.saldo)"
    Write-Host 'Caixa lista: filtro de/ate e saldo E+V-S OK (CaixaA=70.15)'

    $lista = GetJson '/api/caixa?status=F&de=2031-06-10&ate=2031-06-12'
    Verificar (@($lista).Count -eq 1) "caixa status F 10..12 deveria ter 1, veio $(@($lista).Count)"
    $cxf = @($lista)[0]
    Verificar ($cxf.id -eq $CaixaF -and $cxf.status -eq 'F') "caixa F esperado $CaixaF, veio $($cxf.id)/$($cxf.status)"
    Verificar ($cxf.status_desc -eq 'Fechado') "status_desc CaixaF: $($cxf.status_desc)"
    Verificar (Perto ([double]$cxf.saldo) 15) "saldo CaixaF: $($cxf.saldo)"

    $lista = GetJson '/api/caixa?de=2031-06-10&ate=2031-06-12'
    Verificar (@($lista).Count -eq 2) "caixa 10..12 deveria ter 2 (CaixaX da empresa 2 fora), veio $(@($lista).Count)"
    Write-Host 'Caixa: registros da empresa 2 fora da lista da empresa 1 OK'

    $lista = GetJson '/api/caixa?de=10%2F06%2F2031&ate=10%2F06%2F2031'
    Verificar (@($lista).Count -eq 1 -and @($lista)[0].id -eq $CaixaA) 'filtro de/ate em DD/MM/AAAA falhou'

    $pag = GetJson '/api/caixa?de=2031-06-10&ate=2031-06-11&pagina=1&por_pagina=1'
    Verificar ($pag.total -eq 2 -and @($pag.itens).Count -eq 1 -and $pag.total_paginas -eq 2) "paginacao caixa inesperada: total=$($pag.total) itens=$(@($pag.itens).Count) paginas=$($pag.total_paginas)"
    Verificar (@($pag.itens)[0].id -eq $CaixaF) 'paginacao caixa deveria iniciar pela CaixaF (ID maior)'

    $det = GetJson "/api/caixa/$CaixaA"
    Verificar ($det.id -eq $CaixaA -and $det.status -eq 'A') 'detalhe CaixaA falhou'
    Verificar (Perto ([double]$det.saldo) 70.15) "saldo detalhe CaixaA: $($det.saldo)"
    Verificar (Perto ([double]$det.resumo.entradas) 80.25) "resumo.entradas CaixaA: $($det.resumo.entradas)"
    Verificar (Perto ([double]$det.resumo.saidas) 10.10) "resumo.saidas CaixaA: $($det.resumo.saidas)"
    Verificar (Perto ([double]$det.resumo.saldo) 70.15) "resumo.saldo CaixaA: $($det.resumo.saldo)"
    Verificar ($det.data_fechamento -eq '') "data_fechamento CaixaA deveria ser vazia: $($det.data_fechamento)"
    $res = GetJson "/api/caixa/$CaixaA/resumo"
    Verificar ($res.caixa_id -eq $CaixaA -and (Perto ([double]$res.entradas) 80.25) -and (Perto ([double]$res.saidas) 10.10) -and (Perto ([double]$res.saldo) 70.15)) 'rota /resumo do caixa divergente'
    Write-Host 'Caixa detalhe/resumo: entradas 80.25, saidas 10.10, saldo 70.15 OK'

    $movLista = GetJson "/api/caixa/$CaixaA/movimentos"
    Verificar (@($movLista).Count -eq 3) "movimentos CaixaA deveriam ser 3, veio $(@($movLista).Count)"
    Verificar (@($movLista)[0].id -eq $MovS -and @($movLista)[0].tipo -eq 'S' -and @($movLista)[0].tipo_desc -eq 'SAIDA') 'primeiro movimento (ordem desc) deveria ser MovS/SAIDA'
    Verificar (@($movLista)[1].id -eq $MovV -and @($movLista)[1].tipo -eq 'V' -and @($movLista)[1].tipo_desc -eq 'VENDA') 'segundo movimento deveria ser MovV/VENDA'
    Verificar (@($movLista)[1].pedido_venda_id -eq $PvA) "pedido_venda_id de MovV: $(@($movLista)[1].pedido_venda_id)"
    Verificar (@($movLista)[2].id -eq $MovE -and @($movLista)[2].tipo -eq 'E' -and @($movLista)[2].tipo_desc -eq 'ENTRADA') 'terceiro movimento deveria ser MovE/ENTRADA'
    Verificar (@($movLista)[2].data_movimento -eq '2031-06-10' -and (Perto ([double]@($movLista)[2].valor) 50.25)) 'campos de MovE divergentes'

    $movTipo = GetJson "/api/caixa/$CaixaA/movimentos?tipo=VENDA"
    Verificar (@($movTipo).Count -eq 1 -and @($movTipo)[0].id -eq $MovV) 'filtro tipo=VENDA falhou'
    $movTipo = GetJson "/api/caixa/$CaixaA/movimentos?tipo=S"
    Verificar (@($movTipo).Count -eq 1 -and @($movTipo)[0].id -eq $MovS) 'filtro tipo=S falhou'
    $movData = GetJson "/api/caixa/$CaixaA/movimentos?de=2031-06-11&ate=2031-06-11"
    Verificar (@($movData).Count -eq 1 -and @($movData)[0].id -eq $MovS) 'filtro de/ate dos movimentos falhou'
    $movPag = GetJson "/api/caixa/$CaixaA/movimentos?pagina=1&por_pagina=2"
    Verificar ($movPag.total -eq 3 -and @($movPag.itens).Count -eq 2 -and $movPag.total_paginas -eq 2) 'paginacao dos movimentos falhou'
    Write-Host 'Caixa movimentos: E/V/S, filtros tipo/de/ate e paginacao OK'

    EsperarErro 'GET' '/api/caixa?status=X' '' 400 'Status de caixa'
    EsperarErro 'GET' '/api/caixa?de=2031-02-30' '' 400 'Data inicial'
    EsperarErro 'GET' '/api/caixa?ate=31%2F02%2F2031' '' 400 'Data final'
    EsperarErro 'GET' '/api/caixa/abc' '' 400 'Caixa inv'
    EsperarErro 'GET' '/api/caixa/99999999' '' 404 'encontrado'
    EsperarErro 'GET' "/api/caixa/$CaixaX" '' 404 'encontrado'
    EsperarErro 'GET' "/api/caixa/$CaixaX/resumo" '' 404 'encontrado'
    EsperarErro 'GET' "/api/caixa/$CaixaX/movimentos" '' 404 'encontrado'
    EsperarErro 'GET' "/api/caixa/$CaixaA/movimentos?tipo=XPTO" '' 400 'Tipo de movimento'
    Write-Host 'Caixa validacoes 400/404 e isolamento da empresa 2 OK'

    # ========================================================
    # 11) PDV: somente vendas do PDV, filtros, detalhe e itens
    # ========================================================
    $pvds = GetJson '/api/pdv/vendas?de=2031-06-10&ate=2031-06-12'
    Verificar (@($pvds).Count -eq 2) "pdv 10..12 deveria ter 2, veio $(@($pvds).Count): $($pvds | ConvertTo-Json -Compress)"
    $p0 = @($pvds)[0]; $p1 = @($pvds)[1]
    Verificar ($p0.id -eq $PvC -and $p1.id -eq $PvA) "ordem/data do PDV inesperada: $($p0.id), $($p1.id) (esperado $PvC, $PvA)"
    Verificar ($p0.cliente -eq '(sem cliente)' -and $p0.status -eq 'F' -and $p0.status_desc -eq 'Faturado') 'campos de PvC divergentes'
    Verificar (Perto ([double]$p0.total) 15) "total PvC: $($p0.total)"
    Verificar ($p0.caixa_id -eq $CaixaF -and $p0.caixa_numero -eq $CaixaFNum) "caixa de PvC: $($p0.caixa_id)/$($p0.caixa_numero)"
    Verificar ($p1.numero -eq $PvANum -and $p1.data_emissao -eq '2031-06-10') 'campos de PvA divergentes'
    Verificar (-not [string]::IsNullOrEmpty($p1.cliente) -and $p1.cliente -ne '(sem cliente)') "cliente de PvA: $($p1.cliente)"
    Verificar (Perto ([double]$p1.total) 30) "total PvA: $($p1.total)"
    Verificar ($p1.caixa_id -eq $CaixaA -and $p1.caixa_numero -eq $CaixaANum) "caixa de PvA: $($p1.caixa_id)/$($p1.caixa_numero)"

    $pvds = GetJson '/api/pdv/vendas?de=2031-06-10&ate=2031-06-10'
    Verificar (@($pvds).Count -eq 1 -and @($pvds)[0].id -eq $PvA) 'PvB (sem movimento) ou PvZ (caixa empresa 2) vazaram no filtro dia 10'
    $pvds = GetJson '/api/pdv/vendas?de=2031-06-11&ate=2031-06-11'
    Verificar (@($pvds).Count -eq 1 -and @($pvds)[0].id -eq $PvC) 'venda comum PvB deveria ser excluida do PDV'
    $pvds = GetJson "/api/pdv/vendas?caixa_id=$CaixaA"
    Verificar (@($pvds).Count -eq 1 -and @($pvds)[0].id -eq $PvA) 'filtro caixa_id=CaixaA falhou'
    $pvds = GetJson "/api/pdv/vendas?caixa_id=$CaixaF"
    Verificar (@($pvds).Count -eq 1 -and @($pvds)[0].id -eq $PvC) 'filtro caixa_id=CaixaF falhou'
    $pvds = GetJson "/api/pdv/vendas?caixa_id=$CaixaX"
    Verificar (@($pvds).Count -eq 0) 'caixa_id de outra empresa nao deveria devolver vendas'
    $pvPag = GetJson '/api/pdv/vendas?de=2031-06-10&ate=2031-06-12&pagina=1&por_pagina=1'
    Verificar ($pvPag.total -eq 2 -and @($pvPag.itens).Count -eq 1 -and @($pvPag.itens)[0].id -eq $PvC) 'paginacao do PDV falhou'

    $det = GetJson "/api/pdv/vendas/$PvA"
    Verificar ($det.id -eq $PvA -and $det.numero -eq $PvANum -and $det.data_emissao -eq '2031-06-10') 'cabecalho de PvA divergente'
    Verificar ((Perto ([double]$det.subtotal) 30) -and (Perto ([double]$det.desconto) 0) -and (Perto ([double]$det.acrescimo) 0) -and (Perto ([double]$det.total) 30)) 'valores de PvA divergentes'
    Verificar ($det.status -eq 'F' -and $det.status_desc -eq 'Faturado') 'status de PvA divergente'
    Verificar ($det.caixa_id -eq $CaixaA -and $det.caixa_numero -eq $CaixaANum) 'caixa de PvA divergente'
    Verificar (@($det.itens).Count -eq 2) "PvA deveria ter 2 itens, veio $(@($det.itens).Count)"
    $it = @($det.itens)
    Verificar ($it[0].produto_id -eq $ProdutoId -and $it[0].quantidade -eq 2 -and (Perto ([double]$it[0].valor_unitario) 10) -and (Perto ([double]$it[0].valor_total) 20)) 'item 1 de PvA divergente'
    Verificar ($it[0].cfop -eq '5102' -and -not [string]::IsNullOrEmpty($it[0].codigo) -and -not [string]::IsNullOrEmpty($it[0].produto)) 'codigo/produto/cfop do item 1 de PvA vazios'
    Verificar ($it[1].quantidade -eq 1 -and (Perto ([double]$it[1].valor_total) 10)) 'item 2 de PvA divergente'
    Write-Host 'PDV vendas: filtros, paginacao, itens e exclusao de venda comum/caixa de outra empresa OK'

    EsperarErro 'GET' "/api/pdv/vendas/$PvB" '' 404 'encontrada'
    EsperarErro 'GET' "/api/pdv/vendas/$PvZ" '' 404 'encontrada'
    EsperarErro 'GET' "/api/pdv/vendas/$PvX" '' 404 'encontrada'
    EsperarErro 'GET' '/api/pdv/vendas/99999999' '' 404 'encontrada'
    EsperarErro 'GET' '/api/pdv/vendas/abc' '' 400 'Venda do PDV inv'
    EsperarErro 'GET' '/api/pdv/vendas?de=2031-02-30' '' 400 'Data inicial'
    EsperarErro 'GET' '/api/pdv/vendas?caixa_id=abc' '' 400 'Caixa inv'
    Write-Host 'PDV validacoes 400/404 OK'

    # ========================================================
    # 12) Producao: mapas, progresso, itens e taloes
    # ========================================================
    $mapas = GetJson '/api/producao/mapas?de=2031-06-10&ate=2031-06-10'
    Verificar (@($mapas).Count -eq 1) "mapas dia 10 deveria ter 1, veio $(@($mapas).Count)"
    $mp = @($mapas)[0]
    Verificar ($mp.id -eq $MapaA -and $mp.numero -eq $MapaANum) "mapa dia 10 inesperado: $($mp.id)/$($mp.numero)"
    Verificar ($mp.data_criacao -eq '2031-06-10T09:30:00' -and $mp.data_prevista -eq '2031-06-20') 'datas do mapa A divergentes'
    Verificar ($mp.data_fim -eq '') "data_fim do mapa A deveria ser vazia: $($mp.data_fim)"
    Verificar ($mp.status -eq 'EM_PRODUCAO' -and $mp.status_desc -match '^Em produ..o$') "status do mapa A: $($mp.status)/$($mp.status_desc)"
    Verificar ($mp.pedido -eq $PvBNum -and $mp.cliente -eq '(sem cliente)') "pedido/cliente do mapa A: $($mp.pedido)/$($mp.cliente)"
    Verificar ($mp.itens -eq 2) "itens do mapa A deveriam ser 2 (cancelado nao conta), veio $($mp.itens)"

    $mapas = GetJson '/api/producao/mapas?status=ABERTO&de=2031-06-11&ate=2031-06-11'
    Verificar (@($mapas).Count -eq 1 -and @($mapas)[0].id -eq $MapaB) 'filtro status=ABERTO/data do mapa B falhou'
    $mpb = @($mapas)[0]
    Verificar ($mpb.status_desc -eq 'Aberto' -and $mpb.itens -eq 0 -and $mpb.data_criacao -eq '2031-06-11T08:00:00') 'campos do mapa B divergentes'
    $mapas = GetJson '/api/producao/mapas?status=EM_PRODUCAO&de=2031-06-10&ate=2031-06-11'
    Verificar (@($mapas).Count -eq 1 -and @($mapas)[0].id -eq $MapaA) 'filtro status=EM_PRODUCAO falhou'
    $mapas = GetJson '/api/producao/mapas?de=10%2F06%2F2031&ate=10%2F06%2F2031'
    Verificar (@($mapas).Count -eq 1 -and @($mapas)[0].id -eq $MapaA) 'filtro DD/MM dos mapas falhou'
    $mapPag = GetJson '/api/producao/mapas?de=2031-06-10&ate=2031-06-11&pagina=1&por_pagina=1'
    Verificar ($mapPag.total -eq 2 -and @($mapPag.itens).Count -eq 1 -and $mapPag.total_paginas -eq 2 -and @($mapPag.itens)[0].id -eq $MapaB) 'paginacao dos mapas falhou'

    $det = GetJson "/api/producao/mapas/$MapaA"
    Verificar ($det.id -eq $MapaA -and $det.numero -eq $MapaANum -and $det.status -eq 'EM_PRODUCAO') 'cabecalho do mapa A divergente'
    Verificar ($det.pedido -eq $PvBNum -and $det.pedido_venda_id -eq $PvB -and $det.cliente -eq '(sem cliente)') 'pedido/cliente do detalhe do mapa A divergente'
    Verificar ($det.observacao -match 'F2 mapa A' -and $det.motivo_cancelamento -eq '' -and $det.data_inicio -eq '') 'observacao/cancelamento/inicio do mapa A divergentes'
    $prog = $det.progresso
    Verificar ((Perto ([double]$prog.total) 15) -and (Perto ([double]$prog.produzido) 4) -and (Perto ([double]$prog.em_producao) 5) -and (Perto ([double]$prog.pendente) 6)) "progresso do mapa A divergente: total=$($prog.total) prod=$($prog.produzido) em=$($prog.em_producao) pend=$($prog.pendente)"
    Verificar (@($det.itens).Count -eq 3) "itens do detalhe do mapa A deveriam ser 3, veio $(@($det.itens).Count)"
    $mi = @($det.itens)
    Verificar ($mi[0].id -eq $ItemMapaA1 -and $mi[0].produto_id -eq $ProdutoId -and $mi[0].status -eq 'EM_PRODUCAO') 'item 1 do mapa A divergente'
    Verificar ($mi[0].status_desc -match '^Em produ..o$' -and -not [string]::IsNullOrEmpty($mi[0].codigo) -and -not [string]::IsNullOrEmpty($mi[0].descricao)) 'descricao/codigo do item 1 do mapa A vazios'
    Verificar ((Perto ([double]$mi[0].quantidade) 10) -and $mi[0].taloes -eq 2 -and $mi[0].concluidos -eq 1 -and (Perto ([double]$mi[0].produzido) 4)) 'quantidades do item 1 do mapa A divergentes'
    Verificar ($mi[1].id -eq $ItemMapaA2 -and $mi[1].status -eq 'PENDENTE' -and $mi[1].status_desc -eq 'Pendente' -and (Perto ([double]$mi[1].quantidade) 5) -and $mi[1].taloes -eq 1 -and $mi[1].concluidos -eq 0 -and (Perto ([double]$mi[1].produzido) 0)) 'item 2 do mapa A divergente'
    Verificar ($mi[2].id -eq $ItemMapaA3 -and $mi[2].status -eq 'CANCELADO' -and $mi[2].status_desc -eq 'Cancelado' -and (Perto ([double]$mi[2].quantidade) 100) -and $mi[2].taloes -eq 0) 'item 3 (cancelado) do mapa A divergente'
    Write-Host 'Producao mapas: filtros, paginacao, progresso 15/4/5/6 e itens OK'

    $taloes = GetJson "/api/producao/mapas/$MapaA/taloes"
    Verificar (@($taloes).Count -eq 4) "taloes do mapa A deveriam ser 4, veio $(@($taloes).Count)"
    $tl = @($taloes)
    Verificar ($tl[0].id -eq $Talao1 -and $tl[0].numero -eq $TalaoNum1 -and $tl[0].sequencia -eq 1) 'talao 1 (cabecalho) divergente'
    Verificar ((Perto ([double]$tl[0].quantidade) 4) -and $tl[0].codigo_barras -eq "F2B$Stamp-1" -and $tl[0].data_geracao -eq '2031-06-10T10:00:00') 'talao 1 (quantidade/codigo/data) divergente'
    Verificar ($tl[0].qtd_impressoes -eq 2 -and $tl[0].status -eq 'CONCLUIDO' -and $tl[0].status_desc -match '^Conclu.do$') 'talao 1 (impressoes/status) divergente'
    Verificar (-not [string]::IsNullOrEmpty($tl[0].produto) -and $tl[0].mapa_numero -eq $MapaANum -and $tl[0].pedido_numero -eq $PvBNum -and $tl[0].cliente -eq '(sem cliente)' -and $tl[0].data_prevista -eq '2031-06-20') 'talao 1 (produto/mapa/pedido/cliente/prevista) divergente'
    Verificar ($tl[1].id -eq $Talao2 -and $tl[1].status -eq 'EM_PRODUCAO' -and $tl[1].status_desc -match '^Em produ..o$' -and (Perto ([double]$tl[1].quantidade) 3)) 'talao 2 divergente'
    Verificar ($tl[2].id -eq $Talao3 -and $tl[2].status -eq 'CANCELADO' -and (Perto ([double]$tl[2].quantidade) 2)) 'talao 3 divergente'
    Verificar ($tl[3].id -eq $Talao4 -and $tl[3].status -eq 'GERADO' -and $tl[3].status_desc -eq 'Gerado' -and (Perto ([double]$tl[3].quantidade) 2)) 'talao 4 divergente'
    $taloes = GetJson "/api/producao/mapas/$MapaA/taloes?status=CANCELADO"
    Verificar (@($taloes).Count -eq 1 -and @($taloes)[0].id -eq $Talao3) 'filtro status=CANCELADO dos taloes falhou'
    $talPag = GetJson "/api/producao/mapas/$MapaA/taloes?pagina=2&por_pagina=2"
    Verificar ($talPag.total -eq 4 -and @($talPag.itens).Count -eq 2 -and $talPag.total_paginas -eq 2 -and @($talPag.itens)[0].id -eq $Talao3) 'paginacao dos taloes falhou'
    Write-Host 'Producao taloes: lista, produtos, status, filtro e paginacao OK'

    EsperarErro 'GET' '/api/producao/mapas?status=XPTO' '' 400 'Status de mapa'
    EsperarErro 'GET' '/api/producao/mapas?de=2031-02-30' '' 400 'Data inicial'
    EsperarErro 'GET' '/api/producao/mapas/abc' '' 400 'Mapa inv'
    EsperarErro 'GET' '/api/producao/mapas/99999999' '' 404 'Mapa de produ'
    EsperarErro 'GET' "/api/producao/mapas/$MapaX" '' 404 'Mapa de produ'
    EsperarErro 'GET' "/api/producao/mapas/$MapaX/taloes" '' 404 'Mapa de produ'
    EsperarErro 'GET' '/api/producao/mapas/99999999/taloes' '' 404 'Mapa de produ'
    EsperarErro 'GET' '/api/producao/mapas/abc/taloes' '' 400 'Mapa inv'
    EsperarErro 'GET' "/api/producao/mapas/$MapaA/taloes?status=PENDENTE" '' 400 'Status de tal'
    Write-Host 'Producao validacoes 400/404 e isolamento da empresa 2 OK'

    # ========================================================
    # 13) Notas de saida: lista, filtros, detalhe e itens
    # ========================================================
    $nss = GetJson '/api/notas/saida?de=2031-06-10&ate=2031-06-11'
    Verificar (@($nss).Count -eq 2) "notas saida 10..11 deveriam ser 2, veio $(@($nss).Count): $($nss | ConvertTo-Json -Compress)"
    $ns0 = @($nss)[0]; $ns1 = @($nss)[1]
    Verificar ($ns0.id -eq $NsB -and $ns1.id -eq $NsA) "ordem das notas de saida inesperada: $($ns0.id), $($ns1.id)"
    Verificar ($ns0.numero -eq $NsBNum -and $ns0.serie -eq '1' -and $ns0.modelo -eq '55' -and $ns0.data_saida -eq '2031-06-11') 'campos da NotaSaida B divergentes'
    Verificar ((Perto ([double]$ns0.valor_total) 20) -and $ns0.status -eq 'A' -and $ns0.status_desc -eq 'Aberta' -and $ns0.chave_acesso -eq '' -and $ns0.cliente -eq '(sem cliente)') 'status/cliente/valor da NotaSaida B divergentes'
    Verificar ($ns1.numero -eq $NsANum -and $ns1.data_saida -eq '2031-06-10' -and (Perto ([double]$ns1.valor_total) 105)) 'campos da NotaSaida A divergentes'
    Verificar ($ns1.status -eq 'P' -and $ns1.status_desc -eq 'Faturada' -and $ns1.chave_acesso -eq $ChaveA) 'status/chave da NotaSaida A divergentes'
    Verificar (-not [string]::IsNullOrEmpty($ns1.cliente) -and $ns1.cliente -ne '(sem cliente)') "cliente da NotaSaida A: $($ns1.cliente)"

    $nss = GetJson '/api/notas/saida?status=P&de=2031-06-10&ate=2031-06-11'
    Verificar (@($nss).Count -eq 1 -and @($nss)[0].id -eq $NsA) 'filtro status=P das notas de saida falhou'
    $nss = GetJson '/api/notas/saida?de=2031-06-10&ate=2031-06-10'
    Verificar (@($nss).Count -eq 1 -and @($nss)[0].id -eq $NsA) 'filtro de/ate dia 10 das notas de saida falhou'
    $nss = GetJson '/api/notas/saida?de=11%2F06%2F2031&ate=11%2F06%2F2031'
    Verificar (@($nss).Count -eq 1 -and @($nss)[0].id -eq $NsB) 'filtro DD/MM das notas de saida falhou'
    $nsPag = GetJson '/api/notas/saida?de=2031-06-10&ate=2031-06-11&pagina=2&por_pagina=1'
    Verificar ($nsPag.total -eq 2 -and @($nsPag.itens).Count -eq 1 -and $nsPag.total_paginas -eq 2 -and @($nsPag.itens)[0].id -eq $NsA) 'paginacao das notas de saida falhou'

    $r = Chamada 'GET' "/api/notas/saida/$NsA" '' $Token
    Verificar ($r.Status -eq 200) "detalhe NotaSaida A falhou: $($r.Status) $($r.Body)"
    Verificar ($r.Body -notmatch 'f2-saida\.xml') 'caminho do XML vazou no detalhe da nota de saida'
    Verificar ($r.Body -notmatch 'xml_arquivo') 'campo xml_arquivo vazou no detalhe da nota de saida'
    $det = $r.Body | ConvertFrom-Json
    Verificar ($det.id -eq $NsA -and $det.numero -eq $NsANum -and $det.serie -eq '1' -and $det.modelo -eq '55') 'cabecalho da NotaSaida A divergente'
    Verificar ($det.chave_acesso -eq $ChaveA -and $det.protocolo -eq "F2P$($Stamp.Substring(8))A" -and $det.natureza_operacao -eq 'VENDA' -and $det.cfop -eq '5102') 'chave/protocolo/natureza/cfop da NotaSaida A divergentes'
    Verificar ($det.data_emissao -eq '2031-06-10' -and $det.data_saida -eq '2031-06-10') 'datas da NotaSaida A divergentes'
    Verificar ((Perto ([double]$det.valor_produtos) 100) -and (Perto ([double]$det.valor_frete) 5) -and (Perto ([double]$det.valor_seguro) 1) -and (Perto ([double]$det.valor_outras) 2) -and (Perto ([double]$det.valor_desconto) 3) -and (Perto ([double]$det.valor_icms) 10) -and (Perto ([double]$det.valor_total) 105)) 'valores da NotaSaida A divergentes'
    Verificar ($det.status -eq 'P' -and $det.status_desc -eq 'Faturada' -and $det.cliente_id -eq $ClienteId -and $det.pedido_venda_id -eq $PvB) 'status/cliente/pedido da NotaSaida A divergentes'
    Verificar ($det.transportadora -eq 'Transp F2' -and (Perto ([double]$det.peso_bruto) 10) -and (Perto ([double]$det.peso_liquido) 9) -and $det.modalidade_frete -eq '0') 'transporte da NotaSaida A divergente'
    Verificar ($det.observacoes -match 'Obs F2 S A' -and $det.motivo_cancelamento -eq '' -and $det.tem_xml -eq $true) 'observacoes/tem_xml da NotaSaida A divergentes'
    Verificar (@($det.itens).Count -eq 2) "NotaSaida A deveria ter 2 itens, veio $(@($det.itens).Count)"
    $it = @($det.itens)
    Verificar ($it[0].id -eq $NsItem1 -and $it[0].produto_id -eq $ProdutoId -and -not [string]::IsNullOrEmpty($it[0].codigo) -and $it[0].descricao -eq 'Item F2 S1' -and $it[0].unidade -eq 'UN') 'item 1 da NotaSaida A divergente'
    Verificar ((Perto ([double]$it[0].quantidade) 2) -and (Perto ([double]$it[0].valor_unitario) 50) -and (Perto ([double]$it[0].desconto) 0) -and (Perto ([double]$it[0].total) 100) -and (Perto ([double]$it[0].saldo_apos) 8)) 'valores do item 1 da NotaSaida A divergentes'
    Verificar ($it[0].cfop -eq '5102' -and $it[0].aviso -eq '') 'cfop/aviso do item 1 da NotaSaida A divergentes'
    Verificar ($it[1].id -eq $NsItem2 -and $it[1].produto_id -eq 0 -and $it[1].codigo -eq '' -and $it[1].descricao -eq 'Item F2 S2 sem produto' -and (Perto ([double]$it[1].total) 10) -and (Perto ([double]$it[1].saldo_apos) 0) -and $it[1].aviso -eq 'sem produto') 'item 2 (sem produto) da NotaSaida A divergente'

    $detB = GetJson "/api/notas/saida/$NsB"
    Verificar ($detB.cliente -eq '(sem cliente)' -and $detB.status_desc -eq 'Aberta' -and $detB.tem_xml -eq $false -and @($detB.itens).Count -eq 0) 'detalhe da NotaSaida B divergente'
    Write-Host 'Notas de saida: lista, filtros, itens, totais, tem_xml e ausencia do XML OK'

    EsperarErro 'GET' '/api/notas/saida?status=X' '' 400 'Status de nota'
    EsperarErro 'GET' '/api/notas/saida?de=2031-02-30' '' 400 'Data inicial'
    EsperarErro 'GET' '/api/notas/saida/abc' '' 400 'Nota de sa'
    EsperarErro 'GET' '/api/notas/saida/99999999' '' 404 'encontrada'
    EsperarErro 'GET' "/api/notas/saida/$NsX" '' 404 'encontrada'
    Write-Host 'Notas de saida: validacoes 400/404 e isolamento da empresa 2 OK'

    # ========================================================
    # 14) Notas de entrada: lista, filtros, detalhe e itens
    # ========================================================
    $nes = GetJson '/api/notas/entrada?de=2031-06-10&ate=2031-06-11'
    Verificar (@($nes).Count -eq 2) "notas entrada 10..11 deveriam ser 2, veio $(@($nes).Count): $($nes | ConvertTo-Json -Compress)"
    $ne0 = @($nes)[0]; $ne1 = @($nes)[1]
    Verificar ($ne0.id -eq $NeB -and $ne1.id -eq $NeA) "ordem das notas de entrada inesperada: $($ne0.id), $($ne1.id)"
    Verificar ($ne0.numero -eq $NeBNum -and $ne0.serie -eq '1' -and $ne0.modelo -eq '55' -and $ne0.tipo_documento -eq '55' -and $ne0.provedor -eq 'NACIONAL' -and $ne0.data_entrada -eq '2031-06-11') 'campos da NotaEntrada B divergentes'
    Verificar ((Perto ([double]$ne0.valor_total) 10) -and $ne0.status -eq 'A' -and $ne0.status_desc -eq 'Aberta' -and $ne0.chave_acesso -eq '' -and $ne0.fornecedor -eq '(sem fornecedor)') 'status/fornecedor/valor da NotaEntrada B divergentes'
    Verificar ($ne1.numero -eq $NeANum -and $ne1.tipo_documento -eq 'RPS' -and $ne1.provedor -eq 'BETA' -and $ne1.data_entrada -eq '2031-06-10' -and (Perto ([double]$ne1.valor_total) 81)) 'campos da NotaEntrada A divergentes'
    Verificar ($ne1.status -eq 'P' -and $ne1.status_desc -eq 'Processada' -and $ne1.chave_acesso -eq $ChaveB -and $ne1.fornecedor -eq '(sem fornecedor)') 'status/chave/fornecedor da NotaEntrada A divergentes'

    $nes = GetJson '/api/notas/entrada?status=P&de=2031-06-10&ate=2031-06-11'
    Verificar (@($nes).Count -eq 1 -and @($nes)[0].id -eq $NeA) 'filtro status=P das notas de entrada falhou'
    $nes = GetJson '/api/notas/entrada?de=2031-06-10&ate=2031-06-10'
    Verificar (@($nes).Count -eq 1 -and @($nes)[0].id -eq $NeA) 'filtro de/ate dia 10 das notas de entrada falhou'
    $nes = GetJson '/api/notas/entrada?de=11%2F06%2F2031&ate=11%2F06%2F2031'
    Verificar (@($nes).Count -eq 1 -and @($nes)[0].id -eq $NeB) 'filtro DD/MM das notas de entrada falhou'
    $nePag = GetJson '/api/notas/entrada?de=2031-06-10&ate=2031-06-11&pagina=2&por_pagina=1'
    Verificar ($nePag.total -eq 2 -and @($nePag.itens).Count -eq 1 -and $nePag.total_paginas -eq 2 -and @($nePag.itens)[0].id -eq $NeA) 'paginacao das notas de entrada falhou'

    $r = Chamada 'GET' "/api/notas/entrada/$NeA" '' $Token
    Verificar ($r.Status -eq 200) "detalhe NotaEntrada A falhou: $($r.Status) $($r.Body)"
    Verificar ($r.Body -notmatch 'f2-entrada\.xml') 'caminho do XML vazou no detalhe da nota de entrada'
    Verificar ($r.Body -notmatch 'xml_arquivo') 'campo xml_arquivo vazou no detalhe da nota de entrada'
    $det = $r.Body | ConvertFrom-Json
    Verificar ($det.id -eq $NeA -and $det.numero -eq $NeANum -and $det.serie -eq '1' -and $det.modelo -eq '55' -and $det.tipo_documento -eq 'RPS' -and $det.provedor -eq 'BETA') 'cabecalho da NotaEntrada A divergente'
    Verificar ($det.chave_acesso -eq $ChaveB -and $det.data_emissao -eq '2031-06-10' -and $det.data_entrada -eq '2031-06-10' -and $det.natureza_operacao -eq 'COMPRA' -and $det.cfop -eq '1102') 'chave/datas/natureza/cfop da NotaEntrada A divergentes'
    Verificar ((Perto ([double]$det.valor_produtos) 80) -and (Perto ([double]$det.valor_frete) 2) -and (Perto ([double]$det.valor_seguro) 1) -and (Perto ([double]$det.valor_desconto) 3) -and (Perto ([double]$det.valor_outras) 0)) 'valores parciais da NotaEntrada A divergentes'
    Verificar ((Perto ([double]$det.valor_icms) 5) -and (Perto ([double]$det.valor_ipi) 1) -and (Perto ([double]$det.valor_pis) 0.5) -and (Perto ([double]$det.valor_cofins) 1) -and (Perto ([double]$det.valor_total) 81)) 'impostos/total da NotaEntrada A divergentes'
    Verificar ($det.status -eq 'P' -and $det.status_desc -eq 'Processada' -and $det.fornecedor -eq '(sem fornecedor)' -and $det.fornecedor_id -eq 0) 'status/fornecedor da NotaEntrada A divergentes'
    Verificar ($det.condicao_pagamento_id -eq 0 -and $det.forma_pagamento_id -eq 0 -and $det.observacoes -match 'Obs F2 E A' -and $det.tem_xml -eq $true) 'pagamento/observacoes/tem_xml da NotaEntrada A divergentes'
    Verificar (@($det.itens).Count -eq 2) "NotaEntrada A deveria ter 2 itens, veio $(@($det.itens).Count)"
    $it = @($det.itens)
    Verificar ($it[0].id -eq $NeItem1 -and $it[0].produto_id -eq $ProdutoId -and $it[0].material_id -eq 0 -and -not [string]::IsNullOrEmpty($it[0].codigo) -and $it[0].descricao -eq 'Item F2 E1') 'item 1 da NotaEntrada A divergente'
    Verificar ((Perto ([double]$it[0].quantidade) 4) -and (Perto ([double]$it[0].valor_unitario) 20) -and (Perto ([double]$it[0].desconto) 5) -and (Perto ([double]$it[0].total) 75)) 'valores do item 1 da NotaEntrada A divergentes'
    Verificar ($it[0].cfop -eq '1102' -and $it[0].ncm -eq '12345678' -and $it[0].aviso -eq '') 'cfop/ncm/aviso do item 1 da NotaEntrada A divergentes'
    Verificar ($it[0].tipo -eq 'PRODUTO' -and $it[0].codigo_servico -eq '' -and $it[0].municipio_id -eq 0 -and $it[0].municipio_ibge -eq '' -and (Perto ([double]$it[0].aliquota_iss) 0) -and (Perto ([double]$it[0].valor_iss) 0)) 'campos de servico do item 1 (PRODUTO) da NotaEntrada A divergentes'
    Verificar ($it[1].id -eq $NeItem2 -and $it[1].produto_id -eq 0 -and $it[1].material_id -eq 0 -and $it[1].codigo -eq '' -and $it[1].descricao -eq 'Item F2 E2 sem produto' -and (Perto ([double]$it[1].total) 10) -and $it[1].ncm -eq '87654321' -and $it[1].aviso -eq 'sem produto') 'item 2 (sem produto) da NotaEntrada A divergente'
    Verificar ($it[1].tipo -eq 'SERVICO' -and $it[1].codigo_servico -eq '01.07' -and $it[1].municipio_id -eq 0 -and $it[1].municipio_ibge -eq '4106902' -and (Perto ([double]$it[1].aliquota_iss) 2) -and (Perto ([double]$it[1].valor_iss) 0.2)) 'campos de servico do item 2 (SERVICO) da NotaEntrada A divergentes'

    $detB = GetJson "/api/notas/entrada/$NeB"
    Verificar ($detB.fornecedor -eq '(sem fornecedor)' -and $detB.tipo_documento -eq '55' -and $detB.provedor -eq 'NACIONAL' -and $detB.status_desc -eq 'Aberta' -and $detB.tem_xml -eq $false -and @($detB.itens).Count -eq 0) 'detalhe da NotaEntrada B divergente'
    Write-Host 'Notas de entrada: lista, filtros, itens, totais/desconto, campos de servico, tem_xml e ausencia do XML OK'

    EsperarErro 'GET' '/api/notas/entrada?status=Z' '' 400 'Status de nota'
    EsperarErro 'GET' '/api/notas/entrada?de=2031-02-30' '' 400 'Data inicial'
    EsperarErro 'GET' '/api/notas/entrada/abc' '' 400 'Nota de entrada'
    EsperarErro 'GET' '/api/notas/entrada/99999999' '' 404 'encontrada'
    EsperarErro 'GET' "/api/notas/entrada/$NeX" '' 404 'encontrada'
    Write-Host 'Notas de entrada: validacoes 400/404 e isolamento da empresa 2 OK'

    # ========================================================
    # 15) Notas de servico (NFS-e): lista, filtros e detalhe
    # ========================================================
    $servs = GetJson '/api/notas/servico?de=2031-06-10&ate=2031-06-11'
    Verificar (@($servs).Count -eq 2) "notas servico 10..11 deveriam ser 2, veio $(@($servs).Count): $($servs | ConvertTo-Json -Compress)"
    $sv0 = @($servs)[0]; $sv1 = @($servs)[1]
    Verificar ($sv0.id -eq $NssB -and $sv1.id -eq $NssA) "ordem das notas de servico inesperada: $($sv0.id), $($sv1.id)"
    Verificar ($sv0.numero -eq $NssNumB -and $sv0.serie -eq 'F2' -and $sv0.data_emissao -eq '2031-06-11T09:00:00' -and $sv0.data_competencia -eq '2031-06-01') 'campos da NotaServico B divergentes'
    Verificar ($sv0.pessoa_id -eq 0 -and $sv0.pessoa -eq '' -and (Perto ([double]$sv0.valor_servico) 50) -and $sv0.situacao -eq 'VALIDADA' -and $sv0.chave_nfse -eq '' -and $sv0.provedor -eq 'NACIONAL') 'pessoa/valor/situacao da NotaServico B divergentes'
    Verificar ($sv1.numero -eq $NssNumA -and $sv1.serie -eq 'F2' -and $sv1.data_emissao -eq '2031-06-10T14:30:45' -and $sv1.data_competencia -eq '2031-06-01') 'campos da NotaServico A divergentes'
    Verificar ($sv1.pessoa_id -eq 0 -and $sv1.pessoa -eq '' -and (Perto ([double]$sv1.valor_servico) 200) -and $sv1.situacao -eq 'GERADA' -and $sv1.chave_nfse -eq $ChaveA -and $sv1.descricao_servico -match 'Servico F2 A') 'pessoa/valor/situacao/chave da NotaServico A divergentes'

    $servs = GetJson '/api/notas/servico?situacao=GERADA&de=2031-06-10&ate=2031-06-11'
    Verificar (@($servs).Count -eq 1 -and @($servs)[0].id -eq $NssA) 'filtro situacao=GERADA falhou'
    $servs = GetJson '/api/notas/servico?situacao=VALIDADA&de=2031-06-10&ate=2031-06-11'
    Verificar (@($servs).Count -eq 1 -and @($servs)[0].id -eq $NssB) 'filtro situacao=VALIDADA falhou'
    $servs = GetJson '/api/notas/servico?de=2031-06-10&ate=2031-06-10'
    Verificar (@($servs).Count -eq 1 -and @($servs)[0].id -eq $NssA) 'filtro de/ate dia 10 das notas de servico falhou'
    $servs = GetJson '/api/notas/servico?de=11%2F06%2F2031&ate=11%2F06%2F2031'
    Verificar (@($servs).Count -eq 1 -and @($servs)[0].id -eq $NssB) 'filtro DD/MM das notas de servico falhou'
    $svPag = GetJson '/api/notas/servico?de=2031-06-10&ate=2031-06-11&pagina=2&por_pagina=1'
    Verificar ($svPag.total -eq 2 -and @($svPag.itens).Count -eq 1 -and $svPag.total_paginas -eq 2 -and @($svPag.itens)[0].id -eq $NssA) 'paginacao das notas de servico falhou'

    $r = Chamada 'GET' "/api/notas/servico/$NssA" '' $Token
    Verificar ($r.Status -eq 200) "detalhe NotaServico A falhou: $($r.Status) $($r.Body)"
    Verificar ($r.Body -notmatch 'f2-nfse\.xml') 'caminho do XML vazou no detalhe da nota de servico'
    Verificar ($r.Body -notmatch 'xml_arquivo') 'campo xml_arquivo vazou no detalhe da nota de servico'
    $det = $r.Body | ConvertFrom-Json
    Verificar ($det.id -eq $NssA -and $det.numero -eq $NssNumA -and $det.serie -eq 'F2' -and $det.data_emissao -eq '2031-06-10T14:30:45' -and $det.data_competencia -eq '2031-06-01') 'cabecalho/datas da NotaServico A divergentes'
    Verificar ($det.pessoa_id -eq 0 -and $det.pessoa -eq '' -and $det.municipio_ibge -eq '3550308' -and $det.uf -eq 'SP' -and $det.inscricao_municipal -eq '12345' -and $det.codigo_servico -eq '14.01') 'pessoa/municipio/uf/codigo da NotaServico A divergentes'
    Verificar ($det.descricao_servico -match 'Servico F2 A' -and (Perto ([double]$det.valor_servico) 200) -and (Perto ([double]$det.desconto) 10) -and (Perto ([double]$det.aliquota_iss) 5) -and (Perto ([double]$det.valor_iss) 9.5)) 'valores da NotaServico A divergentes'
    Verificar ($det.tipo_retencao_iss -eq '1' -and (Perto ([double]$det.valor_ret_pis) 1.2) -and (Perto ([double]$det.valor_ret_cofins) 2.3) -and (Perto ([double]$det.valor_ret_inss) 3.4)) 'retencoes da NotaServico A divergentes'
    Verificar ($det.provedor -eq 'NACIONAL' -and $det.id_dps -eq $DpsA -and $det.chave_nfse -eq $ChaveA -and $det.protocolo -eq "F2P$($Stamp.Substring(8))A") 'provedor/dps/chave/protocolo da NotaServico A divergentes'
    Verificar ($det.situacao -eq 'GERADA' -and $det.observacao -match 'Obs F2 Nss A' -and $det.tem_xml -eq $true -and $det.data_criacao -eq '2031-06-10T14:31:00') 'situacao/observacao/tem_xml/data_criacao da NotaServico A divergentes'

    $detB = GetJson "/api/notas/servico/$NssB"
    Verificar ($detB.situacao -eq 'VALIDADA' -and $detB.tem_xml -eq $false -and (Perto ([double]$detB.valor_servico) 50) -and $detB.pessoa -eq '' -and $detB.chave_nfse -eq '' -and $detB.protocolo -eq '') 'detalhe da NotaServico B divergente'
    Write-Host 'Notas de servico: lista, filtros, paginacao, retencoes, tem_xml e ausencia do XML OK'

    EsperarErro 'GET' '/api/notas/servico?situacao=XPTO' '' 400 'Situa'
    EsperarErro 'GET' '/api/notas/servico?de=2031-02-30' '' 400 'Data inicial'
    EsperarErro 'GET' '/api/notas/servico/abc' '' 400 'Nota de servi'
    EsperarErro 'GET' '/api/notas/servico/99999999' '' 404 'encontrada'
    EsperarErro 'GET' "/api/notas/servico/$NssX" '' 404 'encontrada'
    Write-Host 'Notas de servico: validacoes 400/404 e isolamento da empresa 2 OK'

    Write-Host 'API-F2 CONCLUIDO: caixa, PDV, producao e notas (saida/entrada/servico) com filtros, paginacao, isolamento e 401/400/404.'
    exit 0
} catch {
    Write-Host "API-F2 FALHOU: $($_.Exception.Message)"
    Write-Host "STACK: $($_.ScriptStackTrace)"
    exit 1
} finally {
    $limpeza = @()
    foreach ($id in @($Talao1, $Talao2, $Talao3, $Talao4)) { if ($id -gt 0) { $limpeza += "DELETE FROM TALAO WHERE ID = $id;" } }
    foreach ($id in @($ItemMapaA1, $ItemMapaA2, $ItemMapaA3)) { if ($id -gt 0) { $limpeza += "DELETE FROM MAPA_PRODUCAO_ITEM WHERE ID = $id;" } }
    foreach ($id in @($MapaA, $MapaB, $MapaX)) { if ($id -gt 0) { $limpeza += "DELETE FROM MAPA_PRODUCAO WHERE ID = $id;" } }
    foreach ($id in @($NsItem1, $NsItem2)) { if ($id -gt 0) { $limpeza += "DELETE FROM NOTA_SAIDA_ITEM WHERE ID = $id;" } }
    foreach ($id in @($NsA, $NsB, $NsX)) { if ($id -gt 0) { $limpeza += "DELETE FROM NOTA_SAIDA WHERE ID = $id;" } }
    foreach ($id in @($NeItem1, $NeItem2)) { if ($id -gt 0) { $limpeza += "DELETE FROM NOTA_ENTRADA_ITEM WHERE ID = $id;" } }
    foreach ($id in @($NeA, $NeB, $NeX)) { if ($id -gt 0) { $limpeza += "DELETE FROM NOTA_ENTRADA WHERE ID = $id;" } }
    foreach ($id in @($NssA, $NssB, $NssX)) { if ($id -gt 0) { $limpeza += "DELETE FROM NOTA_SAIDA_SERVICO WHERE ID = $id;" } }
    foreach ($id in @($MovE, $MovV, $MovS, $MovV2, $MovX)) { if ($id -gt 0) { $limpeza += "DELETE FROM MOVIMENTO_CAIXA WHERE ID = $id;" } }
    foreach ($id in @($ItemPvA1, $ItemPvA2, $ItemPvB1, $ItemPvB2)) { if ($id -gt 0) { $limpeza += "DELETE FROM ITEM_PEDIDO WHERE ID = $id;" } }
    foreach ($id in @($PvA, $PvB, $PvC, $PvZ, $PvX)) { if ($id -gt 0) { $limpeza += "DELETE FROM PEDIDO_VENDA WHERE ID = $id;" } }
    foreach ($id in @($CaixaA, $CaixaF, $CaixaX)) { if ($id -gt 0) { $limpeza += "DELETE FROM CAIXA WHERE ID = $id;" } }
    if ($limpeza.Count -gt 0) {
        $limpeza += 'COMMIT;'
        $null = Sql $limpeza
    }
}

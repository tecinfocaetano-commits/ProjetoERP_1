# ============================================================
# ERP 2026 - E2E de UI da Central de Relatorios (F7)
#
# Abre o app (login admin/admin123), abre Relatorios > Central de
# Relatorios pelo menu, confere os 7 relatorios e a matriz de
# filtros (periodo/status habilitados por relatorio), valida o
# aviso de periodo invertido, gera o relatorio de Produtos com
# filtro por um produto temporario, exporta CSV e XLSX pelo
# SaveDialog e confere o conteudo dos arquivos. Fecha a tela pelo
# botao Fechar e limpa produto/arquivos temporarios.
#
# Uso:
#   powershell -NoProfile -ExecutionPolicy Bypass -File Scripts\testes\relatorios_ui.ps1
# Esperado: RELATORIOS-UI CONCLUIDO
# ============================================================
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\fase5lib.ps1"

$raiz  = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$exe   = Join-Path $raiz 'Desktop\bin\ERP2026.exe'
$isql  = 'C:\Program Files\Firebird\Firebird_5_0\isql.exe'
$banco = Join-Path $raiz 'Banco\dados.fdb'

if (-not (Test-Path $exe)) { throw "Desktop\bin\ERP2026.exe nao existe (rode build_desktop.bat)" }
if (-not (Test-Path $isql)) { throw "isql nao encontrado em $isql" }

if (-not ('ERPRel' -as [type])) {
Add-Type @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public class ERPRel {
  [DllImport("user32.dll")] public static extern bool IsWindowEnabled(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetMenu(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetSubMenu(IntPtr h, int nPos);
  [DllImport("user32.dll")] public static extern int GetMenuItemCount(IntPtr h);
  [DllImport("user32.dll")] public static extern int GetMenuItemID(IntPtr h, int nPos);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)]
  public static extern int GetMenuString(IntPtr h, uint uItem, StringBuilder s, int nMaxCount, uint uFlag);
}
'@
}

$script:falhas = 0

function Ok([string]$msg) { Write-Host "   OK: $msg" }
function Assert([bool]$cond, [string]$msg) { if (-not $cond) { throw $msg } }
function AssertIgual($atual, $esperado, [string]$msg) {
  if ("$atual" -ne "$esperado") { throw "$msg (esperado '$esperado', veio '$atual')" }
}

function Fold([string]$s) {
  if (-not $s) { return '' }
  $n = $s.Replace('&', '').Normalize([Text.NormalizationForm]::FormD)
  $sb = New-Object Text.StringBuilder
  foreach ($ch in $n.ToCharArray()) {
    if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -ne
        [Globalization.UnicodeCategory]::NonSpacingMark) { [void]$sb.Append($ch) }
  }
  return ($sb.ToString().Normalize([Text.NormalizationForm]::FormC)).ToLowerInvariant().Trim()
}

function Add-MenuRows([IntPtr]$h, $rows) {
  $n = [ERPRel]::GetMenuItemCount($h)
  for ($i = 0; $i -lt $n; $i++) {
    $sub = [ERPRel]::GetSubMenu($h, $i)
    if ($sub -ne [IntPtr]::Zero) {
      Add-MenuRows $sub $rows
    } else {
      $sb = New-Object Text.StringBuilder 256
      [void][ERPRel]::GetMenuString($h, [uint32]$i, $sb, 256, 0x400)  # MF_BYPOSITION
      [void]$rows.Add([pscustomobject]@{ Text = $sb.ToString(); Id = [ERPRel]::GetMenuItemID($h, $i) })
    }
  }
}

function Get-MenuItemId([IntPtr]$hMain, [string]$captionFolded) {
  $hMenu = [ERPRel]::GetMenu($hMain)
  if ($hMenu -eq [IntPtr]::Zero) { throw 'janela principal sem menu' }
  $rows = New-Object System.Collections.ArrayList
  Add-MenuRows $hMenu $rows
  foreach ($r in $rows) {
    if ((Fold $r.Text) -eq $captionFolded) { return $r.Id }
  }
  $nomes = ($rows | ForEach-Object { Fold $_.Text }) -join ' | '
  throw "item de menu nao encontrado: '$captionFolded'. itens: $nomes"
}

function Get-ComboInfo([IntPtr]$hCombo) {
  $qtd = [int][ERPUI]::SendMessage($hCombo, 0x0146, [IntPtr]::Zero, [IntPtr]::Zero)  # CB_GETCOUNT
  $sel = [int][ERPUI]::SendMessage($hCombo, 0x0147, [IntPtr]::Zero, [IntPtr]::Zero)  # CB_GETCURSEL
  $itens = @()
  for ($i = 0; $i -lt $qtd; $i++) {
    $sb = New-Object System.Text.StringBuilder 256
    [void][ERPUI]::SendMessage($hCombo, 0x0148, [IntPtr]$i, $sb)                    # CB_GETLBTEXT
    $itens += $sb.ToString()
  }
  return [pscustomobject]@{ Qtd = $qtd; Sel = $sel; Itens = $itens }
}

function Get-Botao([IntPtr]$hForm, [string]$nome) {
  # TBitBtn do LCL nao expoe o caption em GetWindowText; os botoes da
  # Central tem larguras distintas no .lfm (30 de altura), entao usamos
  # a geometria (mesma ideia do botao de menu da Fase 6).
  $larguras = @{
    'Gerar'        = 136
    'Atualizar'    = 110
    'Abrir Mapa'   = 200
    'Exportar CSV' = 140
    'Exportar Excel' = 160
    'Fechar'       = 90
  }
  if (-not $larguras.ContainsKey($nome)) { throw "botao desconhecido: $nome" }
  $fc = Get-FormControls $hForm
  $btns = @($fc.Buttons | ForEach-Object {
    [pscustomobject]@{ Hwnd = $_.Hwnd; W = ($_.X2 - $_.X); H = ($_.Y2 - $_.Y); X = $_.X; Y = $_.Y }
  })
  if ($btns.Count -eq 0) { throw 'formulario sem botoes' }
  $escala = $btns[0].H / 30.0
  if ($escala -le 0) { $escala = 1.0 }
  $alvoW = $larguras[$nome] * $escala
  $alvo = $btns | Sort-Object { [Math]::Abs($_.W - $alvoW) } | Select-Object -First 1
  if (-not $alvo -or ([Math]::Abs($alvo.W - $alvoW) -gt [Math]::Max(3, 2 * $escala))) {
    throw ("botao '$nome' (largura $($larguras[$nome])) nao encontrado. Botoes: " +
      (($btns | ForEach-Object { "$($_.W)x$($_.H)@$($_.X),$($_.Y)" }) -join ' | '))
  }
  return $alvo
}

function Clicar-Botao([IntPtr]$hForm, [string]$nome) {
  $b = Get-Botao $hForm $nome
  [ERPUI]::ClickHwnd($b.Hwnd) | Out-Null
}

function Tratar-DialogoApiOffline {
  # O app pergunta se deseja iniciar a API local quando a 9000 nao responde.
  # O E2E nao usa a API: responde "Nao" (nunca sobe/reinicia a API).
  $tratou = $false
  foreach ($d in @(Get-ERPDialogs)) {
    $t = ''
    try { $t = Get-DialogText $d.Hwnd } catch { }
    if ($t -match 'API REST' -and $t -match 'iniciar a API local') {
      $btns = @(Get-DialogButtons $d.Hwnd)
      $nao = $btns | Where-Object { ($_.Text -replace '&','') -match '^(Não|Nao|No|N)' } | Select-Object -First 1
      if ($nao) { [ERPUI]::ClickHwnd($nao.Hwnd) | Out-Null }
      else { [ERPUI]::PostMessage($d.Hwnd, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null }
      Start-Sleep -Milliseconds 500
      Ok 'aviso de API 9000 offline dispensado (resposta Nao; API nao iniciada)'
      $tratou = $true
    }
  }
  return $tratou
}

function Assert-SemDialogo([string]$onde) {
  for ($tent = 0; $tent -lt 3; $tent++) {
    $dlg = @(Get-ERPDialogs)
    if ($dlg.Count -eq 0) { return }
    $t = ''
    try { $t = Get-DialogText $dlg[0].Hwnd } catch { }
    if ($t -match 'API REST' -and $t -match 'iniciar a API local') {
      [void](Tratar-DialogoApiOffline)
      continue
    }
    throw "dialogo inesperado ($onde): $t"
  }
  if (@(Get-ERPDialogs).Count -gt 0) { throw "dialogo inesperado ($onde) nao fechou" }
}

function Esperar-SemDialogo([int]$timeoutMs = 4000) {
  $t0 = Get-Date
  while (((Get-Date) - $t0).TotalMilliseconds -lt $timeoutMs) {
    if (@(Get-ERPDialogs).Count -eq 0) { return $true }
    Start-Sleep -Milliseconds 200
  }
  return $false
}

function Esperar-DialogoTexto([string]$padrao, [int]$timeoutSec = 8) {
  $t0 = Get-Date
  $ultimo = ''
  while (((Get-Date) - $t0).TotalSeconds -lt $timeoutSec) {
    foreach ($d in @(Get-ERPDialogs)) {
      $t = ''
      try { $t = Get-DialogText $d.Hwnd } catch { }
      if ($t) { $ultimo = $t }
      if ($t -match $padrao) { return [pscustomobject]@{ Hwnd = $d.Hwnd; Texto = $t } }
    }
    Start-Sleep -Milliseconds 250
  }
  throw "dialogo esperado nao apareceu ($padrao). ultimo texto: $ultimo"
}

function Fechar-DialogoOk([IntPtr]$hDlg) {
  $btns = @(Get-DialogButtons $hDlg)
  $ok = $btns | Where-Object { ($_.Text -replace '&','') -match '^(OK|Sim|Yes|Continuar)' } | Select-Object -First 1
  if (-not $ok) { $ok = $btns | Sort-Object X | Select-Object -First 1 }
  if (-not $ok) { throw 'dialogo sem botao OK' }
  [ERPUI]::ClickHwnd($ok.Hwnd) | Out-Null
  Start-Sleep -Milliseconds 700
  if (-not (Esperar-SemDialogo 4000)) {
    $t = ''
    try { $t = Get-DialogText (@(Get-ERPDialogs)[0].Hwnd) } catch { }
    throw "dialogo nao fechou apos OK: $t"
  }
}

function Validar-CSV([string]$arquivo, [string]$codigo, [string]$descricao) {
  Assert (Test-Path $arquivo) "CSV nao foi criado: $arquivo"
  $b = [IO.File]::ReadAllBytes($arquivo)
  Assert ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) 'CSV sem BOM UTF-8'
  $utf8 = New-Object System.Text.UTF8Encoding($false, $true)
  $txt = $utf8.GetString($b, 3, $b.Length - 3)
  $cab = 'Código;Produto;Unid.;Preço de custo;Preço de venda;Estoque mínimo;Situação'
  if (-not $txt.StartsWith($cab + "`r`n")) {
    throw ("CSV sem cabecalho esperado. Inicio: " + $txt.Substring(0, [Math]::Min(140, $txt.Length)))
  }
  $descEsc = '"' + $descricao.Replace('"', '""') + '"'
  $linha = $codigo + ';' + $descEsc + ';UN;10,00;20,00;1,00;Ativo' + "`r`n"
  if (-not $txt.Contains($linha)) { throw "CSV sem a linha esperada do produto. Conteudo: $txt" }
  $qtdCrlf = ([regex]::Matches($txt, "`r`n")).Count
  AssertIgual $qtdCrlf 2 "quantidade de linhas CRLF no CSV (conteudo: $txt)"
  Ok "CSV conferido: BOM, cabecalho, aspas/; escapados, CRLF e 1 linha ($($b.Length) bytes)"
}

function Validar-XLSX([string]$arquivo, [string]$codigo, [string]$descricao) {
  Assert (Test-Path $arquivo) "XLSX nao foi criado: $arquivo"
  $b = [IO.File]::ReadAllBytes($arquivo)
  Assert ($b.Length -ge 4 -and $b[0] -eq 0x50 -and $b[1] -eq 0x4B) 'XLSX nao e um arquivo ZIP (assinatura PK)'
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $zip = [System.IO.Compression.ZipFile]::OpenRead($arquivo)
  try {
    $esperadas = @('[Content_Types].xml', '_rels/.rels', 'xl/workbook.xml',
      'xl/_rels/workbook.xml.rels', 'xl/styles.xml', 'xl/worksheets/sheet1.xml')
    $nomes = @($zip.Entries | ForEach-Object { $_.FullName })
    AssertIgual $nomes.Count 6 'partes do pacote XLSX'
    foreach ($n in $esperadas) {
      Assert ($nomes -contains $n) "XLSX sem a parte $n (tem: $($nomes -join ', '))"
    }
    function Ler-EntradaZip([string]$nome) {
      $e = $zip.Entries | Where-Object { $_.FullName -eq $nome } | Select-Object -First 1
      $sr = New-Object System.IO.StreamReader($e.Open(), [System.Text.Encoding]::UTF8)
      try { return $sr.ReadToEnd() } finally { $sr.Dispose() }
    }
    $wb = Ler-EntradaZip 'xl/workbook.xml'
    $sheet = Ler-EntradaZip 'xl/worksheets/sheet1.xml'
  } finally {
    $zip.Dispose()
  }
  Assert ($wb -match '<sheet name="Relatorio"') 'XLSX: workbook sem a planilha Relatorio'
  Assert ($sheet.Contains('<row r="1">') -and $sheet.Contains('<row r="2">')) 'XLSX: linhas 1/2 ausentes'
  Assert (-not $sheet.Contains('<row r="3">')) ("XLSX deveria ter cabecalho + 1 linha de dados. Sheet: $sheet")
  Assert ($sheet.Contains('state="frozen"')) 'XLSX: cabecalho nao esta congelado'
  foreach ($rot in @('Código', 'Preço de custo', 'Situação')) {
    Assert ($sheet.Contains($rot)) "XLSX sem cabecalho acentuado '$rot'"
  }
  $descXml = $descricao.Replace('&', '&amp;').Replace('"', '&quot;')
  Assert ($sheet.Contains($descXml)) "XLSX: descricao nao escapada como esperado: $descXml"
  Assert ($sheet.Contains($codigo)) 'XLSX: codigo do produto ausente'
  foreach ($v in @('<v>10</v>', '<v>20</v>', '<v>1</v>')) {
    Assert ($sheet.Contains($v)) "XLSX sem valor numerico $v"
  }
  Ok "XLSX conferido: PK/OpenXML, 6 partes, XML escapado, numeros nativos, cabecalho congelado e 1 linha ($($b.Length) bytes)"
}

# ---------------- preparo ----------------
$sufixo    = Get-Date -Format 'yyyyMMddHHmmss'
$codigo    = 'REL' + $sufixo
$descricao = 'PRODUTO E2E ' + $sufixo + '; "A" & CIA'
$desktop   = [Environment]::GetFolderPath('Desktop')

$arquivosAntes = @{}
Get-ChildItem $desktop -Filter 'relatorio_produtos_*' -File -ErrorAction SilentlyContinue |
  ForEach-Object { $arquivosAntes[$_.FullName.ToLowerInvariant()] = $true }
$arquivosCriados = New-Object System.Collections.ArrayList
$hForm = [IntPtr]::Zero

function Salvar-PorDialogo([IntPtr]$hForm, [string]$formato) {
  if ($formato -eq 'CSV') {
    Clicar-Botao $hForm 'Exportar CSV'
    $ext = 'csv'
  } else {
    Clicar-Botao $hForm 'Exportar Excel'
    $ext = 'xlsx'
  }
  $hDlg = Wait-Window 'Exportar relat' 8
  if ($hDlg -eq [IntPtr]::Zero) {
    $d = @(Get-ERPDialogs | Where-Object { $_.Title -like 'Exportar relat*' }) | Select-Object -First 1
    if ($d) { $hDlg = $d.Hwnd }
  }
  if ($hDlg -eq [IntPtr]::Zero) { throw "SaveDialog nao abriu ($formato)" }
  Start-Sleep -Milliseconds 800

  $fcDlg = Get-FormControls $hDlg
  $nomeSugerido = ''
  foreach ($e in $fcDlg.Edits) {
    $t = [ERPUI]::GetText($e.Hwnd)
    if ($t -match 'relatorio_produtos_') { $nomeSugerido = $t; break }
  }
  if (-not $nomeSugerido) { throw "edit do nome do arquivo nao encontrado no SaveDialog ($formato)" }
  # o SaveDialog estilo Vista pode exibir o nome sem a extensao (oculta por
  # padrao para tipos conhecidos); o app garante a extensao ao salvar
  if ($nomeSugerido -notmatch '^relatorio_produtos_\d{8}_\d{6}') {
    throw "nome sugerido fora do padrao relatorio_produtos_AAAAMMDD_HHNNSS ($formato): '$nomeSugerido'"
  }
  Ok "SaveDialog $formato sugeriu '$nomeSugerido'"

  $btns = @(Get-DialogButtons $hDlg)
  $salvar = $btns | Where-Object { ($_.Text -replace '&','') -match '^(Salvar|Save)' } | Select-Object -First 1
  if (-not $salvar) {
    $salvar = $btns | Where-Object { ($_.Text -replace '&','') -notmatch 'Ajuda|Help|Cancelar|Cancel|Close' } | Select-Object -First 1
  }
  if (-not $salvar) {
    throw ("botao Salvar nao encontrado ($formato). Botoes: " + (($btns | ForEach-Object { $_.Text }) -join ', '))
  }
  [ERPUI]::ClickHwnd($salvar.Hwnd) | Out-Null

  $t0 = Get-Date
  while (((Get-Date) - $t0).TotalSeconds -lt 8) {
    if ((Find-ERPWindow 'Exportar relat') -eq [IntPtr]::Zero) { break }
    Start-Sleep -Milliseconds 250
  }
  if ((Find-ERPWindow 'Exportar relat') -ne [IntPtr]::Zero) {
    throw "SaveDialog ainda aberto apos Salvar ($formato)"
  }

  $dlgOk = $null
  $t0 = Get-Date
  $ultimo = ''
  while (((Get-Date) - $t0).TotalSeconds -lt 10) {
    foreach ($cand in @(Get-ERPDialogs)) {
      $t = ''
      try { $t = Get-DialogText $cand.Hwnd } catch { }
      if ($t) { $ultimo = $t }
      if ($t -match 'exportado com sucesso') {
        $dlgOk = [pscustomobject]@{ Hwnd = $cand.Hwnd; Texto = $t }
        break
      }
    }
    if ($dlgOk) { break }
    Start-Sleep -Milliseconds 300
  }
  if (-not $dlgOk) { throw "dialogo de sucesso da exportacao $formato nao apareceu. ultimo texto: $ultimo" }

  $texto = $dlgOk.Texto
  Assert ($texto -match '1 registro') ("$formato`: quantidade esperada de registros nao apareceu no dialogo: $texto")
  $m = [regex]::Match($texto, "(?i)([A-Za-z]:\\[^\r\n|]*relatorio_produtos_[^\r\n|]*?\." + $ext + ")")
  if (-not $m.Success) { throw ("$formato`: caminho do arquivo nao encontrado no dialogo: $texto") }
  $arquivo = $m.Groups[1].Value.Trim()
  [void]$arquivosCriados.Add($arquivo)
  Fechar-DialogoOk $dlgOk.Hwnd

  if ($formato -eq 'CSV') { Validar-CSV $arquivo $codigo $descricao }
  else { Validar-XLSX $arquivo $codigo $descricao }

  Remove-Item $arquivo -Force -ErrorAction SilentlyContinue
  Assert (-not (Test-Path $arquivo)) "arquivo exportado nao foi removido: $arquivo"
  Ok "$formato`: arquivo exportado conferido e removido ($arquivo)"
}

function Fechar-AppPrincipal([IntPtr]$hMain) {
  # Fechar a janela principal pergunta "Deseja realmente sair do sistema?".
  # Responde Sim e espera o processo encerrar; so entao confirma.
  [ERPUI]::PostMessage($hMain, 0x0010, [IntPtr]0, [IntPtr]0) | Out-Null
  $confirmou = $false
  $t0 = Get-Date
  while (((Get-Date) - $t0).TotalSeconds -lt 6) {
    if (-not (Get-Process ERP2026 -ErrorAction SilentlyContinue)) { break }
    foreach ($d in @(Get-ERPDialogs)) {
      $t = ''
      try { $t = Get-DialogText $d.Hwnd } catch { }
      if ($t -match 'sair do sistema|Deseja realmente sair') {
        $btns = @(Get-DialogButtons $d.Hwnd)
        $sim = $btns | Where-Object { ($_.Text -replace '&','') -match '^(Sim|Yes)' } | Select-Object -First 1
        if (-not $sim) {
          $sim = $btns | Where-Object { ($_.Text -replace '&','') -notmatch '^(Não|Nao|No|Cancel)' } | Select-Object -First 1
        }
        if (-not $sim) { throw 'confirmacao de saida sem botao Sim' }
        [ERPUI]::ClickHwnd($sim.Hwnd) | Out-Null
        $confirmou = $true
        break
      }
    }
    if ($confirmou) { break }
    Start-Sleep -Milliseconds 200
  }
  if (-not $confirmou -and (Get-Process ERP2026 -ErrorAction SilentlyContinue)) {
    $d = @(Get-ERPDialogs)
    $txt = ''
    if ($d.Count -gt 0) { try { $txt = Get-DialogText $d[0].Hwnd } catch { } }
    throw "confirmacao de saida do app nao apareceu: $txt"
  }
  $t0 = Get-Date
  while (((Get-Date) - $t0).TotalSeconds -lt 8) {
    if (-not (Get-Process ERP2026 -ErrorAction SilentlyContinue)) { return }
    Start-Sleep -Milliseconds 250
  }
  throw 'processo ERP2026 ainda ativo apos confirmar a saida'
}

function Verificar-Matriz([IntPtr]$hRel, [IntPtr]$hStatus, [IntPtr]$hInicio, [IntPtr]$hFim) {
  $matriz = @{
    0 = @($true, $true, 7, @('Todos', 'Pendente', 'Aprovado', 'Em produção', 'Produzido', 'Faturado', 'Cancelado'))
    1 = @($true, $true, 6, @('Todos', 'Pendente', 'Aprovado', 'Em produção', 'Produzido', 'Faturado'))
    2 = @($true, $true, 4, @('Todos', 'Aberta', 'Paga', 'Cancelada'))
    3 = @($true, $true, 4, @('Todos', 'Aberta', 'Paga', 'Cancelada'))
    4 = @($false, $false, 1, @('Todos'))
    5 = @($false, $true, 3, @('Todos', 'Ativos', 'Inativos'))
    6 = @($false, $true, 3, @('Todos', 'Ativos', 'Inativos'))
  }
  for ($i = 0; $i -lt 7; $i++) {
    if ($i -gt 0) {
      [ERPCombo]::SetSel($hRel, $i) | Out-Null
      Start-Sleep -Milliseconds 800
    }
    Assert-SemDialogo ("troca para relatorio $i")
    $esp = $matriz[$i]
    $periodoOn = [ERPRel]::IsWindowEnabled($hInicio) -and [ERPRel]::IsWindowEnabled($hFim)
    $statusOn = [ERPRel]::IsWindowEnabled($hStatus)
    AssertIgual $periodoOn $esp[0] ("periodo habilitado no relatorio $i")
    AssertIgual $statusOn $esp[1] ("status habilitado no relatorio $i")
    $st = Get-ComboInfo $hStatus
    AssertIgual $st.Qtd $esp[2] ("opcoes de status no relatorio $i")
    AssertIgual ($st.Itens -join '|') ($esp[3] -join '|') ("itens de status no relatorio $i")
    AssertIgual $st.Sel 0 ("status inicial no relatorio $i")
  }
  [ERPCombo]::SetSel($hRel, 0) | Out-Null
  Start-Sleep -Milliseconds 800
  Assert-SemDialogo 'volta para Pedidos de venda'
  Ok 'matriz dos 7 relatorios/filtros conferida'
}

# ---------------- execucao ----------------
try {
  $sqlPre = @"
SET ECHO OFF;
DELETE FROM PRODUTO WHERE CODIGO = '$codigo' OR DESCRICAO = '$descricao';
COMMIT;
INSERT INTO PRODUTO (EMPRESA_ID, CATEGORIA_ID, UNIDADE_ID, CODIGO, DESCRICAO,
  PRECO_CUSTO, PRECO_VENDA, ESTOQUE_MINIMO, ATIVO, DATA_CADASTRO)
VALUES (1, 1, 1, '$codigo', '$descricao', 10, 20, 1, 'A', CURRENT_TIMESTAMP);
COMMIT;
"@
  $saidaPre = ($sqlPre | & $isql -q -u SYSDBA -p masterkey $banco 2>&1 | Out-String)
  if ($saidaPre -match 'Statement failed|SQLSTATE|Dynamic SQL Error') {
    throw "falha ao criar produto de teste: $saidaPre"
  }
  Ok "produto temporario criado ($codigo)"

  $hMain = Start-ERPApp
  Ok 'app aberto e logado (admin)'
  # da tempo ao check em background da API 9000 e dispensa o aviso se offline
  $tApi = Get-Date
  while (((Get-Date) - $tApi).TotalMilliseconds -lt 1500) {
    if (@(Get-ERPDialogs).Count -gt 0) { break }
    Start-Sleep -Milliseconds 150
  }
  if (@(Get-ERPDialogs).Count -gt 0) {
    $t = ''
    try { $t = Get-DialogText (@(Get-ERPDialogs)[0].Hwnd) } catch { }
    if ($t -match 'API REST' -and $t -match 'iniciar a API local') {
      [void](Tratar-DialogoApiOffline)
      Start-Sleep -Milliseconds 500
    }
  }

  $idMenu = Get-MenuItemId $hMain 'central de relatorios...'
  if ($idMenu -le 0) { throw "item de menu sem ID: $idMenu" }
  Ok "menu Central de Relatorios = id $idMenu"
  [ERPUI]::PostMessage($hMain, 0x0111, [IntPtr]$idMenu, [IntPtr]0) | Out-Null
  $hForm = Wait-Window 'Central de Relat' 12
  if ($hForm -eq [IntPtr]::Zero) { throw 'Central de Relatorios nao abriu' }
  Start-Sleep -Milliseconds 1000
  Assert-SemDialogo 'abertura da Central de Relatorios'
  Ok 'Central de Relatorios aberta'

  $fc = Get-FormControls $hForm
  $combos = @($fc.Combos | Sort-Object X)
  $edits = @($fc.Edits | Sort-Object Y, X)
  AssertIgual $combos.Count 2 'quantidade de combos da Central'
  AssertIgual $edits.Count 3 'quantidade de edits da Central'
  AssertIgual @($fc.Buttons).Count 6 'quantidade de botoes da Central'
  foreach ($cap in @('Gerar', 'Atualizar', 'Abrir Mapa', 'Exportar CSV',
      'Exportar Excel', 'Fechar')) {
    [void](Get-Botao $hForm $cap)
  }
  Ok 'controles da Central conferidos (2 combos, 3 edits, 6 botoes)'

  $hRel = $combos[0].Hwnd
  $hStatus = $combos[1].Hwnd
  $hInicio = $edits[0].Hwnd
  $hFim = $edits[1].Hwnd
  $hPesquisa = $edits[2].Hwnd

  $infoRel = Get-ComboInfo $hRel
  $relEsperados = @('Pedidos de venda', 'Vendas por produto', 'Contas a receber',
    'Contas a pagar', 'Estoque atual', 'Produtos', 'Clientes')
  AssertIgual $infoRel.Qtd 7 'opcoes do combo de relatorio'
  AssertIgual ($infoRel.Itens -join '|') ($relEsperados -join '|') 'nomes dos relatorios'
  AssertIgual $infoRel.Sel 0 'relatorio inicial'
  Ok '7 relatorios no combo (Pedidos de venda inicial)'

  Verificar-Matriz $hRel $hStatus $hInicio $hFim

  $hoje = Get-Date
  [ERPUI]::SetText($hInicio, $hoje.AddDays(10).ToString('dd/MM/yyyy')) | Out-Null
  [ERPUI]::SetText($hFim, $hoje.ToString('dd/MM/yyyy')) | Out-Null
  Start-Sleep -Milliseconds 300
  Clicar-Botao $hForm 'Gerar'
  $dlg = Esperar-DialogoTexto 'anterior' 8
  Assert ($dlg.Texto -match 'data final') "aviso de periodo invertido sem o texto esperado: $($dlg.Texto)"
  Fechar-DialogoOk $dlg.Hwnd
  Ok 'aviso de periodo invertido exibido e fechado'

  [ERPUI]::SetText($hInicio, $hoje.AddDays(-30).ToString('dd/MM/yyyy')) | Out-Null
  [ERPUI]::SetText($hFim, $hoje.ToString('dd/MM/yyyy')) | Out-Null
  Start-Sleep -Milliseconds 300
  Clicar-Botao $hForm 'Gerar'
  Start-Sleep -Milliseconds 900
  Assert-SemDialogo 'geracao de Pedidos de venda com periodo valido'
  Ok 'periodo valido restaurado'

  [ERPCombo]::SetSel($hRel, 5) | Out-Null
  Start-Sleep -Milliseconds 900
  Assert-SemDialogo 'selecao do relatorio de Produtos'
  [ERPUI]::SetText($hPesquisa, $codigo) | Out-Null
  Start-Sleep -Milliseconds 300
  Clicar-Botao $hForm 'Gerar'
  Start-Sleep -Milliseconds 1000
  Assert-SemDialogo 'geracao do relatorio de Produtos'
  Ok "relatorio de Produtos gerado filtrando '$codigo'"

  Salvar-PorDialogo $hForm 'CSV'
  Salvar-PorDialogo $hForm 'XLSX'

  Clicar-Botao $hForm 'Fechar'
  $t0 = Get-Date
  while (((Get-Date) - $t0).TotalSeconds -lt 6) {
    if ((Find-ERPWindow 'Central de Relat') -eq [IntPtr]::Zero) { break }
    Start-Sleep -Milliseconds 250
  }
  if ((Find-ERPWindow 'Central de Relat') -ne [IntPtr]::Zero) {
    throw 'Central de Relatorios nao fechou pelo botao Fechar'
  }
  $hForm = [IntPtr]::Zero
  Ok 'Central fechada pelo botao Fechar'

  Fechar-AppPrincipal $hMain
  Ok 'app fechado (confirmacao Sim) sem processo remanescente'
} catch {
  $script:falhas++
  Write-Host "   FALHA: $($_.Exception.Message)"
  try {
    $d = @(Get-ERPDialogs | Select-Object -First 1)
    if ($d) { Write-Host ("   dialogo aberto: " + (Get-DialogText $d.Hwnd)) }
  } catch { }
} finally {
  Get-Process ERP2026 -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Milliseconds 400

  try {
    $sqlDel = @"
SET ECHO OFF;
DELETE FROM PRODUTO WHERE CODIGO = '$codigo' OR DESCRICAO = '$descricao';
COMMIT;
"@
    $saidaDel = ($sqlDel | & $isql -q -u SYSDBA -p masterkey $banco 2>&1 | Out-String)
    if ($saidaDel -match 'Statement failed|SQLSTATE|Dynamic SQL Error') {
      Write-Host "   AVISO: falha ao remover produto de teste: $saidaDel"
      $script:falhas++
    }
  } catch {
    Write-Host "   AVISO: $($_.Exception.Message)"
    $script:falhas++
  }

  foreach ($f in $arquivosCriados) {
    if ($f -and (Test-Path $f)) { Remove-Item $f -Force -ErrorAction SilentlyContinue }
  }
  Get-ChildItem $desktop -Filter 'relatorio_produtos_*' -File -ErrorAction SilentlyContinue |
    ForEach-Object {
      if (-not $arquivosAntes.ContainsKey($_.FullName.ToLowerInvariant())) {
        Remove-Item $_.FullName -Force -ErrorAction SilentlyContinue
      }
    }
  Write-Host "   limpeza concluida (produto $codigo e exportacoes temporarias)"
}

if ($script:falhas -gt 0) {
  Write-Host "RELATORIOS-UI FALHOU ($($script:falhas) falha(s))"
  exit 1
}
'RELATORIOS-UI CONCLUIDO'

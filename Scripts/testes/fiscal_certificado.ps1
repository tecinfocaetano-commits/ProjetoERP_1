# ERP 2026 - Teste local: validade do certificado no validador de NF-e
# ------------------------------------------------------------------
# Marco 3.120. Nao envia nada a SEFAZ.
# Pre-requisitos: Desktop\bin\ERP2026.exe compilado, schemas em
# Desktop\bin\schemas, pedido 1003 no banco e Firebird/ERP configurados.
#
# Uso:
#   powershell -ExecutionPolicy Bypass -File Scripts\testes\fiscal_certificado.ps1
#
# Casos (6): NF-e e NFC-e com certificado valido (RC 0), NF-e com vencido,
# senha incorreta e arquivo ausente (RC 1) e NFC-e com vencido (RC 1).
# Os certificados sao gerados em pasta temporaria fora do repositorio e
# apagados no final; os relatorios validacao_1003.txt e
# validacao_nfce_1003.txt existentes sao restaurados.

$ErrorActionPreference = 'Stop'

$raiz = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$exe = Join-Path $raiz 'Desktop\bin\ERP2026.exe'
$gerar = Join-Path $raiz 'Scripts\gerar_certificado_teste.ps1'
$pastaNfe = Join-Path $raiz 'Desktop\bin\nfe'
$saida = Join-Path $pastaNfe 'validacao_1003.txt'
$saidaNfce = Join-Path $pastaNfe 'validacao_nfce_1003.txt'

if (-not (Test-Path $exe)) {
  throw "Execute Scripts\build_desktop.bat antes: $exe"
}
if (-not (Test-Path $gerar)) {
  throw "Gerador nao encontrado: $gerar"
}

$tmp = Join-Path ([IO.Path]::GetTempPath()) ("erp2026_cert_" + $PID)
New-Item -ItemType Directory -Force -Path $tmp | Out-Null

$backup = $null
if (Test-Path $saida) {
  $backup = [IO.File]::ReadAllBytes($saida)
}
$backupNfce = $null
if (Test-Path $saidaNfce) {
  $backupNfce = [IO.File]::ReadAllBytes($saidaNfce)
}
$antes = @()
if (Test-Path $pastaNfe) {
  $antes = @(Get-ChildItem $pastaNfe -File -Filter '*-nfe.xml' |
    ForEach-Object { $_.FullName })
}

$falhas = 0
function Executar-Validacao {
  param(
    [string]$Nome,
    [string[]]$Argumentos,
    [int]$RcEsperado,
    [string]$TrechoEsperado,
    [string]$ArquivoSaida = ''
  )
  if ([string]::IsNullOrWhiteSpace($ArquivoSaida)) {
    $ArquivoSaida = $saida
  }
  if (Test-Path $ArquivoSaida) {
    Remove-Item $ArquivoSaida -Force
  }
  $p = Start-Process -FilePath $exe -ArgumentList $Argumentos `
    -Wait -PassThru -WindowStyle Hidden
  $texto = ''
  if (Test-Path $ArquivoSaida) {
    $texto = (Get-Content $ArquivoSaida -Raw -Encoding UTF8)
  }
  $ok = ($p.ExitCode -eq $RcEsperado) -and
    ($texto -match [regex]::Escape($TrechoEsperado))
  if ($ok) {
    Write-Host "OK: $Nome (rc=$($p.ExitCode))"
  }
  else {
    Write-Host ("FALHA: $Nome (rc=$($p.ExitCode), esperado $RcEsperado) :: " +
      $texto.Trim())
    $script:falhas++
  }
}

try {
  $valido = Join-Path $tmp 'valido.pfx'
  $vencido = Join-Path $tmp 'vencido.pfx'
  $ausente = Join-Path $tmp 'nao-existe.pfx'

  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $gerar `
    -Caminho $valido -Senha teste123 | Out-Null
  if (-not (Test-Path $valido)) {
    throw 'Falha ao gerar o certificado valido.'
  }
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $gerar -Vencido `
    -Caminho $vencido -Senha teste123 | Out-Null
  if (-not (Test-Path $vencido)) {
    throw 'Falha ao gerar o certificado vencido.'
  }

  Executar-Validacao 'certificado valido assina e valida' @(
    '--validar-nfe=1003', ("--cert=`"$valido`""), '--senha=teste123'
  ) 0 'XML assinado e validado localmente'

  Executar-Validacao 'certificado vencido e recusado' @(
    '--validar-nfe=1003', ("--cert=`"$vencido`""), '--senha=teste123'
  ) 1 'Certificado digital vencido'

  Executar-Validacao 'senha incorreta e recusada' @(
    '--validar-nfe=1003', ("--cert=`"$valido`""), '--senha=errada'
  ) 1 'senha incorreta'

  Executar-Validacao 'certificado ausente e recusado' @(
    '--validar-nfe=1003', ("--cert=`"$ausente`""), '--senha=teste123'
  ) 1 'Certificado digital n'

  Executar-Validacao 'NFC-e valida com certificado valido' @(
    '--validar-nfce=1003', ("--cert=`"$valido`""), '--senha=teste123'
  ) 0 'XML assinado e validado localmente' $saidaNfce

  Executar-Validacao 'NFC-e recusa certificado vencido' @(
    '--validar-nfce=1003', ("--cert=`"$vencido`""), '--senha=teste123'
  ) 1 'Certificado digital vencido' $saidaNfce
}
finally {
  if ($null -ne $backup) {
    [IO.File]::WriteAllBytes($saida, $backup)
  }
  elseif (Test-Path $saida) {
    Remove-Item $saida -Force -ErrorAction SilentlyContinue
  }
  if ($null -ne $backupNfce) {
    [IO.File]::WriteAllBytes($saidaNfce, $backupNfce)
  }
  elseif (Test-Path $saidaNfce) {
    Remove-Item $saidaNfce -Force -ErrorAction SilentlyContinue
  }
  if (Test-Path $pastaNfe) {
    Get-ChildItem $pastaNfe -File -Filter '*-nfe.xml' |
      Where-Object { $antes -notcontains $_.FullName } |
      Remove-Item -Force -ErrorAction SilentlyContinue
  }
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

if ($falhas -gt 0) {
  Write-Host "FISCAL-CERTIFICADO FALHOU: $falhas caso(s)"
  exit 1
}
Write-Host 'FISCAL-CERTIFICADO CONCLUIDO: 6 casos OK'
exit 0

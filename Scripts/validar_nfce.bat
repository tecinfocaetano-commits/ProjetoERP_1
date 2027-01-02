@echo off
REM ============================================================
REM ERP 2026 - Validacao local do XML da NFC-e (sem SEFAZ)
REM
REM Uso:
REM   Scripts\validar_nfce.bat 1003
REM   Scripts\validar_nfce.bat todos
REM   Scripts\validar_nfce.bat 1003 C:\certificados\teste.pfx teste123
REM
REM Sem argumentos de certificado, usa ERP_NFE_CERT/ERP_NFE_SENHA
REM ou C:\certificados\teste.pfx com a senha teste123.
REM Na NFC-e, IdCSC/CSC podem vir de --idcsc/--csc ou
REM ERP_NFCE_ID_CSC/ERP_NFCE_CSC; sem eles a validacao local usa
REM ID-TESTE/CSC-TESTE apenas em memoria (nada e enviado a SEFAZ).
REM ============================================================
setlocal
set EXE=%~dp0..\Desktop\bin\ERP2026.exe
set RESULTADO=%~dp0..\Desktop\bin\nfe\validacao_nfce_%~1.txt
if "%~1"=="" (
  echo Uso: %~nx0 ^<id do pedido^|todos^> [certificado.pfx] [senha]
  exit /b 2
)
set CERT=%~2
if "%CERT%"=="" set CERT=%ERP_NFE_CERT%
if "%CERT%"=="" set CERT=C:\certificados\teste.pfx
set SENHA=%~3
if "%SENHA%"=="" set SENHA=%ERP_NFE_SENHA%
if "%SENHA%"=="" set SENHA=teste123
if not exist "%EXE%" (
  echo Execute Scripts\build_desktop.bat antes.
  exit /b 2
)
if not exist "%CERT%" (
  echo Certificado nao encontrado: %CERT%
  echo Gere um de teste com Scripts\gerar_certificado_teste.ps1
  exit /b 2
)
"%EXE%" --validar-nfce=%~1 --cert="%CERT%" --senha="%SENHA%"
set RC=%ERRORLEVEL%
if exist "%RESULTADO%" (
  echo.
  type "%RESULTADO%"
)
exit /b %RC%

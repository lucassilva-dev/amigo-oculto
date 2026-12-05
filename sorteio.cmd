@echo off
rem Atalho para o programa do amigo oculto (sorteio.ps1).
rem Uso: sorteio conferir / sorteio teste / sorteio enviar / sorteio reenviar Nome / sorteio limpar
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0sorteio.ps1" %*
if "%~1"=="" pause

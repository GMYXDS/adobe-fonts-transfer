@echo Source: https://github.com/GMYXDS/adobe-fonts-transfer
@echo off
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0adobe-fonts-transfer.ps1" -NoSourceBanner
exit /b %errorlevel%

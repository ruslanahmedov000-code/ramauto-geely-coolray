@echo off
chcp 65001 >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0RamAuto-Hotspot5G.ps1" -Mode restore

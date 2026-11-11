# RamAuto: автозапуск точки доступа (модуль RamAuto Hotspot AutoStart)
$ErrorActionPreference = 'Continue'
$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
if (-not (Test-Path $adb)) { $adb = 'adb' }
Write-Host '=== RamAuto: автозапуск точки доступа ===' -ForegroundColor Cyan
& $adb start-server | Out-Null
if (-not ((& $adb devices) | Select-String "`tdevice$")) {
    $ip = Read-Host 'Магнитола не найдена по USB. Введите IP:порт (например 192.168.43.1:5555)'
    if ($ip) { & $adb connect $ip | Out-Null; Start-Sleep 2 }
}
# --- выбор магнитолы (если подключено несколько устройств/эмулятор) ---
$__all = @((& $adb devices -l) | Select-Object -Skip 1 | Where-Object { $_.Trim() -ne '' })
$__list = @($__all | Where-Object { $_ -match '\sdevice(\s|$)' })
$__pick = $__list | Where-Object { $_ -match 'IHU|ecarx|geely' } | Select-Object -First 1
if (-not $__pick) { $__pick = $__list | Where-Object { $_ -notmatch 'emulator|127\.0\.0\.1|localhost' } | Select-Object -First 1 }
if (-not $__pick -and $__list.Count -gt 0) { $__pick = $__list[0] }
if ($__pick) {
    $env:ANDROID_SERIAL = ($__pick.Trim() -split '\s+')[0]
    if ($__all.Count -gt 1) { Write-Host "Найдено устройств: $($__all.Count). Использую: $env:ANDROID_SERIAL" -ForegroundColor Yellow }
}



$st = Join-Path $PSScriptRoot 'hotspot_status.txt'
Write-Host 'Собираю состояние модуля...'
& $adb shell "su -c 'echo === module; ls -la /data/adb/modules/ramauto_hotspot; echo === status; ramauto-hotspot; echo === log; tail -n 60 /data/adb/ramauto_hotspot/hotspot.log; echo === out; tail -n 60 /data/adb/ramauto_hotspot/keeper.out; echo === process; ps -A -o PID,USER,ARGS | grep HotspotKeeper | grep -v grep; echo === softap; dumpsys wifi | grep -A12 SoftApManager; echo === tether; dumpsys connectivity | grep -i -A8 tether | head -n 60'" 2>&1 | Out-File -Encoding utf8 $st
Write-Host "Сохранено: $st"
Write-Host ''
Write-Host 'Режимы: 1 - всегда включать (по умолчанию), 2 - не включать, если магнитола подключена к Wi-Fi, 3 - выключить автозапуск, 4 - включить точку доступа сейчас'
$v = Read-Host 'Выберите 1-4 или Enter - ничего не менять'
$map = @{ '1' = 'always'; '2' = 'no_wifi'; '3' = 'off'; '4' = 'now' }
if ($map.ContainsKey($v)) { & $adb shell "su -c 'ramauto-hotspot $($map[$v])'" 2>&1 | Out-Host }
Read-Host 'Enter - закрыть'

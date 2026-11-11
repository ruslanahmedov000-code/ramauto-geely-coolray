# RamAuto CarPlay - диагностика звука (собирает данные с магнитолы через ADB)
# Запускать через RamAuto-Diag.bat, пока в CarPlay играет музыка.

$ErrorActionPreference = 'Continue'
$PKG = 'com.ramauto.app'
$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
if (-not (Test-Path $adb)) { $adb = 'adb' }

$stamp = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'
$out = Join-Path $PSScriptRoot "diag\$stamp"
New-Item -ItemType Directory -Force -Path $out | Out-Null

function Save($name, [string[]]$cmd) {
    Write-Host "  - $name"
    & $adb @cmd 2>&1 | Out-File -Encoding utf8 (Join-Path $out $name)
}
function Sh($name, $shellCmd) { Save $name @('shell', $shellCmd) }
function Su($name, $shellCmd) { Save $name @('shell', "su -c '$shellCmd'") }

Write-Host "=== RamAuto: диагностика ===" -ForegroundColor Cyan

# 1. Подключение
& $adb start-server | Out-Null
$devs = (& $adb devices) | Select-String -Pattern "`tdevice$"
if (-not $devs) {
    Write-Host "Магнитола не найдена по USB."
    $ip = Read-Host "Введите IP:порт магнитолы для подключения по Wi-Fi (например 192.168.43.1:5555)"
    if ($ip) { & $adb connect $ip }
    Start-Sleep 2
    $devs = (& $adb devices) | Select-String -Pattern "`tdevice$"
}
if (-not $devs) {
    Write-Host "Не удалось подключиться. Проверьте отладку на магнитоле и запустите снова." -ForegroundColor Red
    & $adb devices | Out-File -Encoding utf8 (Join-Path $out '00_adb_devices.txt')
    Read-Host "Enter - выход"; exit 1
}
& $adb devices -l | Out-File -Encoding utf8 (Join-Path $out '00_adb_devices.txt')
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


$rootOk = ((& $adb shell "su -c id" 2>&1) -match 'uid=0')
Write-Host ("root: " + $(if ($rootOk) { 'есть' } else { 'нет (часть данных не соберётся)' }))

# 2. Снимок системы
Write-Host "Снимок системы..."
Sh '01_getprop.txt'        'getprop'
Sh '02_package.txt'        "dumpsys package $PKG"
Sh '03_cpu_top.txt'        'top -b -n 3 -d 2 -m 25'
Sh '04_meminfo.txt'        'cat /proc/meminfo; echo; dumpsys meminfo'
Sh '05_app_meminfo.txt'    "dumpsys meminfo $PKG"
Sh '06_oom.txt'            'dumpsys activity processes'
Sh '07_thermal.txt'        'for z in /sys/class/thermal/thermal_zone*; do echo $z $(cat $z/type 2>/dev/null) $(cat $z/temp 2>/dev/null); done; for c in /sys/devices/system/cpu/cpu[0-9]*; do echo $c gov=$(cat $c/cpufreq/scaling_governor 2>/dev/null) cur=$(cat $c/cpufreq/scaling_cur_freq 2>/dev/null) max=$(cat $c/cpufreq/scaling_max_freq 2>/dev/null); done; cat /proc/loadavg'
Sh '08_wifi.txt'           'dumpsys wifi | head -400'
Sh '09_wifi_link.txt'      'ip addr; echo; ip route; echo; cat /proc/net/wireless; echo; iw dev 2>/dev/null; for i in wlan0 wlan1 ap0 swlan0; do iw dev $i info 2>/dev/null; iw dev $i station dump 2>/dev/null; done'
Sh '10_audio.txt'          'dumpsys audio'
Sh '11_audioflinger_1.txt' 'dumpsys media.audio_flinger'
Sh '12_bluetooth.txt'      'dumpsys bluetooth_manager | head -300'
Sh '13_power.txt'          "dumpsys deviceidle; dumpsys power | head -120; cmd appops get $PKG"
if ($rootOk) {
    Su '14_boost_log.txt'      'cat /data/adb/modules/ramauto_boost/boost.log; ls -la /data/adb/modules'
    Su '15_app_files.txt'      "ls -laR /data/data/$PKG/files /data/data/$PKG/cache 2>/dev/null | head -200"
    # настройки RamAuto без ключей, паролей и идентификаторов
    Su '16_app_settings.txt'   ("cat /data/data/$PKG/shared_prefs/*.xml | grep -vi -e lockdown -e identity -e private -e public -e passphrase -e password -e psk -e ssid -e cert -e key -e token -e mac -e serial -e pair")
}

# 3. Запись во время воспроизведения
Write-Host ""
Write-Host "Убедитесь, что музыка в CarPlay ИГРАЕТ." -ForegroundColor Yellow
Write-Host "Следующие 90 секунд записывается журнал. Когда звук прервётся или ускорится - просто продолжайте слушать." -ForegroundColor Yellow
Read-Host "Enter - начать запись"

$logFile = Join-Path $out '20_logcat_live.txt'
$errFile = Join-Path $out '20_logcat_err.txt'
$lcArgs = @('logcat','-v','threadtime','-b','main,system,crash')
$p = $null
try { $p = Start-Process -FilePath $adb -ArgumentList $lcArgs -RedirectStandardOutput $logFile -RedirectStandardError $errFile -PassThru -WindowStyle Hidden -ErrorAction Stop } catch { }
if (-not $p) { $p = Start-Process -FilePath $adb -ArgumentList $lcArgs -RedirectStandardOutput $logFile -RedirectStandardError $errFile -PassThru -NoNewWindow }
for ($i = 1; $i -le 6; $i++) {
    Start-Sleep 15
    & $adb shell 'top -b -n 1 -m 15' 2>&1 | Out-File -Append -Encoding utf8 (Join-Path $out '21_top_during_playback.txt')
    & $adb shell 'cat /proc/loadavg; for z in /sys/class/thermal/thermal_zone*; do echo $(cat $z/type 2>/dev/null) $(cat $z/temp 2>/dev/null); done' 2>&1 | Out-File -Append -Encoding utf8 (Join-Path $out '22_thermal_during_playback.txt')
    Write-Host "  записано $($i*15) из 90 сек"
}
if ($p) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }

Sh '23_audioflinger_2.txt' 'dumpsys media.audio_flinger'
Sh '24_wifi_link_2.txt'    'cat /proc/net/wireless; for i in wlan0 wlan1 ap0 swlan0; do iw dev $i station dump 2>/dev/null; done'
Save '25_logcat_full.txt' @('logcat','-d','-v','threadtime','-b','all')
if ($rootOk) {
    Su '26_kernel_log.txt' 'dmesg | tail -n 800'
}

Write-Host ""
Write-Host "Готово. Данные сохранены в:" -ForegroundColor Green
Write-Host "  $out"
Write-Host "Напишите в чат, что диагностика собрана."
Read-Host "Enter - закрыть"

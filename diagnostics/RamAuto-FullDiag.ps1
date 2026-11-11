# Полная диагностика магнитолы + звук/громкость (через ADB)
# Шаг 1 - без приложения-усилителя, шаг 2 - с включённым усилителем.

$ErrorActionPreference = 'Continue'
$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
if (-not (Test-Path $adb)) { $adb = 'adb' }
$stamp = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'
$out = Join-Path $PSScriptRoot "full\$stamp"
New-Item -ItemType Directory -Force -Path $out | Out-Null

function Save($name, [string[]]$cmd) { Write-Host "  - $name"; & $adb @cmd 2>&1 | Out-File -Encoding utf8 (Join-Path $out $name) }
function Sh($name, $c) { Save $name @('shell', $c) }
function Su($name, $c) { Save $name @('shell', "su -c '$c'") }

Write-Host '=== Полная диагностика магнитолы ===' -ForegroundColor Cyan
& $adb start-server | Out-Null
if (-not ((& $adb devices) | Select-String "`tdevice$")) {
    $ip = Read-Host 'Магнитола не найдена по USB. Введите IP:порт (например 192.168.43.1:5555)'
    if ($ip) { & $adb connect $ip | Out-Null; Start-Sleep 2 }
}
if (-not ((& $adb devices) | Select-String "`tdevice$")) { Write-Host 'Нет подключения.' -ForegroundColor Red; Read-Host 'Enter'; exit 1 }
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


($__all + @('', "ANDROID_SERIAL=$env:ANDROID_SERIAL")) | Out-File -Encoding utf8 (Join-Path $out '00_devices.txt')
Write-Host 'Состояние системы...'
Sh '01_system.txt'      'getprop ro.build.fingerprint; getprop ro.build.display.id; uptime; cat /proc/loadavg; echo; df -h; echo; cat /proc/meminfo | head -8'
Sh '02_packages_3rd.txt' 'pm list packages -3 -i -f'
Sh '03_packages_all.txt' 'pm list packages -s'
Sh '04_disabled.txt'    'pm list packages -d'
Su '05_storage_health.txt' 'for f in /sys/class/mmc_host/mmc*/mmc*/life_time /sys/class/mmc_host/mmc*/mmc*/pre_eol_info /sys/class/mmc_host/mmc*/mmc*/name /sys/block/sda/device/model; do echo $f; cat $f 2>/dev/null; done; ls /data/tombstones /data/anr 2>/dev/null | head -50'
Su '06_magisk.txt'      'magisk -c; ls -la /data/adb/modules; ls /data/adb/lspd 2>/dev/null | head'
Sh '07_cpu.txt'         'top -b -n 2 -d 3 -m 20; for c in /sys/devices/system/cpu/cpu[0-9]*; do echo $c $(cat $c/online 2>/dev/null) $(cat $c/cpufreq/scaling_governor 2>/dev/null) $(cat $c/cpufreq/scaling_cur_freq 2>/dev/null) $(cat $c/cpufreq/cpuinfo_max_freq 2>/dev/null); done'
Sh '08_thermal.txt'     'for z in /sys/class/thermal/thermal_zone*; do echo $z $(cat $z/type 2>/dev/null) $(cat $z/temp 2>/dev/null); done'
Sh '09_battery.txt'     'dumpsys battery; dumpsys car_service --hal 2>/dev/null | head -50'
Sh '10_settings.txt'    'settings list system; echo ===; settings list global; echo ===; settings list secure | grep -vi -e android_id -e bluetooth_address -e token -e key'
Sh '11_dropbox.txt'     'dumpsys dropbox | tail -80'

Write-Host 'Звук (без усилителя)...'
Sh '20_audio_A.txt'           'dumpsys audio'
Sh '21_audio_policy.txt'      'dumpsys media.audio_policy'
Sh '22_audioflinger_A.txt'    'dumpsys media.audio_flinger'
Sh '23_car_audio.txt'         'dumpsys car_service 2>/dev/null | grep -iA80 CarAudioService'
Su '24_audio_configs.txt'     'for f in $(ls /vendor/etc/audio_policy*.xml /vendor/etc/*volume*.xml /system/etc/audio_policy*.xml /system/etc/*volume*.xml /vendor/etc/audio_effects.* /system/etc/audio_effects.* /odm/etc/audio*.xml /vendor/etc/car_audio*.xml /system/etc/car_audio*.xml 2>/dev/null); do echo ===== $f; cat $f; done'
Su '25_audio_files_list.txt'  'ls -la /vendor/etc /system/etc | grep -i -e audio -e volume -e sound -e dsp -e amp; getprop | grep -i -e audio -e volume -e amp -e dsp -e sound'

Write-Host ''
Write-Host 'Теперь ВКЛЮЧИТЕ ваше приложение-усилитель громкости, как обычно,' -ForegroundColor Yellow
Write-Host 'и запустите музыку в CarPlay. Громкость оставьте как есть.' -ForegroundColor Yellow
$r = Read-Host 'Enter - продолжить (или напишите N, если пропустить этот шаг)'
if ($r -notmatch '^[NnНн]') {
    Sh '30_audio_B.txt'        'dumpsys audio'
    Sh '31_audioflinger_B.txt' 'dumpsys media.audio_flinger'
    Sh '32_audio_policy_B.txt' 'dumpsys media.audio_policy'
    Sh '33_top_B.txt'          'top -b -n 1 -m 20'
    Sh '34_logcat_B.txt'       'logcat -d -t 3000 -v threadtime'
}
Save '40_logcat_full.txt' @('logcat', '-d', '-v', 'threadtime', '-b', 'all')
Su '41_kernel.txt' 'dmesg | grep -i -e error -e fail -e thermal -e throttl -e oom -e kill | tail -n 400'

Write-Host ''
Write-Host "Готово: $out" -ForegroundColor Green
Write-Host 'Напишите в чат название приложения-усилителя и что диагностика собрана.'
Read-Host 'Enter - закрыть'

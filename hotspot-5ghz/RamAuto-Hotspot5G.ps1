param([ValidateSet('5g', 'restore')] [string]$Mode = '5g', [int]$Channel = 149)

# RamAuto: переключение точки доступа магнитолы (Android 9) на 5 ГГц через root.
# Меняет в /data/misc/wifi/softap.conf только диапазон и канал.
# Имя сети и пароль не трогаются. Перед изменением делается резервная копия.

$ErrorActionPreference = 'Stop'
$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
if (-not (Test-Path $adb)) { $adb = 'adb' }
$CONF = '/data/misc/wifi/softap.conf'
$TMP = '/sdcard/ramauto_softap.tmp'
$here = $PSScriptRoot
$backup = Join-Path $here 'softap.conf.backup'
$work = Join-Path $here 'softap.conf.work'

function Quit($msg) { Write-Host $msg -ForegroundColor Red; Read-Host 'Enter - выход'; exit 1 }
function Adb([string[]]$a) { $prev = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; try { $o = & $adb @a 2>&1 } finally { $ErrorActionPreference = $prev }; return ($o | Out-String) }
function RootSh($cmd) { return (Adb @('shell', "su -c '$cmd'")) }

function ReadConf($path) {
    $b = [System.IO.File]::ReadAllBytes($path)
    if ($b.Length -lt 16) { throw "файл слишком короткий ($($b.Length) байт)" }
    $ver = ([int]$b[0] -shl 24) -bor ([int]$b[1] -shl 16) -bor ([int]$b[2] -shl 8) -bor [int]$b[3]
    $slen = ([int]$b[4] -shl 8) -bor [int]$b[5]
    $off = 6 + $slen
    if ($ver -lt 1 -or $ver -gt 3) { throw "неизвестная версия формата: $ver" }
    if ($slen -lt 1 -or $slen -gt 96 -or ($off + 8) -gt $b.Length) { throw "неожиданная длина имени сети: $slen" }
    $band = ([int]$b[$off] -shl 24) -bor ([int]$b[$off + 1] -shl 16) -bor ([int]$b[$off + 2] -shl 8) -bor [int]$b[$off + 3]
    $ch = ([int]$b[$off + 4] -shl 24) -bor ([int]$b[$off + 5] -shl 16) -bor ([int]$b[$off + 6] -shl 8) -bor [int]$b[$off + 7]
    if ($band -lt -1 -or $band -gt 1) { throw "неожиданное значение диапазона: $band" }
    if ($ch -lt 0 -or $ch -gt 200) { throw "неожиданное значение канала: $ch" }
    return @{ Bytes = $b; Version = $ver; BandOffset = $off; Band = $band; Channel = $ch }
}
function SetInt($bytes, $off, [int]$v) {
    $bytes[$off] = [byte](($v -shr 24) -band 0xFF); $bytes[$off + 1] = [byte](($v -shr 16) -band 0xFF)
    $bytes[$off + 2] = [byte](($v -shr 8) -band 0xFF); $bytes[$off + 3] = [byte]($v -band 0xFF)
}
function BandName($b) { switch ($b) { 0 { '2,4 ГГц' } 1 { '5 ГГц' } default { 'авто' } } }

Write-Host '=== RamAuto: точка доступа магнитолы ===' -ForegroundColor Cyan
Remove-Item $work -ErrorAction SilentlyContinue

# 1. Подключение
& $adb start-server | Out-Null
if (-not ((& $adb devices) | Select-String "`tdevice$")) {
    $ip = Read-Host 'Магнитола не найдена по USB. Введите IP:порт (например 192.168.43.1:5555)'
    if ($ip) { & $adb connect $ip | Out-Null; Start-Sleep 2 }
}
if (-not ((& $adb devices) | Select-String "`tdevice$")) { Quit 'Нет подключения к магнитоле.' }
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

if ((RootSh 'id') -notmatch 'uid=0') { Quit 'Нет root-доступа. Разрешите root для Shell в Magisk и запустите снова.' }
if ((Adb @('shell', 'getprop ro.build.version.sdk')).Trim() -ne '28') { Quit 'Скрипт рассчитан только на Android 9 (SDK 28).' }
if ((RootSh "ls $CONF") -notmatch 'softap.conf') { Quit "Файл $CONF не найден - менять нечего." }

# 2. Забрать текущий файл
RootSh "cat $CONF > $TMP; chmod 666 $TMP" | Out-Null
Remove-Item $work -ErrorAction SilentlyContinue
Adb @('pull', $TMP, $work) | Out-Null
RootSh "rm -f $TMP" | Out-Null
if (-not (Test-Path $work)) { Quit 'Не удалось скопировать файл с магнитолы.' }
try { $c = ReadConf $work } catch { Remove-Item $work; Quit "Файл в незнакомом формате, ничего не изменено: $_" }
Write-Host ("Сейчас: диапазон {0}, канал {1}" -f (BandName $c.Band), $(if ($c.Channel -eq 0) { 'авто' } else { $c.Channel }))

# 3. Подготовить новый файл
if ($Mode -eq 'restore') {
    if (-not (Test-Path $backup)) { Remove-Item $work; Quit 'Резервной копии нет - восстанавливать нечего.' }
    try { $null = ReadConf $backup } catch { Remove-Item $work; Quit "Резервная копия повреждена: $_" }
    Copy-Item $backup $work -Force
    Write-Host 'Восстанавливаю исходные настройки...'
} else {
    if ($c.Band -eq 1 -and $c.Channel -eq $Channel) { Remove-Item $work; Write-Host 'Уже стоит 5 ГГц - ничего менять не нужно.' -ForegroundColor Green; Read-Host 'Enter - выход'; exit 0 }
    if (-not (Test-Path $backup)) { Copy-Item $work $backup; Write-Host "Резервная копия: $backup" }
    SetInt $c.Bytes $c.BandOffset 1
    SetInt $c.Bytes ($c.BandOffset + 4) $Channel
    [System.IO.File]::WriteAllBytes($work, $c.Bytes)
    Write-Host "Ставлю: диапазон 5 ГГц, канал $Channel"
}
$expected = [System.IO.File]::ReadAllBytes($work)

# 4. Записать на магнитолу (владелец, права и SELinux-метка файла сохраняются)
Adb @('push', $work, $TMP) | Out-Null
RootSh "cat $TMP > $CONF; rm -f $TMP; sync" | Out-Null

# 5. Проверка
RootSh "cat $CONF > $TMP; chmod 666 $TMP" | Out-Null
$check = Join-Path $here 'softap.conf.check'
Remove-Item $check -ErrorAction SilentlyContinue
Adb @('pull', $TMP, $check) | Out-Null
RootSh "rm -f $TMP" | Out-Null
$ok = (Test-Path $check) -and ([Convert]::ToBase64String([System.IO.File]::ReadAllBytes($check)) -eq [Convert]::ToBase64String($expected))
Remove-Item $check, $work -ErrorAction SilentlyContinue
if (-not $ok) { Quit 'Проверка не прошла: файл на магнитоле не совпадает. Запустите восстановление (RamAuto-Hotspot-Restore.bat).' }
Write-Host 'Записано и проверено.' -ForegroundColor Green

# 6. Перезагрузка - Android читает этот файл при запуске
$r = Read-Host 'Перезагрузить магнитолу сейчас? (Y/N)'
if ($r -match '^[YyДд]') { Adb @('reboot') | Out-Null; Write-Host 'Магнитола перезагружается.' }
else { Write-Host 'Изменения вступят в силу после перезагрузки магнитолы.' }
Read-Host 'Enter - закрыть'

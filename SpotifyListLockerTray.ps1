#requires -version 5.1
<#
    Spotify List Locker
    ----------------
    Microsoft Store Spotify (ücretsiz hesap) ile çalışır.
    Spotify'ın kendi yerel komut satırı aracını (spotify_cli.exe) kullanarak
    çalma bağlamı hedef çalma listesinden çıktığında listeyi yeniden başlatır
    ve rastgele bir parça seçer.

    Premium, Spicetify veya ikinci bir Spotify kurulumu gerekmez.
#>

[CmdletBinding()]
param(
    [switch]$Once,
    [switch]$Console,
    [switch]$Diagnose
)

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
try { $OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

$script:Root = $PSScriptRoot
if (-not $script:Root) { $script:Root = Split-Path -Parent $MyInvocation.MyCommand.Definition }
$script:ConfigPath = Join-Path $script:Root 'config.json'
$script:LogPath = Join-Path $script:Root 'guard.log'
$script:StartupLnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'SpotifyListLocker.lnk'

$script:CliPath = $null
$script:Mutex = $null
$script:Tray = $null
$script:Paused = $false
$script:Status = ''
$script:LastStatus = ''
$script:LastError = ''
$script:PlayRequestPath = $null
$script:LastCorrectionAt = (Get-Date).AddHours(-1)
$script:CooldownUntil = [DateTime]::MinValue
$script:CorrectionTimes = @()
$script:FirstCorrectionNotified = $false


# ---------------------------------------------------------------------------
# Loglama
# ---------------------------------------------------------------------------

function Write-Log {
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [ValidateSet('INFO', 'WARN', 'ERROR', 'DEBUG')][string]$Level = 'INFO'
    )

    $line = '{0} [{1}] {2}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $Level, $Message

    try {
        if (Test-Path -LiteralPath $script:LogPath) {
            if ((Get-Item -LiteralPath $script:LogPath).Length -gt 1MB) {
                Move-Item -LiteralPath $script:LogPath -Destination ($script:LogPath + '.old') -Force
            }
        }
    } catch {}

    try {
        Add-Content -LiteralPath $script:LogPath -Value $line -Encoding UTF8
    } catch {}

    if ($Console -or $Once -or $Diagnose) {
        Write-Host $line
    }
}


# ---------------------------------------------------------------------------
# Ayar dosyası
# ---------------------------------------------------------------------------

$defaultConfig = [pscustomobject]@{
    playlistUri          = ''
    playlistName         = ''
    checkIntervalSeconds = 4
    autoShuffle          = $true
    repeatContext        = $true
    skipAds              = $true
}

$script:Config = $defaultConfig

if (Test-Path -LiteralPath $script:ConfigPath) {
    try {
        $rawConfig = Get-Content -LiteralPath $script:ConfigPath -Raw -Encoding UTF8
        $userConfig = $rawConfig | ConvertFrom-Json
        foreach ($prop in $userConfig.PSObject.Properties) {
            if ($defaultConfig.PSObject.Properties.Name -contains $prop.Name) {
                $script:Config.($prop.Name) = $prop.Value
            }
        }
    } catch {
        Write-Log "config.json okunamadı, varsayılan ayarlar kullanılıyor: $($_.Exception.Message)" 'WARN'
    }
}

if ($script:Config.playlistUri -cnotmatch '^spotify:playlist:[A-Za-z0-9]{22}$') {
    Write-Log "Geçersiz playlistUri; config.json içindeki playlistUri alanını düzeltin." 'WARN'
    $script:Config.playlistUri = $defaultConfig.playlistUri
}
if (-not $script:Config.playlistUri) {
    Write-Log "Hedef çalma listesi ayarlı değil. config.json içindeki playlistUri alanını doldurun." 'ERROR'
    try {
        Add-Type -AssemblyName System.Windows.Forms
        [void][System.Windows.Forms.MessageBox]::Show(
            "Hedef çalma listesi ayarlı değil.`r`n`r`nconfig.json dosyasındaki playlistUri alanına bir Spotify çalma listesi URI'si yazın.`r`nÖrnek: spotify:playlist:XXXXXXXXXXXXXXXXXXXXXX",
            'Spotify List Locker',
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Warning
        )
    } catch {}
    exit 1
}

$script:Config.playlistName = ([string]$script:Config.playlistName).Trim()
if (-not $script:Config.playlistName) { $script:Config.playlistName = $defaultConfig.playlistName }

try { $script:Config.checkIntervalSeconds = [int]$script:Config.checkIntervalSeconds } catch { $script:Config.checkIntervalSeconds = 4 }
if ($script:Config.checkIntervalSeconds -lt 2) { $script:Config.checkIntervalSeconds = 2 }
if ($script:Config.checkIntervalSeconds -gt 60) { $script:Config.checkIntervalSeconds = 60 }

if ($script:Config.autoShuffle -isnot [bool]) { $script:Config.autoShuffle = $true }
if ($script:Config.repeatContext -isnot [bool]) { $script:Config.repeatContext = $true }
if ($script:Config.skipAds -isnot [bool]) { $script:Config.skipAds = $true }


# ---------------------------------------------------------------------------
# Spotify CLI
# ---------------------------------------------------------------------------

function Resolve-CliPath {
    if ($script:CliPath -and (Test-Path -LiteralPath $script:CliPath)) {
        return $script:CliPath
    }

    $cmd = Get-Command 'spotify_cli.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd -and $cmd.Source -and (Test-Path -LiteralPath $cmd.Source)) {
        $script:CliPath = $cmd.Source
        return $script:CliPath
    }

    $pkg = Get-AppxPackage -Name 'SpotifyAB.SpotifyMusic' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($pkg) {
        $candidate = Join-Path $pkg.InstallLocation 'spotify_cli.exe'
        if (Test-Path -LiteralPath $candidate) {
            $script:CliPath = $candidate
            return $script:CliPath
        }
    }

    throw 'spotify_cli.exe bulunamadı. Microsoft Store Spotify kurulu ve güncel mi?'
}

function Invoke-Cli {
    param(
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [switch]$IgnoreExitCode
    )

    $cli = Resolve-CliPath
    $raw = & $cli @Arguments 2>&1
    $code = $LASTEXITCODE
    if ($null -eq $code) { $code = 0 }
    $text = (($raw | ForEach-Object { "$_" }) -join "`n").Trim()

    if ($code -ne 0 -and -not $IgnoreExitCode) {
        throw ("spotify_cli {0} başarısız (kod {1}): {2}" -f ($Arguments -join ' '), $code, $text)
    }

    return [pscustomobject]@{ Code = $code; Text = $text }
}

function Get-NowPlaying {
    $result = Invoke-Cli -Arguments @('now-playing', '--format', 'json')
    if (-not $result.Text) { return $null }
    $obj = $result.Text | ConvertFrom-Json
    if (-not $obj) { return $null }
    return $obj.currently_playing
}

function Get-DevicesInfo {
    $result = Invoke-Cli -Arguments @('devices', '--format', 'json')
    if (-not $result.Text) { return $null }
    return ($result.Text | ConvertFrom-Json)
}

function Get-LocalDevice {
    param($DevicesInfo)

    if (-not $DevicesInfo) { return $null }
    $all = @($DevicesInfo.devices)
    if ($all.Count -eq 0) { return $null }

    $self = @($all | Where-Object { $_.is_self -eq $true })
    if ($self.Count -gt 0) {
        $activeSelf = $self | Where-Object { $_.is_active -eq $true } | Select-Object -First 1
        if ($activeSelf) { return $activeSelf }
        return $self[0]
    }

    $local = @($all | Where-Object { $_.is_local -eq $true })
    if ($local.Count -gt 0) {
        $activeLocal = $local | Where-Object { $_.is_active -eq $true } | Select-Object -First 1
        if ($activeLocal) { return $activeLocal }
        return $local[0]
    }

    return $null
}

function Get-QueueInfo {
    $result = Invoke-Cli -Arguments @('queue', 'list', '--format', 'json')
    if (-not $result.Text) { return $null }
    return ($result.Text | ConvertFrom-Json)
}

function Resolve-SpotifyExe {
    try {
        $pkg = Get-AppxPackage -Name 'SpotifyAB.SpotifyMusic' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($pkg) {
            $candidate = Join-Path $pkg.InstallLocation 'Spotify.exe'
            if (Test-Path -LiteralPath $candidate) { return $candidate }
        }
        $cmd = Get-Command 'Spotify.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cmd -and $cmd.Source) { return $cmd.Source }
    } catch {}
    return $null
}

function Get-LocalContextUri {
    try {
        if (-not $script:PlayRequestPath -or -not (Test-Path -LiteralPath $script:PlayRequestPath)) {
            $script:PlayRequestPath = $null
            $pkg = Get-AppxPackage -Name 'SpotifyAB.SpotifyMusic' -ErrorAction SilentlyContinue | Select-Object -First 1
            if (-not $pkg) { return $null }

            $usersRoot = Join-Path $env:LOCALAPPDATA ("Packages\{0}\LocalState\Spotify\Users" -f $pkg.PackageFamilyName)
            if (-not (Test-Path -LiteralPath $usersRoot)) { return $null }

            $file = Get-ChildItem -LiteralPath $usersRoot -Recurse -Filter 'list_player_play_request' -File -ErrorAction SilentlyContinue |
                Sort-Object LastWriteTime -Descending | Select-Object -First 1
            if (-not $file) { return $null }
            $script:PlayRequestPath = $file.FullName
        }

        $fi = Get-Item -LiteralPath $script:PlayRequestPath -ErrorAction Stop
        if (((Get-Date) - $fi.LastWriteTime).TotalSeconds -gt 120) { return $null }

        $fs = [System.IO.File]::Open($fi.FullName, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        try {
            $reader = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8)
            $text = $reader.ReadToEnd()
        } finally {
            $fs.Dispose()
        }

        $match = [regex]::Match($text, 'spotify:(?:playlist|album|artist|station|collection|show|episode):[A-Za-z0-9]+')
        if ($match.Success) { return $match.Value }
    } catch {
        $script:PlayRequestPath = $null
    }
    return $null
}

function Set-RepeatAndShuffle {
    if ($script:Config.repeatContext) {
        $result = Invoke-Cli -Arguments @('repeat', 'context') -IgnoreExitCode
        if ($result.Code -ne 0) {
            Write-Log "Repeat context ayarlanamadı: $($result.Text)" 'WARN'
        }
    }

    if ($script:Config.autoShuffle) {
        $result = Invoke-Cli -Arguments @('shuffle', 'on') -IgnoreExitCode
        if ($result.Code -ne 0) {
            Start-Sleep -Milliseconds 600
            $result = Invoke-Cli -Arguments @('shuffle', 'on') -IgnoreExitCode
        }
        if ($result.Code -ne 0) {
            Write-Log "Shuffle açılamadı: $($result.Text)" 'WARN'
        }
    }
}

function Start-PlaylistAtRandom {
    Write-Log ("Hedef liste başlatılıyor: {0}" -f $script:Config.playlistName)
    Invoke-Cli -Arguments @('play', $script:Config.playlistUri) | Out-Null
    Start-Sleep -Milliseconds 900

    # Rastgele seçimden önce sırayı netleştir.
    Invoke-Cli -Arguments @('shuffle', 'off') -IgnoreExitCode | Out-Null

    $queue = $null
    $nextTracks = @()
    for ($attempt = 0; $attempt -lt 8; $attempt++) {
        Start-Sleep -Milliseconds 500
        try { $queue = Get-QueueInfo } catch { $queue = $null }
        if ($queue -and $queue.PSObject.Properties.Name -contains 'next_tracks' -and $queue.next_tracks) {
            $nextTracks = @($queue.next_tracks)
            if ($nextTracks.Count -gt 0) { break }
        }
    }

    $current = $null
    try { $current = Get-NowPlaying } catch { }

    if ($nextTracks.Count -eq 0) {
        Write-Log "Kuyruk okunamadı; liste baştan oynatılıyor." 'WARN'
        Set-RepeatAndShuffle
        try { return (Get-NowPlaying) } catch { return $null }
    }

    $candidates = New-Object System.Collections.ArrayList
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $queueIndex = 0

    foreach ($track in $nextTracks) {
        $uri = [string]$track.uri
        if ($uri -cmatch '^spotify:track:[A-Za-z0-9]{22}$') {
            $isContextTrack = $true
            if ($track.PSObject.Properties.Name -contains 'provider' -and $track.provider) {
                $isContextTrack = ([string]$track.provider -eq 'context')
            }
            if ($isContextTrack -and $seen.Add($uri)) {
                [void]$candidates.Add([pscustomobject]@{
                    Uri   = $uri
                    Index = $queueIndex
                    Name  = [string]$track.name
                    Artist = [string]$track.artist
                })
            }
        }
        $queueIndex++
    }

    # play komutu listenin ilk parçasından başlar; bu parçayı da adaya ekle.
    if ($current -and ([string]$current.uri) -cmatch '^spotify:track:[A-Za-z0-9]{22}$') {
        if ($seen.Add([string]$current.uri)) {
            [void]$candidates.Add([pscustomobject]@{
                Uri    = [string]$current.uri
                Index  = -1
                Name   = [string]$current.description
                Artist = ''
            })
        }
    }

    if ($candidates.Count -eq 0) {
        Write-Log "Oynatılabilir parça bulunamadı; liste baştan oynatılıyor." 'WARN'
        Set-RepeatAndShuffle
        try { return (Get-NowPlaying) } catch { return $null }
    }

    $pick = Get-Random -InputObject $candidates.ToArray()
    Write-Log ("Rastgele parça: {0} ({1})" -f $pick.Name, $pick.Uri)

    if ($current -and ([string]$current.uri) -eq $pick.Uri) {
        Write-Log "Seçilen parça zaten çalıyor."
    } elseif ($pick.Index -ge 0) {
        if ($pick.Index -gt 0) {
            Invoke-Cli -Arguments @('queue', 'move', [string]$pick.Index, '0') | Out-Null
        }
        Invoke-Cli -Arguments @('next') | Out-Null
    } else {
        Invoke-Cli -Arguments @('next') | Out-Null
    }

    Start-Sleep -Milliseconds 1000
    Set-RepeatAndShuffle
    Start-Sleep -Milliseconds 300

    try { return (Get-NowPlaying) } catch { return $null }
}


# ---------------------------------------------------------------------------
# Durum ve bildirimler
# ---------------------------------------------------------------------------

function Get-TrackLabel {
    param($NowPlaying)
    if (-not $NowPlaying) { return '' }
    $label = [string]$NowPlaying.description
    if (-not $label) { $label = [string]$NowPlaying.uri }
    if ($label.Length -gt 50) { $label = $label.Substring(0, 47) + '...' }
    return $label
}

function Set-Status {
    param([string]$Text)

    $script:Status = $Text

    if ($script:Tray) {
        try {
            $script:Tray.StatusItem.Text = 'Durum: ' + $Text.Replace('&', '&&')
            $tip = 'Spotify List Locker - ' + $Text
            if ($tip.Length -gt 63) { $tip = $tip.Substring(0, 60) + '...' }
            $script:Tray.Notify.Text = $tip
        } catch {}
    }

    if ($script:LastStatus -ne $Text) {
        $script:LastStatus = $Text
        if ($Once -or $Diagnose) { Write-Host "STATUS: $Text" }
    }
}

function Show-Notification {
    param(
        [string]$Title,
        [string]$Text,
        [ValidateSet('Info', 'Warning', 'Error')][string]$Kind = 'Info'
    )

    if (-not $script:Tray -or -not $script:Tray.Notify) { return }
    try {
        $icon = switch ($Kind) {
            'Warning' { [System.Windows.Forms.ToolTipIcon]::Warning }
            'Error'   { [System.Windows.Forms.ToolTipIcon]::Error }
            default   { [System.Windows.Forms.ToolTipIcon]::Info }
        }
        $script:Tray.Notify.ShowBalloonTip(3000, $Title, $Text, $icon)
    } catch {}
}


# ---------------------------------------------------------------------------
# Ana kontrol
# ---------------------------------------------------------------------------

function Invoke-GuardTick {
    param([switch]$Force)

    if ($script:Paused -and -not $Force) {
        Set-Status 'Duraklatıldı'
        return
    }

    if (-not $Force -and (Get-Date) -lt $script:CooldownUntil) {
        return
    }

    $now = $null
    try {
        $now = Get-NowPlaying
        $script:LastError = ''
    } catch {
        $message = $_.Exception.Message
        if ($message -match 'bulunamadı|not found') {
            Set-Status 'CLI bulunamadı'
        } else {
            Set-Status 'Spotify kapalı'
        }
        if ($script:LastError -ne $message) {
            Write-Log "Spotify CLI hatası: $message" 'WARN'
            $script:LastError = $message
        }
        return
    }

    if (-not $now -or -not $now.uri) {
        Set-Status 'Çalan bir şey yok'
        return
    }

    if ($script:Config.skipAds -and ([string]$now.uri) -like 'spotify:ad:*') {
        Set-Status 'Reklam çalıyor'
        return
    }

    if ($now.is_playing -ne $true) {
        Set-Status 'Müzik duraklatıldı'
        return
    }

    $contextDescription = [string]$now.context_description
    $localContextUri = Get-LocalContextUri

    $knownContext = $false
    $inPlaylist = $false

    if ($contextDescription) {
        $knownContext = $true
        if ($contextDescription -eq $script:Config.playlistName) { $inPlaylist = $true }
    }

    if ($localContextUri) {
        $knownContext = $true
        if ($localContextUri -eq $script:Config.playlistUri) { $inPlaylist = $true }
    }

    if (-not $knownContext) {
        Set-Status 'Bağlam bilinmiyor'
        return
    }

    if ($inPlaylist) {
        Set-Status (($script:Config.playlistName) + ' • ' + (Get-TrackLabel $now))
        return
    }

    Set-Status ('Düzeltiliyor • ' + $contextDescription)

    if (-not $Force -and ((Get-Date) - $script:LastCorrectionAt).TotalSeconds -lt 6) {
        return
    }

    # 5 dakika içinde 8'den fazla düzeltme olduysa kısa bir mola ver.
    $cutoff = (Get-Date).AddMinutes(-5)
    $script:CorrectionTimes = @($script:CorrectionTimes | Where-Object { $_ -gt $cutoff })
    if (-not $Force -and $script:CorrectionTimes.Count -ge 8) {
        $script:CooldownUntil = (Get-Date).AddMinutes(2)
        Write-Log "Çok sık düzeltme algılandı; 2 dakika bekleniyor." 'WARN'
        Set-Status '2 dk beklemede'
        Show-Notification 'Spotify List Locker' 'Çok sık düzeltme algılandı; 2 dakika bekliyorum.' 'Warning'
        return
    }

    # Sadece bu bilgisayar aktif cihazsa müdahale et.
    try {
        $devicesInfo = Get-DevicesInfo
        $localDevice = Get-LocalDevice $devicesInfo
        if (-not $localDevice) {
            Set-Status 'Yerel cihaz bulunamadı'
            Write-Log "Yerel Spotify cihazı bulunamadı; düzeltme atlandı." 'WARN'
            return
        }
        if ($localDevice.PSObject.Properties.Name -contains 'is_active' -and $localDevice.is_active -ne $true) {
            Set-Status 'Başka cihazda çalıyor'
            return
        }
    } catch {
        Set-Status 'Cihaz bilgisi alınamadı'
        Write-Log "Cihaz bilgisi alınamadı: $($_.Exception.Message)" 'WARN'
        return
    }

    $script:LastCorrectionAt = Get-Date
    $script:CorrectionTimes += Get-Date

    Write-Log ("Hedef liste dışına çıkıldı: ctx='{0}' local='{1}' parça='{2}'" -f $contextDescription, $localContextUri, $now.uri)

    try {
        $after = Start-PlaylistAtRandom
        $ok = $false

        if ($after) {
            $afterContext = [string]$after.context_description
            $afterLocal = Get-LocalContextUri
            if ($afterContext -eq $script:Config.playlistName) { $ok = $true }
            elseif ($afterLocal -eq $script:Config.playlistUri) { $ok = $true }
        }

        if ($ok) {
            Set-Status (($script:Config.playlistName) + ' • ' + (Get-TrackLabel $after))
            Write-Log ("Düzeltildi: {0} | ctx='{1}'" -f $after.description, $after.context_description)
            if (-not $script:FirstCorrectionNotified) {
                Show-Notification 'Spotify List Locker' (($script:Config.playlistName) + ' listesine dönüldü.') 'Info'
                $script:FirstCorrectionNotified = $true
            }
        } else {
            $afterJson = ''
            try { $afterJson = $after | ConvertTo-Json -Compress } catch {}
            Write-Log "Düzeltme doğrulanamadı: $afterJson" 'WARN'
            Set-Status 'Doğrulanamadı'
        }
    } catch {
        Write-Log "Düzeltme hatası: $($_.Exception.Message)" 'ERROR'
        Set-Status 'Hata (log)'
        Show-Notification 'Spotify List Locker' 'Düzeltme başarısız. Loglara bakın.' 'Error'
    }
}


# ---------------------------------------------------------------------------
# Başlangıçta çalıştırma
# ---------------------------------------------------------------------------

function Test-Autostart {
    return (Test-Path -LiteralPath $script:StartupLnk)
}

function Set-Autostart {
    param([bool]$Enable)

    if ($Enable) {
        $startup = [Environment]::GetFolderPath('Startup')
        $lnk = Join-Path $startup 'SpotifyListLocker.lnk'
        $wscript = Join-Path $env:WINDIR 'System32\wscript.exe'
        $launcher = Join-Path $script:Root 'Start.vbs'

        $shell = New-Object -ComObject WScript.Shell
        $shortcut = $shell.CreateShortcut($lnk)
        $shortcut.TargetPath = $wscript
        $shortcut.Arguments = '"' + $launcher + '"'
        $shortcut.WorkingDirectory = $script:Root
        $shortcut.Description = 'Spotify List Locker'
        $shortcut.IconLocation = (Join-Path $env:WINDIR 'System32\shell32.dll') + ',220'
        $shortcut.Save()

        Write-Log 'Başlangıç kısayolu oluşturuldu.'
    } else {
        if (Test-Path -LiteralPath $script:StartupLnk) {
            Remove-Item -LiteralPath $script:StartupLnk -Force
        }
        Write-Log 'Başlangıç kısayolu kaldırıldı.'
    }
}


# ---------------------------------------------------------------------------
# Tray uygulaması
# ---------------------------------------------------------------------------

function Start-Tray {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'Spotify List Locker'
    $form.ShowInTaskbar = $false
    $form.ShowIcon = $false
    $form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
    $form.StartPosition = [System.Windows.Forms.FormStartPosition]::Manual
    $form.Location = New-Object System.Drawing.Point(-32000, -32000)
    $form.Size = New-Object System.Drawing.Size(1, 1)
    $form.Opacity = 0
    $form.Visible = $false

    $notify = New-Object System.Windows.Forms.NotifyIcon
    $icon = $null
    try {
        $spotifyExe = Resolve-SpotifyExe
        if ($spotifyExe -and (Test-Path -LiteralPath $spotifyExe)) {
            $icon = [System.Drawing.Icon]::ExtractAssociatedIcon($spotifyExe)
        }
    } catch {}
    if ($icon) { $notify.Icon = $icon } else { $notify.Icon = [System.Drawing.SystemIcons]::Application }
    $notify.Text = 'Spotify List Locker'
    $notify.Visible = $true

    $menu = New-Object System.Windows.Forms.ContextMenuStrip
    $statusItem = New-Object System.Windows.Forms.ToolStripMenuItem('Durum: başlatılıyor')
    $statusItem.Enabled = $false
    [void]$menu.Items.Add($statusItem)
    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))

    $forceItem = New-Object System.Windows.Forms.ToolStripMenuItem(("Şimdi {0} listesine dön" -f $script:Config.playlistName))
    $pauseItem = New-Object System.Windows.Forms.ToolStripMenuItem('Duraklat')
    $autostartItem = New-Object System.Windows.Forms.ToolStripMenuItem('Başlangıçta çalıştır')
    $autostartItem.Checked = Test-Autostart
    $logItem = New-Object System.Windows.Forms.ToolStripMenuItem('Logları aç')
    $folderItem = New-Object System.Windows.Forms.ToolStripMenuItem('Klasörü aç')
    $exitItem = New-Object System.Windows.Forms.ToolStripMenuItem('Çıkış')

    [void]$menu.Items.Add($forceItem)
    [void]$menu.Items.Add($pauseItem)
    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    [void]$menu.Items.Add($autostartItem)
    [void]$menu.Items.Add($logItem)
    [void]$menu.Items.Add($folderItem)
    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    [void]$menu.Items.Add($exitItem)

    $notify.ContextMenuStrip = $menu

    $timer = New-Object System.Windows.Forms.Timer
    $timer.Interval = [int]($script:Config.checkIntervalSeconds * 1000)

    $script:Tray = [pscustomobject]@{
        Form         = $form
        Notify       = $notify
        Menu         = $menu
        StatusItem   = $statusItem
        PauseItem    = $pauseItem
        AutostartItem = $autostartItem
        Timer        = $timer
        Icon         = $icon
    }

    $forceItem.Add_Click({
        try { Invoke-GuardTick -Force } catch { Write-Log "Manuel düzeltme hatası: $($_.Exception.Message)" 'ERROR' }
    })

    $pauseItem.Add_Click({
        $script:Paused = -not $script:Paused
        $script:Tray.PauseItem.Checked = $script:Paused
        $script:Tray.PauseItem.Text = if ($script:Paused) { 'Devam et' } else { 'Duraklat' }
        if ($script:Paused) {
            Set-Status 'Duraklatıldı'
            Write-Log 'Kullanıcı guardı duraklattı.'
        } else {
            Write-Log 'Kullanıcı guardı devam ettirdi.'
            try { Invoke-GuardTick } catch { Write-Log "Devam hatası: $($_.Exception.Message)" 'ERROR' }
        }
    })

    $autostartItem.Add_Click({
        $enable = -not $script:Tray.AutostartItem.Checked
        try {
            Set-Autostart -Enable $enable
            $script:Tray.AutostartItem.Checked = $enable
            if ($enable) {
                Show-Notification 'Spotify List Locker' 'Başlangıçta çalışacak.' 'Info'
            } else {
                Show-Notification 'Spotify List Locker' 'Başlangıçtan kaldırıldı.' 'Info'
            }
        } catch {
            Write-Log "Başlangıç ayarı hatası: $($_.Exception.Message)" 'ERROR'
            Show-Notification 'Spotify List Locker' 'Başlangıç ayarı değiştirilemedi.' 'Error'
        }
    })

    $logItem.Add_Click({
        if (Test-Path -LiteralPath $script:LogPath) {
            Start-Process notepad.exe -ArgumentList ('"' + $script:LogPath + '"')
        } else {
            Show-Notification 'Spotify List Locker' 'Henüz log dosyası yok.' 'Info'
        }
    })

    $folderItem.Add_Click({
        Start-Process explorer.exe -ArgumentList ('"' + $script:Root + '"')
    })

    $exitItem.Add_Click({
        try { $script:Tray.Timer.Stop() } catch {}
        try { $script:Tray.Notify.Visible = $false; $script:Tray.Notify.Dispose() } catch {}
        try { $script:Tray.Form.Close() } catch {}
        [System.Windows.Forms.Application]::Exit()
    })

    $notify.Add_DoubleClick({
        try { Invoke-Cli -Arguments @('open') -IgnoreExitCode | Out-Null } catch {}
    })

    $timer.Add_Tick({
        try { Invoke-GuardTick } catch { Write-Log "Zamanlayıcı hatası: $($_.Exception.Message)" 'ERROR' }
    })

    $form.Add_Shown({
        try {
            $timer.Start()
            Show-Notification 'Spotify List Locker' 'Çalışıyor. Tray simgesine sağ tıklayın.' 'Info'
            Invoke-GuardTick
        } catch {
            Write-Log "Başlangıç hatası: $($_.Exception.Message)" 'ERROR'
        }
    })

    try {
        [System.Windows.Forms.Application]::Run($form)
    } finally {
        try { $timer.Stop(); $timer.Dispose() } catch {}
        try { $notify.Visible = $false; $notify.Dispose() } catch {}
        try { $form.Dispose() } catch {}
        if ($icon) { try { $icon.Dispose() } catch {} }
        $script:Tray = $null
    }
}


# ---------------------------------------------------------------------------
# Ana akış
# ---------------------------------------------------------------------------

Write-Log '============================================================'
Write-Log 'Spotify List Locker başlatılıyor.'
Write-Log ("Kök klasör: {0}" -f $script:Root)
Write-Log ("Ayarlar: {0}" -f ($script:Config | ConvertTo-Json -Compress))

try {
    $cliPath = Resolve-CliPath
    Write-Log ("Spotify CLI: {0}" -f $cliPath)
} catch {
    Write-Log ("Spotify CLI bulunamadı: {0}" -f $_.Exception.Message) 'ERROR'
    if ($Once -or $Diagnose) {
        Write-Host $_.Exception.Message
        exit 1
    }
    Add-Type -AssemblyName System.Windows.Forms
    [void][System.Windows.Forms.MessageBox]::Show(
        "spotify_cli.exe bulunamadı.`n`nMicrosoft Store Spotify'ın kurulu ve giriş yapılmış olduğundan emin olun.",
        'Spotify List Locker',
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Error
    )
    exit 1
}

if ($Diagnose) {
    Write-Host ''
    Write-Host '--- Spotify List Locker teşhis ---'
    Write-Host ("Kök       : {0}" -f $script:Root)
    Write-Host ("CLI       : {0}" -f $cliPath)
    Write-Host ("Ayarlar   : {0}" -f ($script:Config | ConvertTo-Json -Compress))
    Write-Host ("Başlangıç : {0}" -f (Test-Autostart))

    try { Write-Host ('Durum     : ' + (Invoke-Cli -Arguments @('status')).Text) } catch { Write-Host ("Durum     : HATA - {0}" -f $_.Exception.Message) }
    try { Write-Host ('Hesap     : ' + (Invoke-Cli -Arguments @('me', '--format', 'json')).Text) } catch { Write-Host ("Hesap     : HATA - {0}" -f $_.Exception.Message) }
    try { Write-Host ('Cihazlar  : ' + (Invoke-Cli -Arguments @('devices', '--format', 'json')).Text) } catch { Write-Host ("Cihazlar  : HATA - {0}" -f $_.Exception.Message) }
    try { Write-Host ('Çalan     : ' + (Invoke-Cli -Arguments @('now-playing', '--format', 'json')).Text) } catch { Write-Host ("Çalan     : HATA - {0}" -f $_.Exception.Message) }
    Write-Host ("Yerel bağlam: {0}" -f (Get-LocalContextUri))
    exit 0
}

if ($Once) {
    Write-Log 'Tek seferlik kontrol çalıştırılıyor...'
    try {
        Invoke-GuardTick -Force
    } catch {
        Write-Log ("Tek seferlik kontrol hatası: {0}" -f $_.Exception.Message) 'ERROR'
    }
    try {
        $final = Get-NowPlaying
        if ($final) { Write-Host ('SON DURUM: ' + ($final | ConvertTo-Json -Compress)) }
    } catch {}
    exit 0
}

# Tek kopya çalışsın.
$script:Mutex = New-Object System.Threading.Mutex($false, 'Local\SpotifyListLocker')
$owned = $false
try {
    $owned = $script:Mutex.WaitOne(0)
} catch [System.Threading.AbandonedMutexException] {
    $owned = $true
}

if (-not $owned) {
    Write-Log 'Başka bir Spotify List Locker zaten çalışıyor.' 'WARN'
    try { $script:Mutex.Dispose() } catch {}
    exit 0
}

try {
    Start-Tray
} catch {
    Write-Log ("Tray başlatılamadı: {0}" -f $_.Exception.Message) 'ERROR'
} finally {
    try { $script:Mutex.ReleaseMutex() } catch {}
    try { $script:Mutex.Dispose() } catch {}
}

#requires -version 5.1
<#
    Spotify List Locker - Ortak motor
    ------------------------------
    Bu dosya doğrudan çalıştırılmaz; arayüz ve diğer başlatıcılar tarafından
    dot-source edilir. Tray uygulamasında test edilmiş mantığın aynısını içerir.
#>

function Initialize-Engine {
    param([Parameter(Mandatory = $true)][string]$Root)

    $script:EngineRoot = $Root
    $script:EngineLogPath = Join-Path $Root 'guard.log'
    $script:EngineCliPath = $null
    $script:EnginePlayRequestPath = $null

    try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

    # Log dosyası 1 MB'ı geçtiyse yedekle.
    try {
        if (Test-Path -LiteralPath $script:EngineLogPath) {
            if ((Get-Item -LiteralPath $script:EngineLogPath).Length -gt 1MB) {
                Move-Item -LiteralPath $script:EngineLogPath -Destination ($script:EngineLogPath + '.old') -Force
            }
        }
    } catch {}
}

function Write-EngineLog {
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [ValidateSet('INFO', 'WARN', 'ERROR', 'DEBUG')][string]$Level = 'INFO'
    )

    if (-not $script:EngineLogPath) { return }
    $line = '{0} [{1}] {2}' -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $Level, $Message

    for ($attempt = 0; $attempt -lt 3; $attempt++) {
        try {
            Add-Content -LiteralPath $script:EngineLogPath -Value $line -Encoding UTF8
            return
        } catch {
            Start-Sleep -Milliseconds 60
        }
    }
}


# ---------------------------------------------------------------------------
# Spotify CLI
# ---------------------------------------------------------------------------

function Resolve-CliPath {
    if ($script:EngineCliPath -and (Test-Path -LiteralPath $script:EngineCliPath)) {
        return $script:EngineCliPath
    }

    $cmd = Get-Command 'spotify_cli.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd -and $cmd.Source -and (Test-Path -LiteralPath $cmd.Source)) {
        $script:EngineCliPath = $cmd.Source
        return $script:EngineCliPath
    }

    $pkg = Get-AppxPackage -Name 'SpotifyAB.SpotifyMusic' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($pkg) {
        $candidate = Join-Path $pkg.InstallLocation 'spotify_cli.exe'
        if (Test-Path -LiteralPath $candidate) {
            $script:EngineCliPath = $candidate
            return $script:EngineCliPath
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

function Get-Playlists {
    $result = Invoke-Cli -Arguments @('library', 'list', '--type', 'playlist', '--limit', '200', '--format', 'json')
    if (-not $result.Text) { return @() }

    $obj = $result.Text | ConvertFrom-Json
    $out = New-Object System.Collections.ArrayList

    foreach ($item in @($obj.items)) {
        if (-not $item) { continue }
        $uri = [string]$item.uri
        if ($uri -cmatch '^spotify:playlist:[A-Za-z0-9]{22}$') {
            [void]$out.Add([pscustomobject]@{
                Uri  = $uri
                Name = [string]$item.name
            })
        }
    }

    return $out.ToArray()
}

function Get-LocalContextUri {
    try {
        if (-not $script:EnginePlayRequestPath -or -not (Test-Path -LiteralPath $script:EnginePlayRequestPath)) {
            $script:EnginePlayRequestPath = $null
            $pkg = Get-AppxPackage -Name 'SpotifyAB.SpotifyMusic' -ErrorAction SilentlyContinue | Select-Object -First 1
            if (-not $pkg) { return $null }

            $usersRoot = Join-Path $env:LOCALAPPDATA ("Packages\{0}\LocalState\Spotify\Users" -f $pkg.PackageFamilyName)
            if (-not (Test-Path -LiteralPath $usersRoot)) { return $null }

            $file = Get-ChildItem -LiteralPath $usersRoot -Recurse -Filter 'list_player_play_request' -File -ErrorAction SilentlyContinue |
                Sort-Object LastWriteTime -Descending | Select-Object -First 1
            if (-not $file) { return $null }
            $script:EnginePlayRequestPath = $file.FullName
        }

        $fi = Get-Item -LiteralPath $script:EnginePlayRequestPath -ErrorAction Stop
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
        $script:EnginePlayRequestPath = $null
    }
    return $null
}

function Get-TrackLabel {
    param($NowPlaying)
    if (-not $NowPlaying) { return '' }
    $label = [string]$NowPlaying.description
    if (-not $label) { $label = [string]$NowPlaying.uri }
    if ($label.Length -gt 50) { $label = $label.Substring(0, 47) + '...' }
    return $label
}


# ---------------------------------------------------------------------------
# Düzeltme işlemleri
# ---------------------------------------------------------------------------

function Set-RepeatMode {
    param([bool]$RepeatContext = $true)

    $mode = if ($RepeatContext) { 'context' } else { 'off' }
    $result = Invoke-Cli -Arguments @('repeat', $mode) -IgnoreExitCode
    if ($result.Code -ne 0) {
        Write-EngineLog ("Repeat {0} ayarlanamadı: {1}" -f $mode, $result.Text) 'WARN'
    }
}

function Set-ShuffleMode {
    param([bool]$Enabled = $true)

    $mode = if ($Enabled) { 'on' } else { 'off' }
    $result = Invoke-Cli -Arguments @('shuffle', $mode) -IgnoreExitCode
    if ($result.Code -ne 0 -and $Enabled) {
        Start-Sleep -Milliseconds 600
        $result = Invoke-Cli -Arguments @('shuffle', $mode) -IgnoreExitCode
    }
    if ($result.Code -ne 0) {
        Write-EngineLog ("Shuffle {0} ayarlanamadı: {1}" -f $mode, $result.Text) 'WARN'
    }
}

function Set-RepeatAndShuffle {
    param(
        [bool]$AutoShuffle = $true,
        [bool]$RepeatContext = $true
    )

    Set-RepeatMode -RepeatContext $RepeatContext
    Set-ShuffleMode -Enabled $AutoShuffle
}

function Start-PlaylistAtRandom {
    param(
        [Parameter(Mandatory = $true)][string]$PlaylistUri,
        [bool]$AutoShuffle = $true,
        [bool]$RepeatContext = $true
    )

    Write-EngineLog "Liste başlatılıyor: $PlaylistUri"
    Invoke-Cli -Arguments @('play', $PlaylistUri) | Out-Null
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
        Write-EngineLog "Kuyruk okunamadı; liste baştan oynatılıyor." 'WARN'
        Set-RepeatAndShuffle -AutoShuffle $AutoShuffle -RepeatContext $RepeatContext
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
                    Uri    = $uri
                    Index  = $queueIndex
                    Name   = [string]$track.name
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
        Write-EngineLog "Oynatılabilir parça bulunamadı; liste baştan oynatılıyor." 'WARN'
        Set-RepeatAndShuffle -AutoShuffle $AutoShuffle -RepeatContext $RepeatContext
        try { return (Get-NowPlaying) } catch { return $null }
    }

    $pick = Get-Random -InputObject $candidates.ToArray()
    Write-EngineLog ("Rastgele parça: {0} ({1})" -f $pick.Name, $pick.Uri)

    if ($current -and ([string]$current.uri) -eq $pick.Uri) {
        Write-EngineLog "Seçilen parça zaten çalıyor."
    } elseif ($pick.Index -ge 0) {
        if ($pick.Index -gt 0) {
            Invoke-Cli -Arguments @('queue', 'move', [string]$pick.Index, '0') | Out-Null
        }
        Invoke-Cli -Arguments @('next') | Out-Null
    } else {
        Invoke-Cli -Arguments @('next') | Out-Null
    }

    Start-Sleep -Milliseconds 1000
    Set-RepeatAndShuffle -AutoShuffle $AutoShuffle -RepeatContext $RepeatContext
    Start-Sleep -Milliseconds 300

    try { return (Get-NowPlaying) } catch { return $null }
}


# ---------------------------------------------------------------------------
# Sıralı başlatma ve hedefe dönüş
# ---------------------------------------------------------------------------

function Start-PlaylistSequence {
    param(
        [Parameter(Mandatory = $true)][string]$PlaylistUri,
        [bool]$RepeatContext = $true
    )

    Write-EngineLog "Liste başlatılıyor (sıralı): $PlaylistUri"
    Invoke-Cli -Arguments @('play', $PlaylistUri) | Out-Null
    Start-Sleep -Milliseconds 900

    Set-ShuffleMode -Enabled $false
    Set-RepeatMode -RepeatContext $RepeatContext

    # Spotify bazi durumlarda listeyi baslatinca shuffle'i geri aciyor; tekrar kapat.
    Start-Sleep -Milliseconds 500
    Set-ShuffleMode -Enabled $false

    Start-Sleep -Milliseconds 300

    try { return (Get-NowPlaying) } catch { return $null }
}

function Invoke-TargetSwitch {
    param([Parameter(Mandatory = $true)]$State)

    $mode = [string]$State.SelectMode
    if ($mode -ne 'sequential') { $mode = 'random' }

    try {
        if ($mode -eq 'sequential') {
            Write-EngineLog ("Sıralı mod: hedef liste başlatılıyor: {0}" -f $State.PlaylistUri)
            $after = Start-PlaylistSequence -PlaylistUri $State.PlaylistUri -RepeatContext ([bool]$State.RepeatContext)
        } else {
            $after = Start-PlaylistAtRandom -PlaylistUri $State.PlaylistUri -AutoShuffle ([bool]$State.AutoShuffle) -RepeatContext ([bool]$State.RepeatContext)
        }

        $ok = $false

        if ($after) {
            $afterContext = [string]$after.context_description
            $afterLocal = Get-LocalContextUri
            if ($afterContext -eq $State.PlaylistName) { $ok = $true }
            elseif ($afterLocal -eq $State.PlaylistUri) { $ok = $true }
        }

        if ($ok) {
            $State.Corrections = [int]$State.Corrections + 1
            $State.LastCorrectionText = (Get-Date).ToString('HH:mm:ss')
            $State.Status = 'Korunuyor'
            $State.StatusKey = 'listGuarded'
            $State.TrackInfo = (Get-TrackLabel $after)
            $State.TrackUri = [string]$after.uri
            Write-EngineLog ("Düzeltildi: {0} | ctx='{1}'" -f $after.description, $after.context_description)
            return $true
        }

        $afterJson = ''
        try { $afterJson = $after | ConvertTo-Json -Compress } catch {}
        Write-EngineLog "Düzeltme doğrulanamadı: $afterJson" 'WARN'
        $State.Status = 'Doğrulanamadı'
        $State.StatusKey = 'verifyFailed'
        return $false
    } catch {
        Write-EngineLog "Düzeltme hatası: $($_.Exception.Message)" 'ERROR'
        $State.Status = 'Hata (guard.log dosyasına bakın)'
        $State.StatusKey = 'workerError'
        return $false
    }
}


# ---------------------------------------------------------------------------
# Tek kontrol döngüsü (worker)
# ---------------------------------------------------------------------------

function Invoke-EngineTick {
    param(
        [Parameter(Mandatory = $true)]$State,
        [Parameter(Mandatory = $true)]$Ctx
    )

    if ((Get-Date) -lt $Ctx.CooldownUntil) {
        $State.Status = 'Kısa mola (çok sık düzeltme)'
        $State.StatusKey = 'cooldown'
        return
    }

    $now = $null
    try {
        $now = Get-NowPlaying
        $State.LastError = ''
    } catch {
        $message = $_.Exception.Message
        if ($message -match 'bulunamadı|not found') {
            $State.Status = 'Spotify CLI bulunamadı'
            $State.StatusKey = 'cliMissing'
        } else {
            $State.Status = 'Spotify kapalı'
            $State.StatusKey = 'spotifyClosed'
        }
        $State.TrackInfo = ''
        if ($State.LastError -ne $message) {
            Write-EngineLog "Spotify CLI hatası: $message" 'WARN'
            $State.LastError = $message
        }
        return
    }

    if (-not $now -or -not $now.uri) {
        $State.Status = 'Çalan bir şey yok'
        $State.StatusKey = 'nothingPlaying'
        $State.TrackInfo = ''
        $State.TrackUri = ''
        return
    }

    $State.TrackUri = [string]$now.uri

    if ($State.SkipAds -and ([string]$now.uri) -like 'spotify:ad:*') {
        $State.Status = 'Reklam çalıyor (bekleniyor)'
        $State.StatusKey = 'adPlaying'
        $State.TrackInfo = (Get-TrackLabel $now)
        return
    }

    if ($now.is_playing -ne $true) {
        $State.Status = 'Müzik duraklatıldı'
        $State.StatusKey = 'musicPaused'
        $State.TrackInfo = (Get-TrackLabel $now)
        return
    }

    $contextDescription = [string]$now.context_description
    $localContextUri = Get-LocalContextUri

    $knownContext = $false
    $inPlaylist = $false

    if ($contextDescription) {
        $knownContext = $true
        if ($contextDescription -eq $State.PlaylistName) { $inPlaylist = $true }
    }

    if ($localContextUri) {
        $knownContext = $true
        if ($localContextUri -eq $State.PlaylistUri) { $inPlaylist = $true }
    }

    if (-not $knownContext) {
        $State.Status = 'Bağlam bilinmiyor'
        $State.StatusKey = 'unknownContext'
        $State.TrackInfo = (Get-TrackLabel $now)
        return
    }

    if ($inPlaylist) {
        $State.Status = 'Korunuyor'
        $State.StatusKey = 'listGuarded'
        $State.TrackInfo = (Get-TrackLabel $now)
        return
    }

    $State.Status = 'Liste dışına çıkıldı'
    $State.StatusKey = 'outOfList'
    $State.TrackInfo = (Get-TrackLabel $now)

    if (((Get-Date) - $Ctx.LastCorrectionAt).TotalSeconds -lt 6) {
        return
    }

    # 5 dakika içinde 8'den fazla düzeltme olduysa kısa bir mola ver.
    $cutoff = (Get-Date).AddMinutes(-5)
    $Ctx.CorrectionTimes = @($Ctx.CorrectionTimes | Where-Object { $_ -gt $cutoff })
    if ($Ctx.CorrectionTimes.Count -ge 8) {
        $Ctx.CooldownUntil = (Get-Date).AddMinutes(2)
        Write-EngineLog "Çok sık düzeltme algılandı; 2 dakika bekleniyor." 'WARN'
        $State.Status = 'Kısa mola (çok sık düzeltme)'
        $State.StatusKey = 'cooldown'
        return
    }

    # Sadece bu bilgisayar aktif cihazsa müdahale et.
    try {
        $devicesInfo = Get-DevicesInfo
        $localDevice = Get-LocalDevice $devicesInfo
        if (-not $localDevice) {
            $State.Status = 'Yerel cihaz bulunamadı'
            $State.StatusKey = 'noLocalDevice'
            Write-EngineLog "Yerel Spotify cihazı bulunamadı; düzeltme atlandı." 'WARN'
            return
        }
        if ($localDevice.PSObject.Properties.Name -contains 'is_active' -and $localDevice.is_active -ne $true) {
            $State.Status = 'Başka cihazda çalıyor'
            $State.StatusKey = 'otherDevice'
            return
        }
    } catch {
        $State.Status = 'Cihaz bilgisi alınamadı'
        $State.StatusKey = 'deviceInfoError'
        Write-EngineLog "Cihaz bilgisi alınamadı: $($_.Exception.Message)" 'WARN'
        return
    }

    $Ctx.LastCorrectionAt = Get-Date
    $Ctx.CorrectionTimes += Get-Date

    Write-EngineLog ("Hedef liste dışına çıkıldı: ctx='{0}' local='{1}' parça='{2}'" -f $contextDescription, $localContextUri, $now.uri)

    Invoke-TargetSwitch -State $State | Out-Null
}

function Start-EngineWorker {
    param([Parameter(Mandatory = $true)]$State)

    Initialize-Engine -Root $State.Root

    $ctx = [pscustomobject]@{
        LastCorrectionAt = [DateTime]::MinValue
        CooldownUntil    = [DateTime]::MinValue
        CorrectionTimes  = @()
    }

    $lastTick = [DateTime]::MinValue

    try {
        $State.Active = $true
        $State.Status = 'Başlatılıyor...'
        $State.StatusKey = 'starting'
        Write-EngineLog ("Koruma başlatıldı: {0} ({1})" -f $State.PlaylistName, $State.PlaylistUri)

        while (-not $State.StopRequested) {
            $interval = [int]$State.CheckIntervalSeconds
            if ($interval -lt 2) { $interval = 2 }

            if ([string]::IsNullOrWhiteSpace([string]$State.PlaylistUri)) {
                $State.Status = 'Liste seçilmedi'
                $State.StatusKey = 'noPlaylist'
                Start-Sleep -Milliseconds 500
                continue
            }

            # Kullanıcı listeden yeni bir hedef seçtiyse hemen geç.
            if ($State.ForceSwitch) {
                $State.ForceSwitch = $false
                try {
                    $np = Get-NowPlaying
                    $inTarget = $false
                    $shouldHold = $false
                    $isAd = $false

                    if ($np) {
                        $c = [string]$np.context_description
                        if ($c -and $c -eq [string]$State.PlaylistName) { $inTarget = $true }
                        if (-not $inTarget) {
                            $localCtx = Get-LocalContextUri
                            if ($localCtx -and $localCtx -eq [string]$State.PlaylistUri) { $inTarget = $true }
                        }
                        if ($np.uri) {
                            $State.TrackUri = [string]$np.uri
                            $isAd = ([string]$np.uri -like 'spotify:ad:*')
                        }
                        if ($np.is_playing -ne $true) { $shouldHold = $true }
                        if ($State.SkipAds -and $isAd) { $shouldHold = $true }
                    } else {
                        $shouldHold = $true
                    }

                    if ($State.SkipAds -and $isAd) {
                        # Reklam sırasında hedef değişimini de beklet; reklam
                        # bitince normal kontrol listeye döner.
                        Write-EngineLog ("Hedef güncellendi; reklam sürüyor, geçiş bekletiliyor: {0}" -f $State.PlaylistName)
                        $State.Status = 'Reklam çalıyor (bekleniyor)'
                        $State.StatusKey = 'adPlaying'
                        if ($np) { $State.TrackInfo = (Get-TrackLabel $np) }
                    } elseif ($inTarget) {
                        Write-EngineLog ("Yeni hedef zaten çalıyor: {0}" -f $State.PlaylistName)
                        $State.Status = 'Korunuyor'
                        $State.StatusKey = 'listGuarded'
                        if ($np) { $State.TrackInfo = (Get-TrackLabel $np) }
                    } elseif ($shouldHold) {
                        # Muzik duraklatilmis/bostaysa zorla baslatma; muzik baslayinca gecis yapilir.
                        Write-EngineLog ("Hedef güncellendi; müzik çalmıyor, geçiş bekletiliyor: {0}" -f $State.PlaylistName)
                        $State.Status = 'Hedef güncellendi (beklemede)'
                        $State.StatusKey = 'targetPending'
                        if ($np) { $State.TrackInfo = (Get-TrackLabel $np) }
                    } else {
                        Write-EngineLog ("Liste değişti; hemen geçiliyor: {0} ({1})" -f $State.PlaylistName, $State.PlaylistUri)
                        $State.Status = 'Yeni listeye geçiliyor...'
                        $State.StatusKey = 'switchingTo'
                        Invoke-TargetSwitch -State $State | Out-Null
                        $lastTick = Get-Date
                    }
                } catch {
                    Write-EngineLog "Liste geçiş hatası: $($_.Exception.Message)" 'ERROR'
                    $State.Status = 'Hata (guard.log dosyasına bakın)'
                    $State.StatusKey = 'workerError'
                }
            }

            if ((Get-Date) -ge $lastTick.AddSeconds($interval)) {
                $lastTick = Get-Date
                try {
                    Invoke-EngineTick -State $State -Ctx $ctx
                } catch {
                    $State.Status = 'Hata (guard.log dosyasına bakın)'
                    $State.StatusKey = 'workerError'
                    Write-EngineLog "Beklenmeyen hata: $($_.Exception.Message)" 'ERROR'
                    Start-Sleep -Seconds 2
                }
            }

            Start-Sleep -Milliseconds 250
        }
    } finally {
        $State.Active = $false
        $State.WorkerExited = $true
        $State.Status = 'Durduruldu'
        $State.StatusKey = 'stopped'
        Write-EngineLog 'Koruma durduruldu.'
    }
}

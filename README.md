# Spotify List Locker

**v0.5** · Windows 10/11 + Linux (beta) · MIT License

[English](#english) · [Türkçe](#türkçe)

---

## English

Spotify List Locker is a small desktop app that keeps Spotify on the playlist you
choose. If playback moves to another album, playlist, or **Smart Mix**, the app
returns to your target playlist. The side panel lists the tracks in the selected
playlist, and you can click a track to play it immediately. You can choose
whether corrections pick a **random** track or continue **sequentially**, and you
can **pin** playlists so they stay at the top of the list.

It works like a VPN switch: pick a playlist at the top, press the large center
button to start protection, and press it again to stop.

**No Premium required.** On Windows it uses the local `spotify_cli.exe` that
ships with the Microsoft Store Spotify app. It does not download, record, or rip
Spotify audio.

### Platform support

| Platform | Status | Notes |
| --- | --- | --- |
| Windows 11 | Full support | PowerShell 5.1 + Microsoft Store Spotify |
| Windows 10 (1809 or later) | Full support | PowerShell 5.1 + Microsoft Store Spotify |
| Ubuntu 18.04+ (including 20.04 / 22.04 / 24.04) | Beta | `linux/spotify-list-locker.sh`; terminal only, sequential mode |
| Other Linux distributions | Beta | Works when `playerctl`, `curl`, `jq`, and `dbus` are available |
| macOS | Not supported | No Spotify MPRIS/CLI backend |

The Windows app is portable: copy the folder to another PC and double-click
`Start.vbs`. No installer or administrator rights are required. Microsoft Store
Spotify must be installed and signed in on that PC.

### Requirements

- Windows 10/11
- **Microsoft Store Spotify**, open and signed in
- A free Spotify account is enough
- Windows PowerShell 5.1 (included with Windows)
- No administrator rights

> **Important:** the standalone Spotify installer from spotify.com does not
> include `spotify_cli.exe`. If Spotify was installed that way, install the
> Microsoft Store version or use the Linux beta instead.

> The app does not start Spotify for you. If Spotify is closed, the interface
> shows a warning; open Spotify and press **Refresh**.

### Getting started

| File | Purpose |
| --- | --- |
| `Start.vbs` | Starts the app silently. **Use this (or the desktop shortcut) for normal use.** |
| `Start.bat` | Same as `Start.vbs`. |
| `Console.bat` | Starts the app with a visible console for troubleshooting. |
| `Stop.bat` | Stops the app. |

1. Double-click `Start.vbs`.
2. Pick a playlist on the left.
3. Press the large center button to start protection.
4. Open **Settings** with the gear icon in the top-right corner.
5. Press the same button, or run `Stop.bat`, to stop.

### Interface

**Left side — playlists**

- **Search box**: filters your saved playlists instantly.
- **Playlist list**: your saved Spotify playlists. Click one to make it the
  target; the choice is saved in `config.json`. If protection is active,
  switching the target takes effect immediately. If music is paused, the switch
  waits until playback resumes.
- **Pin button**: pins or unpins a playlist. Pinned playlists stay at the top
  with a green pin, like Spotify. Pins are stored in `pinnedPlaylists` in
  `config.json`.
- **Refresh**: reloads playlists and the track panel.

> Spotify's own pin data is not exposed by the official `spotify_cli.exe`.
> Playlists pinned in Spotify are not imported automatically; pin the same
> playlist once inside this app.

**Right side — tracks in the selected playlist**

- Shows the selected playlist's tracks in playlist order, with duplicates
  removed. The current track is highlighted in green with a **playing** badge.
- **Click a track** to play it immediately. The app keeps the selected playlist
  as the playback context and verifies the queue before switching. If the track
  is already playing, a short hint is shown. If an ad is playing, the track is
  queued and starts automatically when the ad ends.

**Selection mode — Random / Sequential**

- **Random**: on each correction, picks a random track from the live queue
  (default).
- **Sequential**: plays the playlist in order and turns shuffle off.
- The choice is saved in `config.json`.

**Settings (gear icon, top-right)**

- **Language**: switches the interface between **English** and **Türkçe**
  instantly; the choice is saved in `config.json`. English is the default.
- The panel closes with **X**, a click on the backdrop, or **Esc**.
- The app version and license are shown at the bottom of the panel.

**Bottom bar**

- **Large center button**: works like a VPN switch.
  - Gray = protection off, green = protection on.
  - While active, the status line shows the current track and the number of
    corrections.
- **Shuffle / Repeat / Wait during ads**: controls whether corrections enable
  shuffle and playlist repeat, and whether the app waits during ads. When an
  option is off, the app explicitly turns that Spotify mode off as well.
- **Start with Windows**: launches the app automatically when Windows starts.
- **Closing**: closing the window stops protection. The app does not keep
  running invisibly in the background.

### Rust edition (per-version executables)

The public release line also has a native Rust rewrite in
[`rust/`](rust/README.md). It uses the same local `spotify_cli.exe` commands and
keeps `config.json` beside the executable. It never downloads or records Spotify
audio; the v0.5 build adds a local, metadata-only listening history.

| Executable | Version | Features |
| --- | --- | --- |
| `SpotifyListLocker-v0.2.exe` | v0.2 | Two-column interface, search, random/sequential protection |
| `SpotifyListLocker-v0.3.exe` | v0.3 | Adds settings and English/Turkish language switching |
| `SpotifyListLocker-v0.4.exe` | v0.4 | Adds playlist pinning |
| `SpotifyListLocker-v0.5.exe` | v0.5 | Adds listening history and English default; current public feature set |

Build all four executables with:

```powershell
cd rust
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

The files are written to `rust\dist\`. See [`rust/README.md`](rust/README.md)
for toolchain requirements, manual build commands, and the feature matrix.

### How it works

1. Every 4 seconds (configurable), the app reads the current track and playback
   context from Spotify.
2. If the context is not the selected playlist (album, another playlist, Smart
   Mix, etc.):
   - it starts the target playlist;
   - **Random** mode picks a random track from the live queue and enables
     shuffle;
   - **Sequential** mode plays the playlist in order and disables shuffle;
   - both modes set playlist repeat according to the **Repeat** option.
3. It does **not** interfere when:
   - an ad is playing (`spotify:ad:...`) and **Wait during ads** is on,
   - the user paused playback,
   - playback is active on another device.
4. If corrections happen too often (more than 8 in 5 minutes), it takes a
   2-minute break.

### Configuration: `config.json`

```json
{
  "playlistUri": "",
  "playlistName": "",
  "checkIntervalSeconds": 4,
  "autoShuffle": true,
  "repeatContext": true,
  "skipAds": true,
  "selectMode": "random",
  "language": "en",
  "pinnedPlaylists": []
}
```

- `playlistUri`: target Spotify playlist URI. Leave it empty on a fresh install;
  the app selects the first saved playlist and saves it.
- `playlistName`: display name of the target playlist. It is filled in
  automatically when you select a playlist.
- `selectMode`: `"random"` or `"sequential"`.
- `language`: `"en"` (English, default) or `"tr"` (Türkçe).
- `pinnedPlaylists`: Spotify URIs of pinned playlists. The pin button manages
  this field automatically; manual edits are allowed.
- `checkIntervalSeconds`: how often the guard checks Spotify (2–60 seconds).

The app writes your choices to this file automatically. If you edit it by hand,
restart the app.

`config.json` is created automatically on first run and is ignored by Git, so
your playlists and settings are not published.

### Logs

All operations are written to `guard.log` (rotated to `guard.log.old` after
1 MB). The log is ignored by Git.

### Linux (beta)

The Windows WPF interface does not run on Linux. Use the `playerctl` + MPRIS
script in `linux/` instead:

```bash
cd linux
cp config.example.sh ~/.config/spotify-list-locker/config.sh
nano ~/.config/spotify-list-locker/config.sh
./spotify-list-locker.sh
```

See [`linux/README.md`](linux/README.md) for requirements, setup, systemd, and
limitations.

- Sequential mode only; there is no random mode.
- No GUI, pins, or settings; the target playlist is set in `config.sh`.
- Playlist membership is checked through a free Spotify Developer app.
- **Beta:** the script has not been tested on Ubuntu by the maintainer;
  feedback and fixes are welcome.

### Troubleshooting

- **Windows warns about the script or blocks the download** — Windows marks
  downloaded `.vbs` and `.ps1` files as untrusted. Right-click the ZIP, choose
  **Properties**, tick **Unblock**, and extract it again. The launchers already
  use `-ExecutionPolicy Bypass`; no system-wide policy change is needed.
- **"Spotify CLI not found"** — Spotify was probably installed from
  spotify.com instead of the Microsoft Store. Install Microsoft Store Spotify,
  open it, and sign in.
- **"Couldn't reach Spotify"** — Spotify is closed. Open it and press
  **Refresh**.
- **"Playing on another device"** — playback is active on a phone or another
  computer; start playback on this PC.
- **The button does not turn green** — another instance may already be running.
  Only one copy can run at a time.
- **The playlist list is empty** — press **Refresh**.
- **The track panel is empty** — Spotify may be closed or the playlist could not
  be loaded; press **Refresh**.
- **Pins disappeared** — `config.json` may have been deleted or damaged; check
  `pinnedPlaylists`.
- **Antivirus warning** — the app automates the local Spotify CLI and is not
  code-signed. Read the source and build from the repository if you prefer; do
  not run a copy from an untrusted source.

### Release authenticity

Stable releases are tagged `v0.2` through `v0.5`. Release commits and tags are
PGP-signed. Each release publishes a `SHA256SUMS.txt` file and its detached
signature `SHA256SUMS.txt.asc`. To verify the current tag after cloning:

```bash
git tag -v v0.5
```

Compare a downloaded asset with the published checksum file, then verify the
signature:

```powershell
Get-FileHash .\SpotifyListLocker-v0.5.exe -Algorithm SHA256
Get-FileHash .\SpotifyListLocker-v0.5.zip -Algorithm SHA256
gpg --verify SHA256SUMS.txt.asc SHA256SUMS.txt
```

```bash
sha256sum -c SHA256SUMS.txt
gpg --verify SHA256SUMS.txt.asc SHA256SUMS.txt
```

### Version history

See [`CHANGELOG.md`](CHANGELOG.md) for details.

| Version | Highlight |
| --- | --- |
| v0.2 | First public release: two-column interface, track panel, search, selection pills |
| v0.3 | Settings panel, TR/EN language, track clicks, ad and race fixes |
| v0.4 | Playlist pinning, MIT license, Linux beta, GitHub packaging |
| v0.5 | English default, complete English status texts, bug fixes, signed releases |

### Optional: legacy tray version

`SpotifyListLockerTray.ps1` is still included for users who do not want a window.
It uses a system-tray icon and is Turkish-only. It reads the target from
`config.json`; if `playlistUri` is empty, it shows a warning and exits. Both
versions share the same single-instance lock, so they cannot run at the same
time:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -Sta -File ".\SpotifyListLockerTray.ps1"
```

### Notes

- This tool uses Spotify's unofficial local CLI. A major Spotify update may
  change the commands; check `spotify_cli.exe --help` and update
  `SpotifyListLockerEngine.ps1` if needed.
- Ads are not skipped; the app only avoids interfering while an ad is playing.
- Protection manages only the Spotify session on this computer.
- Spotify's own pin data is not exposed, so pins are managed by this app and
  are not synchronized automatically.
- This project is not affiliated with Spotify AB. Spotify and the Spotify logo
  are trademarks of Spotify AB; the icon is included for personal use only.
- The app never downloads, records, or redistributes Spotify audio.

### License

MIT License. See [`LICENSE`](LICENSE).

Copyright © 2026 Spotify List Locker contributors

---

## Türkçe

Spotify List Locker, Spotify'ı seçtiğiniz çalma listesinde tutan küçük bir
masaüstü uygulamasıdır. Çalma başka bir albüme, listeye veya **Smart Mix**'e
geçerse uygulama hedef listeye geri döner. Yan panelde seçili listenin şarkıları
görünür; bir şarkıya tıklayarak onu hemen çalabilirsiniz. Düzeltmelerin
**rastgele** mi yoksa **sırayla** mı şarkı seçeceğini siz belirlersiniz ve
listeleri **sabitleyebilirsiniz (pin)**; sabitlenenler listenin en üstünde
kalır.

VPN uygulamaları gibi çalışır: üstten listeyi seçin, ortadaki büyük butona
basın — koruma açılır. Tekrar basın — kapanır.

**Premium gerekmez.** Windows'ta Microsoft Store Spotify uygulamasının kendi
yerel `spotify_cli.exe` aracını kullanır. Spotify sesini indirmez, kaydetmez veya
kopyalamaz.

### Platform desteği

| Platform | Durum | Not |
| --- | --- | --- |
| Windows 11 | Tam destek | PowerShell 5.1 + Microsoft Store Spotify |
| Windows 10 (1809 ve sonrası) | Tam destek | PowerShell 5.1 + Microsoft Store Spotify |
| Ubuntu 18.04+ (20.04 / 22.04 / 24.04 dahil) | Beta | `linux/spotify-list-locker.sh`; yalnızca terminal, sıralı mod |
| Diğer Linux dağıtımları | Beta | `playerctl`, `curl`, `jq`, `dbus` varsa çalışabilir |
| macOS | Desteklenmiyor | Spotify MPRIS/CLI altyapısı yok |

Windows uygulaması **taşınabilir**: klasörü başka bir PC'ye kopyalayıp
`Start.vbs` dosyasına çift tıklamanız yeterlidir. Kurulum ve yönetici izni
gerekmez. O PC'de Microsoft Store Spotify kurulu ve giriş yapılmış olmalıdır.

### Gereksinimler

- Windows 10/11
- **Microsoft Store Spotify**, açık ve hesaba giriş yapılmış
- Ücretsiz (Free) Spotify hesabı yeterli
- Windows PowerShell 5.1 (Windows ile birlikte gelir)
- Yönetici izni gerekmez

> **Önemli:** spotify.com'dan indirilen bağımsız Spotify kurulumu
> `spotify_cli.exe` içermez. Spotify'ı bu şekilde kurduysanız Microsoft Store
> sürümünü kurun veya Linux beta sürümünü kullanın.

> Uygulama Spotify'ı kendisi başlatmaz. Spotify kapalıysa arayüz uyarı verir;
> Spotify'ı açıp **Yenile** düğmesine basın.

### Başlatma

| Dosya | Ne yapar |
| --- | --- |
| `Start.vbs` | Uygulamayı sessizce başlatır. **Normal kullanım için bunu (veya masaüstü kısayolunu) çift tıklayın.** |
| `Start.bat` | `Start.vbs` ile aynı işi yapar. |
| `Console.bat` | Hataları görmek için uygulamayı görünür konsolla başlatır. |
| `Stop.bat` | Uygulamayı durdurur. |

1. `Start.vbs` dosyasına çift tıklayın.
2. Soldan bir çalma listesi seçin.
3. Ortadaki büyük butona basarak korumayı başlatın.
4. Sağ üstteki dişli simgesiyle **Ayarlar**'ı açın.
5. Durdurmak için aynı butona basın veya `Stop.bat` çalıştırın.

### Arayüz

**Sol taraf — çalma listeleri**

- **Arama kutusu**: Kayıtlı listeler arasında anında filtreleme yapar.
- **Liste menüsü**: Spotify'daki kayıtlı çalma listeleriniz. Birine tıklayınca
  hedef liste olur ve seçim `config.json` dosyasına kaydedilir. Koruma açıkken
  hedef değiştirirseniz uygulama **anında** yeni listeye geçer. Müzik
  duraklatılmışsa geçiş, müzik yeniden başlayınca yapılır.
- **Pin (sabitle) düğmesi**: Her satırın sağındaki pin simgesiyle listeyi
  sabitlersiniz. Sabitlenen listeler Spotify'daki gibi **en üstte**, yeşil pin
  simgesiyle görünür. Tekrar tıklayınca sabitleme kalkar. Pinler
  `config.json` içindeki `pinnedPlaylists` alanında saklanır.
- **Yenile**: Listeleri ve şarkı panelini yeniler.

> Spotify'ın kendi pin verisi resmî `spotify_cli.exe` aracında dışa açık
> değildir. Spotify'da pinlediğiniz listeler uygulamaya otomatik aktarılmaz;
> aynı listeyi uygulamada bir kez pinlemeniz yeterlidir.

**Sağ taraf — seçili listenin şarkıları**

- Seçtiğiniz listenin şarkıları (tekrarlar ayıklanmış hâlde, listedeki sırayla)
  görünür. O an çalan şarkı yeşil işaretlenir ve yanında **"çalıyor"** rozeti
  belirir.
- **Şarkıya tıklayın**: O şarkı anında çalmaya başlar. Uygulama seçili listeyi
  çalma bağlamı olarak korur ve geçişten önce kuyruğu doğrular. Zaten çalan
  şarkıya tıklarsanız kısa bir uyarı görünür. Reklam çalarken tıklarsanız şarkı
  kuyruğa alınır ve reklam bitince otomatik çalar.

**Seçim modu — Rastgele / Sıralı**

- **Rastgele**: Her düzeltmede canlı kuyruktan rastgele bir şarkı seçer
  (varsayılan).
- **Sıralı**: Listeyi sırayla çalar ve karıştırmayı kapatır.
- Seçim `config.json` dosyasına yazılır.

**Ayarlar (dişli simgesi, sağ üst)**

- **Dil**: Arayüzü **English** ile **Türkçe** arasında anında değiştirir;
  seçim `config.json` dosyasına kaydedilir. Varsayılan dil **İngilizce**dir.
- Panel **X**, boş alana tıklama veya **Esc** ile kapanır.
- Panelin altında sürüm numarası ve lisans bilgisi görünür.

**Alt kısım**

- **Ortadaki büyük buton**: VPN anahtarı gibi çalışır.
  - Gri = koruma kapalı, yeşil = koruma açık.
  - Açıkken durum satırında o an çalan şarkı ve düzeltme sayısı görünür.
- **Karıştır / Tekrar / Reklamda bekle**: Düzeltmeden sonra karıştırma ve liste
  tekrarını açıp açmayacağını, reklam sırasında bekleyip beklemeyeceğini seçer.
  Bir seçenek kapalıysa uygulama ilgili Spotify modunu açıkça kapatır.
- **PC açılışında başlat**: Windows açıldığında uygulamayı otomatik başlatır.
- **Kapatma**: Pencereyi kapatınca koruma da durur. Uygulama arka planda
  görünmez şekilde çalışmaz; kontrol her zaman sizde.

### Rust sürümü (sürüm başına ayrı exe)

Genel sürüm serisinin [`rust/`](rust/README.md) klasöründe yerel bir Rust
sürümü de vardır. Aynı yerel `spotify_cli.exe` komutlarını kullanır ve
`config.json` dosyasını exe'nin yanında tutar. Spotify sesini indirmez veya
kaydetmez; v0.5 derlemesi yalnızca meta veri içeren yerel bir çalma geçmişi
ekler.

| Exe | Sürüm | Özellikler |
| --- | --- | --- |
| `SpotifyListLocker-v0.2.exe` | v0.2 | İki sütunlu arayüz, arama, rastgele/sıralı koruma |
| `SpotifyListLocker-v0.3.exe` | v0.3 | Ayarlar ve İngilizce/Türkçe dil seçimi eklenir |
| `SpotifyListLocker-v0.4.exe` | v0.4 | Çalma listesi sabitleme eklenir |
| `SpotifyListLocker-v0.5.exe` | v0.5 | Çalma geçmişi ve varsayılan İngilizce eklenir; güncel genel özellikler |

Dört exe dosyasını birlikte derlemek için:

```powershell
cd rust
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

Dosyalar `rust\dist\` klasörüne yazılır. Araç zinciri gereksinimleri, elle
derleme komutları ve özellik tablosu için [`rust/README.md`](rust/README.md)
dosyasına bakın.

### Nasıl çalışır?

1. Her 4 saniyede bir (ayarlanabilir) Spotify'ın çaldığı şarkıyı ve çalma
   bağlamını okur.
2. Bağlam seçili liste değilse (albüm, başka liste, Smart Mix vb.):
   - hedef listeyi başlatır;
   - **Rastgele** modda canlı kuyruktan rastgele bir şarkı seçip karıştırmayı
     açar;
   - **Sıralı** modda listeyi sıradan çalar ve karıştırmayı kapatır;
   - her iki modda da **Tekrar** seçeneğine göre liste tekrarını ayarlar.
3. Şu durumlara **karışmaz**:
   - **Reklamda bekle** açıkken reklam çalıyorsa (`spotify:ad:...`),
   - müzik kullanıcı tarafından duraklatıldıysa,
   - müzik başka bir cihazda çalıyorsa.
4. Kısa sürede çok sık düzeltme olursa (5 dakikada 8'den fazla), 2 dakikalık
   mola verir.

### Ayar dosyası: `config.json`

```json
{
  "playlistUri": "",
  "playlistName": "",
  "checkIntervalSeconds": 4,
  "autoShuffle": true,
  "repeatContext": true,
  "skipAds": true,
  "selectMode": "random",
  "language": "en",
  "pinnedPlaylists": []
}
```

- `playlistUri`: Hedef Spotify çalma listesi URI'si. Yeni kurulumda boş
  bırakın; uygulama ilk kayıtlı listeyi seçip kaydeder.
- `playlistName`: Hedef listenin görünen adı. Liste seçtiğinizde otomatik
  doldurulur.
- `selectMode`: `"random"` (rastgele) veya `"sequential"` (sıralı).
- `language`: `"en"` (İngilizce, varsayılan) veya `"tr"` (Türkçe).
- `pinnedPlaylists`: Sabitlenen listelerin Spotify URI listesi. Uygulamadaki
  pin düğmesi bu alanı otomatik yönetir; elle de düzenlenebilir.
- `checkIntervalSeconds`: Korumanın Spotify'ı ne sıklıkla kontrol edeceği
  (2–60 saniye).

Arayüzde yaptığınız seçimler bu dosyaya otomatik yazılır. Elle düzenlerseniz
uygulamayı yeniden başlatın.

`config.json` ilk çalıştırmada otomatik oluşturulur ve Git tarafından
yayınlanmaz; liste ve ayarlarınız depoya gitmez.

### Günlük (log)

Tüm işlemler `guard.log` dosyasına yazılır (1 MB'ı geçince `guard.log.old`).
Günlük dosyası Git tarafından yayınlanmaz.

### Linux (beta)

Windows arayüzü Linux'ta çalışmaz. Bunun yerine `linux/` klasöründeki
`playerctl` + MPRIS tabanlı betiği kullanın:

```bash
cd linux
cp config.example.sh ~/.config/spotify-list-locker/config.sh
nano ~/.config/spotify-list-locker/config.sh
./spotify-list-locker.sh
```

Gereksinimler, kurulum, systemd ve sınırlamalar için
[`linux/README.md`](linux/README.md) dosyasına bakın.

- Yalnızca sıralı mod desteklenir; rastgele mod yoktur.
- Arayüz, pinler ve ayarlar yoktur; hedef liste `config.sh` ile belirlenir.
- Liste üyeliği için ücretsiz Spotify Developer uygulaması gerekir.
- **Beta:** Betik geliştirici tarafından Ubuntu'da test edilmemiştir; geri
  bildirim ve düzeltme memnuniyetle karşılanır.

### Sorun giderme

- **Windows betiği uyarıyor veya indirmeyi engelliyor** — Windows, indirilen
  `.vbs` ve `.ps1` dosyalarını güvenilmez sayar. ZIP dosyasına sağ tıklayıp
  **Özellikler** > **Engellemeyi kaldır** seçeneğini işaretleyin ve arşivi
  yeniden çıkarın. Başlatıcılar zaten `-ExecutionPolicy Bypass` kullanır;
  sistem genelinde politika değiştirmeniz gerekmez.
- **"Spotify CLI bulunamadı"** — Spotify büyük ihtimalle spotify.com'dan
  kurulmuş, Microsoft Store'dan değil. Microsoft Store Spotify'ı kurun, açın ve
  giriş yapın.
- **"Spotify'a ulaşılamadı"** — Spotify kapalı. Açıp **Yenile**'ye basın.
- **"Başka cihazda çalıyor"** — Müzik başka bir telefonda/bilgisayarda aktif;
  bu bilgisayarda müziği başlatın.
- **Buton yeşil yanmıyor** — Uygulama zaten çalışıyor olabilir. Aynı anda
  yalnızca bir kopya çalışabilir.
- **Liste boş** — **Yenile** düğmesine basın.
- **Şarkı paneli boş** — Spotify açık değildir ya da liste yüklenememiştir;
  **Yenile** düğmesini deneyin.
- **Pinler kayboldu** — `config.json` silinmiş veya bozulmuş olabilir;
  `pinnedPlaylists` alanını kontrol edin.
- **Antivirüs uyarısı** — Uygulama yerel Spotify CLI'sini otomatikleştirir ve
  kod imzalı değildir. İsterseniz kaynağı okuyup kendiniz derleyin; güvenmediğiniz
  bir kopyayı çalıştırmayın.

### Sürüm doğrulama

Kararlı sürümler `v0.2`–`v0.5` etiketleriyle yayınlanır. Sürüm commit'leri ve
etiketleri PGP ile imzalanır. Her sürümde `SHA256SUMS.txt` dosyası ve ayrık
imzası `SHA256SUMS.txt.asc` yayınlanır. Depoyu klonladıktan sonra güncel etiketi
doğrulamak için:

```bash
git tag -v v0.5
```

İndirdiğiniz dosyayı yayınlanan sağlama dosyasıyla karşılaştırın, ardından
imzayı doğrulayın:

```powershell
Get-FileHash .\SpotifyListLocker-v0.5.exe -Algorithm SHA256
Get-FileHash .\SpotifyListLocker-v0.5.zip -Algorithm SHA256
gpg --verify SHA256SUMS.txt.asc SHA256SUMS.txt
```

```bash
sha256sum -c SHA256SUMS.txt
gpg --verify SHA256SUMS.txt.asc SHA256SUMS.txt
```

### Sürüm geçmişi

Ayrıntılı sürüm notları: [`CHANGELOG.md`](CHANGELOG.md)

| Sürüm | Öne çıkan yenilik |
| --- | --- |
| v0.2 | İlk herkese açık sürüm: iki sütunlu arayüz, şarkı paneli, arama, seçim pilleri |
| v0.3 | Ayarlar paneli, TR/EN dil, şarkıya tıklama, reklam ve yarış düzeltmeleri |
| v0.4 | Liste sabitleme (pin), MIT lisansı, Linux beta, GitHub paketleme |
| v0.5 | Varsayılan İngilizce, eksiksiz İngilizce durum metinleri, hata düzeltmeleri, imzalı sürümler |

### Alternatif: eski tray sürümü

Arayüz istemeyenler için `SpotifyListLockerTray.ps1` hâlâ klasörde duruyor.
Sistem tepsisi simgesiyle çalışır ve yalnızca Türkçedir. Hedef listeyi
`config.json` dosyasından okur; `playlistUri` boşsa uyarı gösterip kapanır. İki
sürüm aynı tek kopya kilidini kullanır; aynı anda çalışmazlar:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -Sta -File ".\SpotifyListLockerTray.ps1"
```

### Notlar

- Bu araç Spotify'ın resmî olmayan yerel CLI'sini kullanır. Spotify büyük bir
  güncelleme yaparsa komutlar değişebilir; `spotify_cli.exe --help` ile kontrol
  edip gerekirse `SpotifyListLockerEngine.ps1` içindeki komutları güncelleyin.
- Reklamlar atlanmaz; yalnızca reklam sırasında listeye müdahale edilmez.
- Koruma yalnızca bu bilgisayardaki Spotify oturumunu yönetir.
- Spotify'ın kendi pin verisi dışa açık olmadığı için pinler uygulama içinde
  yönetilir; otomatik senkron yoktur.
- Bu proje Spotify AB ile bağlantılı değildir. Spotify adı ve simgesi Spotify
  AB'nin ticari markalarıdır; simge yalnızca kişisel kullanım için eklenmiştir.
- Uygulama Spotify sesini indirmez, kaydetmez veya yeniden dağıtmaz.

### Lisans

MIT Lisansı. Ayrıntılar için [`LICENSE`](LICENSE) dosyasına bakın.

Telif: © 2026 Spotify List Locker contributors

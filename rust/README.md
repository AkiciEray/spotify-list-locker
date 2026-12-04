# Spotify List Locker — Rust edition

This folder contains the native Rust rewrite of the public Spotify List Locker
line. It is a separate implementation from the PowerShell editions and uses the
same local `spotify_cli.exe` commands. It never downloads or redistributes
Spotify audio. The v0.5 executable keeps a local, metadata-only listening
history.

[English](#english) · [Türkçe](#türkçe)

---

## English

### Per-version executables

Every public version is built from the same source with a feature flag, so each
release gets its own executable:

| Executable | Version | Included features |
| --- | --- | --- |
| `SpotifyListLocker-v0.2.exe` | v0.2 | Two-column playlist/track interface, search, random/sequential protection |
| `SpotifyListLocker-v0.3.exe` | v0.3 | v0.2 plus settings panel and English/Turkish language switch |
| `SpotifyListLocker-v0.4.exe` | v0.4 | v0.3 plus playlist pinning |
| `SpotifyListLocker-v0.5.exe` | v0.5 | v0.4 plus persistent listening history and English default |

### Requirements

- Windows 10 or Windows 11.
- The Microsoft Store Spotify app, which provides
  `%LOCALAPPDATA%\Microsoft\WindowsApps\spotify_cli.exe`.
- Spotify running and signed in.
- To build: Rust stable plus a working GNU or MSVC linker. The GNU build needs
  the full MinGW-w64 toolchain (`dlltool.exe`, `ld.exe`); the build script looks
  for a WinLibs installation and adds it to `PATH`.

### Build

```powershell
cd rust
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

The script writes one executable per version to `rust\dist\`.
To build a single version manually:

```powershell
$env:APP_VERSION = '0.5'
cargo +stable-x86_64-pc-windows-gnu build --release --no-default-features --features v05
```

Feature names are `v02`, `v03`, `v04`, and `v05`. Each higher feature includes
the lower ones. `APP_VERSION` controls the version shown in the title and status
area.

### Run

1. Start Spotify and sign in.
2. Double-click the executable for the version you want.
3. Select a playlist and press **Start protection**.

The app stores its settings in `config.json` next to the executable. v0.5 also
writes `listening-history.json` there. Both files are personal and excluded from
Git. Keep each version in its own folder so the versions do not share settings.
Only one copy can run at a time.

### Listening history

The Rust v0.5 executable watches the current Spotify track and keeps the last
100 tracks in `listening-history.json` beside the executable. Open **History**
in the top bar to see relative times, play a track again, or clear the list.
History is metadata only: track URI, title, artist, and time. The app never
downloads, records, or stores Spotify audio.

### Privacy

- No telemetry and no third-party servers.
- Playlist and track data is read through the local Spotify CLI.
- `config.json` and v0.5 `listening-history.json` stay on the local machine and
  are never committed.

### Keyboard and window notes

- The window comes to the foreground when it starts.
- Closing the window stops protection.
- Search filters the playlist list instantly.
- The status bar shows the latest correction or error.

---

## Türkçe

Bu klasör, genel Spotify List Locker serisinin yerel Rust sürümünü içerir.
PowerShell sürümlerinden ayrı bir uygulamadır ve aynı yerel `spotify_cli.exe`
komutlarını kullanır. Spotify sesini indirmez veya yeniden dağıtmaz. v0.5 exe
dosyası yalnızca meta veri içeren yerel bir çalma geçmişi tutar.

### Sürüm başına ayrı exe

Her genel sürüm aynı kaynaktan bir özellik anahtarıyla derlenir; böylece her
sürümün kendi exe dosyası olur:

| Exe | Sürüm | Dahil özellikler |
| --- | --- | --- |
| `SpotifyListLocker-v0.2.exe` | v0.2 | İki sütunlu liste/şarkı arayüzü, arama, rastgele/sıralı koruma |
| `SpotifyListLocker-v0.3.exe` | v0.3 | v0.2 + ayarlar paneli ve İngilizce/Türkçe dil seçimi |
| `SpotifyListLocker-v0.4.exe` | v0.4 | v0.3 + çalma listesi sabitleme |
| `SpotifyListLocker-v0.5.exe` | v0.5 | v0.4 + kalıcı çalma geçmişi ve varsayılan İngilizce |

### Gereksinimler

- Windows 10 veya Windows 11.
- `%LOCALAPPDATA%\Microsoft\WindowsApps\spotify_cli.exe` sağlayan Microsoft
  Store Spotify uygulaması.
- Spotify açık ve oturum açılmış olmalı.
- Derlemek için: Rust stable ve çalışan bir GNU veya MSVC bağlayıcısı. GNU
  derlemesi tam MinGW-w64 araç zincirini (`dlltool.exe`, `ld.exe`) gerektirir;
  derleme betiği WinLibs kurulumunu bulup `PATH` değerine ekler.

### Derleme

```powershell
cd rust
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

Betik her sürüm için bir exe dosyasını `rust\dist\` klasörüne yazar.
Tek sürümü elle derlemek için:

```powershell
$env:APP_VERSION = '0.5'
cargo +stable-x86_64-pc-windows-gnu build --release --no-default-features --features v05
```

Özellik adları `v02`, `v03`, `v04` ve `v05` şeklindedir. Her üst özellik alt
özellikleri de içerir. `APP_VERSION`, başlıkta ve durum alanında gösterilen
sürümü belirler.

### Çalıştırma

1. Spotify'ı açın ve oturum açın.
2. İstediğiniz sürümün exe dosyasına çift tıklayın.
3. Bir çalma listesi seçin ve **Korumayı başlat** düğmesine basın.

Uygulama ayarlarını exe dosyasının yanındaki `config.json` içinde saklar. v0.5
ayrıca aynı yere `listening-history.json` yazar. İki dosya da kişiseldir ve
Git'e eklenmez. Sürümlerin ayarları paylaşmaması için her sürümü kendi
klasöründe tutun. Aynı anda yalnızca bir kopya çalışabilir.

### Çalma geçmişi

Rust v0.5 exe, Spotify'da çalan şarkıyı izler ve son 100 şarkıyı exe'nin
yanındaki `listening-history.json` dosyasında saklar. Üst çubuktaki
**Çalma geçmişi** düğmesiyle göreli zamanları görün, bir şarkıyı yeniden çalın
veya listeyi temizleyin. Geçmiş yalnızca meta veridir: şarkı URI'si, adı,
sanatçısı ve zamanı. Uygulama Spotify sesini asla indirmez, kaydetmez veya
saklamaz.

### Gizlilik

- Telemetri ve üçüncü taraf sunucu yoktur.
- Liste ve şarkı verileri yerel Spotify CLI üzerinden okunur.
- `config.json` ve v0.5 `listening-history.json` yerel makinede kalır; depoya
  eklenmez.

### Klavye ve pencere notları

- Pencere açılışta öne gelir.
- Pencereyi kapatmak korumayı durdurur.
- Arama, çalma listesi listesini anında filtreler.
- Durum çubuğu son düzeltmeyi veya hatayı gösterir.

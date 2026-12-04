# Changelog

All notable changes to Spotify List Locker are documented here. Public release
labels use `v0.2`–`v0.5`; the application version is the same number without the
`v` prefix. The project follows [Semantic Versioning](https://semver.org/).

[English](#english) · [Türkçe](#türkçe)

---

## English

### v0.5 — 25 October 2026

**Current public release.**

#### Added

- English is now the default interface language. Turkish can be selected
  instantly in Settings and is stored in `config.json` as `language`.
- GitHub publishing files: `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`,
  `SECURITY.md`, issue/PR templates, GitHub Actions CI, `.editorconfig`, and
  `.gitattributes`.
- Bilingual documentation for the root README, Linux README, and release
  archive.
- Clean example configuration: `config.example.json` and the Linux
  `config.example.sh` no longer contain a personal playlist URI.
- **Native Rust edition:** `rust/` contains a separate native rewrite with one
  executable per public version (v0.2–v0.5) and `rust/build.ps1` to build all
  four. The Rust v0.5 executable replaces download guidance with a persistent,
  metadata-only listening history; it never downloads audio.
- The Rust window comes to the foreground automatically when it starts.

#### Fixed

- Background guard statuses appearing in Turkish in the English UI.
- The Settings close tooltip incorrectly saying that it stops the guard.
- Clicking the pin button also changing the selected target playlist.
- **Shuffle** and **Repeat** remaining enabled in Spotify after being turned
  off in the app; disabled states are now applied explicitly.
- Target playlist changes being performed during ads when **Wait during ads**
  was enabled; the switch now waits until the ad ends.
- `config.json` not being created on some first runs; it is now always saved on
  first run.
- The second-instance warning being Turkish-only; it is now bilingual.
- Linux beta counting a user pause as a successful correction. A pause is no
  longer recorded as a correction.
- The Linux beta version string and the personal playlist URI in its error
  message.
- The legacy tray version retrying with an empty target when no playlist was
  configured; it now shows a clear warning and exits.

#### Notes

- Guard engine statuses are carried as stable keys (`StatusKey`); the UI
  translates them into the selected language.
- The Linux beta remains sequential-only and has not been tested on Ubuntu by
  the maintainer.

### v0.4 — 25 October 2026

#### Added

- **Playlist pinning:** the pin button on each playlist row pins or unpins a
  playlist. Pinned playlists stay at the top with a green pin, like Spotify.
  The selection is stored in `pinnedPlaylists` in `config.json`.
- **MIT License:** a `LICENSE` file was added so the project can be published.
- **Linux beta:** `linux/spotify-list-locker.sh` — sequential-mode protection
  using `playerctl` + MPRIS `OpenUri` + the Spotify Web API.
- **GitHub publishing files:** `.gitignore`, `config.example.json`, and
  `CHANGELOG.md`.
- Version and license information in the Settings panel.

#### Changed

- The window subtitle shows the version number (`v0.4`).
- The startup log includes the version number.

#### Notes

- Spotify's own pin data is not exposed by the official CLI, so pins are
  managed inside the app. Playlists pinned in Spotify are not imported
  automatically.
- The Linux script is **beta** in this release and could not be tested on
  Windows by the maintainer.

### v0.3 — 25 October 2026

#### Added

- **Settings panel:** opens with the gear button in the top-right corner and
  closes with X, a backdrop click, or Esc.
- **Turkish / English interface:** the language changes instantly and is saved
  to `config.json`.
- **Track switching from the track panel:** clicking a track starts it; clicking
  the track that is already playing shows a short hint.
- **Ad resilience:** a track clicked during an ad is queued and starts when the
  ad ends.
- **Queue-verified switching:** the track is moved to the head of the queue and
  verified; if verification fails, the playlist is restarted in order.

#### Fixed

- A race condition that could switch to the wrong track when selecting from the
  panel.
- Correction attempts during ads no longer disturb the playlist.

### v0.2 — 24 October 2026

First public release.

#### Added

- **Two-column modern interface:** playlists on the left, tracks of the selected
  playlist on the right.
- **Track panel:** the playing track is highlighted in green with a
  **playing** badge.
- **Search box:** instant filtering of saved playlists.
- **Refresh button:** reloads playlists and the track panel.
- **Random / Sequential selection pills:** choose how corrections pick a track;
  the choice is saved in `config.json`.
- **Dark Spotify-inspired theme:** rounded corners and custom button styles.
- **Selection modes:** random and sequential.
- **Shuffle / Repeat options:** enable shuffle and playlist repeat after a
  correction.
- **Wait during ads option:** do not interfere while an ad is playing.
- **Start with Windows:** automatic launch with Windows.
- **Single-instance lock:** two guard instances cannot run at the same time.
- **Correction limit:** a 2-minute break after more than 8 corrections in
  5 minutes.
- **Portable launchers:** `Start.vbs`, `Start.bat`, `Stop.bat`, `Console.bat`.
- **Optional tray version:** `SpotifyListLockerTray.ps1` for users who do not
  want a window.

---

## Türkçe

### v0.5 — 25 Ekim 2026

**Güncel herkese açık sürüm.**

#### Eklendi

- **Varsayılan arayüz dili İngilizce:** Yeni kurulumlarda arayüz İngilizce
  açılır; Türkçe, Ayarlar panelinden anında seçilebilir ve `config.json`
  içinde `language` alanında saklanır.
- **GitHub yayın dosyaları:** `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`,
  `SECURITY.md`, issue/PR şablonları, GitHub Actions CI, `.editorconfig` ve
  `.gitattributes`.
- **İki dilli belgeler:** Kök README, Linux README ve sürüm arşivi belgeleri
  Türkçe ve İngilizce olarak yenilendi.
- **Temiz örnek yapılandırma:** `config.example.json` ve Linux
  `config.example.sh` artık kişisel çalma listesi URI'si içermez.
- **Yerel Rust sürümü:** `rust/` klasöründe her genel sürüm için ayrı exe
  (v0.2–v0.5) üreten yerel bir sürüm ve dördünü birlikte derleyen
  `rust/build.ps1` bulunur. Rust v0.5 exe dosyası, indirme bilgisi yerine
  yalnızca meta veri içeren kalıcı bir çalma geçmişi sunar; ses indirmez.
- Rust uygulamasının penceresi başlangıçta otomatik olarak öne gelir.

#### Düzeltildi

- İngilizce arayüzde arka plan koruma durumlarının Türkçe görünmesi.
- Ayarlar panelindeki kapatma ipucunun, korumayı durduracağını söylemesi.
- Pin düğmesine tıklarken hedef çalma listesinin de değişebilmesi.
- **Karıştır** veya **Tekrar** kapatıldığında ilgili Spotify modunun açık
  kalması; artık kapalı durumlar açıkça uygulanıyor.
- **Reklamda bekle** açıkken hedef liste değişiminin reklam sırasında
  yapılması; geçiş artık reklam bitene kadar bekletiliyor.
- İlk çalıştırmada `config.json` dosyasının bazı durumlarda
  oluşturulmaması; dosya artık her ilk çalıştırmada kaydediliyor.
- İkinci kopya uyarısının yalnızca Türkçe olması; uyarı artık iki dilli.
- Linux beta: bekleme sırasında müziğin duraklatılmasının başarılı bir
  düzeltme olarak kaydedilmesi. Duraklatma artık düzeltme sayılmıyor.
- Linux beta sürüm numarası ve kişisel liste URI'si içeren hata mesajı.
- Eski tray sürümünde hedef liste boşsa uygulamanın boş URI ile çalışmaya
  çalışması; artık açıklayıcı bir uyarı gösterip kapanıyor.

#### Notlar

- Windows sürümünde koruma motoru durumları artık kararlı anahtarlarla
  (`StatusKey`) taşınır; arayüz bunları seçili dile çevirir.
- Linux beta hâlâ yalnızca sıralı moddur ve geliştirici tarafından Ubuntu'da
  test edilmemiştir.

### v0.4 — 25 Ekim 2026

#### Eklendi

- **Liste sabitleme (pin):** Liste satırının sağındaki pin düğmesiyle çalma
  listesi sabitlenir/kaldırılır. Sabitlenen listeler Spotify'daki gibi listenin
  en üstünde, yeşil pin simgesiyle gösterilir. Seçim `config.json` içindeki
  `pinnedPlaylists` alanına yazılır.
- **MIT Lisansı:** `LICENSE` dosyası eklendi; proje GitHub'da yayınlanabilir.
- **Linux beta sürümü:** `linux/spotify-list-locker.sh` — `playerctl` + MPRIS
  `OpenUri` + Spotify Web API ile sıralı mod koruması.
- **GitHub yayın dosyaları:** `.gitignore`, `config.example.json`,
  `CHANGELOG.md`.
- Ayarlar penceresinde sürüm bilgisi ve lisans satırı.

#### Değişti

- Pencere alt başlığında sürüm numarası (`v0.4`) gösterilir.
- Başlangıç günlüğüne sürüm numarası eklendi.

#### Notlar

- Spotify'ın kendi pin verisi resmî CLI'de dışa açık değildir; bu nedenle pinler
  uygulama içinde yönetilir. Spotify'da pinlenen listeler otomatik aktarılmaz.
- Linux betiği bu sürümde **beta**dır; Windows makinede test edilememiştir.

### v0.3 — 25 Ekim 2026

#### Eklendi

- **Ayarlar paneli:** Sağ üstteki dişli düğmesiyle açılan pencere içi panel;
  X, arka plana tıklama veya Esc ile kapanır.
- **Türkçe / İngilizce arayüz:** Dil anında değişir ve `config.json`'a yazılır.
- **Şarkı panelinden şarkı değiştirme:** Listeden bir şarkıya tıklayınca o şarkı
  çalmaya başlar; zaten çalan şarkıya tıklanınca uyarı gösterilir.
- **Reklam dayanıklılığı:** Reklam sırasında tıklanan şarkı kuyruğa alınır ve
  reklam bitince otomatik çalar.
- **Kuyruk doğrulamalı geçiş:** Şarkı, kuyruk başına taşınıp doğrulanır;
  doğrulanamazsa liste sıralı yeniden başlatılır.

#### Düzeltildi

- Panelden şarkı seçerken oluşan yarış durumu (yanlış şarkıya geçiş) giderildi.
- Reklam sırasında yapılan düzeltme denemeleri artık listeyi bozmuyor.

### v0.2 — 24 Ekim 2026

İlk herkese açık sürüm.

#### Eklendi

- **İki sütunlu modern arayüz:** Solda çalma listeleri, sağda seçili listenin
  şarkıları.
- **Şarkı paneli:** Çalan şarkı yeşil vurgulanır ve "çalıyor" rozeti gösterilir.
- **Arama kutusu:** Kayıtlı listeler arasında anında filtreleme.
- **Yenile düğmesi:** Listeleri ve şarkı panelini yeniler.
- **Rastgele / Sıralı seçim pilleri:** Korumanın şarkıyı nasıl seçeceğini
  belirler; seçim `config.json`'a yazılır.
- **Koyu Spotify temalı arayüz:** Yuvarlatılmış köşeler, özel düğme stilleri.
- **Seçim modları:** Rastgele ve sıralı mod.
- **Karıştır / Tekrar seçenekleri:** Düzeltmeden sonra shuffle ve liste
  tekrarının açılması.
- **Reklamda bekle seçeneği:** Reklam sırasında listeye müdahale etmeme.
- **PC açılışında başlat:** Windows ile otomatik başlatma.
- **Tek kopya kilidi:** Aynı anda iki koruma örneği çalışmaz.
- **Düzeltme sınırı:** 5 dakikada 8'den fazla düzeltmede 2 dakikalık mola.
- **Taşınabilir başlatıcılar:** `Start.vbs`, `Start.bat`, `Stop.bat`,
  `Console.bat`.
- **İsteğe bağlı tray sürümü:** Arayüz istemeyenler için
  `SpotifyListLockerTray.ps1`.

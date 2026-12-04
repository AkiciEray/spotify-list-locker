# Spotify List Locker — Linux (beta)

**v0.5** · terminal only · sequential mode

[English](#english) · [Türkçe](#türkçe)

---

## English

The Linux version is a terminal script. It does **not** include the Windows WPF
interface. It keeps Spotify on the selected playlist:

- If playback moves to another album or playlist, it returns to the target
  playlist.
- **Sequential mode** only; there is no random mode.
- It does not interfere while an ad is playing (ads cannot be skipped on free
  accounts).
- It does not interfere while the user has paused playback.
- A short cooldown prevents correction loops.

> **Status: beta.** The script was developed on Windows and has not been tested
> on Ubuntu by the maintainer. It is expected to work on Ubuntu 18.04+ and other
> distributions with bash 4.4+, `playerctl`, `curl`, `jq`, and `dbus`. Feedback
> and fixes are welcome.

### Requirements

- Spotify desktop client (official Linux client), open and signed in
- `playerctl`, `curl`, `jq`, `dbus`
- A free Spotify Developer app (to verify playlist membership)
- The protected playlist must be **public**
  (use `SPOTIFY_ACCESS_TOKEN` for private playlists)

Ubuntu / Debian:

```bash
sudo apt update
sudo apt install playerctl curl jq dbus
```

Fedora:

```bash
sudo dnf install playerctl curl jq dbus-tools
```

Arch:

```bash
sudo pacman -S playerctl curl jq dbus
```

### Setup

```bash
mkdir -p ~/.config/spotify-list-locker
cp config.example.sh ~/.config/spotify-list-locker/config.sh
chmod 600 ~/.config/spotify-list-locker/config.sh
nano ~/.config/spotify-list-locker/config.sh
```

Set these values in `config.sh`:

```bash
PLAYLIST_URI="spotify:playlist:XXXXXXXXXXXXXXXXXXXXXX"
CLIENT_ID="..."
CLIENT_SECRET="..."
```

Replace the 22 `X` characters with your playlist ID. The playlist must be
public unless you provide a user access token.

To get a Client ID / Secret:

1. Sign in at <https://developer.spotify.com/dashboard>.
2. Create a free app with **Create app**.
3. Copy the **Client ID** and **Client Secret** from the app settings.

Make the script executable:

```bash
chmod +x spotify-list-locker.sh
```

### Run

```bash
./spotify-list-locker.sh
```

One-shot check (test):

```bash
./spotify-list-locker.sh --once --verbose
```

Show the version:

```bash
./spotify-list-locker.sh --version
```

Follow the log:

```bash
tail -f ~/.local/state/spotify-list-locker/guard.log
```

### Optional: systemd user service

`~/.config/systemd/user/spotify-list-locker.service`:

```ini
[Unit]
Description=Spotify List Locker (Linux beta)
After=spotify.service

[Service]
Type=simple
ExecStart=%h/SpotifyListLocker/linux/spotify-list-locker.sh
Restart=on-failure
RestartSec=10

[Install]
WantedBy=default.target
```

```bash
systemctl --user daemon-reload
systemctl --user enable --now spotify-list-locker.service
systemctl --user status spotify-list-locker.service
```

> Adjust `ExecStart` to the location where you placed the script.

### Limitations

- **No GUI:** playlist selection, track panel, pins, and settings are only in
  the Windows app. The target playlist is set in `config.sh`.
- **No random mode:** the live queue is not available through MPRIS, so only
  sequential mode is supported. Keep shuffle off in Spotify (the script tries
  `playerctl shuffle Off`; turn it off manually if the client ignores it).
- **Playlist context cannot be verified:** MPRIS does not expose the playback
  context. The script checks whether the current track belongs to the target
  playlist. If the same track exists in another playlist, a deviation may be
  missed.
- **Private playlists:** the Client Credentials flow only reads public
  playlists. Use `SPOTIFY_ACCESS_TOKEN` for private playlists.
- **Ads:** they are not skipped; the script only waits during ads.
- **Single instance:** only one copy can run at a time (`flock`).

### Troubleshooting

- **`playerctl: no players found`** — Spotify is closed or MPRIS is disabled.
  Open Spotify and check `playerctl -l`.
- **`CLIENT_ID and CLIENT_SECRET required`** — edit `config.sh`.
- **`Could not fetch playlist tracks`** — the client credentials are wrong or
  the playlist is private. Make the playlist public or provide a user token.
- **Repeated corrections** — shuffle may still be on in Spotify; turn it off.
  Also make sure the playlist is actually playing.

---

## Türkçe

Linux sürümü bir terminal betiğidir. Windows'taki WPF arayüzünü **içermez**.
Spotify'ı seçilen çalma listesinde tutar:

- Çalma başka bir albüme veya listeye geçerse hedef listeye geri döner.
- Yalnızca **sıralı mod** vardır; rastgele mod yoktur.
- Reklam çalarken müdahale etmez (ücretsiz hesaplarda reklam atlanamaz).
- Kullanıcı müziği duraklattıysa müdahale etmez.
- Kısa bir bekleme süresi, düzeltme döngülerini önler.

> **Durum: beta.** Betik Windows makinede geliştirilmiştir; geliştirici
> tarafından Ubuntu'da test edilmemiştir. Ubuntu 18.04+ ve bash 4.4+,
> `playerctl`, `curl`, `jq`, `dbus` bulunan diğer dağıtımlarda çalışması
> beklenir. Geri bildirim ve düzeltme memnuniyetle karşılanır.

### Gereksinimler

- Spotify masaüstü istemcisi (resmî Linux istemcisi), açık ve giriş yapılmış
- `playerctl`, `curl`, `jq`, `dbus`
- Ücretsiz Spotify Developer uygulaması (liste üyeliğini doğrulamak için)
- Korunacak listenin **herkese açık (public)** olması
  (özel listeler için `SPOTIFY_ACCESS_TOKEN` kullanılabilir)

Ubuntu / Debian:

```bash
sudo apt update
sudo apt install playerctl curl jq dbus
```

Fedora:

```bash
sudo dnf install playerctl curl jq dbus-tools
```

Arch:

```bash
sudo pacman -S playerctl curl jq dbus
```

### Kurulum

```bash
mkdir -p ~/.config/spotify-list-locker
cp config.example.sh ~/.config/spotify-list-locker/config.sh
chmod 600 ~/.config/spotify-list-locker/config.sh
nano ~/.config/spotify-list-locker/config.sh
```

`config.sh` içine şunları yazın:

```bash
PLAYLIST_URI="spotify:playlist:XXXXXXXXXXXXXXXXXXXXXX"
CLIENT_ID="..."
CLIENT_SECRET="..."
```

22 adet `X` karakterini kendi liste kimliğinizle değiştirin. Kullanıcı access
token'ı vermiyorsanız liste herkese açık olmalıdır.

Client ID / Secret almak için:

1. <https://developer.spotify.com/dashboard> adresine giriş yapın.
2. **Create app** ile ücretsiz bir uygulama oluşturun.
3. Uygulama ayarlarından **Client ID** ve **Client Secret** değerlerini
   kopyalayın.

Betiği çalıştırılabilir yapın:

```bash
chmod +x spotify-list-locker.sh
```

### Çalıştırma

```bash
./spotify-list-locker.sh
```

Tek seferlik kontrol (test):

```bash
./spotify-list-locker.sh --once --verbose
```

Sürümü göster:

```bash
./spotify-list-locker.sh --version
```

Günlüğü takip et:

```bash
tail -f ~/.local/state/spotify-list-locker/guard.log
```

### İsteğe bağlı: systemd kullanıcı servisi

`~/.config/systemd/user/spotify-list-locker.service`:

```ini
[Unit]
Description=Spotify List Locker (Linux beta)
After=spotify.service

[Service]
Type=simple
ExecStart=%h/SpotifyListLocker/linux/spotify-list-locker.sh
Restart=on-failure
RestartSec=10

[Install]
WantedBy=default.target
```

```bash
systemctl --user daemon-reload
systemctl --user enable --now spotify-list-locker.service
systemctl --user status spotify-list-locker.service
```

> `ExecStart` yolunu betiği koyduğunuz konuma göre düzeltin.

### Sınırlamalar

- **Arayüz yok:** Liste seçimi, şarkı paneli, pinler ve ayarlar yalnızca
  Windows uygulamasında vardır. Hedef liste `config.sh` ile belirlenir.
- **Rastgele mod yok:** MPRIS üzerinden canlı kuyruk okunamadığı için yalnızca
  sıralı mod desteklenir. Spotify'da karıştırmanın kapalı olması önerilir
  (betik `playerctl shuffle Off` dener; istemci desteklemiyorsa elle kapatın).
- **Liste bağlamı doğrulanamaz:** MPRIS çalma bağlamını (context) dışa açmaz.
  Betik, çalan parçanın hedef listede olup olmadığına bakar. Aynı parça başka
  bir listede de varsa sapma fark edilemeyebilir.
- **Özel listeler:** Client Credentials akışı yalnızca herkese açık listeleri
  okur. Özel liste için `SPOTIFY_ACCESS_TOKEN` kullanın.
- **Reklamlar:** Atlanmaz; reklam sırasında yalnızca beklenir.
- **Tek kopya:** Aynı anda yalnızca bir örnek çalışır (`flock`).

### Sorun giderme

- **`playerctl: no players found`** — Spotify açık değil veya MPRIS kapalı.
  Spotify'ı açın; `playerctl -l` ile kontrol edin.
- **`CLIENT_ID and CLIENT_SECRET required`** — `config.sh` dosyasını
  düzenleyin.
- **`Could not fetch playlist tracks`** — Client bilgileri yanlış veya liste
  özel. Listeyi herkese açık yapın ya da kullanıcı token'ı verin.
- **Sürekli düzeltme** — Spotify'da karıştırma açık olabilir; kapatın.
  Ayrıca listenin gerçekten çaldığından emin olun.

---

## License / Lisans

MIT License. See [`../LICENSE`](../LICENSE).

MIT Lisansı. Ayrıntılar için [`../LICENSE`](../LICENSE) dosyasına bakın.

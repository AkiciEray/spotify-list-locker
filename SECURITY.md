# Security Policy / Güvenlik Politikası

[English](#english) · [Türkçe](#türkçe)

---

## English

### Supported versions

| Version | Supported |
| --- | --- |
| v0.5 | Yes |
| v0.2-v0.4 | No (archived releases) |

### Reporting a vulnerability

Please do **not** open a public issue for a security vulnerability.

Use GitHub's **private vulnerability reporting** for this repository:

1. Open the repository's **Security** tab.
2. Select **Advisories** → **Report a vulnerability**.
3. Include the affected version, a description, reproduction steps, and any
   relevant logs or screenshots.

If private reporting is unavailable, contact the maintainers through the
repository and ask for a private channel before sharing details.

You can expect an initial response within a reasonable time. Please allow time
for a fix and a coordinated release before public disclosure.

### Scope

Spotify List Locker is a local desktop application. It:

- Does not operate a server or collect analytics.
- Does not store Spotify passwords or OAuth tokens in the repository.
- Reads local Spotify CLI output and, on Linux, Spotify Web API data using
  credentials supplied by the user in `config.sh`.
- Stores playlist URIs and app settings in `config.json`, which is ignored by
  Git.
- The Rust v0.5 build stores the last 100 played tracks as metadata in
  `listening-history.json`, which is also ignored by Git.

Security-relevant reports include, for example:

- Command injection or unsafe argument handling in the PowerShell or shell
  scripts.
- Path traversal or unsafe file handling.
- Leakage of credentials, tokens, or personal playlist data.
- A way for a crafted Spotify response to execute code or alter local files.

### Safe configuration

- Keep `config.json`, v0.5 `listening-history.json`, `linux/config.sh`, and
  `guard.log` private.
- Never commit Spotify Client Secrets or access tokens.
- Use a dedicated Spotify Developer app for testing if possible.
- Review pull requests that change command execution or file handling with
  extra care.

### Disclosure policy

We aim to acknowledge reports promptly, validate the issue, prepare a fix, and
publish a release with credit when the reporter agrees. Please do not disclose
the issue publicly before a fix is available.

---

## Türkçe

### Desteklenen sürümler

| Sürüm | Destek |
| --- | --- |
| v0.5 | Evet |
| v0.2-v0.4 | Hayır (arşiv sürümleri) |

### Güvenlik açığı bildirme

Güvenlik açıkları için lütfen **herkese açık issue açmayın**.

Bu depo için GitHub'ın **özel güvenlik açığı bildirimi** özelliğini kullanın:

1. Deponun **Security** sekmesini açın.
2. **Advisories** → **Report a vulnerability** seçeneğini seçin.
3. Etkilenen sürümü, açıklamayı, yeniden üretme adımlarını ve ilgili günlük
   veya ekran görüntülerini ekleyin.

Özel bildirim kullanılamıyorsa ayrıntı paylaşmadan önce depo üzerinden
geliştiricilerle iletişime geçip özel bir kanal isteyin.

Makul bir süre içinde ilk yanıt verilir. Lütfen düzeltme ve koordineli sürüm
yayınlanana kadar konuyu kamuya açıklamayın.

### Kapsam

Spotify List Locker yerel bir masaüstü uygulamasıdır. Uygulama:

- Sunucu işletmez ve analitik veri toplamaz.
- Spotify parolasını veya OAuth token'larını depoda saklamaz.
- Yerel Spotify CLI çıktısını ve Linux'ta kullanıcının `config.sh` içinde
  sağladığı kimlik bilgileriyle Spotify Web API verilerini okur.
- Çalma listesi URI'lerini ve ayarları Git tarafından yok sayılan
  `config.json` içinde saklar.
- Rust v0.5 derlemesi son 100 çalınan şarkının meta verisini yine Git
  tarafından yok sayılan `listening-history.json` içinde saklar.

Güvenlikle ilgili bildirimler şunları içerebilir:

- PowerShell veya shell betiklerinde komut enjeksiyonu ya da güvensiz argüman
  işleme.
- Yol geçişi (path traversal) veya güvensiz dosya işleme.
- Kimlik bilgileri, token'lar veya kişisel çalma listesi verilerinin sızması.
- Hazırlanmış bir Spotify yanıtının kod çalıştırmasına veya yerel dosyaları
  değiştirmesine yol açması.

### Güvenli yapılandırma

- `config.json`, v0.5 `listening-history.json`, `linux/config.sh` ve `guard.log`
  dosyalarını gizli tutun.
- Spotify Client Secret veya erişim token'larını asla commit etmeyin.
- Mümkünse test için ayrı bir Spotify Developer uygulaması kullanın.
- Komut çalıştırmayı veya dosya işlemeyi değiştiren pull request'leri daha
  dikkatli inceleyin.

### Açıklama politikası

Bildirimleri hızlıca yanıtlamayı, sorunu doğrulamayı, düzeltmeyi hazırlamayı ve
bildiren kişi kabul ettiğinde kredili bir sürüm yayınlamayı hedefliyoruz. Lütfen
düzeltme hazır olana kadar sorunu kamuya açıklamayın.

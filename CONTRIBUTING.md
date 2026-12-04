# Contributing to Spotify List Locker

Thanks for your interest in improving Spotify List Locker. This document explains
how to report issues, propose changes, and run the project locally.

## Code of conduct

By participating, you agree to follow [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md).

## Reporting bugs

Open a GitHub issue using the **Bug report** template and include:

- Windows or Linux version, and the app version shown in Settings or with
  `--version`.
- Spotify client type (Microsoft Store / Linux desktop) and version.
- Whether Spotify Free or Premium is active.
- Steps to reproduce, expected behavior, and actual behavior.
- Relevant lines from `guard.log` (remove personal playlist IDs if you prefer).
- Screenshots or a short screen recording when the issue is visual.

Please do **not** open a public issue for security vulnerabilities. Follow
[`SECURITY.md`](SECURITY.md) instead.

## Feature requests

Open an issue using the **Feature request** template. Explain the problem you
want to solve, not only the implementation you have in mind.

## Development setup

### Windows

Requirements:

- Windows 10/11
- Windows PowerShell 5.1
- Microsoft Store Spotify, open and signed in
- Optional: PSScriptAnalyzer for static analysis

Run the app from a console while developing:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -Sta -File .\SpotifyListLockerApp.ps1
```

Or use `Console.bat` to keep the console visible.

Use a separate copy of the project when testing, and do not commit your
`config.json` or `guard.log`.

### Linux

```bash
cd linux
cp config.example.sh ~/.config/spotify-list-locker/config.sh
chmod 600 ~/.config/spotify-list-locker/config.sh
./spotify-list-locker.sh --once --verbose
```

## Static checks

Parse the PowerShell files:

```powershell
$files = Get-ChildItem -Recurse -Filter *.ps1
foreach ($f in $files) {
    $tokens = $null
    $errors = $null
    [System.Management.Automation.Language.Parser]::ParseFile(
        $f.FullName, [ref]$tokens, [ref]$errors
    ) | Out-Null
    if ($errors.Count) { $errors | Format-List }
}
```

Run PSScriptAnalyzer:

```powershell
Invoke-ScriptAnalyzer -Path . -Recurse -Severity Error,Warning
```

Run ShellCheck for the Linux script:

```bash
shellcheck linux/spotify-list-locker.sh
```

## Manual test checklist

Before opening a pull request that changes the interface or guard behavior,
check the relevant items:

- [ ] App starts with `Start.vbs` and with `Console.bat`.
- [ ] English is the default on a fresh `config.json`.
- [ ] Switching to Turkish and back updates all visible text instantly.
- [ ] Playlist search, selection, refresh, and pin/unpin work.
- [ ] Pin clicks do not change the selected target playlist.
- [ ] Track clicks play the requested track.
- [ ] Guard starts, stops, and survives a target playlist change.
- [ ] Random and sequential modes behave as described.
- [ ] Shuffle and repeat are explicitly disabled when their options are off.
- [ ] With **Wait during ads** on, target changes wait until the ad ends.
- [ ] First run creates `config.json` even when Spotify is closed.
- [ ] The second-instance warning appears and is bilingual.
- [ ] No personal playlist URI or token is present in tracked files.

## Style guidelines

- Keep Windows PowerShell 5.1 compatibility.
- Save `.ps1` files as UTF-8 with BOM so Turkish characters work in Windows
  PowerShell 5.1.
- Use 4 spaces for PowerShell indentation and 4 spaces for shell indentation.
- Prefer small, focused functions and stable status keys over UI-specific text
  in the engine.
- Keep user-facing strings in both `tr` and `en` tables.
- Do not add personal playlist URIs, tokens, email addresses, or local paths to
  tracked files.
- Keep `config.json`, `guard.log`, and backup files out of commits.

## Pull requests

1. Fork the repository and create a branch from `main`.
2. Make the change and run the static checks above.
3. Update `README.md`, `CHANGELOG.md`, or the relevant documentation when
   behavior changes.
4. Open a pull request using the template. Describe the problem, the solution,
   and how you tested it.
5. Keep the pull request focused; unrelated refactors should be separate.

## License

By contributing, you agree that your contributions are licensed under the MIT
License. See [`LICENSE`](LICENSE).

---

## Türkçe özet

Spotify List Locker'a katkıda bulunmak istediğiniz için teşekkürler.

- Hata bildirimi için **Bug report** şablonunu kullanın; Windows/Linux sürümünü,
  Spotify istemci türünü, Free/Premium durumunu, yeniden üretme adımlarını ve
  `guard.log` dosyasındaki ilgili satırları ekleyin. Kişisel çalma listesi
  kimliklerini paylaşmadan önce temizleyin.
- Güvenlik açıkları için herkese açık issue açmayın; [`SECURITY.md`](SECURITY.md)
  dosyasındaki özel bildirim yolunu kullanın.
- Geliştirme için Windows PowerShell 5.1 ve Microsoft Store Spotify gerekir.
  Uygulamayı `Console.bat` ile veya
  `powershell.exe -NoProfile -ExecutionPolicy Bypass -Sta -File .\SpotifyListLockerApp.ps1`
  komutuyla çalıştırabilirsiniz.
- `.ps1` dosyalarını Windows PowerShell 5.1 ile uyumlu olacak şekilde UTF-8 BOM
  olarak kaydedin. Arayüz metinlerini hem `tr` hem `en` tablosuna ekleyin.
- `config.json`, `guard.log`, kişisel çalma listesi URI'leri, token'lar ve yerel
  yollar commit edilmemelidir.
- Pull request açmadan önce statik kontrolleri ve ilgili manuel test
  maddelerini çalıştırın. Değişiklik davranışı etkiliyorsa `README.md` veya
  `CHANGELOG.md` dosyasını güncelleyin.
- Katkılarınız MIT Lisansı altında lisanslanır; ayrıntılar için
  [`LICENSE`](LICENSE) dosyasına bakın.

#!/usr/bin/env bash
#
# Spotify List Locker - Linux beta
# ----------------------------
# Seçili Spotify çalma listesi çalarken başka bir albüm/listeye geçilirse
# listeye geri dönen basit bir koruma betiği.
#
# Windows sürümündeki WPF arayüzünün Linux karşılığı yoktur; bu betik
# uçbirimde (terminal) çalışır. Sıralı mod desteklenir.
#
# Gereksinimler:
#   sudo apt install playerctl curl jq dbus
#   Spotify masaüstü istemcisi açık ve hesaba giriş yapılmış olmalı.
#
# Liste üyeliğini doğrulamak için Spotify Web API kullanılır. Ücretsiz bir
# Spotify Developer uygulaması oluşturup Client ID / Client Secret alın:
#   https://developer.spotify.com/dashboard
#
# Kullanım:
#   cp config.example.sh ~/.config/spotify-list-locker/config.sh
#   nano ~/.config/spotify-list-locker/config.sh
#   ./spotify-list-locker.sh
#
# Tek seferlik kontrol (test):
#   ./spotify-list-locker.sh --once
#
set -u

VERSION="0.5"
SCRIPT_NAME="spotify-list-locker"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/spotify-list-locker"
CONFIG_FILE="$CONFIG_DIR/config.sh"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/spotify-list-locker"
CACHE_DIR="$STATE_DIR/cache"
LOG_FILE="$STATE_DIR/guard.log"
LOCK_FILE="$STATE_DIR/lock"
PLAYER="spotify"

ONCE=0
VERBOSE=0
while [ $# -gt 0 ]; do
    case "$1" in
        --once) ONCE=1 ;;
        --verbose|-v) VERBOSE=1 ;;
        --config) shift; CONFIG_FILE="${1:-}" ;;
        --version) echo "$SCRIPT_NAME $VERSION"; exit 0 ;;
        --help|-h)
            sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *) echo "Bilinmeyen seçenek: $1" >&2; exit 2 ;;
    esac
    shift
done

mkdir -p "$STATE_DIR" "$CACHE_DIR"

log() {
    local level="$1"; shift
    local line
    line="$(date '+%Y-%m-%d %H:%M:%S') [$level] $*"
    echo "$line" >> "$LOG_FILE"
    if [ "$VERBOSE" -eq 1 ]; then
        echo "$line"
    fi
}

die() {
    log "ERROR" "$*"
    echo "Hata: $*" >&2
    exit 1
}

# ---------------------------------------------------------------------------
# Yapılandırma
# ---------------------------------------------------------------------------

if [ ! -f "$CONFIG_FILE" ]; then
    die "Ayar dosyası bulunamadı: $CONFIG_FILE (linux/config.example.sh dosyasını kopyalayın)"
fi
# shellcheck disable=SC1090
. "$CONFIG_FILE"

PLAYLIST_URI="${PLAYLIST_URI:-}"
CLIENT_ID="${CLIENT_ID:-}"
CLIENT_SECRET="${CLIENT_SECRET:-}"
ACCESS_TOKEN="${SPOTIFY_ACCESS_TOKEN:-}"
CHECK_INTERVAL="${CHECK_INTERVAL:-5}"
PLAYLIST_REFRESH_SECONDS="${PLAYLIST_REFRESH_SECONDS:-600}"
MAX_CORRECTIONS="${MAX_CORRECTIONS:-8}"
CORRECTION_WINDOW="${CORRECTION_WINDOW:-300}"
COOLDOWN_SECONDS="${COOLDOWN_SECONDS:-120}"

if [[ ! "$PLAYLIST_URI" =~ ^spotify:playlist:[A-Za-z0-9]{22}$ ]]; then
    die "PLAYLIST_URI geçersiz: '$PLAYLIST_URI' (örnek: spotify:playlist:XXXXXXXXXXXXXXXXXXXXXX)"
fi
if [ -z "$ACCESS_TOKEN" ] && { [ -z "$CLIENT_ID" ] || [ -z "$CLIENT_SECRET" ]; }; then
    die "CLIENT_ID ve CLIENT_SECRET gerekli (veya SPOTIFY_ACCESS_TOKEN ortam değişkeni)."
fi

PLAYLIST_ID="${PLAYLIST_URI##*:}"

# ---------------------------------------------------------------------------
# Bağımlılık kontrolü
# ---------------------------------------------------------------------------

for cmd in playerctl curl jq dbus-send flock base64 sort grep seq; do
    command -v "$cmd" >/dev/null 2>&1 || die "'$cmd' bulunamadı. Kurulum: sudo apt install playerctl curl jq dbus util-linux coreutils"
done

# ---------------------------------------------------------------------------
# Tek kopya kilidi
# ---------------------------------------------------------------------------

exec 9>"$LOCK_FILE"
if ! flock -n 9; then
    echo "Spotify List Locker zaten çalışıyor." >&2
    exit 0
fi

# ---------------------------------------------------------------------------
# Spotify Web API: token ve liste üyeliği
# ---------------------------------------------------------------------------

token_valid() {
    local now expiry
    now=$(date +%s)
    expiry=$(cat "$CACHE_DIR/token_expiry" 2>/dev/null || echo 0)
    [ "$now" -lt "$expiry" ] && [ -s "$CACHE_DIR/token" ]
}

get_token() {
    if [ -n "$ACCESS_TOKEN" ]; then
        echo "$ACCESS_TOKEN"
        return 0
    fi
    if token_valid; then
        cat "$CACHE_DIR/token"
        return 0
    fi

    local basic response token expires_in
    basic=$(printf '%s:%s' "$CLIENT_ID" "$CLIENT_SECRET" | base64 | tr -d '\n')
    response=$(curl -fsS -X POST "https://accounts.spotify.com/api/token" \
        -H "Authorization: Basic $basic" \
        -H "Content-Type: application/x-www-form-urlencoded" \
        -d "grant_type=client_credentials" 2>/dev/null) || return 1

    token=$(printf '%s' "$response" | jq -r '.access_token // empty')
    expires_in=$(printf '%s' "$response" | jq -r '.expires_in // 3600')
    [ -n "$token" ] || return 1

    printf '%s' "$token" > "$CACHE_DIR/token"
    echo $(( $(date +%s) + expires_in - 120 )) > "$CACHE_DIR/token_expiry"
    printf '%s' "$token"
}

# Liste parçalarını (track URI) indirir. Başarılıysa 0 döner.
fetch_playlist_tracks() {
    local token offset=0 pages=0 next="true" tmp endpoint response
    tmp="$CACHE_DIR/tracks.tmp"
    : > "$tmp"

    token=$(get_token) || return 1

    # Spotify Web API'de eski uç nokta /tracks, yeni uç nokta /items'dır.
    # İkisini de dene; yanıt alanları track veya item olabilir.
    while [ "$next" = "true" ]; do
        response=""
        for endpoint in items tracks; do
            response=$(curl -fsS \
                -H "Authorization: Bearer $token" \
                "https://api.spotify.com/v1/playlists/$PLAYLIST_ID/$endpoint?limit=100&offset=$offset" 2>/dev/null) && break
            response=""
        done
        [ -n "$response" ] || return 1

        printf '%s' "$response" | jq -r '.items[]? | (.track // .item) | select(. != null) | select(.type == "track") | select(.is_local != true) | .uri' >> "$tmp" || return 1
        next=$(printf '%s' "$response" | jq -r '.next // empty' | grep -q . && echo true || echo false)
        offset=$((offset + 100))
        pages=$((pages + 1))
        [ "$pages" -gt 100 ] && break
    done

    sort -u "$tmp" > "$CACHE_DIR/tracks.txt"
    rm -f "$tmp"
    date +%s > "$CACHE_DIR/tracks_stamp"
    [ -s "$CACHE_DIR/tracks.txt" ]
}

tracks_cache_valid() {
    local stamp now
    stamp=$(cat "$CACHE_DIR/tracks_stamp" 2>/dev/null || echo 0)
    now=$(date +%s)
    [ -s "$CACHE_DIR/tracks.txt" ] && [ $((now - stamp)) -lt "$PLAYLIST_REFRESH_SECONDS" ]
}

ensure_tracks() {
    if tracks_cache_valid; then
        return 0
    fi
    if fetch_playlist_tracks; then
        log "INFO" "Liste şarkıları güncellendi: $(wc -l < "$CACHE_DIR/tracks.txt") parça"
        return 0
    fi
    if [ -s "$CACHE_DIR/tracks.txt" ]; then
        log "WARN" "Liste güncellenemedi; önbellek kullanılıyor."
        return 0
    fi
    return 1
}

track_in_playlist() {
    local uri="$1"
    [ -n "$uri" ] || return 1
    grep -Fxq "$uri" "$CACHE_DIR/tracks.txt" 2>/dev/null
}

# ---------------------------------------------------------------------------
# MPRIS yardımcıları
# ---------------------------------------------------------------------------

player_available() {
    playerctl --player="$PLAYER" status >/dev/null 2>&1
}

player_status() {
    playerctl --player="$PLAYER" status 2>/dev/null || echo "Stopped"
}

meta() {
    playerctl --player="$PLAYER" metadata --format "{{$1}}" 2>/dev/null || true
}

is_ad() {
    local title url trackid
    title=$(meta "xesam:title")
    url=$(meta "xesam:url")
    trackid=$(meta "mpris:trackid")

    case "$title" in
        "Advertisement"|"Reklam"|"Reklam veriliyor") return 0 ;;
    esac
    case "$url" in
        spotify:ad:*) return 0 ;;
    esac
    case "$trackid" in
        *:ad:*|*/ad/*) return 0 ;;
    esac
    return 1
}

open_playlist() {
    if dbus-send --session --print-reply --dest=org.mpris.MediaPlayer2.spotify \
        /org/mpris/MediaPlayer2 org.mpris.MediaPlayer2.Player.OpenUri \
        string:"$PLAYLIST_URI" >/dev/null 2>&1; then
        return 0
    fi
    # Yedek yol: istemci komutu (bazı sürümlerde --uri desteklenir).
    if command -v spotify >/dev/null 2>&1; then
        spotify --uri="$PLAYLIST_URI" >/dev/null 2>&1 &
        return 0
    fi
    return 1
}

try_sequential_mode() {
    # Spotify'ın MPRIS uygulaması destekliyorsa karıştırmayı kapat ve
    # liste tekrarını aç. Desteklemiyorsa sessizce yok sayılır.
    playerctl --player="$PLAYER" shuffle Off >/dev/null 2>&1 || true
    playerctl --player="$PLAYER" loop Playlist >/dev/null 2>&1 || true
}

# ---------------------------------------------------------------------------
# Düzeltme
# ---------------------------------------------------------------------------

correction_times=()

corrections_in_window() {
    local now count=0 t
    now=$(date +%s)
    for t in "${correction_times[@]:-}"; do
        [ -z "$t" ] && continue
        if [ $((now - t)) -lt "$CORRECTION_WINDOW" ]; then
            count=$((count + 1))
        fi
    done
    echo "$count"
}

record_correction() {
    correction_times+=("$(date +%s)")
    local keep=() t now
    now=$(date +%s)
    for t in "${correction_times[@]:-}"; do
        [ -z "$t" ] && continue
        if [ $((now - t)) -lt "$CORRECTION_WINDOW" ]; then
            keep+=("$t")
        fi
    done
    correction_times=("${keep[@]:-}")
}

wait_for_playlist_track() {
    local attempts="$1" i uri
    for i in $(seq 1 "$attempts"); do
        sleep 1.5
        # Kullanıcı bu sırada duraklattıysa zorla devam etme. Bu bir
        # düzeltme başarısı değildir; çağıran taraf kaydetmemelidir.
        if [ "$(player_status)" != "Playing" ]; then
            return 2
        fi
        uri=$(meta "xesam:url")
        if track_in_playlist "$uri"; then
            return 0
        fi
        if [ "$i" -lt "$attempts" ]; then
            playerctl --player="$PLAYER" next >/dev/null 2>&1 || true
        fi
    done
    return 1
}

correct() {
    local reason="$1" before
    before=$(meta "xesam:url")

    if [ "$(corrections_in_window)" -ge "$MAX_CORRECTIONS" ]; then
        log "WARN" "Çok sık düzeltme ($MAX_CORRECTIONS / ${CORRECTION_WINDOW}s); ${COOLDOWN_SECONDS}s bekleniyor."
        sleep "$COOLDOWN_SECONDS"
        correction_times=()
    fi

    log "INFO" "Sapma: $reason (çalan: ${before:-bilinmiyor}); listeye dönülüyor."
    if ! open_playlist; then
        log "ERROR" "Liste açılamadı: $PLAYLIST_URI"
        return 1
    fi

    try_sequential_mode

    local wait_rc
    wait_for_playlist_track 6
    wait_rc=$?
    if [ "$wait_rc" -eq 0 ]; then
        record_correction
        log "INFO" "Listeye dönüldü: $(meta "xesam:url")"
        return 0
    fi

    if [ "$wait_rc" -eq 2 ]; then
        # Kullanıcı bekleme sırasında müziği duraklattı. Bunu başarılı bir
        # düzeltme olarak kaydetme; müzik devam edince yeniden denenecek.
        log "INFO" "Müzik duraklatıldı; düzeltme doğrulanmadı, sonraki kontrolde denenecek."
        return 1
    fi

    log "WARN" "Listeye dönüş doğrulanamadı; sonraki kontrolde yeniden denenecek."
    # Liste değişmiş olabilir; bir sonraki kontrolde üyeliği yeniden indir.
    rm -f "$CACHE_DIR/tracks_stamp"
    return 1
}

# ---------------------------------------------------------------------------
# Ana döngü
# ---------------------------------------------------------------------------

log "INFO" "$SCRIPT_NAME v$VERSION başlatıldı. Hedef: $PLAYLIST_URI"

if ! ensure_tracks; then
    die "Liste şarkıları alınamadı. Client ID/Secret doğru mu? Liste herkese açık mı?"
fi
log "INFO" "Hedef listede $(wc -l < "$CACHE_DIR/tracks.txt") parça bulundu."

if ! player_available; then
    log "WARN" "Spotify masaüstü istemcisi açık değil; bekleniyor."
fi

while true; do
    if ! player_available; then
        [ "$ONCE" -eq 1 ] && { log "WARN" "Spotify kapalı."; exit 1; }
        sleep "$CHECK_INTERVAL"
        continue
    fi

    status=$(player_status)
    if [ "$status" != "Playing" ]; then
        # Duraklatılmışsa kullanıcıya saygı gösterilir.
        [ "$ONCE" -eq 1 ] && log "INFO" "Durum: $status; işlem yapılmadı."
        [ "$ONCE" -eq 1 ] && exit 0
        sleep "$CHECK_INTERVAL"
        continue
    fi

    if is_ad; then
        # Ücretsiz hesaplarda reklam atlanamaz; sadece müdahale edilmez.
        [ "$ONCE" -eq 1 ] && { log "INFO" "Reklam çalıyor; işlem yapılmadı."; exit 0; }
        sleep "$CHECK_INTERVAL"
        continue
    fi

    if ! ensure_tracks; then
        log "WARN" "Liste üyeliği doğrulanamıyor; sonraki kontrol beklenecek."
        sleep "$CHECK_INTERVAL"
        continue
    fi

    current_uri=$(meta "xesam:url")
    if [ -z "$current_uri" ]; then
        # Reklam/yerel dosya/geçiş anı olabilir; temkinli davran.
        [ "$ONCE" -eq 1 ] && { log "INFO" "Parça URI'si okunamadı; işlem yapılmadı."; exit 0; }
        sleep "$CHECK_INTERVAL"
        continue
    fi

    if track_in_playlist "$current_uri"; then
        if [ "$ONCE" -eq 1 ]; then
            log "INFO" "Hedef listede çalıyor: $current_uri"
            exit 0
        fi
        sleep "$CHECK_INTERVAL"
        continue
    fi

    if [ "$ONCE" -eq 1 ]; then
        log "INFO" "Sapma algılandı: $current_uri"
        correct "hedef liste dışı"
        exit $?
    fi

    correct "hedef liste dışı"
    sleep "$CHECK_INTERVAL"
done

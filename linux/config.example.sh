# Spotify List Locker - Linux beta configuration example
# Spotify List Locker - Linux beta ayar örneği
#
# Copy this file to:
#   mkdir -p ~/.config/spotify-list-locker
#   cp config.example.sh ~/.config/spotify-list-locker/config.sh
#   chmod 600 ~/.config/spotify-list-locker/config.sh
# Then edit the values below.
#
# Bu dosyayı şuraya kopyalayın:
#   mkdir -p ~/.config/spotify-list-locker
#   cp config.example.sh ~/.config/spotify-list-locker/config.sh
#   chmod 600 ~/.config/spotify-list-locker/config.sh
# Sonra aşağıdaki değerleri düzenleyin.

# Playlist to protect (22-character Spotify playlist ID).
# Korunacak çalma listesi (22 karakterlik Spotify liste kimliği).
# Replace the X's with your own playlist ID.
# X'leri kendi liste kimliğinizle değiştirin.
PLAYLIST_URI="spotify:playlist:XXXXXXXXXXXXXXXXXXXXXX"

# Spotify Developer app credentials:
# https://developer.spotify.com/dashboard
# The playlist must be public for the Client Credentials flow.
#
# Spotify Developer uygulaması bilgileri:
# https://developer.spotify.com/dashboard
# Client Credentials akışı için liste herkese açık (public) olmalıdır.
CLIENT_ID=""
CLIENT_SECRET=""

# Optional: user access token (for private playlists).
# İsteğe bağlı: kullanıcı access token'ı (özel listeler için).
# SPOTIFY_ACCESS_TOKEN=""

# Check interval in seconds.
# Kontrol aralığı (saniye).
CHECK_INTERVAL=5

# Playlist membership cache refresh interval in seconds.
# Liste üyeliği önbelleğinin yenilenme süresi (saniye).
PLAYLIST_REFRESH_SECONDS=600

# Correction limit: more than MAX_CORRECTIONS in CORRECTION_WINDOW seconds
# triggers a COOLDOWN_SECONDS pause.
#
# Düzeltme sınırı: CORRECTION_WINDOW saniye içinde MAX_CORRECTIONS'tan fazla
# düzeltme olursa COOLDOWN_SECONDS kadar beklenir.
MAX_CORRECTIONS=8
CORRECTION_WINDOW=300
COOLDOWN_SECONDS=120

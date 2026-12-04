#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod config;
mod history;
mod spotify;

use config::Config;
use eframe::egui::{self, Color32, RichText};
use history::Entry as HistoryEntry;
use raw_window_handle::{HasWindowHandle, RawWindowHandle};
use spotify::{Playlist, Track};
use std::net::TcpListener;
use std::time::{Duration, Instant};
use winapi::shared::windef::HWND;
use winapi::um::processthreadsapi::GetCurrentThreadId;
use winapi::um::winuser::{
    AttachThreadInput, BringWindowToTop, GetForegroundWindow, GetWindowThreadProcessId,
    SetFocus, SetForegroundWindow, ShowWindow, SwitchToThisWindow, SW_RESTORE,
};

const APP_VERSION: &str = env!("APP_VERSION");
const HAS_SETTINGS: bool = cfg!(feature = "v03");
const HAS_PINS: bool = cfg!(feature = "v04");
const HAS_HISTORY: bool = cfg!(feature = "v05");

const ACCENT: Color32 = Color32::from_rgb(30, 215, 96);
const PANEL: Color32 = Color32::from_rgb(16, 16, 21);
const CARD: Color32 = Color32::from_rgb(25, 25, 32);
const MUTED: Color32 = Color32::from_rgb(150, 150, 162);

fn status_dot(ui: &mut egui::Ui, color: Color32) {
    let (rect, _) = ui.allocate_exact_size(egui::vec2(10.0, 10.0), egui::Sense::hover());
    ui.painter().circle_filled(rect.center(), 5.0, color);
}

fn split_description(description: &str) -> (String, String) {
    for separator in [" — ", " – ", " - "] {
        if let Some((name, artist)) = description.split_once(separator) {
            return (name.trim().to_string(), artist.trim().to_string());
        }
    }
    (description.trim().to_string(), String::new())
}

fn force_foreground(frame: &eframe::Frame) -> bool {
    let Ok(handle) = frame.window_handle() else {
        return false;
    };
    let hwnd = match handle.as_raw() {
        RawWindowHandle::Win32(win32) => win32.hwnd.get() as HWND,
        _ => return false,
    };

    unsafe {
        let foreground = GetForegroundWindow();
        if foreground == hwnd {
            return true;
        }

        let foreground_thread = GetWindowThreadProcessId(foreground, std::ptr::null_mut());
        let current_thread = GetCurrentThreadId();
        let attached = foreground_thread != 0
            && foreground_thread != current_thread
            && AttachThreadInput(current_thread, foreground_thread, 1) != 0;

        ShowWindow(hwnd, SW_RESTORE);
        BringWindowToTop(hwnd);
        SetForegroundWindow(hwnd);
        SetFocus(hwnd);
        SwitchToThisWindow(hwnd, 1);

        if attached {
            AttachThreadInput(current_thread, foreground_thread, 0);
        }

        GetForegroundWindow() == hwnd
    }
}

struct App {
    config: Config,
    playlists: Vec<Playlist>,
    tracks: Vec<Track>,
    selected_playlist: Option<usize>,
    search: String,
    status: String,
    status_sub: String,
    guard_on: bool,
    last_check: Option<Instant>,
    corrections: Vec<Instant>,
    current_uri: String,
    show_settings: bool,
    show_history: bool,
    history: Vec<HistoryEntry>,
    focus_attempts: u8,
    _instance: TcpListener,
}

enum Action {
    Select(usize),
    Pin(usize),
    PlayTrack(usize),
}

impl App {
    fn new(_cc: &eframe::CreationContext<'_>, instance: TcpListener) -> Self {
        let path = config::config_path();
        let config = Config::load(&path);
        if !path.exists() {
            let _ = config.save(&path);
        }

        let mut app = Self {
            config,
            playlists: Vec::new(),
            tracks: Vec::new(),
            selected_playlist: None,
            search: String::new(),
            status: String::new(),
            status_sub: String::new(),
            guard_on: false,
            last_check: None,
            corrections: Vec::new(),
            current_uri: String::new(),
            show_settings: false,
            show_history: false,
            history: if HAS_HISTORY { history::load() } else { Vec::new() },
            focus_attempts: 0,
            _instance: instance,
        };

        app.status = app.tr("Ready.", "Hazır.").to_string();
        app.status_sub = app
            .tr(
                "Select a playlist, then press Start protection.",
                "Bir çalma listesi seçin, sonra Korumayı başlat'a basın.",
            )
            .to_string();
        app.refresh();
        app
    }

    fn tr<'a>(&self, en: &'a str, tr: &'a str) -> &'a str {
        if self.config.language == "tr" {
            tr
        } else {
            en
        }
    }

    fn config_path(&self) -> std::path::PathBuf {
        config::config_path()
    }

    fn save_config(&mut self) {
        if let Err(err) = self.config.save(&self.config_path()) {
            self.status = format!("Could not save config.json: {err}");
        }
    }

    fn save_history(&mut self) {
        if !HAS_HISTORY {
            return;
        }
        if let Err(err) = history::save(&self.history) {
            self.status_sub = err;
        }
    }

    fn push_history(&mut self, uri: String, name: String, artist: String) {
        if !HAS_HISTORY || uri.is_empty() {
            return;
        }
        if self
            .history
            .first()
            .map(|entry| entry.uri == uri)
            .unwrap_or(false)
        {
            return;
        }
        self.history.insert(
            0,
            HistoryEntry {
                uri,
                name,
                artist,
                played_at: history::now_epoch(),
            },
        );
        self.history.truncate(history::LIMIT);
        self.save_history();
    }

    fn record_history(&mut self, now: &spotify::NowPlaying) {
        if !HAS_HISTORY
            || !now.is_playing
            || now.uri.is_empty()
            || !now.uri.starts_with("spotify:track:")
        {
            return;
        }
        let lower = now.description.to_lowercase();
        if lower.contains("advertisement") || lower.contains("advert") || lower.contains("reklam")
        {
            return;
        }
        if self
            .history
            .first()
            .map(|entry| entry.uri == now.uri)
            .unwrap_or(false)
        {
            return;
        }
        let (name, artist) = if let Some(track) = self.tracks.iter().find(|track| track.uri == now.uri)
        {
            (track.name.clone(), track.artist.clone())
        } else {
            split_description(&now.description)
        };
        let name = if name.is_empty() {
            now.description.clone()
        } else {
            name
        };
        self.push_history(now.uri.clone(), name, artist);
    }

    fn age_label(&self, played_at: u64) -> String {
        let diff = history::now_epoch().saturating_sub(played_at);
        if diff < 60 {
            self.tr("just now", "az önce").to_string()
        } else if diff < 3_600 {
            format!("{} {}", diff / 60, self.tr("min ago", "dk önce"))
        } else if diff < 86_400 {
            format!("{} {}", diff / 3_600, self.tr("h ago", "sa önce"))
        } else {
            format!("{} {}", diff / 86_400, self.tr("d ago", "gün önce"))
        }
    }

    fn refresh(&mut self) {
        match spotify::list_playlists() {
            Ok(list) => {
                self.playlists = list;
                self.status = format!(
                    "{} {}",
                    self.playlists.len(),
                    self.tr("playlists loaded.", "çalma listesi yüklendi.")
                );

                if self.playlists.is_empty() {
                    self.tracks.clear();
                    self.selected_playlist = None;
                    self.status_sub = self
                        .tr(
                            "Spotify is open, but no saved playlists were found.",
                            "Spotify açık, ancak kayıtlı çalma listesi bulunamadı.",
                        )
                        .to_string();
                    return;
                }

                let target = self.config.playlist_uri.clone();
                if let Some(index) = self.playlists.iter().position(|p| p.uri == target) {
                    self.selected_playlist = Some(index);
                    self.load_tracks();
                } else if target.is_empty() {
                    self.select_playlist(0);
                } else {
                    self.selected_playlist = None;
                    self.tracks.clear();
                    self.status_sub = self
                        .tr(
                            "The saved target is not in the playlist list. Pick one below.",
                            "Kayıtlı hedef listede yok. Aşağıdan bir liste seçin.",
                        )
                        .to_string();
                }
            }
            Err(err) => {
                self.playlists.clear();
                self.tracks.clear();
                self.selected_playlist = None;
                self.status = self
                    .tr("Could not load playlists.", "Çalma listeleri yüklenemedi.")
                    .to_string();
                self.status_sub = err;
            }
        }
    }

    fn load_tracks(&mut self) {
        if self.config.playlist_uri.is_empty() {
            self.tracks.clear();
            return;
        }
        match spotify::playlist_tracks(&self.config.playlist_uri) {
            Ok(tracks) => {
                self.tracks = tracks;
                self.status_sub = format!(
                    "{} {}",
                    self.tracks.len(),
                    self.tr("tracks in the target playlist.", "şarkı hedef listede.")
                );
            }
            Err(err) => {
                self.tracks.clear();
                self.status_sub = err;
            }
        }
    }

    fn select_playlist(&mut self, index: usize) {
        let Some((uri, name)) = self
            .playlists
            .get(index)
            .map(|playlist| (playlist.uri.clone(), playlist.name.clone()))
        else {
            return;
        };

        self.selected_playlist = Some(index);
        self.config.playlist_uri = uri;
        self.config.playlist_name = name.clone();
        self.save_config();
        self.load_tracks();
        self.status = format!("{}: {}", self.tr("Target", "Hedef"), name);

        if self.guard_on {
            self.last_check = None;
        }
    }

    fn toggle_pin(&mut self, index: usize) {
        let Some((uri, name)) = self
            .playlists
            .get(index)
            .map(|playlist| (playlist.uri.clone(), playlist.name.clone()))
        else {
            return;
        };

        if let Some(pos) = self.config.pinned_playlists.iter().position(|p| p == &uri) {
            self.config.pinned_playlists.remove(pos);
            self.status = format!("{}: {}", self.tr("Unpinned", "Kaldırıldı"), name);
        } else {
            self.config.pinned_playlists.push(uri);
            self.status = format!("{}: {}", self.tr("Pinned", "Sabitlendi"), name);
        }
        self.save_config();
    }

    fn start_guard(&mut self) {
        if self.config.playlist_uri.is_empty() {
            self.status = self
                .tr("Select a playlist first.", "Önce bir çalma listesi seçin.")
                .to_string();
            return;
        }
        if self.tracks.is_empty() {
            self.load_tracks();
        }
        self.guard_on = true;
        self.last_check = None;
        self.corrections.clear();
        self.status = format!(
            "{}: {}",
            self.tr("Protection started", "Koruma başlatıldı"),
            self.config.playlist_name
        );
        self.status_sub = self
            .tr(
                "Watching Spotify and returning to the target playlist.",
                "Spotify izleniyor ve hedef listeye geri dönülüyor.",
            )
            .to_string();
    }

    fn stop_guard(&mut self) {
        self.guard_on = false;
        self.status = self.tr("Protection stopped.", "Koruma durduruldu.").to_string();
        self.status_sub.clear();
    }

    fn correct(&mut self) {
        let now = Instant::now();
        self.corrections
            .retain(|at| now.duration_since(*at).as_secs() < 300);
        if self.corrections.len() >= 8 {
            self.status = self
                .tr(
                    "Too many corrections; waiting before trying again.",
                    "Çok fazla düzeltme; yeniden denemeden önce bekleniyor.",
                )
                .to_string();
            return;
        }

        let shuffle = self.config.select_mode == "random" && self.config.auto_shuffle;
        let _ = spotify::set_shuffle(shuffle);
        if self.config.repeat_context {
            let _ = spotify::set_repeat_context();
        }

        match spotify::play(&self.config.playlist_uri) {
            Ok(()) => {
                self.corrections.push(now);
                self.status = format!(
                    "{}: {}",
                    self.tr("Corrected to", "Şu listeye dönüldü"),
                    self.config.playlist_name
                );
            }
            Err(err) => {
                self.status = self
                    .tr("Could not correct playback.", "Oynatma düzeltilemedi.")
                    .to_string();
                self.status_sub = err;
            }
        }
    }

    fn tick(&mut self) {
        if !self.guard_on && !HAS_HISTORY {
            return;
        }
        let interval = self.config.check_interval_seconds.max(2);
        let due = self
            .last_check
            .map(|at| at.elapsed().as_secs() >= interval)
            .unwrap_or(true);
        if !due {
            return;
        }
        self.last_check = Some(Instant::now());

        match spotify::now_playing() {
            Ok(now) => {
                self.current_uri = now.uri.clone();
                if now.uri.is_empty() {
                    if self.guard_on {
                        self.status = self.tr("Nothing is playing.", "Hiçbir şey çalmıyor.").to_string();
                    }
                    return;
                }

                let lower = now.description.to_lowercase();
                if self.config.skip_ads
                    && (lower.contains("advertisement")
                        || lower.contains("advert")
                        || lower.contains("reklam"))
                {
                    if self.guard_on {
                        self.status = self
                            .tr("Ad playing; waiting.", "Reklam çalıyor; bekleniyor.")
                            .to_string();
                        self.status_sub = now.description;
                    }
                    return;
                }

                if !now.is_playing {
                    if self.guard_on {
                        self.status = self.tr("Playback paused.", "Oynatma duraklatıldı.").to_string();
                        self.status_sub = now.description;
                    }
                    return;
                }

                self.record_history(&now);

                if !self.guard_on {
                    self.status = self
                        .tr(
                            "Listening history is recording.",
                            "Çalma geçmişi kaydediliyor.",
                        )
                        .to_string();
                    self.status_sub = now.description;
                    return;
                }

                let in_target = (!self.config.playlist_name.is_empty()
                    && now.context == self.config.playlist_name)
                    || self.tracks.iter().any(|track| track.uri == now.uri);

                if in_target {
                    self.status = format!(
                        "{}: {}",
                        self.tr("Protecting", "Korunuyor"),
                        self.config.playlist_name
                    );
                    self.status_sub = now.description;
                } else if self.tracks.is_empty() {
                    self.status = self
                        .tr(
                            "Target tracks are not loaded; press Refresh.",
                            "Hedef şarkılar yüklenmedi; Yenile'ye basın.",
                        )
                        .to_string();
                } else {
                    self.status_sub = now.description;
                    self.correct();
                }
            }
            Err(err) => {
                if self.guard_on || HAS_HISTORY {
                    self.status = self
                        .tr("Spotify is not reachable.", "Spotify'a ulaşılamıyor.")
                        .to_string();
                    self.status_sub = err;
                }
            }
        }
    }

    fn top_bar(&mut self, ctx: &egui::Context) {
        egui::TopBottomPanel::top("top")
            .frame(egui::Frame::none().fill(PANEL).inner_margin(egui::Margin::symmetric(16.0, 10.0)))
            .show(ctx, |ui| {
                ui.horizontal(|ui| {
                    ui.heading(
                        RichText::new("Spotify List Locker")
                            .color(Color32::from_rgb(240, 240, 245))
                            .size(20.0),
                    );
                    ui.label(RichText::new(format!("v{APP_VERSION} · Rust")).color(MUTED).size(12.0));
                    ui.add_space(14.0);
                    let search_hint = self.tr("Search playlists", "Listelerde ara").to_string();
                    ui.add(
                        egui::TextEdit::singleline(&mut self.search)
                            .hint_text(search_hint)
                            .desired_width(230.0),
                    );

                    if ui.button(self.tr("Refresh", "Yenile")).clicked() {
                        self.refresh();
                    }

                    ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                        if ui.button(self.tr("Open Spotify", "Spotify'ı aç")).clicked() {
                            let _ = spotify::open_item("spotify:");
                        }
                        if HAS_HISTORY {
                            let label = format!(
                                "{} ({})",
                                self.tr("History", "Çalma geçmişi"),
                                self.history.len()
                            );
                            if ui.button(label).clicked() {
                                self.show_history = true;
                            }
                        }
                        if HAS_SETTINGS && ui.button(self.tr("Settings", "Ayarlar")).clicked() {
                            self.show_settings = true;
                        }
                        if self.guard_on {
                            status_dot(ui, ACCENT);
                        } else {
                            status_dot(ui, MUTED);
                        }
                    });
                });
            });
    }

    fn playlist_panel(&mut self, ctx: &egui::Context, actions: &mut Vec<Action>) {
        let query = self.search.to_lowercase();
        let mut rows: Vec<(usize, String, String, bool, bool)> = self
            .playlists
            .iter()
            .enumerate()
            .filter(|(_, playlist)| query.is_empty() || playlist.name.to_lowercase().contains(&query))
            .map(|(index, playlist)| {
                let pinned = self.config.pinned_playlists.iter().any(|uri| uri == &playlist.uri);
                let selected = self.selected_playlist == Some(index);
                (
                    index,
                    playlist.name.clone(),
                    playlist.uri.clone(),
                    pinned,
                    selected,
                )
            })
            .collect();
        rows.sort_by_key(|row| (!row.3, row.1.to_lowercase()));

        egui::SidePanel::left("playlists")
            .resizable(true)
            .default_width(310.0)
            .width_range(240.0..=460.0)
            .frame(egui::Frame::none().fill(PANEL).inner_margin(egui::Margin::symmetric(14.0, 12.0)))
            .show(ctx, |ui| {
                ui.horizontal(|ui| {
                    ui.label(RichText::new(self.tr("Playlists", "Çalma listeleri")).strong());
                    ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                        ui.label(RichText::new(format!("{}", rows.len())).color(MUTED).size(12.0));
                    });
                });
                ui.separator();

                egui::ScrollArea::vertical()
                    .auto_shrink([false, false])
                    .show(ui, |ui| {
                        if rows.is_empty() {
                            ui.add_space(8.0);
                            ui.label(RichText::new(self.tr("No playlists found.", "Liste bulunamadı.")).color(MUTED));
                            return;
                        }

                        for (index, name, _uri, pinned, selected) in &rows {
                            ui.horizontal(|ui| {
                                let label = if *pinned {
                                    format!("★ {name}")
                                } else {
                                    name.clone()
                                };
                                if ui.selectable_label(*selected, label).clicked() {
                                    actions.push(Action::Select(*index));
                                }
                                ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                                    if HAS_PINS {
                                        let pin_label = if *pinned { "★" } else { "☆" };
                                        if ui
                                            .small_button(pin_label)
                                            .on_hover_text(self.tr("Pin playlist", "Listeyi sabitle"))
                                            .clicked()
                                        {
                                            actions.push(Action::Pin(*index));
                                        }
                                    }
                                });
                            });
                        }
                    });
            });
    }

    fn track_panel(&mut self, ctx: &egui::Context, actions: &mut Vec<Action>) {
        egui::CentralPanel::default()
            .frame(egui::Frame::none().fill(PANEL).inner_margin(egui::Margin::symmetric(16.0, 12.0)))
            .show(ctx, |ui| {
                ui.horizontal(|ui| {
                    let title = if self.config.playlist_name.is_empty() {
                        self.tr("No playlist selected", "Liste seçilmedi").to_string()
                    } else {
                        self.config.playlist_name.clone()
                    };
                    ui.label(RichText::new(title).size(18.0).strong());
                    ui.label(RichText::new(format!("{}", self.tracks.len())).color(MUTED).size(12.0));
                    ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                        if HAS_PINS {
                            if let Some(index) = self.selected_playlist {
                                let pinned = self
                                    .playlists
                                    .get(index)
                                    .map(|p| self.config.pinned_playlists.iter().any(|uri| uri == &p.uri))
                                    .unwrap_or(false);
                                let label = if pinned {
                                    self.tr("Unpin", "Sabitlemeyi kaldır")
                                } else {
                                    self.tr("Pin", "Sabitle")
                                };
                                if ui.button(label).clicked() {
                                    actions.push(Action::Pin(index));
                                }
                            }
                        }
                    });
                });
                ui.separator();

                egui::ScrollArea::vertical()
                    .auto_shrink([false, false])
                    .show(ui, |ui| {
                        if self.tracks.is_empty() {
                            ui.add_space(10.0);
                            ui.label(
                                RichText::new(self.tr(
                                    "No tracks loaded. Select a playlist or press Refresh.",
                                    "Şarkı yüklenmedi. Bir liste seçin veya Yenile'ye basın.",
                                ))
                                .color(MUTED),
                            );
                            return;
                        }

                        for (index, track) in self.tracks.iter().enumerate() {
                            ui.horizontal(|ui| {
                                let playing = self.current_uri == track.uri;
                                let label = if playing {
                                    format!("▶  {}  —  {}", track.name, track.artist)
                                } else {
                                    format!("{}  —  {}", track.name, track.artist)
                                };
                                let text = RichText::new(label).color(if playing { ACCENT } else { Color32::from_rgb(225, 225, 232) });
                                if ui.selectable_label(playing, text).clicked() {
                                    actions.push(Action::PlayTrack(index));
                                }
                            });
                        }
                    });

                ui.separator();
                ui.horizontal(|ui| {
                    let (label, fill) = if self.guard_on {
                        (self.tr("Stop protection", "Korumayı durdur"), Color32::from_rgb(64, 64, 74))
                    } else {
                        (self.tr("Start protection", "Korumayı başlat"), ACCENT)
                    };
                    let text_color = if self.guard_on { Color32::WHITE } else { Color32::BLACK };
                    if ui
                        .add_sized(
                            [210.0, 44.0],
                            egui::Button::new(RichText::new(label).size(15.0).color(text_color).strong())
                                .fill(fill),
                        )
                        .clicked()
                    {
                        if self.guard_on {
                            self.stop_guard();
                        } else {
                            self.start_guard();
                        }
                    }

                    ui.add_space(10.0);
                    let correction_label = self.tr("Correction:", "Düzeltme:").to_string();
                    let random_label = self.tr("Random", "Rastgele").to_string();
                    let sequential_label = self.tr("Sequential", "Sıralı").to_string();
                    let play_target_label = self.tr("Play target", "Hedefi çal").to_string();
                    ui.label(correction_label);
                    ui.radio_value(
                        &mut self.config.select_mode,
                        "random".to_string(),
                        random_label,
                    );
                    ui.radio_value(
                        &mut self.config.select_mode,
                        "sequential".to_string(),
                        sequential_label,
                    );
                    if ui.button(play_target_label).clicked() {
                        if !self.config.playlist_uri.is_empty() {
                            if let Err(err) = spotify::play(&self.config.playlist_uri) {
                                self.status_sub = err;
                            }
                        }
                    }
                });
            });
    }

    fn settings_window(&mut self, ctx: &egui::Context) {
        if !HAS_SETTINGS || !self.show_settings {
            return;
        }

        let title = self.tr("Settings", "Ayarlar").to_string();
        let language_label = self.tr("Language:", "Dil:").to_string();
        let check_label = self
            .tr("Check every (seconds)", "Kontrol aralığı (saniye)")
            .to_string();
        let shuffle_label = self
            .tr(
                "Enable shuffle in random mode",
                "Rastgele modda karıştırmayı aç",
            )
            .to_string();
        let repeat_label = self
            .tr("Repeat the playlist", "Çalma listesini tekrarla")
            .to_string();
        let ads_label = self
            .tr("Wait during ads", "Reklamlarda bekle")
            .to_string();
        let note = self
            .tr(
                "Settings are saved to config.json in the app folder.",
                "Ayarlar uygulama klasöründeki config.json dosyasına kaydedilir.",
            )
            .to_string();
        let close_label = self.tr("Close", "Kapat").to_string();

        let mut window_open = true;
        let mut close_clicked = false;
        let mut changed = false;
        egui::Window::new(title)
            .open(&mut window_open)
            .resizable(false)
            .default_width(420.0)
            .show(ctx, |ui| {
                ui.horizontal(|ui| {
                    ui.label(language_label);
                    changed |= ui
                        .selectable_value(&mut self.config.language, "en".to_string(), "English")
                        .changed();
                    changed |= ui
                        .selectable_value(&mut self.config.language, "tr".to_string(), "Türkçe")
                        .changed();
                });
                ui.add_space(6.0);
                changed |= ui
                    .add(
                        egui::Slider::new(&mut self.config.check_interval_seconds, 2..=60)
                            .text(check_label),
                    )
                    .changed();
                changed |= ui
                    .checkbox(&mut self.config.auto_shuffle, shuffle_label)
                    .changed();
                changed |= ui
                    .checkbox(&mut self.config.repeat_context, repeat_label)
                    .changed();
                changed |= ui
                    .checkbox(&mut self.config.skip_ads, ads_label)
                    .changed();
                ui.add_space(8.0);
                ui.label(RichText::new(note).color(MUTED).size(11.0));
                ui.add_space(8.0);
                if ui.button(close_label).clicked() {
                    close_clicked = true;
                }
            });

        if changed {
            self.save_config();
        }
        self.show_settings = window_open && !close_clicked;
    }

    fn history_window(&mut self, ctx: &egui::Context) {
        if !HAS_HISTORY || !self.show_history {
            return;
        }

        let title = self.tr("Listening history", "Çalma geçmişi").to_string();
        let clear_label = self.tr("Clear history", "Geçmişi temizle").to_string();
        let note = self
            .tr(
                "History is saved to listening-history.json in the app folder.",
                "Geçmiş, uygulama klasöründeki listening-history.json dosyasına kaydedilir.",
            )
            .to_string();
        let empty_label = self
            .tr(
                "No tracks yet. Start playback in Spotify; it will appear here.",
                "Henüz şarkı yok. Spotify'da çalmaya başlayın; burada görünecek.",
            )
            .to_string();

        let mut open = true;
        let mut clear = false;
        let mut play_uri: Option<(String, String)> = None;

        egui::Window::new(title)
            .open(&mut open)
            .resizable(true)
            .collapsible(false)
            .default_width(560.0)
            .show(ctx, |ui| {
                ui.horizontal(|ui| {
                    ui.label(
                        RichText::new(format!(
                            "{} {}",
                            self.history.len(),
                            self.tr("tracks", "şarkı")
                        ))
                        .color(MUTED)
                        .size(12.0),
                    );
                    ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                        if ui
                            .add_enabled(
                                !self.history.is_empty(),
                                egui::Button::new(clear_label.clone()),
                            )
                            .clicked()
                        {
                            clear = true;
                        }
                    });
                });
                ui.separator();

                egui::ScrollArea::vertical()
                    .auto_shrink([false, false])
                    .max_height(430.0)
                    .show(ui, |ui| {
                        if self.history.is_empty() {
                            ui.add_space(8.0);
                            ui.label(RichText::new(&empty_label).color(MUTED));
                            return;
                        }

                        for entry in &self.history {
                            let label = if entry.artist.is_empty() {
                                entry.name.clone()
                            } else {
                                format!("{} — {}", entry.name, entry.artist)
                            };
                            ui.horizontal(|ui| {
                                if ui
                                    .selectable_label(
                                        false,
                                        RichText::new(label).color(Color32::from_rgb(225, 225, 232)),
                                    )
                                    .on_hover_text(self.tr(
                                        "Play this track again",
                                        "Bu şarkıyı yeniden çal",
                                    ))
                                    .clicked()
                                {
                                    play_uri = Some((entry.uri.clone(), entry.name.clone()));
                                }
                                ui.with_layout(
                                    egui::Layout::right_to_left(egui::Align::Center),
                                    |ui| {
                                        ui.label(
                                            RichText::new(self.age_label(entry.played_at))
                                                .color(MUTED)
                                                .size(11.0),
                                        );
                                    },
                                );
                            });
                        }
                    });

                ui.add_space(6.0);
                ui.label(RichText::new(note).color(MUTED).size(11.0));
            });

        if clear {
            self.history.clear();
            self.save_history();
            self.status = self
                .tr("Listening history cleared.", "Çalma geçmişi temizlendi.")
                .to_string();
            self.status_sub.clear();
        }

        if let Some((uri, name)) = play_uri {
            match spotify::play(&uri) {
                Ok(()) => {
                    self.status = format!("{}: {}", self.tr("Playing", "Çalınıyor"), name);
                    self.status_sub.clear();
                    self.current_uri = uri;
                }
                Err(err) => self.status_sub = err,
            }
        }

        self.show_history = open;
    }

    fn status_bar(&mut self, ctx: &egui::Context) {
        egui::TopBottomPanel::bottom("status")
            .frame(egui::Frame::none().fill(Color32::from_rgb(12, 12, 16)).inner_margin(egui::Margin::symmetric(16.0, 6.0)))
            .show(ctx, |ui| {
                ui.horizontal(|ui| {
                    let color = if self.guard_on { ACCENT } else { MUTED };
                    status_dot(ui, color);
                    ui.label(RichText::new(&self.status).size(12.0));
                    ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                        ui.label(RichText::new(&self.status_sub).color(MUTED).size(11.0));
                    });
                });
            });
    }

    fn handle_actions(&mut self, actions: Vec<Action>) {
        for action in actions {
            match action {
                Action::Select(index) => self.select_playlist(index),
                Action::Pin(index) => self.toggle_pin(index),
                Action::PlayTrack(index) => {
                    let Some((uri, name, artist)) = self.tracks.get(index).map(|track| {
                        (
                            track.uri.clone(),
                            track.name.clone(),
                            track.artist.clone(),
                        )
                    }) else {
                        continue;
                    };

                    match spotify::play(&uri) {
                        Ok(()) => {
                            self.status =
                                format!("{}: {}", self.tr("Playing", "Çalınıyor"), name);
                            self.status_sub = artist;
                            self.current_uri = uri;
                        }
                        Err(err) => self.status_sub = err,
                    }
                }
            }
        }
    }
}

impl eframe::App for App {
    fn update(&mut self, ctx: &egui::Context, _frame: &mut eframe::Frame) {
        if self.focus_attempts < 6 {
            self.focus_attempts += 1;
            if force_foreground(_frame) {
                self.focus_attempts = 6;
            }
        }

        self.tick();

        let mut actions = Vec::new();
        self.top_bar(ctx);
        self.playlist_panel(ctx, &mut actions);
        self.track_panel(ctx, &mut actions);
        self.status_bar(ctx);
        self.settings_window(ctx);
        self.history_window(ctx);
        self.handle_actions(actions);

        ctx.request_repaint_after(Duration::from_millis(500));
    }
}

fn main() -> eframe::Result<()> {
    let instance = match TcpListener::bind("127.0.0.1:49873") {
        Ok(listener) => listener,
        Err(_) => {
            spotify::message_box(
                "Spotify List Locker",
                "Another Spotify List Locker copy is already running.",
            );
            return Ok(());
        }
    };

    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default()
            .with_inner_size([1080.0, 760.0])
            .with_min_inner_size([900.0, 620.0])
            .with_active(true)
            .with_visible(true)
            .with_title(format!("Spotify List Locker v{APP_VERSION} · Rust")),
        ..Default::default()
    };

    eframe::run_native(
        "Spotify List Locker",
        options,
        Box::new(move |cc| {
            let mut visuals = egui::Visuals::dark();
            visuals.panel_fill = PANEL;
            visuals.window_fill = CARD;
            visuals.extreme_bg_color = Color32::from_rgb(12, 12, 16);
            visuals.faint_bg_color = Color32::from_rgb(22, 22, 28);
            visuals.selection.bg_fill = Color32::from_rgb(18, 58, 32);
            visuals.hyperlink_color = ACCENT;
            visuals.widgets.inactive.fg_stroke.color = Color32::from_rgb(220, 220, 228);
            cc.egui_ctx.set_visuals(visuals);
            Box::new(App::new(cc, instance))
        }),
    )
}

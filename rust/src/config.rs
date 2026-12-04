use serde::{Deserialize, Serialize};
use std::fs;
use std::path::{Path, PathBuf};

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Config {
    #[serde(default)]
    pub playlist_uri: String,
    #[serde(default)]
    pub playlist_name: String,
    #[serde(default = "default_interval")]
    pub check_interval_seconds: u64,
    #[serde(default = "default_true")]
    pub auto_shuffle: bool,
    #[serde(default = "default_true")]
    pub repeat_context: bool,
    #[serde(default = "default_true")]
    pub skip_ads: bool,
    #[serde(default = "default_mode")]
    pub select_mode: String,
    #[serde(default = "default_language")]
    pub language: String,
    #[serde(default)]
    pub pinned_playlists: Vec<String>,
}

fn default_interval() -> u64 {
    4
}

fn default_true() -> bool {
    true
}

fn default_mode() -> String {
    "random".to_string()
}

fn default_language() -> String {
    if cfg!(feature = "v05") {
        "en".to_string()
    } else {
        "tr".to_string()
    }
}

impl Default for Config {
    fn default() -> Self {
        Self {
            playlist_uri: String::new(),
            playlist_name: String::new(),
            check_interval_seconds: default_interval(),
            auto_shuffle: true,
            repeat_context: true,
            skip_ads: true,
            select_mode: default_mode(),
            language: default_language(),
            pinned_playlists: Vec::new(),
        }
    }
}

impl Config {
    pub fn load(path: &Path) -> Self {
        match fs::read_to_string(path) {
            Ok(text) => serde_json::from_str(&text).unwrap_or_default(),
            Err(_) => Self::default(),
        }
    }

    pub fn save(&self, path: &Path) -> Result<(), String> {
        let text = serde_json::to_string_pretty(self).map_err(|e| e.to_string())?;
        fs::write(path, text).map_err(|e| e.to_string())
    }
}

pub fn app_dir() -> PathBuf {
    std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(Path::to_path_buf))
        .unwrap_or_else(|| PathBuf::from("."))
}

pub fn config_path() -> PathBuf {
    app_dir().join("config.json")
}

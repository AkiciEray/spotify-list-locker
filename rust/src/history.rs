use serde::{Deserialize, Serialize};
use std::fs;
use std::path::PathBuf;
use std::time::{SystemTime, UNIX_EPOCH};

pub const LIMIT: usize = 100;

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Entry {
    #[serde(default)]
    pub uri: String,
    #[serde(default)]
    pub name: String,
    #[serde(default)]
    pub artist: String,
    #[serde(default)]
    pub played_at: u64,
}

pub fn path() -> PathBuf {
    crate::config::app_dir().join("listening-history.json")
}

pub fn load() -> Vec<Entry> {
    let Ok(text) = fs::read_to_string(path()) else {
        return Vec::new();
    };
    let mut entries: Vec<Entry> = serde_json::from_str(&text).unwrap_or_default();
    entries.retain(|entry| !entry.uri.is_empty());
    entries.truncate(LIMIT);
    entries
}

pub fn save(entries: &[Entry]) -> Result<(), String> {
    let text = serde_json::to_string_pretty(entries).map_err(|e| e.to_string())?;
    fs::write(path(), text).map_err(|e| e.to_string())
}

pub fn now_epoch() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_secs())
        .unwrap_or(0)
}

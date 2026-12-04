use serde_json::Value;
use std::os::windows::process::CommandExt;
use std::path::PathBuf;
use std::process::Command;
use std::ptr;

use winapi::um::shellapi::ShellExecuteW;
use winapi::um::winuser::{MessageBoxW, MB_ICONERROR, MB_OK, SW_SHOWNORMAL};

const CREATE_NO_WINDOW: u32 = 0x0800_0000;

#[derive(Clone, Debug)]
pub struct Playlist {
    pub uri: String,
    pub name: String,
}

#[derive(Clone, Debug)]
pub struct Track {
    pub uri: String,
    pub name: String,
    pub artist: String,
}

#[derive(Clone, Debug, Default)]
pub struct NowPlaying {
    pub uri: String,
    pub description: String,
    pub context: String,
    pub is_playing: bool,
}

pub fn cli_path() -> PathBuf {
    if let Ok(path) = std::env::var("SPOTIFY_CLI") {
        return PathBuf::from(path);
    }
    let local = std::env::var("LOCALAPPDATA").unwrap_or_default();
    PathBuf::from(local)
        .join("Microsoft")
        .join("WindowsApps")
        .join("spotify_cli.exe")
}

fn run(args: &[&str]) -> Result<String, String> {
    let cli = cli_path();
    if !cli.exists() {
        return Err(format!(
            "spotify_cli.exe not found at {}. Install Microsoft Store Spotify.",
            cli.display()
        ));
    }

    let output = Command::new(&cli)
        .args(args)
        .creation_flags(CREATE_NO_WINDOW)
        .output()
        .map_err(|e| format!("Could not start spotify_cli.exe: {e}"))?;

    let stdout = String::from_utf8_lossy(&output.stdout).trim().to_string();
    let stderr = String::from_utf8_lossy(&output.stderr).trim().to_string();

    if output.status.success() {
        Ok(stdout)
    } else {
        let detail = if stderr.is_empty() { stdout } else { stderr };
        Err(if detail.is_empty() {
            format!("spotify_cli exited with code {:?}", output.status.code())
        } else {
            detail
        })
    }
}

pub fn list_playlists() -> Result<Vec<Playlist>, String> {
    let text = run(&[
        "library",
        "list",
        "--type",
        "playlist",
        "--limit",
        "200",
        "--format",
        "json",
    ])?;
    let value: Value = serde_json::from_str(&text).map_err(|e| format!("Invalid playlist JSON: {e}"))?;
    let mut out = Vec::new();
    if let Some(items) = value.get("items").and_then(Value::as_array) {
        for item in items {
            let uri = item.get("uri").and_then(Value::as_str).unwrap_or_default();
            let name = item.get("name").and_then(Value::as_str).unwrap_or_default();
            if uri.starts_with("spotify:playlist:") {
                out.push(Playlist {
                    uri: uri.to_string(),
                    name: name.to_string(),
                });
            }
        }
    }
    Ok(out)
}

pub fn playlist_tracks(uri: &str) -> Result<Vec<Track>, String> {
    let text = run(&["playlist", "get", uri, "--limit", "300", "--format", "json"])?;
    let value: Value = serde_json::from_str(&text).map_err(|e| format!("Invalid track JSON: {e}"))?;
    let mut out = Vec::new();
    if let Some(items) = value.get("tracks").and_then(Value::as_array) {
        for item in items {
            let track_uri = item.get("uri").and_then(Value::as_str).unwrap_or_default();
            let name = item.get("name").and_then(Value::as_str).unwrap_or_default();
            let artist = item
                .get("artists")
                .and_then(Value::as_array)
                .map(|artists| {
                    artists
                        .iter()
                        .filter_map(Value::as_str)
                        .collect::<Vec<_>>()
                        .join(", ")
                })
                .unwrap_or_default();
            if track_uri.starts_with("spotify:track:") {
                out.push(Track {
                    uri: track_uri.to_string(),
                    name: name.to_string(),
                    artist,
                });
            }
        }
    }
    Ok(out)
}

pub fn now_playing() -> Result<NowPlaying, String> {
    let text = run(&["now-playing", "--format", "json"])?;
    let value: Value = serde_json::from_str(&text).map_err(|e| format!("Invalid now-playing JSON: {e}"))?;
    let current = match value.get("currently_playing") {
        Some(item) if !item.is_null() => item,
        _ => return Ok(NowPlaying::default()),
    };
    Ok(NowPlaying {
        uri: current.get("uri").and_then(Value::as_str).unwrap_or_default().to_string(),
        description: current
            .get("description")
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_string(),
        context: current
            .get("context_description")
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_string(),
        is_playing: current
            .get("is_playing")
            .and_then(Value::as_bool)
            .unwrap_or(false),
    })
}

pub fn play(uri: &str) -> Result<(), String> {
    run(&["play", uri]).map(|_| ())
}

pub fn set_shuffle(on: bool) -> Result<(), String> {
    run(&["shuffle", if on { "on" } else { "off" }]).map(|_| ())
}

pub fn set_repeat_context() -> Result<(), String> {
    run(&["repeat", "context"]).map(|_| ())
}

fn wide(text: &str) -> Vec<u16> {
    text.encode_utf16().chain(std::iter::once(0)).collect()
}

fn shell_open(target: &str) -> bool {
    let operation = wide("open");
    let file = wide(target);
    let result = unsafe {
        ShellExecuteW(
            ptr::null_mut(),
            operation.as_ptr(),
            file.as_ptr(),
            ptr::null(),
            ptr::null(),
            SW_SHOWNORMAL,
        )
    } as isize;
    result > 32
}

pub fn open_item(uri: &str) -> Result<(), String> {
    if shell_open(uri) {
        return Ok(());
    }

    let web = if let Some(id) = uri.strip_prefix("spotify:track:") {
        Some(format!("https://open.spotify.com/track/{id}"))
    } else if let Some(id) = uri.strip_prefix("spotify:playlist:") {
        Some(format!("https://open.spotify.com/playlist/{id}"))
    } else if let Some(id) = uri.strip_prefix("spotify:album:") {
        Some(format!("https://open.spotify.com/album/{id}"))
    } else {
        None
    };

    match web {
        Some(url) if shell_open(&url) => Ok(()),
        _ => Err("Could not open the Spotify link.".to_string()),
    }
}

pub fn message_box(title: &str, text: &str) {
    let title = wide(title);
    let text = wide(text);
    unsafe {
        MessageBoxW(
            ptr::null_mut(),
            text.as_ptr(),
            title.as_ptr(),
            MB_OK | MB_ICONERROR,
        );
    }
}

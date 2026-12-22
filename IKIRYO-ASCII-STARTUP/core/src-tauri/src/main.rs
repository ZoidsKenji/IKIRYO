#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use base64::{engine::general_purpose::STANDARD, Engine};
use serde::Deserialize;
use std::path::PathBuf;
use std::os::windows::process::CommandExt;
use std::process::Command;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Settings {
    startup: bool,
    unlock: bool,
    #[serde(default = "default_true")]
    ikiryo_boot: bool,
    #[serde(default)]
    skip_brand: bool,
    rain_density: String,
    logo_size: u32,
    terminal_color: String,
    logo_data: Option<String>,
    wall_data: Option<String>,
}

fn default_true() -> bool { true }

/// The exe sits next to the core/ folder in the release. Accept that
/// layout, plus running it from inside core/ while developing.
fn anim_dir() -> Result<PathBuf, String> {
    let exe = std::env::current_exe().map_err(|e| e.to_string())?;
    let here = exe.parent().ok_or("no exe folder")?.to_path_buf();
    let mut candidates = vec![
        // IKIRYO-ASCII-STARTUP.exe at the top level, animation inside core/
        here.join("core").join("ascii-startup-wallpaper"),
        // exe left inside core/ while developping
        here.join("ascii-startup-wallpaper"),
        here.join("..").join("ascii-startup-wallpaper"),
    ];
    if let Ok(cwd) = std::env::current_dir() {
        candidates.push(cwd.join("ascii-startup-wallpaper"));
        candidates.push(cwd.join("..").join("ascii-startup-wallpaper"));
    }
    for c in candidates {
        if c.join("play.ps1").exists() {
            return Ok(c.canonicalize().unwrap_or(c));
        }
    }
    Err("ascii-startup-wallpaper folder not found next to the app".into())
}

fn powershell(script: &str) -> Result<String, String> {
    let out = Command::new("powershell.exe")
        .creation_flags(0x0800_0000) // CREATE_NO_WINDOW: no console flash
        .args(["-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", script])
        .output()
        .map_err(|e| e.to_string())?;
    let text = format!(
        "{}{}",
        String::from_utf8_lossy(&out.stdout),
        String::from_utf8_lossy(&out.stderr)
    );
    if out.status.success() {
        Ok(text.trim().to_string())
    } else {
        Err(text.trim().to_string())
    }
}

fn write_data_url(dir: &PathBuf, name: &str, data: &Option<String>) -> Result<(), String> {
    if let Some(d) = data {
        let b64 = d.split(',').nth(1).ok_or("bad image data")?;
        let bytes = STANDARD.decode(b64).map_err(|e| e.to_string())?;
        std::fs::write(dir.join(name), bytes).map_err(|e| e.to_string())?;
    }
    Ok(())
}

#[tauri::command]
fn apply(settings: Settings) -> Result<String, String> {
    let dir = anim_dir()?;
    let rain = match settings.rain_density.as_str() {
        "low" | "high" => settings.rain_density.as_str(),
        _ => "mid",
    };
    let size = settings.logo_size.clamp(40, 100);
    let term = if settings.terminal_color.len() == 7
        && settings.terminal_color.starts_with('#')
        && settings.terminal_color[1..].chars().all(|c| c.is_ascii_hexdigit())
    {
        settings.terminal_color.as_str()
    } else {
        "#ff2a9d"
    };
    std::fs::create_dir_all(dir.join("cache")).map_err(|e| e.to_string())?;
    std::fs::write(
        dir.join("cache").join("config.js"),
        format!(
            "window.ASCII_CONFIG={{\"rainDensity\":\"{}\",\"logoSize\":{},\"terminalColor\":\"{}\",\"ikiryoBoot\":{},\"startup\":{},\"home\":{},\"skipBrand\":{}}};\n",
            rain, size, term, settings.ikiryo_boot, settings.startup, settings.unlock, settings.skip_brand
        ),
    )
    .map_err(|e| e.to_string())?;
    // Custom images: used by the animation when fetch/detect fails.
    write_data_url(&dir.join("cache"), "custom-logo.png", &settings.logo_data)?;
    write_data_url(&dir.join("cache"), "custom-wallpaper.jpg", &settings.wall_data)?;
    let install = dir.join("install.ps1");
    let script = format!(
        "& '{}' -Startup:${} -Unlock:${}",
        install.display(),
        settings.startup,
        settings.unlock
    );
    let out = powershell(&script)?;
    Ok(format!(
        "[ OK ] Applied. BOOTUP={} UNLOCK={} IKIRYO={} SKIP BRAND={} rain={} size={}%{}",
        settings.startup,
        settings.unlock,
        settings.ikiryo_boot,
        settings.skip_brand,
        rain,
        size,
        if out.is_empty() {
            String::new()
        } else {
            format!("\n{}", out)
        }
    ))
}

#[tauri::command]
fn uninstall() -> Result<String, String> {
    powershell(
        "foreach($n in @('AsciiStartup','AsciiUnlock','AsciiBlackout','Cyberpunk-startup','Cyberpunk-unlock')){Unregister-ScheduledTask -TaskName $n -Confirm:$false -ErrorAction SilentlyContinue}; Remove-ItemProperty 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Serialize' -Name StartupDelayInMSec -ErrorAction SilentlyContinue; '[ OK ] Scheduled tasks removed. Files kept.'",
    )
}

#[tauri::command]
fn preview() -> Result<(), String> {
    // Run the same launcher as a real startup, not the default browser:
    // play.ps1 launches this exe with --play to show the animation.
    // Spawn detached so the ~23s sequence does not block the app window.
    let play = anim_dir()?.join("play.ps1");
    Command::new("powershell.exe")
        .creation_flags(0x0800_0000) // CREATE_NO_WINDOW
        .args([
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
        ])
        .arg(&play)
        .args(["-Mode", "startup", "-Preview"])
        .spawn()
        .map_err(|e| e.to_string())?;
    Ok(())
}

#[tauri::command]
fn open_url(url: String) -> Result<(), String> {
    if !url.starts_with("https://github.com/")
    {
        return Err("link not allowed".into());
    }
    powershell(&format!("Start-Process '{}'", url))?;
    Ok(())
}

fn main() {
    // --play startup|unlock [--preview]: the app itself plays the
    // animation fullscreen (WebView2), no Edge cold start at logon.
    let args: Vec<String> = std::env::args().collect();
    let play_mode = args.windows(2).find(|w| w[0] == "--play").map(|w| w[1].clone());
    let preview_flag = args.iter().any(|a| a == "--preview");
    tauri::Builder::default()
        .setup(move |app| {
            if let Some(mode) = &play_mode {
                use tauri::Manager;
                let dir = anim_dir()?;
                let path = dir.join("index.html");
                // canonicalize() gives a \\?\ prefix on Windows;
                // strip it or the file URL is invalid.
                let raw = path.to_string_lossy();
                let raw = raw.strip_prefix(r"\\?\").unwrap_or(&raw);
                let mut url = format!(
                    "file:///{}?mode={}",
                    raw.replace('\\', "/").replace(' ', "%20"),
                    mode
                );
                if preview_flag { url.push_str("&preview=1"); }
                tauri::WebviewWindowBuilder::new(
                    app,
                    "anim",
                    tauri::WebviewUrl::External(url.parse().map_err(|e| format!("{e}"))?),
                )
                .title("IKIRYO-ANIMATION")
                .fullscreen(true)
                .decorations(false)
                .always_on_top(true)
                .skip_taskbar(true)
                .background_color(tauri::window::Color(0, 0, 0, 255))
                .visible(true)
                .focused(true)
                .build()?;
                if let Some(main) = app.get_webview_window("main") {
                    let _ = main.hide();
                }
            }
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![apply, uninstall, preview, open_url])
        .run(tauri::generate_context!())
        .expect("error while running IKIRYO//ASCII-STARTUP");
}

//! macOS browser Native Messaging registration & extension folder management (no Tauri dependency).

use prism_core::manager::Core;
use prism_core::model::now_ms;
use prism_native_host::registration::{self, Browser, Locations, RegisterOptions};
use std::path::{Path, PathBuf};

pub const EXTENSION_STORE_URL: &str = "https://chromewebstore.google.com/detail/prism-download-manager/mmcdeiglkbfbicdjboocmhehodogilfl";
pub const FIREFOX_ADDON_URL: &str =
    "https://addons.mozilla.org/firefox/addon/prism-download-manager/";

/// Resolves `Contents/MacOS/prism-native-host` next to `Contents/MacOS/prism`.
pub fn bundled_host_path() -> PathBuf {
    let exe = std::env::current_exe().unwrap_or_default();
    exe.parent()
        .map(|d| d.join("prism-native-host"))
        .unwrap_or_else(|| PathBuf::from("prism-native-host"))
}

fn host_present(host: &Path) -> bool {
    host.exists() || std::fs::symlink_metadata(host).is_ok()
}

/// Registers `prism-native-host` for all supported macOS browsers (idempotent).
pub fn register() -> Result<serde_json::Value, String> {
    let host = bundled_host_path();
    if !host_present(&host) {
        return Err(format!("Native host not found at {}", host.display()));
    }
    let opts = RegisterOptions::new(&host);
    registration::register(&opts).map_err(|e| e.to_string())?;
    Ok(raw_status())
}

pub fn raw_status() -> serde_json::Value {
    let host = bundled_host_path();
    let browsers = registration::status(&Browser::ALL, &host, &Locations::default());
    serde_json::json!({
        "hostExists": host_present(&host),
        "hostPath": host,
        "browsers": browsers,
        "extensionId": prism_native_host::CHROME_EXTENSION_ID,
        "firefoxExtensionId": prism_native_host::FIREFOX_EXTENSION_ID,
    })
}

pub fn status_with_core(core: &Core) -> serde_json::Value {
    let mut status = raw_status();
    let seen = core.extension_last_seen();
    status["lastSeen"] = serde_json::json!(seen);
    status["extensionConnected"] =
        serde_json::json!(seen.is_some_and(|t| now_ms() - t < 10 * 60 * 1000));
    status["extensionVersion"] = serde_json::json!(core.extension_version());
    status["extensionInstallType"] = serde_json::json!(core.extension_install_type());
    status["extensionOutdated"] = serde_json::json!(core.extension_outdated());
    status["appVersion"] = serde_json::json!(prism_core::APP_VERSION);
    status
}

/// Locates bundled `Contents/Resources/extension` or workspace `extension/build`.
pub fn bundled_extension_dir() -> Option<PathBuf> {
    if let Ok(exe) = std::env::current_exe()
        && let Some(macos_dir) = exe.parent()
        && let Some(contents_dir) = macos_dir.parent()
    {
        let res = contents_dir.join("Resources").join("extension");
        if res.exists() {
            return Some(res);
        }
    }
    let dev = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../extension/build");
    dev.exists().then(|| dev.canonicalize().unwrap_or(dev))
}

/// Copies unpacked extension outside `Prism.app` into `~/Library/Application Support/Prism/extension/<sub/>`
/// so browser file pickers can select it directly.
pub fn extension_folder(firefox: bool) -> Option<PathBuf> {
    let sub = if firefox { "firefox" } else { "chromium" };
    let src = bundled_extension_dir()?.join(sub);
    if !src.exists() {
        return None;
    }
    let copy = prism_core::paths::data_dir().join("extension").join(sub);
    match sync_dir(&src, &copy) {
        Ok(()) => Some(copy),
        Err(e) => {
            tracing::warn!("could not copy extension to {}: {e}", copy.display());
            Some(src)
        }
    }
}

pub fn refresh_extension_copies() {
    let root = prism_core::paths::data_dir().join("extension");
    for firefox in [false, true] {
        let sub = if firefox { "firefox" } else { "chromium" };
        if root.join(sub).exists() {
            let _ = extension_folder(firefox);
        }
    }
}

pub fn store_url(browser: &str) -> &'static str {
    if matches!(browser, "firefox" | "zen" | "waterfox") {
        FIREFOX_ADDON_URL
    } else {
        EXTENSION_STORE_URL
    }
}

fn sync_dir(src: &Path, dst: &Path) -> std::io::Result<()> {
    static SYNC: std::sync::Mutex<()> = std::sync::Mutex::new(());
    let _guard = SYNC.lock().unwrap_or_else(|e| e.into_inner());
    let stamp = |d: &Path| {
        ["manifest.json", "background.js"].map(|f| std::fs::read(d.join(f)).ok())
    };
    let current = stamp(src);
    if current[0].is_some() && current == stamp(dst) {
        return Ok(());
    }
    let tmp = dst.with_extension("tmp");
    let _ = std::fs::remove_dir_all(&tmp);
    copy_dir(src, &tmp)?;
    let _ = std::fs::remove_dir_all(dst);
    std::fs::rename(&tmp, dst)
}

fn copy_dir(src: &Path, dst: &Path) -> std::io::Result<()> {
    std::fs::create_dir_all(dst)?;
    for entry in std::fs::read_dir(src)? {
        let entry = entry?;
        let to = dst.join(entry.file_name());
        if entry.file_type()?.is_dir() {
            copy_dir(&entry.path(), &to)?;
        } else {
            std::fs::copy(entry.path(), &to)?;
        }
    }
    Ok(())
}

//! Theme fetching (HTTPS only, 2 MB limit, up to 12 @imports depth 3), local
//! theme storage (path-traversal safe), and Vencord/BetterDiscord CSS translation.

use homp_plugins::theme::{self, Meta, Translation};
use homp_plugins::{HompPlugins, ThemeConfig};
use serde_json::{json, Value};
use std::collections::VecDeque;
use std::io::Read;
use std::path::{Path, PathBuf};

pub const THEME_MAX_BYTES: usize = 2 * 1024 * 1024;
const MAX_LOCAL_THEMES: usize = 200;
const HEADER_BYTES: u64 = 8192;

pub fn themes_dir(data_dir: &Path) -> PathBuf {
    data_dir.join("themes")
}

fn ensure_themes_dir(data_dir: &Path) -> Result<PathBuf, String> {
    let dir = themes_dir(data_dir);
    std::fs::create_dir_all(&dir).map_err(|e| format!("couldn't create themes dir: {e}"))?;
    Ok(dir)
}

fn is_valid_css_filename(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= 128
        && !name.contains('/')
        && !name.contains('\\')
        && !name.contains("..")
        && !name.contains('\0')
        && Path::new(name)
            .extension()
            .is_some_and(|e| e.eq_ignore_ascii_case("css"))
}

pub fn save_local(data_dir: &Path, filename: &str, css: &str) -> Result<Value, String> {
    let trimmed = filename.trim();
    if !is_valid_css_filename(trimmed) {
        return Err("Only simple .css filenames are allowed.".into());
    }
    if css.len() > THEME_MAX_BYTES {
        return Err(format!(
            "Theme file is over {} MB.",
            THEME_MAX_BYTES / (1024 * 1024)
        ));
    }
    let dir = ensure_themes_dir(data_dir)?;
    let path = dir.join(trimmed);
    std::fs::write(&path, css).map_err(|e| format!("couldn't save theme: {e}"))?;
    Ok(json!({
        "ok": true,
        "filename": trimmed,
        "path": path.to_string_lossy(),
        "meta": meta_json(&theme::meta(css)),
    }))
}

pub fn delete_local(data_dir: &Path, filename: &str) -> Result<Value, String> {
    let trimmed = filename.trim();
    if !is_valid_css_filename(trimmed) {
        return Err("Invalid theme filename.".into());
    }
    let path = themes_dir(data_dir).join(trimmed);
    if path.exists() {
        std::fs::remove_file(&path).map_err(|e| format!("couldn't delete theme: {e}"))?;
    }
    Ok(json!({ "ok": true }))
}

pub fn list_local(data_dir: &Path) -> Value {
    let dir = themes_dir(data_dir);
    let mut items: Vec<Value> = std::fs::read_dir(&dir)
        .ok()
        .into_iter()
        .flatten()
        .flatten()
        .filter(|e| {
            e.file_type().is_ok_and(|t| t.is_file())
                && e.file_name()
                    .to_str()
                    .is_some_and(is_valid_css_filename)
        })
        .take(MAX_LOCAL_THEMES)
        .map(|e| {
            let path = e.path();
            let file = e.file_name().to_string_lossy().into_owned();
            let mut buf = Vec::new();
            let _ = std::fs::File::open(&path)
                .and_then(|f| f.take(HEADER_BYTES).read_to_end(&mut buf));
            let m = theme::meta(&String::from_utf8_lossy(&buf));
            let fallback_name = file
                .strip_suffix(".css")
                .or_else(|| file.strip_suffix(".CSS"))
                .map(|f| f.strip_suffix(".theme").unwrap_or(f))
                .unwrap_or(&file)
                .to_string();
            json!({
                "filename": file,
                "name": m.name.clone().unwrap_or(fallback_name),
                "meta": meta_json(&m),
            })
        })
        .collect();
    items.sort_by_key(|v| v["name"].as_str().unwrap_or_default().to_lowercase());
    json!({ "ok": true, "themes": items })
}

fn normalize_base(base: &str) -> String {
    match base.trim().to_ascii_lowercase().as_str() {
        "ash" => "ash".into(),
        "onyx" => "onyx".into(),
        _ => "dark".into(),
    }
}

fn normalize_theme_url(url: &str) -> String {
    let url = url.trim();
    if let Some(rest) = url.strip_prefix("https://github.com/") {
        let parts: Vec<&str> = rest.splitn(4, '/').collect();
        if parts.len() == 4 && parts[2] == "blob" {
            return format!(
                "https://raw.githubusercontent.com/{}/{}/{}",
                parts[0], parts[1], parts[3]
            );
        }
    }
    url.to_string()
}

async fn fetch_text(client: &reqwest::Client, url: &str) -> Result<String, String> {
    if !url.starts_with("https://") {
        return Err("Only https:// theme links are allowed.".into());
    }
    let mut resp = client
        .get(url)
        .send()
        .await
        .map_err(|e| e.without_url().to_string())?;
    let status = resp.status();
    if !status.is_success() {
        return Err(format!("The theme link returned HTTP {status}."));
    }
    let mut body = Vec::new();
    while let Some(chunk) = resp.chunk().await.map_err(|e| e.without_url().to_string())? {
        body.extend_from_slice(&chunk);
        if body.len() > THEME_MAX_BYTES {
            return Err(format!(
                "Theme file is over {} MB.",
                THEME_MAX_BYTES / (1024 * 1024)
            ));
        }
    }
    let text = body
        .strip_prefix(b"\xEF\xBB\xBF".as_slice())
        .unwrap_or(&body)
        .trim_ascii_start();
    if text.starts_with(b"<") && !text.starts_with(b"<!--") {
        return Err("That link returned an HTML page instead of a .css file.".into());
    }
    Ok(String::from_utf8_lossy(&body).into_owned())
}

async fn fetch_imports(client: &reqwest::Client, css: &str) -> (String, Option<(String, String)>) {
    let mut queue: VecDeque<(String, u8)> = theme::extract_imports(css)
        .into_iter()
        .map(|u| (u, 1))
        .collect();
    let mut imported = Vec::new();
    let mut failed = None;
    while let Some((u, depth)) = queue.pop_front() {
        if imported.len() >= 12 || u.contains("fonts.googleapis.com") {
            continue;
        }
        match fetch_text(client, &normalize_theme_url(&u)).await {
            Ok(sub) => {
                if depth < 3 {
                    queue.extend(
                        theme::extract_imports(&sub)
                            .into_iter()
                            .map(|x| (x, depth + 1)),
                    );
                }
                imported.push(sub);
            }
            Err(e) => {
                if failed.is_none() {
                    failed = Some((u, e));
                }
            }
        }
    }
    imported.reverse();
    (imported.join("\n"), failed)
}

pub async fn fetch_theme_css(client: &reqwest::Client, url: &str) -> Result<(String, Option<(String, String)>), String> {
    let root = fetch_text(client, &normalize_theme_url(url)).await?;
    let (imported, failed) = fetch_imports(client, &root).await;
    Ok((
        if imported.is_empty() {
            root
        } else {
            format!("{imported}\n{root}")
        },
        failed,
    ))
}

pub async fn load_source_css(
    client: &reqwest::Client,
    data_dir: &Path,
    source: Option<&str>,
) -> Result<(String, Option<(String, String)>, Option<String>), String> {
    let trimmed = source.map(str::trim).filter(|s| !s.is_empty());

    match trimmed {
        None => Ok((String::new(), None, None)),
        Some(src) if src.starts_with("https://") => {
            let (fetched, failed) = fetch_theme_css(client, src).await?;
            Ok((fetched, failed, Some(src.to_string())))
        }
        Some(src) if src.starts_with("http://") => {
            Err("Only https:// theme links are allowed.".into())
        }
        Some(src) => {
            let filename = src.strip_prefix("local:").unwrap_or(src);
            if !is_valid_css_filename(filename) {
                return Err("Theme source must be an https:// URL or a saved .css filename.".into());
            }
            let path = themes_dir(data_dir).join(filename);
            let meta = std::fs::metadata(&path).map_err(|_| format!("Local theme '{filename}' not found."))?;
            if meta.len() > THEME_MAX_BYTES as u64 {
                return Err("Theme file exceeds 2 MB limit.".into());
            }
            let content = std::fs::read_to_string(&path).map_err(|e| format!("couldn't read theme: {e}"))?;
            Ok((content, None, Some(format!("local:{filename}"))))
        }
    }
}

pub fn apply_loaded_source(
    plugins: &mut HompPlugins,
    css: &str,
    failed_import: Option<(String, String)>,
    persisted_source: Option<String>,
    base: &str,
) -> Value {
    let clean_base = normalize_base(base);
    let combined = if plugins.theme.quick_css.trim().is_empty() {
        css.to_string()
    } else {
        format!("{css}\n{}", plugins.theme.quick_css)
    };
    let tr = theme::translate_for(&combined, &clean_base);
    let meta = theme::meta(css);

    plugins.theme.source = persisted_source;
    plugins.theme.base = clean_base;
    plugins.save();

    translation_json(&tr, &meta, &plugins.theme, failed_import)
}

pub fn apply_css(
    plugins: &mut HompPlugins,
    css: &str,
    base: &str,
    quick_css: Option<&str>,
    source: Option<&str>,
) -> Result<Value, String> {
    if css.len() > THEME_MAX_BYTES {
        return Err("CSS exceeds 2 MB limit.".into());
    }
    let clean_base = normalize_base(base);
    if let Some(q) = quick_css {
        if q.len() > THEME_MAX_BYTES {
            return Err("QuickCSS exceeds 2 MB limit.".into());
        }
        plugins.theme.quick_css = q.to_string();
    }
    if let Some(src) = source {
        plugins.theme.source = if src.trim().is_empty() {
            None
        } else {
            Some(src.trim().to_string())
        };
    }
    plugins.theme.base = clean_base.clone();
    plugins.save();

    let combined = if plugins.theme.quick_css.trim().is_empty() {
        css.to_string()
    } else {
        format!("{css}\n{}", plugins.theme.quick_css)
    };
    let tr = theme::translate_for(&combined, &clean_base);
    let meta = theme::meta(css);
    Ok(translation_json(&tr, &meta, &plugins.theme, None))
}

pub fn config_json(cfg: &ThemeConfig) -> Value {
    json!({
        "ok": true,
        "config": {
            "source": cfg.source,
            "quick_css": cfg.quick_css,
            "base": if cfg.base.is_empty() { "dark" } else { cfg.base.as_str() },
        }
    })
}

fn meta_json(m: &Meta) -> Value {
    json!({
        "name": m.name,
        "author": m.author,
        "description": m.description,
        "version": m.version,
    })
}

fn translation_json(
    tr: &Translation,
    meta: &Meta,
    cfg: &ThemeConfig,
    failed_import: Option<(String, String)>,
) -> Value {
    let mut palette = serde_json::Map::new();
    for (slot, rgba) in &tr.palette.0 {
        palette.insert(
            (*slot).to_string(),
            json!([rgba[0], rgba[1], rgba[2], rgba[3]]),
        );
    }
    let mapped: Vec<Value> = tr
        .mapped
        .iter()
        .map(|m| {
            json!({
                "slot": m.slot,
                "label": m.label,
                "variable": m.variable,
                "color": [m.color[0], m.color[1], m.color[2], m.color[3]],
            })
        })
        .collect();
    json!({
        "ok": true,
        "palette": Value::Object(palette),
        "mapped": mapped,
        "variables_found": tr.variables_found,
        "warnings": tr.warnings,
        "wallpaper": tr.wallpaper,
        "see_through": tr.see_through,
        "backdrop": {
            "blur": tr.backdrop.blur,
            "saturate": tr.backdrop.saturate,
            "brightness": tr.backdrop.brightness,
        },
        "meta": meta_json(meta),
        "failed_import": failed_import.map(|(url, reason)| json!({ "url": url, "reason": reason })),
        "config": {
            "source": cfg.source,
            "quick_css": cfg.quick_css,
            "base": if cfg.base.is_empty() { "dark" } else { cfg.base.as_str() },
        },
    })
}

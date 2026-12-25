//! Asynchronous JSON-RPC dispatcher over `prism_core::manager::Core`.
//! Intentionally excludes `prism-send` per the macOS lightweight shell specification.

use crate::integration;
use prism_core::events::{BatchEntry, CaptureSource, SniffedStream};
use prism_core::grabber::GrabberConfig;
use prism_core::manager::{
    BatchDecision, CaptureDecision, Core, ItemPatch, NewItem, StartMode, VideoDecision,
};
use prism_core::model::{Category, ItemKind, PostAction, Queue};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::path::PathBuf;

fn err(e: impl std::fmt::Display) -> String {
    e.to_string()
}

fn parse_params<T: for<'de> Deserialize<'de>>(params: Value) -> Result<T, String> {
    serde_json::from_value(params).map_err(|e| format!("invalid params: {e}"))
}

fn to_json<T: Serialize>(val: T) -> Result<Value, String> {
    serde_json::to_value(val).map_err(|e| format!("serialize error: {e}"))
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct IdParam {
    id: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct IdsParam {
    ids: Vec<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct AddUrlParams {
    url: String,
    referer: Option<String>,
    username: Option<String>,
    password: Option<String>,
    file_name: Option<String>,
    source: Option<CaptureSource>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct ReprobeParams {
    id: String,
    username: Option<String>,
    password: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct PatternParams {
    pattern: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct TextParams {
    text: String,
    title: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct BatchLinkSizeParams {
    id: String,
    url: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct UrlParams {
    url: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct SubtitleParams {
    url: String,
    file_name: String,
    referer: Option<String>,
    save_dir: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct PinnedParams {
    ids: Vec<String>,
    pinned: bool,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct VideoExistsParams {
    save_dir: Option<PathBuf>,
    file_name: String,
    audio: bool,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct AddStreamParams {
    stream: SniffedStream,
    page_url: Option<String>,
    title: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct TorrentSourceParams {
    source: prism_torrent::TorrentSource,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct TorrentFilesOut {
    meta: prism_torrent::TorrentMeta,
    selected: Vec<usize>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct SetTorrentFilesParams {
    id: String,
    files: Vec<usize>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct PathParams {
    path: PathBuf,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct AddTorrentParams {
    source: prism_torrent::TorrentSource,
    name: String,
    size: Option<u64>,
    only_files: Option<Vec<usize>>,
    save_dir: Option<PathBuf>,
    category: Option<String>,
    mode: Option<StartMode>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct ExtractZipParams {
    id: String,
    index: u32,
    dir: PathBuf,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct CancelZipParams {
    id: String,
    index: u32,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct InputParams {
    input: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct QueryParams {
    query: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct HfPresentParams {
    kind: prism_core::huggingface::RepoKind,
    id: String,
    sha: String,
    folder: PathBuf,
    files: Vec<prism_core::huggingface::RepoFile>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct PathsParams {
    paths: Vec<PathBuf>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct MediaPlanParams {
    files: Vec<prism_core::media::MediaInfo>,
    target_bytes: u64,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct DeleteItemsParams {
    ids: Vec<String>,
    delete_files: bool,
    permanent: bool,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct UpdateItemParams {
    id: String,
    patch: ItemPatch,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct ExtractItemParams {
    id: String,
    password: Option<String>,
    remember: Option<bool>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct AssignQueueParams {
    ids: Vec<String>,
    queue_id: Option<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct MoveFolderParams {
    ids: Vec<String>,
    dir: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct MoveInQueueParams {
    ids: Vec<String>,
    delta: i64,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct StartGrabberParams {
    project_id: Option<String>,
    name: String,
    config: GrabberConfig,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct ProjectIdParams {
    project_id: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct DownloadGrabbedParams {
    project_id: String,
    urls: Vec<String>,
    save_dir: Option<PathBuf>,
    keep_structure: bool,
    mode: Option<StartMode>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct ExtensionFolderParams {
    firefox: bool,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct BrowserParams {
    browser: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct UrlsParams {
    urls: Vec<String>,
}

pub async fn dispatch(core: Core, method: &str, params: Value) -> Result<Value, String> {
    match method {
        // --- Core bootstrap & settings ---
        "bootstrap" => to_json(core.bootstrap()),
        "update_settings" => {
            let patch = params.get("patch").cloned().unwrap_or(params);
            let settings = core.update_settings(&patch).map_err(err)?;
            to_json(settings)
        }
        "toggle_speed_limiter" => {
            let on = core.toggle_speed_limiter().map_err(err)?;
            to_json(on)
        }
        "statistics" => to_json(core.statistics().map_err(err)?),
        "clear_statistics" => {
            core.clear_statistics().map_err(err)?;
            Ok(Value::Null)
        }
        "free_space" => {
            let p: PathParams = parse_params(params)?;
            to_json(prism_core::platform::available_space(&p.path))
        }
        "data_dir" => to_json(core.data_dir()),
        "active_count" => to_json(core.active_count()),

        // --- Adding downloads & captures ---
        "add_url" => {
            let args: AddUrlParams = parse_params(params)?;
            let url = args.url.trim().to_string();
            if url.is_empty() {
                return Err("Enter an address".into());
            }
            if !(url.contains("://") || url.starts_with("magnet:")) {
                return Err("The address must start with http://, https://, ftp:// or magnet:".into());
            }
            let item = NewItem {
                url,
                referer: args.referer,
                username: args.username.filter(|u| !u.is_empty()),
                password: args.password,
                file_name: args.file_name.filter(|f| !f.is_empty()),
                ..Default::default()
            };
            to_json(core.capture(item, args.source.unwrap_or(CaptureSource::Manual)))
        }
        "add_copied_links" => {
            let p: UrlsParams = parse_params(params)?;
            let items = core.add_copied_links(&p.urls).map_err(err)?;
            to_json(items)
        }
        "get_capture" => {
            let p: IdParam = parse_params(params)?;
            to_json(core.pending_capture(&p.id))
        }
        "confirm_capture" => {
            let decision: CaptureDecision =
                parse_params(params.get("decision").cloned().unwrap_or(params))?;
            to_json(core.confirm_capture(decision).map_err(err)?)
        }
        "confirm_capture_default" => {
            let p: IdParam = parse_params(params)?;
            to_json(core.confirm_capture_default(&p.id).map_err(err)?)
        }
        "cancel_capture" => {
            let p: IdParam = parse_params(params)?;
            core.cancel_capture(&p.id);
            Ok(Value::Null)
        }
        "reprobe_capture" => {
            let p: ReprobeParams = parse_params(params)?;
            core.reprobe_capture(&p.id, p.username, p.password);
            Ok(Value::Null)
        }
        "zip_contents" => {
            let p: IdParam = parse_params(params)?;
            to_json(core.zip_contents(&p.id).await.map_err(err)?)
        }
        "extract_zip_file" => {
            let p: ExtractZipParams = parse_params(params)?;
            to_json(core.extract_zip_file(&p.id, p.index, &p.dir).await.map_err(err)?)
        }
        "cancel_zip_file" => {
            let p: CancelZipParams = parse_params(params)?;
            core.cancel_zip_file(&p.id, p.index);
            Ok(Value::Null)
        }

        // --- Batch downloads ---
        "batch_from_pattern" => {
            let p: PatternParams = parse_params(params)?;
            to_json(core.batch_from_pattern(&p.pattern).map_err(err)?)
        }
        "batch_from_text" => {
            let p: TextParams = parse_params(params)?;
            let entries: Vec<BatchEntry> = p
                .text
                .split_whitespace()
                .filter(|t| t.contains("://") || t.starts_with("magnet:"))
                .map(|u| BatchEntry {
                    url: u.to_string(),
                    ..Default::default()
                })
                .collect();
            if entries.is_empty() {
                return Err("No addresses found".into());
            }
            let title = p.title.unwrap_or_else(|| "Links from text".into());
            to_json(core.open_batch(title, None, entries))
        }
        "get_batch" => {
            let p: IdParam = parse_params(params)?;
            to_json(core.pending_batch(&p.id))
        }
        "batch_link_size" => {
            let p: BatchLinkSizeParams = parse_params(params)?;
            to_json(core.batch_link_size(&p.id, &p.url).await)
        }
        "confirm_batch" => {
            let decision: BatchDecision =
                parse_params(params.get("decision").cloned().unwrap_or(params))?;
            let count = core.confirm_batch(decision).map(|v| v.len()).map_err(err)?;
            to_json(count)
        }
        "cancel_batch" => {
            let p: IdParam = parse_params(params)?;
            core.cancel_batch(&p.id);
            Ok(Value::Null)
        }

        // --- Video & streams (yt-dlp + ffmpeg) ---
        "get_video" => {
            let p: IdParam = parse_params(params)?;
            to_json(core.pending_video(&p.id))
        }
        "open_video_url" => {
            let p: UrlParams = parse_params(params)?;
            to_json(core.open_video(p.url, None, Vec::new(), None))
        }
        "probe_video" => {
            let p: UrlParams = parse_params(params)?;
            core.probe_video_for_window(&p.url)
                .await
                .map_err(|e| format!("{e:#}"))
        }
        "confirm_video" => {
            let decision: VideoDecision =
                parse_params(params.get("decision").cloned().unwrap_or(params))?;
            let count = core.confirm_video(decision).map(|v| v.len()).map_err(err)?;
            to_json(count)
        }
        "cancel_video" => {
            let p: IdParam = parse_params(params)?;
            core.cancel_video(&p.id);
            Ok(Value::Null)
        }
        "add_subtitles" => {
            let args: SubtitleParams = parse_params(params)?;
            if !(args.url.starts_with("https://") || args.url.starts_with("http://")) {
                return Err("The address must start with http:// or https://".into());
            }
            let n = NewItem {
                url: args.url,
                kind: Some(ItemKind::Http),
                file_name: Some(args.file_name),
                save_dir: args
                    .save_dir
                    .filter(|d| !d.trim().is_empty())
                    .map(PathBuf::from),
                category: Some("video".into()),
                referer: args.referer,
                ..Default::default()
            };
            let count = core.add_items(vec![n], StartMode::Now).map(|v| v.len()).map_err(err)?;
            to_json(count)
        }
        "video_file_exists" => {
            let p: VideoExistsParams = parse_params(params)?;
            to_json(core.video_file_exists(p.save_dir, &p.file_name, p.audio))
        }
        "add_stream" => {
            let p: AddStreamParams = parse_params(params)?;
            to_json(
                core.add_stream(p.stream, p.page_url, p.title, StartMode::Now)
                    .map_err(err)?,
            )
        }

        // --- BitTorrent & magnet ---
        "inspect_torrent" => {
            let p: TorrentSourceParams = parse_params(params)?;
            let meta = core
                .inspect_torrent(p.source)
                .await
                .map_err(|e| format!("{e:#}"))?;
            to_json(meta)
        }
        "read_torrent_file" => {
            let p: PathParams = parse_params(params)?;
            let bytes = tokio::fs::read(&p.path).await.map_err(err)?;
            to_json(prism_torrent::TorrentSource::File(bytes))
        }
        "torrent_files" => {
            let p: IdParam = parse_params(params)?;
            let (meta, selected) = core
                .torrent_files(&p.id)
                .await
                .map_err(|e| format!("{e:#}"))?;
            to_json(TorrentFilesOut { meta, selected })
        }
        "set_torrent_files" => {
            let p: SetTorrentFilesParams = parse_params(params)?;
            core.set_torrent_files(&p.id, p.files)
                .await
                .map_err(|e| format!("{e:#}"))?;
            Ok(Value::Null)
        }
        "add_torrent" => {
            let args: AddTorrentParams =
                parse_params(params.get("args").cloned().unwrap_or(params))?;
            let item = core
                .add_torrent(
                    args.source,
                    args.name,
                    args.size,
                    args.only_files,
                    args.save_dir,
                    args.category,
                    args.mode.unwrap_or_default(),
                )
                .map_err(err)?;
            to_json(item)
        }

        // --- Item control ---
        "start_items" => {
            let p: IdsParam = parse_params(params)?;
            core.start_items(&p.ids);
            Ok(Value::Null)
        }
        "pause_items" => {
            let p: IdsParam = parse_params(params)?;
            core.pause_items(&p.ids);
            Ok(Value::Null)
        }
        "pause_all" => {
            core.pause_all();
            Ok(Value::Null)
        }
        "resume_all" => {
            core.resume_all();
            Ok(Value::Null)
        }
        "delete_items" => {
            let p: DeleteItemsParams = parse_params(params)?;
            core.delete_items(&p.ids, p.delete_files, p.permanent)
                .await
                .map_err(err)?;
            Ok(Value::Null)
        }
        "restore_items" => {
            let p: IdsParam = parse_params(params)?;
            core.restore_items(&p.ids);
            Ok(Value::Null)
        }
        "empty_trash" => {
            core.empty_trash().await.map_err(err)?;
            Ok(Value::Null)
        }
        "remove_completed" => {
            core.remove_completed().await.map_err(err)?;
            Ok(Value::Null)
        }
        "remove_deleted_files" => to_json(core.remove_deleted_files().await),
        "remove_old_finished" => to_json(core.remove_old_finished().await),
        "missing_files" => {
            let list = tokio::task::spawn_blocking(move || core.missing_files())
                .await
                .map_err(err)?;
            to_json(list)
        }
        "set_pinned" => {
            let p: PinnedParams = parse_params(params)?;
            core.set_pinned(&p.ids, p.pinned);
            Ok(Value::Null)
        }
        "redownload" => {
            let p: IdParam = parse_params(params)?;
            core.redownload(&p.id).map_err(err)?;
            Ok(Value::Null)
        }
        "update_item" => {
            let p: UpdateItemParams = parse_params(params)?;
            to_json(core.update_item(&p.id, p.patch).map_err(err)?)
        }
        "item_details" => {
            let p: IdParam = parse_params(params)?;
            to_json(core.item_details(&p.id))
        }
        "extract_item" => {
            let p: ExtractItemParams = parse_params(params)?;
            let out = core
                .extract_item(&p.id, p.password, p.remember.unwrap_or(false))
                .await
                .map_err(|e| format!("{e:#}"))?;
            to_json(out)
        }

        // --- Queues, categories & schedules ---
        "assign_to_queue" => {
            let p: AssignQueueParams = parse_params(params)?;
            core.assign_to_queue(&p.ids, p.queue_id);
            Ok(Value::Null)
        }
        "move_to_folder" => {
            let p: MoveFolderParams = parse_params(params)?;
            let res = tokio::task::spawn_blocking(move || {
                core.move_to_folder(&p.ids, std::path::Path::new(&p.dir))
            })
            .await
            .map_err(err)?;
            to_json(res)
        }
        "move_in_queue" => {
            let p: MoveInQueueParams = parse_params(params)?;
            core.move_in_queue(&p.ids, p.delta);
            Ok(Value::Null)
        }
        "upsert_queue" => {
            let queue: Queue = parse_params(params.get("queue").cloned().unwrap_or(params))?;
            let list = core.upsert_queue(queue).map_err(err)?;
            core.arm_wake_timers();
            to_json(list)
        }
        "delete_queue" => {
            let p: IdParam = parse_params(params)?;
            to_json(core.delete_queue(&p.id).map_err(err)?)
        }
        "start_queue" => {
            let p: IdParam = parse_params(params)?;
            core.start_queue(&p.id);
            Ok(Value::Null)
        }
        "stop_queue" => {
            let p: IdParam = parse_params(params)?;
            core.stop_queue(&p.id);
            Ok(Value::Null)
        }
        "next_schedule_runs" => to_json(core.next_schedule_runs()),
        "when_done" => to_json(core.when_done()),
        "set_when_done" => {
            let action: PostAction =
                parse_params(params.get("action").cloned().unwrap_or(params))?;
            core.set_when_done(action);
            Ok(Value::Null)
        }
        "cancel_post_action" => {
            core.cancel_post_action();
            Ok(Value::Null)
        }
        "upsert_category" => {
            let cat: Category =
                parse_params(params.get("category").cloned().unwrap_or(params))?;
            to_json(core.upsert_category(cat).map_err(err)?)
        }
        "delete_category" => {
            let p: IdParam = parse_params(params)?;
            to_json(core.delete_category(&p.id).map_err(err)?)
        }

        // --- Site Grabber ---
        "grabber_projects" => to_json(core.grabber_projects()),
        "start_grabber" => {
            let p: StartGrabberParams = parse_params(params)?;
            to_json(core.start_grabber(p.project_id, p.name, p.config).map_err(err)?)
        }
        "stop_grabber" => {
            let p: ProjectIdParams = parse_params(params)?;
            core.stop_grabber(&p.project_id);
            Ok(Value::Null)
        }
        "delete_grabber_project" => {
            let p: ProjectIdParams = parse_params(params)?;
            core.delete_grabber_project(&p.project_id).map_err(err)?;
            Ok(Value::Null)
        }
        "download_grabbed" => {
            let p: DownloadGrabbedParams = parse_params(params)?;
            let count = core
                .download_grabbed(
                    &p.project_id,
                    &p.urls,
                    p.save_dir,
                    p.keep_structure,
                    p.mode.unwrap_or(StartMode::Now),
                )
                .map(|v| v.len())
                .map_err(err)?;
            to_json(count)
        }

        // --- Media Tools (ffmpeg convert / shrink / ZIP) ---
        "media_inspect" => {
            let p: PathsParams = parse_params(params)?;
            to_json(core.media_inspect(p.paths).await)
        }
        "media_plan" => {
            let p: MediaPlanParams = parse_params(params)?;
            to_json(core.media_plan(&p.files, p.target_bytes))
        }
        "media_start" => {
            let req: prism_core::media::MediaRequest =
                parse_params(params.get("request").cloned().unwrap_or(params))?;
            to_json(core.media_start(req).map_err(err)?)
        }
        "media_cancel" => {
            let p: IdParam = parse_params(params)?;
            core.media_cancel(&p.id);
            Ok(Value::Null)
        }
        "media_jobs" => to_json(core.media_jobs()),
        "media_clear" => to_json(core.media_clear()),

        // --- Hugging Face ---
        "hf_context" => to_json(core.hf_context()),
        "hf_repo" => {
            let p: InputParams = parse_params(params)?;
            to_json(core.hf_repo(&p.input).await.map_err(err)?)
        }
        "hf_search" => {
            let p: QueryParams = parse_params(params)?;
            to_json(core.hf_search(&p.query).await.map_err(err)?)
        }
        "hf_present" => {
            let args: HfPresentParams =
                parse_params(params.get("args").cloned().unwrap_or(params))?;
            let present = tokio::task::spawn_blocking(move || {
                core.hf_present(args.kind, &args.id, &args.sha, &args.folder, &args.files)
            })
            .await
            .map_err(err)?;
            to_json(present)
        }
        "hf_add" => {
            let args: prism_core::huggingface::AddModel =
                parse_params(params.get("args").cloned().unwrap_or(params))?;
            to_json(core.hf_add(args).map_err(err)?)
        }

        // --- Import / Export / Diagnostics ---
        "export_list" => {
            let p: PathParams = parse_params(params)?;
            std::fs::write(p.path, core.export_list().map_err(err)?).map_err(err)?;
            Ok(Value::Null)
        }
        "import_list" => {
            let p: PathParams = parse_params(params)?;
            let text = std::fs::read_to_string(p.path).map_err(err)?;
            to_json(core.import_list(&text).map_err(err)?)
        }
        "export_settings" => {
            let p: PathParams = parse_params(params)?;
            std::fs::write(p.path, core.export_settings().map_err(err)?).map_err(err)?;
            Ok(Value::Null)
        }
        "import_settings" => {
            let p: PathParams = parse_params(params)?;
            let text = std::fs::read_to_string(p.path).map_err(err)?;
            to_json(core.import_settings(&text).map_err(err)?)
        }
        "export_diagnostics" => {
            let p: PathParams = parse_params(params)?;
            core.export_diagnostics(&p.path).map_err(err)?;
            Ok(Value::Null)
        }

        // --- Video external tools & Browser Integration ---
        "tool_status" => Ok(core.tool_status().await),
        "ensure_tools" => core.ensure_tools().await.map_err(|e| format!("{e:#}")),
        "update_ytdlp" => core.update_ytdlp().await.map_err(|e| format!("{e:#}")),
        "integration_status" => Ok(integration::status_with_core(&core)),
        "repair_integration" => integration::register().map(|_| integration::status_with_core(&core)),
        "extension_folder" => {
            let p: ExtensionFolderParams = parse_params(params)?;
            to_json(integration::extension_folder(p.firefox))
        }
        "extension_store_url" => {
            let p: BrowserParams = parse_params(params)?;
            to_json(integration::store_url(&p.browser))
        }

        other => Err(format!("unknown RPC method: {other}")),
    }
}

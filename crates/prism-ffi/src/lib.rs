//! C-ABI static library bridge for the native macOS 26+ SwiftUI Prism shell.

pub mod integration;
pub mod rpc;

use prism_core::events::CoreEvent;
use prism_core::manager::{Core, CoreOptions};
use serde::Deserialize;
use std::ffi::{CStr, CString, c_char, c_void};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::{Arc, OnceLock};
use std::time::{Duration, Instant};

pub type PrismEventCallback = Option<unsafe extern "C" fn(ctx: *mut c_void, event_json: *const c_char)>;
pub type PrismRpcCallback = Option<
    unsafe extern "C" fn(ctx: *mut c_void, request_id: u64, ok: bool, payload_json: *const c_char),
>;

#[derive(Clone, Copy)]
struct SendPtr(usize);

impl SendPtr {
    fn new(ptr: *mut c_void) -> Self {
        Self(ptr as usize)
    }
    fn as_ptr(self) -> *mut c_void {
        self.0 as *mut c_void
    }
}

#[derive(Deserialize, Default)]
#[serde(default, rename_all = "camelCase")]
struct StartOptions {
    data_dir: Option<PathBuf>,
    ipc: Option<bool>,
    clipboard: Option<bool>,
    register_integration: Option<bool>,
}

/// Synchronization gate ensuring no Rust worker thread can ever invoke a Swift callback
/// after `prism_runtime_shutdown` has begun tearing down and drained in-flight callbacks.
struct CallbackGate {
    shutting_down: AtomicBool,
    in_flight: AtomicUsize,
}

impl CallbackGate {
    fn new() -> Arc<Self> {
        Arc::new(Self {
            shutting_down: AtomicBool::new(false),
            in_flight: AtomicUsize::new(0),
        })
    }

    #[inline]
    fn is_shutting_down(&self) -> bool {
        self.shutting_down.load(Ordering::SeqCst)
    }

    fn begin_shutdown(&self) {
        self.shutting_down.store(true, Ordering::SeqCst);
    }

    fn wait_drained(&self, max_wait: Duration) {
        let deadline = Instant::now() + max_wait;
        while self.in_flight.load(Ordering::SeqCst) > 0 && Instant::now() < deadline {
            std::thread::sleep(Duration::from_millis(2));
        }
    }

    /// Executes `f` only when shutdown has not started, tracking active callback count via RAII.
    #[inline]
    fn run_guarded(&self, f: impl FnOnce()) {
        self.in_flight.fetch_add(1, Ordering::SeqCst);
        struct InFlightGuard<'a>(&'a AtomicUsize);
        impl Drop for InFlightGuard<'_> {
            fn drop(&mut self) {
                self.0.fetch_sub(1, Ordering::SeqCst);
            }
        }
        let _guard = InFlightGuard(&self.in_flight);
        if self.shutting_down.load(Ordering::SeqCst) {
            return;
        }
        f();
    }
}

pub struct PrismRuntime {
    rt: tokio::runtime::Runtime,
    core: Core,
    gate: Arc<CallbackGate>,
    _log_guard: Option<tracing_appender::non_blocking::WorkerGuard>,
}

static LOG_INIT: OnceLock<()> = OnceLock::new();

fn init_logging(data_dir: & std::path::Path) -> Option<tracing_appender::non_blocking::WorkerGuard> {
    let mut out_guard = None;
    LOG_INIT.get_or_init(|| {
        use tracing_subscriber::{EnvFilter, fmt, prelude::*};
        let dir = data_dir.join("logs");
        if std::fs::create_dir_all(&dir).is_err() {
            return;
        }
        let Ok(appender) = tracing_appender::rolling::Builder::new()
            .rotation(tracing_appender::rolling::Rotation::DAILY)
            .filename_prefix("prism")
            .filename_suffix("log")
            .max_log_files(7)
            .build(&dir)
        else {
            return;
        };
        let (writer, guard) = tracing_appender::non_blocking::NonBlockingBuilder::default()
            .buffered_lines_limit(1024)
            .lossy(true)
            .finish(appender);
        let filter = EnvFilter::try_from_env("PRISM_LOG").unwrap_or_else(|_| {
            EnvFilter::new(
                "info,prism_core=info,prism_engine=info,hyper=warn,reqwest=warn,librqbit=warn,\
                 librqbit_tracker_comms::tracker_comms_udp=error",
            )
        });
        let _ = tracing_subscriber::registry()
            .with(filter)
            .with(fmt::layer().with_writer(writer).with_ansi(false))
            .try_init();
        out_guard = Some(guard);
    });
    out_guard
}

#[cfg(unix)]
fn raise_open_file_limit() {
    const WANTED: libc::rlim_t = 10_240;
    let mut limit = libc::rlimit {
        rlim_cur: 0,
        rlim_max: 0,
    };
    unsafe {
        if libc::getrlimit(libc::RLIMIT_NOFILE, &mut limit) != 0 {
            return;
        }
        let wanted = WANTED.min(limit.rlim_max);
        if limit.rlim_cur < wanted {
            limit.rlim_cur = wanted;
            let _ = libc::setrlimit(libc::RLIMIT_NOFILE, &limit);
        }
    }
}

/// macOS GUI `.app` bundles launched from Finder/Dock/Spotlight inherit a minimal `PATH`
/// (`/usr/bin:/bin:/usr/sbin:/sbin`) that omits Homebrew and user tool directories.
/// Augment `PATH` once at single-threaded startup before Tokio threads spawn so `prism-video`
/// detects local `yt-dlp`, `ffmpeg`, `ffprobe`, and `deno` installations automatically.
#[cfg(target_os = "macos")]
fn ensure_macos_tool_path() {
    static PATH_INIT: OnceLock<()> = OnceLock::new();
    PATH_INIT.get_or_init(|| {
        let mut dirs: Vec<PathBuf> = std::env::var_os("PATH")
            .map(|v| std::env::split_paths(&v).collect())
            .unwrap_or_default();
        let mut extras = vec![
            PathBuf::from("/opt/homebrew/bin"),
            PathBuf::from("/opt/homebrew/sbin"),
            PathBuf::from("/usr/local/bin"),
            PathBuf::from("/usr/local/sbin"),
        ];
        if let Some(home) = std::env::var_os("HOME") {
            let h = PathBuf::from(home);
            extras.push(h.join(".deno/bin"));
            extras.push(h.join(".local/bin"));
            extras.push(h.join(".cargo/bin"));
        }
        let mut changed = false;
        for dir in extras {
            if !dirs.iter().any(|existing| existing == &dir) {
                dirs.push(dir);
                changed = true;
            }
        }
        if changed && let Ok(joined) = std::env::join_paths(dirs) {
            // SAFETY: invoked once before Tokio worker threads or child processes are spawned.
            unsafe { std::env::set_var("PATH", joined) };
        }
    });
}

fn write_error(error_out: *mut *mut c_char, msg: impl Into<String>) {
    if error_out.is_null() {
        return;
    }
    let clean = msg.into().replace('\0', " ");
    if let Ok(cstr) = CString::new(clean) {
        unsafe {
            *error_out = cstr.into_raw();
        }
    }
}

fn emit_event(gate: &CallbackGate, cb: PrismEventCallback, ctx: SendPtr, event: &CoreEvent) {
    if gate.is_shutting_down() {
        return;
    }
    let Some(func) = cb else { return };
    let Ok(json) = serde_json::to_string(event) else {
        return;
    };
    let Ok(cstr) = CString::new(json) else {
        return;
    };
    gate.run_guarded(|| unsafe {
        func(ctx.as_ptr(), cstr.as_ptr());
    });
}

fn format_join_error(err: tokio::task::JoinError) -> String {
    if err.is_panic() {
        let payload = err.into_panic();
        if let Some(s) = payload.downcast_ref::<&str>() {
            format!("internal core panic: {s}")
        } else if let Some(s) = payload.downcast_ref::<String>() {
            format!("internal core panic: {s}")
        } else {
            "internal core panic".to_string()
        }
    } else {
        format!("internal core task cancelled: {err}")
    }
}

/// Starts the embedded Prism Rust runtime and returns an opaque handle.
///
/// # Safety
/// `options_json` must be NULL or a valid NUL-terminated UTF-8 string.
/// `error_out` must be NULL or a valid writable pointer.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn prism_runtime_start(
    options_json: *const c_char,
    event_cb: PrismEventCallback,
    event_ctx: *mut c_void,
    error_out: *mut *mut c_char,
) -> *mut PrismRuntime {
    #[cfg(unix)]
    raise_open_file_limit();
    #[cfg(target_os = "macos")]
    ensure_macos_tool_path();

    let parsed_opts: StartOptions = if options_json.is_null() {
        StartOptions::default()
    } else {
        let text = unsafe { CStr::from_ptr(options_json) }.to_string_lossy();
        if text.trim().is_empty() {
            StartOptions::default()
        } else {
            match serde_json::from_str(&text) {
                Ok(o) => o,
                Err(e) => {
                    write_error(error_out, format!("invalid options_json: {e}"));
                    return std::ptr::null_mut();
                }
            }
        }
    };

    let mut core_opts = CoreOptions::default();
    if let Some(dir) = parsed_opts.data_dir {
        core_opts.data_dir = dir;
    }
    if let Some(ipc) = parsed_opts.ipc {
        core_opts.ipc = ipc;
    }
    if let Some(clip) = parsed_opts.clipboard {
        core_opts.clipboard = clip;
    }

    let log_guard = init_logging(&core_opts.data_dir);

    let rt = match tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .max_blocking_threads(8)
        .thread_keep_alive(Duration::from_secs(10))
        .thread_stack_size(1024 * 1024)
        .enable_all()
        .thread_name("prism-core")
        .build()
    {
        Ok(rt) => rt,
        Err(e) => {
            write_error(error_out, format!("failed to build tokio runtime: {e}"));
            return std::ptr::null_mut();
        }
    };

    let core = match rt.block_on(Core::start(core_opts)) {
        Ok(c) => c,
        Err(e) => {
            write_error(error_out, format!("Prism core failed to start: {e:#}"));
            return std::ptr::null_mut();
        }
    };

    // Event subscriber loop (also drives event-triggered auto-cleanup with zero idle polling)
    let gate = CallbackGate::new();
    let ctx_ptr = SendPtr::new(event_ctx);
    let core_for_events = core.clone();
    let gate_for_events = gate.clone();
    let mut rx = core.subscribe();
    rt.spawn(async move {
        loop {
            if gate_for_events.is_shutting_down() {
                break;
            }
            match rx.recv().await {
                Ok(event) => {
                    if gate_for_events.is_shutting_down() {
                        break;
                    }
                    let trigger_delayed_cleanup = matches!(&event, CoreEvent::Completed(_))
                        && core_for_events.settings().general.remove_finished_at_once;
                    let trigger_immediate_cleanup = matches!(
                        &event,
                        CoreEvent::SettingsChanged(s) if s.general.remove_finished_at_once
                    );
                    emit_event(&gate_for_events, event_cb, ctx_ptr, &event);
                    if trigger_delayed_cleanup {
                        let c = core_for_events.clone();
                        tokio::spawn(async move {
                            tokio::time::sleep(Duration::from_secs(16)).await;
                            c.remove_just_finished(|_| false).await;
                        });
                    } else if trigger_immediate_cleanup {
                        let c = core_for_events.clone();
                        tokio::spawn(async move {
                            c.remove_just_finished(|_| false).await;
                        });
                    }
                }
                Err(tokio::sync::broadcast::error::RecvError::Lagged(n)) => {
                    if gate_for_events.is_shutting_down() {
                        break;
                    }
                    tracing::warn!("UI event stream lagged by {n} events; resending full snapshot");
                    let resync = CoreEvent::ItemsAdded(core_for_events.bootstrap().items);
                    emit_event(&gate_for_events, event_cb, ctx_ptr, &resync);
                }
                Err(tokio::sync::broadcast::error::RecvError::Closed) => break,
            }
        }
    });

    if core.settings().general.remove_finished_at_once {
        let core_for_cleanup = core.clone();
        rt.spawn(async move {
            core_for_cleanup.remove_just_finished(|_| false).await;
        });
    }

    core.arm_wake_timers();

    // Background Native Messaging self-heal & extension sync
    if parsed_opts.register_integration.unwrap_or(true) {
        std::thread::spawn(|| {
            if let Err(e) = integration::register() {
                tracing::debug!("native messaging registration skipped/failed: {e}");
            }
            integration::refresh_extension_copies();
        });
    }

    // Video tools (yt-dlp / ffmpeg / ffprobe / deno) are NEVER auto-downloaded on startup:
    // Prism detects local Homebrew/system installations via augmented PATH and only downloads
    // managed copies if explicitly requested by the user in Settings › Video Tools.

    Box::into_raw(Box::new(PrismRuntime {
        rt,
        core,
        gate,
        _log_guard: log_guard,
    }))
}

/// Non-blocking asynchronous RPC call into `prism-core`.
///
/// # Safety
/// `rt` must be a valid pointer returned by `prism_runtime_start`.
/// `method` and `params_json` (if non-null) must be valid NUL-terminated UTF-8 strings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn prism_runtime_invoke(
    rt: *mut PrismRuntime,
    request_id: u64,
    method: *const c_char,
    params_json: *const c_char,
    completion_cb: PrismRpcCallback,
    completion_ctx: *mut c_void,
) {
    let Some(func) = completion_cb else { return };
    let ctx_ptr = SendPtr::new(completion_ctx);

    if rt.is_null() || method.is_null() {
        if let Ok(msg) = CString::new("null runtime or method pointer") {
            unsafe { func(ctx_ptr.as_ptr(), request_id, false, msg.as_ptr()) };
        }
        return;
    }

    let runtime = unsafe { &*rt };
    if runtime.gate.is_shutting_down() {
        if let Ok(msg) = CString::new("runtime is shutting down") {
            unsafe { func(ctx_ptr.as_ptr(), request_id, false, msg.as_ptr()) };
        }
        return;
    }

    let method_str = unsafe { CStr::from_ptr(method) }
        .to_string_lossy()
        .into_owned();
    let params_val = if params_json.is_null() {
        serde_json::Value::Object(serde_json::Map::new())
    } else {
        let raw = unsafe { CStr::from_ptr(params_json) }.to_string_lossy();
        if raw.trim().is_empty() {
            serde_json::Value::Object(serde_json::Map::new())
        } else {
            match serde_json::from_str(&raw) {
                Ok(v) => v,
                Err(e) => {
                    let msg = CString::new(format!("invalid params JSON: {e}")).unwrap_or_default();
                    unsafe { func(ctx_ptr.as_ptr(), request_id, false, msg.as_ptr()) };
                    return;
                }
            }
        }
    };

    let core = runtime.core.clone();
    let gate = runtime.gate.clone();
    let handle = runtime.rt.handle().clone();
    runtime.rt.spawn(async move {
        // Isolate `rpc::dispatch` inside an inner task so any panic is captured via `JoinError`
        // and guaranteed to complete the caller's callback instead of hanging Swift indefinitely.
        let inner = handle.spawn(async move { rpc::dispatch(core, &method_str, params_val).await });
        let (ok, payload) = match inner.await {
            Ok(Ok(val)) => (
                true,
                serde_json::to_string(&val).unwrap_or_else(|_| "null".into()),
            ),
            Ok(Err(err_msg)) => (false, err_msg),
            Err(join_err) => {
                let reason = format_join_error(join_err);
                tracing::error!("prism-ffi RPC task aborted/panicked: {reason}");
                (false, reason)
            }
        };
        if gate.is_shutting_down() {
            return;
        }
        let clean = payload.replace('\0', if ok { "" } else { " " });
        let cstr = CString::new(clean).unwrap_or_default();
        gate.run_guarded(|| unsafe {
            func(ctx_ptr.as_ptr(), request_id, ok, cstr.as_ptr());
        });
    });
}

/// Gracefully checkpoints active downloads and shuts down the runtime.
///
/// # Safety
/// `rt` must be NULL or a valid pointer returned by `prism_runtime_start`, and must not be used after this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn prism_runtime_shutdown(rt: *mut PrismRuntime) {
    if rt.is_null() {
        return;
    }
    let runtime = unsafe { Box::from_raw(rt) };
    // Immediately block any future callbacks before tearing down Core & Tokio.
    runtime.gate.begin_shutdown();
    let core = runtime.core.clone();
    let _ = runtime.rt.block_on(async move {
        tokio::time::timeout(Duration::from_secs(4), async {
            if core.settings().downloads.continue_on_start {
                core.shutdown_for_restart().await;
            } else {
                core.shutdown().await;
            }
        })
        .await
    });
    runtime.rt.shutdown_timeout(Duration::from_millis(500));
    // Ensure any callback that entered `run_guarded` right before `begin_shutdown` has returned.
    runtime.gate.wait_drained(Duration::from_millis(250));
}

/// Frees a C string returned by `prism-ffi`.
///
/// # Safety
/// `s` must be NULL or a pointer previously allocated by `CString::into_raw` in `prism-ffi`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn prism_string_free(s: *mut c_char) {
    if !s.is_null() {
        unsafe {
            let _ = CString::from_raw(s);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::{Arc, Mutex, mpsc};

    #[derive(Default)]
    struct TestHarness {
        events: Mutex<Vec<String>>,
    }

    unsafe extern "C" fn on_event(ctx: *mut c_void, event_json: *const c_char) {
        let h = unsafe { &*(ctx as *const TestHarness) };
        let s = unsafe { CStr::from_ptr(event_json) }.to_string_lossy().into_owned();
        h.events.lock().unwrap().push(s);
    }

    struct RpcWaiter {
        tx: mpsc::Sender<(u64, bool, String)>,
    }

    unsafe extern "C" fn on_rpc(
        ctx: *mut c_void,
        request_id: u64,
        ok: bool,
        payload_json: *const c_char,
    ) {
        let w = unsafe { Box::from_raw(ctx as *mut RpcWaiter) };
        let s = unsafe { CStr::from_ptr(payload_json) }.to_string_lossy().into_owned();
        let _ = w.tx.send((request_id, ok, s));
    }

    #[test]
    fn start_bootstrap_settings_and_shutdown_roundtrip() {
        let dir = tempfile::tempdir().unwrap();
        let harness = Arc::new(TestHarness::default());
        let opts = serde_json::json!({
            "dataDir": dir.path(),
            "ipc": false,
            "clipboard": false,
            "registerIntegration": false,
        });
        let opts_c = CString::new(opts.to_string()).unwrap();
        let mut err_out: *mut c_char = std::ptr::null_mut();

        let rt = unsafe {
            prism_runtime_start(
                opts_c.as_ptr(),
                Some(on_event),
                Arc::as_ptr(&harness) as *mut c_void,
                &mut err_out,
            )
        };
        assert!(err_out.is_null());
        assert!(!rt.is_null());

        // 1. Bootstrap call
        let (tx, rx) = mpsc::channel();
        let waiter = Box::into_raw(Box::new(RpcWaiter { tx }));
        let method = CString::new("bootstrap").unwrap();
        unsafe {
            prism_runtime_invoke(
                rt,
                42,
                method.as_ptr(),
                std::ptr::null(),
                Some(on_rpc),
                waiter as *mut c_void,
            );
        }
        let (id, ok, payload) = rx.recv_timeout(Duration::from_secs(5)).unwrap();
        assert_eq!(id, 42);
        assert!(ok, "bootstrap failed: {payload}");
        let boot: serde_json::Value = serde_json::from_str(&payload).unwrap();
        assert!(boot["categories"].as_array().unwrap().len() >= 5);
        assert!(boot["queues"].as_array().unwrap().iter().any(|q| q["id"] == "main"));

        // 2. Settings update emits SettingsChanged event
        let (tx2, rx2) = mpsc::channel();
        let waiter2 = Box::into_raw(Box::new(RpcWaiter { tx: tx2 }));
        let method2 = CString::new("update_settings").unwrap();
        let params2 = CString::new(
            serde_json::json!({
                "patch": { "downloads": { "speedLimit": 2_097_152 } }
            })
            .to_string(),
        )
        .unwrap();
        unsafe {
            prism_runtime_invoke(
                rt,
                43,
                method2.as_ptr(),
                params2.as_ptr(),
                Some(on_rpc),
                waiter2 as *mut c_void,
            );
        }
        let (id2, ok2, payload2) = rx2.recv_timeout(Duration::from_secs(5)).unwrap();
        assert_eq!(id2, 43);
        assert!(ok2, "update_settings failed: {payload2}");
        let updated: serde_json::Value = serde_json::from_str(&payload2).unwrap();
        assert_eq!(updated["downloads"]["speedLimit"], 2_097_152);

        // Give event forwarder 50ms to push SettingsChanged
        std::thread::sleep(Duration::from_millis(80));
        let recorded = harness.events.lock().unwrap();
        assert!(
            recorded.iter().any(|e| e.contains("settingsChanged")),
            "expected settingsChanged event, got: {recorded:?}"
        );
        drop(recorded);

        unsafe {
            prism_runtime_shutdown(rt);
        }
    }

    #[test]
    fn callback_gate_blocks_late_callbacks_and_captures_panics() {
        // 1. CallbackGate must suppress all callbacks once shutdown begins.
        let gate = CallbackGate::new();
        let called = Arc::new(AtomicUsize::new(0));
        {
            let c = called.clone();
            gate.run_guarded(|| {
                c.fetch_add(1, Ordering::SeqCst);
            });
        }
        assert_eq!(called.load(Ordering::SeqCst), 1);

        gate.begin_shutdown();
        gate.wait_drained(Duration::from_millis(50));
        {
            let c = called.clone();
            gate.run_guarded(|| {
                c.fetch_add(1, Ordering::SeqCst);
            });
        }
        assert_eq!(called.load(Ordering::SeqCst), 1);

        // 2. Panic inside an inner Tokio task must be converted into a clean error string.
        let rt = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap();
        let err_text = rt.block_on(async {
            let inner = tokio::spawn(async {
                panic!("simulated dispatch panic");
            });
            match inner.await {
                Ok(()) => String::new(),
                Err(e) => format_join_error(e),
            }
        });
        assert!(
            err_text.contains("simulated dispatch panic"),
            "expected panic message, got: {err_text}"
        );
    }

    #[test]
    fn unknown_method_and_invalid_json_always_complete_callback() {
        let dir = tempfile::tempdir().unwrap();
        let harness = Arc::new(TestHarness::default());
        let opts = serde_json::json!({
            "dataDir": dir.path(),
            "ipc": false,
            "clipboard": false,
            "registerIntegration": false,
        });
        let opts_c = CString::new(opts.to_string()).unwrap();
        let mut err_out: *mut c_char = std::ptr::null_mut();

        let rt = unsafe {
            prism_runtime_start(
                opts_c.as_ptr(),
                Some(on_event),
                Arc::as_ptr(&harness) as *mut c_void,
                &mut err_out,
            )
        };
        assert!(!rt.is_null());

        let (tx, rx) = mpsc::channel();
        let waiter = Box::into_raw(Box::new(RpcWaiter { tx }));
        let method = CString::new("nonexistent_rpc_method").unwrap();
        unsafe {
            prism_runtime_invoke(
                rt,
                99,
                method.as_ptr(),
                std::ptr::null(),
                Some(on_rpc),
                waiter as *mut c_void,
            );
        }
        let (id, ok, payload) = rx.recv_timeout(Duration::from_secs(5)).unwrap();
        assert_eq!(id, 99);
        assert!(!ok);
        assert!(payload.contains("unknown") || !payload.is_empty());

        let (tx2, rx2) = mpsc::channel();
        let waiter2 = Box::into_raw(Box::new(RpcWaiter { tx: tx2 }));
        let method2 = CString::new("bootstrap").unwrap();
        let bad_json = CString::new("{not valid json").unwrap();
        unsafe {
            prism_runtime_invoke(
                rt,
                100,
                method2.as_ptr(),
                bad_json.as_ptr(),
                Some(on_rpc),
                waiter2 as *mut c_void,
            );
        }
        let (id2, ok2, payload2) = rx2.recv_timeout(Duration::from_secs(5)).unwrap();
        assert_eq!(id2, 100);
        assert!(!ok2);
        assert!(payload2.contains("invalid params JSON"));

        unsafe {
            prism_runtime_shutdown(rt);
        }
    }
}

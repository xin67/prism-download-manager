#ifndef PRISM_FFI_H
#define PRISM_FFI_H

#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct PrismRuntime PrismRuntime;

/// Asynchronous event callback invoked on a background worker thread whenever `prism-core`
/// emits a `CoreEvent` JSON payload. `event_json` is valid only for the duration of the call.
typedef void (*PrismEventCallback)(void *ctx, const char *event_json);

/// Asynchronous RPC completion callback invoked on a background worker thread.
/// When `ok == true`, `payload_json` is the JSON-serialized result.
/// When `ok == false`, `payload_json` is a UTF-8 error message string.
typedef void (*PrismRpcCallback)(void *ctx, uint64_t request_id, bool ok, const char *payload_json);

/// Starts the Tokio runtime, rolling logs, `RLIMIT_NOFILE` boost, `prism_core::manager::Core`,
/// browser Native Messaging self-heal, and `CoreEvent` subscription stream.
///
/// `options_json` may be NULL or a JSON object `{"dataDir": "...", "ipc": true, "clipboard": true}`.
/// On failure returns NULL and writes a NUL-terminated error message into `*error_out` (free with `prism_string_free`).
PrismRuntime *prism_runtime_start(
    const char *options_json,
    PrismEventCallback event_cb,
    void *event_ctx,
    char **error_out
);

/// Non-blocking asynchronous RPC dispatch onto the Tokio runtime. Never blocks the caller thread.
void prism_runtime_invoke(
    PrismRuntime *rt,
    uint64_t request_id,
    const char *method,
    const char *params_json,
    PrismRpcCallback completion_cb,
    void *completion_ctx
);

/// Checkpoints all downloads (respecting `continue_on_start`, up to 4 seconds) and shuts down
/// the IPC server and Tokio runtime cleanly, consuming `rt`.
void prism_runtime_shutdown(PrismRuntime *rt);

/// Frees a NUL-terminated string allocated by `prism-ffi` (such as `error_out`).
void prism_string_free(char *s);

#ifdef __cplusplus
}
#endif

#endif /* PRISM_FFI_H */

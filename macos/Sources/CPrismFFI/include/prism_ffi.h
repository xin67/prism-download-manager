#ifndef PRISM_FFI_H
#define PRISM_FFI_H

#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct PrismRuntime PrismRuntime;

typedef void (*PrismEventCallback)(void *ctx, const char *event_json);
typedef void (*PrismRpcCallback)(void *ctx, uint64_t request_id, bool ok, const char *payload_json);

PrismRuntime *prism_runtime_start(
    const char *options_json,
    PrismEventCallback event_cb,
    void *event_ctx,
    char **error_out
);

void prism_runtime_invoke(
    PrismRuntime *rt,
    uint64_t request_id,
    const char *method,
    const char *params_json,
    PrismRpcCallback completion_cb,
    void *completion_ctx
);

void prism_runtime_shutdown(PrismRuntime *rt);

void prism_string_free(char *s);

#ifdef __cplusplus
}
#endif

#endif /* PRISM_FFI_H */

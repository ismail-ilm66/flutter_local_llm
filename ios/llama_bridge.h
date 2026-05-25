#pragma once
#include <stdint.h>
#include <stdbool.h>

// Ensure symbols survive the iOS release linker dead-strip pass so that
// DynamicLibrary.process().lookup() can find them at runtime.
#define LLAMA_EXPORT \
    __attribute__((visibility("default"))) \
    __attribute__((used))

#ifdef __cplusplus
extern "C"
{
#endif

    typedef struct LlamaBridgeContext LlamaBridgeContext;
    typedef bool (*TokenCallback)(const char *token, void *user_data);

    LLAMA_EXPORT LlamaBridgeContext *llama_bridge_init(
        const char *model_path,
        const char *mmproj_path,
        int n_ctx,
        int n_threads,
        bool use_metal);

    LLAMA_EXPORT bool llama_bridge_infer_text(
        LlamaBridgeContext *ctx,
        const char *system_prompt,
        const char *messages_json,
        int max_tokens,
        float temperature,
        float top_p,
        float repeat_penalty,
        TokenCallback callback,
        void *user_data);

    LLAMA_EXPORT bool llama_bridge_infer_with_images(
        LlamaBridgeContext *ctx,
        const char *system_prompt,
        const char *messages_json,
        const char *user_text,
        const char **image_paths,
        int n_images,
        int max_tokens,
        float temperature,
        float top_p,
        float repeat_penalty,
        TokenCallback callback,
        void *user_data);

    LLAMA_EXPORT void llama_bridge_reset_context(LlamaBridgeContext *ctx);
    LLAMA_EXPORT void llama_bridge_free(LlamaBridgeContext *ctx);
    LLAMA_EXPORT int  llama_bridge_get_context_used(LlamaBridgeContext *ctx);
    LLAMA_EXPORT int  llama_bridge_get_context_size(LlamaBridgeContext *ctx);

#ifdef __cplusplus
}
#endif

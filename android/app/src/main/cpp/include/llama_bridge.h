#pragma once
#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C"
{
#endif

    typedef struct LlamaBridgeContext LlamaBridgeContext;

    typedef bool (*TokenCallback)(const char *token, void *user_data);

    LlamaBridgeContext *llama_bridge_init(
        const char *model_path,
        const char *mmproj_path,
        int n_ctx,
        int n_threads,
        bool use_metal);

    bool llama_bridge_infer_text(
        LlamaBridgeContext *ctx,
        const char *prompt,
        int max_tokens,
        float temperature,
        TokenCallback callback,
        void *user_data);

    bool llama_bridge_infer_multimodal(
        LlamaBridgeContext *ctx,
        const char *prompt,
        const uint8_t *image_data,
        int image_width,
        int image_height,
        int max_tokens,
        float temperature,
        TokenCallback callback,
        void *user_data);

    void llama_bridge_reset_context(LlamaBridgeContext *ctx);
    void llama_bridge_free(LlamaBridgeContext *ctx);
    int llama_bridge_get_context_used(LlamaBridgeContext *ctx);
    int llama_bridge_get_context_size(LlamaBridgeContext *ctx);

#ifdef __cplusplus
}
#endif
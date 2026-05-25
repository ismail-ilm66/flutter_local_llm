#pragma once
#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C"
{
#endif

    typedef struct LlamaBridgeContext LlamaBridgeContext;
    typedef bool (*TokenCallback)(const char *token, void *user_data);

    // Initialize — same as before
    LlamaBridgeContext *llama_bridge_init(
        const char *model_path,
        const char *mmproj_path,
        int n_ctx,
        int n_threads,
        bool use_metal);

    // Infer with full conversation history support
    // messages_json: JSON string of conversation history
    // e.g. [{"role":"user","content":"hi"},{"role":"assistant","content":"hello"}]
    bool llama_bridge_infer_text(
        LlamaBridgeContext *ctx,
        const char *system_prompt,
        const char *messages_json, // ← full history as JSON
        int max_tokens,
        float temperature,
        float top_p,          // ← new
        float repeat_penalty, // ← new
        TokenCallback callback,
        void *user_data);

    // Multimodal — image path instead of raw bytes (like the CLI)
    // bool llama_bridge_infer_multimodal(
    //     LlamaBridgeContext *ctx,
    //     const char *system_prompt,
    //     const char *messages_json,
    //     const char *image_path, // ← path, not raw bytes
    //     int max_tokens,
    //     float temperature,
    //     float top_p,
    //     float repeat_penalty,
    //     TokenCallback callback,
    //     void *user_data);

    bool llama_bridge_infer_with_images(
        LlamaBridgeContext *ctx,
        const char *system_prompt,
        const char *messages_json, // full history including current user message
        const char *user_text,     // current user's text prompt
        const char **image_paths,  // array of image paths
        int n_images,              // number of images (1 or more)
        int max_tokens,
        float temperature,
        float top_p,
        float repeat_penalty,
        TokenCallback callback,
        void *user_data);

    // Clear conversation (like /clear in CLI)
    void llama_bridge_reset_context(LlamaBridgeContext *ctx);
    void llama_bridge_free(LlamaBridgeContext *ctx);
    int llama_bridge_get_context_used(LlamaBridgeContext *ctx);
    int llama_bridge_get_context_size(LlamaBridgeContext *ctx);

#ifdef __cplusplus
}
#endif

// Old:
//  #pragma once
//  #include <stdint.h>
//  #include <stdbool.h>

// #ifdef __cplusplus
// extern "C"
// {
// #endif

//     typedef struct LlamaBridgeContext LlamaBridgeContext;

//     typedef bool (*TokenCallback)(const char *token, void *user_data);

//     LlamaBridgeContext *llama_bridge_init(
//         const char *model_path,
//         const char *mmproj_path,
//         int n_ctx,
//         int n_threads,
//         bool use_metal);

//     bool llama_bridge_infer_text(
//         LlamaBridgeContext *ctx,
//         const char *prompt,
//         int max_tokens,
//         float temperature,
//         TokenCallback callback,
//         void *user_data);

//     bool llama_bridge_infer_multimodal(
//         LlamaBridgeContext *ctx,
//         const char *prompt,
//         const uint8_t *image_data,
//         int image_width,
//         int image_height,
//         int max_tokens,
//         float temperature,
//         TokenCallback callback,
//         void *user_data);

//     void llama_bridge_reset_context(LlamaBridgeContext *ctx);
//     void llama_bridge_free(LlamaBridgeContext *ctx);
//     int llama_bridge_get_context_used(LlamaBridgeContext *ctx);
//     int llama_bridge_get_context_size(LlamaBridgeContext *ctx);

// #ifdef __cplusplus
// }
// #endif
#include "llama_bridge.h"
#include "llama.h"
#include "mtmd.h"
#include "mtmd-helper.h"
#include <string>
#include <vector>
#include <cstring>
#include <cmath>
#include <sstream>
#include <algorithm>
#ifdef __APPLE__
#include <TargetConditionals.h>   // ← add this
#include <os/log.h>
static os_log_t _bridge_log() {
    static os_log_t log = os_log_create("com.AGI49.myapp", "llama_bridge");
    return log;
}
#define BRIDGE_LOG(fmt, ...) os_log(_bridge_log(), fmt, ##__VA_ARGS__)
#define BRIDGE_ERR(fmt, ...) os_log_error(_bridge_log(), fmt, ##__VA_ARGS__)
#else
#define BRIDGE_LOG(fmt, ...) ((void)0)
#define BRIDGE_ERR(fmt, ...) ((void)0)
#endif

// ─── Simple JSON parser for message history ───────────────────────────────────
// Avoids needing nlohmann/json dependency

struct ChatMessage
{
    std::string role;
    std::string content;
};

// Minimal JSON string extractor — finds value for a key in a flat JSON object
static std::string json_get_string(const std::string &obj, const std::string &key)
{
    std::string search = "\"" + key + "\"";
    size_t pos = obj.find(search);
    if (pos == std::string::npos)
        return "";
    pos = obj.find(":", pos + search.size());
    if (pos == std::string::npos)
        return "";
    pos = obj.find("\"", pos);
    if (pos == std::string::npos)
        return "";
    size_t start = pos + 1;
    size_t end = obj.find("\"", start);
    while (end != std::string::npos && obj[end - 1] == '\\')
    {
        end = obj.find("\"", end + 1);
    }
    if (end == std::string::npos)
        return "";
    std::string val = obj.substr(start, end - start);
    // unescape \\n → \n
    std::string result;
    for (size_t i = 0; i < val.size(); i++)
    {
        if (val[i] == '\\' && i + 1 < val.size())
        {
            switch (val[i + 1])
            {
            case 'n':
                result += '\n';
                i++;
                break;
            case 't':
                result += '\t';
                i++;
                break;
            case '"':
                result += '"';
                i++;
                break;
            case '\\':
                result += '\\';
                i++;
                break;
            default:
                result += val[i];
                break;
            }
        }
        else
        {
            result += val[i];
        }
    }
    return result;
}

static std::vector<ChatMessage> parse_messages_json(const std::string &json)
{
    std::vector<ChatMessage> messages;
    size_t pos = 0;
    while (true)
    {
        size_t start = json.find("{", pos);
        if (start == std::string::npos)
            break;
        size_t end = json.find("}", start);
        if (end == std::string::npos)
            break;
        std::string obj = json.substr(start, end - start + 1);
        ChatMessage msg;
        msg.role = json_get_string(obj, "role");
        msg.content = json_get_string(obj, "content");
        if (!msg.role.empty())
        {
            messages.push_back(msg);
        }
        pos = end + 1;
    }
    return messages;
}

// ─── Chat template formatting ─────────────────────────────────────────────────
// Reads the model's built-in template just like the CLI does

static std::string format_chat_prompt(
    const llama_model *model,
    const std::string &system_prompt,
    const std::vector<ChatMessage> &messages,
    bool add_assistant_prefix = true)
{
    // Try to get the model's built-in chat template
    const char *tmpl_ptr = llama_model_chat_template(model, nullptr);
    std::string tmpl = tmpl_ptr ? std::string(tmpl_ptr) : "";

    // Build a simple formatted prompt
    // We implement Phi4's template directly since that's our model
    // but fall back to a generic format for others
    std::string result;

    bool is_phi4 = tmpl.find("assistant") != std::string::npos &&
                   tmpl.find("<|end|>") != std::string::npos;
    bool is_chatml = tmpl.find("<|im_start|>") != std::string::npos;

    if (is_phi4 || (!tmpl.empty() && tmpl.find("<|end|>") != std::string::npos))
    {
        // Phi4 template
        if (!system_prompt.empty())
        {
            result += "<|system|>\n" + system_prompt + "<|end|>\n";
        }
        for (const auto &msg : messages)
        {
            if (msg.role == "user")
            {
                result += "<|user|>\n" + msg.content + "<|end|>\n";
            }
            else if (msg.role == "assistant")
            {
                result += "<|assistant|>\n" + msg.content + "<|end|>\n";
            }
        }
        if (add_assistant_prefix)
        {
            result += "<|assistant|>\n";
        }
    }
    else if (is_chatml)
    {
        // ChatML template (used by many models)
        if (!system_prompt.empty())
        {
            result += "<|im_start|>system\n" + system_prompt + "<|im_end|>\n";
        }
        for (const auto &msg : messages)
        {
            result += "<|im_start|>" + msg.role + "\n" + msg.content + "<|im_end|>\n";
        }
        if (add_assistant_prefix)
        {
            result += "<|im_start|>assistant\n";
        }
    }
    else
    {
        // Generic fallback
        if (!system_prompt.empty())
        {
            result += "System: " + system_prompt + "\n\n";
        }
        for (const auto &msg : messages)
        {
            if (msg.role == "user")
            {
                result += "User: " + msg.content + "\n";
            }
            else if (msg.role == "assistant")
            {
                result += "Assistant: " + msg.content + "\n";
            }
        }
        if (add_assistant_prefix)
        {
            result += "Assistant: ";
        }
    }
    return result;
}

// ─── Improved sampler (mirrors what common_sampler does) ─────────────────────

static llama_sampler *make_sampler(
    const llama_model *model,
    float temperature,
    float top_p,
    float repeat_penalty)
{
    llama_sampler *chain = llama_sampler_chain_init(
        llama_sampler_chain_default_params());

    // Repeat penalty — prevents repetitive output (CLI uses this)
    llama_sampler_chain_add(chain,
                            llama_sampler_init_penalties(
                                64,             // last_n tokens to penalize
                                repeat_penalty, // repeat penalty (1.1 is a good default)
                                0.0f,           // frequency penalty
                                0.0f            // presence penalty
                                ));

    if (temperature <= 0.0f)
    {
        // Greedy sampling — most deterministic
        llama_sampler_chain_add(chain, llama_sampler_init_greedy());
    }
    else
    {
        // Top-p then temperature — same order as common_sampler
        llama_sampler_chain_add(chain,
                                llama_sampler_init_top_p(top_p, 1));
        llama_sampler_chain_add(chain,
                                llama_sampler_init_temp(temperature));
        llama_sampler_chain_add(chain,
                                llama_sampler_init_dist(LLAMA_DEFAULT_SEED));
    }

    return chain;
}

// ─── Context struct ───────────────────────────────────────────────────────────

struct LlamaBridgeContext
{
    llama_model *model = nullptr;
    llama_context *ctx = nullptr;
    mtmd_context *mtmd_ctx = nullptr;
    llama_pos n_past = 0;
    int n_ctx = 4096;
    int n_batch = 512;
    bool has_eval = false; // whether any tokens have been evaluated
};

// ─── Init ─────────────────────────────────────────────────────────────────────

LLAMA_EXPORT LlamaBridgeContext *llama_bridge_init(
    const char *model_path,
    const char *mmproj_path,
    int n_ctx,
    int n_threads,
    bool use_metal)
{
    BRIDGE_LOG("init: model_path=%{public}s mmproj_path=%{public}s n_ctx=%d n_threads=%d use_metal=%d",
               model_path ? model_path : "(null)",
               mmproj_path ? mmproj_path : "(null)",
               n_ctx, n_threads, (int)use_metal);

    auto *bridge = new LlamaBridgeContext();
    bridge->n_ctx = n_ctx;

    llama_model_params mparams = llama_model_default_params();
    // mparams.n_gpu_layers = use_metal ? 999 : 0;
    #if TARGET_OS_SIMULATOR
    mparams.n_gpu_layers = 0;  // Simulator has no GPU
#else
    mparams.n_gpu_layers = use_metal ? 999 : 0;
#endif
#if TARGET_OS_SIMULATOR
    mparams.use_mmap = false; // Simulator: mmap can be unreliable
#else
    mparams.use_mmap = true;  // Device: keeps resident memory low
#endif

    BRIDGE_LOG("init: calling llama_load_model_from_file (n_gpu_layers=%d use_mmap=%d)",
               mparams.n_gpu_layers, (int)mparams.use_mmap);
    bridge->model = llama_load_model_from_file(model_path, mparams);
    if (!bridge->model)
    {
        BRIDGE_ERR("init: llama_load_model_from_file FAILED for %{public}s", model_path);
        delete bridge;
        return nullptr;
    }
    BRIDGE_LOG("init: model loaded OK");

    llama_context_params cparams = llama_context_default_params();
    cparams.n_ctx = n_ctx;
    cparams.n_threads = n_threads;
    cparams.n_batch = 512;
    bridge->n_batch = cparams.n_batch;

    BRIDGE_LOG("init: creating llama context (n_ctx=%d n_batch=%d n_threads=%d)",
               cparams.n_ctx, cparams.n_batch, cparams.n_threads);
    bridge->ctx = llama_new_context_with_model(bridge->model, cparams);
    if (!bridge->ctx)
    {
        BRIDGE_ERR("init: llama_new_context_with_model FAILED");
        llama_free_model(bridge->model);
        delete bridge;
        return nullptr;
    }
    BRIDGE_LOG("init: llama context OK");

    // if (mmproj_path && mmproj_path[0] != '\0')
    // {
    //     mtmd_context_params vparams = mtmd_context_params_default();
    //     vparams.use_gpu = use_metal;
    //     vparams.n_threads = n_threads;
    //     vparams.print_timings = false;
    //     vparams.warmup = false;
    //     bridge->mtmd_ctx = mtmd_init_from_file(mmproj_path, bridge->model, vparams);
    // }

    if (mmproj_path && mmproj_path[0] != '\0')
    {
        mtmd_context_params vparams = mtmd_context_params_default();
#if TARGET_OS_SIMULATOR
        vparams.use_gpu = false;   // ← force off on simulator
#else
        vparams.use_gpu = use_metal;
#endif
        vparams.n_threads = n_threads;
        vparams.print_timings = false;
        vparams.warmup = false;
        BRIDGE_LOG("init: loading mtmd from %{public}s (use_gpu=%d)",
                   mmproj_path, (int)vparams.use_gpu);
        bridge->mtmd_ctx = mtmd_init_from_file(mmproj_path, bridge->model, vparams);
        if (!bridge->mtmd_ctx) {
            BRIDGE_ERR("init: mtmd_init_from_file FAILED for %{public}s", mmproj_path);
        } else {
            BRIDGE_LOG("init: mtmd loaded OK");
        }
    }

    BRIDGE_LOG("init: all done, bridge=%p", (void *)bridge);
    return bridge;
}

// ─── Token generation loop (shared between text and multimodal) ───────────────

static bool generate_tokens(
    LlamaBridgeContext *bridge,
    llama_sampler *sampler,
    int max_tokens,
    TokenCallback callback,
    void *user_data)
{
    const llama_vocab *vocab = llama_model_get_vocab(bridge->model);

    for (int i = 0; i < max_tokens; i++)
    {
        llama_token token_id = llama_sampler_sample(sampler, bridge->ctx, -1);

        // EOG check — same as llama_vocab_is_eog in CLI
        if (llama_token_is_eog(vocab, token_id))
            break;

        // Detokenize
        char buf[256];
        int len = llama_token_to_piece(vocab, token_id, buf, sizeof(buf), 0, true);
        if (len < 0)
            break;
        buf[len] = '\0';

        // Stream to Dart
        if (callback && !callback(buf, user_data))
            break;

        // Accept into sampler for repeat penalty tracking — CLI does this too
        llama_sampler_accept(sampler, token_id);

        // Decode next token
        llama_batch next = llama_batch_get_one(&token_id, 1);
        int rc = llama_decode(bridge->ctx, next);
        if (rc != 0) {
            BRIDGE_ERR("generate_tokens: llama_decode(single token) FAILED rc=%d i=%d", rc, i);
            break;
        }
        bridge->n_past++;
    }
    return true;
}

// ─── Text inference ───────────────────────────────────────────────────────────

LLAMA_EXPORT bool llama_bridge_infer_text(
    LlamaBridgeContext *bridge,
    const char *system_prompt,
    const char *messages_json,
    int max_tokens,
    float temperature,
    float top_p,
    float repeat_penalty,
    TokenCallback callback,
    void *user_data)
{
    BRIDGE_LOG("infer_text: start (max_tokens=%d temp=%.2f top_p=%.2f rp=%.2f n_past=%d)",
               max_tokens, temperature, top_p, repeat_penalty, (int)bridge->n_past);
    const llama_vocab *vocab = llama_model_get_vocab(bridge->model);

    // Parse conversation history
    std::vector<ChatMessage> messages = parse_messages_json(
        messages_json ? messages_json : "[]");

    // Format using model's chat template
    std::string sys = system_prompt ? std::string(system_prompt) : "";
    std::string prompt = format_chat_prompt(bridge->model, sys, messages, true);

    // Tokenize — only add BOS on first ever eval (like CLI's add_bos logic)
    bool add_bos = !bridge->has_eval;
    std::vector<llama_token> tokens(bridge->n_ctx);
    int n_tokens = llama_tokenize(
        vocab,
        prompt.c_str(), prompt.size(),
        tokens.data(), tokens.size(),
        add_bos, true);

    if (n_tokens < 0) {
        BRIDGE_ERR("infer_text: llama_tokenize FAILED rc=%d", n_tokens);
        return false;
    }
    tokens.resize(n_tokens);
    BRIDGE_LOG("infer_text: tokenized prompt, n_tokens=%d", n_tokens);

    // Evaluate prompt in chunks of n_batch (llama_decode aborts if batch > n_batch)
    for (int i = 0; i < n_tokens; i += bridge->n_batch)
    {
        int n_eval = std::min(bridge->n_batch, n_tokens - i);
        BRIDGE_LOG("infer_text: llama_decode chunk i=%d n_eval=%d n_past=%d",
                   i, n_eval, (int)bridge->n_past);
        llama_batch batch = llama_batch_get_one(tokens.data() + i, n_eval);
        int rc = llama_decode(bridge->ctx, batch);
        if (rc != 0) {
            BRIDGE_ERR("infer_text: llama_decode FAILED rc=%d i=%d n_eval=%d", rc, i, n_eval);
            return false;
        }
        bridge->n_past += n_eval;
    }
    bridge->has_eval = true;
    BRIDGE_LOG("infer_text: prompt decoded, starting generation");

    // Create sampler and generate
    llama_sampler *sampler = make_sampler(
        bridge->model, temperature, top_p, repeat_penalty);
    bool ok = generate_tokens(bridge, sampler, max_tokens, callback, user_data);
    llama_sampler_free(sampler);
    return ok;
}

// ─── Multimodal inference ─────────────────────────────────────────────────────

// bool llama_bridge_infer_multimodal(
//     LlamaBridgeContext *bridge,
//     const char *system_prompt,
//     const char *messages_json,
//     const char *image_path,
//     int max_tokens,
//     float temperature,
//     float top_p,
//     float repeat_penalty,
//     TokenCallback callback,
//     void *user_data)
// {
//     if (!bridge->mtmd_ctx)
//         return false;

//     // Load image using the same helper the CLI uses
//     // mtmd_helper_bitmap_init_from_file handles format detection automatically
//     mtmd_bitmap *bitmap = mtmd_helper_bitmap_init_from_file(
//         bridge->mtmd_ctx, image_path);
//     if (!bitmap)
//         return false;

//     // Parse history and format prompt with media marker
//     std::vector<ChatMessage> messages = parse_messages_json(
//         messages_json ? messages_json : "[]");

//     // Insert media marker before last user message content (like CLI does)
//     std::string marker = mtmd_default_marker();
//     if (!messages.empty() && messages.back().role == "user")
//     {
//         messages.back().content = marker + "\n" + messages.back().content;
//     }

//     std::string sys = system_prompt ? std::string(system_prompt) : "";
//     std::string prompt = format_chat_prompt(bridge->model, sys, messages, true);

//     // Tokenize and evaluate
//     mtmd_input_text input_text;
//     input_text.text = prompt.c_str();
//     input_text.add_special = !bridge->has_eval; // BOS only on first eval
//     input_text.parse_special = true;

//     mtmd_input_chunks *chunks = mtmd_input_chunks_init();
//     const mtmd_bitmap *bitmaps[] = {bitmap};

//     int32_t res = mtmd_tokenize(
//         bridge->mtmd_ctx, chunks, &input_text, bitmaps, 1);
//     mtmd_bitmap_free(bitmap);

//     if (res != 0)
//     {
//         mtmd_input_chunks_free(chunks);
//         return false;
//     }

//     llama_pos new_n_past = 0;
//     res = mtmd_helper_eval_chunks(
//         bridge->mtmd_ctx, bridge->ctx,
//         chunks,
//         bridge->n_past,
//         0,    // seq_id
//         512,  // n_batch
//         true, // logits_last
//         &new_n_past);

//     mtmd_input_chunks_free(chunks);
//     if (res != 0)
//         return false;

//     bridge->n_past = new_n_past;
//     bridge->has_eval = true;

//     // Generate response
//     llama_sampler *sampler = make_sampler(
//         bridge->model, temperature, top_p, repeat_penalty);
//     bool ok = generate_tokens(bridge, sampler, max_tokens, callback, user_data);
//     llama_sampler_free(sampler);
//     return ok;
// }

LLAMA_EXPORT bool llama_bridge_infer_with_images(
    LlamaBridgeContext *bridge,
    const char *system_prompt,
    const char *messages_json,
    const char *user_text, // ← user's text alongside the images
    const char **image_paths,
    int n_images,
    int max_tokens,
    float temperature,
    float top_p,
    float repeat_penalty,
    TokenCallback callback,
    void *user_data)
{
    BRIDGE_LOG("infer_with_images: start n_images=%d max_tokens=%d", n_images, max_tokens);
    if (!bridge->mtmd_ctx || n_images <= 0)
        return false;

    // 1. Load all bitmaps
    std::vector<mtmd_bitmap *> bitmaps_raw;
    for (int i = 0; i < n_images; i++)
    {
        mtmd_bitmap *bmp = mtmd_helper_bitmap_init_from_file(
            bridge->mtmd_ctx, image_paths[i]);
        if (!bmp)
        {
            for (auto *b : bitmaps_raw)
                mtmd_bitmap_free(b);
            return false;
        }
        bitmaps_raw.push_back(bmp);
    }

    // 2. Parse history (does NOT include current user message yet)
    std::vector<ChatMessage> messages = parse_messages_json(
        messages_json ? messages_json : "[]");

    // 3. Build current user message:
    //    - one marker per image
    //    - followed by the user's text
    // Result looks like:
    //   "<__image__>\n<__image__>\nWhat are the differences between these?"
    std::string marker = mtmd_default_marker();
    std::string content = "";
    for (int i = 0; i < n_images; i++)
        content += marker + "\n";
    if (user_text && user_text[0] != '\0')
    {
        content += std::string(user_text);
    }

    // 4. Add current user message to history
    ChatMessage user_msg;
    user_msg.role = "user";
    user_msg.content = content;
    messages.push_back(user_msg);

    // 5. Format full prompt using model's chat template
    std::string sys = system_prompt ? std::string(system_prompt) : "";
    std::string prompt = format_chat_prompt(bridge->model, sys, messages, true);

    // 6. Tokenize with mtmd (handles image marker replacement)
    mtmd_input_text input_text;
    input_text.text = prompt.c_str();
    input_text.add_special = !bridge->has_eval;
    input_text.parse_special = true;

    std::vector<const mtmd_bitmap *> bitmaps_const;
    for (auto *b : bitmaps_raw)
        bitmaps_const.push_back(b);

    mtmd_input_chunks *chunks = mtmd_input_chunks_init();
    int32_t res = mtmd_tokenize(
        bridge->mtmd_ctx, chunks,
        &input_text,
        bitmaps_const.data(), (size_t)n_images);

    // Free bitmaps — no longer needed after tokenize
    for (auto *b : bitmaps_raw)
        mtmd_bitmap_free(b);

    if (res != 0)
    {
        mtmd_input_chunks_free(chunks);
        return false;
    }

    // 7. Evaluate all chunks (text + image embeddings) into KV cache
    llama_pos new_n_past = 0;
    res = mtmd_helper_eval_chunks(
        bridge->mtmd_ctx, bridge->ctx,
        chunks,
        bridge->n_past,
        0,    // seq_id
        512,  // n_batch
        true, // logits_last
        &new_n_past);

    mtmd_input_chunks_free(chunks);
    if (res != 0)
        return false;

    bridge->n_past = new_n_past;
    bridge->has_eval = true;

    // 8. Generate response tokens
    llama_sampler *sampler = make_sampler(
        bridge->model, temperature, top_p, repeat_penalty);
    bool ok = generate_tokens(bridge, sampler, max_tokens, callback, user_data);
    llama_sampler_free(sampler);
    return ok;
}

// ─── Context management ───────────────────────────────────────────────────────

LLAMA_EXPORT void llama_bridge_reset_context(LlamaBridgeContext *bridge)
{
    if (!bridge || !bridge->ctx)
        return;
    llama_memory_t mem = llama_get_memory(bridge->ctx);
    llama_memory_clear(mem, true);
    bridge->n_past = 0;
    bridge->has_eval = false;
}

LLAMA_EXPORT void llama_bridge_free(LlamaBridgeContext *bridge)
{
    if (!bridge)
        return;
    if (bridge->mtmd_ctx)
        mtmd_free(bridge->mtmd_ctx);
    if (bridge->ctx)
        llama_free(bridge->ctx);
    if (bridge->model)
        llama_free_model(bridge->model);
    delete bridge;
}

LLAMA_EXPORT int llama_bridge_get_context_used(LlamaBridgeContext *bridge)
{
    return (int)bridge->n_past;
}

LLAMA_EXPORT int llama_bridge_get_context_size(LlamaBridgeContext *bridge)
{
    return bridge->n_ctx;
}

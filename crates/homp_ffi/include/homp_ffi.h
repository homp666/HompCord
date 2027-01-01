#ifndef HOMP_FFI_H
#define HOMP_FFI_H

#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Frees any UTF-8 JSON string returned by homp_* functions.
 * Passing NULL is a safe no-op.
 */
void homp_string_free(char *ptr);
char *homp_call(const char *request);
void homp_replay_frame(const uint8_t *data, uint32_t width, uint32_t height, size_t stride, size_t len);
uint64_t homp_watch_frame(uint64_t last, uint8_t *output, size_t capacity, uint32_t *width, uint32_t *height);

/**
 * Initialize the Rust runtime, plugin system, and identity configuration.
 * All arguments are optional UTF-8 C strings (NULL allowed except data_dir/cache_dir recommended).
 * Returns JSON: { ok, version, plugins_count, build_number } or { error }.
 */
char *homp_init(const char *data_dir,
                const char *cache_dir,
                const char *languages_json,
                const char *timezone);

/**
 * Update browser-shaped language list and IANA timezone before login/connect.
 */
char *homp_set_identity(const char *languages_json, const char *timezone);

/**
 * Fetch the latest Discord web client build number from discord.com/app.
 */
char *homp_fetch_client_build_number(void);

/**
 * Returns the HompCord core version string JSON: { version, rust_target }.
 */
char *homp_get_version(void);

/**
 * Returns a SHA-256 8-hex-char tag for a token (safe for diagnostics, never logs the token).
 */
char *homp_token_tag(const char *token);

/**
 * Returns the audited login-handoff.js adapted for WKWebView with per-session
 * ASCII alphanumeric capability prefix and reply callback name.
 */
char *homp_login_handoff_js(const char *capability,
                            const char *answer_fn,
                            uint32_t max_request);

/**
 * Proxies a single login-page request through discord::http::page_request.
 * Strips tokens from non-login answers via PageAnswer::for_page.
 * Returns JSON:
 *   { status: "held", token, locale, required_actions }
 *   { status: "answer", answer: { status, statusText, headers, body, base64 } }
 *   { status: "error", error }
 */
char *homp_login_page_request(const char *req_json);

/**
 * Start the offline demo mode (simulated Discord routed through the same event queue).
 */
char *homp_start_demo(void);

/**
 * Start a live Discord session with token and initial status ("online", "idle", "dnd", "invisible").
 */
char *homp_start_session(const char *token, const char *status);

/**
 * Stop the active session (gateway or demo) without logging out remotely.
 */
char *homp_stop_session(void);

/**
 * Log out the active session on Discord (POST /auth/logout) and stop the gateway.
 */
char *homp_logout(void);

/**
 * Poll the next event JSON from the Rust event queue.
 * Blocks up to timeout_ms milliseconds. Returns NULL on timeout.
 */
char *homp_poll_event(uint32_t timeout_ms);

/**
 * Update presence over the gateway (or demo).
 */
char *homp_send_gateway_presence(const char *status,
                                 const char *custom_text,
                                 const char *custom_emoji);

/**
 * Send a guild/channel subscription frame (op 37) to request member updates/typing.
 */
char *homp_subscribe_guild(const char *guild_id, const char *channel_id);

/**
 * Fetch messages for a channel (newest first). before_id may be NULL/empty.
 */
char *homp_fetch_messages(const char *channel_id,
                          const char *before_id,
                          uint8_t limit);

/**
 * Send a message (runs homp_plugins before_send hooks first).
 * payload_json: { channel_id, content, reply_to_message_id?, reply_to_guild_id?, reply_mention?, tts?, flags?, attachment_paths?: [{ path, filename, description? }] }
 */
char *homp_send_message(const char *payload_json);

/**
 * Edit an existing message (runs homp_plugins before_edit hooks first).
 */
char *homp_edit_message(const char *channel_id,
                        const char *message_id,
                        const char *content);

/**
 * Delete a message.
 */
char *homp_delete_message(const char *channel_id, const char *message_id);

/**
 * Add or remove a reaction emoji.
 * emoji_json: { id?: "...", name: "...", animated?: false }
 */
char *homp_toggle_reaction(const char *channel_id,
                           const char *message_id,
                           const char *emoji_json,
                           bool add);

/**
 * Trigger typing indicator (respects SilentTyping plugin).
 */
char *homp_trigger_typing(const char *channel_id);

/**
 * Ask plugins whether a new reply to author_id in channel_id should ping them.
 */
bool homp_should_reply_mention(const char *channel_id, const char *author_id);

/**
 * Fetch a user profile (guild_id optional).
 */
char *homp_account_page(uint32_t page);
char *homp_fetch_user_profile(const char *user_id, const char *guild_id);

/**
 * Open or fetch a DM channel with user_id.
 */
char *homp_open_dm(const char *user_id);

/**
 * Fetch pinned messages in a channel.
 */
char *homp_fetch_pins(const char *channel_id);

/**
 * Pin or unpin a message.
 */
char *homp_set_pinned(const char *channel_id,
                      const char *message_id,
                      bool pinned);

/**
 * Acknowledge (mark read) up to message_id in channel_id.
 */
char *homp_ack_message(const char *channel_id, const char *message_id);

/**
 * Search messages in a guild/channel or across DMs (when guild_id is NULL/empty).
 */
char *homp_search_messages(const char *guild_id,
                           const char *channel_id,
                           const char *query);

/**
 * Fetch bytes over HTTPS only using plain_client() (no token, https-only redirects).
 * Returns JSON: { ok: true, content_type, data_base64 } or { error }.
 */
char *homp_fetch_bytes(const char *url, uint32_t max_bytes);

/**
 * List all 32 built-in HompPlugins plugins, their enabled state, crash state, and declarative settings.
 */
char *homp_plugins_list(void);

/**
 * Enable or disable a plugin by ID and persist configuration.
 */
char *homp_plugin_set_enabled(const char *plugin_id, bool enabled);

/**
 * Update a plugin setting value (JSON-encoded bool, number, or string) and persist.
 */
char *homp_plugin_set_setting(const char *plugin_id,
                              const char *key,
                              const char *value_json);

/**
 * List plugin context-menu actions for a message JSON object.
 */
char *homp_plugin_message_actions(const char *msg_json);

/**
 * Execute a plugin message action. Returns { outcome, message }.
 */
char *homp_plugin_run_message_action(const char *plugin_id,
                                     const char *action_id,
                                     const char *msg_json);

/**
 * Get current persisted theme configuration.
 */
char *homp_theme_get_config(void);

/**
 * Load, fetch (HTTPS, 2 MB max, up to 12 @imports depth 3), or read local CSS theme source,
 * translate with homp_plugins::theme::translate_for, and persist config.
 */
char *homp_theme_apply_source(const char *source, const char *base);

/**
 * Translate raw CSS + QuickCSS for base ("dark", "ash", "onyx") and persist config.
 */
char *homp_theme_apply_css(const char *css,
                           const char *base,
                           const char *quick_css,
                           const char *source);

/**
 * Save a local .css theme file inside the app's protected themes directory.
 */
char *homp_theme_save_local(const char *filename, const char *css);

/**
 * List local .css theme files in the app's themes directory.
 */
char *homp_theme_list_local(void);

/**
 * Delete a local .css theme file from the app's themes directory.
 */
char *homp_theme_delete_local(const char *filename);

#ifdef __cplusplus
}
#endif

#endif /* HOMP_FFI_H */

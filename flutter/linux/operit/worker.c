#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <math.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include "quickjs.h"
#include "bootstrap.h"

int enter_sandbox(void);

enum { INVALID = 2, MODULE = 3, REJECTED = 4, TIMEOUT = 5, OUTPUT_LIMIT = 6, ISOLATION = 7, CONFIGURATION = 8, SETTINGS_LIMIT = 9 };
enum {
    MAX_INPUT_FRAME = 768 << 10, MAX_OUTPUT = 24 << 10, MAX_TIMERS = 256,
    MAX_HOOK_FRAME = 6 << 20, MAX_HOOK_OUTPUT = 4 << 20, MAX_MENU_OUTPUT = 96 << 10,
    MAX_SETTINGS_OUTPUT = 96 << 10,
    MAX_TS_SOURCE = 96 << 10, MAX_TS_FILENAME = 1024, MAX_TS_OUTPUT = 1 << 20,
    MAX_TS_COMPILER = 4 << 20, MAX_TS_ADAPTER = 64 << 10
};

typedef struct {
    int64_t due;
    JSValue resolve;
} Timer;

typedef struct {
    int64_t deadline;
    Timer timers[MAX_TIMERS];
    size_t count;
} Clock;

// Newline-delimited JSON. Only the selected archive can answer module requests.
static char *read_frame(size_t limit, size_t *length) {
    char *data = malloc(limit + 1);
    if (!data) return NULL;
    *length = 0;
    while (*length < limit) {
        size_t space = limit - *length;
        ssize_t n = read(STDIN_FILENO, data + *length, space);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) break;
        *length += (size_t)n;
        // One request is outstanding at a time.
        if (data[*length - 1] == '\n') {
            data[--*length] = 0;
            return data;
        }
    }
    free(data);
    return NULL;
}

static int send_bytes(const char *data, size_t length) {
    while (length) {
        ssize_t n = write(STDOUT_FILENO, data, length);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return -1;
        data += n;
        length -= (size_t)n;
    }
    return 0;
}

static JSValue read_module(JSContext *ctx, JSValueConst self, int argc, JSValueConst *argv) {
    if (argc != 1 || !JS_IsString(argv[0])) return JS_NULL;
    JSValue quoted = JS_JSONStringify(ctx, argv[0], JS_UNDEFINED, JS_UNDEFINED);
    size_t length = 0;
    const char *path = JS_ToCStringLen(ctx, &length, quoted);
    int failed = !path || length > 3072 || send_bytes("M", 1) ||
                 send_bytes(path, length) || send_bytes("\n", 1);
    JS_FreeCString(ctx, path);
    JS_FreeValue(ctx, quoted);
    if (failed) return JS_ThrowInternalError(ctx, "Module unavailable");
    char *data = read_frame(600 << 10, &length);
    if (!data) return JS_ThrowInternalError(ctx, "Module unavailable");
    JSValue source = JS_ParseJSON(ctx, data, length, "<module>");
    free(data);
    return source;
}

static int64_t now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static int interrupted(JSRuntime *rt, void *opaque) {
    return now_ms() >= ((Clock *)opaque)->deadline;
}

static JSValue sleep_seconds(JSContext *ctx, JSValueConst self, int argc, JSValueConst *argv) {
    Clock *clock = JS_GetContextOpaque(ctx);
    double seconds;
    if (!argc || JS_ToFloat64(ctx, &seconds, argv[0]) || !isfinite(seconds) ||
        seconds < 0 || clock->count >= MAX_TIMERS)
        return JS_ThrowRangeError(ctx, "Invalid delay");
    JSValue callbacks[2];
    JSValue task = JS_NewPromiseCapability(ctx, callbacks);
    if (!JS_IsException(task)) {
        JS_FreeValue(ctx, callbacks[1]);
        clock->timers[clock->count++] = (Timer){
            .due = now_ms() + (int64_t)(fmin(seconds, 2) * 1000), .resolve = callbacks[0],
        };
    }
    return task;
}

static int await_result(JSContext *ctx, JSRuntime *rt, Clock *clock, JSValue task,
                        size_t output_limit, int writable_tool) {
    while (JS_PromiseState(ctx, task) == JS_PROMISE_PENDING) {
        if (interrupted(rt, clock)) return TIMEOUT;
        if (JS_IsJobPending(rt)) {
            JSContext *job;
            if (JS_ExecutePendingJob(rt, &job) < 0) return INVALID;
            continue;
        }
        int64_t now = now_ms(), wake = clock->deadline;
        for (size_t i = 0; i < clock->count;) {
            Timer timer = clock->timers[i];
            if (timer.due > now) {
                if (timer.due < wake) wake = timer.due;
                ++i;
                continue;
            }
            clock->timers[i] = clock->timers[--clock->count];
            JSValue result = JS_Call(ctx, timer.resolve, JS_UNDEFINED, 0, NULL);
            JS_FreeValue(ctx, timer.resolve);
            if (JS_IsException(result)) return INVALID;
            JS_FreeValue(ctx, result);
        }
        if (!JS_IsJobPending(rt) && wake > now) {
            int64_t wait = wake - now;
            struct timespec ts = {.tv_sec = wait / 1000, .tv_nsec = (wait % 1000) * 1000000};
            nanosleep(&ts, NULL);
        }
    }
    if (interrupted(rt, clock)) return TIMEOUT;
    if (JS_PromiseState(ctx, task) != JS_PROMISE_FULFILLED) return INVALID;
    JSValue value = JS_PromiseResult(ctx, task);
    size_t size = 0;
    const char *output = JS_ToCStringLen(ctx, &size, value);
    if (!output || !size) return INVALID;
    switch (output[0]) {
        case 'm': return MODULE;
        case 'e': return REJECTED;
        case 'u': return CONFIGURATION;
        case 'v': case 'w': break;
        default: return INVALID;
    }
    const char *value_json = output + 1;
    size_t value_size = size - 1;
    size_t settings_size = 0;
    if (output[0] == 'w') {
        if (!writable_tool) return INVALID;
        const char *separator = memchr(value_json, '\n', value_size);
        if (!separator || separator == value_json) return INVALID;
        settings_size = (size_t)(separator - value_json);
        if (settings_size > MAX_SETTINGS_OUTPUT) return SETTINGS_LIMIT;
        value_json = separator + 1;
        value_size -= settings_size + 1;
    }
    if (value_size > output_limit) return OUTPUT_LIMIT;
    // Bind settings to the successful result while preserving the tool output limit.
    if (settings_size && (send_bytes("W", 1) || send_bytes(output + 1, settings_size) ||
                          send_bytes("\n", 1))) return INVALID;
    if (send_bytes("V", 1) || send_bytes(value_json, value_size) ||
        send_bytes("\n", 1)) return INVALID;
    return 0;
}

typedef struct {
    char *data;
    size_t size;
} CompilerAsset;

static int open_compiler_directory(void) {
    const char directory[] = "operit_compiler";
    char path[PATH_MAX];
    ssize_t size = readlink("/proc/self/exe", path, sizeof(path) - 1);
    if (size < 0 || (size_t)size >= sizeof(path) - 1) return -1;
    path[size] = '\0';
    char *separator = strrchr(path, '/');
    if (!separator) return -1;
    char *name = separator + 1;
    if (sizeof(path) - (size_t)(name - path) < sizeof(directory)) return -1;
    memcpy(name, directory, sizeof(directory));
    return open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW);
}

static CompilerAsset read_compiler_asset(int directory, const char *name, size_t limit) {
    int fd = openat(directory, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
    if (fd < 0) return (CompilerAsset){0};
    struct stat info;
    char *data = NULL;
    if (fstat(fd, &info) || !S_ISREG(info.st_mode) || info.st_size <= 0 ||
        (uintmax_t)info.st_size > limit) goto fail;
    size_t size = (size_t)info.st_size;
    data = malloc(size + 1);
    if (!data) goto fail;
    for (size_t received = 0; received < size;) {
        ssize_t count = read(fd, data + received, size - received);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) goto fail;
        received += (size_t)count;
    }
    close(fd);
    data[size] = '\0';
    return (CompilerAsset){.data = data, .size = size};

fail:
    close(fd);
    free(data);
    return (CompilerAsset){0};
}

static int bounded_utf8(JSContext *ctx, JSValueConst value, size_t limit, int filename) {
    if (!JS_IsString(value)) return 0;
    size_t size;
    const char *text = JS_ToCStringLen(ctx, &size, value);
    if (!text) return 0;
    int valid = size <= limit && (!filename || (size && !memchr(text, '\0', size)));
    // QuickJS encodes unmatched surrogate code units as three bytes.
    const unsigned char *bytes = (const unsigned char *)text;
    for (size_t i = 1; valid && i < size; ++i) {
        if (bytes[i - 1] == 0xed && bytes[i] >= 0xa0 && bytes[i] <= 0xbf) valid = 0;
    }
    JS_FreeCString(ctx, text);
    return valid;
}

static int valid_transpile_request(JSContext *ctx, JSValueConst request) {
    if (!JS_IsObject(request) || JS_IsArray(ctx, request)) return 0;
    JSValue filename = JS_GetPropertyStr(ctx, request, "fileName");
    JSValue source = JS_GetPropertyStr(ctx, request, "source");
    JSValue inspect = JS_GetPropertyStr(ctx, request, "inspectOnly");
    int valid = bounded_utf8(ctx, filename, MAX_TS_FILENAME, 1) &&
                bounded_utf8(ctx, source, MAX_TS_SOURCE, 0) &&
                (JS_IsUndefined(inspect) || JS_IsBool(inspect));
    JS_FreeValue(ctx, inspect);
    JS_FreeValue(ctx, source);
    JS_FreeValue(ctx, filename);
    return valid;
}

static int send_transpile_result(JSContext *ctx, JSValueConst result) {
    if (!JS_IsString(result)) return INVALID;
    size_t size;
    const char *output = JS_ToCStringLen(ctx, &size, result);
    int status = INVALID;
    if (output && size > MAX_TS_OUTPUT) {
        status = OUTPUT_LIMIT;
    } else if (output && size && !memchr(output, '\n', size) &&
               !send_bytes("V", 1) && !send_bytes(output, size) && !send_bytes("\n", 1)) {
        status = 0;
    }
    JS_FreeCString(ctx, output);
    return status;
}

static int compile_request(JSContext *ctx, Clock *clock, JSValueConst request,
                           CompilerAsset compiler, CompilerAsset adapter) {
    JSRuntime *rt = JS_GetRuntime(ctx);
    JSValue loaded = JS_Eval(ctx, compiler.data, compiler.size, "<typescript>", JS_EVAL_TYPE_GLOBAL);
    if (JS_IsException(loaded)) return CONFIGURATION;
    JS_FreeValue(ctx, loaded);
    if (interrupted(rt, clock)) return TIMEOUT;
    JSValue compile = JS_Eval(ctx, adapter.data, adapter.size, "<transpile>", JS_EVAL_TYPE_GLOBAL);
    if (!JS_IsFunction(ctx, compile)) {
        JS_FreeValue(ctx, compile);
        return CONFIGURATION;
    }
    JSValue result = JS_Call(ctx, compile, JS_UNDEFINED, 1, &request);
    int status = interrupted(rt, clock) ? TIMEOUT : send_transpile_result(ctx, result);
    JS_FreeValue(ctx, result);
    JS_FreeValue(ctx, compile);
    return status;
}

static int run_transpile(CompilerAsset compiler, CompilerAsset adapter) {
    if (enter_sandbox()) return ISOLATION;
    size_t size;
    char *input = read_frame(MAX_INPUT_FRAME, &size);
    if (!input) return INVALID;
    if (memchr(input, '\n', size)) {
        free(input);
        return INVALID;
    }
    Clock clock = {.deadline = now_ms() + 1500};
    JSRuntime *rt = JS_NewRuntime();
    JSContext *ctx = NULL;
    if (rt) {
        JS_SetMemoryLimit(rt, 48u << 20);
        JS_SetMaxStackSize(rt, 256u << 10);
        JS_SetInterruptHandler(rt, interrupted, &clock);
        ctx = JS_NewContext(rt);
    }
    int status = INVALID;
    JSValue request = ctx ? JS_ParseJSON(ctx, input, size, "<request>") : JS_UNDEFINED;
    free(input);
    if (ctx) {
        if (valid_transpile_request(ctx, request) && !interrupted(rt, &clock))
            status = compile_request(ctx, &clock, request, compiler, adapter);
        if (status && interrupted(rt, &clock)) status = TIMEOUT;
        JS_FreeValue(ctx, request);
        JS_FreeContext(ctx);
    }
    if (rt) JS_FreeRuntime(rt);
    return status;
}

static int transpile(void) {
    // Resolve both bundled assets before entering seccomp and reading stdin.
    int directory = open_compiler_directory();
    if (directory < 0) return CONFIGURATION;
    CompilerAsset compiler = read_compiler_asset(directory, "typescript.min.js", MAX_TS_COMPILER);
    CompilerAsset adapter = read_compiler_asset(directory, "transpile.js", MAX_TS_ADAPTER);
    close(directory);
    int status = compiler.data && adapter.data ? run_transpile(compiler, adapter) : CONFIGURATION;
    free(compiler.data);
    free(adapter.data);
    return status;
}

int main(int argc, char **argv) {
    if (argc == 2 && !strcmp(argv[1], "--transpile-ts")) return transpile();
    int is_prompt = argc == 2 && (!strcmp(argv[1], "--discover-finalize") ||
                                !strcmp(argv[1], "--run-finalize") ||
                                !strcmp(argv[1], "--discover-compose") ||
                                !strcmp(argv[1], "--run-compose") ||
                                !strcmp(argv[1], "--discover-tool-compose") ||
                                !strcmp(argv[1], "--run-tool-compose") ||
                                !strcmp(argv[1], "--discover-history") ||
                                !strcmp(argv[1], "--run-history") ||
                                !strcmp(argv[1], "--discover-estimate-history") ||
                                !strcmp(argv[1], "--run-estimate-history") ||
                                !strcmp(argv[1], "--discover-estimate-finalize") ||
                                !strcmp(argv[1], "--run-estimate-finalize") ||
                                !strcmp(argv[1], "--discover-input") ||
                                !strcmp(argv[1], "--run-input") ||
                                !strcmp(argv[1], "--discover-summary") ||
                                !strcmp(argv[1], "--run-summary") ||
                                !strcmp(argv[1], "--discover-tool-lifecycle") ||
                                !strcmp(argv[1], "--run-tool-lifecycle"));
    int is_menu = argc == 2 && (!strcmp(argv[1], "--discover-input-menu") ||
                              !strcmp(argv[1], "--create-input-menu") ||
                              !strcmp(argv[1], "--toggle-input-menu"));
    int is_hook = is_prompt || is_menu;
    int writable_tool = argc == 2 && !strcmp(argv[1], "--tool-with-settings");
    if (argc != 1 && !is_hook && !writable_tool) return INVALID;
    if (enter_sandbox()) return ISOLATION;
    size_t n;
    // The hook event is sent with its script, entry path and configuration.
    char *input = read_frame(is_prompt ? MAX_HOOK_FRAME : MAX_INPUT_FRAME, &n);
    if (!input) return INVALID;
    Clock clock = {.deadline = now_ms() + 1500};
    JSRuntime *rt = JS_NewRuntime();
    if (!rt) return INVALID;
    JS_SetMemoryLimit(rt, 16u << 20);
    JS_SetMaxStackSize(rt, 256u << 10);
    JS_SetInterruptHandler(rt, interrupted, &clock);
    JSContext *ctx = JS_NewContext(rt);
    if (!ctx) return INVALID;
    JS_SetContextOpaque(ctx, &clock);
    JSValue args[] = {JS_ParseJSON(ctx, input, n, "<request>"),
                      is_hook ? JS_UNDEFINED : JS_NewCFunction(ctx, sleep_seconds, "sleep", 1),
                      JS_NewCFunction(ctx, read_module, "readModule", 1),
                      JS_NewString(ctx, argc == 2 ? argv[1] : "tool")};
    free(input);
    if (JS_IsException(args[0]) || JS_IsException(args[1]) ||
        JS_IsException(args[2]) || JS_IsException(args[3])) return INVALID;
    JSValue dispatch = JS_Eval(ctx, bootstrap, sizeof(bootstrap) - 1, "<trial>", JS_EVAL_TYPE_GLOBAL);
    if (JS_IsException(dispatch)) return INVALID;
    JSValue task = JS_Call(ctx, dispatch, JS_UNDEFINED, 4, args);
    if (interrupted(rt, &clock)) return TIMEOUT;
    if (JS_IsException(task)) return INVALID;
    size_t output_limit = is_prompt ? MAX_HOOK_OUTPUT : (is_menu ? MAX_MENU_OUTPUT : MAX_OUTPUT);
    return await_result(ctx, rt, &clock, task, output_limit, writable_tool);
}

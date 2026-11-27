#include <errno.h>
#include <math.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>
#include "quickjs.h"
#include "bootstrap.h"

int enter_sandbox(void);

enum { INVALID = 2, MODULE = 3, REJECTED = 4, TIMEOUT = 5, OUTPUT_LIMIT = 6, ISOLATION = 7, CONFIGURATION = 8 };
enum {
    MAX_INPUT = 768 << 10, MAX_OUTPUT = 24 << 10, MAX_TIMERS = 256,
    MAX_HOOK_FRAME = 6 << 20, MAX_HOOK_OUTPUT = 4 << 20, MAX_MENU_OUTPUT = 96 << 10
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
                        size_t output_limit) {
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
        case 'v': break;
        default: return INVALID;
    }
    if (size - 1 > output_limit) return OUTPUT_LIMIT;
    if (send_bytes("V", 1) || send_bytes(output + 1, size - 1) ||
        send_bytes("\n", 1)) return INVALID;
    return 0;
}

int main(int argc, char **argv) {
    int is_prompt = argc == 2 && (!strcmp(argv[1], "--discover-finalize") ||
                                !strcmp(argv[1], "--run-finalize"));
    int is_menu = argc == 2 && (!strcmp(argv[1], "--discover-input-menu") ||
                              !strcmp(argv[1], "--create-input-menu") ||
                              !strcmp(argv[1], "--toggle-input-menu"));
    int is_hook = is_prompt || is_menu;
    if (argc != 1 && !is_hook) return INVALID;
    if (enter_sandbox()) return ISOLATION;
    size_t n;
    // The hook event is sent with its script, entry path and configuration.
    char *input = read_frame(is_prompt ? MAX_HOOK_FRAME : MAX_INPUT, &n);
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
                      JS_NewString(ctx, is_hook ? argv[1] : "tool")};
    free(input);
    if (JS_IsException(args[0]) || JS_IsException(args[1]) ||
        JS_IsException(args[2]) || JS_IsException(args[3])) return INVALID;
    JSValue dispatch = JS_Eval(ctx, bootstrap, sizeof(bootstrap) - 1, "<trial>", JS_EVAL_TYPE_GLOBAL);
    if (JS_IsException(dispatch)) return INVALID;
    JSValue task = JS_Call(ctx, dispatch, JS_UNDEFINED, 4, args);
    if (interrupted(rt, &clock)) return TIMEOUT;
    if (JS_IsException(task)) return INVALID;
    size_t output_limit = is_prompt ? MAX_HOOK_OUTPUT : (is_menu ? MAX_MENU_OUTPUT : MAX_OUTPUT);
    return await_result(ctx, rt, &clock, task, output_limit);
}

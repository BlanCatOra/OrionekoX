/* Public C API 20 from microsoft/onnxruntime v1.20.0, under the MIT license. */
#include "onnxruntime_c_api.h"
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/statvfs.h>
#include <unistd.h>

#define OX_EXPORT __attribute__((visibility("default")))
#define WIDTH 512
#define MAX_TOKENS 512

static pthread_once_t initialized = PTHREAD_ONCE_INIT;
static const OrtApi* ort;
static const char* version;

static void load_runtime(void) {
#ifdef __ANDROID__
    void* library = dlopen("libonnxruntime.so", RTLD_NOW | RTLD_LOCAL);
#else
    void* library = dlopen("libonnxruntime.so.1", RTLD_NOW | RTLD_LOCAL);
    if (!library) library = dlopen("libonnxruntime.so", RTLD_NOW | RTLD_LOCAL);
#endif
    if (!library) return;
    const OrtApiBase* (*get_base)(void) = (const OrtApiBase* (*)(void))dlsym(library, "OrtGetApiBase");
    const OrtApiBase* base = get_base ? get_base() : NULL;
    ort = base ? base->GetApi(ORT_API_VERSION) : NULL;
    if (ort) version = base->GetVersionString();
    else dlclose(library);
}

OX_EXPORT const char* ox_embedding_runtime(void) {
    pthread_once(&initialized, load_runtime);
    return version;
}

OX_EXPORT int64_t ox_embedding_free_space(const char* path) {
    struct statvfs fs;
    if (statvfs(path, &fs) != 0) return -1;
    return (int64_t)fs.f_bavail * fs.f_frsize;
}

OX_EXPORT int ox_embedding_sync_path(const char* path) {
    int fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) return errno;
    int status;
    do {
        status = fsync(fd);
    } while (status != 0 && errno == EINTR);
    int error = status == 0 ? 0 : errno;
    close(fd);
    return error;
}

typedef struct {
    OrtEnv* env;
    OrtSession* session;
    OrtMemoryInfo* memory;
} EmbeddingSession;

OX_EXPORT void ox_embedding_close(void* data) {
    EmbeddingSession* model = data;
    if (!model) return;
    if (model->session) ort->ReleaseSession(model->session);
    if (model->memory) ort->ReleaseMemoryInfo(model->memory);
    if (model->env) ort->ReleaseEnv(model->env);
    free(model);
}

static int failed(OrtStatus* status, char* error, size_t capacity) {
    if (!status) return 0;
    snprintf(error, capacity, "%s", ort->GetErrorMessage(status));
    ort->ReleaseStatus(status);
    return 1;
}

static void* open_session(const char* path, const void* graph, size_t graph_size,
                          char* error, size_t capacity) {
    if (!ox_embedding_runtime()) {
        snprintf(error, capacity, "ONNX Runtime CPU (C API 20+) is unavailable");
        return NULL;
    }
    EmbeddingSession* model = calloc(1, sizeof(*model));
    if (!model) {
        snprintf(error, capacity, "Out of memory");
        return NULL;
    }
    OrtSessionOptions* options = NULL;
    if (failed(ort->CreateEnv(ORT_LOGGING_LEVEL_ERROR, "ox-memory", &model->env), error, capacity) ||
        failed(ort->CreateSessionOptions(&options), error, capacity) ||
        failed(ort->SetIntraOpNumThreads(options, 2), error, capacity) ||
        failed(ort->SetInterOpNumThreads(options, 1), error, capacity)) goto fail;

    if (graph) {
        size_t inputs = 0;
        if (failed(ort->AddSessionConfigEntry(options, "session.load_model_format", "ONNX"), error, capacity) ||
            failed(ort->CreateSessionFromArray(model->env, graph, graph_size, options, &model->session), error, capacity) ||
            failed(ort->SessionGetInputCount(model->session, &inputs), error, capacity)) goto fail;
        if (inputs != 3) {
            snprintf(error, capacity, "Expected three BGE inputs");
            goto fail;
        }
    } else if (failed(ort->CreateSession(model->env, path, options, &model->session), error, capacity)) {
        goto fail;
    }
    if (failed(ort->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &model->memory), error, capacity)) goto fail;
    ort->ReleaseSessionOptions(options);
    return model;

fail:
    if (options) ort->ReleaseSessionOptions(options);
    ox_embedding_close(model);
    return NULL;
}

OX_EXPORT void* ox_embedding_open(const char* path, char* error, size_t capacity) {
    return open_session(path, NULL, 0, error, capacity);
}

OX_EXPORT void* ox_embedding_open_bytes(const uint8_t* graph, size_t size, char* error, size_t capacity) {
    return open_session(NULL, graph, size, error, capacity);
}

OX_EXPORT int ox_embedding_run(EmbeddingSession* model, int64_t* ids, size_t count,
                               float* vector, char* error, size_t capacity) {
    if (!model || !count || count > MAX_TOKENS) {
        snprintf(error, capacity, "Invalid input length");
        return 0;
    }
    const int64_t shape[] = {1, (int64_t)count};
    int64_t mask[MAX_TOKENS], types[MAX_TOKENS] = {0};
    for (size_t i = 0; i < count; ++i) mask[i] = 1;
    int64_t* data[] = {ids, mask, types};
    const char* names[] = {"input_ids", "attention_mask", "token_type_ids"};
    const char* output_name = "sentence_embedding";
    OrtValue* inputs[3] = {NULL, NULL, NULL};
    OrtValue* output = NULL;
    OrtTensorTypeAndShapeInfo* info = NULL;
    size_t dimensions = 0;
    int64_t sizes[2] = {0, 0};
    ONNXTensorElementDataType element;
    void* values = NULL;
    int ok = 0;
    for (int i = 0; i < 3; ++i) {
        if (failed(ort->CreateTensorWithDataAsOrtValue(model->memory, data[i], count * sizeof(*ids),
                    shape, 2, ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64, &inputs[i]), error, capacity)) goto done;
    }
    if (failed(ort->Run(model->session, NULL, names, (const OrtValue* const*)inputs, 3,
                        &output_name, 1, &output), error, capacity) ||
        failed(ort->GetTensorTypeAndShape(output, &info), error, capacity) ||
        failed(ort->GetTensorElementType(info, &element), error, capacity) ||
        failed(ort->GetDimensionsCount(info, &dimensions), error, capacity)) goto done;
    if (element != ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT || dimensions != 2 ||
        failed(ort->GetDimensions(info, sizes, 2), error, capacity) ||
        sizes[0] != 1 || sizes[1] != WIDTH) {
        snprintf(error, capacity, "Expected a float32[1,512] sentence_embedding");
        goto done;
    }
    if (failed(ort->GetTensorMutableData(output, &values), error, capacity)) goto done;
    memcpy(vector, values, sizeof(float) * WIDTH);
    ok = 1;
done:
    if (info) ort->ReleaseTensorTypeAndShapeInfo(info);
    if (output) ort->ReleaseValue(output);
    for (int i = 0; i < 3; ++i) if (inputs[i]) ort->ReleaseValue(inputs[i]);
    return ok;
}

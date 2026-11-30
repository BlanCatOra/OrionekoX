/* Public C API 20 from microsoft/onnxruntime v1.20.0, under the MIT license. */
#include "onnxruntime_c_api.h"
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/statvfs.h>
#include <unistd.h>

#define OX_EXPORT __attribute__((visibility("default")))
#define BGE_WIDTH 512
#define GRANITE_WIDTH 384
#define MAX_TOKENS 512
#define SIGLIP2_WIDTH 768
#define SIGLIP2_TOKENS 64
#define SIGLIP2_VOCAB_SIZE 256000
#define SIGLIP2_IMAGE_SIZE 224
#define SIGLIP2_PIXEL_COUNT (3 * SIGLIP2_IMAGE_SIZE * SIGLIP2_IMAGE_SIZE)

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

typedef enum {
    EMBEDDING_BGE,
    EMBEDDING_GRANITE,
    EMBEDDING_SIGLIP2_TEXT,
    EMBEDDING_SIGLIP2_IMAGE,
} EmbeddingKind;

typedef struct {
    OrtEnv* env;
    OrtSession* session;
    OrtMemoryInfo* memory;
    EmbeddingKind kind;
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

typedef struct {
    const char* name;
    int64_t shape[4];
    size_t rank;
    ONNXTensorElementDataType type;
} Siglip2Tensor;

static const Siglip2Tensor siglip2_text = {
    "input_ids", {1, SIGLIP2_TOKENS}, 2, ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64,
};
static const Siglip2Tensor siglip2_image = {
    "pixel_values", {1, 3, SIGLIP2_IMAGE_SIZE, SIGLIP2_IMAGE_SIZE}, 4,
    ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT,
};
static const Siglip2Tensor siglip2_output = {
    "pooler_output", {1, SIGLIP2_WIDTH}, 2, ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT,
};

static const Siglip2Tensor* siglip2_input(EmbeddingKind kind) {
    switch (kind) {
        case EMBEDDING_SIGLIP2_TEXT: return &siglip2_text;
        case EMBEDDING_SIGLIP2_IMAGE: return &siglip2_image;
        default: return NULL;
    }
}

static int check_siglip2_shape(const OrtTensorTypeAndShapeInfo* info, const Siglip2Tensor* tensor,
                               int allow_dynamic, char* error, size_t capacity) {
    ONNXTensorElementDataType element;
    size_t rank;
    int64_t shape[4];
    if (info &&
        !failed(ort->GetTensorElementType(info, &element), error, capacity) &&
        !failed(ort->GetDimensionsCount(info, &rank), error, capacity) &&
        element == tensor->type && rank == tensor->rank &&
        !failed(ort->GetDimensions(info, shape, rank), error, capacity)) {
        size_t i = 0;
        while (i < rank &&
               (shape[i] == tensor->shape[i] || (allow_dynamic && shape[i] == -1))) ++i;
        if (i == rank) return 1;
    }
    snprintf(error, capacity, "%s has an unexpected tensor shape or type", tensor->name);
    return 0;
}

static int check_siglip2_tensor(OrtSession* session, OrtAllocator* allocator,
                                const Siglip2Tensor* tensor, int output, char* error,
                                size_t capacity) {
    const size_t index = output ? 1 : 0;
    char* name = NULL;
    OrtTypeInfo* type = NULL;
    const OrtTensorTypeAndShapeInfo* shape = NULL;
    int ok = 0;
    OrtStatus* status = output
        ? ort->SessionGetOutputName(session, index, allocator, &name)
        : ort->SessionGetInputName(session, index, allocator, &name);
    if (failed(status, error, capacity)) goto done;
    if (!name || strcmp(name, tensor->name) != 0) {
        snprintf(error, capacity, "Expected SigLIP 2 tensor %s", tensor->name);
        goto done;
    }
    status = output ? ort->SessionGetOutputTypeInfo(session, index, &type)
                    : ort->SessionGetInputTypeInfo(session, index, &type);
    if (failed(status, error, capacity) ||
        failed(ort->CastTypeInfoToTensorInfo(type, &shape), error, capacity)) goto done;
    ok = check_siglip2_shape(shape, tensor, 1, error, capacity);
done:
    if (type) ort->ReleaseTypeInfo(type);
    if (name) allocator->Free(allocator, name);
    return ok;
}

static int check_siglip2_graph(OrtSession* session, const Siglip2Tensor* input,
                               char* error, size_t capacity) {
    size_t inputs, outputs;
    OrtAllocator* allocator = NULL;
    if (failed(ort->SessionGetInputCount(session, &inputs), error, capacity) ||
        failed(ort->SessionGetOutputCount(session, &outputs), error, capacity) ||
        failed(ort->GetAllocatorWithDefaultOptions(&allocator), error, capacity)) return 0;
    if (inputs != 1 || outputs != 2) {
        snprintf(error, capacity, "Expected one input and two outputs in the SigLIP 2 model");
        return 0;
    }
    return check_siglip2_tensor(session, allocator, input, 0, error, capacity) &&
           check_siglip2_tensor(session, allocator, &siglip2_output, 1, error, capacity);
}

static void* open_session(const char* path, const void* graph, size_t graph_size, EmbeddingKind kind,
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
    model->kind = kind;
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
    if (kind == EMBEDDING_GRANITE) {
        size_t inputs = 0;
        if (failed(ort->SessionGetInputCount(model->session, &inputs), error, capacity)) goto fail;
        if (inputs != 2) {
            snprintf(error, capacity, "Expected two Granite inputs");
            goto fail;
        }
    }
    const Siglip2Tensor* input = siglip2_input(kind);
    if (input && !check_siglip2_graph(model->session, input, error, capacity)) goto fail;
    if (failed(ort->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &model->memory), error, capacity)) goto fail;
    ort->ReleaseSessionOptions(options);
    return model;

fail:
    if (options) ort->ReleaseSessionOptions(options);
    ox_embedding_close(model);
    return NULL;
}

OX_EXPORT void* ox_embedding_open(const char* path, char* error, size_t capacity) {
    return open_session(path, NULL, 0, EMBEDDING_BGE, error, capacity);
}

OX_EXPORT void* ox_embedding_open_bytes(const uint8_t* graph, size_t size, char* error, size_t capacity) {
    return open_session(NULL, graph, size, EMBEDDING_BGE, error, capacity);
}

OX_EXPORT void* ox_embedding_open_granite(const char* path, char* error, size_t capacity) {
    return open_session(path, NULL, 0, EMBEDDING_GRANITE, error, capacity);
}

OX_EXPORT void* ox_embedding_open_siglip2(const char* path, int image, char* error, size_t capacity) {
    const EmbeddingKind kind = image ? EMBEDDING_SIGLIP2_IMAGE : EMBEDDING_SIGLIP2_TEXT;
    return open_session(path, NULL, 0, kind, error, capacity);
}

static int normalize_embedding(const float* embedding, float* vector, size_t width) {
    double squared_norm = 0;
    for (size_t i = 0; i < width; ++i) {
        const double value = embedding[i];
        squared_norm += value * value;
    }
    if (!isfinite(squared_norm) || squared_norm <= 0) return 0;
    const double inverse_norm = 1 / sqrt(squared_norm);
    for (size_t i = 0; i < width; ++i) vector[i] = (float)(embedding[i] * inverse_norm);
    return 1;
}

OX_EXPORT int ox_embedding_run(EmbeddingSession* model, int64_t* ids, size_t count,
                               float* vector, char* error, size_t capacity) {
    if (!model || siglip2_input(model->kind) || !count || count > MAX_TOKENS) {
        snprintf(error, capacity, "Invalid input length");
        return 0;
    }
    const int64_t shape[] = {1, (int64_t)count};
    int64_t mask[MAX_TOKENS], types[MAX_TOKENS] = {0};
    for (size_t i = 0; i < count; ++i) mask[i] = 1;
    int64_t* data[] = {ids, mask, types};
    const char* names[] = {"input_ids", "attention_mask", "token_type_ids"};
    const int granite = model->kind == EMBEDDING_GRANITE;
    const int input_count = granite ? 2 : 3;
    const char* output_name = granite ? "last_hidden_state" : "sentence_embedding";
    const size_t output_rank = granite ? 3 : 2;
    const int width = granite ? GRANITE_WIDTH : BGE_WIDTH;
    OrtValue* inputs[3] = {NULL, NULL, NULL};
    OrtValue* output = NULL;
    OrtTensorTypeAndShapeInfo* info = NULL;
    size_t dimensions = 0;
    int64_t sizes[3] = {0, 0, 0};
    ONNXTensorElementDataType element;
    void* values = NULL;
    int ok = 0;
    for (int i = 0; i < input_count; ++i) {
        if (failed(ort->CreateTensorWithDataAsOrtValue(model->memory, data[i], count * sizeof(*ids),
                    shape, 2, ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64, &inputs[i]), error, capacity)) goto done;
    }
    if (failed(ort->Run(model->session, NULL, names, (const OrtValue* const*)inputs, input_count,
                        &output_name, 1, &output), error, capacity) ||
        failed(ort->GetTensorTypeAndShape(output, &info), error, capacity) ||
        failed(ort->GetTensorElementType(info, &element), error, capacity) ||
        failed(ort->GetDimensionsCount(info, &dimensions), error, capacity)) goto done;
    if (element != ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT || dimensions != output_rank ||
        failed(ort->GetDimensions(info, sizes, output_rank), error, capacity) ||
        sizes[0] != 1 || sizes[output_rank - 1] != width ||
        (granite && sizes[1] != (int64_t)count)) {
        snprintf(error, capacity, "%s returned an unexpected tensor shape or type", output_name);
        goto done;
    }
    if (failed(ort->GetTensorMutableData(output, &values), error, capacity)) goto done;
    const float* embedding = values;
    if (granite) {
        if (!normalize_embedding(embedding, vector, width)) {
            snprintf(error, capacity, "Invalid Granite CLS vector norm");
            goto done;
        }
    } else {
        memcpy(vector, embedding, sizeof(float) * width);
    }
    ok = 1;
done:
    if (info) ort->ReleaseTensorTypeAndShapeInfo(info);
    if (output) ort->ReleaseValue(output);
    for (int i = 0; i < input_count; ++i) if (inputs[i]) ort->ReleaseValue(inputs[i]);
    return ok;
}

OX_EXPORT int ox_embedding_run_siglip2(EmbeddingSession* model, void* data, size_t count,
                                       float* vector, char* error, size_t capacity) {
    const Siglip2Tensor* input = model ? siglip2_input(model->kind) : NULL;
    const int image = input == &siglip2_image;
    const size_t expected = image ? SIGLIP2_PIXEL_COUNT : SIGLIP2_TOKENS;
    const size_t item_size = image ? sizeof(float) : sizeof(int64_t);
    if (!input || !data || count != expected) {
        snprintf(error, capacity, "Invalid SigLIP 2 input length");
        return 0;
    }
    if (image) {
        const float* pixels = data;
        for (size_t i = 0; i < count; ++i) {
            if (!(pixels[i] >= -1 && pixels[i] <= 1)) {
                snprintf(error, capacity, "SigLIP 2 pixels must be in [-1, 1]");
                return 0;
            }
        }
    } else {
        const int64_t* ids = data;
        for (size_t i = 0; i < count; ++i) {
            if (ids[i] < 0 || ids[i] >= SIGLIP2_VOCAB_SIZE) {
                snprintf(error, capacity, "Invalid SigLIP 2 token ID");
                return 0;
            }
        }
    }

    const OrtValue* inputs[] = {NULL};
    OrtValue* value = NULL;
    OrtValue* output = NULL;
    OrtTensorTypeAndShapeInfo* info = NULL;
    void* values = NULL;
    int ok = 0;
    if (failed(ort->CreateTensorWithDataAsOrtValue(model->memory, data, count * item_size,
                input->shape, input->rank, input->type, &value), error, capacity)) goto done;
    inputs[0] = value;
    if (failed(ort->Run(model->session, NULL, &input->name, inputs, 1,
                        &siglip2_output.name, 1, &output), error, capacity) ||
        failed(ort->GetTensorTypeAndShape(output, &info), error, capacity) ||
        !check_siglip2_shape(info, &siglip2_output, 0, error, capacity) ||
        failed(ort->GetTensorMutableData(output, &values), error, capacity)) goto done;
    ok = normalize_embedding(values, vector, SIGLIP2_WIDTH);
    if (!ok) snprintf(error, capacity, "Invalid SigLIP 2 vector norm");
done:
    if (info) ort->ReleaseTensorTypeAndShapeInfo(info);
    if (output) ort->ReleaseValue(output);
    if (value) ort->ReleaseValue(value);
    return ok;
}

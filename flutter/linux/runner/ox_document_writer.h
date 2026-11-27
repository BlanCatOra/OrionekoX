#ifndef ORIONEKOX_OX_DOCUMENT_WRITER_H_
#define ORIONEKOX_OX_DOCUMENT_WRITER_H_

#include <flutter_linux/flutter_linux.h>

void ox_commit_prepared_file(FlMethodCall* call, const char* path, const char* staged_path);

#endif  // ORIONEKOX_OX_DOCUMENT_WRITER_H_

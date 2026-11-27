#include "ox_document_writer.h"

#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/xattr.h>
#include <unistd.h>

#include <glib/gstdio.h>

namespace {
bool same_file(const struct stat& a, const struct stat& b) {
  return a.st_dev == b.st_dev && a.st_ino == b.st_ino;
}

bool valid_staging_directory(const char* path, const char* staged) {
  g_autofree char* parent = g_path_get_dirname(path);
  g_autofree char* temp = g_path_get_dirname(staged);
  struct stat dir{}, staging_owner{};
  if (stat(parent, &dir) != 0 || stat(temp, &staging_owner) != 0) return false;
  if (same_file(dir, staging_owner)) return true;
  g_autofree char* temp_parent = g_path_get_dirname(temp);
  struct stat upper{};
  return lstat(temp, &staging_owner) == 0 && S_ISDIR(staging_owner.st_mode) &&
         staging_owner.st_uid == geteuid() && (staging_owner.st_mode & 0077) == 0 &&
         stat(temp_parent, &upper) == 0 && same_file(dir, upper);
}

// Preserve named access rules as well as the ordinary permission bits.
bool copy_access_acl(const char* path, int staged_fd, bool exists) {
  constexpr char name[] = "system.posix_acl_access";
  if (exists) {
    ssize_t size = lgetxattr(path, name, nullptr, 0);
    if (size >= 0) {
      g_autofree void* acl = g_malloc(size);
      return lgetxattr(path, name, acl, size) == size &&
             fsetxattr(staged_fd, name, acl, size, 0) == 0;
    }
    if (errno != ENODATA && errno != ENOTSUP) return false;
  }
  return fremovexattr(staged_fd, name) == 0 || errno == ENODATA || errno == ENOTSUP;
}

const char* publish(int fd, const char* path, const char* staged) {
  struct stat input{}, original{};
  if (fstat(fd, &input) != 0 || !S_ISREG(input.st_mode) || input.st_uid != geteuid() ||
      input.st_nlink != 1 || !valid_staging_directory(path, staged)) {
    return "临时文件应位于目标目录或其私有暂存目录中";
  }
  const bool exists = lstat(path, &original) == 0;
  if (!exists && errno != ENOENT) return "无法检查目标文件";
  if (exists && (!S_ISREG(original.st_mode) || same_file(input, original))) {
    return "请选择独立的普通文件作为保存位置";
  }
  if (exists && access(path, W_OK) != 0) return "目标文件不可写";
  if (exists && (input.st_uid != original.st_uid || input.st_gid != original.st_gid) &&
      fchown(fd, original.st_uid, original.st_gid) != 0) return "无法保留文件所有者和组";
  if (!copy_access_acl(path, fd, exists) ||
      fchmod(fd, exists ? (original.st_mode & 0777) : 0600) != 0) {
    return "无法设置文件权限";
  }
  if (fsync(fd) != 0) return "无法完整写入文件，请检查存储空间";
  struct stat entry{};
  if (lstat(staged, &entry) != 0 || !same_file(entry, input)) return "临时文件已更改";
  if (exists) {
    if (lstat(path, &entry) != 0 || !same_file(entry, original) ||
        entry.st_ctim.tv_sec != original.st_ctim.tv_sec ||
        entry.st_ctim.tv_nsec != original.st_ctim.tv_nsec) return "目标文件已更改，请重新选择";
    if (rename(staged, path) != 0) return "无法替换目标文件";
  } else if (renameat2(AT_FDCWD, staged, AT_FDCWD, path, RENAME_NOREPLACE) != 0) {
    return errno == EEXIST ? "目标文件已存在，请重新选择" : "无法创建目标文件";
  }
  return nullptr;
}

void commit(GTask* task, gpointer, gpointer data, GCancellable*) {
  const char *path, *staged;
  g_variant_get(static_cast<GVariant*>(data), "(&s&s)", &path, &staged);
  const int fd = open(staged, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
  const char* error = fd < 0 ? "无法读取临时文件" : publish(fd, path, staged);
  if (fd >= 0) close(fd);
  if (error) g_task_return_new_error(task, G_IO_ERROR, G_IO_ERROR_FAILED, "%s", error);
  else g_task_return_boolean(task, TRUE);
}

void complete(GObject*, GAsyncResult* result, gpointer data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
  g_autoptr(GError) error = nullptr;
  if (g_task_propagate_boolean(G_TASK(result), &error)) {
    fl_method_call_respond_success(call, nullptr, nullptr);
  } else {
    fl_method_call_respond_error(call, "DOCUMENT_WRITE", error->message, nullptr, nullptr);
  }
}
}  // namespace

void ox_commit_prepared_file(FlMethodCall* call, const char* path, const char* staged_path) {
  if (!path || !staged_path || !g_path_is_absolute(path) || !g_path_is_absolute(staged_path)) {
    fl_method_call_respond_error(call, "DOCUMENT_WRITE", "缺少所选保存位置或临时文件", nullptr, nullptr);
    return;
  }
  g_autoptr(GTask) task = g_task_new(nullptr, nullptr, complete, g_object_ref(call));
  g_task_set_task_data(task, g_variant_ref_sink(g_variant_new("(ss)", path, staged_path)),
                       reinterpret_cast<GDestroyNotify>(g_variant_unref));
  g_task_run_in_thread(task, commit);
}

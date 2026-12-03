#ifndef ORIONEKOX_OX_OPEN_FILES_H_
#define ORIONEKOX_OX_OPEN_FILES_H_

#include <flutter_linux/flutter_linux.h>
#include <gio/gio.h>

struct OxOpenFiles;
OxOpenFiles *ox_open_files_new();
void ox_open_files_free(OxOpenFiles *inbox);
void ox_open_files_attach(OxOpenFiles *inbox, FlBinaryMessenger *messenger);
void ox_open_files_enqueue(OxOpenFiles *inbox, GFile **files, gint count);
void ox_open_files_receive(OxOpenFiles *inbox, const gchar *const *sources,
                           GApplicationCommandLine *command_line = nullptr);
guint ox_open_files_guard_bus(GDBusConnection *connection, const gchar *path);

#endif

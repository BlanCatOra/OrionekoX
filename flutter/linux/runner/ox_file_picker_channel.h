#ifndef ORIONEKOX_OX_FILE_PICKER_CHANNEL_H_
#define ORIONEKOX_OX_FILE_PICKER_CHANNEL_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

void ox_register_file_picker_channel(FlBinaryMessenger* messenger, GtkWindow* parent);

#endif

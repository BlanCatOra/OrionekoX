#pragma once

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

void ox_register_terminal_channel(FlBinaryMessenger *messenger,
                                  GtkWindow *window);

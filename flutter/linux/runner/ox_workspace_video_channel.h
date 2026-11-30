#ifndef FLUTTER_LINUX_RUNNER_OX_WORKSPACE_VIDEO_CHANNEL_H_
#define FLUTTER_LINUX_RUNNER_OX_WORKSPACE_VIDEO_CHANNEL_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

void ox_register_workspace_video_channel(FlBinaryMessenger *messenger,
                                         FlTextureRegistrar *registrar,
                                         GtkWindow *window);

#endif

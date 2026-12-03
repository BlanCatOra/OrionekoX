#include "my_application.h"
#include "ox_open_files.h"

#include "ox_terminal_channel.h"
#include "ox_vault_channel.h"
#include "ox_device_discovery.h"
#include "ox_chat_notifications.h"
#include "ox_file_picker_channel.h"
#include "ox_workspace_video_channel.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/gdkwayland.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  OxOpenFiles* inbox;
  guint open_filter;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// The file manager can deliver the same local file list by dropping it on the window.
static void receive_drop(GtkWidget*, GdkDragContext*, gint, gint,
                         GtkSelectionData* data, guint, guint, gpointer user_data) {
  g_auto(GStrv) uris = gtk_selection_data_get_uris(data);
  if (uris) ox_open_files_receive(MY_APPLICATION(user_data)->inbox, uris);
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  // The window is registered before Flutter renders its first frame.
  if (GList* windows = gtk_application_get_windows(GTK_APPLICATION(self))) {
    auto* current = GTK_WINDOW(windows->data);
    if (gtk_widget_get_visible(GTK_WIDGET(current))) gtk_window_present(current);
    return;
  }
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  gtk_window_set_default_size(window, 1280, 720);

  // If you want to use a header bar, uncomment the following lines.
  // Header bars are commonly used in GNOME based desktop environments and
  // allow additional widgets to be added to the title bar.
  // See https://docs.gtk.org/gtk3/class.HeaderBar.html
  // GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
  // gtk_widget_show(GTK_WIDGET(header_bar));
  // gtk_header_bar_set_show_close_button(header_bar, TRUE);
  // gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));

  gtk_window_set_title(window, "OrionekoX");

#ifdef GDK_WINDOWING_WAYLAND
  // Map the GTK parent before Flutter creates its Wayland EGL subsurface.
  if (GDK_IS_WAYLAND_DISPLAY(gtk_widget_get_display(GTK_WIDGET(window)))) {
    gtk_widget_show(GTK_WIDGET(window));
  }
#endif

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  if (g_strcmp0(g_getenv("FLUTTER_LINUX_RENDERER"), "software") == 0) {
    fl_dart_project_set_enable_impeller(project, FALSE);
  }

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));
  gtk_drag_dest_set(GTK_WIDGET(view), GTK_DEST_DEFAULT_ALL, nullptr, 0, GDK_ACTION_COPY);
  gtk_drag_dest_add_uri_targets(GTK_WIDGET(view));
  g_signal_connect(view, "drag-data-received", G_CALLBACK(receive_drop), self);

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));
  auto* engine = fl_view_get_engine(view);
  auto* messenger = fl_engine_get_binary_messenger(engine);
  ox_open_files_attach(self->inbox, messenger);
  ox_register_terminal_channel(messenger, window);
  ox_register_vault_channel(messenger);
  ox_register_device_discovery(messenger);
  ox_register_file_picker_channel(messenger, window);
  ox_register_chat_notifications(messenger, window);
  ox_register_workspace_video_channel(messenger, fl_engine_get_texture_registrar(engine), window);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Keep file arguments intact until the running instance validates their source.
static int my_application_command_line(GApplication* app, GApplicationCommandLine* command) {
  g_auto(GStrv) args = g_application_command_line_get_arguments(command, nullptr);
  if (args[0]) ox_open_files_receive(MY_APPLICATION(app)->inbox, args + 1, command);
  g_application_activate(app);
  return 0;
}

static gboolean my_application_register(GApplication* app, GDBusConnection* bus,
                                        const gchar* path, GError** error) {
  if (!G_APPLICATION_CLASS(my_application_parent_class)->dbus_register(app, bus, path, error))
    return FALSE;
  MY_APPLICATION(app)->open_filter = ox_open_files_guard_bus(bus, path);
  return TRUE;
}

static void my_application_unregister(GApplication* app, GDBusConnection* bus,
                                      const gchar* path) {
  auto* self = MY_APPLICATION(app);
  if (self->open_filter) g_dbus_connection_remove_filter(bus, self->open_filter);
  self->open_filter = 0;
  G_APPLICATION_CLASS(my_application_parent_class)->dbus_unregister(app, bus, path);
}

static void my_application_open(GApplication* application, GFile** files, gint count, const gchar*) {
  ox_open_files_enqueue(MY_APPLICATION(application)->inbox, files, count);
  g_application_activate(application);
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
  g_autofree gchar* executable = g_file_read_link("/proc/self/exe", nullptr);
  if (executable != nullptr) {
    g_autofree gchar* bundle = g_path_get_dirname(executable);
    g_autofree gchar* icons = g_build_filename(bundle, "share", "icons", nullptr);
    gtk_icon_theme_append_search_path(gtk_icon_theme_get_default(), icons);
  }
  gtk_window_set_default_icon_name(APPLICATION_ID);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->inbox, ox_open_files_free);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->command_line = my_application_command_line;
  G_APPLICATION_CLASS(klass)->dbus_register = my_application_register;
  G_APPLICATION_CLASS(klass)->dbus_unregister = my_application_unregister;
  G_APPLICATION_CLASS(klass)->open = my_application_open;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) { self->inbox = ox_open_files_new(); }

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);
  g_set_application_name("OrionekoX");

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_HANDLES_OPEN | G_APPLICATION_HANDLES_COMMAND_LINE,
                                     nullptr));
}

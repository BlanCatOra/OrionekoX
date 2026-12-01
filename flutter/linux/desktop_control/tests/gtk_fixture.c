#include <gtk/gtk.h>
#include <stdio.h>
#include <string.h>

static GtkWidget* window_a;
static GtkWidget* box_a;
static GtkWidget* box_b;
static GtkWidget* button_a;
static GtkWidget* entry_a;

static void clicked(GtkButton* button, gpointer window) {
  (void)button;
  g_print("clicked %s\n", (const char*)window);
}

static void changed(GtkEditable* entry, gpointer window) {
  g_print("changed %s %s\n", (const char*)window,
          gtk_entry_get_text(GTK_ENTRY(entry)));
}

static GtkWidget* make_window(const char* title, const char* tag,
                              GtkWidget** box, GtkWidget** button,
                              GtkWidget** entry) {
  GtkWidget* window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
  *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 8);
  gtk_window_set_title(GTK_WINDOW(window), title);
  gtk_container_add(GTK_CONTAINER(window), *box);
  *button =
      gtk_button_new_with_label(!strcmp(tag, "A") ? "Action A" : "Action B");
  g_signal_connect(*button, "clicked", G_CALLBACK(clicked), (gpointer)tag);
  gtk_box_pack_start(GTK_BOX(*box), *button, FALSE, FALSE, 0);
  *entry = gtk_entry_new();
  atk_object_set_name(gtk_widget_get_accessible(*entry),
                      !strcmp(tag, "A") ? "Input A" : "Input B");
  g_signal_connect(*entry, "changed", G_CALLBACK(changed), (gpointer)tag);
  gtk_box_pack_start(GTK_BOX(*box), *entry, FALSE, FALSE, 0);
  return window;
}

static gboolean command(GIOChannel* input, GIOCondition condition,
                        gpointer data) {
  (void)condition;
  (void)data;
  gchar* line = NULL;
  if (g_io_channel_read_line(input, &line, NULL, NULL, NULL) !=
      G_IO_STATUS_NORMAL) {
    gtk_main_quit();
    return G_SOURCE_REMOVE;
  }
  g_strchomp(line);
  if (!strcmp(line, "hide window")) {
    gtk_widget_hide(window_a);
  } else if (!strcmp(line, "show window")) {
    gtk_widget_show(window_a);
  } else if (!strcmp(line, "hide action")) {
    gtk_widget_hide(button_a);
  } else if (!strcmp(line, "disable action")) {
    gtk_widget_set_sensitive(button_a, FALSE);
  } else if (!strcmp(line, "show action")) {
    gtk_widget_show(button_a);
    gtk_widget_set_sensitive(button_a, TRUE);
  } else if (!strcmp(line, "move action")) {
    g_object_ref(button_a);
    gtk_container_remove(GTK_CONTAINER(box_a), button_a);
    gtk_box_pack_start(GTK_BOX(box_b), button_a, FALSE, FALSE, 0);
    g_object_unref(button_a);
  } else if (!strcmp(line, "mask input")) {
    gtk_entry_set_visibility(GTK_ENTRY(entry_a), FALSE);
  } else {
    g_error("Unknown fixture command: %s", line);
  }
  g_free(line);
  g_print("ok\n");
  return G_SOURCE_CONTINUE;
}

int main(int argc, char** argv) {
  gtk_init(&argc, &argv);
  setvbuf(stdout, NULL, _IONBF, 0);
  GtkWidget* button_b;
  GtkWidget* entry_b;
  window_a =
      make_window("Ox AT-SPI Fixture A", "A", &box_a, &button_a, &entry_a);
  GtkWidget* window_b =
      make_window("Ox AT-SPI Fixture B", "B", &box_b, &button_b, &entry_b);
  GtkWidget* secret = gtk_entry_new();
  gtk_entry_set_visibility(GTK_ENTRY(secret), FALSE);
  gtk_entry_set_text(GTK_ENTRY(secret), "Fixture secret value");
  atk_object_set_name(gtk_widget_get_accessible(secret), "Fixture secret name");
  gtk_box_pack_start(GTK_BOX(box_a), secret, FALSE, FALSE, 0);
  gtk_widget_show_all(window_a);
  gtk_widget_show_all(window_b);
  GIOChannel* input = g_io_channel_unix_new(0);
  g_io_add_watch(input, G_IO_IN | G_IO_HUP | G_IO_ERR, command, NULL);
  g_io_channel_unref(input);
  g_print("ready\n");
  gtk_main();
  return 0;
}

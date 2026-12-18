// Omoji file: linux/runner/my_application.cc - Linux platform integration
#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/gdkwayland.h>
#endif

#include "flutter/generated_plugin_registrant.h"
#include "desktop_multi_window/desktop_multi_window_plugin.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

struct OmojiWindowState {
  GtkWindow* window;
  FlView* view;
  gboolean was_unmapped;
  gboolean refresh_pending;
  guint refresh_idle_id;
  guint restore_idle_id;
  gint restore_width;
  gint restore_height;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static void cancel_pending_window_refresh(OmojiWindowState* state) {
  if (state->refresh_idle_id != 0) {
    g_source_remove(state->refresh_idle_id);
    state->refresh_idle_id = 0;
  }
  if (state->restore_idle_id != 0) {
    g_source_remove(state->restore_idle_id);
    state->restore_idle_id = 0;
  }
  state->refresh_pending = FALSE;
}

static void window_state_free(gpointer data) {
  OmojiWindowState* state = static_cast<OmojiWindowState*>(data);
  cancel_pending_window_refresh(state);
  g_free(state);
}

static void queue_resize_and_draw_recursive(GtkWidget* widget, gpointer) {
  if (widget == nullptr) return;
  gtk_widget_queue_resize(widget);
  gtk_widget_queue_draw(widget);
  if (GTK_IS_CONTAINER(widget)) {
    gtk_container_forall(GTK_CONTAINER(widget),
                         queue_resize_and_draw_recursive, nullptr);
  }
}

static gboolean is_wayland_window(GtkWindow* window) {
#ifdef GDK_WINDOWING_WAYLAND
  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(window));
  return display != nullptr && GDK_IS_WAYLAND_DISPLAY(display);
#else
  (void)window;
  return FALSE;
#endif
}

static gboolean restore_nudged_window_size_cb(gpointer user_data) {
  OmojiWindowState* state = static_cast<OmojiWindowState*>(user_data);
  state->restore_idle_id = 0;
  state->refresh_pending = FALSE;
  if (GTK_IS_WIDGET(state->window) &&
      gtk_widget_get_mapped(GTK_WIDGET(state->window)) &&
      gtk_widget_get_visible(GTK_WIDGET(state->window))) {
    gtk_window_resize(state->window, state->restore_width,
                      state->restore_height);
    if (GTK_IS_WIDGET(state->view)) {
      queue_resize_and_draw_recursive(GTK_WIDGET(state->view), nullptr);
    }
  }
  return G_SOURCE_REMOVE;
}

static gboolean refresh_mapped_window_cb(gpointer user_data) {
  OmojiWindowState* state = static_cast<OmojiWindowState*>(user_data);
  state->refresh_idle_id = 0;
  if (!GTK_IS_WIDGET(state->window) ||
      !gtk_widget_get_mapped(GTK_WIDGET(state->window)) ||
      !gtk_widget_get_visible(GTK_WIDGET(state->window))) {
    state->refresh_pending = FALSE;
    return G_SOURCE_REMOVE;
  }

  gint width = 460;
  gint height = 600;
  gtk_window_get_size(state->window, &width, &height);
  if (width <= 0) width = 460;
  if (height <= 0) height = 600;
  state->restore_width = width;
  state->restore_height = height;

  if (GTK_IS_WIDGET(state->view)) {
    queue_resize_and_draw_recursive(GTK_WIDGET(state->view), nullptr);
  }

  // Flutter's Wayland subsurface renderer destroys its wl_subsurface on
  // unmap and only recreates it on realize or size-allocate. When a hidden
  // window is re-shown at the same dimensions, GTK maps the new wl_surface
  // without emitting a size-allocate after map, leaving the window empty
  // and transparent. A 1px resize nudge after map forces size-allocate and
  // a fresh Flutter frame onto the newly mapped surface.
  if (is_wayland_window(state->window)) {
    const gint nudged_width = width > 1 ? width - 1 : width + 1;
    gtk_window_resize(state->window, nudged_width, height);
    state->restore_idle_id =
        g_timeout_add(35, restore_nudged_window_size_cb, state);
  } else {
    state->refresh_pending = FALSE;
  }

  return G_SOURCE_REMOVE;
}

static void schedule_window_refresh(OmojiWindowState* state) {
  if (state == nullptr || state->refresh_pending) return;
  state->refresh_pending = TRUE;
  state->refresh_idle_id = g_idle_add(refresh_mapped_window_cb, state);
}

static void window_unmap_cb(GtkWidget*, gpointer user_data) {
  OmojiWindowState* state = static_cast<OmojiWindowState*>(user_data);
  state->was_unmapped = TRUE;
  cancel_pending_window_refresh(state);
}

static void window_map_after_cb(GtkWidget* widget, gpointer user_data) {
  OmojiWindowState* state = static_cast<OmojiWindowState*>(user_data);
  if (!state->was_unmapped) return;
  state->was_unmapped = FALSE;
  if (!gtk_widget_get_visible(widget)) return;
  schedule_window_refresh(state);
}

static void clipboard_owner_change_cb(GtkClipboard*,
                                     GdkEventOwnerChange*,
                                     gpointer user_data) {
  fl_method_channel_invoke_method(FL_METHOD_CHANNEL(user_data),
                                 "clipboardChanged", nullptr, nullptr, nullptr,
                                 nullptr);
}

static void release_clipboard_channel(gpointer user_data, GClosure*) {
  g_object_unref(user_data);
}

static gboolean window_focus_in_cb(GtkWidget* widget, GdkEventFocus* event, gpointer user_data) {
  if (!gtk_window_get_accept_focus(GTK_WINDOW(widget))) {
    return TRUE; // Block GTK window focus acquisition in overlay mode!
  }
  return FALSE;
}

static void window_control_method_call_cb(FlMethodChannel* channel,
                                           FlMethodCall* method_call,
                                           gpointer user_data) {
  GtkWindow* window = GTK_WINDOW(user_data);
  const gchar* method = fl_method_call_get_name(method_call);

  if (g_strcmp0(method, "restoreMainWindow") == 0) {
    gtk_window_set_default_size(window, 460, 600);
    gtk_window_resize(window, 460, 600);
    gtk_window_set_keep_above(window, FALSE);
    gtk_window_set_skip_taskbar_hint(window, TRUE);
    gtk_window_set_skip_pager_hint(window, TRUE);
    gtk_window_set_accept_focus(window, TRUE);
    gtk_window_set_focus_on_map(window, TRUE);
    gtk_widget_set_can_focus(GTK_WIDGET(window), TRUE);
    gtk_widget_set_opacity(GTK_WIDGET(window), 1.0);
    GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(window));
    GdkMonitor* monitor = gdk_display_get_primary_monitor(display);
    GdkRectangle geometry;
    if (monitor != nullptr) {
      gdk_monitor_get_geometry(monitor, &geometry);
      gtk_window_move(window, geometry.x + (geometry.width - 460) / 2,
                      geometry.y + (geometry.height - 600) / 2);
    }
    // Overlay dismissal can leave the window mapped but transparent.
    schedule_window_refresh(static_cast<OmojiWindowState*>(
        g_object_get_data(G_OBJECT(window), "omoji_window_state")));

    g_autoptr(FlMethodResponse) response = FL_METHOD_RESPONSE(
        fl_method_success_response_new(fl_value_new_bool(TRUE)));
    fl_method_call_respond(method_call, response, nullptr);
    return;
  }

  if (g_strcmp0(method, "showOverlay") == 0) {
    FlValue* args = fl_method_call_get_args(method_call);
    double x = 100, y = 100, width = 440, height = 60;
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* x_val = fl_value_lookup_string(args, "x");
      FlValue* y_val = fl_value_lookup_string(args, "y");
      FlValue* w_val = fl_value_lookup_string(args, "width");
      FlValue* h_val = fl_value_lookup_string(args, "height");
      if (x_val) x = fl_value_get_float(x_val);
      if (y_val) y = fl_value_get_float(y_val);
      if (w_val) width = fl_value_get_float(w_val);
      if (h_val) height = fl_value_get_float(h_val);
    }

    gtk_window_set_accept_focus(window, FALSE);
    gtk_window_set_focus_on_map(window, FALSE);
    gtk_widget_set_can_focus(GTK_WIDGET(window), FALSE);

    gtk_window_set_keep_above(window, TRUE);
    gtk_window_set_skip_taskbar_hint(window, TRUE);
    gtk_window_set_skip_pager_hint(window, TRUE);

    gtk_window_move(window, (gint)x, (gint)y);
    gtk_window_resize(window, (gint)width, (gint)height);
    gtk_widget_set_opacity(GTK_WIDGET(window), 1.0);
    gtk_widget_show(GTK_WIDGET(window));

    g_autoptr(FlMethodResponse) response = FL_METHOD_RESPONSE(
        fl_method_success_response_new(fl_value_new_bool(TRUE)));
    fl_method_call_respond(method_call, response, nullptr);
    return;
  }

  if (g_strcmp0(method, "hideOverlay") == 0) {
    gtk_widget_set_opacity(GTK_WIDGET(window), 0.0);
    gtk_window_move(window, -9999, -9999);
    gtk_window_set_skip_taskbar_hint(window, TRUE);
    gtk_window_set_keep_above(window, FALSE);
    gtk_window_set_accept_focus(window, TRUE);
    gtk_window_set_focus_on_map(window, TRUE);
    gtk_widget_set_can_focus(GTK_WIDGET(window), TRUE);

    g_autoptr(FlMethodResponse) response = FL_METHOD_RESPONSE(
        fl_method_success_response_new(fl_value_new_bool(TRUE)));
    fl_method_call_respond(method_call, response, nullptr);
    return;
  }

  g_autoptr(FlMethodResponse) response = FL_METHOD_RESPONSE(
      fl_method_not_implemented_response_new());
  fl_method_call_respond(method_call, response, nullptr);
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

static void set_window_app_icon(GtkWindow* window) {
  const char* possible_paths[] = {
    "data/flutter_assets/lib/assets/imgs/App logo (dark).png",
    "lib/assets/imgs/App logo (dark).png",
    "/usr/share/pixmaps/omoji.png",
    "/usr/share/icons/hicolor/256x256/apps/omoji.png",
    NULL
  };

  GdkPixbuf* pixbuf = NULL;
  for (int i = 0; possible_paths[i] != NULL; i++) {
    if (g_file_test(possible_paths[i], G_FILE_TEST_EXISTS)) {
      pixbuf = gdk_pixbuf_new_from_file(possible_paths[i], NULL);
      if (pixbuf) break;
    }
  }

  if (!pixbuf) {
    g_autofree char* user_icon = g_build_filename(g_get_user_data_dir(), "pixmaps", "omoji.png", NULL);
    if (g_file_test(user_icon, G_FILE_TEST_EXISTS)) {
      pixbuf = gdk_pixbuf_new_from_file(user_icon, NULL);
    }
  }

  if (!pixbuf) {
    g_autofree char* user_icon_jpg = g_build_filename(g_get_user_data_dir(), "pixmaps", "omoji.jpg", NULL);
    if (g_file_test(user_icon_jpg, G_FILE_TEST_EXISTS)) {
      pixbuf = gdk_pixbuf_new_from_file(user_icon_jpg, NULL);
    }
  }

  if (pixbuf) {
    gtk_window_set_icon(window, pixbuf);
    gtk_window_set_default_icon(pixbuf);
    g_object_unref(pixbuf);
  } else {
    gtk_window_set_icon_name(window, "omoji");
  }
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  gtk_window_set_skip_taskbar_hint(window, TRUE);
  gtk_window_set_skip_pager_hint(window, TRUE);

  g_signal_connect(window, "focus-in-event", G_CALLBACK(window_focus_in_cb), NULL);

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;

  GdkScreen* screen = gtk_window_get_screen(window);
  GdkVisual* visual = gdk_screen_get_rgba_visual(screen);
  if (visual != NULL) {
    gtk_widget_set_visual(GTK_WIDGET(window), visual);
  }
  gtk_widget_set_app_paintable(GTK_WIDGET(window), TRUE);

#ifdef GDK_WINDOWING_X11
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "omoji");
    gtk_header_bar_set_show_close_button(header_bar, FALSE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "omoji");
  }

  set_window_app_icon(window);
  gtk_window_set_default_size(window, 420, 540);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#00000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));
  desktop_multi_window_plugin_set_window_created_callback(
      [](FlPluginRegistry* registry) { fl_register_plugins(registry); });

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "com.aeroclipse.omoji/window",
      FL_METHOD_CODEC(codec));
  GtkClipboard* clipboard =
      gtk_clipboard_get_default(gdk_display_get_default());
  g_signal_connect_data(
      clipboard, "owner-change", G_CALLBACK(clipboard_owner_change_cb),
      g_object_ref(channel), release_clipboard_channel,
      static_cast<GConnectFlags>(0));
  GtkClipboard* primary_clipboard =
      gtk_clipboard_get(GDK_SELECTION_PRIMARY);
  g_signal_connect_data(
      primary_clipboard, "owner-change", G_CALLBACK(clipboard_owner_change_cb),
      g_object_ref(channel), release_clipboard_channel,
      static_cast<GConnectFlags>(0));
  fl_method_channel_set_method_call_handler(
      channel, window_control_method_call_cb, window, nullptr);

  OmojiWindowState* window_state = g_new0(OmojiWindowState, 1);
  window_state->window = window;
  window_state->view = view;
  g_object_set_data_full(G_OBJECT(window), "omoji_window_state", window_state,
                         window_state_free);
  g_signal_connect(window, "unmap", G_CALLBACK(window_unmap_cb), window_state);
  g_signal_connect_after(window, "map", G_CALLBACK(window_map_after_cb),
                         window_state);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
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
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname("com.aeroclipse.omoji");

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", "com.aeroclipse.omoji", "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}

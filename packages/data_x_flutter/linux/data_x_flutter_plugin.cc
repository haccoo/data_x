// Platform side of data_x_flutter on Linux: directories and libsecret key
// storage. The engine itself is loaded through Dart native assets.
#include "include/data_x_flutter/data_x_flutter_plugin.h"

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>
#include <libsecret/secret.h>

#include "messages.g.h"

#define DATA_X_FLUTTER_PLUGIN(obj)                                     \
  (G_TYPE_CHECK_INSTANCE_CAST((obj), data_x_flutter_plugin_get_type(), \
                              DataXFlutterPlugin))

struct _DataXFlutterPlugin {
  GObject parent_instance;
};

G_DEFINE_TYPE(DataXFlutterPlugin, data_x_flutter_plugin, g_object_get_type())

// Keys are stored base64-encoded, one item per (app, alias).
static const SecretSchema* key_schema() {
  static const SecretSchema schema = {
      "dev.haccoo.datax.Key",
      SECRET_SCHEMA_NONE,
      {
          {"app", SECRET_SCHEMA_ATTRIBUTE_STRING},
          {"alias", SECRET_SCHEMA_ATTRIBUTE_STRING},
          {nullptr, SECRET_SCHEMA_ATTRIBUTE_STRING},
      },
  };
  return &schema;
}

static const gchar* app_id() {
  GApplication* app = g_application_get_default();
  const gchar* id = app != nullptr ? g_application_get_application_id(app) : nullptr;
  if (id == nullptr) id = g_get_prgname();
  return id != nullptr ? id : "data_x";
}

static DataXFlutterDataXHostApiDirectoriesResponse* handle_directories(gpointer user_data) {
  g_autofree gchar* support = g_build_filename(g_get_user_data_dir(), app_id(), nullptr);
  if (g_mkdir_with_parents(support, 0700) != 0) {
    return data_x_flutter_data_x_host_api_directories_response_new_error(
        "io", "cannot create the app data directory", nullptr);
  }
  // Desktop Linux has no backup convention to opt out of.
  g_autoptr(DataXFlutterPlatformDirectories) dirs =
      data_x_flutter_platform_directories_new(support, support);
  return data_x_flutter_data_x_host_api_directories_response_new(dirs);
}

static DataXFlutterDataXHostApiReadKeyResponse* handle_read_key(const gchar* alias,
                                                                 gpointer user_data) {
  g_autoptr(GError) error = nullptr;
  gchar* encoded = secret_password_lookup_sync(key_schema(), nullptr, &error, "app", app_id(),
                                               "alias", alias, nullptr);
  if (error != nullptr) {
    return data_x_flutter_data_x_host_api_read_key_response_new_error("keyring", error->message,
                                                                       nullptr);
  }
  if (encoded == nullptr) {
    return data_x_flutter_data_x_host_api_read_key_response_new(nullptr, 0);
  }
  gsize length = 0;
  g_autofree guchar* key = g_base64_decode(encoded, &length);
  secret_password_free(encoded);
  return data_x_flutter_data_x_host_api_read_key_response_new(key, length);
}

static DataXFlutterDataXHostApiWriteKeyResponse* handle_write_key(const gchar* alias,
                                                                   const uint8_t* key,
                                                                   size_t key_length,
                                                                   gpointer user_data) {
  g_autoptr(GError) error = nullptr;
  g_autofree gchar* encoded = g_base64_encode(key, key_length);
  g_autofree gchar* label = g_strdup_printf("data_x key %s (%s)", alias, app_id());
  secret_password_store_sync(key_schema(), SECRET_COLLECTION_DEFAULT, label, encoded, nullptr,
                             &error, "app", app_id(), "alias", alias, nullptr);
  memset(encoded, 0, strlen(encoded));
  if (error != nullptr) {
    return data_x_flutter_data_x_host_api_write_key_response_new_error("keyring", error->message,
                                                                        nullptr);
  }
  return data_x_flutter_data_x_host_api_write_key_response_new();
}

static DataXFlutterDataXHostApiDeleteKeyResponse* handle_delete_key(const gchar* alias,
                                                                     gpointer user_data) {
  g_autoptr(GError) error = nullptr;
  secret_password_clear_sync(key_schema(), nullptr, &error, "app", app_id(), "alias", alias,
                             nullptr);
  if (error != nullptr) {
    return data_x_flutter_data_x_host_api_delete_key_response_new_error("keyring", error->message,
                                                                         nullptr);
  }
  return data_x_flutter_data_x_host_api_delete_key_response_new();
}

static DataXFlutterDataXHostApiExcludeFromBackupResponse* handle_exclude_from_backup(
    const gchar* path, gpointer user_data) {
  return data_x_flutter_data_x_host_api_exclude_from_backup_response_new(FALSE);
}

static DataXFlutterDataXHostApiSetFileProtectionResponse* handle_set_file_protection(
    const gchar* path, DataXFlutterFileProtection protection, gpointer user_data) {
  return data_x_flutter_data_x_host_api_set_file_protection_response_new(FALSE);
}

static void data_x_flutter_plugin_dispose(GObject* object) {
  G_OBJECT_CLASS(data_x_flutter_plugin_parent_class)->dispose(object);
}

static void data_x_flutter_plugin_class_init(DataXFlutterPluginClass* klass) {
  G_OBJECT_CLASS(klass)->dispose = data_x_flutter_plugin_dispose;
}

static void data_x_flutter_plugin_init(DataXFlutterPlugin* self) {}

void data_x_flutter_plugin_register_with_registrar(FlPluginRegistrar* registrar) {
  DataXFlutterPlugin* plugin =
      DATA_X_FLUTTER_PLUGIN(g_object_new(data_x_flutter_plugin_get_type(), nullptr));

  static DataXFlutterDataXHostApiVTable api_vtable = {
      .directories = handle_directories,
      .read_key = handle_read_key,
      .write_key = handle_write_key,
      .delete_key = handle_delete_key,
      .exclude_from_backup = handle_exclude_from_backup,
      .set_file_protection = handle_set_file_protection,
  };
  data_x_flutter_data_x_host_api_set_method_handlers(fl_plugin_registrar_get_messenger(registrar),
                                                     nullptr, &api_vtable, g_object_ref(plugin),
                                                     g_object_unref);

  g_object_unref(plugin);
}

#ifndef FLUTTER_PLUGIN_DATA_X_FLUTTER_PLUGIN_H_
#define FLUTTER_PLUGIN_DATA_X_FLUTTER_PLUGIN_H_

#include <flutter/plugin_registrar_windows.h>

#include <filesystem>
#include <optional>
#include <string>
#include <vector>

#include "messages.g.h"

namespace data_x_flutter {

// Platform side of data_x_flutter on Windows: directories and DPAPI key
// storage. The engine itself is loaded through Dart native assets.
class DataXFlutterPlugin : public flutter::Plugin, public DataXHostApi {
 public:
  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows* registrar);

  DataXFlutterPlugin() = default;
  ~DataXFlutterPlugin() override = default;

  DataXFlutterPlugin(const DataXFlutterPlugin&) = delete;
  DataXFlutterPlugin& operator=(const DataXFlutterPlugin&) = delete;

  ErrorOr<PlatformDirectories> Directories() override;
  ErrorOr<std::optional<std::vector<uint8_t>>> ReadKey(const std::string& alias) override;
  std::optional<FlutterError> WriteKey(const std::string& alias,
                                       const std::vector<uint8_t>& key) override;
  std::optional<FlutterError> DeleteKey(const std::string& alias) override;
  ErrorOr<bool> ExcludeFromBackup(const std::string& path) override;
  ErrorOr<bool> SetFileProtection(const std::string& path,
                                  const FileProtection& protection) override;

 private:
  std::optional<std::filesystem::path> KeyFile(const std::string& alias, FlutterError* error);
};

}  // namespace data_x_flutter

#endif  // FLUTTER_PLUGIN_DATA_X_FLUTTER_PLUGIN_H_

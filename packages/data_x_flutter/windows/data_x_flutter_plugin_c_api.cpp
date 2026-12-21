#include "include/data_x_flutter/data_x_flutter_plugin_c_api.h"

#include <flutter/plugin_registrar_windows.h>

#include "data_x_flutter_plugin.h"

void DataXFlutterPluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  data_x_flutter::DataXFlutterPlugin::RegisterWithRegistrar(
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar));
}

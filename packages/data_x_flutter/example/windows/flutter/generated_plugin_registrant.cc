//
//  Generated file. Do not edit.
//

// clang-format off

#include "generated_plugin_registrant.h"

#include <data_x_flutter/data_x_flutter_plugin_c_api.h>
#include <objectbox_flutter_libs/objectbox_flutter_libs_plugin_c_api.h>

void RegisterPlugins(flutter::PluginRegistry* registry) {
  DataXFlutterPluginCApiRegisterWithRegistrar(
      registry->GetRegistrarForPlugin("DataXFlutterPluginCApi"));
  ObjectboxFlutterLibsPluginCApiRegisterWithRegistrar(
      registry->GetRegistrarForPlugin("ObjectboxFlutterLibsPluginCApi"));
}

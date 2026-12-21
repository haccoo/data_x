cmake_minimum_required(VERSION 3.14)

set(PROJECT_NAME "data_x_flutter")
project(${PROJECT_NAME} LANGUAGES CXX)

cmake_policy(VERSION 3.14...3.25)

# This value is used when generating builds using this plugin, so it must
# not be changed.
set(PLUGIN_NAME "data_x_flutter_plugin")

add_library(${PLUGIN_NAME} SHARED
  "include/data_x_flutter/data_x_flutter_plugin_c_api.h"
  "data_x_flutter_plugin_c_api.cpp"
  "messages.g.cpp"
  "messages.g.h"
  "data_x_flutter_plugin.cpp"
  "data_x_flutter_plugin.h"
)

apply_standard_settings(${PLUGIN_NAME})
set_target_properties(${PLUGIN_NAME} PROPERTIES CXX_VISIBILITY_PRESET hidden)
target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL)
target_include_directories(${PLUGIN_NAME} INTERFACE "${CMAKE_CURRENT_SOURCE_DIR}/include")
# crypt32: DPAPI; shell32/ole32: known folders.
target_link_libraries(${PLUGIN_NAME} PRIVATE flutter flutter_wrapper_plugin crypt32 shell32 ole32)

# The engine library is bundled through Dart native assets, not here.
set(data_x_flutter_bundled_libraries
  ""
  PARENT_SCOPE
)

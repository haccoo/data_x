cmake_minimum_required(VERSION 3.10)

set(PROJECT_NAME "data_x_flutter")
project(${PROJECT_NAME} LANGUAGES CXX)

# This value is used when generating builds using this plugin, so it must
# not be changed.
set(PLUGIN_NAME "data_x_flutter_plugin")

# Keys are kept in the Secret Service (GNOME Keyring, KWallet) via libsecret.
# Build machines need its development package (Debian/Ubuntu: libsecret-1-dev).
find_package(PkgConfig REQUIRED)
pkg_check_modules(LIBSECRET REQUIRED IMPORTED_TARGET libsecret-1)

add_library(${PLUGIN_NAME} SHARED
  "messages.g.cc"
  "data_x_flutter_plugin.cc"
)

apply_standard_settings(${PLUGIN_NAME})
set_target_properties(${PLUGIN_NAME} PROPERTIES CXX_VISIBILITY_PRESET hidden)
target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL)
target_include_directories(${PLUGIN_NAME} INTERFACE "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_link_libraries(${PLUGIN_NAME} PRIVATE flutter PkgConfig::GTK PkgConfig::LIBSECRET)

# The engine library is bundled through Dart native assets, not here.
set(data_x_flutter_bundled_libraries
  ""
  PARENT_SCOPE
)

#include "data_x_flutter_plugin.h"

// This must be included before many other Windows headers.
#include <windows.h>

#include <dpapi.h>
#include <knownfolders.h>
#include <shlobj.h>

#include <fstream>
#include <iterator>
#include <memory>
#include <system_error>

namespace data_x_flutter {

namespace {

namespace fs = std::filesystem;

std::wstring Widen(const std::string& utf8) {
  if (utf8.empty()) return {};
  const int size = MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                                       nullptr, 0);
  std::wstring wide(size, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), wide.data(), size);
  return wide;
}

std::string Narrow(const std::wstring& wide) {
  if (wide.empty()) return {};
  const int size = WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()),
                                       nullptr, 0, nullptr, nullptr);
  std::string utf8(size, '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), utf8.data(), size,
                      nullptr, nullptr);
  return utf8;
}

std::string LastError(const char* what) {
  return std::string(what) + ": " + std::system_category().message(GetLastError());
}

// Executable name without extension: the per-app folder name.
std::wstring AppName() {
  wchar_t buffer[MAX_PATH];
  const DWORD length = GetModuleFileNameW(nullptr, buffer, MAX_PATH);
  if (length == 0 || length == MAX_PATH) return L"data_x";
  return fs::path(buffer).stem().wstring();
}

std::optional<fs::path> KnownFolder(REFKNOWNFOLDERID id) {
  PWSTR raw = nullptr;
  const HRESULT result = SHGetKnownFolderPath(id, KF_FLAG_CREATE, nullptr, &raw);
  std::unique_ptr<wchar_t, decltype(&CoTaskMemFree)> owned(raw, &CoTaskMemFree);
  if (FAILED(result)) return std::nullopt;
  return fs::path(raw) / AppName();
}

std::optional<fs::path> AppFolder(REFKNOWNFOLDERID id, FlutterError* error) {
  auto folder = KnownFolder(id);
  std::error_code ec;
  if (!folder || (fs::create_directories(*folder, ec), ec)) {
    *error = FlutterError("io", "cannot create the app data directory");
    return std::nullopt;
  }
  return folder;
}

std::string Hex(const std::string& text) {
  static const char digits[] = "0123456789abcdef";
  std::string out;
  for (unsigned char c : text) {
    out.push_back(digits[c >> 4]);
    out.push_back(digits[c & 0xf]);
  }
  return out;
}

// The alias is mixed into DPAPI as entropy, so a key file cannot be renamed
// into another alias.
DATA_BLOB Entropy(const std::string& alias) {
  return DATA_BLOB{static_cast<DWORD>(alias.size()),
                   reinterpret_cast<BYTE*>(const_cast<char*>(alias.data()))};
}

}  // namespace

// static
void DataXFlutterPlugin::RegisterWithRegistrar(flutter::PluginRegistrarWindows* registrar) {
  auto plugin = std::make_unique<DataXFlutterPlugin>();
  DataXHostApi::SetUp(registrar->messenger(), plugin.get());
  registrar->AddPlugin(std::move(plugin));
}

ErrorOr<PlatformDirectories> DataXFlutterPlugin::Directories() {
  FlutterError error("io");
  // Roaming AppData follows the user; Local AppData stays on this machine.
  const auto support = AppFolder(FOLDERID_RoamingAppData, &error);
  if (!support) return error;
  const auto local = AppFolder(FOLDERID_LocalAppData, &error);
  if (!local) return error;
  return PlatformDirectories(Narrow(support->wstring()), Narrow(local->wstring()));
}

std::optional<fs::path> DataXFlutterPlugin::KeyFile(const std::string& alias,
                                                    FlutterError* error) {
  const auto local = AppFolder(FOLDERID_LocalAppData, error);
  if (!local) return std::nullopt;
  const fs::path dir = *local / L"data_x_keys";
  std::error_code ec;
  fs::create_directories(dir, ec);
  if (ec) {
    *error = FlutterError("io", "cannot create the key directory");
    return std::nullopt;
  }
  return dir / (Widen(Hex(alias)) + L".key");
}

ErrorOr<std::optional<std::vector<uint8_t>>> DataXFlutterPlugin::ReadKey(
    const std::string& alias) {
  FlutterError error("io");
  const auto file = KeyFile(alias, &error);
  if (!file) return error;
  std::ifstream in(*file, std::ios::binary);
  if (!in) {
    std::error_code ec;
    if (fs::exists(*file, ec) || ec) return FlutterError("key", "cannot read the stored key file");
    return std::optional<std::vector<uint8_t>>();
  }
  std::vector<uint8_t> sealed((std::istreambuf_iterator<char>(in)),
                              std::istreambuf_iterator<char>());
  DATA_BLOB input{static_cast<DWORD>(sealed.size()), sealed.data()};
  DATA_BLOB entropy = Entropy(alias);
  DATA_BLOB output{};
  if (!CryptUnprotectData(&input, nullptr, &entropy, nullptr, nullptr, CRYPTPROTECT_UI_FORBIDDEN,
                          &output)) {
    const DWORD code = GetLastError();
    // Damaged (INVALID_PARAMETER: too short or not a DPAPI blob at all, since the
    // other arguments are always valid), or protected by a user profile whose
    // master key is gone: lost for good, unlike any other failure.
    if (sealed.empty() || code == ERROR_INVALID_DATA || code == ERROR_INVALID_PARAMETER ||
        code == static_cast<DWORD>(NTE_BAD_KEY_STATE)) {
      return std::optional<std::vector<uint8_t>>();
    }
    return FlutterError("key", LastError("cannot unwrap the stored key"));
  }
  std::vector<uint8_t> key(output.pbData, output.pbData + output.cbData);
  SecureZeroMemory(output.pbData, output.cbData);
  LocalFree(output.pbData);
  return std::optional<std::vector<uint8_t>>(std::move(key));
}

std::optional<FlutterError> DataXFlutterPlugin::WriteKey(const std::string& alias,
                                                         const std::vector<uint8_t>& key) {
  FlutterError error("io");
  const auto file = KeyFile(alias, &error);
  if (!file) return error;
  DATA_BLOB input{static_cast<DWORD>(key.size()), const_cast<BYTE*>(key.data())};
  DATA_BLOB entropy = Entropy(alias);
  DATA_BLOB output{};
  if (!CryptProtectData(&input, L"data_x key", &entropy, nullptr, nullptr,
                        CRYPTPROTECT_UI_FORBIDDEN, &output)) {
    return FlutterError("key", LastError("cannot wrap the key"));
  }
  const fs::path tmp = fs::path(*file).concat(L".tmp");
  bool written = false;
  {
    std::ofstream out(tmp, std::ios::binary | std::ios::trunc);
    out.write(reinterpret_cast<const char*>(output.pbData), output.cbData);
    out.flush();
    written = static_cast<bool>(out);
  }
  LocalFree(output.pbData);
  if (!written ||
      !MoveFileExW(tmp.c_str(), file->c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) {
    return FlutterError("io", LastError("cannot store the key"));
  }
  return std::nullopt;
}

std::optional<FlutterError> DataXFlutterPlugin::DeleteKey(const std::string& alias) {
  FlutterError error("io");
  const auto file = KeyFile(alias, &error);
  if (!file) return error;
  std::error_code ec;
  fs::remove(*file, ec);
  if (ec) return FlutterError("io", "cannot delete the key: " + ec.message());
  return std::nullopt;
}

// Windows has no per-file backup flag: use PlatformDirectories.noBackup.
ErrorOr<bool> DataXFlutterPlugin::ExcludeFromBackup(const std::string& path) { return false; }

ErrorOr<bool> DataXFlutterPlugin::SetFileProtection(const std::string& path,
                                                    const FileProtection& protection) {
  return false;
}

}  // namespace data_x_flutter

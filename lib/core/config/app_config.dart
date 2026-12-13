/// Build-time configuration.
///
/// Production build: no defines. Test build (separate install, own local
/// data, never mixes with production):
///   flutter build windows --dart-define=API_BASE_URL=http://192.168.0.14:8001/api/v1
const String productionApiBaseUrl = 'https://api.domikosha.kz/api/v1';

const String apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: productionApiBaseUrl);

/// App version, passed by installer/build_installer.ps1 from pubspec.yaml
/// (`--dart-define=APP_VERSION=1.0.1`); "dev" in debug runs / tests.
const String appVersion = String.fromEnvironment('APP_VERSION', defaultValue: 'dev');

/// "v1.0.1", "v1.0.1 · ТЕСТ" - shown on the login screens and in the app bar.
const String appVersionLabel = isTestBuild ? 'v$appVersion · ТЕСТ' : 'v$appVersion';

/// Any non-production backend = test build.
const bool isTestBuild = apiBaseUrl != productionApiBaseUrl;

/// Prefix of everything stored locally (secure storage keys, database file).
/// A test build keeps its own logins, offline queue and caches - test sales
/// can never be synced to the production server and vice versa.
const String storagePrefix = isTestBuild ? 'pos_desktop_test' : 'pos_desktop';

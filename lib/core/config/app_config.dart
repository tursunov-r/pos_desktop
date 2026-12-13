/// Build-time configuration.
///
/// Production build: no defines. Test build (separate install, own local
/// data, never mixes with production):
///   flutter build windows --dart-define=API_BASE_URL=http://192.168.0.14:8001/api/v1
const String productionApiBaseUrl = 'https://api.domikosha.kz/api/v1';

const String apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: productionApiBaseUrl);

/// Any non-production backend = test build.
const bool isTestBuild = apiBaseUrl != productionApiBaseUrl;

/// Prefix of everything stored locally (secure storage keys, database file).
/// A test build keeps its own logins, offline queue and caches - test sales
/// can never be synced to the production server and vice versa.
const String storagePrefix = isTestBuild ? 'pos_desktop_test' : 'pos_desktop';

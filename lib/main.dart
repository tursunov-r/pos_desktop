import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pos_desktop/core/auth/auth_repository.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';
import 'package:pos_desktop/core/connectivity/connectivity_service.dart';
import 'package:pos_desktop/core/db/app_database.dart';
import 'package:pos_desktop/core/network/api_client.dart';
import 'package:pos_desktop/features/auth/login_screen.dart';
import 'package:pos_desktop/features/catalog/catalog_sync_service.dart';
import 'package:pos_desktop/features/nav/nav_shell.dart';
import 'package:pos_desktop/features/receipt/receipt_printer_service.dart';
import 'package:pos_desktop/features/sync/sync_engine.dart';

// Placeholder — the real backend URL needs real configuration (per
// environment/deployment) later; not worth building that now.
const _apiBaseUrl = 'http://localhost:8000/api/v1';

AppDatabase _openAppDatabase() {
  final executor = LazyDatabase(() async {
    final dir = await getApplicationDocumentsDirectory();
    return NativeDatabase(File('${dir.path}/pos_desktop.sqlite'));
  });
  return AppDatabase(executor);
}

void main() {
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  final CredentialStore _credentialStore = CredentialStore();
  late final Dio _dio = Dio(BaseOptions(baseUrl: _apiBaseUrl));
  late final ApiClient _apiClient =
      ApiClient(dio: _dio, credentialStore: _credentialStore);
  late final AuthRepository _authRepository =
      AuthRepository(dio: _dio, credentialStore: _credentialStore);
  late final AppDatabase _db = _openAppDatabase();
  final ConnectivityService _connectivityService = ConnectivityService();
  late final CatalogSyncService _catalogSyncService =
      CatalogSyncService(apiClient: _apiClient, db: _db);
  late final SyncEngine _syncEngine = SyncEngine(
    connectivityService: _connectivityService,
    apiClient: _apiClient,
    db: _db,
    catalogSyncService: _catalogSyncService,
  );
  late final ReceiptPrinterService _receiptPrinterService =
      ReceiptPrinterService(apiClient: _apiClient);

  List<String>? _permissions;

  Future<void> _onLoginSuccess(LoginResult result) async {
    // Offline login's fallback path has no fresh access token (it never
    // reached the server) — nothing to set on a cold start; this is an
    // accepted known limitation of a first offline login right after
    // install, not something to build a bootstrapping scheme for here.
    if (result.accessToken != null) {
      _apiClient.setAccessToken(result.accessToken!);
    }
    await _syncEngine.start();
    // Best-effort — a failed refresh just means the receipt printer falls
    // back to its last cached shop name/paper-width list (or the [58, 80]
    // default on a brand-new device), never blocks login.
    unawaited(_receiptPrinterService.refreshShopConfig());
    setState(() => _permissions = result.permissions ?? []);
  }

  void _onLoggedOut() {
    setState(() => _permissions = null);
  }

  @override
  void dispose() {
    _syncEngine.dispose();
    _db.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'POS Desktop',
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple)),
      home: _permissions == null
          ? LoginScreen(authRepository: _authRepository, onLoginSuccess: _onLoginSuccess)
          : NavShell(
              permissions: _permissions!,
              apiClient: _apiClient,
              db: _db,
              connectivityService: _connectivityService,
              syncEngine: _syncEngine,
              authRepository: _authRepository,
              receiptPrinterService: _receiptPrinterService,
              onLoggedOut: _onLoggedOut,
            ),
    );
  }
}

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pos_desktop/core/auth/account_directory.dart';
import 'package:pos_desktop/core/auth/auth_repository.dart';
import 'package:pos_desktop/core/auth/credential_store.dart';
import 'package:pos_desktop/core/connectivity/connectivity_service.dart';
import 'package:pos_desktop/core/db/app_database.dart';
import 'package:pos_desktop/core/network/api_client.dart';
import 'package:pos_desktop/core/window/kiosk_window_service.dart';
import 'package:pos_desktop/features/auth/account_picker_screen.dart';
import 'package:pos_desktop/features/auth/login_screen.dart';
import 'package:pos_desktop/features/auth/pin_entry_screen.dart';
import 'package:pos_desktop/features/catalog/catalog_sync_service.dart';
import 'package:pos_desktop/core/config/app_config.dart';
import 'package:pos_desktop/core/db/local_store.dart';
import 'package:pos_desktop/core/diagnostics/app_log.dart';
import 'package:pos_desktop/features/nav/nav_shell.dart';
import 'package:pos_desktop/features/receipt/receipt_printer_service.dart';
import 'package:pos_desktop/features/sync/sync_engine.dart';
import 'package:pos_desktop/theme.dart';

// Production API by default; a test build passes API_BASE_URL (app_config).
const _apiBaseUrl = apiBaseUrl;

AppDatabase _openAppDatabase() {
  final executor = LazyDatabase(() async {
    final dir = await getApplicationDocumentsDirectory();
    return NativeDatabase(File('${dir.path}/$storagePrefix.sqlite'));
  });
  return AppDatabase(executor);
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  AppLog.init();
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  final CredentialStore _credentialStore = CredentialStore();
  final AccountDirectory _accountDirectory = AccountDirectory();
  final KioskWindowService _kioskWindowService = KioskWindowService();
  // Short timeouts: an unreachable server must flip the app to offline mode
  // quickly instead of freezing the cashier for a minute.
  late final Dio _dio = Dio(BaseOptions(
    baseUrl: _apiBaseUrl,
    connectTimeout: const Duration(seconds: 6),
    sendTimeout: const Duration(seconds: 20),
    receiveTimeout: const Duration(seconds: 20),
  ));
  late final ApiClient _apiClient = ApiClient(
    dio: _dio,
    credentialStore: _credentialStore,
    connectivityService: _connectivityService,
    responseCache: LocalStore(_db),
  );
  late final AuthRepository _authRepository =
      AuthRepository(dio: _dio, credentialStore: _credentialStore);
  late final AppDatabase _db = _openAppDatabase();
  late final ConnectivityService _connectivityService = ConnectivityService(serverProbe: _probeServer);

  /// Is the backend reachable? A bare, unauthenticated request with a short
  /// timeout (its own Dio, so it doesn't feed back into ApiClient).
  Future<bool> _probeServer() async {
    try {
      await Dio(BaseOptions(
        baseUrl: _apiBaseUrl,
        connectTimeout: const Duration(seconds: 4),
        receiveTimeout: const Duration(seconds: 6),
      )).get<dynamic>('/config');
      return true;
    } on DioException catch (e) {
      return e.response != null;
    }
  }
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
  // Warehouses the logged-in admin is pinned to - empty when unrestricted
  // or unknown (offline login); used by the shift-start warehouse picker.
  List<int> _warehouseIds = const [];
  // Shown as "Продавец" on the POS screen.
  String? _adminName;
  int? _adminId;
  // Empty until `_loadAccounts()` resolves - a cold start (truly no cached
  // accounts) and the brief moment before a warm start's secure-storage
  // read resolves look identical, so both correctly render the full login
  // form first; a warm start swaps to the picker a frame later.
  List<CachedAccount> _accounts = [];
  // Non-null while the PIN pad for this cached account is on screen.
  CachedAccount? _pendingPinAccount;
  // True when the admin explicitly asked for the full email/password form
  // instead of picking a cached account (new admin, or forgot their PIN).
  bool _showLoginForm = false;
  // SyncEngine.start() subscribes a connectivity listener with no dedupe of
  // its own — calling it again on every employee switch would stack a new
  // listener (and double-drain the outbox) on top of the last one.
  bool _syncStarted = false;

  @override
  void initState() {
    super.initState();
    unawaited(_kioskWindowService.enterKioskMode());
    _loadAccounts();
  }

  Future<void> _loadAccounts() async {
    final accounts = await _accountDirectory.list();
    if (!mounted || accounts.isEmpty) return;
    setState(() => _accounts = accounts);
  }

  Future<void> _onLoginSuccess(LoginResult result) async {
    // Offline login's fallback path has no fresh access token (it never
    // reached the server) — nothing to set on a cold start; this is an
    // accepted known limitation of a first offline login right after
    // install, not something to build a bootstrapping scheme for here.
    if (result.accessToken != null) {
      _apiClient.setAccessToken(result.accessToken!);
    }
    if (result.adminId != null && result.name != null) {
      final account = CachedAccount(adminId: result.adminId!, name: result.name!, image: result.image);
      await _accountDirectory.remember(account);
      _accounts = [..._accounts.where((a) => a.adminId != account.adminId), account];
    }
    if (!_syncStarted) {
      _syncStarted = true;
      await _syncEngine.start();
    }
    // Best-effort — a failed refresh just means the receipt printer falls
    // back to its last cached shop name/paper-width list (or the [58, 80]
    // default on a brand-new device), never blocks login.
    unawaited(_receiptPrinterService.refreshShopConfig());
    if (!mounted) return;
    setState(() {
      _permissions = result.permissions ?? [];
      _warehouseIds = result.warehouseIds ?? const [];
      _adminName = result.name ?? _pendingPinAccount?.name;
      _adminId = result.adminId ?? _pendingPinAccount?.adminId;
      _pendingPinAccount = null;
      _showLoginForm = false;
    });
  }

  /// Ends the current admin's shift: their backend session is revoked
  /// (handled by `performLogout` before this runs), so only the picker —
  /// never a silent resume — can bring them back.
  void _onShiftEnded() {
    setState(() {
      _permissions = null;
      _pendingPinAccount = null;
      _showLoginForm = false;
    });
  }

  /// Hands the terminal to a different admin without touching the current
  /// admin's backend session — their shift keeps running; only the PIN pad
  /// can bring this screen back to them.
  void _onSwitchEmployee() {
    setState(() {
      _permissions = null;
      _pendingPinAccount = null;
      _showLoginForm = false;
    });
  }

  Future<void> _exitApp() => _kioskWindowService.exitApp();

  @override
  void dispose() {
    _syncEngine.dispose();
    _db.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: isTestBuild ? 'Domikosha POS — ТЕСТ' : 'Domikosha POS',
      theme: buildAppTheme(),
      // A test build is marked on every screen so it's never mistaken for
      // the real cash register.
      builder: isTestBuild
          ? (context, child) => Banner(
                message: 'ТЕСТ',
                location: BannerLocation.topEnd,
                color: Colors.deepOrange,
                child: child ?? const SizedBox.shrink(),
              )
          : null,
      home: _buildHome(),
    );
  }

  Widget _buildHome() {
    if (_permissions != null) {
      return NavShell(
        permissions: _permissions!,
        warehouseIds: _warehouseIds,
        adminName: _adminName,
        adminId: _adminId,
        apiClient: _apiClient,
        db: _db,
        connectivityService: _connectivityService,
        syncEngine: _syncEngine,
        authRepository: _authRepository,
        receiptPrinterService: _receiptPrinterService,
        onLoggedOut: _onShiftEnded,
        onSwitchEmployee: _onSwitchEmployee,
      );
    }
    if (_pendingPinAccount != null) {
      return PinEntryScreen(
        account: _pendingPinAccount!,
        authRepository: _authRepository,
        onLoginSuccess: _onLoginSuccess,
        onUseEmailInstead: () => setState(() {
          _pendingPinAccount = null;
          _showLoginForm = true;
        }),
        onBack: () => setState(() => _pendingPinAccount = null),
      );
    }
    if (_accounts.isEmpty || _showLoginForm) {
      return LoginScreen(
        authRepository: _authRepository,
        onLoginSuccess: _onLoginSuccess,
        onCancel: _accounts.isEmpty ? null : () => setState(() => _showLoginForm = false),
      );
    }
    return AccountPickerScreen(
      accounts: _accounts,
      onPickAccount: (account) => setState(() => _pendingPinAccount = account),
      onAddAccount: () => setState(() => _showLoginForm = true),
      onExitApp: _exitApp,
    );
  }
}

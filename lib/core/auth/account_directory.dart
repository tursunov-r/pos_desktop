import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'credential_store.dart';
import '../config/app_config.dart';

/// Just enough to render a name/avatar tile in the startup account picker -
/// never a credential. Remembered after every successful login (password or
/// PIN) so a shift change only needs a PIN, not retyping an email.
class CachedAccount {
  const CachedAccount({required this.adminId, required this.name, this.image});

  final int adminId;
  final String name;
  final String? image;

  factory CachedAccount.fromJson(Map<String, dynamic> json) => CachedAccount(
        adminId: json['admin_id'] as int,
        name: json['name'] as String,
        image: json['image'] as String?,
      );

  Map<String, dynamic> toJson() => {'admin_id': adminId, 'name': name, 'image': image};
}

/// Device-local directory of admins who have ever logged in on this POS
/// terminal, keyed by admin id - backs the "who are you" picker shown
/// instead of the full login form once at least one account is known.
class AccountDirectory {
  AccountDirectory({SecureStorageLike? secureStorage})
      : _storage = secureStorage ?? FlutterSecureStorageAdapter(FlutterSecureStorage());

  final SecureStorageLike _storage;

  static const _key = '$storagePrefix.account_directory';

  Future<List<CachedAccount>> list() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return [];
    return (jsonDecode(raw) as List).map((e) => CachedAccount.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> remember(CachedAccount account) async {
    final accounts = await list();
    accounts.removeWhere((a) => a.adminId == account.adminId);
    accounts.add(account);
    await _save(accounts);
  }

  Future<void> forget(int adminId) async {
    final accounts = await list();
    accounts.removeWhere((a) => a.adminId == adminId);
    await _save(accounts);
  }

  Future<void> _save(List<CachedAccount> accounts) =>
      _storage.write(key: _key, value: jsonEncode(accounts.map((a) => a.toJson()).toList()));
}

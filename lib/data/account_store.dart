import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import '../src/rust/api/engine.dart';
import 'backend.dart';

/// Where the login lives between starts. Tests use another one.
abstract class AccountStore {
  /// Null if nobody is logged in.
  Future<Backend?> restore();
  Future<Backend> save(String account);
  Future<void> forget();

  /// Gets out of a state in which [restore] fails: forgets the login and deletes
  /// what this device keeps for it.
  Future<void> reset();
}

/// Encrypted with a key held by the Android Keystore.
class SecureAccountStore implements AccountStore {
  static const _key = 'account';
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  @override
  Future<Backend?> restore() async {
    final account = await _storage.read(key: _key);
    return account == null ? null : _open(account);
  }

  @override
  Future<Backend> save(String account) async {
    final backend = await _open(account);
    await _storage.write(key: _key, value: account);
    return backend;
  }

  @override
  Future<void> forget() => _storage.delete(key: _key);

  @override
  Future<void> reset() async {
    final data = await getApplicationSupportDirectory();
    final cache = await getApplicationCacheDirectory();
    for (final path in ['${data.path}/accounts', '${cache.path}/pictures']) {
      final directory = Directory(path);
      if (await directory.exists()) await directory.delete(recursive: true);
    }
    await forget();
  }

  Future<Backend> _open(String account) async {
    final Directory data = await getApplicationSupportDirectory();
    final Directory cache = await getApplicationCacheDirectory();
    return RustBackend(
      await GameEngine.open(
        account: account,
        dataDirectory: data.path,
        cacheDirectory: cache.path,
      ),
    );
  }
}

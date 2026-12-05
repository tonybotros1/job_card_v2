import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';
import 'models.dart';

/// Keeps the sign-in between launches: in the Android keystore on the phone,
/// in the browser's storage on the web.
class _Vault {
  static const _secure = FlutterSecureStorage();

  static Future<String?> read(String key) async {
    if (kIsWeb) return (await SharedPreferences.getInstance()).getString(key);
    try {
      return await _secure.read(key: key);
    } catch (_) {
      return null; // a keystore that cannot be read is treated as "signed out"
    }
  }

  static Future<void> write(String key, String? value) async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      value == null ? await prefs.remove(key) : await prefs.setString(key, value);
    } else if (value == null) {
      await _secure.delete(key: key);
    } else {
      await _secure.write(key: key, value: value);
    }
  }
}

/// Who is signed in on this device, and the tokens that prove it.
class Session extends GetxService {
  static Session get to => Get.find();

  static const _refreshKey = 'jobcard.refreshToken';
  static const _userKey = 'jobcard.user';
  static const _branchesKey = 'jobcard.branches';

  final user = Rxn<AppUser>();

  /// Every branch, for admins (who choose between them). Empty for staff.
  final branches = <Branch>[].obs;

  /// The branch an admin is looking at; null shows every branch.
  final branchFilter = RxnString();

  String? _refreshToken;
  String? _accessToken;
  DateTime _accessExpiresAt = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void>? _renewing;

  /// Called when the sign-in is no longer valid, so the app can show the sign-in page.
  void Function()? onSignedOut;

  bool get signedIn => _refreshToken != null && user.value != null;

  /// The branch id to send with list requests (`null` = whatever the user may see).
  String? get branchQuery => user.value?.isAdmin == true ? branchFilter.value : null;

  /// Restores the sign-in saved on this device, without touching the network,
  /// so the app opens at once (also offline).
  Future<void> restore() async {
    _refreshToken = await _Vault.read(_refreshKey);
    final saved = await _Vault.read(_userKey);
    if (_refreshToken == null || saved == null) {
      _refreshToken = null;
      return;
    }
    try {
      user.value = AppUser.fromJson(jsonDecode(saved) as Map<String, dynamic>);
      final savedBranches = await _Vault.read(_branchesKey);
      if (savedBranches != null) {
        branches.assignAll((jsonDecode(savedBranches) as List).map((b) => Branch.fromJson(b as Map<String, dynamic>)));
      }
    } catch (_) {
      _refreshToken = null;
    }
  }

  Future<void> signIn(String username, String password) async {
    final json = await guardNetwork(() async {
      final response = await http
          .post(
            apiUri('/auth/login'),
            headers: {'content-type': 'application/json'},
            body: jsonEncode({
              'username': username.trim(),
              'password': password,
              'client': kIsWeb ? 'web' : 'android',
            }),
          )
          .timeout(const Duration(seconds: 20));
      return decodeResponse(response) as Map<String, dynamic>;
    });
    await _accept(json);
    await loadProfile();
  }

  /// A token the API accepts right now; renews it first when it is about to expire.
  Future<String> accessToken({bool forceRenew = false}) async {
    if (_refreshToken == null) throw const ApiException(401, 'UNAUTHORIZED', 'Please sign in');
    final fresh = _accessToken != null && DateTime.now().isBefore(_accessExpiresAt);
    if (forceRenew || !fresh) {
      // Many requests may need a new token at once: they share one renewal.
      await (_renewing ??= _renew().whenComplete(() => _renewing = null));
    }
    return _accessToken!;
  }

  Future<void> _renew() async {
    try {
      final json = await guardNetwork(() async {
        final response = await http
            .post(
              apiUri('/auth/refresh'),
              headers: {'content-type': 'application/json'},
              body: jsonEncode({'refreshToken': _refreshToken}),
            )
            .timeout(const Duration(seconds: 20));
        return decodeResponse(response) as Map<String, dynamic>;
      });
      await _accept(json);
    } on ApiException catch (error) {
      // Only a clear "no" from the server ends the session; being offline does not.
      if (error.isUnauthorized) await _forget();
      rethrow;
    }
  }

  Future<void> _accept(Map<String, dynamic> json) async {
    _accessToken = json['accessToken'] as String;
    _refreshToken = json['refreshToken'] as String;
    // Renew a little early so a request never leaves with a token about to expire.
    final seconds = (json['expiresIn'] as num).toInt();
    _accessExpiresAt = DateTime.now().add(Duration(seconds: seconds - 30));
    final signedInUser = AppUser.fromJson(json['user'] as Map<String, dynamic>);
    user.value = signedInUser;
    await _Vault.write(_refreshKey, _refreshToken);
    await _Vault.write(_userKey, jsonEncode(signedInUser.toJson()));
  }

  /// Reads the profile again: name, role, and for admins the list of branches.
  Future<void> loadProfile() async {
    final json = await ApiClient.to.get('/me') as Map<String, dynamic>;
    user.value = AppUser.fromJson(json['user'] as Map<String, dynamic>);
    branches.assignAll((json['branches'] as List).map((b) => Branch.fromJson(b as Map<String, dynamic>)));
    if (branchFilter.value != null && !branches.any((b) => b.id == branchFilter.value)) branchFilter.value = null;
    await _Vault.write(_userKey, jsonEncode(user.value!.toJson()));
    await _Vault.write(_branchesKey, jsonEncode(branches.map((b) => b.toJson()).toList()));
  }

  Future<void> signOut() async {
    try {
      if (_refreshToken != null) await ApiClient.to.send('POST', '/auth/logout');
    } catch (_) {
      // Signing out works offline too; the server forgets the session when it expires.
    }
    await _forget();
  }

  Future<void> _forget() async {
    final wasSignedIn = _refreshToken != null;
    _refreshToken = null;
    _accessToken = null;
    user.value = null;
    branches.clear();
    branchFilter.value = null;
    await _Vault.write(_refreshKey, null);
    await _Vault.write(_userKey, null);
    await _Vault.write(_branchesKey, null);
    if (wasSignedIn) onSignedOut?.call();
  }
}

import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../data/api_client.dart';
import '../data/session.dart';
import '../main.dart';
import 'phone_shell.dart';

/// Push notifications on the phone: "New card added" also when the app is
/// closed. The phone gets an address (token) from Firebase Cloud Messaging and
/// tells our server; the server sends to it when a colleague adds a card.
///
/// Everything here is best effort: without Google services, without the
/// permission or offline, the rest of the app works exactly as before.
class Push extends GetxService {
  static Push get to => Get.find();

  /// Only the Android app is registered for messaging.
  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool _initialised = false;
  bool _wanted = false;
  String? _registered;
  Timer? _retry;
  StreamSubscription<String>? _tokenChanges;

  /// Call once somebody is signed in.
  Future<void> start() async {
    if (!supported) return;
    _wanted = true;
    try {
      if (!_initialised) {
        await Firebase.initializeApp();
        _initialised = true;
        // A tap on a notification while the app was in the background …
        FirebaseMessaging.onMessageOpenedApp.listen(_opened);
        // … a notification that arrives while the app is open (Android shows nothing then) …
        FirebaseMessaging.onMessage.listen(_arrivedWhileOpen);
        // … and a tap that started the app.
        final launch = await FirebaseMessaging.instance.getInitialMessage();
        if (launch != null) _opened(launch);
      }
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission();
      _tokenChanges ??= messaging.onTokenRefresh.listen(_register, onError: (_) {});
      final token = await messaging.getToken();
      if (token != null) await _register(token);
    } catch (_) {
      _retryLater();
    }
  }

  /// Call when the sign-in ends: this phone must stop receiving notifications,
  /// also when the server could not be told (signing out works offline).
  Future<void> stop() async {
    _wanted = false;
    _retry?.cancel();
    _registered = null;
    if (!_initialised) return;
    try {
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {
      // offline: the server drops the address when the sign-in expires
    }
  }

  Future<void> _register(String token) async {
    if (!_wanted || token == _registered || !Session.to.signedIn) return;
    try {
      await ApiClient.to.send('PUT', '/me/push-token', body: {'token': token});
      _registered = token;
    } catch (_) {
      _retryLater();
    }
  }

  void _retryLater() {
    _retry?.cancel();
    if (_wanted) _retry = Timer(const Duration(seconds: 45), start);
  }

  static String? _cardId(RemoteMessage message) {
    final id = message.data['cardId'];
    return message.data['kind'] == 'new_card' && id is String && id.isNotEmpty ? id : null;
  }

  void _arrivedWhileOpen(RemoteMessage message) {
    final id = _cardId(message);
    if (id == null || !Get.isRegistered<PhoneShellController>()) return;
    PhoneShellController.to.announceNewCard(id, message.notification?.body ?? '');
  }

  Future<void> _opened(RemoteMessage message) async {
    final id = _cardId(message);
    if (id == null) return;
    // When the tap started the app, the first page is not on screen yet.
    for (var i = 0; i < 50 && Get.key.currentState == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (Get.key.currentState == null || !Session.to.signedIn) return;
    if (Get.isRegistered<PhoneShellController>()) PhoneShellController.to.openedFromNotification(id);
    if (Get.currentRoute == Routes.card(id)) return;
    Get.toNamed(Routes.card(id));
  }
}

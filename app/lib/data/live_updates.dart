import 'dart:async';
import 'dart:convert';

import 'package:get/get.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../config.dart';
import 'models.dart';
import 'session.dart';

/// A live connection to the server. Every change to a card arrives here within
/// a moment, so lists and counters on all devices stay current without polling.
class LiveUpdates extends GetxService {
  static LiveUpdates get to => Get.find();

  final _changes = StreamController<CardChange>.broadcast();
  final _reconnected = StreamController<void>.broadcast();

  /// A card was created, changed or deleted.
  Stream<CardChange> get changes => _changes.stream;

  /// The connection came back after a gap: whatever is on screen may be stale.
  Stream<void> get reconnected => _reconnected.stream;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _retry;
  bool _wanted = false;
  bool _hadConnection = false;
  int _failures = 0;

  /// Opens the connection and keeps it open until [stop].
  void start() {
    if (_wanted) return;
    _wanted = true;
    _connect();
  }

  void stop() {
    _wanted = false;
    _retry?.cancel();
    _subscription?.cancel();
    _channel?.sink.close();
    _channel = null;
    _hadConnection = false;
  }

  Future<void> _connect() async {
    if (!_wanted) return;
    try {
      final token = await Session.to.accessToken();
      final base = AppConfig.apiBase.replaceFirst(RegExp('^http'), 'ws');
      final channel = WebSocketChannel.connect(Uri.parse('$base/ws?token=$token'));
      await channel.ready;
      if (!_wanted) {
        channel.sink.close();
        return;
      }
      _channel = channel;
      _failures = 0;
      if (_hadConnection) _reconnected.add(null);
      _hadConnection = true;
      _subscription = channel.stream.listen(_onMessage, onDone: _scheduleRetry, onError: (_) => _scheduleRetry());
    } catch (_) {
      _scheduleRetry();
    }
  }

  void _onMessage(dynamic message) {
    try {
      final json = jsonDecode(message as String) as Map<String, dynamic>;
      if (json['type'] == 'card') _changes.add(CardChange.fromJson(json));
    } catch (_) {
      // an unknown message is ignored
    }
  }

  void _scheduleRetry() {
    _subscription?.cancel();
    _channel = null;
    if (!_wanted) return;
    _failures += 1;
    // 2 s, 4 s, 8 s … up to 30 s between attempts.
    final seconds = (2 << (_failures - 1).clamp(0, 4)).clamp(2, 30);
    _retry?.cancel();
    _retry = Timer(Duration(seconds: seconds), _connect);
  }

  @override
  void onClose() {
    stop();
    _changes.close();
    _reconnected.close();
    super.onClose();
  }
}

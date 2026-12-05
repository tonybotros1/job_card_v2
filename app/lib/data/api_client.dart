import 'dart:async';
import 'dart:convert';

import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../config.dart';
import 'session.dart';

/// A failed request, with a message that can be shown as it is.
class ApiException implements Exception {
  const ApiException(this.status, this.code, this.message);

  /// HTTP status, or 0 when the server could not be reached at all.
  final int status;
  final String code;
  final String message;

  bool get isOffline => status == 0;
  bool get isUnauthorized => status == 401;
  bool get isNotFound => status == 404;

  static const offline = ApiException(0, 'OFFLINE', 'No connection to the server');

  @override
  String toString() => message;
}

/// Turns a response into JSON, or throws the server's own error.
dynamic decodeResponse(http.Response response) {
  dynamic body;
  try {
    body = response.body.isEmpty ? null : jsonDecode(utf8.decode(response.bodyBytes));
  } catch (_) {
    body = null;
  }
  if (response.statusCode >= 200 && response.statusCode < 300) return body;
  final error = body is Map ? body['error'] : null;
  if (error is Map) {
    throw ApiException(response.statusCode, '${error['code'] ?? 'ERROR'}', '${error['message'] ?? 'Request failed'}');
  }
  throw ApiException(response.statusCode, 'ERROR', 'The server answered with an error (${response.statusCode})');
}

/// Runs a request and maps every kind of connection failure to [ApiException.offline].
Future<T> guardNetwork<T>(Future<T> Function() request) async {
  try {
    return await request();
  } on ApiException {
    rethrow;
  } on TimeoutException {
    throw ApiException.offline;
  } catch (_) {
    // SocketException, ClientException, TLS failures, …
    throw ApiException.offline;
  }
}

Uri apiUri(String path, [Map<String, String?>? query]) {
  final clean = <String, String>{
    for (final entry in (query ?? const <String, String?>{}).entries)
      if (entry.value != null && entry.value!.isNotEmpty) entry.key: entry.value!,
  };
  final uri = Uri.parse('${AppConfig.apiBase}$path');
  return clean.isEmpty ? uri : uri.replace(queryParameters: clean);
}

/// The one place that talks to the API. Adds the sign-in to every request and
/// renews it once when the server says it has expired.
class ApiClient extends GetxService {
  static ApiClient get to => Get.find();

  final http.Client _http = http.Client();

  static const _timeout = Duration(seconds: 20);

  Future<dynamic> get(String path, {Map<String, String?>? query}) => _read(path, query);

  Future<dynamic> send(String method, String path, {Object? body, Map<String, String?>? query}) {
    return _withSignIn((token) async {
      final request = http.Request(method, apiUri(path, query))..headers['authorization'] = 'Bearer $token';
      if (body != null) {
        request.headers['content-type'] = 'application/json';
        request.body = jsonEncode(body);
      }
      final streamed = await _http.send(request).timeout(_timeout);
      return decodeResponse(await http.Response.fromStream(streamed).timeout(_timeout));
    });
  }

  /// Reads from the API. A connection the phone kept open may have died while
  /// the app was in the background or the network changed; the first request
  /// then fails at once, and a second one on a new connection succeeds.
  Future<dynamic> _read(String path, Map<String, String?>? query) async {
    try {
      return await send('GET', path, query: query);
    } on ApiException catch (error) {
      if (!error.isOffline) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return send('GET', path, query: query);
    }
  }

  /// Sends one file with optional text fields (which the server reads first).
  Future<dynamic> upload(
    String path, {
    required String filename,
    required String contentType,
    List<int>? bytes,
    String? filePath,
    Map<String, String> fields = const {},
    Duration timeout = const Duration(minutes: 3),
  }) {
    assert((bytes == null) != (filePath == null), 'give either bytes or a file path');
    return _withSignIn((token) async {
      final request = http.MultipartRequest('POST', apiUri(path))
        ..headers['authorization'] = 'Bearer $token'
        ..fields.addAll(fields);
      final type = MediaType.parse(contentType);
      request.files.add(bytes != null
          ? http.MultipartFile.fromBytes('file', bytes, filename: filename, contentType: type)
          : await http.MultipartFile.fromPath('file', filePath!, filename: filename, contentType: type));
      final streamed = await _http.send(request).timeout(timeout);
      return decodeResponse(await http.Response.fromStream(streamed).timeout(timeout));
    });
  }

  Future<dynamic> _withSignIn(Future<dynamic> Function(String token) request) {
    return guardNetwork(() async {
      final session = Session.to;
      try {
        return await request(await session.accessToken());
      } on ApiException catch (error) {
        if (!error.isUnauthorized) rethrow;
        // The access token ran out between the check and the request: renew once.
        return await request(await session.accessToken(forceRenew: true));
      }
    });
  }
}

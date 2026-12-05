import 'dart:typed_data';

import 'api_client.dart';
import 'models.dart';
import 'session.dart';

/// Everything the apps ask the server about cards.
class CardsApi {
  CardsApi._();

  static ApiClient get _api => ApiClient.to;

  /// One page of the New or Finished list; with [query] the matching cards instead.
  static Future<CardPage> list({required bool open, String? cursor, String? query}) async {
    final json = await _api.get('/cards', query: {
      'status': open ? 'open' : 'finished',
      'cursor': cursor,
      'q': query,
      'branch': Session.to.branchQuery,
    });
    return CardPage.fromJson(json as Map<String, dynamic>);
  }

  static Future<JobCard> get(String id) async => JobCard.fromJson(await _api.get('/cards/$id') as Map<String, dynamic>);

  static Future<DashboardStats> stats() async {
    final json = await _api.get('/stats', query: {'branch': Session.to.branchQuery});
    return DashboardStats.fromJson(json as Map<String, dynamic>);
  }

  /// Earlier visits of the car with this plate or chassis number.
  static Future<VehicleHistory> history({String? plate, String? vin, String? excludeCardId}) async {
    final json = await _api.get('/vehicles/lookup', query: {'plate': plate, 'vin': vin, 'exclude': excludeCardId});
    return VehicleHistory.fromJson(json as Map<String, dynamic>);
  }

  /// Creates a card. [clientId] makes a retry return the same card instead of a second one.
  static Future<JobCard> create(
    CardFields fields, {
    required String clientId,
    String? branchId,
    DateTime? createdAt,
  }) async {
    final json = await _api.send('POST', '/cards', body: {
      ...fields.toJson(),
      'clientId': clientId,
      if (branchId != null) 'branch': branchId,
      if (createdAt != null) 'createdAt': createdAt.toUtc().toIso8601String(),
    });
    return JobCard.fromJson(json as Map<String, dynamic>);
  }

  static Future<JobCard> update(String id, CardFields fields) async {
    final json = await _api.send('PATCH', '/cards/$id', body: fields.toJson());
    return JobCard.fromJson(json as Map<String, dynamic>);
  }

  static Future<JobCard> setStage(String id, Stage stage) async {
    final json = await _api.send('POST', '/cards/$id/stage', body: {'stage': stage.code});
    return JobCard.fromJson(json as Map<String, dynamic>);
  }

  static Future<void> delete(String id) => _api.send('DELETE', '/cards/$id');

  static Future<CardPhoto> addPhoto(
    String cardId,
    Uint8List jpeg, {
    required String clientId,
    required DateTime takenAt,
  }) async {
    final json = await _api.upload(
      '/cards/$cardId/photos',
      bytes: jpeg,
      filename: 'photo.jpg',
      contentType: 'image/jpeg',
      fields: {'clientId': clientId, 'takenAt': takenAt.toUtc().toIso8601String()},
    );
    return CardPhoto.fromJson(json as Map<String, dynamic>);
  }

  static Future<void> removePhoto(String cardId, String photoId) => _api.send('DELETE', '/cards/$cardId/photos/$photoId');

  static Future<void> setSignature(String cardId, Uint8List png) =>
      _api.upload('/cards/$cardId/signature', bytes: png, filename: 'signature.png', contentType: 'image/png');

  static Future<void> setVideo(String cardId, String filePath) => _api.upload(
        '/cards/$cardId/video',
        filePath: filePath,
        filename: 'video.mp4',
        contentType: 'video/mp4',
        timeout: const Duration(minutes: 15),
      );

  static Future<void> removeVideo(String cardId) => _api.send('DELETE', '/cards/$cardId/video');
}

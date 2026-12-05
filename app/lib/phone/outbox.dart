import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';

import '../data/api_client.dart';
import '../data/cards_api.dart';
import '../data/models.dart';
import '../data/session.dart';

/// A random id the server uses to recognise a retry of the same card or photo.
String newClientId() {
  final random = Random.secure();
  return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

/// Camera pictures are 3–5 MB. A 2000 px JPEG looks the same on a job card and
/// is five to ten times smaller, so it uploads much faster.
Future<Uint8List> compressPhoto(File photo) async {
  try {
    final bytes = await FlutterImageCompress.compressWithFile(
      photo.absolute.path,
      minWidth: 2000,
      minHeight: 2000,
      quality: 85,
      format: CompressFormat.jpeg,
      keepExif: false,
    );
    if (bytes != null && bytes.isNotEmpty) return bytes;
  } catch (_) {
    // fall through to the untouched file
  }
  return photo.readAsBytes();
}

class PendingPhoto {
  PendingPhoto({required this.clientId, required this.file, required this.takenAt, this.done = false});

  final String clientId;

  /// File name inside the card's folder.
  final String file;
  final DateTime takenAt;
  bool done;

  Map<String, dynamic> toJson() => {'clientId': clientId, 'file': file, 'takenAt': takenAt.toIso8601String(), 'done': done};

  factory PendingPhoto.fromJson(Map<String, dynamic> j) => PendingPhoto(
        clientId: j['clientId'] as String,
        file: j['file'] as String,
        takenAt: DateTime.parse(j['takenAt'] as String),
        done: j['done'] as bool? ?? false,
      );
}

/// A new card that has not fully reached the server yet.
class PendingCard {
  PendingCard({
    required this.clientId,
    required this.fields,
    required this.createdAt,
    required this.photos,
    this.branchId,
    this.hasSignature = false,
    this.hasVideo = false,
    this.cardId,
    this.signatureDone = false,
    this.videoDone = false,
  });

  final String clientId;
  final CardFields fields;
  final DateTime createdAt;
  final String? branchId;
  final List<PendingPhoto> photos;
  final bool hasSignature;
  final bool hasVideo;

  /// Set once the server has created the card.
  String? cardId;
  bool signatureDone;
  bool videoDone;

  /// Why the last attempt stopped; not saved to disk.
  String? lastError;

  int get photosDone => photos.where((p) => p.done).length;
  String get title => fields.vehicle;

  Map<String, dynamic> toJson() => {
        'clientId': clientId,
        'fields': fields.toJson(),
        'createdAt': createdAt.toIso8601String(),
        'branchId': branchId,
        'photos': photos.map((p) => p.toJson()).toList(),
        'hasSignature': hasSignature,
        'hasVideo': hasVideo,
        'cardId': cardId,
        'signatureDone': signatureDone,
        'videoDone': videoDone,
      };

  factory PendingCard.fromJson(Map<String, dynamic> j) => PendingCard(
        clientId: j['clientId'] as String,
        fields: CardFields.fromJson(j['fields'] as Map<String, dynamic>),
        createdAt: DateTime.parse(j['createdAt'] as String),
        branchId: j['branchId'] as String?,
        photos: (j['photos'] as List).map((p) => PendingPhoto.fromJson(p as Map<String, dynamic>)).toList(),
        hasSignature: j['hasSignature'] as bool? ?? false,
        hasVideo: j['hasVideo'] as bool? ?? false,
        cardId: j['cardId'] as String?,
        signatureDone: j['signatureDone'] as bool? ?? false,
        videoDone: j['videoDone'] as bool? ?? false,
      );
}

/// New cards wait here until every part of them is on the server.
///
/// Saving a card writes it, with its photos, to the phone first. It is then
/// uploaded at once; when there is no connection it stays here and is sent as
/// soon as the server can be reached again. Every step can be repeated safely,
/// so a card is never lost and never created twice.
class Outbox extends GetxService with WidgetsBindingObserver {
  static Outbox get to => Get.find();

  static const _signatureFile = 'signature.png';
  static const _videoFile = 'video.mp4';
  static const _parallelUploads = 3;

  final pending = <PendingCard>[].obs;

  /// The card being uploaded right now, for progress displays.
  final activeId = RxnString();

  /// Bumped whenever progress changes, so widgets watching a card rebuild.
  final tick = 0.obs;

  Directory? _root;
  Future<void>? _running;
  Timer? _retry;
  bool _started = false;

  /// Loads cards left from an earlier launch and starts sending them.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    final root = await _rootDir();
    final found = <PendingCard>[];
    await for (final entry in root.list()) {
      if (entry is! Directory) continue;
      try {
        final json = jsonDecode(await File('${entry.path}/card.json').readAsString()) as Map<String, dynamic>;
        found.add(PendingCard.fromJson(json));
      } catch (_) {
        // A folder without a readable card was never finished being written.
        await entry.delete(recursive: true);
      }
    }
    found.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    pending.assignAll(found);
    // While something waits, try again every half minute.
    _retry = Timer.periodic(const Duration(seconds: 30), (_) => flush());
    flush();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) flush();
  }

  @override
  void onClose() {
    _retry?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.onClose();
  }

  Future<Directory> _rootDir() async {
    if (_root != null) return _root!;
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/outbox');
    await dir.create(recursive: true);
    return _root = dir;
  }

  Future<Directory> _dirOf(PendingCard card) async => Directory('${(await _rootDir()).path}/${card.clientId}');

  Future<void> _save(PendingCard card) async {
    final dir = await _dirOf(card);
    final temporary = File('${dir.path}/card.json.tmp');
    await temporary.writeAsString(jsonEncode(card.toJson()), flush: true);
    await temporary.rename('${dir.path}/card.json');
    tick.value++;
  }

  /// Stores a new card on the phone. Returns once it is safe on disk.
  Future<PendingCard> add({
    required CardFields fields,
    required List<File> photos,
    String? branchId,
    Uint8List? signaturePng,
    File? video,
  }) async {
    final now = DateTime.now();
    final card = PendingCard(
      clientId: newClientId(),
      fields: fields,
      createdAt: now,
      branchId: branchId,
      hasSignature: signaturePng != null,
      hasVideo: video != null,
      photos: [
        for (var i = 0; i < photos.length; i++)
          // One millisecond apart, so the server keeps them in the order they were taken.
          PendingPhoto(clientId: newClientId(), file: 'p$i.jpg', takenAt: now.add(Duration(milliseconds: i))),
      ],
    );
    final dir = await _dirOf(card);
    await dir.create(recursive: true);
    for (var i = 0; i < photos.length; i++) {
      await photos[i].copy('${dir.path}/${card.photos[i].file}');
    }
    if (signaturePng != null) await File('${dir.path}/$_signatureFile').writeAsBytes(signaturePng, flush: true);
    if (video != null) await video.copy('${dir.path}/$_videoFile');
    await _save(card);
    pending.add(card);
    return card;
  }

  /// Sends [card] now and tells whether it reached the server completely.
  Future<bool> send(PendingCard card) async {
    await flush();
    return !pending.contains(card);
  }

  /// Sends everything that waits, oldest first. Calls while it runs join it.
  Future<void> flush() {
    if (pending.isEmpty || !Session.to.signedIn) return Future.value();
    return _running ??= _flush().whenComplete(() => _running = null);
  }

  Future<void> _flush() async {
    // Cards saved while this runs are picked up too.
    final attempted = <String>{};
    while (true) {
      final card = pending.firstWhereOrNull((c) => !attempted.contains(c.clientId));
      if (card == null) break;
      attempted.add(card.clientId);
      activeId.value = card.clientId;
      try {
        await _upload(card);
        pending.remove(card);
        await (await _dirOf(card)).delete(recursive: true);
      } on ApiException catch (e) {
        card.lastError = e.message;
        tick.value++;
        // Without a connection the next card would fail the same way.
        if (e.isOffline || e.isUnauthorized) break;
      } catch (e) {
        card.lastError = 'Could not read the saved card';
        tick.value++;
      }
    }
    activeId.value = null;
  }

  Future<void> _upload(PendingCard card) async {
    final dir = await _dirOf(card);
    card.lastError = null;

    if (card.cardId == null) {
      final created = await CardsApi.create(
        card.fields,
        clientId: card.clientId,
        branchId: card.branchId,
        createdAt: card.createdAt,
      );
      card.cardId = created.id;
      await _save(card);
    }
    final cardId = card.cardId!;

    // A few photos at a time: faster than one by one, gentle on a weak signal.
    final waiting = card.photos.where((p) => !p.done).toList();
    Future<void> worker() async {
      while (waiting.isNotEmpty) {
        final photo = waiting.removeAt(0);
        final jpeg = await compressPhoto(File('${dir.path}/${photo.file}'));
        await CardsApi.addPhoto(cardId, jpeg, clientId: photo.clientId, takenAt: photo.takenAt);
        photo.done = true;
        await _save(card);
      }
    }

    await Future.wait(List.generate(_parallelUploads, (_) => worker()));

    if (card.hasSignature && !card.signatureDone) {
      await CardsApi.setSignature(cardId, await File('${dir.path}/$_signatureFile').readAsBytes());
      card.signatureDone = true;
      await _save(card);
    }
    if (card.hasVideo && !card.videoDone) {
      await CardsApi.setVideo(cardId, '${dir.path}/$_videoFile');
      card.videoDone = true;
      await _save(card);
    }
  }

  /// Throws a waiting card away (the user chose to discard it).
  Future<void> discard(PendingCard card) async {
    pending.remove(card);
    final dir = await _dirOf(card);
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}

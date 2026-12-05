import 'dart:async';

import 'package:get/get.dart';

import '../data/api_client.dart';
import '../data/cards_api.dart';
import '../data/live_updates.dart';
import '../data/models.dart';

/// One card, for the card page on the portal and on the phone. It can start
/// from the summary a list already has, so the page is never empty.
class CardController extends GetxController {
  CardController(this.id, {JobCard? preview}) {
    card.value = preview;
  }

  final String id;

  final card = Rxn<JobCard>();
  final loading = true.obs;
  final notFound = false.obs;
  final error = RxnString();
  final saving = false.obs;

  /// Other visits of the same car, newest first.
  final visits = <JobCard>[].obs;

  StreamSubscription<CardChange>? _changes;
  Timer? _reloadTimer;

  @override
  void onInit() {
    super.onInit();
    load();
    _changes = LiveUpdates.to.changes.where((change) => change.id == id).listen((change) {
      if (change.action == 'deleted') {
        notFound.value = true;
        return;
      }
      // Photos of a new card arrive one by one: reload once they settle.
      _reloadTimer?.cancel();
      _reloadTimer = Timer(const Duration(milliseconds: 500), load);
    });
  }

  @override
  void onClose() {
    _changes?.cancel();
    _reloadTimer?.cancel();
    super.onClose();
  }

  Future<void> load() async {
    error.value = null;
    try {
      final loaded = await CardsApi.get(id);
      card.value = loaded;
      notFound.value = false;
      _loadVisits(loaded);
    } on ApiException catch (e) {
      if (e.isNotFound) {
        notFound.value = true;
      } else {
        error.value = e.message;
      }
    } finally {
      loading.value = false;
    }
  }

  Future<void> _loadVisits(JobCard loaded) async {
    try {
      final history = await CardsApi.history(
        plate: loaded.fields.plate,
        vin: loaded.fields.chassis,
        excludeCardId: loaded.id,
      );
      visits.assignAll(history.visits);
    } on ApiException {
      // The card itself is shown; the history is an extra.
    }
  }

  /// Moves the card to another stage. Returns false (with [error] set) when it fails.
  Future<bool> setStage(Stage stage) async {
    if (saving.value) return false;
    saving.value = true;
    error.value = null;
    try {
      card.value = await CardsApi.setStage(id, stage);
      return true;
    } on ApiException catch (e) {
      error.value = e.message;
      return false;
    } finally {
      saving.value = false;
    }
  }
}

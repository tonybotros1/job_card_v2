import 'dart:async';

import 'package:get/get.dart';

import '../data/api_client.dart';
import '../data/cards_api.dart';
import '../data/live_updates.dart';
import '../data/models.dart';
import '../data/session.dart';

/// Numbers and the latest cards for the portal's dashboard, kept current by
/// the live connection.
class DashboardController extends GetxController {
  final stats = Rxn<DashboardStats>();
  final loading = true.obs;
  final error = RxnString();
  final lastUpdated = Rxn<DateTime>();

  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Worker? _branchWorker;
  Timer? _debounce;

  @override
  void onInit() {
    super.onInit();
    load();
    void soon(_) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 800), load);
    }

    _subscriptions
      ..add(LiveUpdates.to.changes.listen(soon))
      ..add(LiveUpdates.to.reconnected.listen(soon));
    _branchWorker = ever(Session.to.branchFilter, (_) => load());
  }

  @override
  void onClose() {
    _debounce?.cancel();
    _branchWorker?.dispose();
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    super.onClose();
  }

  Future<void> load() async {
    loading.value = true;
    error.value = null;
    try {
      stats.value = await CardsApi.stats();
      lastUpdated.value = DateTime.now();
    } on ApiException catch (e) {
      error.value = e.message;
    } finally {
      loading.value = false;
    }
  }
}

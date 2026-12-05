import 'package:get/get.dart';

import '../data/admin_api.dart';
import '../data/api_client.dart';
import '../data/models.dart';
import '../data/session.dart';

/// "Old data": files whose card was deleted, or photos removed from a card.
/// They stay on the server until an admin selects them here and deletes them.
class OldDataController extends GetxController {
  final files = <OldFile>[].obs;
  final total = 0.obs;
  final loading = false.obs;
  final loaded = false.obs;
  final error = RxnString();

  /// Day key -> files removed that day, newest day first.
  final groups = <MapEntry<String, List<OldFile>>>[].obs;

  final selected = <String>{}.obs;
  final deleting = false.obs;

  Worker? _branchWorker;

  @override
  void onInit() {
    super.onInit();
    load();
    _branchWorker = ever(Session.to.branchFilter, (_) => load());
  }

  @override
  void onClose() {
    _branchWorker?.dispose();
    super.onClose();
  }

  Future<void> load() async {
    loading.value = true;
    error.value = null;
    selected.clear();
    try {
      final result = await AdminApi.oldFiles();
      files.assignAll(result.files);
      total.value = result.total;
      _regroup();
      loaded.value = true;
    } on ApiException catch (e) {
      error.value = e.message;
    } finally {
      loading.value = false;
    }
  }

  void _regroup() {
    final byDay = <String, List<OldFile>>{};
    for (final file in files) {
      byDay.putIfAbsent(file.dayKey, () => []).add(file);
    }
    groups.assignAll(byDay.entries.toList()..sort((a, b) => b.key.compareTo(a.key)));
  }

  void toggle(String id) => selected.contains(id) ? selected.remove(id) : selected.add(id);

  void selectDay(String dayKey, bool select) {
    final ids = files.where((f) => f.dayKey == dayKey).map((f) => f.id);
    select ? selected.addAll(ids) : selected.removeAll(ids);
  }

  void clearSelection() => selected.clear();

  /// Deletes the selected files for good. Returns how many were deleted.
  Future<int> deleteSelected() async {
    if (deleting.value || selected.isEmpty) return 0;
    deleting.value = true;
    error.value = null;
    try {
      final ids = selected.toList();
      final deleted = await AdminApi.purge(ids);
      files.removeWhere((f) => ids.contains(f.id));
      total.value = (total.value - deleted).clamp(0, 1 << 31);
      selected.clear();
      _regroup();
      return deleted;
    } on ApiException catch (e) {
      error.value = e.message;
      return 0;
    } finally {
      deleting.value = false;
    }
  }
}

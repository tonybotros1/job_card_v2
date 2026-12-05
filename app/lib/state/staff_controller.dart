import 'package:get/get.dart';

import '../data/admin_api.dart';
import '../data/api_client.dart';
import '../data/models.dart';

/// The staff page: who can sign in, to which branch, and whether they are switched on.
class StaffController extends GetxController {
  final staff = <StaffMember>[].obs;
  final branches = <Branch>[].obs;
  final loading = true.obs;
  final error = RxnString();

  @override
  void onInit() {
    super.onInit();
    load();
  }

  Future<void> load() async {
    error.value = null;
    try {
      final result = await AdminApi.staff();
      staff.assignAll(result.staff);
      branches.assignAll(result.branches);
    } on ApiException catch (e) {
      error.value = e.message;
    } finally {
      loading.value = false;
    }
  }

  String branchName(String? id) => branches.firstWhereOrNull((b) => b.id == id)?.name ?? '—';

  /// Runs a change and reloads the list. Returns the error text, or null when it worked.
  Future<String?> _run(Future<void> Function() change) async {
    try {
      await change();
      await load();
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  Future<String?> add({
    required String username,
    required String name,
    required String password,
    required String role,
    String? branchId,
  }) =>
      _run(() => AdminApi.addStaff(username: username, name: name, password: password, role: role, branchId: branchId));

  Future<String?> edit(String id, {String? name, String? role, String? branchId, String? password}) =>
      _run(() => AdminApi.updateStaff(id, name: name, role: role, branchId: branchId, password: password));

  Future<String?> setActive(String id, bool active) => _run(() => AdminApi.updateStaff(id, active: active));
}

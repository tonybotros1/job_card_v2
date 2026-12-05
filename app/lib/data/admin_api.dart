import 'api_client.dart';
import 'models.dart';
import 'session.dart';

/// Admin-only requests: employees and "Old data".
class AdminApi {
  AdminApi._();

  static ApiClient get _api => ApiClient.to;

  static Future<({List<StaffMember> staff, List<Branch> branches})> staff() async {
    final json = await _api.get('/admin/users') as Map<String, dynamic>;
    return (
      staff: (json['users'] as List).map((u) => StaffMember.fromJson(u as Map<String, dynamic>)).toList(),
      branches: (json['branches'] as List).map((b) => Branch.fromJson(b as Map<String, dynamic>)).toList(),
    );
  }

  static Future<void> addStaff({
    required String username,
    required String name,
    required String password,
    required String role,
    String? branchId,
  }) =>
      _api.send('POST', '/admin/users', body: {
        'username': username,
        'name': name,
        'password': password,
        'role': role,
        'branchId': branchId,
      });

  /// Changes only the fields that are given.
  static Future<void> updateStaff(
    String id, {
    String? name,
    String? role,
    String? branchId,
    bool? active,
    String? password,
  }) =>
      _api.send('PATCH', '/admin/users/$id', body: {
        if (name != null) 'name': name,
        if (role != null) 'role': role,
        if (branchId != null) 'branchId': branchId,
        if (active != null) 'active': active,
        if (password != null) 'password': password,
      });

  static Future<({List<OldFile> files, int total})> oldFiles() async {
    final json = await _api.get('/admin/trash', query: {'branch': Session.to.branchQuery}) as Map<String, dynamic>;
    return (
      files: (json['items'] as List).map((f) => OldFile.fromJson(f as Map<String, dynamic>)).toList(),
      total: (json['total'] as num).toInt(),
    );
  }

  /// Deletes the files for good and returns how many were removed.
  static Future<int> purge(List<String> ids) async {
    final json = await _api.send('POST', '/admin/trash/purge', body: {'ids': ids}) as Map<String, dynamic>;
    return (json['deleted'] as num).toInt();
  }
}

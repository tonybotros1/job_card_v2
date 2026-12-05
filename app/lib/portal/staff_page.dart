import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../data/models.dart';
import '../data/session.dart';
import '../state/staff_controller.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'portal_shell.dart';

/// Staff page, for admins only: who can sign in, their branch, their password.
class StaffPage extends StatelessWidget {
  const StaffPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Get.find<StaffController>();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, AppSpace.page, AppSpace.page, 12),
          child: PageHeader(
            title: 'Staff',
            subtitle: Obx(() {
              final active = c.staff.where((s) => s.active).length;
              return Text('$active active account${active == 1 ? '' : 's'}');
            }),
            actions: [
              ElevatedButton.icon(
                onPressed: () => showDialog<void>(context: context, builder: (_) => _StaffDialog(controller: c)),
                icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
                label: const Text('Add employee'),
              ),
            ],
          ),
        ),
        Expanded(
          child: Obx(() {
            if (c.loading.value) return const Center(child: CircularProgressIndicator(color: AppColors.brand));
            final err = c.error.value;
            if (err != null && c.staff.isEmpty) {
              return EmptyState(
                icon: Icons.cloud_off_outlined,
                title: 'Could not load the staff list',
                message: err,
                action: OutlinedButton(onPressed: c.load, child: const Text('Try again')),
              );
            }
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(AppSpace.page, 4, AppSpace.page, AppSpace.page),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: Column(
                    children: [
                      const _Header(),
                      for (var i = 0; i < c.staff.length; i++)
                        _Row(controller: c, member: c.staff[i], last: i == c.staff.length - 1),
                    ],
                  ),
                ),
              ),
            );
          }),
        ),
      ],
    );
  }
}

const _wRole = 90.0;
const _wSeen = 150.0;
const _wActive = 70.0;
const _wEdit = 48.0;

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.border),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(AppSpace.radius)),
      ),
      child: const Row(
        children: [
          Expanded(flex: 3, child: Text('Name', style: style)),
          Expanded(flex: 3, child: Text('User name', style: style)),
          SizedBox(width: _wRole, child: Text('Role', style: style)),
          Expanded(flex: 2, child: Text('Branch', style: style)),
          SizedBox(width: _wSeen, child: Text('Last seen', style: style)),
          SizedBox(width: _wActive, child: Text('Active', style: style)),
          SizedBox(width: _wEdit),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.controller, required this.member, required this.last});

  final StaffController controller;
  final StaffMember member;
  final bool last;

  Future<void> _setActive(BuildContext context, bool active) async {
    if (!active) {
      final ok = await confirmDialog(
        context,
        title: 'Switch off ${member.name}?',
        message: 'They are signed out on every device and cannot sign in until you switch them on again.',
        confirmLabel: 'Switch off',
        danger: true,
      );
      if (!ok) return;
    }
    final error = await controller.setActive(member.id, active);
    if (error != null && context.mounted) showToast(context, error);
  }

  @override
  Widget build(BuildContext context) {
    final isSelf = member.id == Session.to.user.value?.id;
    final style = TextStyle(fontSize: 13.5, color: member.active ? AppColors.text : AppColors.subtle);
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: const Border(
          left: BorderSide(color: AppColors.border),
          right: BorderSide(color: AppColors.border),
          bottom: BorderSide(color: AppColors.border),
        ),
        borderRadius: last ? const BorderRadius.vertical(bottom: Radius.circular(AppSpace.radius)) : null,
      ),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              isSelf ? '${member.name} (you)' : member.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(flex: 3, child: Text(member.username, maxLines: 1, overflow: TextOverflow.ellipsis, style: style)),
          SizedBox(width: _wRole, child: Text(member.role == 'admin' ? 'Admin' : 'Staff', style: style)),
          Expanded(
            flex: 2,
            child: Text(
              member.role == 'admin' ? 'All branches' : controller.branchName(member.branchId),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
          SizedBox(
            width: _wSeen,
            child: Text(
              member.lastSeenAt == null ? 'Never' : fmtDateTime(member.lastSeenAt),
              style: const TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          ),
          SizedBox(
            width: _wActive,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Switch(
                value: member.active,
                activeTrackColor: AppColors.green,
                // Nobody can lock themselves out.
                onChanged: isSelf ? null : (value) => _setActive(context, value),
              ),
            ),
          ),
          SizedBox(
            width: _wEdit,
            child: IconButton(
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_outlined, size: 18),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => _StaffDialog(controller: controller, member: member),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Add an employee, or edit one (name, role, branch, new password).
class _StaffDialog extends StatefulWidget {
  const _StaffDialog({required this.controller, this.member});

  final StaffController controller;
  final StaffMember? member;

  @override
  State<_StaffDialog> createState() => _StaffDialogState();
}

class _StaffDialogState extends State<_StaffDialog> {
  late final _name = TextEditingController(text: widget.member?.name ?? '');
  late final _username = TextEditingController(text: widget.member?.username ?? '');
  final _password = TextEditingController();
  late String _role = widget.member?.role ?? 'staff';
  late String? _branchId = widget.member?.branchId ?? widget.controller.branches.firstOrNull?.id;
  bool _busy = false;
  String? _error;

  bool get _isNew => widget.member == null;
  bool get _isSelf => widget.member?.id == Session.to.user.value?.id;

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final username = _username.text.trim().toLowerCase();
    final password = _password.text;
    String? problem;
    if (name.isEmpty) {
      problem = 'Enter the name';
    } else if (_isNew && !RegExp(r'^[a-z0-9._@-]{3,60}$').hasMatch(username)) {
      problem = 'The user name needs 3–60 letters, digits, dot, dash or @';
    } else if (_isNew && password.isEmpty) {
      problem = 'Enter a password';
    } else if (_role == 'staff' && _branchId == null) {
      problem = 'Choose a branch';
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final c = widget.controller;
    final member = widget.member;
    final error = member == null
        ? await c.add(
            username: username,
            name: name,
            password: password,
            role: _role,
            branchId: _role == 'staff' ? _branchId : null,
          )
        : await c.edit(
            member.id,
            name: name == member.name ? null : name,
            role: _role == member.role ? null : _role,
            branchId: _role == 'staff' && _branchId != member.branchId ? _branchId : null,
            password: password.isEmpty ? null : password,
          );
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _busy = false;
        _error = error;
      });
      return;
    }
    Navigator.of(context).pop();
    showToast(context, _isNew ? '$name can now sign in' : 'Saved');
  }

  @override
  Widget build(BuildContext context) {
    final branches = widget.controller.branches;
    return AlertDialog(
      title: Text(_isNew ? 'Add employee' : 'Edit ${widget.member!.name}'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 4),
              TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name'), autofocus: _isNew),
              const SizedBox(height: 12),
              TextField(
                controller: _username,
                enabled: _isNew,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'User name', helperText: 'What they type to sign in'),
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'staff', label: Text('Staff'), icon: Icon(Icons.badge_outlined, size: 18)),
                  ButtonSegment(value: 'admin', label: Text('Admin'), icon: Icon(Icons.shield_outlined, size: 18)),
                ],
                selected: {_role},
                // An admin cannot take away their own admin rights.
                onSelectionChanged: _isSelf ? null : (s) => setState(() => _role = s.first),
              ),
              const SizedBox(height: 6),
              Text(
                _role == 'admin'
                    ? 'Admins see every branch and manage staff and Old data.'
                    : 'Staff create and edit the cards of their own branch.',
                style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
              ),
              if (_role == 'staff') ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: branches.any((b) => b.id == _branchId) ? _branchId : null,
                  decoration: const InputDecoration(labelText: 'Branch'),
                  items: [for (final Branch b in branches) DropdownMenuItem(value: b.id, child: Text(b.name))],
                  onChanged: (id) => setState(() => _branchId = id),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: _isNew ? 'Password' : 'New password',
                  helperText: _isNew
                      ? 'Any letters or numbers. Give it to the employee yourself.'
                      : 'Leave empty to keep the current one. A new password signs them out everywhere.',
                  helperMaxLines: 2,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: AppColors.brandDark, fontSize: 13)),
              ],
            ],
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: [
        OutlinedButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: _busy ? null : _save,
          child: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
              : Text(_isNew ? 'Add' : 'Save'),
        ),
      ],
    );
  }
}

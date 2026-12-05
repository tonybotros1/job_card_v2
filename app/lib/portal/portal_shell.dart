import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../config.dart';
import '../data/session.dart';
import '../state/cards_list_controller.dart';
import '../state/dashboard_controller.dart';
import '../state/old_data_controller.dart';
import '../state/staff_controller.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'cards_page.dart';
import 'dashboard_page.dart';
import 'old_data_page.dart';
import 'portal_alerts.dart';
import 'staff_page.dart';

class PortalShellController extends GetxController {
  final index = 0.obs;
  final collapsed = false.obs;

  /// The menu pages visited before the current one, for the browser's Back button.
  final _visited = <int>[];

  void select(int i) {
    if (i == index.value) return;
    _visited.add(index.value);
    if (_visited.length > 50) _visited.removeAt(0);
    index.value = i;
  }

  /// The browser's Back button on a menu page: the page shown before this one,
  /// and from the first page the Dashboard. It never leaves the portal: without
  /// this the browser would walk out of the site, which looks like the page closing.
  void goBack() {
    index.value = _visited.isEmpty ? 0 : _visited.removeLast();
  }

  void toggleCollapsed() => collapsed.value = !collapsed.value;
}

class _NavItem {
  const _NavItem(this.label, this.icon, this.activeIcon, this.page);
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final Widget page;
}

const _everyone = [
  _NavItem('Dashboard', Icons.space_dashboard_outlined, Icons.space_dashboard, DashboardPage()),
  _NavItem('New cards', Icons.inbox_outlined, Icons.inbox, CardsPage(open: true)),
  _NavItem('Finished cards', Icons.task_alt_outlined, Icons.task_alt, CardsPage(open: false)),
];

const _adminOnly = [
  _NavItem('Old data', Icons.inventory_2_outlined, Icons.inventory_2, OldDataPage()),
  _NavItem('Staff', Icons.group_outlined, Icons.group, StaffPage()),
];

/// Index of the New cards page, which carries the counter badge.
const _newCardsIndex = 1;

/// The signed-in web workspace: side navigation and the pages next to it.
/// Pages live in an [IndexedStack], so switching between them never refetches.
class PortalShell extends StatelessWidget {
  const PortalShell({super.key});

  @override
  Widget build(BuildContext context) {
    final shell = Get.put(PortalShellController());
    Get.put(CardsListController(open: true), tag: 'open');
    Get.put(CardsListController(open: false), tag: 'finished');
    Get.put(DashboardController());
    Get.put(PortalAlerts());
    final isAdmin = Session.to.user.value?.isAdmin ?? false;
    if (isAdmin) {
      Get.put(OldDataController());
      Get.put(StaffController());
    }
    final items = [..._everyone, if (isAdmin) ..._adminOnly];

    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final narrow = width < AppBreakpoints.medium;
      final wide = width >= AppBreakpoints.wide;
      return PopScope(
        // The menu pages are not browser pages, so Back is handled here (an open
        // drawer or dialog closes first, as usual).
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) shell.goBack();
        },
        child: Scaffold(
          drawer: narrow ? Drawer(width: 264, child: _SideNav(items: items, expanded: true, inDrawer: true)) : null,
          body: Row(
            children: [
              if (!narrow)
                Obx(() {
                  // Read first: at a medium width `wide` is false, and an Obx that
                  // reads nothing observable is an error.
                  final collapsed = shell.collapsed.value;
                  return _SideNav(items: items, expanded: wide && !collapsed, canCollapse: wide);
                }),
              Expanded(
                child:
                    Obx(() => IndexedStack(index: shell.index.value, children: [for (final item in items) item.page])),
              ),
            ],
          ),
        ),
      );
    });
  }
}

class _SideNav extends StatelessWidget {
  const _SideNav({required this.items, required this.expanded, this.inDrawer = false, this.canCollapse = false});

  final List<_NavItem> items;
  final bool expanded;
  final bool inDrawer;
  final bool canCollapse;

  @override
  Widget build(BuildContext context) {
    final shell = Get.find<PortalShellController>();
    final openCards = Get.find<CardsListController>(tag: 'open');
    final session = Session.to;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: expanded ? 240 : 72,
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(right: BorderSide(color: AppColors.border)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            // The narrow menu has no room for side padding around the logo.
            padding: EdgeInsets.symmetric(horizontal: expanded ? 8 : 0),
            child: Row(
              mainAxisAlignment: expanded ? MainAxisAlignment.start : MainAxisAlignment.center,
              children: [
                Image.asset('assets/logo2.png', height: 36, width: 36, fit: BoxFit.contain),
                if (expanded) ...[
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Compass', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                        Text('Job Card', style: TextStyle(color: AppColors.muted, fontSize: 12)),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
          if (expanded) const _BranchSwitch(),
          const SizedBox(height: 8),
          for (var i = 0; i < items.length; i++)
            Obx(() => _NavTile(
                  item: items[i],
                  selected: shell.index.value == i,
                  expanded: expanded,
                  badge: i == _newCardsIndex ? openCards.total.value : null,
                  onTap: () {
                    shell.select(i);
                    if (inDrawer) Navigator.of(context).pop();
                  },
                )),
          const Spacer(),
          if (expanded)
            Obx(() {
              final user = session.user.value;
              if (user == null) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(user.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                    Text(
                      user.isAdmin ? 'Admin' : (user.branch?.name ?? ''),
                      style: const TextStyle(color: AppColors.muted, fontSize: 12),
                    ),
                  ],
                ),
              );
            }),
          _NavButton(
            icon: Icons.notifications_none_outlined,
            label: 'Notifications',
            expanded: expanded,
            onTap: () => showPortalAlertsDialog(context),
          ),
          if (canCollapse)
            _NavButton(
              icon: expanded ? Icons.keyboard_double_arrow_left : Icons.keyboard_double_arrow_right,
              label: 'Collapse',
              expanded: expanded,
              onTap: shell.toggleCollapsed,
            ),
          _NavButton(
            icon: Icons.logout,
            label: 'Log out',
            expanded: expanded,
            color: AppColors.brand,
            onTap: () async {
              final ok = await confirmDialog(
                context,
                title: 'Log out?',
                message: 'You will need your user name and password to sign in again.',
                confirmLabel: 'Log out',
                danger: true,
              );
              if (ok) await session.signOut();
            },
          ),
          if (expanded)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 6, 16, 4),
              child: Text('Build ${AppConfig.build}', style: TextStyle(color: AppColors.subtle, fontSize: 11)),
            ),
        ],
      ),
    );
  }
}

/// For admins: which branch the pages show. Staff see only their own branch.
class _BranchSwitch extends StatelessWidget {
  const _BranchSwitch();

  @override
  Widget build(BuildContext context) {
    final session = Session.to;
    return Obx(() {
      final branches = session.branches;
      if (session.user.value?.isAdmin != true || branches.isEmpty) return const SizedBox.shrink();
      final current = session.branchFilter.value;
      return Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
        child: PopupMenuButton<String?>(
          tooltip: 'Choose the branch',
          position: PopupMenuPosition.under,
          onSelected: (id) => session.branchFilter.value = id == '' ? null : id,
          itemBuilder: (_) => [
            const PopupMenuItem(value: '', child: Text('All branches')),
            for (final branch in branches) PopupMenuItem(value: branch.id, child: Text(branch.name)),
          ],
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: AppColors.bg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                const Icon(Icons.storefront_outlined, size: 18, color: AppColors.muted),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    branches.firstWhereOrNull((b) => b.id == current)?.name ?? 'All branches',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                ),
                const Icon(Icons.unfold_more, size: 18, color: AppColors.subtle),
              ],
            ),
          ),
        ),
      );
    });
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({
    required this.item,
    required this.selected,
    required this.expanded,
    required this.onTap,
    this.badge,
  });

  final _NavItem item;
  final bool selected;
  final bool expanded;
  final VoidCallback onTap;
  final int? badge;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.brand : AppColors.muted;
    final tile = Material(
      color: selected ? AppColors.brandTint : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        hoverColor: AppColors.hover,
        onTap: onTap,
        child: Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisAlignment: expanded ? MainAxisAlignment.start : MainAxisAlignment.center,
            children: [
              Icon(selected ? item.activeIcon : item.icon, size: 21, color: color),
              if (expanded) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    item.label,
                    style: TextStyle(
                      color: selected ? AppColors.brand : AppColors.text,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      fontSize: 14,
                    ),
                  ),
                ),
                if (badge != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: selected ? AppColors.brand : AppColors.bg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      fmtInt(badge!),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: selected ? Colors.white : AppColors.muted,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: expanded ? tile : Tooltip(message: item.label, child: tile),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.icon,
    required this.label,
    required this.expanded,
    required this.onTap,
    this.color = AppColors.muted,
  });

  final IconData icon;
  final String label;
  final bool expanded;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tile = Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        hoverColor: AppColors.hover,
        onTap: onTap,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisAlignment: expanded ? MainAxisAlignment.start : MainAxisAlignment.center,
            children: [
              Icon(icon, size: 20, color: color),
              if (expanded) ...[
                const SizedBox(width: 12),
                Text(label, style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.w500)),
              ],
            ],
          ),
        ),
      ),
    );
    return expanded ? tile : Tooltip(message: label, child: tile);
  }
}

/// Title row at the top of each page. Shows the menu button on narrow screens.
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.subtitle, this.actions = const []});

  final String title;
  final Widget? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final hasDrawer = Scaffold.maybeOf(context)?.hasDrawer ?? false;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (hasDrawer)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: IconButton(
              tooltip: 'Menu',
              icon: const Icon(Icons.menu),
              onPressed: () => Scaffold.of(context).openDrawer(),
            ),
          ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                DefaultTextStyle(style: const TextStyle(color: AppColors.muted, fontSize: 13), child: subtitle!),
              ],
            ],
          ),
        ),
        ...actions,
      ],
    );
  }
}

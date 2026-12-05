import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../data/models.dart';
import '../main.dart';
import '../state/dashboard_controller.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'portal_shell.dart';

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Get.find<DashboardController>();
    final shell = Get.find<PortalShellController>();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, AppSpace.page, AppSpace.page, 0),
          child: PageHeader(
            title: 'Dashboard',
            subtitle: Obx(() {
              final t = c.lastUpdated.value;
              return Text(t == null ? fmtDate(DateTime.now()) : 'Updated ${fmtDateTime(t)}');
            }),
            actions: [
              Obx(
                () => OutlinedButton.icon(
                  onPressed: c.loading.value ? null : c.load,
                  icon: c.loading.value
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.refresh, size: 18),
                  label: const Text('Refresh'),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpace.page),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: AppSpace.contentMaxWidth),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Obx(() {
                      final err = c.error.value;
                      if (err == null) return const SizedBox.shrink();
                      return Padding(padding: const EdgeInsets.only(bottom: 16), child: ErrorBanner(err));
                    }),
                    LayoutBuilder(builder: (context, constraints) {
                      final w = constraints.maxWidth;
                      final cols = w >= 1100 ? 4 : (w >= 640 ? 2 : 1);
                      final tileWidth = (w - AppSpace.gap * (cols - 1)) / cols;
                      return Obx(() {
                        final s = c.stats.value;
                        return Wrap(
                          spacing: AppSpace.gap,
                          runSpacing: AppSpace.gap,
                          children: [
                            SizedBox(
                              width: tileWidth,
                              child: StatTile(
                                label: 'New cards',
                                value: s?.open,
                                icon: Icons.inbox_outlined,
                                color: AppColors.brand,
                                tint: AppColors.brandTint,
                                onTap: () => shell.select(1),
                              ),
                            ),
                            SizedBox(
                              width: tileWidth,
                              child: StatTile(
                                label: 'Finished cards',
                                value: s?.finished,
                                icon: Icons.task_alt_outlined,
                                color: AppColors.green,
                                tint: AppColors.greenTint,
                                onTap: () => shell.select(2),
                              ),
                            ),
                            SizedBox(
                              width: tileWidth,
                              child: StatTile(
                                label: 'Received today',
                                value: s?.receivedToday,
                                icon: Icons.today_outlined,
                                color: AppColors.blue,
                                tint: AppColors.blueTint,
                              ),
                            ),
                            SizedBox(
                              width: tileWidth,
                              child: StatTile(
                                label: 'Received this week',
                                value: s?.receivedThisWeek,
                                icon: Icons.date_range_outlined,
                                color: AppColors.amber,
                                tint: AppColors.amberTint,
                              ),
                            ),
                          ],
                        );
                      });
                    }),
                    const SizedBox(height: AppSpace.page),
                    AppSurface(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SectionTitle(
                            'Recent cards',
                            trailing: TextButton(onPressed: () => shell.select(1), child: const Text('View new cards')),
                          ),
                          const SizedBox(height: 8),
                          Obx(() {
                            final recent = c.stats.value?.recent;
                            if (recent == null) {
                              return Column(
                                children: List.generate(
                                  4,
                                  (_) => const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 14),
                                    child: Row(
                                      children: [SkeletonLine(width: 220), Spacer(), SkeletonLine(width: 90)],
                                    ),
                                  ),
                                ),
                              );
                            }
                            if (recent.isEmpty) {
                              return const EmptyState(
                                icon: Icons.inbox_outlined,
                                title: 'No cards yet',
                                message: 'Cards added from the mobile app appear here.',
                              );
                            }
                            return Column(children: [for (final card in recent) _RecentRow(card)]);
                          }),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _RecentRow extends StatelessWidget {
  const _RecentRow(this.card);

  final JobCard card;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 640;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        hoverColor: AppColors.hover,
        onTap: () => Get.toNamed(Routes.card(card.id)),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      card.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [card.customerName, card.plate].where((s) => s.isNotEmpty).join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppColors.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              if (!narrow)
                Expanded(
                  flex: 2,
                  child: Text(fmtDateTime(card.createdAt), style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                ),
              StageChip(stage: card.stage, compact: true),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right, size: 18, color: AppColors.subtle),
            ],
          ),
        ),
      ),
    );
  }
}

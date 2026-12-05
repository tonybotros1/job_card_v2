import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/models.dart';
import '../state/old_data_controller.dart';
import '../ui/images.dart';
import '../ui/photo_viewer.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'portal_shell.dart';

/// "Old data": photos, signatures and videos that no card uses any more,
/// because their card was deleted or the photo was removed from it. Admins
/// review them here and delete them for good.
class OldDataPage extends StatelessWidget {
  const OldDataPage({super.key});

  Future<void> _confirmDelete(BuildContext context, OldDataController c) async {
    final n = c.selected.length;
    final ok = await confirmDialog(
      context,
      title: 'Delete $n file${n == 1 ? '' : 's'} for good?',
      message: 'They belong to no card. This cannot be undone.',
      confirmLabel: 'Delete $n',
      danger: true,
    );
    if (!ok || !context.mounted) return;
    final done = await c.deleteSelected();
    if (!context.mounted) return;
    showToast(context, c.error.value ?? 'Deleted $done file${done == 1 ? '' : 's'}');
  }

  @override
  Widget build(BuildContext context) {
    final c = Get.find<OldDataController>();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, AppSpace.page, AppSpace.page, 12),
          child: PageHeader(
            title: 'Old data',
            subtitle: Obx(() {
              if (!c.loaded.value) return const Text('Files that no card uses any more');
              final shown = c.files.length;
              final total = c.total.value;
              return Text(total == 0
                  ? 'Every file on the server belongs to a card'
                  : '${fmtInt(total)} file${total == 1 ? '' : 's'} without a card'
                      '${shown < total ? ' · showing the latest ${fmtInt(shown)}' : ''}');
            }),
            actions: [
              Obx(() {
                final n = c.selected.length;
                if (n == 0) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Row(
                    children: [
                      TextButton(onPressed: c.clearSelection, child: const Text('Clear selection')),
                      const SizedBox(width: 4),
                      ElevatedButton.icon(
                        onPressed: c.deleting.value ? null : () => _confirmDelete(context, c),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: Text('Delete $n selected'),
                      ),
                    ],
                  ),
                );
              }),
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
          child: Obx(() {
            final err = c.error.value;
            if (!c.loaded.value) {
              if (err != null) {
                return EmptyState(
                  icon: Icons.cloud_off_outlined,
                  title: 'Could not load the list',
                  message: err,
                  action: OutlinedButton(onPressed: c.load, child: const Text('Try again')),
                );
              }
              return const Center(child: CircularProgressIndicator(color: AppColors.brand));
            }
            if (c.files.isEmpty) {
              return const EmptyState(
                icon: Icons.check_circle_outline,
                title: 'No old files',
                message: 'When a card is deleted or a photo is removed from a card, the files wait here '
                    'until you delete them for good.',
              );
            }
            final groups = c.groups;
            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(AppSpace.page, 4, AppSpace.page, AppSpace.page),
              itemCount: groups.length,
              itemBuilder: (context, i) => _DayGroup(controller: c, dayKey: groups[i].key, files: groups[i].value),
            );
          }),
        ),
      ],
    );
  }
}

class _DayGroup extends StatelessWidget {
  const _DayGroup({required this.controller, required this.dayKey, required this.files});

  final OldDataController controller;
  final String dayKey;
  final List<OldFile> files;

  void _open(BuildContext context, OldFile file) {
    if (file.kind == 'video') {
      launchUrl(Uri.parse(file.view), webOnlyWindowName: '_blank');
      return;
    }
    final pictures = files.where((f) => f.kind != 'video').toList();
    showPhotoViewer(
      context,
      initialIndex: pictures.indexOf(file),
      photos: [
        for (final f in pictures)
          ViewerPhoto(
            view: f.view,
            thumb: f.thumb,
            original: f.view,
            caption: [f.cardTitle, f.plate, if (f.takenAt != null) 'taken ${fmtDateTime(f.takenAt)}']
                .where((s) => s.isNotEmpty)
                .join(' · '),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.gap),
      child: AppSurface(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Obx(() {
              final selectedHere = files.where((f) => controller.selected.contains(f.id)).length;
              final all = selectedHere == files.length;
              return Row(
                children: [
                  const Icon(Icons.event_outlined, size: 16, color: AppColors.subtle),
                  const SizedBox(width: 6),
                  Text('Removed ${fmtDate(DateTime.tryParse(dayKey))}',
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  const SizedBox(width: 8),
                  Text(
                    '${files.length} file${files.length == 1 ? '' : 's'}'
                    '${selectedHere > 0 ? ' · $selectedHere selected' : ''}',
                    style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => controller.selectDay(dayKey, !all),
                    child: Text(all ? 'Unselect day' : 'Select day'),
                  ),
                ],
              );
            }),
            const SizedBox(height: 10),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 150,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
              ),
              itemCount: files.length,
              itemBuilder: (context, i) => _FileTile(
                key: ValueKey(files[i].id),
                controller: controller,
                file: files[i],
                onOpen: () => _open(context, files[i]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FileTile extends StatelessWidget {
  const _FileTile({super.key, required this.controller, required this.file, required this.onOpen});

  final OldDataController controller;
  final OldFile file;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final isVideo = file.kind == 'video';
    final isSignature = file.kind == 'signature';
    return Obx(() {
      final selected = controller.selected.contains(file.id);
      return Tooltip(
        message: [file.cardTitle, file.plate].where((s) => s.isNotEmpty).join('\n'),
        waitDuration: const Duration(milliseconds: 600),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: onOpen,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: isVideo
                      ? const ColoredBox(
                          color: AppColors.text,
                          child: Icon(Icons.videocam_outlined, color: Colors.white70, size: 36),
                        )
                      : ColoredBox(
                          color: isSignature ? Colors.white : AppColors.bg,
                          child: AppImage(file.thumb, fit: isSignature ? BoxFit.contain : BoxFit.cover),
                        ),
                ),
                if (isVideo || isSignature)
                  Positioned(
                    right: 6,
                    top: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(999)),
                      child: Text(
                        file.kind,
                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                if (selected)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.brand, width: 3),
                          color: AppColors.brand.withValues(alpha: 0.15),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  left: 6,
                  top: 6,
                  child: GestureDetector(
                    onTap: () => controller.toggle(file.id),
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: selected ? AppColors.brand : Colors.white.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: selected ? AppColors.brand : AppColors.border),
                      ),
                      child: Icon(
                        selected ? Icons.check : Icons.check_box_outline_blank,
                        size: 16,
                        color: selected ? Colors.white : AppColors.subtle,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: const BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.vertical(bottom: Radius.circular(10)),
                    ),
                    child: Text(
                      file.plate.isNotEmpty ? file.plate : file.cardTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }
}

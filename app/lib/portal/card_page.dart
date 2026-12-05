import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/models.dart';
import '../main.dart';
import '../state/card_controller.dart';
import '../ui/card_sections.dart';
import '../ui/images.dart';
import '../ui/photo_viewer.dart';
import '../ui/share.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

/// A card on the portal: everything about it, to look at. Cards are created
/// and changed in the phone app. Opened as `/card/<id>`, so the page survives
/// a refresh and its address can be sent to someone.
class PortalCardPage extends StatelessWidget {
  const PortalCardPage({super.key, required this.id, this.preview});

  final String id;

  /// The summary the list already had, shown until the whole card arrives.
  final JobCard? preview;

  @override
  Widget build(BuildContext context) {
    final c = Get.put(CardController(id, preview: preview), tag: id);
    // Opened with nothing behind it (a link, a reload): Back goes to the cards
    // instead of out of the portal.
    final hasPageBehind = Navigator.of(context).canPop();

    return PopScope(
      canPop: hasPageBehind,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goHome();
      },
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: Obx(() {
          final card = c.card.value;
          if (c.notFound.value) {
            return EmptyState(
              icon: Icons.search_off,
              title: 'Card not found',
              message: 'It may have been deleted in the mobile app.',
              action: ElevatedButton(onPressed: _goHome, child: const Text('Back to cards')),
            );
          }
          if (card == null) {
            if (c.loading.value) return const Center(child: CircularProgressIndicator(color: AppColors.brand));
            return EmptyState(
              icon: Icons.error_outline,
              title: c.error.value ?? 'Could not load this card',
              action: ElevatedButton(onPressed: c.load, child: const Text('Try again')),
            );
          }
          return Column(
            children: [
              _Header(card: card),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpace.page),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: AppSpace.contentMaxWidth),
                      child: LayoutBuilder(builder: (context, constraints) {
                        final twoColumns = constraints.maxWidth >= 1000;
                        final info = _InfoColumn(card: card, controller: c);
                        final photos = _PhotosPanel(card: card);
                        if (!twoColumns) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [info, const SizedBox(height: AppSpace.gap), photos],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(width: 400, child: info),
                            const SizedBox(width: AppSpace.gap),
                            Expanded(child: photos),
                          ],
                        );
                      }),
                    ),
                  ),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }
}

void _goHome() => Get.offAllNamed(Routes.home);

class _Header extends StatelessWidget {
  const _Header({required this.card});

  final JobCard card;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 760;
    final actions = <Widget>[
      OutlinedButton.icon(
        // The summary from a list has no phone or chassis number yet.
        onPressed: !card.isComplete
            ? null
            : () async {
                await Clipboard.setData(ClipboardData(text: card.shareText));
                if (context.mounted) showToast(context, 'Card details copied');
              },
        icon: const Icon(Icons.copy_outlined, size: 18),
        label: const Text('Copy'),
      ),
      const SizedBox(width: 8),
      OutlinedButton.icon(
        onPressed: () => shareCard(context, card),
        icon: const Icon(Icons.share_outlined, size: 18),
        label: const Text('Share'),
      ),
    ];

    return Container(
      padding: EdgeInsets.symmetric(horizontal: AppSpace.page, vertical: narrow ? 12 : 14),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back),
                onPressed: () => Navigator.of(context).canPop() ? Get.back() : _goHome(),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: SelectableText(
                            card.title,
                            maxLines: 1,
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 10),
                        StageChip(stage: card.stage, compact: true),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (card.plate.isNotEmpty) 'Plate ${card.plate}',
                        if (card.receivedOn.isNotEmpty) 'Received ${card.receivedOn}',
                        if (card.createdBy != null) 'by ${card.createdBy}',
                      ].join(' · '),
                      style: const TextStyle(color: AppColors.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              if (!narrow) ...actions,
            ],
          ),
          if (narrow) ...[
            const SizedBox(height: 10),
            SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: actions)),
          ],
        ],
      ),
    );
  }
}

class _InfoColumn extends StatelessWidget {
  const _InfoColumn({required this.card, required this.controller});

  final JobCard card;
  final CardController controller;

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: AppSpace.gap);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CustomerSection(card: card),
        gap,
        VehicleSection(card: card),
        gap,
        ReadingsSection(card: card),
        if (card.stageHistory.isNotEmpty) ...[gap, StageHistorySection(card: card)],
        if (card.fields.comments.isNotEmpty) ...[gap, CommentsSection(card: card)],
        if (card.signatureUrl.isNotEmpty) ...[gap, SignatureSection(card: card)],
        if (card.videoUrl.isNotEmpty) ...[
          gap,
          AppSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionTitle('Video'),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => launchUrl(Uri.parse(card.videoUrl), webOnlyWindowName: '_blank'),
                  icon: const Icon(Icons.play_circle_outline, size: 18),
                  label: const Text('Play the video'),
                ),
              ],
            ),
          ),
        ],
        Obx(() {
          final visits = controller.visits;
          if (visits.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: AppSpace.gap),
            child: VisitsSection(
                visits: visits.toList(), onOpen: (visit) => Get.toNamed(Routes.card(visit.id), arguments: visit)),
          );
        }),
      ],
    );
  }
}

class _PhotosPanel extends StatelessWidget {
  const _PhotosPanel({required this.card});

  final JobCard card;

  @override
  Widget build(BuildContext context) {
    final count = card.photoCount;
    final groups = groupPhotosByDay(card.photos);
    // One flat list in display order, so the viewer steps through every photo.
    final all = <ViewerPhoto>[];
    final indexOf = <String, int>{};
    for (final group in groups) {
      for (final photo in group.photos) {
        indexOf[photo.id] = all.length;
        all.add(ViewerPhoto.of(photo, caption: group.label));
      }
    }
    return AppSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(
            'Photos',
            trailing: Text(
              count == 0 ? 'None' : '$count photo${count == 1 ? '' : 's'}',
              style: const TextStyle(color: AppColors.muted, fontSize: 13),
            ),
          ),
          const SizedBox(height: 12),
          if (count == 0)
            const EmptyState(
              icon: Icons.photo_library_outlined,
              title: 'No photos',
              message: 'Photos taken in the mobile app appear here, grouped by day.',
            )
          else if (!card.isComplete)
            // Opened from a list: the cover is known, the rest arrives in a moment.
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator(color: AppColors.brand)),
            )
          else
            for (final group in groups) ...[
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 10),
                child: Row(
                  children: [
                    const Icon(Icons.event_outlined, size: 16, color: AppColors.subtle),
                    const SizedBox(width: 6),
                    Text(group.label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                    const SizedBox(width: 8),
                    Text('${group.photos.length}', style: const TextStyle(color: AppColors.subtle, fontSize: 12)),
                  ],
                ),
              ),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 170,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                itemCount: group.photos.length,
                itemBuilder: (context, i) {
                  final photo = group.photos[i];
                  return MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () => showPhotoViewer(context, photos: all, initialIndex: indexOf[photo.id] ?? 0),
                      child: ClipRRect(borderRadius: BorderRadius.circular(10), child: AppImage.thumb(photo)),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}

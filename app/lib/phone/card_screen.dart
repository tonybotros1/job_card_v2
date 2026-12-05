import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/models.dart';
import '../main.dart';
import '../state/card_controller.dart';
import '../ui/card_sections.dart';
import '../ui/images.dart';
import '../ui/share.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'photo_gallery_screen.dart';

/// A card on the phone: photos, shortcuts to the customer, the workshop stage,
/// and everything written on the card. Opened as `/card/<id>`.
class CardScreen extends StatelessWidget {
  const CardScreen({super.key, required this.id, this.preview});

  final String id;

  /// The summary the list already had, shown until the whole card arrives.
  final JobCard? preview;

  @override
  Widget build(BuildContext context) {
    final c = Get.put(CardController(id, preview: preview), tag: id);

    return Obx(() {
      final card = c.card.value;
      if (c.notFound.value || card == null) {
        return Scaffold(
          backgroundColor: AppColors.bg,
          appBar: AppBar(title: const Text('Card')),
          body: c.notFound.value
              ? const EmptyState(icon: Icons.search_off, title: 'This card no longer exists')
              : c.loading.value
                  ? const Center(child: CircularProgressIndicator(color: AppColors.brand))
                  : EmptyState(
                      icon: Icons.cloud_off_outlined,
                      title: 'Could not load this card',
                      message: c.error.value,
                      action: OutlinedButton(onPressed: c.load, child: const Text('Try again')),
                    ),
        );
      }
      const gap = SizedBox(height: 12);
      return Scaffold(
        backgroundColor: AppColors.bg,
        appBar: AppBar(
          title: Text(card.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            TextButton.icon(
              // Editing needs the whole card, which arrives a moment after the page opens.
              onPressed: card.isComplete ? () => Get.toNamed(Routes.editCard(card.id), arguments: card) : null,
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('Edit'),
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: RefreshIndicator(
          color: AppColors.brand,
          onRefresh: c.load,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _PhotosStrip(card: card),
              gap,
              _ActionRow(card: card),
              gap,
              _StagePicker(card: card, controller: c, saving: c.saving.value),
              gap,
              CustomerSection(card: card),
              gap,
              VehicleSection(card: card),
              gap,
              ReadingsSection(card: card),
              if (card.fields.comments.isNotEmpty) ...[gap, CommentsSection(card: card)],
              if (card.signatureUrl.isNotEmpty) ...[gap, SignatureSection(card: card)],
              if (card.videoUrl.isNotEmpty) ...[
                gap,
                AppSurface(
                  child: Row(
                    children: [
                      const Expanded(child: SectionTitle('Video')),
                      OutlinedButton.icon(
                        onPressed: () => Get.toNamed(Routes.video, arguments: card.videoUrl),
                        icon: const Icon(Icons.play_arrow, size: 18),
                        label: const Text('Play'),
                      ),
                    ],
                  ),
                ),
              ],
              if (card.stageHistory.isNotEmpty) ...[gap, StageHistorySection(card: card)],
              if (c.visits.isNotEmpty) ...[
                gap,
                VisitsSection(
                  visits: c.visits.toList(),
                  onOpen: (visit) => Get.toNamed(Routes.card(visit.id), arguments: visit, preventDuplicates: false),
                ),
              ],
              const SizedBox(height: 24),
            ],
          ),
        ),
      );
    });
  }
}

/// Where the car is in the workshop. Tapping a stage moves the card there;
/// "Delivered" finishes it.
class _StagePicker extends StatelessWidget {
  const _StagePicker({required this.card, required this.controller, required this.saving});

  final JobCard card;
  final CardController controller;

  /// A stage change is on its way to the server.
  final bool saving;

  Future<void> _set(BuildContext context, Stage stage) async {
    if (stage == card.stage || saving) return;
    if (stage == Stage.delivered) {
      final ok = await confirmDialog(
        context,
        title: 'Car delivered?',
        message: '${card.title} moves to Finished cards.',
        confirmLabel: 'Delivered',
      );
      if (!ok) return;
    }
    final done = await controller.setStage(stage);
    if (!done && context.mounted) showToast(context, controller.error.value ?? 'Could not change the stage');
  }

  @override
  Widget build(BuildContext context) {
    return AppSurface(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(
            'Stage',
            trailing: saving
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.brand))
                : null,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final stage in Stage.values)
                _StageOption(stage: stage, selected: stage == card.stage, onTap: () => _set(context, stage)),
            ],
          ),
        ],
      ),
    );
  }
}

class _StageOption extends StatelessWidget {
  const _StageOption({required this.stage, required this.selected, required this.onTap});
  final Stage stage;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (color, tint) = stageColors(stage);
    return Material(
      color: selected ? tint : AppColors.surface,
      shape: StadiumBorder(side: BorderSide(color: selected ? color : AppColors.border, width: selected ? 1.5 : 1)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[Icon(Icons.check, size: 15, color: color), const SizedBox(width: 5)],
              Text(
                stage.label,
                style: TextStyle(
                  color: selected ? color : AppColors.text,
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Call, WhatsApp and Share shortcuts for the customer of this card.
class _ActionRow extends StatelessWidget {
  const _ActionRow({required this.card});

  final JobCard card;

  /// Digits only, with a UAE local prefix turned into the international form
  /// WhatsApp expects (05x… -> 9715x…).
  String? _whatsAppNumber(String phone) {
    var digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return null;
    if (digits.startsWith('00')) digits = digits.substring(2);
    if (digits.startsWith('0')) digits = '971${digits.substring(1)}';
    return digits.length >= 9 ? digits : null;
  }

  Future<void> _open(BuildContext context, Uri uri, String failure) async {
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && context.mounted) showToast(context, failure);
    } catch (_) {
      if (context.mounted) showToast(context, failure);
    }
  }

  @override
  Widget build(BuildContext context) {
    final phone = card.fields.phone.trim();
    final wa = _whatsAppNumber(phone);
    final compact = OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14));
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            style: compact,
            onPressed: phone.isEmpty ? null : () => _open(context, Uri(scheme: 'tel', path: phone), 'No phone app available'),
            icon: const Icon(Icons.phone_outlined, size: 18),
            label: const FittedBox(child: Text('Call')),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            style: compact,
            onPressed: wa == null
                ? null
                : () => _open(
                      context,
                      Uri.parse('https://wa.me/$wa?text=${Uri.encodeComponent(card.shareText)}'),
                      'WhatsApp is not available',
                    ),
            icon: const Icon(Icons.chat_outlined, size: 18),
            label: const FittedBox(child: Text('WhatsApp')),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            style: compact,
            onPressed: () => shareCard(context, card),
            icon: const Icon(Icons.share_outlined, size: 18),
            label: const FittedBox(child: Text('Share')),
          ),
        ),
      ],
    );
  }
}

/// A strip of the first photos; "See all" opens the full grid.
class _PhotosStrip extends StatelessWidget {
  const _PhotosStrip({required this.card});

  final JobCard card;

  @override
  Widget build(BuildContext context) {
    // Until the whole card has loaded, the cover from the list stands in.
    final photos = card.isComplete ? card.photos : [if (card.cover != null) card.cover!];
    final shown = photos.take(10).toList();
    return AppSurface(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(
            'Photos',
            trailing: card.photoCount == 0
                ? const Text('None', style: TextStyle(color: AppColors.muted, fontSize: 13))
                : TextButton(
                    onPressed: card.isComplete ? () => Get.toNamed(Routes.cardPhotos(card.id), arguments: card) : null,
                    child: Text('See all ${card.photoCount}'),
                  ),
          ),
          if (shown.isNotEmpty) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 110,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: shown.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, i) => GestureDetector(
                  onTap: card.isComplete
                      ? () => Get.toNamed(Routes.gallery, arguments: PhotoGalleryArgs(photos: photos, initialIndex: i))
                      : null,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(width: 110, height: 110, child: AppImage.thumb(shown[i])),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

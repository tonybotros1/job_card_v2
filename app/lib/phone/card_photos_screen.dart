import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../data/models.dart';
import '../main.dart';
import '../ui/card_sections.dart';
import '../ui/images.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'photo_gallery_screen.dart';

/// All photos of a card, grouped by the day they were taken. Thumbnails show
/// here; a tap opens the photo full-screen.
class CardPhotosScreen extends StatelessWidget {
  const CardPhotosScreen({super.key, this.card});

  final JobCard? card;

  @override
  Widget build(BuildContext context) {
    final photos = card?.photos ?? const <CardPhoto>[];
    final groups = groupPhotosByDay(photos);
    // The order on screen, so swiping in the gallery follows it.
    final ordered = [for (final group in groups) ...group.photos];
    final captions = [for (final group in groups) for (final _ in group.photos) group.label];

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(title: const Text('Photos')),
      body: photos.isEmpty
          ? const EmptyState(icon: Icons.photo_library_outlined, title: 'No photos')
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: groups.length,
              itemBuilder: (context, index) {
                final group = groups[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.event_outlined, size: 16, color: AppColors.subtle),
                          const SizedBox(width: 6),
                          Text(group.label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                          const SizedBox(width: 8),
                          Text('${group.photos.length}', style: const TextStyle(color: AppColors.subtle, fontSize: 12)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      GridView.builder(
                        physics: const NeverScrollableScrollPhysics(),
                        shrinkWrap: true,
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: 6,
                          mainAxisSpacing: 6,
                        ),
                        itemCount: group.photos.length,
                        itemBuilder: (context, i) {
                          final photo = group.photos[i];
                          return GestureDetector(
                            onTap: () => Get.toNamed(
                              Routes.gallery,
                              arguments: PhotoGalleryArgs(
                                photos: ordered,
                                initialIndex: ordered.indexOf(photo),
                                captions: captions,
                              ),
                            ),
                            child: ClipRRect(borderRadius: BorderRadius.circular(10), child: AppImage.thumb(photo)),
                          );
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

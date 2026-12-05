import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/models.dart';
import '../ui/images.dart';
import '../ui/theme.dart';

/// What the gallery shows: the photos, the one to start on, and a caption per photo.
class PhotoGalleryArgs {
  const PhotoGalleryArgs({required this.photos, this.initialIndex = 0, this.captions});
  final List<CardPhoto> photos;
  final int initialIndex;
  final List<String>? captions;
}

/// Full-screen viewer: swipe between photos, pinch to zoom, rotate. It shows
/// the screen-size copy, with the thumbnail underneath until that has loaded;
/// the original opens from the menu.
class PhotoGalleryScreen extends StatefulWidget {
  const PhotoGalleryScreen({super.key});

  @override
  State<PhotoGalleryScreen> createState() => _PhotoGalleryScreenState();
}

class _PhotoGalleryScreenState extends State<PhotoGalleryScreen> {
  late final PhotoGalleryArgs args;
  late final PageController _page;
  late int _index;
  final Map<int, int> _quarterTurns = {};

  @override
  void initState() {
    super.initState();
    final a = Get.arguments;
    args = a is PhotoGalleryArgs ? a : const PhotoGalleryArgs(photos: []);
    _index = args.photos.isEmpty ? 0 : args.initialIndex.clamp(0, args.photos.length - 1);
    _page = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  ImageProvider _provider(String url) => CachedNetworkImageProvider(url, cacheManager: PictureCache.instance);

  @override
  Widget build(BuildContext context) {
    final photos = args.photos;
    final total = photos.length;
    final caption = args.captions != null && _index < args.captions!.length ? args.captions![_index] : null;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        shape: const Border(),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(total == 0 ? 'Photo' : '${_index + 1} / $total',
                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
            if (caption != null && caption.isNotEmpty)
              Text(caption, style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Rotate',
            icon: const Icon(Icons.rotate_right, color: Colors.white),
            onPressed: () => setState(() => _quarterTurns[_index] = ((_quarterTurns[_index] ?? 0) + 1) % 4),
          ),
          if (total > 0)
            IconButton(
              tooltip: 'Open the original',
              icon: const Icon(Icons.open_in_new, color: Colors.white),
              onPressed: () => launchUrl(Uri.parse(photos[_index].original), mode: LaunchMode.externalApplication),
            ),
        ],
      ),
      body: total == 0
          ? const Center(child: Text('No photo', style: TextStyle(color: Colors.white70)))
          : PhotoViewGallery.builder(
              pageController: _page,
              itemCount: total,
              onPageChanged: (i) => setState(() => _index = i),
              scrollPhysics: const BouncingScrollPhysics(),
              backgroundDecoration: const BoxDecoration(color: Colors.black),
              builder: (context, i) {
                final photo = photos[i];
                return PhotoViewGalleryPageOptions.customChild(
                  minScale: PhotoViewComputedScale.contained,
                  maxScale: PhotoViewComputedScale.covered * 4,
                  child: RotatedBox(
                    quarterTurns: _quarterTurns[i] ?? 0,
                    child: Image(
                      image: _provider(photo.view),
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      // The thumbnail is already on the phone: show it at once, sharpen when ready.
                      frameBuilder: (context, child, frame, loadedAtOnce) => frame != null
                          ? child
                          : Stack(
                              fit: StackFit.expand,
                              children: [
                                Image(image: _provider(photo.thumb), fit: BoxFit.contain),
                                const Center(
                                  child: SizedBox(
                                    width: 28,
                                    height: 28,
                                    child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.brand),
                                  ),
                                ),
                              ],
                            ),
                      errorBuilder: (_, __, ___) =>
                          const Center(child: Icon(Icons.broken_image_outlined, color: Colors.white54, size: 48)),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

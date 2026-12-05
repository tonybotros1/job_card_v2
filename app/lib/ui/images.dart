import 'dart:async';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import '../data/models.dart';
import 'theme.dart';

/// Disk cache for pictures on the phone. A picture's address never changes
/// once it is stored on the server, so a downloaded picture stays valid and is
/// kept for a long time. (In the browser the browser's own cache does this.)
class PictureCache {
  PictureCache._();

  static final CacheManager instance = CacheManager(
    Config('jobCardPictures', stalePeriod: const Duration(days: 90), maxNrOfCacheObjects: 12000),
  );
}

/// A picture from the server. While it loads, [preview] is shown - either the
/// tiny blurred preview that came with the card, or a smaller size that is
/// already on the device - so the layout never jumps and nothing flashes grey.
///
/// A picture that fails to load (weak Wi-Fi in the workshop) is tried again by
/// itself a few times; after that a tap tries once more.
class AppImage extends StatefulWidget {
  const AppImage(
    this.url, {
    super.key,
    this.preview,
    this.previewUrl,
    this.fit = BoxFit.cover,
    this.empty = const ColoredBox(color: AppColors.bg),
  });

  /// Thumbnail of a card photo, with its blurred preview.
  AppImage.thumb(CardPhoto photo, {Key? key, BoxFit fit = BoxFit.cover})
      : this(photo.thumb, key: key ?? ValueKey(photo.id), preview: photo.placeholder, fit: fit);

  final String url;

  /// Tiny blurred preview, decoded from the card data.
  final Uint8List? preview;

  /// A smaller version that is usually cached already (shown under the big one).
  final String? previewUrl;
  final BoxFit fit;

  /// Shown when there is nothing to preview.
  final Widget empty;

  @override
  State<AppImage> createState() => _AppImageState();
}

class _AppImageState extends State<AppImage> {
  /// Waits before each automatic retry.
  static const _retryAfter = [Duration(seconds: 2), Duration(seconds: 6), Duration(seconds: 15)];

  int _attempt = 0;
  Timer? _retry;

  @override
  void didUpdateWidget(AppImage old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) {
      _retry?.cancel();
      _retry = null;
      _attempt = 0;
    }
  }

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  void _tryAgain() {
    _retry?.cancel();
    _retry = null;
    if (mounted) setState(() => _attempt++);
  }

  /// Called while building the error state, so only a timer is started here.
  Widget _failed() {
    if (_attempt < _retryAfter.length) {
      _retry ??= Timer(_retryAfter[_attempt], _tryAgain);
      return _placeholder();
    }
    return GestureDetector(
      onTap: () => setState(() => _attempt = 0),
      child: const ColoredBox(
        color: AppColors.bg,
        child: Center(child: Icon(Icons.refresh, color: AppColors.subtle)),
      ),
    );
  }

  Widget _placeholder() {
    final previewUrl = widget.previewUrl;
    if (previewUrl != null && previewUrl.isNotEmpty) {
      return CachedNetworkImage(
        imageUrl: previewUrl,
        cacheManager: PictureCache.instance,
        fit: widget.fit,
        fadeInDuration: Duration.zero,
        placeholder: (_, __) => _blur(),
        errorWidget: (_, __, ___) => _blur(),
      );
    }
    return _blur();
  }

  Widget _blur() {
    final bytes = widget.preview;
    if (bytes == null) return widget.empty;
    // 16 pixels stretched with smooth filtering reads as a soft blur.
    return Image.memory(bytes, fit: widget.fit, filterQuality: FilterQuality.medium, gaplessPlayback: true);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.url.isEmpty) return _placeholder();
    return CachedNetworkImage(
      // A new key makes a fresh attempt after a failure.
      key: ValueKey(_attempt),
      imageUrl: widget.url,
      cacheManager: PictureCache.instance,
      fit: widget.fit,
      fadeInDuration: const Duration(milliseconds: 160),
      fadeOutDuration: const Duration(milliseconds: 80),
      placeholder: (_, __) => _placeholder(),
      errorWidget: (_, __, ___) => _failed(),
    );
  }
}

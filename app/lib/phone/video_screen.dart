import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:video_player/video_player.dart';

import '../ui/theme.dart';

/// Plays the video of a card. The address of the video is the route argument.
class VideoScreen extends StatefulWidget {
  const VideoScreen({super.key});

  @override
  State<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends State<VideoScreen> {
  VideoPlayerController? _player;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    final url = Get.arguments is String ? Get.arguments as String : '';
    if (url.isEmpty) {
      _failed = true;
      return;
    }
    final player = VideoPlayerController.networkUrl(Uri.parse(url));
    _player = player;
    player.initialize().then((_) {
      if (!mounted) return;
      setState(() {});
      player.play();
    }).catchError((_) {
      if (mounted) setState(() => _failed = true);
    });
    player.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    final ready = player != null && player.value.isInitialized;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        shape: const Border(),
        title: const Text('Video', style: TextStyle(color: Colors.white)),
      ),
      body: Center(
        child: _failed
            ? const Text('This video cannot be played', style: TextStyle(color: Colors.white70))
            : !ready
                ? const CircularProgressIndicator(color: AppColors.brand)
                : GestureDetector(
                    onTap: () => player.value.isPlaying ? player.pause() : player.play(),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        AspectRatio(aspectRatio: player.value.aspectRatio, child: VideoPlayer(player)),
                        if (!player.value.isPlaying)
                          Container(
                            decoration: const BoxDecoration(color: Colors.black45, shape: BoxShape.circle),
                            padding: const EdgeInsets.all(12),
                            child: const Icon(Icons.play_arrow, color: Colors.white, size: 56),
                          ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: VideoProgressIndicator(
                            player,
                            allowScrubbing: true,
                            colors: const VideoProgressColors(playedColor: AppColors.brand),
                          ),
                        ),
                      ],
                    ),
                  ),
      ),
    );
  }
}

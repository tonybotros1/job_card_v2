import 'package:flutter/material.dart';

import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// The saving screen: what is happening and how many photos have gone up.
class UploadProgressView extends StatelessWidget {
  const UploadProgressView({super.key, required this.stage, required this.done, required this.total});

  final String stage;
  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final double? overall = total > 0 ? (done / total).clamp(0.0, 1.0) : null;
    return Container(
      color: AppColors.bg,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: AppSurface(
          padding: const EdgeInsets.fromLTRB(28, 32, 28, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset('assets/logo2.png', height: 56),
              const SizedBox(height: 20),
              const Text('Saving the card', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(
                stage.isEmpty ? 'Please keep the app open' : stage,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.muted, fontSize: 13),
              ),
              const SizedBox(height: 22),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: overall,
                  minHeight: 8,
                  color: AppColors.brand,
                  backgroundColor: AppColors.bg,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                total > 0 ? '$done of $total photos' : 'Almost done…',
                style: const TextStyle(color: AppColors.subtle, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

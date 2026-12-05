import 'package:flutter/material.dart';

import '../data/models.dart';
import 'images.dart';
import 'theme.dart';
import 'widgets.dart';

/// The blocks of a card page, shared by the portal and the phone so both show
/// a card the same way.

class CustomerSection extends StatelessWidget {
  const CustomerSection({super.key, required this.card});
  final JobCard card;

  @override
  Widget build(BuildContext context) {
    return AppSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Customer'),
          const SizedBox(height: 6),
          InfoRow(label: 'Name', value: card.fields.customerName, icon: Icons.person_outline),
          InfoRow(label: 'Phone', value: card.fields.phone, icon: Icons.phone_outlined),
          InfoRow(label: 'E-mail', value: card.fields.email, icon: Icons.mail_outline),
        ],
      ),
    );
  }
}

class VehicleSection extends StatelessWidget {
  const VehicleSection({super.key, required this.card});
  final JobCard card;

  @override
  Widget build(BuildContext context) {
    return AppSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Vehicle'),
          const SizedBox(height: 6),
          InfoRow(label: 'Brand', value: card.fields.brand, icon: Icons.directions_car_outlined),
          InfoRow(label: 'Model', value: card.fields.model, icon: Icons.directions_car_filled_outlined),
          InfoRow(label: 'Trim', value: card.fields.trim, icon: Icons.label_outline),
          InfoRow(label: 'Year', value: card.fields.year, icon: Icons.calendar_today_outlined),
          InfoRow(label: 'Plate number', value: card.fields.plate, icon: Icons.pin_outlined),
          InfoRow(label: 'Chassis number', value: card.fields.chassis, icon: Icons.tag),
          InfoRow(label: 'Colour', value: card.fields.color, icon: Icons.palette_outlined),
          InfoRow(label: 'Received on', value: card.fields.receivedOn, icon: Icons.event_outlined),
        ],
      ),
    );
  }
}

class ReadingsSection extends StatelessWidget {
  const ReadingsSection({super.key, required this.card});
  final JobCard card;

  @override
  Widget build(BuildContext context) {
    final typed = card.fields.mileage;
    final mileage = int.tryParse(typed.replaceAll(RegExp(r'[^0-9]'), ''));
    final fuel = card.fields.fuel.clamp(0, 100).toDouble();
    return AppSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Readings'),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _Reading(
                  label: 'Mileage',
                  value: mileage == null ? (typed.isEmpty ? '—' : typed) : '${fmtInt(mileage)} km',
                ),
              ),
              const SizedBox(width: 16),
              Expanded(child: _Reading(label: 'Fuel', value: '${fuel.toStringAsFixed(0)}%')),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: fuel / 100,
              minHeight: 8,
              color: AppColors.brand,
              backgroundColor: AppColors.bg,
            ),
          ),
        ],
      ),
    );
  }
}

class _Reading extends StatelessWidget {
  const _Reading({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 12, fontWeight: FontWeight.w500)),
        const SizedBox(height: 4),
        SelectableText(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, height: 1.1)),
      ],
    );
  }
}

class CommentsSection extends StatelessWidget {
  const CommentsSection({super.key, required this.card});
  final JobCard card;

  @override
  Widget build(BuildContext context) {
    return AppSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Comments'),
          const SizedBox(height: 10),
          SelectableText(card.fields.comments, style: const TextStyle(fontSize: 14, height: 1.5, color: AppColors.text)),
        ],
      ),
    );
  }
}

class SignatureSection extends StatelessWidget {
  const SignatureSection({super.key, required this.card});
  final JobCard card;

  @override
  Widget build(BuildContext context) {
    return AppSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Customer signature'),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Container(
              color: Colors.white,
              height: 120,
              child: AppImage(card.signatureUrl, fit: BoxFit.contain, empty: const SizedBox()),
            ),
          ),
        ],
      ),
    );
  }
}

/// The stages the car has been through, with the time and who moved it.
class StageHistorySection extends StatelessWidget {
  const StageHistorySection({super.key, required this.card});
  final JobCard card;

  @override
  Widget build(BuildContext context) {
    final history = card.stageHistory;
    return AppSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Progress'),
          const SizedBox(height: 10),
          for (var i = 0; i < history.length; i++)
            _StageLine(change: history[i], last: i == history.length - 1),
        ],
      ),
    );
  }
}

class _StageLine extends StatelessWidget {
  const _StageLine({required this.change, required this.last});
  final StageChange change;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final (color, _) = stageColors(change.stage);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 18,
            child: Column(
              children: [
                const SizedBox(height: 4),
                Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                if (!last) Expanded(child: Container(width: 2, color: AppColors.border)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(change.stage.label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                  Text(
                    [fmtDateTime(change.at), if (change.by != null) change.by!].join(' · '),
                    style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Earlier (and later) visits of the same car.
class VisitsSection extends StatelessWidget {
  const VisitsSection({super.key, required this.visits, required this.onOpen});
  final List<JobCard> visits;
  final ValueChanged<JobCard> onOpen;

  @override
  Widget build(BuildContext context) {
    return AppSurface(
      padding: const EdgeInsets.fromLTRB(20, 20, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(
            'Other visits of this car',
            trailing: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text('${visits.length}', style: const TextStyle(color: AppColors.muted, fontSize: 13)),
            ),
          ),
          const SizedBox(height: 6),
          for (final visit in visits)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => onOpen(visit),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: visit.cover == null
                            ? const ColoredBox(
                                color: AppColors.bg,
                                child: Icon(Icons.directions_car_outlined, size: 20, color: AppColors.subtle),
                              )
                            : AppImage.thumb(visit.cover!),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(visit.receivedOn, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                          Text(
                            [visit.title, visit.customerName].where((s) => s.isNotEmpty).join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                    StageChip(stage: visit.stage, compact: true),
                    const Icon(Icons.chevron_right, size: 18, color: AppColors.subtle),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Photos of one day, for the grouped photo grids.
class PhotoDay {
  const PhotoDay({required this.label, required this.photos});
  final String label;
  final List<CardPhoto> photos;
}

/// Groups photos by the day they were taken, newest day first.
List<PhotoDay> groupPhotosByDay(List<CardPhoto> photos) {
  final byDay = <String, List<CardPhoto>>{};
  for (final photo in photos) {
    byDay.putIfAbsent(photo.dayKey, () => []).add(photo);
  }
  final keys = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final key in keys)
      PhotoDay(label: key.isEmpty ? 'Other' : fmtDate(DateTime.tryParse(key)), photos: byDay[key]!),
  ];
}

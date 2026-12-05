import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:get/get.dart';

import '../data/models.dart';
import '../main.dart';
import '../state/cards_list_controller.dart';
import '../ui/images.dart';
import '../ui/share.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'portal_shell.dart';

/// New cards / Finished cards list with search and a grid / table toggle.
class CardsPage extends StatefulWidget {
  const CardsPage({super.key, required this.open});

  final bool open;

  @override
  State<CardsPage> createState() => _CardsPageState();
}

class _CardsPageState extends State<CardsPage> {
  late final CardsListController c = Get.find<CardsListController>(tag: widget.open ? 'open' : 'finished');
  final _search = TextEditingController();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final pos = _scroll.position;
      if (pos.pixels > pos.maxScrollExtent - 900) c.loadMore();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.open ? 'New cards' : 'Finished cards';
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.page, AppSpace.page, AppSpace.page, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: title,
                subtitle: Obx(() {
                  final total = c.total.value;
                  if (c.query.value.isNotEmpty) {
                    return Text(c.searching.value ? 'Searching…' : '${fmtInt(c.results.length)} cards match');
                  }
                  return Text(total == null ? '' : '${fmtInt(total)} cards');
                }),
                actions: [
                  Obx(
                    () => SegmentedButton<bool>(
                      showSelectedIcon: false,
                      style: ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        side: const WidgetStatePropertyAll(BorderSide(color: AppColors.border)),
                        backgroundColor: WidgetStateProperty.resolveWith(
                          (s) => s.contains(WidgetState.selected) ? AppColors.brandTint : AppColors.surface,
                        ),
                        foregroundColor: WidgetStateProperty.resolveWith(
                          (s) => s.contains(WidgetState.selected) ? AppColors.brand : AppColors.muted,
                        ),
                      ),
                      segments: const [
                        ButtonSegment(value: true, icon: Icon(Icons.grid_view, size: 18), tooltip: 'Grid'),
                        ButtonSegment(value: false, icon: Icon(Icons.table_rows_outlined, size: 18), tooltip: 'Table'),
                      ],
                      selected: {c.gridView.value},
                      onSelectionChanged: (s) => c.setGridView(s.first),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: SearchField(
                  controller: _search,
                  hint: 'Search by brand, model, plate, chassis, phone, date or customer',
                  onChanged: c.onQueryChanged,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Obx(() {
            final searchMode = c.query.value.isNotEmpty;
            final list = searchMode ? c.results : c.cards;
            final error = c.error.value;
            if (c.loading.value && list.isEmpty) {
              return const Center(child: CircularProgressIndicator(color: AppColors.brand));
            }
            if (searchMode && c.searching.value && list.isEmpty) {
              return const Center(child: CircularProgressIndicator(color: AppColors.brand));
            }
            if (list.isEmpty) {
              if (error != null) {
                return EmptyState(
                  icon: Icons.cloud_off_outlined,
                  title: 'Could not load the cards',
                  message: error,
                  action: OutlinedButton.icon(
                    onPressed: c.reload,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Try again'),
                  ),
                );
              }
              return EmptyState(
                icon: searchMode ? Icons.search_off : Icons.inbox_outlined,
                title: searchMode ? 'No cards match' : 'No $title',
                message: searchMode
                    ? 'Try another brand, plate number, date or customer name.'
                    : 'Cards added from the mobile app appear here.',
              );
            }
            return CustomScrollView(
              controller: _scroll,
              // Build (and so start loading the covers of) the rows just below the
              // screen, so pictures are already there when they scroll into view.
              scrollCacheExtent: const ScrollCacheExtent.pixels(1200),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(AppSpace.page, 4, AppSpace.page, 8),
                  sliver: c.gridView.value ? _grid(list) : _table(list),
                ),
                SliverToBoxAdapter(child: _footer()),
              ],
            );
          }),
        ),
      ],
    );
  }

  Widget _grid(List<JobCard> list) {
    // Four posters per row on desktop; fewer as the window narrows.
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 1100 ? 4 : (width >= 820 ? 3 : (width >= 560 ? 2 : 1));
    return SliverGrid.builder(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        mainAxisExtent: _posterHeight,
        crossAxisSpacing: AppSpace.gap,
        mainAxisSpacing: AppSpace.gap,
      ),
      itemCount: list.length,
      itemBuilder: (context, i) => _CardTile(list[i], key: ValueKey(list[i].id)),
    );
  }

  Widget _table(List<JobCard> list) {
    return SliverMainAxisGroup(
      slivers: [
        const SliverToBoxAdapter(child: _TableHeader()),
        SliverList.builder(
          itemCount: list.length,
          itemBuilder: (context, i) => _TableRow(list[i], key: ValueKey(list[i].id), last: i == list.length - 1),
        ),
      ],
    );
  }

  Widget _footer() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.page, 8, AppSpace.page, AppSpace.page),
      child: Center(
        child: Obx(() {
          // Read the observables first: Obx needs at least one on every build.
          final searchMode = c.query.value.isNotEmpty;
          final loadingMore = c.loadingMore.value;
          final hasMore = c.hasMore.value;
          final loaded = c.cards.length;
          if (searchMode) return const SizedBox.shrink();
          if (loadingMore) {
            return const Padding(
              padding: EdgeInsets.all(8),
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.brand),
              ),
            );
          }
          if (hasMore) return OutlinedButton(onPressed: c.loadMore, child: const Text('Load more'));
          return Text('All ${fmtInt(loaded)} cards loaded', style: const TextStyle(color: AppColors.subtle, fontSize: 13));
        }),
      ),
    );
  }
}

void _openCard(JobCard card) => Get.toNamed(Routes.card(card.id), arguments: card);

const _coverHeight = 190.0;
const _posterHeight = _coverHeight + 84;

/// Poster-style card: cover photo with the title over it, details underneath.
class _CardTile extends StatelessWidget {
  const _CardTile(this.card, {super.key});

  final JobCard card;

  @override
  Widget build(BuildContext context) {
    return HoverCard(
      onTap: () => _openCard(card),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Cover(card: card),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 6, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.person_outline, size: 15, color: AppColors.subtle),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        card.customerName.isEmpty ? 'No customer name' : card.customerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppColors.muted, fontSize: 13),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    if (card.plate.isNotEmpty) ...[PlateTag(card.plate), const SizedBox(width: 8)],
                    Expanded(
                      child: Text(
                        card.receivedOn,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Share with customer',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                      iconSize: 18,
                      icon: const Icon(Icons.share_outlined),
                      onPressed: () => shareCard(context, card),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.card});

  final JobCard card;

  @override
  Widget build(BuildContext context) {
    final cover = card.cover;
    final hasPhoto = cover != null;
    return SizedBox(
      height: _coverHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (cover != null)
            AppImage.thumb(cover)
          else
            const ColoredBox(
              color: AppColors.bg,
              child: Center(child: Icon(Icons.directions_car_outlined, size: 40, color: AppColors.subtle)),
            ),
          // Dark gradient so the title stays readable on any photo.
          if (hasPhoto)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.35, 1],
                    colors: [Colors.transparent, Colors.black.withValues(alpha: 0.72)],
                  ),
                ),
              ),
            ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 10,
            child: Text(
              card.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: hasPhoto ? Colors.white : AppColors.text,
                fontSize: 16,
                fontWeight: FontWeight.w700,
                height: 1.2,
                shadows: hasPhoto ? const [Shadow(color: Colors.black45, blurRadius: 6)] : null,
              ),
            ),
          ),
          Positioned(left: 10, top: 10, child: StageChip(stage: card.stage, compact: true)),
          if (card.photoCount > 1)
            Positioned(
              right: 10,
              top: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.photo_library_outlined, size: 13, color: Colors.white),
                    const SizedBox(width: 4),
                    Text(
                      '${card.photoCount}',
                      style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600),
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

const _colVehicle = 3;
const _colCustomer = 3;
const _colPlate = 2;
const _colColour = 2;
const _colDate = 2;
const _colStage = 150.0;

class _TableHeader extends StatelessWidget {
  const _TableHeader();

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.muted);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.border),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(AppSpace.radius)),
      ),
      child: const Row(
        children: [
          Expanded(flex: _colVehicle, child: Text('Vehicle', style: style)),
          Expanded(flex: _colCustomer, child: Text('Customer', style: style)),
          Expanded(flex: _colPlate, child: Text('Plate', style: style)),
          Expanded(flex: _colColour, child: Text('Colour', style: style)),
          Expanded(flex: _colDate, child: Text('Received', style: style)),
          SizedBox(width: _colStage, child: Text('Stage', style: style)),
          SizedBox(width: 40),
        ],
      ),
    );
  }
}

class _TableRow extends StatelessWidget {
  const _TableRow(this.card, {super.key, required this.last});
  final JobCard card;
  final bool last;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 13.5, color: AppColors.text);
    const mutedStyle = TextStyle(fontSize: 13.5, color: AppColors.muted);
    Widget cell(int flex, String text, TextStyle textStyle) =>
        Expanded(flex: flex, child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: textStyle));
    return Material(
      color: AppColors.surface,
      child: InkWell(
        hoverColor: AppColors.hover,
        onTap: () => _openCard(card),
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            border: const Border(
              left: BorderSide(color: AppColors.border),
              right: BorderSide(color: AppColors.border),
              bottom: BorderSide(color: AppColors.border),
            ),
            borderRadius: last ? const BorderRadius.vertical(bottom: Radius.circular(AppSpace.radius)) : null,
          ),
          child: Row(
            children: [
              cell(_colVehicle, card.title, style.copyWith(fontWeight: FontWeight.w600)),
              cell(_colCustomer, card.customerName, style),
              cell(_colPlate, card.plate, style),
              cell(_colColour, card.fields.color, mutedStyle),
              cell(_colDate, card.receivedOn, mutedStyle),
              SizedBox(
                width: _colStage,
                child: Align(alignment: Alignment.centerLeft, child: StageChip(stage: card.stage, compact: true)),
              ),
              SizedBox(
                width: 40,
                child: IconButton(
                  tooltip: 'Share with customer',
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  icon: const Icon(Icons.share_outlined),
                  onPressed: () => shareCard(context, card),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

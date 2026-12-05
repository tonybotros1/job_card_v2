import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:get/get.dart';

import '../data/models.dart';
import '../data/session.dart';
import '../main.dart';
import '../state/cards_list_controller.dart';
import '../ui/images.dart';
import '../ui/share.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'outbox.dart';

/// A tab of the phone app: cards in the workshop (Home) or finished cards (Done).
class CardsListScreen extends StatelessWidget {
  const CardsListScreen({super.key, required this.open});

  final bool open;

  Future<void> _confirmLogout(BuildContext context) async {
    final waiting = Outbox.to.pending.length;
    final ok = await confirmDialog(
      context,
      title: 'Log out?',
      message: waiting == 0
          ? 'You will need your user name and password to sign in again.'
          : '$waiting card${waiting == 1 ? ' is' : 's are'} still waiting to upload. '
              'They stay on this phone and upload after the next sign-in.',
      confirmLabel: 'Log out',
      danger: true,
    );
    if (ok) await Session.to.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final cards = Get.find<CardsListController>(tag: open ? 'open' : 'finished');
    final color = open ? AppColors.brand : AppColors.green;
    final tint = open ? AppColors.brandTint : AppColors.greenTint;
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Obx(() {
          final total = cards.total.value;
          return Row(
            children: [
              Text(open ? 'New cards' : 'Finished cards'),
              if (total != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(999)),
                  child: Text(fmtInt(total), style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
                ),
              ],
            ],
          );
        }),
        actions: [
          const _BranchMenu(),
          IconButton(
            tooltip: 'Search',
            onPressed: () => showSearch(context: context, delegate: CardSearch(cards)),
            icon: const Icon(Icons.search),
          ),
          if (open)
            IconButton(
              tooltip: 'Log out',
              onPressed: () => _confirmLogout(context),
              icon: const Icon(Icons.logout, color: AppColors.brand),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: Obx(() {
        if (cards.loading.value && cards.cards.isEmpty) {
          return const Center(child: CircularProgressIndicator(color: AppColors.brand));
        }
        return RefreshIndicator(
          color: AppColors.brand,
          onRefresh: () async {
            await Outbox.to.flush();
            await cards.reload();
          },
          child: _CardList(controller: cards, showPending: open),
        );
      }),
    );
  }
}

/// For admins on the phone: which branch the lists show.
class _BranchMenu extends StatelessWidget {
  const _BranchMenu();

  @override
  Widget build(BuildContext context) {
    final session = Session.to;
    return Obx(() {
      if (session.user.value?.isAdmin != true || session.branches.isEmpty) return const SizedBox.shrink();
      final current = session.branchFilter.value;
      return PopupMenuButton<String>(
        tooltip: 'Choose the branch',
        icon: Icon(Icons.storefront_outlined, color: current == null ? AppColors.muted : AppColors.brand),
        onSelected: (id) => session.branchFilter.value = id.isEmpty ? null : id,
        itemBuilder: (_) => [
          CheckedPopupMenuItem(value: '', checked: current == null, child: const Text('All branches')),
          for (final branch in session.branches)
            CheckedPopupMenuItem(value: branch.id, checked: current == branch.id, child: Text(branch.name)),
        ],
      );
    });
  }
}

/// The scrolling list: cards waiting to upload first, then the cards from the
/// server, more of them as you scroll.
class _CardList extends StatefulWidget {
  const _CardList({required this.controller, required this.showPending});

  final CardsListController controller;
  final bool showPending;

  @override
  State<_CardList> createState() => _CardListState();
}

class _CardListState extends State<_CardList> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final pos = _scroll.position;
      if (pos.pixels > pos.maxScrollExtent - 800) widget.controller.loadMore();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Obx(() {
      final cards = c.cards;
      final error = c.error.value;
      final pending = widget.showPending ? Outbox.to.pending.toList() : const <PendingCard>[];
      // Rebuild when a waiting card makes progress or starts uploading.
      Outbox.to.tick.value;
      Outbox.to.activeId.value;
      final top = <Widget>[
        if (error != null) ErrorBanner(error, onRetry: c.reload),
        for (final card in pending) _PendingTile(card: card),
      ];
      if (cards.isEmpty) {
        // Always scrollable, so pull-to-refresh works with nothing to scroll.
        return ListView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            for (final widget in top) Padding(padding: const EdgeInsets.only(bottom: 12), child: widget),
            if (error == null && pending.isEmpty)
              SizedBox(
                height: 360,
                child: EmptyState(
                  icon: c.open ? Icons.inbox_outlined : Icons.task_alt_outlined,
                  title: c.open ? 'No new cards' : 'No finished cards',
                  message: c.open
                      ? 'Cards you add appear here until the car is delivered.'
                      : 'Cards of delivered cars appear here.',
                ),
              ),
          ],
        );
      }
      return ListView.separated(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        // Start loading the covers of the next cards before they scroll into view.
        scrollCacheExtent: const ScrollCacheExtent.pixels(900),
        itemCount: top.length + cards.length + 1,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (context, i) {
          if (i < top.length) return top[i];
          final index = i - top.length;
          if (index == cards.length) return _Footer(controller: c);
          return CardTile(key: ValueKey(cards[index].id), card: cards[index]);
        },
      );
    });
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.controller});
  final CardsListController controller;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final loadingMore = controller.loadingMore.value;
      final hasMore = controller.hasMore.value;
      final loaded = controller.cards.length;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: loadingMore
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.brand),
                )
              : hasMore
                  ? OutlinedButton(onPressed: controller.loadMore, child: const Text('Load more'))
                  : Text('All ${fmtInt(loaded)} cards loaded', style: const TextStyle(color: AppColors.subtle, fontSize: 13)),
        ),
      );
    });
  }
}

/// A new card that is still on this phone only.
class _PendingTile extends StatelessWidget {
  const _PendingTile({required this.card});
  final PendingCard card;

  @override
  Widget build(BuildContext context) {
    final outbox = Outbox.to;
    final uploading = outbox.activeId.value == card.clientId;
    final total = card.photos.length;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: AppColors.amberTint,
        borderRadius: BorderRadius.circular(AppSpace.radius),
        border: Border.all(color: AppColors.amber.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          uploading
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.amber))
              : const Icon(Icons.cloud_upload_outlined, color: AppColors.amber),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  card.title.isEmpty ? 'New card' : card.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                ),
                const SizedBox(height: 2),
                Text(
                  uploading
                      ? (total == 0 ? 'Uploading…' : 'Uploading · ${card.photosDone} of $total photos')
                      : 'Saved on this phone · waiting for the connection',
                  style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
                ),
              ],
            ),
          ),
          if (!uploading) TextButton(onPressed: outbox.flush, child: const Text('Send now')),
        ],
      ),
    );
  }
}

/// Search over the whole list, answered by the server as you type.
class CardSearch extends SearchDelegate<void> {
  CardSearch(this.controller) : super(searchFieldLabel: 'Brand, plate, chassis, phone or customer');

  final CardsListController controller;

  @override
  ThemeData appBarTheme(BuildContext context) {
    final theme = Theme.of(context);
    return theme.copyWith(
      appBarTheme: theme.appBarTheme.copyWith(titleTextStyle: const TextStyle(fontSize: 16, color: AppColors.text)),
      inputDecorationTheme: const InputDecorationTheme(
        border: InputBorder.none,
        hintStyle: TextStyle(color: AppColors.subtle, fontSize: 16),
      ),
    );
  }

  @override
  List<Widget>? buildActions(BuildContext context) =>
      [if (query.isNotEmpty) IconButton(onPressed: () => query = '', icon: const Icon(Icons.close))];

  @override
  Widget? buildLeading(BuildContext context) => IconButton(
        onPressed: () {
          controller.onQueryChanged('');
          close(context, null);
        },
        icon: const Icon(Icons.arrow_back),
      );

  @override
  Widget buildResults(BuildContext context) => buildSuggestions(context);

  @override
  Widget buildSuggestions(BuildContext context) {
    // Changing observables during a build is not allowed, so do it right after.
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.onQueryChanged(query));
    if (query.trim().isEmpty) {
      return const EmptyState(
        icon: Icons.search,
        title: 'Search cards',
        message: 'Type a brand, plate, chassis number, phone, date or customer name.',
      );
    }
    return Obx(() {
      final results = controller.results;
      if (controller.searching.value && results.isEmpty) {
        return const Center(child: CircularProgressIndicator(color: AppColors.brand));
      }
      if (results.isEmpty) return const EmptyState(icon: Icons.search_off, title: 'No cards match');
      return ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: results.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (context, i) => CardTile(key: ValueKey(results[i].id), card: results[i]),
      );
    });
  }
}

/// A card in a list on the phone.
class CardTile extends StatelessWidget {
  const CardTile({super.key, required this.card});

  final JobCard card;

  @override
  Widget build(BuildContext context) {
    final cover = card.cover;
    return Material(
      color: AppColors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSpace.radius),
        side: const BorderSide(color: AppColors.border),
      ),
      child: InkWell(
        onTap: () => Get.toNamed(Routes.card(card.id), arguments: card),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 96,
                  height: 96,
                  child: cover == null
                      ? const ColoredBox(
                          color: AppColors.bg,
                          child: Icon(Icons.directions_car_outlined, color: AppColors.subtle, size: 32),
                        )
                      : AppImage.thumb(cover),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      card.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, height: 1.2),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      card.customerName.isEmpty ? 'No customer name' : card.customerName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppColors.muted, fontSize: 13),
                    ),
                    const SizedBox(height: 6),
                    StageChip(stage: card.stage, compact: true),
                    const SizedBox(height: 2),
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
                        if (card.photoCount > 1) ...[
                          const Icon(Icons.photo_library_outlined, size: 14, color: AppColors.subtle),
                          const SizedBox(width: 3),
                          Text('${card.photoCount}', style: const TextStyle(color: AppColors.subtle, fontSize: 12)),
                          const SizedBox(width: 4),
                        ],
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
        ),
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../data/api_client.dart';
import '../data/cards_api.dart';
import '../data/live_updates.dart';
import '../data/models.dart';
import '../data/session.dart';

/// One list of cards: New (open) or Finished. Used by the portal and the phone.
///
/// The first page arrives in one request and more pages load on scroll. Search
/// runs on the server. Changes made on any device arrive through the live
/// connection and are folded into what is on screen.
class CardsListController extends GetxController with WidgetsBindingObserver {
  CardsListController({required this.open});

  /// `true` = cards still in the workshop, `false` = delivered cards.
  final bool open;

  static const _searchDebounce = Duration(milliseconds: 250);
  static const _refreshDebounce = Duration(milliseconds: 400);

  final cards = <JobCard>[].obs;
  final loading = true.obs;
  final loadingMore = false.obs;
  final hasMore = false.obs;
  final total = RxnInt();
  final error = RxnString();

  final query = ''.obs;
  final searching = false.obs;
  final results = <JobCard>[].obs;

  /// Portal only: poster grid (default) or table.
  final gridView = true.obs;

  String? _cursor;
  Timer? _searchTimer;
  Timer? _refreshTimer;
  int _searchRun = 0;
  int _loadRun = 0;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Worker? _branchWorker;

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    load();
    _subscriptions
      ..add(LiveUpdates.to.changes.listen(_onChange))
      ..add(LiveUpdates.to.reconnected.listen((_) => refreshQuietly()));
    // An admin switched to another branch: show that branch's cards.
    _branchWorker = ever(Session.to.branchFilter, (_) => reload());
  }

  /// Back from the background: changes made meanwhile may have been missed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refreshQuietly();
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchTimer?.cancel();
    _refreshTimer?.cancel();
    _branchWorker?.dispose();
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    super.onClose();
  }

  /// Loads the first page. Shows the spinner only when nothing is on screen yet.
  Future<void> load() async {
    final run = ++_loadRun;
    if (cards.isEmpty) loading.value = true;
    error.value = null;
    try {
      final page = await CardsApi.list(open: open);
      if (run != _loadRun) return;
      cards.assignAll(page.items);
      _cursor = page.nextCursor;
      hasMore.value = page.nextCursor != null;
      total.value = page.total;
    } on ApiException catch (e) {
      if (run != _loadRun) return;
      error.value = e.message;
    } finally {
      if (run == _loadRun) loading.value = false;
    }
  }

  /// Pull-to-refresh and "Try again": start over from the first page.
  Future<void> reload() async {
    cards.clear();
    _cursor = null;
    await load();
    if (query.value.isNotEmpty) _search(query.value);
  }

  /// Re-reads the first page quietly and keeps the pages already scrolled to.
  Future<void> refreshQuietly() async {
    if (loading.value) return;
    final run = ++_loadRun;
    try {
      final page = await CardsApi.list(open: open);
      if (run != _loadRun) return;
      total.value = page.total;
      final last = page.items.isEmpty ? null : page.items.last;
      if (page.nextCursor == null || last == null) {
        cards.assignAll(page.items);
        _cursor = null;
        hasMore.value = false;
        return;
      }
      // Cards older than the fresh page were loaded by scrolling: keep them.
      final fresh = {for (final card in page.items) card.id};
      final older = cards.where((c) => !fresh.contains(c.id) && c.createdAt.isBefore(last.createdAt));
      final hadMorePages = cards.length > page.items.length;
      cards.assignAll([...page.items, ...older]);
      if (!hadMorePages) _cursor = page.nextCursor;
      hasMore.value = _cursor != null;
    } on ApiException {
      // A quiet refresh that fails changes nothing; the next one will catch up.
    }
  }

  Future<void> loadMore() async {
    if (loadingMore.value || !hasMore.value || _cursor == null || query.value.isNotEmpty) return;
    loadingMore.value = true;
    final run = _loadRun;
    try {
      final page = await CardsApi.list(open: open, cursor: _cursor);
      if (run != _loadRun) return;
      final known = {for (final card in cards) card.id};
      cards.addAll(page.items.where((c) => !known.contains(c.id)));
      _cursor = page.nextCursor;
      hasMore.value = page.nextCursor != null;
    } on ApiException catch (e) {
      error.value = e.message;
    } finally {
      loadingMore.value = false;
    }
  }

  void setGridView(bool value) => gridView.value = value;

  /// Called on every keystroke of the search box.
  void onQueryChanged(String text) {
    _searchTimer?.cancel();
    final q = text.trim();
    if (q == query.value) return;
    if (q.isEmpty) {
      _searchRun++;
      query.value = '';
      results.clear();
      searching.value = false;
      return;
    }
    query.value = q;
    searching.value = true;
    _searchTimer = Timer(_searchDebounce, () => _search(q));
  }

  Future<void> _search(String q) async {
    final run = ++_searchRun;
    searching.value = true;
    try {
      final page = await CardsApi.list(open: open, query: q);
      if (run != _searchRun) return; // a newer search is on its way
      results.assignAll(page.items);
    } on ApiException catch (e) {
      if (run == _searchRun) error.value = e.message;
    } finally {
      if (run == _searchRun) searching.value = false;
    }
  }

  void _onChange(CardChange change) {
    final filter = Session.to.branchQuery;
    if (filter != null && change.branchId != filter) return;
    if (change.action == 'deleted') {
      final before = cards.length;
      cards.removeWhere((c) => c.id == change.id);
      results.removeWhere((c) => c.id == change.id);
      if (cards.length != before && total.value != null) total.value = total.value! - 1;
    }
    // Several changes in a row (a card and its photos) become one refresh.
    _refreshTimer?.cancel();
    _refreshTimer = Timer(_refreshDebounce, () {
      refreshQuietly();
      _patchScrolledTo(change.id);
      if (query.value.isNotEmpty) _search(query.value);
    });
  }

  /// A changed card beyond the first page is re-read on its own.
  Future<void> _patchScrolledTo(String id) async {
    final index = cards.indexWhere((c) => c.id == id);
    if (index < 0) return;
    try {
      final card = await CardsApi.get(id);
      final at = cards.indexWhere((c) => c.id == id);
      if (at < 0) return;
      if (card.open == open) {
        cards[at] = card;
      } else {
        cards.removeAt(at); // it moved to the other list
      }
    } on ApiException catch (e) {
      if (e.isNotFound) cards.removeWhere((c) => c.id == id);
    }
  }
}

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../data/api_client.dart';
import '../data/cards_api.dart';
import '../data/models.dart';
import 'widgets.dart';

/// Shares the customer message of a card. A card from a list carries only its
/// summary, so the rest is read first.
Future<void> shareCard(BuildContext context, JobCard card) async {
  try {
    final full = card.isComplete ? card : await CardsApi.get(card.id);
    await Share.share(full.shareText);
  } on ApiException catch (e) {
    if (context.mounted) showToast(context, e.message);
  } catch (_) {
    if (context.mounted) showToast(context, 'Sharing is not available here');
  }
}

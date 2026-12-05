import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/live_updates.dart';
import '../data/models.dart';
import '../data/session.dart';
import '../main.dart';
import '../ui/messenger.dart';
import '../ui/theme.dart';
import 'browser_alerts.dart';

/// Tells whoever has the portal open that a card was added: a banner with a
/// short sound, and a browser notification while the tab is in the background.
/// Both can be switched off from "Notifications" in the side menu; the choice
/// is remembered in this browser.
class PortalAlerts extends GetxController {
  static PortalAlerts get to => Get.find();

  static const _soundKey = 'jobcard.portal.sound';
  static const _popupKey = 'jobcard.portal.popup';

  /// Play the chime.
  final sound = true.obs;

  /// Show a browser notification while the tab is hidden (once the browser allows it).
  final popups = true.obs;

  /// What the browser says: `unsupported`, `default`, `granted` or `denied`.
  final browserState = 'default'.obs;

  final _announced = <String>{};
  StreamSubscription<CardChange>? _newCards;

  @override
  void onInit() {
    super.onInit();
    browserState.value = browserNotificationState();
    SharedPreferences.getInstance().then((prefs) {
      sound.value = prefs.getBool(_soundKey) ?? true;
      popups.value = prefs.getBool(_popupKey) ?? true;
    });
    _newCards = LiveUpdates.to.changes.where((change) => change.action == 'created').listen(_announce);
  }

  @override
  void onClose() {
    _newCards?.cancel();
    super.onClose();
  }

  void _announce(CardChange change) {
    if (change.by == Session.to.user.value?.name || !_announced.add(change.id)) return;
    final text = [change.title, if (change.by != null) 'by ${change.by}'].whereType<String>().join(' · ');
    void open() => Get.toNamed(Routes.card(change.id));

    showAppBanner('New card added', text, onOpen: open);
    if (sound.value) playChime();
    if (popups.value && pageHidden) {
      showBrowserNotification(title: 'New card added', body: text, tag: 'card-${change.id}', onClick: open);
    }
  }

  Future<void> setSound(bool on) async {
    sound.value = on;
    if (on) playChime(); // so the choice can be heard
    (await SharedPreferences.getInstance()).setBool(_soundKey, on);
  }

  Future<void> setPopups(bool on) async {
    // The browser has to be asked once, from this click.
    if (on && browserState.value == 'default') browserState.value = await askBrowserNotifications();
    popups.value = on;
    (await SharedPreferences.getInstance()).setBool(_popupKey, on);
  }
}

/// The "Notifications" settings of the portal.
Future<void> showPortalAlertsDialog(BuildContext context) {
  final alerts = PortalAlerts.to;
  alerts.browserState.value = browserNotificationState();
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Notifications'),
      contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      content: SizedBox(
        width: 420,
        child: Obx(() {
          final state = alerts.browserState.value;
          final allowed = state == 'granted' || state == 'default';
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  'When a card is added, a banner appears in the portal while it is open.',
                  style: TextStyle(color: AppColors.muted, fontSize: 13),
                ),
              ),
              SwitchListTile(
                title: const Text('Sound'),
                subtitle: const Text('A short chime with the banner'),
                value: alerts.sound.value,
                onChanged: alerts.setSound,
              ),
              SwitchListTile(
                title: const Text('Browser notifications'),
                subtitle: Text(switch (state) {
                  'granted' => 'A pop-up when this tab is in the background',
                  'denied' => 'Blocked for this site. Allow notifications from the padlock in the address bar, then reload the page.',
                  'unsupported' => 'This browser does not offer them',
                  _ => 'A pop-up when this tab is in the background. The browser will ask once.',
                }),
                value: allowed && state == 'granted' && alerts.popups.value,
                onChanged: allowed ? alerts.setPopups : null,
              ),
            ],
          );
        }),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done'))],
    ),
  );
}

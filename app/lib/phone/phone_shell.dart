import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:persistent_bottom_nav_bar/persistent_bottom_nav_bar.dart';

import '../data/live_updates.dart';
import '../data/models.dart';
import '../data/session.dart';
import '../main.dart';
import '../state/cards_list_controller.dart';
import '../ui/messenger.dart';
import '../ui/theme.dart';
import 'card_form_screen.dart';
import 'cards_list_screen.dart';

class PhoneShellController extends GetxController {
  static PhoneShellController get to => Get.find();

  final tabs = PersistentTabController(initialIndex: 0);
  StreamSubscription<CardChange>? _newCards;

  /// Cards already announced, so the live connection and a push notification
  /// for the same card show one banner.
  final _announced = <String>{};
  String? _bannerFor;

  @override
  void onInit() {
    super.onInit();
    // A card added on another phone: tell this one while the app is open.
    _newCards = LiveUpdates.to.changes.where((change) => change.action == 'created').listen((change) {
      if (change.by == Session.to.user.value?.name) return;
      announceNewCard(
        change.id,
        [change.title, if (change.by != null) 'by ${change.by}'].whereType<String>().join(' · '),
      );
    });
  }

  /// The banner for a card somebody else added, shown once per card.
  void announceNewCard(String id, String text) {
    if (!_announced.add(id)) return;
    _bannerFor = id;
    showAppBanner('New card added', text, onOpen: () => Get.toNamed(Routes.card(id)));
  }

  /// The card was opened from its notification: no banner for it any more.
  void openedFromNotification(String id) {
    _announced.add(id);
    if (_bannerFor == id) rootMessengerKey.currentState?.hideCurrentSnackBar();
  }

  @override
  void onClose() {
    _newCards?.cancel();
    super.onClose();
  }

  void showHome() => tabs.jumpToTab(0);
}

/// The phone app after sign-in: Home (cards in the workshop), Add and Done.
class PhoneShell extends StatelessWidget {
  const PhoneShell({super.key});

  PersistentBottomNavBarItem _item(IconData icon, String title) => PersistentBottomNavBarItem(
        icon: Icon(icon),
        title: title,
        activeColorPrimary: AppColors.brand,
        activeColorSecondary: Colors.white,
        inactiveColorPrimary: CupertinoColors.systemGrey,
      );

  @override
  Widget build(BuildContext context) {
    final shell = Get.put(PhoneShellController());
    Get.put(CardsListController(open: true), tag: 'open');
    Get.put(CardsListController(open: false), tag: 'finished');
    return PersistentTabView(
      context,
      controller: shell.tabs,
      screens: const [CardsListScreen(open: true), CardFormScreen(), CardsListScreen(open: false)],
      items: [
        _item(CupertinoIcons.home, 'Home'),
        _item(CupertinoIcons.add, 'Add'),
        _item(Icons.domain_verification, 'Done'),
      ],
      backgroundColor: AppColors.surface,
      hideNavigationBarWhenKeyboardAppears: true,
      popBehaviorOnSelectedNavBarItemPress: PopBehavior.once,
      decoration: const NavBarDecoration(
        border: Border(top: BorderSide(color: AppColors.border)),
        colorBehindNavBar: AppColors.bg,
      ),
      animationSettings: const NavBarAnimationSettings(
        navBarItemAnimation: ItemAnimationSettings(duration: Duration(milliseconds: 300), curve: Curves.ease),
        screenTransitionAnimation: ScreenTransitionAnimationSettings(
          animateTabTransition: true,
          duration: Duration(milliseconds: 220),
          screenTransitionAnimationType: ScreenTransitionAnimationType.slide,
        ),
      ),
      navBarStyle: NavBarStyle.style7,
    );
  }
}

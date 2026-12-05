import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'data/api_client.dart';
import 'data/live_updates.dart';
import 'data/models.dart';
import 'data/session.dart';
import 'phone/card_form_screen.dart';
import 'phone/card_photos_screen.dart';
import 'phone/card_screen.dart';
import 'phone/outbox.dart';
import 'phone/phone_shell.dart';
import 'phone/photo_gallery_screen.dart';
import 'phone/push.dart';
import 'phone/video_screen.dart';
import 'portal/card_page.dart';
import 'portal/portal_shell.dart';
import 'ui/login_page.dart';
import 'ui/messenger.dart';
import 'ui/theme.dart';

/// Route names. The same names work in the browser's address bar.
class Routes {
  Routes._();
  static const login = '/login';
  static const home = '/home';
  static String card(String id) => '/card/$id';
  static String editCard(String id) => '/card/$id/edit';
  static String cardPhotos(String id) => '/card/$id/photos';
  static const gallery = '/gallery';
  static const video = '/video';
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final session = Get.put(Session(), permanent: true);
  Get.put(ApiClient(), permanent: true);
  final live = Get.put(LiveUpdates(), permanent: true);
  if (!kIsWeb) Get.put(Outbox(), permanent: true);
  final push = Get.put(Push(), permanent: true);

  await session.restore();
  session.onSignedOut = () {
    live.stop();
    push.stop();
    Get.offAllNamed(Routes.login);
  };
  if (session.signedIn) startSignedIn();

  runApp(JobCardApp(signedIn: session.signedIn));
}

/// What has to run once somebody is signed in, at launch or after the sign-in page.
void startSignedIn() {
  LiveUpdates.to.start();
  // Name, role and branches may have changed since the last launch.
  Session.to.loadProfile().catchError((_) {});
  if (!kIsWeb) Outbox.to.start();
  Push.to.start();
}

class JobCardApp extends StatelessWidget {
  const JobCardApp({super.key, required this.signedIn});

  final bool signedIn;

  @override
  Widget build(BuildContext context) {
    final guard = [_SignedInOnly()];
    return GetMaterialApp(
      title: 'Job Card',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: rootMessengerKey,
      theme: kIsWeb ? buildAppTheme() : buildPhoneTheme(),
      initialRoute: signedIn ? Routes.home : Routes.login,
      getPages: [
        GetPage(name: Routes.login, page: () => const LoginPage()),
        GetPage(name: Routes.home, page: () => kIsWeb ? const PortalShell() : const PhoneShell(), middlewares: guard),
        GetPage(
          name: '/card/:id',
          page: () => kIsWeb ? PortalCardPage(id: _routeId, preview: _routeCard) : CardScreen(id: _routeId, preview: _routeCard),
          middlewares: guard,
        ),
        GetPage(name: '/card/:id/edit', page: () => CardFormScreen(existing: _routeCard), middlewares: guard),
        GetPage(name: '/card/:id/photos', page: () => CardPhotosScreen(card: _routeCard), middlewares: guard),
        GetPage(name: Routes.gallery, page: () => const PhotoGalleryScreen(), middlewares: guard),
        GetPage(name: Routes.video, page: () => const VideoScreen(), middlewares: guard),
      ],
      unknownRoute: GetPage(name: '/not-found', page: () => kIsWeb ? const PortalShell() : const PhoneShell(), middlewares: guard),
    );
  }
}

/// The card id in the address of the route being opened.
String get _routeId => Get.parameters['id'] ?? '';

/// The card handed over by the page that opened the route, if any.
JobCard? get _routeCard => Get.arguments is JobCard ? Get.arguments as JobCard : null;

/// Sends anyone who is not signed in to the sign-in page.
class _SignedInOnly extends GetMiddleware {
  @override
  RouteSettings? redirect(String? route) => Session.to.signedIn ? null : const RouteSettings(name: Routes.login);
}

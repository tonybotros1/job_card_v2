/// What the web portal asks of the browser to announce a new card: a pop-up
/// notification and a short sound. On the phone these do nothing (the phone has
/// real push notifications).
library;

export 'browser_alerts_stub.dart' if (dart.library.js_interop) 'browser_alerts_web.dart';

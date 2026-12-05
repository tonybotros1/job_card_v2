import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// Whether this browser may show notifications for the portal:
/// `unsupported`, `default` (not asked yet), `granted` or `denied`.
String browserNotificationState() {
  if (!globalContext.has('Notification')) return 'unsupported';
  return web.Notification.permission;
}

/// Shows the browser's own "allow notifications?" question. It must be called
/// from a click, or browsers ignore it.
Future<String> askBrowserNotifications() async {
  if (browserNotificationState() == 'unsupported') return 'unsupported';
  try {
    return (await web.Notification.requestPermission().toDart).toDart;
  } catch (_) {
    return browserNotificationState();
  }
}

/// A pop-up from the corner of the screen. One [tag] shows once: a second
/// notification with the same tag replaces the first.
void showBrowserNotification({required String title, required String body, required String tag, void Function()? onClick}) {
  if (browserNotificationState() != 'granted') return;
  try {
    final notification = web.Notification(title, web.NotificationOptions(body: body, tag: tag, icon: 'icons/Icon-192.png'));
    notification.onclick = ((web.Event _) {
      web.window.focus();
      notification.close();
      onClick?.call();
    }).toJS;
  } catch (_) {
    // a browser that refuses (for example inside a private window) is left alone
  }
}

/// The portal's tab is in the background or the window is minimised.
bool get pageHidden => web.document.hidden;

web.AudioContext? _audio;

/// Two short rising notes. Browsers play sound only after the page was clicked
/// at least once; until then this stays silent.
void playChime() {
  try {
    final audio = _audio ??= web.AudioContext();
    final now = audio.currentTime;
    void note(num frequency, num start) {
      final oscillator = audio.createOscillator();
      final gain = audio.createGain();
      oscillator.type = 'sine';
      oscillator.frequency.value = frequency.toDouble();
      gain.gain.setValueAtTime(0.0001, now + start);
      gain.gain.exponentialRampToValueAtTime(0.18, now + start + 0.02);
      gain.gain.exponentialRampToValueAtTime(0.0001, now + start + 0.32);
      oscillator.connect(gain);
      gain.connect(audio.destination);
      oscillator.start(now + start);
      oscillator.stop(now + start + 0.34);
    }

    note(880, 0);
    note(1174.66, 0.16);
  } catch (_) {
    // no sound is not worth an error
  }
}

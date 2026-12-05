/// Not in a browser: nothing to ask and nothing to show.
String browserNotificationState() => 'unsupported';

Future<String> askBrowserNotifications() async => 'unsupported';

void showBrowserNotification({required String title, required String body, required String tag, void Function()? onClick}) {}

bool get pageHidden => false;

void playChime() {}

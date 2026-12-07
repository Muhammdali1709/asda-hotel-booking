import '../notifications.dart';

class EmailNotificationSender implements NotificationSender {
  EmailNotificationSender({this.sendSeconds = 0});

  final double sendSeconds;
  int sent = 0;

  @override
  Future<void> sendConfirmation(Confirmation confirmation) async {
    if (sendSeconds > 0) {
      await Future<void>.delayed(
        Duration(milliseconds: (sendSeconds * 1000).round()),
      );
    }
    sent++;
  }
}

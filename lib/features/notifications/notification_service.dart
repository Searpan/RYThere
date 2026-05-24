import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  Future<void> initialize() async {
    const initializationSettingsAndroid = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    const initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
    );
    await _plugin.initialize(initializationSettings);
  }

  Future<void> showProximityAlert({
    required double distance,
    required int radius,
  }) async {
    const channelId = 'rythere_alerts';
    const channelName = 'RYThere Alerts';
    const channelDescription =
        'Notifications when you are near a saved destination.';

    const androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDescription,
      importance: Importance.high,
      priority: Priority.high,
      ticker: 'RYThere alert',
    );
    const notificationDetails = NotificationDetails(android: androidDetails);

    await _plugin.show(
      0,
      'RYThere Proximity Alert',
      'You are ${distance.toStringAsFixed(0)} m from your destination inside the $radius m radius.',
      notificationDetails,
      payload: 'proximity_alert',
    );
  }
}

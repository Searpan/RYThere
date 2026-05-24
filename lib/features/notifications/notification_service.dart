import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _isInitialized = false;

  Future<void> initialize() async {
    if (_isInitialized) return;

    const initializationSettingsAndroid = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initializationSettingsDarwin = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    const initializationSettings = InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsDarwin,
    );

    await _plugin.initialize(
      settings: initializationSettings,
      onDidReceiveNotificationResponse: _onNotificationResponse,
    );

    _isInitialized = true;
  }

  void _onNotificationResponse(NotificationResponse response) {
    debugPrint('Notification tapped: ${response.payload}');
  }

  Future<void> showProximityAlert({
    required double distance,
    required int radius,
  }) async {
    if (!_isInitialized) {
      await initialize();
    }

    const channelId = 'rythere_proximity_alerts';
    const channelName = 'Proximity Alerts';
    const channelDescription = 'Notifications when you are near your destination';

    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDescription,
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.reminder,
      visibility: NotificationVisibility.public,
      ticker: 'Approaching destination!',
      icon: '@mipmap/ic_launcher',
      playSound: true,
      enableVibration: true,
      vibrationPattern: _vibrationPattern(),
    );

    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      sound: 'default',
      interruptionLevel: InterruptionLevel.timeSensitive,
    );

    final notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _plugin.show(
      id: 0,
      title: 'Approaching Destination!',
      body: 'You are ${distance.toStringAsFixed(0)}m from your destination (within ${radius}m radius)',
      notificationDetails: notificationDetails,
      payload: 'proximity_alert',
    );
  }

  Future<void> showArrivalNotification({
    required double distance,
    bool playSound = true,
    bool enableVibration = true,
  }) async {
    if (!_isInitialized) {
      await initialize();
    }

    const channelId = 'rythere_arrival_alerts';
    const channelName = 'Arrival Alerts';
    const channelDescription = 'Notifications when you have arrived';

    final androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDescription,
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.event,
      visibility: NotificationVisibility.public,
      ticker: 'You have arrived!',
      icon: '@mipmap/ic_launcher',
      playSound: playSound,
      enableVibration: enableVibration,
      vibrationPattern: enableVibration ? _arrivalVibrationPattern() : null,
    );

    final iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: playSound,
      sound: playSound ? 'default' : null,
      interruptionLevel: InterruptionLevel.timeSensitive,
    );

    final notificationDetails = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    await _plugin.show(
      id: 1,
      title: 'You Have Arrived!',
      body: 'You are ${distance.toStringAsFixed(0)}m from your destination - time to get ready!',
      notificationDetails: notificationDetails,
      payload: 'arrival_alert',
    );
  }

  static Int64List _vibrationPattern() {
    return Int64List.fromList([0, 100, 50, 100]);
  }

  static Int64List _arrivalVibrationPattern() {
    return Int64List.fromList([0, 200, 100, 200, 100, 200]);
  }

  Future<void> cancelAll() async {
    await _plugin.cancelAll();
  }

  Future<void> cancel(int id) async {
    await _plugin.cancel(id: id);
  }
}
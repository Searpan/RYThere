import 'package:flutter/material.dart';
import 'package:rythere2/app/app.dart';
import 'package:rythere2/features/notifications/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.instance.initialize();
  runApp(const RYThereApp());
}

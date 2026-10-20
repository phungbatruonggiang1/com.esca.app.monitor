import 'package:flutter/material.dart';

import 'anomaly.dart';
import 'kit/theme.dart';
import 'kit/widgets.dart';
import 'monitor_screen.dart';

void main() {
  runApp(MonitorApp(controller: MonitorController(DBusAnomalyBackend())));
}

class MonitorApp extends StatelessWidget {
  const MonitorApp({super.key, required this.controller, this.onBack = closeApplication});

  final MonitorController controller;

  /// Leaving does not switch detection off: whether the machine is watched
  /// is decided by the power button, not by which screen is in front.
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Giám sát âm thanh',
      debugShowCheckedModeBanner: false,
      theme: escaTheme(),
      home: MonitorScreen(controller: controller, onBack: onBack),
    );
  }
}

// ESCA Anomaly Detection (design board 6): esca-anomalyd's verdicts on a
// machine's sound, its events with their audio, and teaching the model.

import 'dart:io';

import 'package:flutter/material.dart';

import 'anomaly_screen.dart';
import 'backend.dart';
import 'controller.dart';
import 'kit/kit.dart';

void main() {
  final bus = escaBus();
  final c = AnomalyController(DBusAnomalyBackend(bus));
  runApp(AnomalyApp(controller: c, status: DBusStatusSource(client: bus), ready: c.start(), tokens: tokensFor(Platform.environment['ESCA_THEME']), initial: _tabFrom(Platform.environment['ESCA_TAB'])));
}

class AnomalyApp extends StatelessWidget {
  const AnomalyApp({super.key, required this.controller, required this.status, required this.ready, this.tokens = EscaTokens.dark, this.initial = ATab.now, this.now});

  final AnomalyController controller;
  final StatusSource status;
  final Future<void> ready;
  final EscaTokens tokens;
  final ATab initial;
  final DateTime? now;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Anomaly Detection',
        debugShowCheckedModeBanner: false,
        theme: escaTheme(tokens),
        home: EscaSplashGate(
          ready: ready,
          splash: EscaAppSplash(title: 'Anomaly Detection', icon: Icons.graphic_eq, waitingFor: 'Connecting to the microphone', iconBackground: tokens.tamber, iconColor: tokens.wat),
          child: AnomalyScreen(c: controller, status: status, initial: initial, now: now),
        ),
      );
}

/// The tab to open on, by name (ESCA_TAB=live): for screenshots and for
/// other applications that start this one on a given screen.
ATab _tabFrom(String? name) => ATab.values.where((t) => t.name == name).firstOrNull ?? ATab.values.first;

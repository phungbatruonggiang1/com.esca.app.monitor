import 'dart:async';

import 'package:esca_monitor/anomaly.dart';
import 'package:esca_monitor/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stands in for esca-anomalyd.
class FakeAnomaly implements AnomalyBackend {
  FakeAnomaly({this.running = false});

  bool running;
  String? refuse;
  final verdictController = StreamController<Verdict>.broadcast();
  final faultController = StreamController<String>.broadcast();

  @override
  Future<ServiceState> state() async => ServiceState(running: running, model: 'vqvae-gammatone');

  @override
  Future<String?> setRunning(bool on) async {
    if (refuse != null) return refuse;
    running = on;
    return null;
  }

  @override
  Stream<Verdict> get verdicts => verdictController.stream;

  @override
  Stream<String> get faults => faultController.stream;

  @override
  Future<void> dispose() async {
    await verdictController.close();
    await faultController.close();
  }

  void emit(double score, {DateTime? at, int seq = 1}) => verdictController.add(Verdict(
        sequence: seq,
        anomaly: score > 0.35,
        score: score,
        threshold: 0.35,
        inferenceMs: 42,
        at: at ?? DateTime.now(),
      ));
}

void monitorTest(
    String description, Future<void> Function(WidgetTester, FakeAnomaly, MonitorController) body,
    {bool running = false, DateTime Function()? clock}) {
  testWidgets(description, (tester) async {
    tester.view.physicalSize = const Size(1920, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final backend = FakeAnomaly(running: running);
    final controller = MonitorController(backend, clock: clock);
    await tester.pumpWidget(MonitorApp(controller: controller, onBack: () {}));
    await tester.pump();

    await body(tester, backend, controller);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
}

void main() {
  monitorTest('starts in the state the service is really in', (tester, backend, c) async {
    expect(find.text('Đang lắng nghe'), findsOneWidget);
    expect(find.text('Tắt giám sát'), findsOneWidget);
  }, running: true);

  monitorTest('the power button switches detection on', (tester, backend, c) async {
    expect(find.text('Đã tắt'), findsOneWidget);
    await tester.tap(find.text('Bật giám sát'));
    await tester.pump();
    expect(backend.running, isTrue);
    expect(find.text('Đang lắng nghe'), findsOneWidget);
  });

  monitorTest('a refusal is shown', (tester, backend, c) async {
    backend.refuse = 'ESCA_SERVER is not set';
    await tester.tap(find.text('Bật giám sát'));
    await tester.pump();
    expect(find.text('ESCA_SERVER is not set'), findsOneWidget);
    expect(find.text('Đã tắt'), findsOneWidget);
  });

  monitorTest('verdicts drive the banner and the alarm list', (tester, backend, c) async {
    // The headline words also label the chart legend; the sentence under
    // the headline is what only the verdict card says.
    backend.emit(0.30);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Âm thanh của máy nằm trong ngưỡng bình thường.'), findsOneWidget);

    backend.emit(0.42, seq: 2);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Phát hiện tiếng động bất thường — hãy kiểm tra máy.'), findsOneWidget);
    expect(find.text('phân đoạn #2'), findsOneWidget);
  }, running: true);

  var now = DateTime(2026, 10, 20, 12);
  monitorTest('a quiet service reads as no signal, never as normal', (tester, backend, c) async {
    backend.emit(0.30, at: now);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Âm thanh của máy nằm trong ngưỡng bình thường.'), findsOneWidget);

    now = now.add(const Duration(seconds: 16));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Mất tín hiệu'), findsOneWidget);
  }, running: true, clock: () => now);
}

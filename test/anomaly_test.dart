import 'dart:io';
import 'dart:typed_data';

import 'package:esca_monitor/anomaly_screen.dart';
import 'package:esca_monitor/backend.dart';
import 'package:esca_monitor/controller.dart';
import 'package:esca_monitor/kit/kit.dart';
import 'package:esca_monitor/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_backend.dart';

final now = DateTime(2026, 11, 23, 14, 32);

Future<(AnomalyController, FakeAnomalyBackend)> openApp(WidgetTester tester, {ATab tab = ATab.now}) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final b = FakeAnomalyBackend();
  final c = AnomalyController(b, poll: null);
  await c.start();
  await tester.pumpWidget(AnomalyApp(controller: c, status: FixedStatusSource(), ready: Future.value(), initial: tab, now: now));
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 200));
  addTearDown(c.dispose);
  return (c, b);
}

/// A PCM WAV of [seconds] at 16 kHz mono.
Uint8List wav(double seconds) {
  final n = (seconds * 16000).round();
  final b = ByteData(44 + n * 2);
  void s(int at, String t) => t.codeUnits.asMap().forEach((i, c) => b.setUint8(at + i, c));
  s(0, 'RIFF');
  b.setUint32(4, 36 + n * 2, Endian.little);
  s(8, 'WAVE');
  s(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, 1, Endian.little);
  b.setUint32(24, 16000, Endian.little);
  b.setUint32(28, 32000, Endian.little);
  b.setUint16(32, 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  s(36, 'data');
  b.setUint32(40, n * 2, Endian.little);
  return b.buffer.asUint8List();
}

void main() {
  test('conf files, WAV lengths and the manifest read right', () {
    final m = parseConf('# c\n[audio]\nmachine = Press 3\n[event]\nstart_k = 4\n');
    expect(m['audio.machine'], 'Press 3');
    expect(m['event.start_k'], '4');
    expect(wavSeconds(wav(2.5)), closeTo(2.5, 1e-6));
    final r = AnomalyRecord.fromManifest(const {'id': 7, 'peak': 0.9, 'start_ns': 1000000000, 'end_ns': 13000000000}, written: DateTime(2026, 11, 23, 14, 28, 12));
    expect(r.start, DateTime(2026, 11, 23, 14, 28));
    expect(r.length.inSeconds, 12);
    expect(reviewText('real bearing'), 'Real · bearing');
  });

  testWidgets('now: the verdict follows each scored segment', (tester) async {
    final (c, b) = await openApp(tester);
    expect(find.text('Waiting for the first verdict'), findsOneWidget);
    b.scores$.add(Score(DateTime.now(), 0.21, 0.6, false, ms: 38));
    await tester.pump();
    expect(find.text('Sounds normal'), findsOneWidget);
    expect(find.text('Score 0.21 · threshold 0.60 · 38 ms per segment'), findsOneWidget);
    b.changes$.add((5, true, 0.8, ''));
    b.scores$.add(Score(DateTime.now(), 0.82, 0.6, true, ms: 40));
    await tester.pump();
    await tester.pump();
    expect(find.text('Abnormal sound'), findsOneWidget);
    expect(find.text('1 segments above the threshold · see Events'), findsOneWidget);
    expect(find.text('1 event'), findsOneWidget);
  });

  testWidgets('now: listening is switched off and on', (tester) async {
    final (c, b) = await openApp(tester);
    await tester.tap(find.byType(EscaSwitch));
    await tester.pump();
    await tester.pump();
    expect(b.calls, ['stop']);
    expect(find.text('Not listening'), findsOneWidget);
  });

  testWidgets('events: reviewed, played and sent for training', (tester) async {
    final (c, b) = await openApp(tester, tab: ATab.events);
    expect(find.text('Not reviewed'), findsWidgets);
    expect(find.text('Real · bearing'), findsOneWidget);
    expect(find.text('False alarm'), findsWidgets);
    await tester.tap(find.text('Play 12 s'));
    await tester.pump();
    expect(b.calls, contains('play /ev/event-000004.wav'));
    await tester.enterText(find.byType(TextFormField), 'loose guard');
    await tester.tap(find.text('Yes, real'));
    await tester.pump();
    await tester.pump();
    expect(b.calls, contains('review 4 real loose guard'));
    expect(b.calls, contains('clip /ev/event-000004.wav Press 3 fault · real loose guard'));
    expect(find.text('Real · loose guard'), findsOneWidget);
  });

  testWidgets('history: spans of 24 hours and 7 days', (tester) async {
    await openApp(tester, tab: ATab.history);
    expect(find.text('Score over 24 hours'), findsOneWidget);
    expect(find.textContaining('1 minutes above the threshold'), findsOneWidget);
    await tester.tap(find.text('7 days'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Score over 7 days'), findsOneWidget);
  });

  testWidgets('teach: recording adds minutes, upload sends them', (tester) async {
    final (c, b) = await openApp(tester, tab: ATab.teach);
    expect(find.text('42 min'), findsOneWidget);
    expect(find.text('4 more minutes'), findsOneWidget);
    await tester.tap(find.text('Press 3 · normal · full speed'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Press 3 · normal · idle').last);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('● Record 1 minute'));
    await tester.pump();
    await tester.pump();
    expect(b.calls, contains('record 60 normal · idle'));
    expect(find.text('7 min'), findsOneWidget);
    await tester.tap(find.text('Upload'));
    await tester.pump();
    await tester.pump();
    expect(b.calls, contains('upload Press 3'));
  });

  testWidgets('settings: what esca-anomalyd is set to', (tester) async {
    await openApp(tester, tab: ATab.settings);
    expect(find.text('3 of 5 segments above it'), findsOneWidget);
    expect(find.text('16000 Hz'), findsOneWidget);
    expect(find.textContaining('anomaly-press3 v2 · runs on this board'), findsOneWidget);
  });

  test('files: reviews, the minute log and recorded minutes', () async {
    final dir = Directory.systemTemp.createTempSync('an');
    addTearDown(() => dir.deleteSync(recursive: true));
    final b = DBusAnomalyBackend.forFiles('${dir.path}/data');
    final n = DateTime.now().subtract(const Duration(minutes: 3));
    final t0 = DateTime(n.year, n.month, n.day, n.hour, n.minute, 10);
    await b.keep(Score(t0, 0.2, 0.6, false));
    await b.keep(Score(t0.add(const Duration(seconds: 2)), 0.5, 0.6, false));
    await b.keep(Score(t0.add(const Duration(minutes: 1)), 0.3, 0.6, false));
    final h = await b.history(const Duration(hours: 1));
    expect(h.single.score, 0.5);
    await b.setReview(4, 'false');
    Directory('${dir.path}/data/teach/normal-idle').createSync(recursive: true);
    File('${dir.path}/data/teach/normal-idle/a.wav').writeAsBytesSync(wav(30));
    expect((await b.recordedMinutes())['normal-idle'], closeTo(0.5, 1e-6));
    // Events with their review, from a manifest and its clip.
    final ev = Directory('${dir.path}/ev')..createSync();
    File('${ev.path}/manifest.jsonl').writeAsStringSync('{"id": 4, "peak": 0.82, "start_ns": 0, "end_ns": 12000000000}\n');
    File('${ev.path}/event-000004.wav').writeAsBytesSync(wav(1));
    File('${dir.path}/anomaly.conf').writeAsStringSync('[evidence]\ndir = ${ev.path}\n');
    final b2 = DBusAnomalyBackend.forFiles('${dir.path}/data', confPaths: ['${dir.path}/anomaly.conf']);
    final events = await b2.events();
    expect(events.single.review, 'false');
    expect(events.single.clip, endsWith('event-000004.wav'));
    expect(events.single.length.inSeconds, 12);
  });

  test('a clip reaches a real esca-aiserverd (test/integration.sh)', () async {
    if (Platform.environment['ESCA_AI_SERVER'] == null) {
      markTestSkipped('run by test/integration.sh');
      return;
    }
    // The widget test binding answers every HTTP request with 400; this one
    // talks to a real server.
    HttpOverrides.global = null;
    final dir = Directory.systemTemp.createTempSync('ai');
    addTearDown(() => dir.deleteSync(recursive: true));
    final b = DBusAnomalyBackend.forFiles('${dir.path}/data');
    final clip = File('${dir.path}/c.wav')..writeAsBytesSync(wav(2));
    await b.uploadClip(clip.path, 'Press 3', 'normal · idle');
    Directory('${dir.path}/data/teach/normal-full-speed').createSync(recursive: true);
    File('${dir.path}/data/teach/normal-full-speed/a.wav').writeAsBytesSync(wav(3));
    expect(await b.upload('Press 3'), 1);
    final stats = await b.serverStats();
    expect(stats['clips'], 2);
    expect(stats['seconds'], 5.0);
  });
}

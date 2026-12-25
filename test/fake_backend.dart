import 'dart:async';

import 'package:esca_monitor/backend.dart';

class FakeAnomalyBackend implements AnomalyBackend {
  final calls = <String>[];
  final scores$ = StreamController<Score>.broadcast();
  final changes$ = StreamController<(int, bool, double, String)>.broadcast();
  AnomalyStatus? st = const AnomalyStatus(running: true, model: 'anomaly-press3 v2', server: 'http://127.0.0.1:8099', rate: 16000, verdicts: 11760);
  List<AnomalyRecord> evs = [
    AnomalyRecord(id: 4, start: DateTime(2026, 11, 23, 14, 28), end: DateTime(2026, 11, 23, 14, 28, 12), peak: 0.82, clip: '/ev/event-000004.wav'),
    AnomalyRecord(id: 3, start: DateTime(2026, 11, 22, 10, 12), end: DateTime(2026, 11, 22, 10, 12, 4), peak: 0.66, clip: '/ev/event-000003.wav', review: 'real bearing'),
    AnomalyRecord(id: 2, start: DateTime(2026, 11, 20, 16, 50), end: DateTime(2026, 11, 20, 16, 50, 3), peak: 0.63, review: 'false'),
  ];
  Map<String, double> mins = {'normal-full-speed': 42, 'normal-idle': 6};
  List<Score> hist = [
    for (var i = 0; i < 24 * 12; i++) Score(DateTime.now().subtract(Duration(minutes: 5 * i)), 0.2 + (i % 17) / 100 + (i == 30 ? 0.5 : 0), 0.6, i == 30),
  ];

  @override
  Future<AnomalyStatus?> status() async => st;
  @override
  Future<void> start() async {
    calls.add('start');
    st = AnomalyStatus(running: true, model: st!.model, server: st!.server);
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    st = AnomalyStatus(running: false, model: st!.model, server: st!.server);
  }

  @override
  Stream<Score> get scores => scores$.stream;
  @override
  Stream<(int, bool, double, String)> get eventChanges => changes$.stream;
  @override
  Future<AnomalyConfig> config() async => const AnomalyConfig(machine: 'Press 3', device: 'USB microphone');
  @override
  Future<List<AnomalyRecord>> events() async => evs;
  @override
  Future<void> setReview(int id, String? review) async => calls.add('review $id $review');
  @override
  Future<List<Score>> history(Duration span) async => hist.where((s) => s.time.isAfter(DateTime.now().subtract(span))).toList();
  @override
  Future<void> keep(Score s) async {}
  @override
  Future<void> play(String wav) async => calls.add('play $wav');
  @override
  Future<String> record(Duration d, String label) async {
    calls.add('record ${d.inSeconds} $label');
    mins = {...mins, 'normal-idle': (mins['normal-idle'] ?? 0) + d.inMinutes};
    return '/t.wav';
  }

  @override
  Future<Map<String, double>> recordedMinutes() async => mins;
  @override
  Future<Map<String, Object?>> serverStats() async => const {};
  @override
  Future<int> upload(String machine) async {
    calls.add('upload $machine');
    mins = {};
    return 5;
  }

  @override
  Future<void> uploadClip(String wav, String machine, String label) async => calls.add('clip $wav $machine $label');
  @override
  Future<void> dispose() async {}
}

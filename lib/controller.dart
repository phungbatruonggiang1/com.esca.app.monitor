// The state of Anomaly Detection: the current verdict, the last scores, the
// events with their reviews, and what is being recorded to teach the model.

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'backend.dart';

/// Labels for teaching: a machine's normal modes and its known faults.
const teachLabels = ['normal · full speed', 'normal · idle', 'fault · known'];

class AnomalyController extends ChangeNotifier {
  AnomalyController(this.backend, {this.poll = const Duration(seconds: 5)});

  /// Null in tests: no polling.

  final AnomalyBackend backend;
  final Duration? poll;

  AnomalyStatus? status;
  AnomalyConfig config = const AnomalyConfig();
  Score? last;
  final List<Score> recent = [];
  List<AnomalyRecord> events = const [];
  List<Score> history = const [];
  Duration historySpan = const Duration(hours: 24);
  Map<String, double> recorded = const {};
  Map<String, Object?>? serverStats;
  bool recording = false;
  bool uploading = false;
  String? error;

  /// The event in progress (its id), from AnomalyEventChanged.
  int? activeEvent;
  DateTime? listeningSince;

  final _subs = <StreamSubscription<Object?>>[];
  Timer? _timer;
  bool _disposed = false;

  String get machine => config.machine.isEmpty || config.machine == 'unknown' ? 'Machine' : config.machine;
  double? get threshold => last?.threshold;
  bool get abnormal => activeEvent != null || (last?.anomaly ?? false);

  Future<void> start() async {
    config = await backend.config();
    status = await backend.status();
    if (status?.running == true) listeningSince = DateTime.now();
    events = await backend.events();
    history = await backend.history(historySpan);
    recorded = await backend.recordedMinutes();
    _subs.add(backend.scores.listen((s) {
      last = s;
      recent.add(s);
      final cut = DateTime.now().subtract(const Duration(minutes: 10));
      recent.removeWhere((x) => x.time.isBefore(cut));
      unawaited(backend.keep(s).catchError((_) {}));
      _changed();
    }, onError: (_) {}));
    _subs.add(backend.eventChanges.listen((e) async {
      final (id, started, _, _) = e;
      activeEvent = started ? id : null;
      if (!started) events = await backend.events();
      _changed();
    }, onError: (_) {}));
    if (poll != null) _timer = Timer.periodic(poll!, (_) async {
      status = await backend.status();
      _changed();
    });
    _changed();
  }

  Future<void> setListening(bool on) async {
    try {
      on ? await backend.start() : await backend.stop();
      listeningSince = on ? DateTime.now() : null;
      error = null;
    } catch (e) {
      error = '$e';
    }
    status = await backend.status();
    _changed();
  }

  Future<void> setSpan(Duration d) async {
    historySpan = d;
    history = await backend.history(d);
    _changed();
  }

  int eventsSince(DateTime from) => events.where((e) => !e.start.isBefore(from)).length;

  /// Marks an event, and sends its clip to the AI server with the label.
  Future<void> review(AnomalyRecord e, String review) async {
    await backend.setReview(e.id, review);
    events = [for (final x in events) x.id == e.id ? x.withReview(review) : x];
    _changed();
    if (e.clip != null) {
      try {
        await backend.uploadClip(e.clip!, config.machine, review == 'false' ? 'normal · false alarm' : 'fault · $review');
      } catch (err) {
        error = 'Saved here; the AI server did not take it: $err';
        _changed();
      }
    }
  }

  Future<void> record(String label, Duration d) async {
    recording = true;
    _changed();
    try {
      await backend.record(d, label);
      recorded = await backend.recordedMinutes();
      error = null;
    } catch (e) {
      error = '$e';
    } finally {
      recording = false;
      _changed();
    }
  }

  Future<int> upload() async {
    uploading = true;
    _changed();
    try {
      final n = await backend.upload(config.machine);
      recorded = await backend.recordedMinutes();
      return n;
    } finally {
      uploading = false;
      _changed();
    }
  }

  Future<void> loadServerStats() async {
    try {
      serverStats = await backend.serverStats();
    } catch (_) {
      serverStats = null;
    }
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}

// esca-anomalyd as this application sees it: a switch, a stream of verdicts,
// and faults. vn.sparc.esca.Anomaly1 on the system bus.

import 'dart:async';
import 'dart:collection';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

/// One verdict on one two-second segment.
class Verdict {
  const Verdict({
    required this.sequence,
    required this.anomaly,
    required this.score,
    required this.threshold,
    required this.inferenceMs,
    required this.at,
  });

  final int sequence;
  final bool anomaly;
  final double score;
  final double threshold;
  final double inferenceMs;

  /// When it arrived here. The service's own timestamp is the segment's, on
  /// the board's monotonic clock, and means nothing to a person.
  final DateTime at;
}

class ServiceState {
  const ServiceState({required this.running, required this.model});

  final bool running;
  final String model;
}

abstract interface class AnomalyBackend {
  Future<ServiceState> state();

  /// Returns null on success, or the service's explanation.
  Future<String?> setRunning(bool on);

  Stream<Verdict> get verdicts;

  /// "where: what", as the service reports it.
  Stream<String> get faults;

  Future<void> dispose();
}

class DBusAnomalyBackend implements AnomalyBackend {
  DBusAnomalyBackend() : _client = DBusClient.system() {
    _object = DBusRemoteObject(_client,
        name: _interface, path: DBusObjectPath('/vn/sparc/esca/Anomaly1'));
  }

  static const _interface = 'vn.sparc.esca.Anomaly1';

  // The system bus, explicitly: the session bus is the default whenever
  // DBUS_SESSION_BUS_ADDRESS is set, and under Weston it is.
  final DBusClient _client;
  late final DBusRemoteObject _object;

  @override
  Future<ServiceState> state() async {
    final reply = await _object.callMethod(_interface, 'GetState', const [],
        replySignature: DBusSignature('(bsutt)'));
    final fields = (reply.values.first as DBusStruct).children;
    return ServiceState(running: fields[0].asBoolean(), model: fields[1].asString());
  }

  @override
  Future<String?> setRunning(bool on) async {
    final reply = await _object.callMethod(_interface, on ? 'Start' : 'Stop', const [],
        replySignature: DBusSignature('i'));
    if (reply.values.first.asInt32() == 0) return null;
    final error = await _object.callMethod(_interface, 'GetErrorMessage', const [],
        replySignature: DBusSignature('s'));
    return error.values.first.asString();
  }

  @override
  Stream<Verdict> get verdicts => DBusRemoteObjectSignalStream(
        object: _object,
        interface: _interface,
        name: 'AnomalyEvent',
        signature: DBusSignature('ttbddd'),
      ).map((s) => Verdict(
            sequence: s.values[0].asUint64(),
            anomaly: s.values[2].asBoolean(),
            score: s.values[3].asDouble(),
            threshold: s.values[4].asDouble(),
            inferenceMs: s.values[5].asDouble(),
            at: DateTime.now(),
          ));

  @override
  Stream<String> get faults => DBusRemoteObjectSignalStream(
        object: _object,
        interface: _interface,
        name: 'FaultEvent',
        signature: DBusSignature('ss'),
      ).map((s) => '${s.values[0].asString()}: ${s.values[1].asString()}');

  @override
  Future<void> dispose() => _client.close();
}

enum MonitorPhase {
  /// The service is not running.
  off,

  /// Running, no verdict yet.
  listening,
  normal,
  abnormal,

  /// Running, but no verdict for [MonitorController.staleAfter]: the link or
  /// the service is gone, and the last verdict must not pass for current.
  noSignal,
}

class MonitorController extends ChangeNotifier {
  MonitorController(this._backend, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now {
    _subscriptions = [
      _backend.verdicts.listen(_onVerdict, onError: (_) {}),
      _backend.faults.listen(_onFault, onError: (_) {}),
    ];
    // Staleness is a function of time passing, so something has to look
    // again when nothing arrives.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _checkStale());
    _loadState();
  }

  /// A verdict is due every two seconds.
  static const staleAfter = Duration(seconds: 15);

  /// About six minutes at one verdict per two seconds.
  static const historyLength = 180;

  final AnomalyBackend _backend;
  final DateTime Function() _clock;
  late final List<StreamSubscription<Object>> _subscriptions;
  late final Timer _tick;

  bool _running = false;
  bool _busy = false;
  bool _wasStale = false;
  String _model = '';
  String _error = '';
  int _verdicts = 0;
  int _alarms = 0;
  final _history = ListQueue<Verdict>();
  final _recentAlarms = ListQueue<Verdict>();

  bool get running => _running;

  /// A Start or Stop is in flight.
  bool get busy => _busy;
  String get model => _model;
  String get error => _error;
  int get verdictCount => _verdicts;
  int get alarmCount => _alarms;
  List<Verdict> get history => List.unmodifiable(_history);

  /// Newest first.
  List<Verdict> get recentAlarms => List.unmodifiable(_recentAlarms);
  Verdict? get latest => _history.isEmpty ? null : _history.last;

  bool get _stale {
    final last = latest;
    return _running && last != null && _clock().difference(last.at) > staleAfter;
  }

  MonitorPhase get phase {
    if (!_running) return MonitorPhase.off;
    final last = latest;
    if (last == null) return MonitorPhase.listening;
    if (_stale) return MonitorPhase.noSignal;
    return last.anomaly ? MonitorPhase.abnormal : MonitorPhase.normal;
  }

  Future<void> _loadState() async {
    try {
      // The service may be running from an earlier session; the switch
      // starts in the state it really controls, not in "off".
      final state = await _backend.state();
      _running = state.running;
      _model = state.model;
    } catch (e) {
      _error = 'Không liên lạc được esca-anomalyd. Dịch vụ đã được bật chưa?';
    }
    notifyListeners();
  }

  Future<void> toggle() async {
    if (_busy) return;
    _busy = true;
    notifyListeners();
    try {
      final failure = await _backend.setRunning(!_running);
      if (failure == null) {
        _running = !_running;
        _error = '';
        if (!_running) _history.clear();
      } else {
        _error = failure;
      }
    } catch (e) {
      _error = 'Không liên lạc được esca-anomalyd';
    }
    _busy = false;
    notifyListeners();
  }

  void _onVerdict(Verdict verdict) {
    _history.addLast(verdict);
    while (_history.length > historyLength) {
      _history.removeFirst();
    }
    _verdicts++;
    if (verdict.anomaly) {
      _alarms++;
      _recentAlarms.addFirst(verdict);
      while (_recentAlarms.length > 6) {
        _recentAlarms.removeLast();
      }
    }
    // A verdict means detection is on, whatever this screen last believed.
    _running = true;
    _error = '';
    notifyListeners();
  }

  void _onFault(String fault) {
    _error = fault;
    notifyListeners();
  }

  void _checkStale() {
    final stale = _stale;
    if (stale != _wasStale) {
      _wasStale = stale;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _tick.cancel();
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _backend.dispose();
    super.dispose();
  }
}

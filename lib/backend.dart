// What Anomaly Detection reads and asks for, behind an interface so its
// screens can be tested without the bus.
//
//   Anomaly1   Start, Stop, GetState, GetStatus; AnomalyEvent (each segment),
//              AnomalyEventChanged (an event starts or ends, with its clip)
//   evidence   /var/lib/esca/anomaly/events: event-NNNNNN.wav and manifest.jsonl
//   AI server  /v1/data/upload (clips with a label), /v1/data/stats
//   audio      esca-audioctl record and play
//   config     anomaly.conf of esca-anomalyd (read only here)

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

import 'kit/kit.dart';

/// One scored segment (Anomaly1.AnomalyEvent).
@immutable
class Score {
  const Score(this.time, this.score, this.threshold, this.anomaly, {this.ms = 0});

  final DateTime time;
  final double score, threshold;
  final bool anomaly;
  final double ms;
}

@immutable
class AnomalyStatus {
  const AnomalyStatus({this.running = false, this.model = '', this.server = '', this.rate = 0, this.events = 0, this.verdicts = 0, this.dropped = 0});

  final bool running;
  final String model, server;
  final int rate, events, verdicts, dropped;

  /// Where the model runs, in words.
  String get where => server.contains('127.0.0.1') || server.contains('localhost') ? 'on this board' : (server.isEmpty ? 'not connected' : 'on the AI server');
}

/// An event as esca-anomalyd keeps it, with the user's review.
@immutable
class AnomalyRecord {
  const AnomalyRecord({required this.id, required this.start, this.end, this.peak = 0, this.clip, this.review});

  /// A manifest line of esca-anomalyd. Its times are on the monotonic clock,
  /// so the wall time comes from when the clip was written ([written]).
  factory AnomalyRecord.fromManifest(Map<String, Object?> j, {DateTime? written, String? clip}) {
    final startNs = (j['start_ns'] as num?)?.toInt() ?? 0;
    final endNs = (j['end_ns'] as num?)?.toInt() ?? startNs;
    final end = written ?? DateTime.now();
    return AnomalyRecord(
      id: (j['id'] as num?)?.toInt() ?? 0,
      start: end.subtract(Duration(microseconds: (endNs - startNs) ~/ 1000)),
      end: end,
      peak: (j['peak'] as num?)?.toDouble() ?? 0,
      clip: clip,
    );
  }

  final int id;
  final DateTime start;
  final DateTime? end;
  final double peak;
  final String? clip;

  /// real:<cause>, false, or null when not reviewed.
  final String? review;

  Duration get length => end == null ? Duration.zero : end!.difference(start);

  AnomalyRecord withReview(String? r) => AnomalyRecord(id: id, start: start, end: end, peak: peak, clip: clip, review: r);
}

/// anomaly.conf as the screens show it.
@immutable
class AnomalyConfig {
  const AnomalyConfig({this.machine = '', this.device = '', this.startK = 3, this.startN = 5, this.endM = 5, this.server = '', this.evidenceDir = '/var/lib/esca/anomaly/events'});

  final String machine, device;
  final int startK, startN, endM;
  final String server, evidenceDir;
}

abstract interface class AnomalyBackend {
  Future<AnomalyStatus?> status();
  Future<void> start();
  Future<void> stop();
  Stream<Score> get scores;

  /// (event id, started, peak, clip) as events start and end.
  Stream<(int, bool, double, String)> get eventChanges;

  Future<AnomalyConfig> config();
  Future<List<AnomalyRecord>> events();
  Future<void> setReview(int id, String? review);

  /// Scores kept for the history (one per minute: the highest).
  Future<List<Score>> history(Duration span);
  Future<void> keep(Score s);

  Future<void> play(String wav);
  Future<String> record(Duration d, String label);
  Future<Map<String, double>> recordedMinutes();
  Future<Map<String, Object?>> serverStats();
  Future<int> upload(String machine);
  Future<void> uploadClip(String wav, String machine, String label);
  Future<void> dispose();
}

/// Parses the [section] key = value file esca-core reads.
Map<String, String> parseConf(String text) {
  final out = <String, String>{};
  var section = '';
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#') || line.startsWith(';')) continue;
    if (line.startsWith('[') && line.endsWith(']')) {
      section = line.substring(1, line.length - 1).trim();
      continue;
    }
    final eq = line.indexOf('=');
    if (eq < 0) continue;
    out['$section.${line.substring(0, eq).trim()}'] = line.substring(eq + 1).trim();
  }
  return out;
}

class DBusAnomalyBackend implements AnomalyBackend {
  DBusAnomalyBackend(DBusClient c, {String? dataDir, this.confPaths = const ['/usr/share/esca/anomaly.conf', '/etc/esca/anomaly.conf']})
      : _client = c,
        dataDir = dataDir ?? _dir();

  DBusAnomalyBackend.forFiles(this.dataDir, {this.confPaths = const []}) : _client = null;

  final DBusClient? _client;
  DBusClient get _c => _client!;
  final String dataDir;
  final List<String> confPaths;
  static const _an = 'vn.sparc.esca.Anomaly1';

  static String _dir() {
    final env = Platform.environment;
    return '${env['XDG_DATA_HOME'] ?? '${env['HOME'] ?? '/tmp'}/.local/share'}/esca/anomaly';
  }

  @override
  Future<AnomalyStatus?> status() async {
    final r = await escaTry(_c, _an, 'GetStatus');
    if (r == null) return null;
    final m = escaDict(r.first);
    final st = await escaTry(_c, _an, 'GetState');
    final rate = st == null ? 0 : (st.first as DBusStruct).children[2].asUint32();
    return AnomalyStatus(
      running: m['running'] == true,
      model: m['model'] as String? ?? '',
      server: m['server'] as String? ?? '',
      rate: rate,
      events: asInt(m['events']) ?? 0,
      verdicts: asInt(m['verdicts']) ?? 0,
      dropped: asInt(m['dropped']) ?? 0,
    );
  }

  @override
  Future<void> start() async {
    await escaCall(_c, _an, 'Start', const []);
  }

  @override
  Future<void> stop() async {
    await escaCall(_c, _an, 'Stop', const []);
  }

  @override
  Stream<Score> get scores => escaSignals(_c, _an, 'AnomalyEvent').map((s) => Score(
      DateTime.now(), s.values[3].asDouble(), s.values[4].asDouble(), s.values[2].asBoolean(),
      ms: s.values[5].asDouble()));

  @override
  Stream<(int, bool, double, String)> get eventChanges => escaSignals(_c, _an, 'AnomalyEventChanged')
      .map((s) => (s.values[0].asUint64(), s.values[1].asBoolean(), s.values[2].asDouble(), s.values[3].asString()));

  @override
  Future<AnomalyConfig> config() async {
    final m = <String, String>{};
    for (final p in confPaths) {
      try {
        m.addAll(parseConf(await File(p).readAsString()));
      } catch (_) {}
    }
    return AnomalyConfig(
      machine: m['audio.machine'] ?? '',
      device: m['audio.device'] ?? '',
      startK: int.tryParse(m['event.start_k'] ?? '') ?? 3,
      startN: int.tryParse(m['event.start_n'] ?? '') ?? 5,
      endM: int.tryParse(m['event.end_m'] ?? '') ?? 5,
      server: m['server.local'] ?? '',
      evidenceDir: m['evidence.dir'] ?? '/var/lib/esca/anomaly/events',
    );
  }

  File get _reviews => File('$dataDir/reviews.json');
  File get _scores => File('$dataDir/scores.jsonl');
  Directory get _teach => Directory('$dataDir/teach');

  Future<Map<String, String>> _readReviews() async {
    try {
      return (jsonDecode(await _reviews.readAsString()) as Map).map((k, v) => MapEntry('$k', '$v'));
    } catch (_) {
      return {};
    }
  }

  @override
  Future<List<AnomalyRecord>> events() async {
    final cfg = await config();
    final reviews = await _readReviews();
    final out = <AnomalyRecord>[];
    try {
      for (final l in await File('${cfg.evidenceDir}/manifest.jsonl').readAsLines()) {
        if (l.trim().isEmpty) continue;
        final j = (jsonDecode(l) as Map).cast<String, Object?>();
        final id = (j['id'] as num?)?.toInt() ?? 0;
        final clip = File('${cfg.evidenceDir}/event-${id.toString().padLeft(6, '0')}.wav');
        final exists = await clip.exists();
        final r = AnomalyRecord.fromManifest(j, written: exists ? await clip.lastModified() : null, clip: exists ? clip.path : null);
        out.add(r.withReview(reviews['${r.id}']));
      }
    } catch (_) {}
    out.sort((a, b) => b.start.compareTo(a.start));
    return out;
  }

  @override
  Future<void> setReview(int id, String? review) async {
    final m = await _readReviews();
    if (review == null) {
      m.remove('$id');
    } else {
      m['$id'] = review;
    }
    await _reviews.parent.create(recursive: true);
    await _reviews.writeAsString(jsonEncode(m));
  }

  @override
  Future<List<Score>> history(Duration span) async {
    final from = DateTime.now().subtract(span);
    final out = <Score>[];
    try {
      for (final l in await _scores.readAsLines()) {
        if (l.isEmpty) continue;
        final j = jsonDecode(l) as Map;
        final t = DateTime.fromMillisecondsSinceEpoch((j['t'] as num).toInt());
        if (t.isBefore(from)) continue;
        out.add(Score(t, (j['s'] as num).toDouble(), (j['h'] as num).toDouble(), j['a'] == true));
      }
    } catch (_) {}
    return out;
  }

  DateTime? _minute;
  Score? _best;

  /// One line per minute with that minute's highest score.
  @override
  Future<void> keep(Score s) async {
    final m = DateTime(s.time.year, s.time.month, s.time.day, s.time.hour, s.time.minute);
    if (_minute != null && m != _minute && _best != null) {
      final b = _best!;
      await _scores.parent.create(recursive: true);
      await _scores.writeAsString('${jsonEncode({'t': _minute!.millisecondsSinceEpoch, 's': b.score, 'h': b.threshold, 'a': b.anomaly})}\n',
          mode: FileMode.append);
      _best = null;
    }
    _minute = m;
    if (_best == null || s.score > _best!.score) _best = s;
  }

  @override
  Future<void> play(String wav) async {
    final r = await Process.run('esca-audioctl', ['play', wav]);
    if (r.exitCode != 0) throw EscaCallException('vn.sparc.esca.Error.Unavailable', '${r.stderr}'.trim());
  }

  static String _slug(String label) => label.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');

  @override
  Future<String> record(Duration d, String label) async {
    final dir = Directory('${_teach.path}/${_slug(label)}');
    await dir.create(recursive: true);
    final path = '${dir.path}/${DateTime.now().millisecondsSinceEpoch}.wav';
    final r = await Process.run('esca-audioctl', ['record', '${d.inSeconds}', path]);
    if (r.exitCode != 0) throw EscaCallException('vn.sparc.esca.Error.Unavailable', '${r.stderr}'.trim());
    return path;
  }

  /// Minutes of audio recorded per label, from the WAV headers.
  @override
  Future<Map<String, double>> recordedMinutes() async {
    final out = <String, double>{};
    if (!await _teach.exists()) return out;
    await for (final d in _teach.list()) {
      if (d is! Directory) continue;
      var secs = 0.0;
      await for (final f in d.list()) {
        if (f is File && f.path.endsWith('.wav')) secs += wavSeconds(await f.readAsBytes());
      }
      out[d.path.split('/').last] = secs / 60;
    }
    return out;
  }

  Uri _server(String path) {
    final base = Platform.environment['ESCA_AI_SERVER'] ?? 'http://127.0.0.1:8099';
    return Uri.parse('$base$path');
  }

  @override
  Future<Map<String, Object?>> serverStats() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final req = await client.getUrl(_server('/v1/data/stats'));
      final res = await req.close();
      return (jsonDecode(await res.transform(utf8.decoder).join()) as Map).cast<String, Object?>();
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<void> uploadClip(String wav, String machine, String label) async {
    final bytes = await File(wav).readAsBytes();
    final boundary = 'esca${DateTime.now().microsecondsSinceEpoch}';
    final body = BytesBuilder();
    void field(String name, String value) =>
        body.add(utf8.encode('--$boundary\r\nContent-Disposition: form-data; name="$name"\r\n\r\n$value\r\n'));
    field('machine', machine);
    field('label', label);
    body.add(utf8.encode('--$boundary\r\nContent-Disposition: form-data; name="file"; filename="clip.wav"\r\nContent-Type: audio/wav\r\n\r\n'));
    body.add(bytes);
    body.add(utf8.encode('\r\n--$boundary--\r\n'));
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final req = await client.postUrl(_server('/v1/data/upload'));
      req.headers.contentType = ContentType('multipart', 'form-data', parameters: {'boundary': boundary});
      req.add(body.takeBytes());
      final res = await req.close();
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) throw EscaCallException('vn.sparc.esca.Error.Unavailable', 'AI server: $text');
    } finally {
      client.close(force: true);
    }
  }

  /// Uploads every recorded clip, then removes it. Returns how many went.
  @override
  Future<int> upload(String machine) async {
    var n = 0;
    if (!await _teach.exists()) return 0;
    await for (final d in _teach.list()) {
      if (d is! Directory) continue;
      final label = d.path.split('/').last;
      await for (final f in d.list()) {
        if (f is! File || !f.path.endsWith('.wav')) continue;
        await uploadClip(f.path, machine, label);
        await f.delete();
        n++;
      }
    }
    return n;
  }

  @override
  Future<void> dispose() async => _client?.close();
}

/// A WAV's length from its header (PCM: data bytes / byte rate).
double wavSeconds(List<int> b) {
  if (b.length < 44) return 0;
  final d = ByteData.sublistView(Uint8List.fromList(b.sublist(0, b.length < 4096 ? b.length : 4096)));
  final byteRate = d.getUint32(28, Endian.little);
  if (byteRate == 0) return 0;
  // Find the data chunk.
  var at = 12;
  while (at + 8 <= d.lengthInBytes) {
    final id = String.fromCharCodes(b.sublist(at, at + 4));
    final size = d.getUint32(at + 4, Endian.little);
    if (id == 'data') return size / byteRate;
    at += 8 + size;
  }
  return (b.length - 44) / byteRate;
}

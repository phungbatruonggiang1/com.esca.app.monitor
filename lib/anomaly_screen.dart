// Anomaly Detection (design board 6): Now (D1), History (D2), Events (D3),
// Teach (D4) and Settings (D5).

import 'dart:async';

import 'package:flutter/material.dart';

import 'controller.dart';
import 'kit/kit.dart';

enum ATab { now, history, events, teach, settings }

const atabTitles = ['Now', 'History', 'Events', 'Teach', 'Settings'];

String hhmm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String when(DateTime d, DateTime now) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final today = d.year == now.year && d.month == now.month && d.day == now.day;
  return today ? 'Today ${hhmm(d)}' : '${d.day} ${months[d.month - 1]} ${hhmm(d)}';
}

String reviewText(String? r) => switch (r) {
      null => 'Not reviewed',
      'false' => 'False alarm',
      _ => r.startsWith('real') ? 'Real${r.length > 5 ? ' · ${r.substring(5)}' : ''}' : r,
    };

class AnomalyScreen extends StatefulWidget {
  const AnomalyScreen({super.key, required this.c, required this.status, this.initial = ATab.now, this.now});

  final AnomalyController c;
  final StatusSource status;
  final ATab initial;
  final DateTime? now;

  @override
  State<AnomalyScreen> createState() => _AnomalyScreenState();
}

class _AnomalyScreenState extends State<AnomalyScreen> {
  late ATab _tab = widget.initial;

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final now = widget.now ?? DateTime.now();
    return Scaffold(
      body: EscaAppFrame(
        app: 'Anomaly Detection',
        status: widget.status,
        now: widget.now,
        child: ListenableBuilder(
          listenable: c,
          builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            EscaTabBar(title: 'Anomaly Detection', tabs: atabTitles, selected: _tab.index, onSelect: (i) => setState(() => _tab = ATab.values[i])),
            if (c.error != null)
              Container(
                color: EscaTokens.of(context).wabg,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Text(c.error!, style: TextStyle(color: EscaTokens.of(context).wat, fontSize: 13)),
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: switch (_tab) {
                  ATab.now => NowTab(c: c, now: now),
                  ATab.history => HistoryTab(c: c, now: now),
                  ATab.events => EventsTab(c: c, now: now),
                  ATab.teach => TeachTab(c: c),
                  ATab.settings => SettingsTab(c: c),
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

// --- D1 · Now -----------------------------------------------------------------------

class NowTab extends StatelessWidget {
  const NowTab({super.key, required this.c, required this.now});

  final AnomalyController c;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    final s = c.status;
    final running = s?.running ?? false;
    final last = c.last;
    final verdict = !running
        ? 'Not listening'
        : last == null
            ? 'Waiting for the first verdict'
            : (c.abnormal ? 'Abnormal sound' : 'Sounds normal');
    final color = !running || last == null ? t.text : (c.abnormal ? t.crt : t.okt);
    final start = c.recent.isEmpty ? now : c.recent.first.time;
    final pts = [for (final x in c.recent) (x.time.difference(start).inMilliseconds / 1000.0, x.score)];
    final marks = [for (final x in c.recent) if (x.anomaly) (x.time.difference(start).inMilliseconds / 1000.0, x.score)];
    final today = DateTime(now.year, now.month, now.day);
    final listened = c.listeningSince == null ? null : DateTime.now().difference(c.listeningSince!);
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          EscaCard(
            padding: const EdgeInsets.all(20),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  EscaLabel('${c.machine} · ${c.config.device.isEmpty ? 'microphone' : c.config.device}'),
                  const SizedBox(height: 8),
                  Text(verdict, style: TextStyle(fontSize: 34, fontWeight: FontWeight.w700, color: color)),
                  const SizedBox(height: 6),
                  EscaNote(last == null
                      ? (s == null ? 'esca-anomalyd is not running' : 'model ${s.model.isEmpty ? '—' : s.model}')
                      : 'Score ${last.score.toStringAsFixed(2)} · threshold ${last.threshold.toStringAsFixed(2)} · ${last.ms.round()} ms per segment'),
                ]),
              ),
              Column(children: [
                Text('Listening', style: TextStyle(fontSize: 14, color: t.text2)),
                const SizedBox(height: 8),
                EscaSwitch(value: running, onChanged: s == null ? null : (v) => unawaited(c.setListening(v))),
              ]),
            ]),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: EscaCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const EscaCardTitle('Last 10 minutes', trailing: EscaNote('score · dashed line = threshold')),
                Expanded(
                  child: pts.isEmpty
                      ? const Center(child: EscaNote('No score yet', size: 14))
                      : EscaLineChart(points: pts, threshold: last?.threshold, min: 0, max: 1, marks: marks, height: double.infinity),
                ),
                const SizedBox(height: 8),
                EscaNote(marks.isEmpty ? 'Nothing above the threshold in the last 10 minutes' : '${marks.length} segments above the threshold · see Events'),
              ]),
            ),
          ),
        ]),
      ),
      const SizedBox(width: 16),
      SizedBox(
        width: 260,
        child: ListView(padding: EdgeInsets.zero, children: [
          EscaStat(
              label: 'Segments scored',
              value: '${s?.verdicts ?? 0}',
              size: 24,
              caption: s == null || s.dropped == 0 ? 'none dropped' : '${s.dropped} dropped'),
          const SizedBox(height: 14),
          EscaStat(
              label: 'Today',
              value: '${c.eventsSince(today)} ${c.eventsSince(today) == 1 ? 'event' : 'events'}',
              caption: listened == null ? 'not listening' : 'listening for ${listened.inHours} h ${listened.inMinutes % 60} min'),
          const SizedBox(height: 14),
          EscaStat(label: 'Model', value: s?.model.isNotEmpty == true ? s!.model : '—', size: 18, caption: s?.where ?? 'not running'),
        ]),
      ),
    ]);
  }
}

// --- D2 · History --------------------------------------------------------------------

class HistoryTab extends StatelessWidget {
  const HistoryTab({super.key, required this.c, required this.now});

  final AnomalyController c;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final h = c.history;
    final start = now.subtract(c.historySpan);
    final pts = [for (final x in h) (x.time.difference(start).inMinutes / 60.0, x.score)];
    final thr = h.isEmpty ? c.threshold : h.last.threshold;
    final above = h.where((x) => x.anomaly).length;
    final label = switch (c.historySpan.inHours) { 24 => '24 hours', 168 => '7 days', _ => '30 days' };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        for (final (l, d) in [('24 hours', const Duration(hours: 24)), ('7 days', const Duration(days: 7)), ('30 days', const Duration(days: 30))]) ...[
          EscaTag(l, on: c.historySpan == d, onTap: () => unawaited(c.setSpan(d))),
          const SizedBox(width: 8),
        ],
      ]),
      const SizedBox(height: 16),
      Expanded(
        child: EscaCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            EscaCardTitle('Score over $label', trailing: const EscaNote('highest score of each minute')),
            Expanded(
              child: pts.isEmpty
                  ? const Center(child: EscaNote('Nothing recorded yet: scores are kept while this application is open', size: 14))
                  : EscaLineChart(points: pts, threshold: thr, min: 0, max: 1, height: double.infinity),
            ),
            const SizedBox(height: 8),
            EscaNote(pts.isEmpty ? '' : '$above minutes above the threshold. Gaps are times the machine was stopped or nothing listened. A rising trend can mean wear; ask ESCA to compare with last week.'),
          ]),
        ),
      ),
    ]);
  }
}

// --- D3 · Events ---------------------------------------------------------------------

class EventsTab extends StatefulWidget {
  const EventsTab({super.key, required this.c, required this.now});

  final AnomalyController c;
  final DateTime now;

  @override
  State<EventsTab> createState() => _EventsTabState();
}

class _EventsTabState extends State<EventsTab> {
  int? _sel;
  final _cause = TextEditingController();

  @override
  void dispose() {
    _cause.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    final c = widget.c;
    final list = c.events;
    final sel = list.where((e) => e.id == _sel).firstOrNull ?? list.firstOrNull;
    final thr = c.threshold ?? 0.6;
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: EscaCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: list.isEmpty
              ? const Center(child: EscaNote('No event yet', size: 14))
              : ListView(padding: EdgeInsets.zero, children: [
                  for (final (i, e) in list.indexed)
                    InkWell(
                      onTap: () => setState(() => _sel = e.id),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                            color: e.id == sel?.id ? t.sel : null, border: i == list.length - 1 ? null : Border(bottom: BorderSide(color: t.line))),
                        child: Row(children: [
                          SizedBox(
                              width: 64,
                              child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: EscaPill(e.peak.toStringAsFixed(2), tone: e.peak >= thr + 0.2 ? PillTone.critical : PillTone.warn))),
                          Expanded(
                              child: Text('${c.machine} · ${e.length.inSeconds} s above threshold',
                                  overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14))),
                          Text(when(e.start, widget.now), style: TextStyle(fontSize: 13, color: t.muted)),
                          const SizedBox(width: 12),
                          EscaPill(reviewText(e.review), tone: e.review == null ? PillTone.info : (e.review == 'false' ? PillTone.info : PillTone.ok)),
                        ]),
                      ),
                    ),
                ]),
        ),
      ),
      const SizedBox(width: 16),
      SizedBox(
        width: 380,
        child: sel == null
            ? const SizedBox()
            : EscaCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                  Text('${when(sel.start, widget.now)} · score ${sel.peak.toStringAsFixed(2)}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  Row(children: [
                    EscaButton('Play ${sel.length.inSeconds} s',
                        onPressed: sel.clip == null ? null : () => unawaited(escaAct(context, () => c.backend.play(sel.clip!)))),
                    const SizedBox(width: 10),
                    if (sel.clip == null) const Expanded(child: EscaNote('The audio of this event was not kept')),
                  ]),
                  const SizedBox(height: 18),
                  const EscaLabel('Was this a real problem?'),
                  const SizedBox(height: 8),
                  EscaField(label: 'Cause, if known (bearing, loose guard…)', controller: _cause),
                  const SizedBox(height: 10),
                  Wrap(spacing: 0, runSpacing: 8, children: [
                    EscaButton('Yes, real',
                        ghost: true,
                        onPressed: () => unawaited(c.review(sel, _cause.text.trim().isEmpty ? 'real' : 'real ${_cause.text.trim()}'))),
                    const SizedBox(width: 10),
                    EscaButton('False alarm', ghost: true, onPressed: () => unawaited(c.review(sel, 'false'))),
                  ]),
                  const SizedBox(height: 10),
                  const EscaNote('Your answer and the clip go to the AI server for training'),
                ]),
              ),
      ),
    ]);
  }
}

// --- D4 · Teach ----------------------------------------------------------------------

class TeachTab extends StatefulWidget {
  const TeachTab({super.key, required this.c});

  final AnomalyController c;

  @override
  State<TeachTab> createState() => _TeachTabState();
}

class _TeachTabState extends State<TeachTab> {
  String _label = teachLabels.first;

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    double mins(String label) => c.recorded[label.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-')] ?? 0;
    final total = c.recorded.values.fold<double>(0, (a, b) => a + b);
    final reviewed = c.events.where((e) => e.review != null && e.review != 'false').length;
    return ListView(padding: EdgeInsets.zero, children: [
      EscaCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const EscaCardTitle('Record the machine running normally'),
          const EscaNote('The model learns what "normal" sounds like for this machine. Record at least 10 minutes in each operating mode.', size: 14),
          const SizedBox(height: 14),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            SizedBox(
              width: 360,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const EscaNote('Label'),
                DropdownButton<String>(
                  value: _label,
                  isExpanded: true,
                  items: [for (final l in teachLabels) DropdownMenuItem(value: l, child: Text('${c.machine} · $l'))],
                  onChanged: c.recording ? null : (v) => setState(() => _label = v ?? _label),
                ),
              ]),
            ),
            const SizedBox(width: 16),
            EscaBusyButton(
              label: '● Record 1 minute',
              busyLabel: 'Recording…',
              busy: c.recording,
              onPressed: () => unawaited(c.record(_label, const Duration(minutes: 1))),
            ),
          ]),
        ]),
      ),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(child: EscaStat(label: 'Full speed', value: '${mins(teachLabels[0]).round()} min', caption: _left(mins(teachLabels[0])))),
        const SizedBox(width: 14),
        Expanded(child: EscaStat(label: 'Idle', value: '${mins(teachLabels[1]).round()} min', caption: _left(mins(teachLabels[1])))),
        const SizedBox(width: 14),
        Expanded(child: EscaStat(label: 'Known faults', value: '$reviewed clips', caption: 'from reviewed events')),
      ]),
      const SizedBox(height: 16),
      EscaCard(
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Send to AI server for training', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              EscaNote('${total.toStringAsFixed(0)} min of audio waiting · about ${(total * 1.92).round()} MB'),
            ]),
          ),
          EscaBusyButton(
            label: 'Upload',
            busyLabel: 'Uploading…',
            busy: c.uploading,
            onPressed: total == 0
                ? null
                : () => unawaited(escaAct(context, () async {
                      final n = await c.upload();
                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$n clips sent')));
                    })),
          ),
        ]),
      ),
    ]);
  }

  static String _left(double m) => m >= 10 ? 'enough' : '${(10 - m).ceil()} more minutes';
}

// --- D5 · Settings ---------------------------------------------------------------------

class SettingsTab extends StatelessWidget {
  const SettingsTab({super.key, required this.c});

  final AnomalyController c;

  @override
  Widget build(BuildContext context) {
    final cfg = c.config;
    final s = c.status;
    return ListView(padding: EdgeInsets.zero, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: EscaCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const EscaCardTitle('Detection'),
              EscaRow(label: 'Threshold', value: c.threshold == null ? 'from the model' : c.threshold!.toStringAsFixed(2)),
              EscaRow(label: 'An event starts', value: '${cfg.startK} of ${cfg.startN} segments above it'),
              EscaRow(label: 'It ends', value: 'after ${cfg.endM} segments below'),
              EscaRow(label: 'Microphone', value: cfg.device.isEmpty ? 'the default capture' : cfg.device),
              EscaRow(label: 'Sample rate', value: s == null || s.rate == 0 ? '—' : '${s.rate} Hz', last: true),
            ]),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: EscaCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const EscaCardTitle('Alerts'),
              const EscaRow(label: 'Notify on Home', value: 'one toast per event'),
              const EscaRow(label: 'Send events to cloud', value: 'when registered'),
              const EscaRow(label: 'Event log', value: 'start and end, with the peak'),
              EscaRow(label: 'Machine', value: c.machine, last: true),
            ]),
          ),
        ),
      ]),
      const SizedBox(height: 16),
      EscaCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const EscaCardTitle('Model'),
          EscaNote('${s?.model.isNotEmpty == true ? s!.model : 'No model'} · runs ${s?.where ?? 'nowhere yet'}${cfg.server.isEmpty ? '' : ' (${cfg.server})'}', size: 14),
          const SizedBox(height: 10),
          const EscaNote('These are set for the board in /etc/esca/anomaly.conf; esca-anomalyd reads them when it starts.'),
        ]),
      ),
    ]);
  }
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'anomaly.dart';
import 'kit/theme.dart';
import 'kit/widgets.dart';

/// How each phase looks: colour, icon, headline and one line of meaning.
class _Look {
  const _Look(this.color, this.icon, this.title, this.detail);

  final Color color;
  final IconData icon;
  final String title;
  final String detail;
}

const _looks = {
  MonitorPhase.off: _Look(EscaColors.textFaint, Icons.power_settings_new_rounded, 'Đã tắt',
      'Bật giám sát để bắt đầu lắng nghe máy.'),
  MonitorPhase.listening: _Look(EscaColors.info, Icons.hearing_rounded, 'Đang lắng nghe',
      'Đang chờ kết quả phân tích đầu tiên từ máy chủ AI…'),
  MonitorPhase.normal: _Look(EscaColors.good, Icons.check_circle_rounded, 'Bình thường',
      'Âm thanh của máy nằm trong ngưỡng bình thường.'),
  MonitorPhase.abnormal: _Look(EscaColors.bad, Icons.warning_rounded, 'Bất thường',
      'Phát hiện tiếng động bất thường — hãy kiểm tra máy.'),
  MonitorPhase.noSignal: _Look(EscaColors.warn, Icons.wifi_off_rounded, 'Mất tín hiệu',
      'Không có kết quả trong 15 giây. Kiểm tra kết nối tới máy chủ AI.'),
};

class MonitorScreen extends StatelessWidget {
  const MonitorScreen({super.key, required this.controller, required this.onBack});

  final MonitorController controller;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final phase = controller.phase;
          final look = _looks[phase]!;
          return EscaBackground(
            // The whole screen leans red while the machine sounds wrong, so
            // the state reads from across the room.
            tint: phase == MonitorPhase.abnormal ? EscaColors.bad : EscaColors.violet,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(40, 32, 40, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    EscaTopBar(
                      icon: Icons.graphic_eq_rounded,
                      color: EscaColors.violet,
                      title: 'Giám sát âm thanh',
                      subtitle: controller.model.isEmpty
                          ? 'Phát hiện âm thanh bất thường của máy'
                          : 'Mô hình ${controller.model}',
                      onBack: onBack,
                      trailing: [_PowerButton(controller: controller)],
                    ),
                    FaultBanner(message: controller.error),
                    const SizedBox(height: 28),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: 620,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: _VerdictCard(controller: controller, look: look)),
                                const SizedBox(height: 20),
                                _Metrics(controller: controller),
                              ],
                            ),
                          ),
                          const SizedBox(width: 24),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(flex: 3, child: _HistoryCard(controller: controller)),
                                const SizedBox(height: 20),
                                Expanded(flex: 2, child: _AlarmsCard(controller: controller)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PowerButton extends StatelessWidget {
  const _PowerButton({required this.controller});

  final MonitorController controller;

  @override
  Widget build(BuildContext context) {
    final on = controller.running;
    final icon = controller.busy
        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4))
        : Icon(on ? Icons.stop_circle_outlined : Icons.play_arrow_rounded);
    final label = Text(on ? 'Tắt giám sát' : 'Bật giám sát');
    const padding = EdgeInsets.symmetric(horizontal: 26, vertical: 18);
    const shape = StadiumBorder();

    if (on) {
      return OutlinedButton.icon(
        onPressed: controller.busy ? null : controller.toggle,
        icon: icon,
        label: label,
        style: OutlinedButton.styleFrom(
          foregroundColor: EscaColors.bad,
          side: BorderSide(color: EscaColors.bad.withValues(alpha: 0.6)),
          padding: padding,
          shape: shape,
        ),
      );
    }
    return FilledButton.icon(
      onPressed: controller.busy ? null : controller.toggle,
      icon: icon,
      label: label,
      style: FilledButton.styleFrom(padding: padding, shape: shape),
    );
  }
}

class _VerdictCard extends StatelessWidget {
  const _VerdictCard({required this.controller, required this.look});

  final MonitorController controller;
  final _Look look;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final latest = controller.latest;
    final showScore =
        controller.phase == MonitorPhase.normal || controller.phase == MonitorPhase.abnormal;

    return EscaCard(
      highlight: controller.phase == MonitorPhase.abnormal ? EscaColors.bad : null,
      padding: const EdgeInsets.all(32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('TRẠNG THÁI HIỆN TẠI', style: text.labelSmall),
          const Spacer(),
          Row(
            children: [
              _Halo(
                  color: look.color,
                  icon: look.icon,
                  pulsing: controller.phase == MonitorPhase.abnormal),
              const SizedBox(width: 28),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: Column(
                    key: ValueKey(look.title),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(look.title,
                          style: text.displayMedium?.copyWith(color: look.color, height: 1.05)),
                      const SizedBox(height: 10),
                      Text(look.detail,
                          style: text.bodyLarge?.copyWith(color: EscaColors.textDim, height: 1.4)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const Spacer(),
          AnimatedOpacity(
            duration: const Duration(milliseconds: 300),
            opacity: showScore && latest != null ? 1 : 0.25,
            child: _ScoreGauge(verdict: latest, color: look.color),
          ),
        ],
      ),
    );
  }
}

/// The phase icon inside rings of its own colour, breathing while abnormal.
class _Halo extends StatefulWidget {
  const _Halo({required this.color, required this.icon, required this.pulsing});

  final Color color;
  final IconData icon;
  final bool pulsing;

  @override
  State<_Halo> createState() => _HaloState();
}

class _HaloState extends State<_Halo> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_Halo oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (widget.pulsing) {
      if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
    } else {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) {
        final t = Curves.easeInOut.transform(_pulse.value);
        return AnimatedContainer(
          duration: const Duration(milliseconds: 400),
          width: 132,
          height: 132,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.color.withValues(alpha: 0.10 + 0.08 * t),
            border: Border.all(color: widget.color.withValues(alpha: 0.35 + 0.3 * t), width: 2),
            boxShadow: [
              BoxShadow(
                color: widget.color.withValues(alpha: 0.12 + 0.25 * t),
                blurRadius: 30 + 30 * t,
              ),
            ],
          ),
          child: child,
        );
      },
      child: Icon(widget.icon, size: 64, color: widget.color),
    );
  }
}

/// Where the latest score sits against the threshold, on a scale wide enough
/// to show both with room either side.
class _ScoreGauge extends StatelessWidget {
  const _ScoreGauge({required this.verdict, required this.color});

  final Verdict? verdict;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final v = verdict;
    final threshold = v?.threshold ?? 0.35;
    final score = v?.score ?? threshold;
    final hi = math.max(threshold * 1.5, score * 1.1);
    final scoreT = (score / hi).clamp(0.0, 1.0);
    final thresholdT = (threshold / hi).clamp(0.0, 1.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('Điểm bất thường', style: text.bodyMedium?.copyWith(color: EscaColors.textDim)),
            const Spacer(),
            Text(v == null ? '—' : score.toStringAsFixed(4),
                style: text.titleLarge
                    ?.copyWith(color: color, fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 34,
          child: LayoutBuilder(builder: (context, box) {
            final w = box.maxWidth;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  top: 6,
                  left: 0,
                  right: 0,
                  height: 10,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(5),
                      gradient: const LinearGradient(colors: [
                        Color(0x5534D399),
                        Color(0x55F5B544),
                        Color(0x88F26B6B),
                      ]),
                    ),
                  ),
                ),
                // The line that decides it.
                Positioned(
                  left: w * thresholdT - 1,
                  top: 0,
                  width: 2,
                  height: 22,
                  child: const ColoredBox(color: EscaColors.text),
                ),
                Positioned(
                  left: w * thresholdT - 40,
                  top: 22,
                  width: 80,
                  child: Text('ngưỡng ${threshold.toStringAsFixed(3)}',
                      textAlign: TextAlign.center,
                      style: text.labelSmall?.copyWith(letterSpacing: 0)),
                ),
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeOutCubic,
                  left: w * scoreT - 11,
                  top: 0,
                  width: 22,
                  height: 22,
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: color,
                      border: Border.all(color: EscaColors.background, width: 3),
                      boxShadow: [BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 12)],
                    ),
                  ),
                ),
              ],
            );
          }),
        ),
      ],
    );
  }
}

class _Metrics extends StatelessWidget {
  const _Metrics({required this.controller});

  final MonitorController controller;

  @override
  Widget build(BuildContext context) {
    final latest = controller.latest;
    final rate = controller.verdictCount == 0
        ? '—'
        : (100 * controller.alarmCount / controller.verdictCount).toStringAsFixed(1);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: MetricTile(
                label: 'Suy luận',
                icon: Icons.timer_outlined,
                value: latest == null ? '—' : latest.inferenceMs.toStringAsFixed(0),
                unit: 'ms',
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: MetricTile(
                label: 'Phân đoạn',
                icon: Icons.segment_rounded,
                value: '${controller.verdictCount}',
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: MetricTile(
                label: 'Bất thường',
                icon: Icons.warning_amber_rounded,
                value: '${controller.alarmCount}',
                color: controller.alarmCount > 0 ? EscaColors.bad : EscaColors.text,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: MetricTile(
                label: 'Tỉ lệ bất thường',
                icon: Icons.percent_rounded,
                value: rate,
                unit: rate == '—' ? '' : '%',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.controller});

  final MonitorController controller;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final history = controller.history;
    return EscaCard(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('Lịch sử điểm số', style: text.titleMedium),
              const SizedBox(width: 12),
              Text('~6 phút gần nhất', style: text.bodySmall),
              const Spacer(),
              const _Legend(color: EscaColors.good, label: 'Bình thường'),
              const SizedBox(width: 18),
              const _Legend(color: EscaColors.bad, label: 'Bất thường'),
              const SizedBox(width: 18),
              const _Legend(color: EscaColors.textDim, label: 'Ngưỡng', dashed: true),
            ],
          ),
          const SizedBox(height: 20),
          Expanded(
            child: history.isEmpty
                ? Center(
                    child: Text(
                      controller.running
                          ? 'Chưa có kết quả nào — mỗi phân đoạn dài 2 giây.'
                          : 'Lịch sử bắt đầu khi bật giám sát.',
                      style: text.bodyMedium?.copyWith(color: EscaColors.textFaint),
                    ),
                  )
                : RepaintBoundary(
                    child: CustomPaint(
                      painter: _HistoryPainter(history),
                      size: Size.infinite,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label, this.dashed = false});

  final Color color;
  final String label;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: dashed ? 16 : 10,
          height: dashed ? 2 : 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(dashed ? 1 : 3),
          ),
        ),
        const SizedBox(width: 8),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

/// Bars of recent scores, scaled around the threshold rather than from zero:
/// the interesting range is a narrow band either side of it, and a plot from
/// zero would be a flat line.
class _HistoryPainter extends CustomPainter {
  _HistoryPainter(this.history);

  final List<Verdict> history;

  @override
  void paint(Canvas canvas, Size size) {
    final threshold = history.last.threshold;
    var lo = threshold, hi = threshold;
    for (final v in history) {
      lo = math.min(lo, v.score);
      hi = math.max(hi, v.score);
    }
    final pad = math.max((hi - lo) * 0.15, 1e-6);
    lo -= pad;
    hi += pad;

    double y(double score) => size.height - (score - lo) / (hi - lo) * size.height;

    // Grid: three faint lines so the bars have something to be read against.
    final grid = Paint()
      ..color = EscaColors.border
      ..strokeWidth = 1;
    for (var i = 1; i <= 3; i++) {
      final gy = size.height * i / 4;
      canvas.drawLine(Offset(0, gy), Offset(size.width, gy), grid);
    }

    final slot = size.width / MonitorController.historyLength;
    final barWidth = math.max(1.5, slot * 0.66);
    final start = MonitorController.historyLength - history.length;
    for (var i = 0; i < history.length; i++) {
      final v = history[i];
      final x = (start + i) * slot + (slot - barWidth) / 2;
      final top = y(v.score);
      final paint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: v.anomaly
              ? [EscaColors.bad, EscaColors.bad.withValues(alpha: 0.25)]
              : [EscaColors.good, EscaColors.good.withValues(alpha: 0.2)],
        ).createShader(Rect.fromLTRB(x, top, x + barWidth, size.height));
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(x, top, x + barWidth, size.height),
          topLeft: Radius.circular(barWidth / 2),
          topRight: Radius.circular(barWidth / 2),
        ),
        paint,
      );
    }

    // The line that decides it, dashed.
    final ty = y(threshold);
    final dash = Paint()
      ..color = EscaColors.text.withValues(alpha: 0.7)
      ..strokeWidth = 1.5;
    for (double x = 0; x < size.width; x += 10) {
      canvas.drawLine(Offset(x, ty), Offset(math.min(x + 5, size.width), ty), dash);
    }
  }

  @override
  bool shouldRepaint(_HistoryPainter old) =>
      old.history.length != history.length || old.history.lastOrNull != history.lastOrNull;
}

class _AlarmsCard extends StatelessWidget {
  const _AlarmsCard({required this.controller});

  final MonitorController controller;

  static String _time(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:'
      '${t.second.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final alarms = controller.recentAlarms;
    return EscaCard(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Cảnh báo gần đây', style: text.titleMedium),
          const SizedBox(height: 8),
          Expanded(
            child: alarms.isEmpty
                ? Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.verified_outlined, color: EscaColors.textFaint),
                        const SizedBox(width: 10),
                        Text('Chưa có cảnh báo nào',
                            style: text.bodyMedium?.copyWith(color: EscaColors.textFaint)),
                      ],
                    ),
                  )
                : ListView.separated(
                    padding: EdgeInsets.zero,
                    itemCount: alarms.length,
                    separatorBuilder: (context, i) =>
                        const Divider(height: 1, color: EscaColors.border),
                    itemBuilder: (context, i) {
                      final a = alarms[i];
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Row(
                          children: [
                            const Icon(Icons.warning_rounded, size: 20, color: EscaColors.bad),
                            const SizedBox(width: 12),
                            Text(_time(a.at),
                                style: text.bodyLarge
                                    ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                            const SizedBox(width: 16),
                            Text('phân đoạn #${a.sequence}', style: text.bodySmall),
                            const Spacer(),
                            Text('điểm ${a.score.toStringAsFixed(4)}',
                                style: text.bodyMedium?.copyWith(color: EscaColors.bad)),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

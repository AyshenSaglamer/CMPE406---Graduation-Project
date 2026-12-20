import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../data/lab_store.dart';
import '../data/lab_trends.dart';
import '../services/api_exception.dart';
import '../utils/form_helpers.dart';
import 'lab_results_screen.dart' show labAccent, labAccentLight;

/// How one lab test changed over time: the latest value, a chart of every
/// result of the last year with the general target range, and the list of
/// results (a result can be deleted here).
class LabTrendScreen extends StatefulWidget {
  const LabTrendScreen({super.key, required this.code, this.store});

  /// Catalogue code, e.g. "HBA1C".
  final String code;

  /// Defaults to [labStore].
  final LabStore? store;

  @override
  State<LabTrendScreen> createState() => _LabTrendScreenState();
}

class _LabTrendScreenState extends State<LabTrendScreen> {
  LabStore get _store => widget.store ?? labStore;

  LabTrend? get _trend {
    for (final t in labTrends(_store.results, _store.types)) {
      if (t.code == widget.code) {
        return t;
      }
    }
    return null;
  }

  Future<void> _delete(LabTrend trend, LabResultRecord r) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this result?'),
        content: Text(
          '${trend.name} ${formatNumber(r.value)} ${r.unit}, '
          '${formatDateTime(r.takenAt)}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    try {
      await _store.deleteResult(r.id);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final trend = _trend;
        return Scaffold(
          backgroundColor: const Color(0xFFF7FAFD),
          appBar: AppBar(
            title: Text(trend?.name ?? 'Lab result'),
            backgroundColor: const Color(0xFFF7FAFD),
          ),
          body: trend == null
              ? const Center(
                  child: Text(
                    'No results of this test in the last year.',
                    style: TextStyle(fontSize: 13, color: Color(0xFF718096)),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
                  children: [
                    _Latest(trend: trend),
                    const SizedBox(height: 16),
                    _ChartCard(trend: trend),
                    const SizedBox(height: 20),
                    const Text(
                      'All results',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 10),
                    for (final r in trend.results)
                      _ResultRow(
                        record: r,
                        type: trend.type,
                        onDelete: () => _delete(trend, r),
                      ),
                  ],
                ),
        );
      },
    );
  }
}

/// Text and colour of a result's target status, shared with the results
/// list. Null label when the catalogue has no range for it.
(String?, Color) labStatusLabel(LabTargetStatus status) => switch (status) {
      LabTargetStatus.inRange => ('In range', const Color(0xFF2F9E5B)),
      LabTargetStatus.high => ('High', const Color(0xFFD9534F)),
      LabTargetStatus.low => ('Low', const Color(0xFFE08E0B)),
      LabTargetStatus.unknown => (null, const Color(0xFF718096)),
    };

/// "Up 0.4 % since 14/09/2026", "No change since ..." or null with one
/// result. Neutral on purpose: for some tests up is good (HDL), for others
/// it is not (HbA1c); the target status says where the value stands.
String? labChangeText(LabTrend trend) {
  final change = trend.change;
  final before = trend.previous;
  if (change == null || before == null) {
    return null;
  }
  final since = 'since ${formatLabDate(before.takenAt)}';
  if (change.abs() < 1e-9) {
    return 'No change $since';
  }
  final amount = formatNumber(double.parse(change.abs().toStringAsFixed(2)));
  return '${change > 0 ? 'Up' : 'Down'} $amount ${trend.latest.unit} $since';
}

class _Latest extends StatelessWidget {
  const _Latest({required this.trend});

  final LabTrend trend;

  @override
  Widget build(BuildContext context) {
    final latest = trend.latest;
    final (label, color) = labStatusLabel(trend.status);
    final change = labChangeText(trend);
    final type = trend.type;
    final range = type == null || latest.unit != type.unit
        ? null
        : switch ((type.targetMin, type.targetMax)) {
            (final double min, final double max) =>
              'Target ${formatNumber(min)}–${formatNumber(max)} ${type.unit}',
            (null, final double max) =>
              'Target below ${formatNumber(max)} ${type.unit}',
            (final double min, null) =>
              'Target above ${formatNumber(min)} ${type.unit}',
            _ => null,
          };

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: labAccentLight,
        borderRadius: BorderRadius.circular(25),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Latest · ${formatLabDate(latest.takenAt)}',
            style: const TextStyle(fontSize: 12, color: Color(0xFF35635D)),
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${formatNumber(latest.value)} ${latest.unit}',
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1D3B37),
                ),
              ),
              if (label != null) ...[
                const SizedBox(width: 10),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (change != null) ...[
            const SizedBox(height: 6),
            Text(
              change,
              style: const TextStyle(fontSize: 12, color: Color(0xFF35635D)),
            ),
          ],
          if (range != null) ...[
            const SizedBox(height: 2),
            Text(
              range,
              style: const TextStyle(fontSize: 12, color: Color(0xFF35635D)),
            ),
          ],
        ],
      ),
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.trend});

  final LabTrend trend;

  @override
  Widget build(BuildContext context) {
    final points = trend.chartPoints;
    if (points.length < 2) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(18),
          child: Row(
            children: [
              Icon(Icons.show_chart_rounded, color: Color(0xFF9AA5B1)),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Only one result so far. Add your next lab result to see '
                  'how this value changes.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF718096)),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 18, 18, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 10, bottom: 12),
              child: Text(
                'Last year · ${points.length} results',
                style:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
              ),
            ),
            SizedBox(
              height: 200,
              child: LabTrendChart(trend: trend),
            ),
            if (_hasRange(trend))
              const Padding(
                padding: EdgeInsets.only(left: 10, top: 6),
                child: Text(
                  'Green band: general target range',
                  style: TextStyle(fontSize: 11, color: Color(0xFF718096)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

bool _hasRange(LabTrend trend) {
  final type = trend.type;
  return type != null &&
      type.unit == trend.latest.unit &&
      (type.targetMin != null || type.targetMax != null);
}

/// Line chart of [LabTrend.chartPoints] over time, with the target band.
/// [compact] draws a small sparkline without axes for the results list.
class LabTrendChart extends StatelessWidget {
  const LabTrendChart({super.key, required this.trend, this.compact = false});

  final LabTrend trend;
  final bool compact;

  static const _day = 86400000.0;

  @override
  Widget build(BuildContext context) {
    final points = trend.chartPoints;
    final spots = [
      for (final r in points)
        FlSpot(r.takenAt.millisecondsSinceEpoch / _day, r.value),
    ];
    final values = points.map((r) => r.value);
    final type = trend.type;
    final withRange = _hasRange(trend);
    final rangeMin = withRange ? type!.targetMin : null;
    final rangeMax = withRange ? type!.targetMax : null;

    var low = values.reduce(math.min);
    var high = values.reduce(math.max);
    if (!compact) {
      // Keep the target bounds in view, so the band shows where it is.
      for (final bound in [rangeMin, rangeMax]) {
        if (bound != null) {
          low = math.min(low, bound);
          high = math.max(high, bound);
        }
      }
    }
    final pad = high == low ? (high.abs() * 0.1 + 1) : (high - low) * 0.15;
    final minY = low - pad;
    final maxY = high + pad;

    final minX = spots.first.x;
    final maxX = spots.last.x;
    // Several results on one day still need some width.
    final spanX = math.max(maxX - minX, 1.0);

    // Date labels under results that are not too close to the one before.
    final labelled = <double>[];
    for (final spot in spots) {
      if (labelled.isEmpty || spot.x - labelled.last >= spanX / 5) {
        labelled.add(spot.x);
      }
    }

    return LineChart(
      LineChartData(
        clipData: const FlClipData.all(),
        minX: minX - (compact ? 0 : spanX * 0.04),
        maxX: maxX + (compact ? 0 : spanX * 0.04),
        minY: minY,
        maxY: maxY,
        lineTouchData: LineTouchData(
          enabled: !compact,
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => const Color(0xFF1D3B37),
            getTooltipItems: (touched) => [
              for (final s in touched)
                LineTooltipItem(
                  '${formatNumber(s.y)} ${trend.latest.unit}\n'
                  '${formatLabDate(DateTime.fromMillisecondsSinceEpoch((s.x * _day).round()))}',
                  const TextStyle(color: Colors.white, fontSize: 11),
                ),
            ],
          ),
        ),
        gridData: FlGridData(
          show: !compact,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) =>
              const FlLine(color: Color(0xFFE9EEF3), strokeWidth: 1),
        ),
        borderData: FlBorderData(show: false),
        rangeAnnotations: RangeAnnotations(
          horizontalRangeAnnotations: [
            if (withRange && !compact)
              HorizontalRangeAnnotation(
                y1: rangeMin ?? minY,
                y2: rangeMax ?? maxY,
                color: const Color(0x2235B779),
              ),
          ],
        ),
        titlesData: compact
            ? const FlTitlesData(show: false)
            : FlTitlesData(
                topTitles: const AxisTitles(),
                rightTitles: const AxisTitles(),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 40,
                    getTitlesWidget: (value, meta) {
                      if (value == meta.min || value == meta.max) {
                        return const SizedBox.shrink();
                      }
                      return Text(
                        formatNumber(double.parse(value.toStringAsFixed(1))),
                        style: const TextStyle(
                            fontSize: 10, color: Color(0xFF8A97A5)),
                      );
                    },
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 26,
                    getTitlesWidget: (value, meta) {
                      // Called once per day: label the day of a result.
                      final x = labelled
                          .where((l) => (l - value).abs() < 0.5)
                          .firstOrNull;
                      if (x == null) {
                        return const SizedBox.shrink();
                      }
                      final d = DateTime.fromMillisecondsSinceEpoch(
                          (x * _day).round());
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          '${d.day.toString().padLeft(2, '0')}/'
                          '${d.month.toString().padLeft(2, '0')}',
                          style: const TextStyle(
                              fontSize: 10, color: Color(0xFF8A97A5)),
                        ),
                      );
                    },
                    interval: 1,
                  ),
                ),
              ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            color: labAccent,
            barWidth: compact ? 2 : 3,
            isCurved: false,
            dotData: FlDotData(
              show: true,
              getDotPainter: (spot, _, _, _) => FlDotCirclePainter(
                radius: compact ? 2.2 : 4,
                color: Colors.white,
                strokeWidth: compact ? 1.5 : 2.5,
                strokeColor: labAccent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({
    required this.record,
    required this.type,
    required this.onDelete,
  });

  final LabResultRecord record;
  final LabTestType? type;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final (label, color) = labStatusLabel(labTargetStatus(record, type));
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                formatDateTime(record.takenAt),
                style: const TextStyle(fontSize: 13),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${formatNumber(record.value)} ${record.unit}',
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w800),
                ),
                if (label != null)
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
              ],
            ),
            IconButton(
              tooltip: 'Delete result',
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline_rounded,
                  color: Color(0xFF9AA5B1)),
            ),
          ],
        ),
      ),
    );
  }
}

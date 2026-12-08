import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../data/glucose_store.dart';
import '../../theme/app_theme.dart';
import '../pages/patients_page.dart' show GlucoseColors;

/// Glucose readings of a period on a time axis, the patient's target range as
/// a green band and each reading coloured below / in / above range.
class GlucoseTrendChart extends StatelessWidget {
  const GlucoseTrendChart({
    super.key,
    required this.readings,
    required this.from,
    required this.to,
    required this.targetMin,
    required this.targetMax,
    this.height = 280,
  });

  /// Any order.
  final List<GlucoseRecord> readings;
  final DateTime from;
  final DateTime to;
  final int targetMin;
  final int targetMax;
  final double height;

  double _x(DateTime t) => t.difference(from).inMinutes / (60 * 24);

  @override
  Widget build(BuildContext context) {
    final records = [...readings]..sort((a, b) => a.time.compareTo(b.time));
    final days = to.difference(from).inMinutes / (60 * 24);
    final highest = records.isEmpty ? 0.0 : records.map((r) => r.value).reduce(math.max);
    final maxY = (math.max(highest, targetMax + 60) / 50).ceil() * 50.0;
    final labelEvery = days <= 7 ? 1 : (days <= 14 ? 2 : (days <= 30 ? 5 : 15));

    return SizedBox(
      height: height,
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: days,
          minY: 0,
          maxY: maxY,
          clipData: const FlClipData.all(),
          rangeAnnotations: RangeAnnotations(
            horizontalRangeAnnotations: [
              HorizontalRangeAnnotation(
                y1: targetMin.toDouble(),
                y2: targetMax.toDouble(),
                color: GlucoseColors.inRange.withValues(alpha: 0.10),
              ),
            ],
          ),
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: 50,
            getDrawingHorizontalLine: (_) =>
                const FlLine(color: Color(0xFFEEF3F8), strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => DiaMateTheme.textPrimary,
              getTooltipItems: (spots) => [
                for (final spot in spots)
                  LineTooltipItem(
                    '${records[spot.spotIndex].value.round()} mg/dL\n'
                    '${_dateTime(records[spot.spotIndex].time)}',
                    const TextStyle(color: Colors.white, fontSize: 12),
                  ),
              ],
            ),
          ),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 40,
                interval: 50,
                getTitlesWidget: (value, meta) => Text(
                  value.toInt().toString(),
                  style: const TextStyle(fontSize: 11, color: DiaMateTheme.textSecondary),
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 28,
                interval: labelEvery.toDouble(),
                getTitlesWidget: (value, meta) {
                  if (value % 1 != 0 || value >= days) return const SizedBox.shrink();
                  final day = from.add(Duration(days: value.toInt()));
                  return Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '${_two(day.day)}.${_two(day.month)}',
                      style: const TextStyle(fontSize: 11, color: DiaMateTheme.textSecondary),
                    ),
                  );
                },
              ),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: [for (final r in records) FlSpot(_x(r.time), r.value)],
              isCurved: false,
              barWidth: 1.5,
              color: const Color(0xFFB8C7D9),
              dotData: FlDotData(
                getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
                  radius: records.length > 200 ? 2.5 : 4,
                  color: GlucoseColors.of(spot.y.round(), targetMin, targetMax),
                  strokeWidth: 0,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  static String _dateTime(DateTime t) =>
      '${_two(t.day)}.${_two(t.month)} ${_two(t.hour)}:${_two(t.minute)}';
}

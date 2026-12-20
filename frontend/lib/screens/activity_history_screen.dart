import 'package:flutter/material.dart';

import '../data/activity_store.dart';
import '../data/log_store.dart';
import '../data/offline_queue.dart';
import '../services/api_exception.dart';
import '../utils/form_helpers.dart';
import 'activity_entry_screen.dart';

const _accent = Color(0xFF35B779);

/// "walking" -> "Walking": the type is free text, stored as typed.
String activityLabel(String type) =>
    type.isEmpty ? type : type[0].toUpperCase() + type.substring(1);

/// The logged-in patient's activity of the last 14 days
/// (GET /patients/{id}/activity-logs), newest first. An entry can be deleted
/// here and a new one added. Same layout as the insulin history.
class ActivityHistoryScreen extends StatefulWidget {
  const ActivityHistoryScreen({super.key, this.store, this.queue});

  /// Defaults to [activityStore].
  final LogStore<ActivityRecord>? store;

  /// Defaults to [offlineQueue]; entries saved without a connection wait there.
  final OfflineQueue? queue;

  @override
  State<ActivityHistoryScreen> createState() => _ActivityHistoryScreenState();
}

class _ActivityHistoryScreenState extends State<ActivityHistoryScreen> {
  LogStore<ActivityRecord> get _store => widget.store ?? activityStore;
  OfflineQueue get _queue => widget.queue ?? offlineQueue;

  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_loading) {
      setState(() {
        _loading = true;
      });
    }

    String? error;
    try {
      await _store.load();
    } on ApiException catch (e) {
      error = e.message;
    }

    if (mounted) {
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  Future<void> _add() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ActivityEntryScreen(store: widget.store),
      ),
    );
  }

  Future<void> _delete(ActivityRecord record) async {
    final minutes = record.durationMinutes;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this activity?'),
        content: Text(
          '${activityLabel(record.activityType)}'
          '${minutes == null ? '' : ', ${formatNumber(minutes)} min'}, '
          '${formatDateTime(record.startedAt)}',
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
      await _store.delete(record.id);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
      return;
    }

    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Activity deleted.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7FAFD),
      appBar: AppBar(
        title: const Text('Activity History'),
        backgroundColor: const Color(0xFFF7FAFD),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        backgroundColor: _accent,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add activity'),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([_store, _queue]),
        builder: (context, _) {
          final records = _store.value;
          final pending = _queue.value
              .where((p) => p.resource == _store.resource)
              .length;

          return RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 96),
              children: [
                _Summary(records: records),
                if (pending > 0) ...[
                  const SizedBox(height: 12),
                  _Notice(
                    icon: Icons.cloud_off_rounded,
                    text: pending == 1
                        ? '1 activity saved without internet will appear '
                            'here once it is sent.'
                        : '$pending activities saved without internet will '
                            'appear here once they are sent.',
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  _Notice(icon: Icons.error_outline_rounded, text: _error!),
                ],
                const SizedBox(height: 18),
                if (_loading && records.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 40),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (records.isEmpty)
                  const _Empty()
                else
                  for (final record in records)
                    _ActivityCard(
                      record: record,
                      onDelete: () => _delete(record),
                    ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Minutes today and in the 14 days of the list.
class _Summary extends StatelessWidget {
  const _Summary({required this.records});

  final List<ActivityRecord> records;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    double minutes(Iterable<ActivityRecord> rs) =>
        rs.fold<double>(0, (sum, r) => sum + (r.durationMinutes ?? 0));
    final today = minutes(records.where((r) =>
        r.startedAt.year == now.year &&
        r.startedAt.month == now.month &&
        r.startedAt.day == now.day));

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFEAF8EE), Color(0xFFF5FCF7)],
        ),
        borderRadius: BorderRadius.circular(25),
      ),
      child: Row(
        children: [
          Expanded(
            child: _SummaryValue(label: 'Today', value: '${formatNumber(today)} min'),
          ),
          Expanded(
            child: _SummaryValue(
              label: 'Last 14 days',
              value: '${formatNumber(minutes(records))} min',
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryValue extends StatelessWidget {
  const _SummaryValue({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: Color(0xFF5F7A68)),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: Color(0xFF1F3A2A),
          ),
        ),
      ],
    );
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({required this.record, required this.onDelete});

  final ActivityRecord record;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final minutes = record.durationMinutes;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(13, 13, 4, 13),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: const Color(0xFFEAF8EE),
                borderRadius: BorderRadius.circular(15),
              ),
              child: const Icon(Icons.directions_run_rounded, color: _accent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    activityLabel(record.activityType),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    formatRelativeDay(record.startedAt),
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF718096),
                    ),
                  ),
                ],
              ),
            ),
            Text(
              minutes == null ? '\u2014' : '${formatNumber(minutes)} min',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
            ),
            IconButton(
              tooltip: 'Delete',
              onPressed: onDelete,
              icon: const Icon(
                Icons.delete_outline_rounded,
                color: Color(0xFF9AA5B1),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF9F2),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icon, color: _accent, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 12, color: Color(0xFF55705E)),
            ),
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(top: 40),
      child: Column(
        children: [
          Icon(Icons.directions_run_rounded, size: 48, color: Color(0xFFC6D0DA)),
          SizedBox(height: 12),
          Text(
            'No activity in the last 14 days.',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          SizedBox(height: 4),
          Text(
            'Tap "Add activity" to record one.',
            style: TextStyle(fontSize: 12, color: Color(0xFF718096)),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../data/insulin_store.dart';
import '../data/log_store.dart';
import '../data/offline_queue.dart';
import '../services/api_exception.dart';
import '../utils/form_helpers.dart';
import 'insulin_entry_screen.dart';

const _accent = Color(0xFF765BD4);

/// The logged-in patient's insulin and medication doses of the last 14 days
/// (GET /patients/{id}/insulin-logs), newest first. A dose can be deleted
/// here and a new one added.
class InsulinHistoryScreen extends StatefulWidget {
  const InsulinHistoryScreen({super.key, this.store, this.queue});

  /// Defaults to [insulinStore].
  final LogStore<InsulinRecord>? store;

  /// Defaults to [offlineQueue]; doses saved without a connection wait there.
  final OfflineQueue? queue;

  @override
  State<InsulinHistoryScreen> createState() => _InsulinHistoryScreenState();
}

class _InsulinHistoryScreenState extends State<InsulinHistoryScreen> {
  LogStore<InsulinRecord> get _store => widget.store ?? insulinStore;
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
        builder: (_) => InsulinEntryScreen(store: widget.store),
      ),
    );
  }

  Future<void> _delete(InsulinRecord record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this dose?'),
        content: Text(
          '${formatNumber(record.doseUnits)} units of ${record.displayName}, '
          '${formatDateTime(record.administeredAt)}',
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
          .showSnackBar(const SnackBar(content: Text('Dose deleted.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7FAFD),
      appBar: AppBar(
        title: const Text('Insulin History'),
        backgroundColor: const Color(0xFFF7FAFD),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        backgroundColor: _accent,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add dose'),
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
                        ? '1 dose saved without internet will appear here '
                            'once it is sent.'
                        : '$pending doses saved without internet will appear '
                            'here once they are sent.',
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
                    _DoseCard(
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

/// Today's total and the number of doses in the list.
class _Summary extends StatelessWidget {
  const _Summary({required this.records});

  final List<InsulinRecord> records;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final todayTotal = records
        .where((r) =>
            r.administeredAt.year == now.year &&
            r.administeredAt.month == now.month &&
            r.administeredAt.day == now.day)
        .fold<double>(0, (sum, r) => sum + r.doseUnits);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFF0ECFF), Color(0xFFF8F5FF)],
        ),
        borderRadius: BorderRadius.circular(25),
      ),
      child: Row(
        children: [
          Expanded(
            child: _SummaryValue(
              label: 'Today',
              value: '${formatNumber(todayTotal)} units',
            ),
          ),
          Expanded(
            child: _SummaryValue(
              label: 'Last 14 days',
              value: records.length == 1 ? '1 dose' : '${records.length} doses',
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
          style: const TextStyle(fontSize: 12, color: Color(0xFF776D89)),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: Color(0xFF31294B),
          ),
        ),
      ],
    );
  }
}

class _DoseCard extends StatelessWidget {
  const _DoseCard({required this.record, required this.onDelete});

  final InsulinRecord record;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final details = [
      if (record.productName != null && record.type != 'Other') record.type,
      record.deliveryMethod,
      formatRelativeDay(record.administeredAt),
    ].join(' \u2022 ');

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
                color: const Color(0xFFF0ECFF),
                borderRadius: BorderRadius.circular(15),
              ),
              child: const Icon(Icons.medication_rounded, color: _accent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    record.displayName,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    details,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF718096),
                    ),
                  ),
                ],
              ),
            ),
            Text(
              '${formatNumber(record.doseUnits)} units',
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
        color: const Color(0xFFF4F0FF),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icon, color: _accent, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 12, color: Color(0xFF665C7A)),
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
          Icon(Icons.medication_outlined, size: 48, color: Color(0xFFC6D0DA)),
          SizedBox(height: 12),
          Text(
            'No insulin doses in the last 14 days.',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          SizedBox(height: 4),
          Text(
            'Tap "Add dose" to record one.',
            style: TextStyle(fontSize: 12, color: Color(0xFF718096)),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../data/recommendation_store.dart';
import '../services/api_exception.dart';
import '../services/auth_service.dart';
import '../utils/form_helpers.dart';
import '../widgets/ai_chat_button.dart';

/// The logged-in patient's notes from their doctors
/// (GET /patients/{id}/recommendations), newest first. Opening the screen
/// marks the unread ones as read (POST .../{nid}/read), so the doctor sees
/// "Read" on the web panel; they still show "New" until the screen is left.
class DoctorNotesScreen extends StatefulWidget {
  const DoctorNotesScreen({super.key, this.store, this.patientId});

  /// Defaults to [recommendationStore]; tests pass one with a fake backend.
  final RecommendationStore? store;

  /// Defaults to the logged-in patient.
  final int? patientId;

  @override
  State<DoctorNotesScreen> createState() => _DoctorNotesScreenState();
}

class _DoctorNotesScreenState extends State<DoctorNotesScreen> {
  static const _muted = Color(0xFF718096);
  static const _blue = Color(0xFF168AF7);

  List<Recommendation> notes = [];

  /// Unread when the screen loaded them: shown as "New" while it is open.
  final Set<int> fresh = {};
  bool isLoading = true;
  String? loadError;

  RecommendationStore get _store => widget.store ?? recommendationStore;

  int? get _patientId => widget.patientId ?? authService.currentUser?.id;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = _patientId;
    if (id == null) {
      return;
    }

    setState(() {
      isLoading = true;
      loadError = null;
    });

    try {
      final result = await _store.list(id);
      if (!mounted) {
        return;
      }
      setState(() {
        notes = result;
        fresh.addAll(result.where((n) => !n.isRead).map((n) => n.id));
        isLoading = false;
      });
      await _markRead(id, result.where((n) => !n.isRead).toList());
    } on ApiException catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        isLoading = false;
        loadError = e.message;
      });
    }
  }

  /// A failure here is not shown: the note stays unread and is marked the
  /// next time.
  Future<void> _markRead(int patientId, List<Recommendation> unread) async {
    for (final note in unread) {
      try {
        final updated = await _store.markRead(patientId, note.id);
        if (!mounted) {
          return;
        }
        setState(() {
          notes = [for (final n in notes) n.id == updated.id ? updated : n];
        });
      } on ApiException {
        // Try again next time.
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: const AiChatButton(),
      backgroundColor: const Color(0xFFF7FAFD),
      appBar: AppBar(
        title: const Text('Doctor Notes'),
        backgroundColor: const Color(0xFFF7FAFD),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
              18, 8, 18, AiChatButton.scrollClearance),
          children: [
            const Text(
              'Notes and recommendations from the doctors on your care team.',
              style: TextStyle(fontSize: 13, color: _muted),
            ),
            const SizedBox(height: 16),
            ..._buildList(),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildList() {
    if (isLoading && notes.isEmpty) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 40),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }

    if (loadError != null) {
      return [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              children: [
                Text(loadError!, textAlign: TextAlign.center),
                TextButton(onPressed: _load, child: const Text('Try again')),
              ],
            ),
          ),
        ),
      ];
    }

    if (notes.isEmpty) {
      return const [
        Card(
          child: Padding(
            padding: EdgeInsets.all(22),
            child: Text(
              'No notes yet. When you add your doctor in Care Team, the '
              'notes they write you appear here.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: _muted),
            ),
          ),
        ),
      ];
    }

    return [
      for (final note in notes)
        Card(
          margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: fresh.contains(note.id)
                  ? _blue
                  : const Color(0xFFE9EEF5),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.medical_services_outlined,
                        size: 18, color: _blue),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        note.doctorName,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (fresh.contains(note.id))
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: _blue,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'New',
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Colors.white),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  formatRelativeDay(note.createdAt.toLocal()),
                  style: const TextStyle(fontSize: 12, color: _muted),
                ),
                const SizedBox(height: 10),
                Text(note.message, style: const TextStyle(fontSize: 14)),
              ],
            ),
          ),
        ),
      const Padding(
        padding: EdgeInsets.only(top: 4),
        child: Text(
          'Advice from your doctor. In an emergency call 112.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: _muted),
        ),
      ),
    ];
  }
}

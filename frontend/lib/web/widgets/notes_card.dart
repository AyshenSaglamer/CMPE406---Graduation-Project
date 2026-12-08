import 'package:flutter/material.dart';

import '../../data/recommendation_store.dart';
import '../../services/api_exception.dart';
import '../../theme/app_theme.dart';
import '../pages/patients_page.dart' show timeAgo;
import 'panel_card.dart';

/// The doctor's notes to one patient: write a new one, see the earlier notes
/// (from every doctor on the care team) and whether the patient read them.
class NotesCard extends StatefulWidget {
  const NotesCard({super.key, required this.patientId, this.store});

  final int patientId;

  /// Defaults to the app's [recommendationStore]; tests pass their own.
  final RecommendationStore? store;

  @override
  State<NotesCard> createState() => _NotesCardState();
}

class _NotesCardState extends State<NotesCard> {
  static const int maxLength = 2000;

  final controller = TextEditingController();
  List<Recommendation> notes = const [];
  bool loading = true;
  bool sending = false;
  String? error;

  RecommendationStore get store => widget.store ?? recommendationStore;

  @override
  void initState() {
    super.initState();
    controller.addListener(() => setState(() {}));
    load();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await store.list(widget.patientId);
      if (mounted) setState(() => notes = result);
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> send() async {
    final text = controller.text.trim();
    if (text.isEmpty) return;
    setState(() => sending = true);
    try {
      final note = await store.create(widget.patientId, text);
      if (!mounted) return;
      controller.clear();
      setState(() => notes = [note, ...notes]);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Note sent to the patient.')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSend = controller.text.trim().isNotEmpty && !sending;
    return PanelCard(
      title: 'Notes to the patient',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: controller,
            minLines: 3,
            maxLines: 6,
            maxLength: maxLength,
            decoration: const InputDecoration(
              hintText: 'Write a note or recommendation. The patient sees it '
                  'in the DiaMate app.',
              border: OutlineInputBorder(),
            ),
          ),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Advisory only: DiaMate is not a diagnostic tool.',
                  style: TextStyle(
                      fontSize: 12, color: DiaMateTheme.textSecondary),
                ),
              ),
              FilledButton.icon(
                onPressed: canSend ? send : null,
                icon: sending
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.send_rounded, size: 18),
                label: const Text('Send note'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (loading && notes.isEmpty)
            const Center(child: CircularProgressIndicator())
          else if (error != null)
            Row(
              children: [
                Expanded(child: MutedText(error!)),
                TextButton(onPressed: load, child: const Text('Try again')),
              ],
            )
          else if (notes.isEmpty)
            const MutedText('No notes yet.')
          else
            for (final note in notes) _NoteRow(note: note),
        ],
      ),
    );
  }
}

class _NoteRow extends StatelessWidget {
  const _NoteRow({required this.note});

  final Recommendation note;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF7FAFD),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                note.doctorName,
                style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: DiaMateTheme.textPrimary),
              ),
              const SizedBox(width: 8),
              Text(
                timeAgo(note.createdAt),
                style: const TextStyle(
                    fontSize: 12, color: DiaMateTheme.textSecondary),
              ),
              const Spacer(),
              Icon(
                note.isRead ? Icons.done_all_rounded : Icons.done_rounded,
                size: 16,
                color: note.isRead
                    ? DiaMateTheme.primary
                    : DiaMateTheme.textSecondary,
              ),
              const SizedBox(width: 4),
              Text(
                note.isRead ? 'Read' : 'Not read yet',
                style: const TextStyle(
                    fontSize: 12, color: DiaMateTheme.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(note.message,
              style: const TextStyle(color: DiaMateTheme.textPrimary)),
        ],
      ),
    );
  }
}

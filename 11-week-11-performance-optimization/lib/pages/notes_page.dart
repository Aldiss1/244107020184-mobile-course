import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/local/note.dart';
import '../data/sync.dart';
import '../providers/note_providers.dart';
import '../widgets/dirty_badge.dart';
import '../widgets/note_form_dialog.dart';
import '../widgets/note_tile.dart';
import 'posts_page.dart';
import 'settings_page.dart';

class NotesPage extends ConsumerWidget {
  const NotesPage({super.key});

  Future<void> _openForm(
    BuildContext context,
    WidgetRef ref, [
    Note? note,
  ]) async {
    final result = await showDialog<NoteFormResult>(
      context: context,
      builder: (_) => NoteFormDialog(initial: note),
    );
    if (result == null) return; // dibatalkan
    final actions = ref.read(noteActionsProvider);
    if (note == null) {
      await actions.add(result.title, result.body);
    } else {
      await actions.update(
        note.copyWith(title: result.title, body: result.body),
      );
    }
  }

  void _openPosts(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const PostsPage()),
    );
  }

  void _openSettings(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
    );
  }

  Future<void> _sync(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final count = await ref.read(noteActionsProvider).sync();
      messenger.showSnackBar(SnackBar(
        content: Text(
          count == 0
              ? 'Semua catatan sudah tersinkron'
              : '$count catatan berhasil disinkronkan',
        ),
      ));
    } on OfflineException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notesAsync = ref.watch(notesProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Offline Notes'),
        actions: [
          // Widget kecil dengan `select` → tidak ikut rebuild list.
          const DirtyBadge(),
          IconButton(
            tooltip: 'Posts (cache-first)',
            icon: const Icon(Icons.article_outlined),
            onPressed: () => _openPosts(context),
          ),
          IconButton(
            tooltip: 'Sinkronkan',
            icon: const Icon(Icons.sync),
            onPressed: () => _sync(context, ref),
          ),
          IconButton(
            tooltip: 'Pengaturan',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => _openSettings(context),
          ),
        ],
      ),
      body: _NotesBody(notesAsync: notesAsync),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openForm(context, ref),
        child: const Icon(Icons.add),
      ),
    );
  }
}

/// Body dipisah dari `Scaffold` supaya perubahan state catatan tidak
/// membangun ulang AppBar dan FAB.
class _NotesBody extends ConsumerWidget {
  const _NotesBody({required this.notesAsync});

  final AsyncValue<List<Note>> notesAsync;

  void _openDetail(BuildContext context, Note note) {
    if (note.id != null) {
      context.push('/note/${note.id}');
    }
  }

  void _delete(WidgetRef ref, Note note) {
    if (note.id != null) {
      ref.read(noteActionsProvider).delete(note.id!);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return notesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Gagal memuat catatan: $e')),
      data: (notes) {
        if (notes.isEmpty) {
          return const Center(child: Text('Belum ada catatan'));
        }
        return ListView.builder(
          itemCount: notes.length,
          itemBuilder: (context, index) {
            final note = notes[index];
            return NoteTile(
              note: note,
              onTap: () => _openDetail(context, note),
              onDelete: () => _delete(ref, note),
            );
          },
        );
      },
    );
  }
}

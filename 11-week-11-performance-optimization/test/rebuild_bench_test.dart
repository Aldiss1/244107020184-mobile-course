import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offline_notes/data/local/note.dart';
import 'package:offline_notes/data/repositories/note_repository.dart';
import 'package:offline_notes/pages/notes_page.dart';
import 'package:offline_notes/providers/note_providers.dart';

/// Mengukur **biaya rebuild berlebih** pada halaman daftar catatan.
///
/// Skenario: 500 catatan sudah tampil, lalu hanya *jumlah dirty* yang berubah
/// (mis. setelah sinkronisasi). Idealnya hanya badge yang dibangun ulang,
/// bukan seluruh daftar.
///
/// File ini tidak memuat logika aplikasi sehingga bisa dijalankan pada versi
/// baseline maupun optimized:
///   flutter test test/rebuild_bench_test.dart

class _Repo extends NoteRepository {
  _Repo(this.items) : super(openDb: () => throw UnimplementedError());

  final List<Note> items;
  int dirty = 0;

  @override
  Future<List<Note>> fetchNotes() async => items;

  @override
  Future<int> countDirty() async => dirty;
}

const _total = 500;

List<Note> _notes() => List.generate(
      _total,
      (i) => Note(
        id: i + 1,
        title: 'Catatan nomor $i',
        body: 'Isi catatan $i — ' * 8,
        updatedAt: DateTime(2026, 1, 1).add(Duration(minutes: i)),
      ),
    );

void main() {
  testWidgets('BENCH rebuild halaman daftar saat dirty count berubah',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repo = _Repo(_notes());
    final container = ProviderContainer(
      overrides: [noteRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: NotesPage()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Ukur biaya satu rebuild penuh halaman (baseline).
    final baselineWatch = Stopwatch()..start();
    await tester.pump();
    baselineWatch.stop();

    // Ubah HANYA dirty count, lalu ukur biaya rebuild.
    repo.dirty = 7;
    container.invalidate(dirtyCountProvider);
    await tester.pump();

    final afterWatch = Stopwatch()..start();
    container.invalidate(dirtyCountProvider);
    repo.dirty = 8;
    await tester.pump();
    afterWatch.stop();

    // ignore: avoid_print
    print('BENCH|notes-rebuild|total=$_total'
        '|idle_pump_us=${baselineWatch.elapsedMicroseconds}'
        '|dirty_change_pump_us=${afterWatch.elapsedMicroseconds}');

    expect(find.byType(NotesPage), findsOneWidget);
  });
}

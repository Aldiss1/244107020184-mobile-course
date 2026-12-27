import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offline_notes/data/local/note.dart';
import 'package:offline_notes/pages/notes_page.dart';
import 'package:offline_notes/providers/note_providers.dart';

/// Mengukur **biaya membangun daftar catatan pertama kali** (bukan scroll).
///
/// Inilah fase yang paling terdampak oleh pilihan
/// `ListView(children: [...])` vs `ListView.builder`:
/// daftar eager membangun + melayout SELURUH item, daftar lazy hanya
/// membangun item yang masuk viewport.
///
/// File ini tidak memuat logika aplikasi, sehingga bisa dijalankan pada
/// versi baseline maupun optimized:
///   flutter test test/list_build_bench_test.dart

const _total = 500;

List<Note> _notes() => List.generate(
      _total,
      (i) => Note(
        id: i + 1,
        title: 'Catatan nomor $i',
        body: 'Isi catatan $i — ' * 8,
        updatedAt: DateTime(2026, 1, 1).add(Duration(minutes: i)),
        dirty: i % 7 == 0,
      ),
    );

void main() {
  testWidgets('BENCH build awal daftar $_total catatan', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final notes = _notes();

    // 3 kali pengukuran, ambil nilai minimum (paling bebas noise).
    final samples = <int>[];
    var tilesBuilt = 0;
    for (var run = 0; run < 3; run++) {
      final container = ProviderContainer(
        overrides: [
          notesProvider.overrideWith((ref) => notes),
          dirtyCountProvider.overrideWith((ref) => 0),
        ],
      );
      final watch = Stopwatch()..start();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: NotesPage()),
        ),
      );
      await tester.pump();
      watch.stop();
      samples.add(watch.elapsedMicroseconds);
      if (run == 0) {
        // Jumlah item yang benar-benar dibangun pada frame pertama.
        tilesBuilt =
            find.byType(ListTile, skipOffstage: false).evaluate().length;
      }
      container.dispose();
      // Bersihkan tree sebelum run berikutnya.
      await tester.pumpWidget(const SizedBox.shrink());
    }

    samples.sort();

    // ignore: avoid_print
    print('BENCH|list-build|total=$_total'
        '|tiles_built=$tilesBuilt'
        '|min_us=${samples.first}'
        '|median_us=${samples[1]}'
        '|max_us=${samples.last}');

    expect(find.byType(NotesPage), findsNothing);
  });
}

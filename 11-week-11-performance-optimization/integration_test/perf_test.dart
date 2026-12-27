import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:offline_notes/data/local/db.dart';
import 'package:offline_notes/data/repositories/note_repository.dart';
import 'package:offline_notes/main.dart' as app;

/// Ukur frame nyata (UI thread build + Raster thread) saat scroll daftar.
/// Jalankan dengan:
///   flutter test integration_test/perf_test.dart -d emulator-5554 --profile
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('Baseline/After — frame timing saat scroll daftar catatan',
      (tester) async {
    // 1. Siapkan data uji yang sama untuk kedua versi (500 catatan).
    final db = await openNotesDb();
    await db.delete('notes');
    final batch = db.batch();
    for (var i = 0; i < 500; i++) {
      batch.insert('notes', {
        'title': 'Catatan nomor $i',
        'body': 'Isi catatan $i — ' * 8,
        'updated_at': DateTime(2026, 1, 1)
            .add(Duration(minutes: i))
            .toIso8601String(),
        'dirty': i % 7 == 0 ? 1 : 0,
      });
    }
    await batch.commit(noResult: true);
    expect(await NoteRepository().fetchNotes(), hasLength(500));

    // 2. Kumpulkan FrameTiming.
    final timings = <FrameTiming>[];
    void collect(List<FrameTiming> t) => timings.addAll(t);
    SchedulerBinding.instance.addTimingsCallback(collect);

    app.main();
    await tester.pumpAndSettle(const Duration(seconds: 1));

    // 3. Scroll cepat beberapa kali (skenario codelab: scroll cepat).
    final list = find.byType(Scrollable).first;

    // Warm-up: satu fling sebelum pengukuran agar shader/aset sudah siap.
    await tester.fling(list, const Offset(0, -1200), 4000);
    await tester.pumpAndSettle();

    timings.clear();
    for (var i = 0; i < 5; i++) {
      await tester.fling(list, const Offset(0, -1200), 4000);
      await tester.pumpAndSettle();
    }
    // ignore: avoid_print
    print('FRAME_COUNT=${timings.length}');

    SchedulerBinding.instance.removeTimingsCallback(collect);

    final build = timings.map((t) => t.buildDuration.inMicroseconds / 1000);
    final raster = timings.map((t) => t.rasterDuration.inMicroseconds / 1000);
    final total = timings.map((t) => t.totalSpan.inMicroseconds / 1000);

    double avg(Iterable<double> v) =>
        v.isEmpty ? 0 : v.reduce((a, b) => a + b) / v.length;

    final jankBuild = build.where((ms) => ms > 16).length;
    final jankRaster = raster.where((ms) => ms > 16).length;
    final jankTotal = total.where((ms) => ms > 16).length;
    final jankPct =
        timings.isEmpty ? 0.0 : jankTotal / timings.length * 100;

    // ignore: avoid_print
    print('RESULT|frames=${timings.length}'
        '|avg_build_ms=${avg(build).toStringAsFixed(2)}'
        '|avg_raster_ms=${avg(raster).toStringAsFixed(2)}'
        '|avg_total_ms=${avg(total).toStringAsFixed(2)}'
        '|jank_build=$jankBuild'
        '|jank_raster=$jankRaster'
        '|jank_total=$jankTotal'
        '|jank_pct=${jankPct.toStringAsFixed(1)}');

    // Data per-frame untuk grafik before/after (mirip Frame Chart DevTools).
    // ignore: avoid_print
    print('FRAME_CSV_BEGIN');
    for (var i = 0; i < timings.length; i++) {
      // ignore: avoid_print
      print('FRAME,$i,'
          '${(timings[i].buildDuration.inMicroseconds / 1000).toStringAsFixed(2)},'
          '${(timings[i].rasterDuration.inMicroseconds / 1000).toStringAsFixed(2)},'
          '${(timings[i].totalSpan.inMicroseconds / 1000).toStringAsFixed(2)}');
    }
    // ignore: avoid_print
    print('FRAME_CSV_END');

    expect(timings, isNotEmpty);
  });
}

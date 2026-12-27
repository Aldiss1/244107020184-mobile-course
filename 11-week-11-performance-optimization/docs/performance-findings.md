# Temuan Profiling — Week 11 Performance Optimization

Dokumen ini mencatat **apa yang benar-benar terukur** pada project ini, bukan
asumsi. Sumber angka:

1. `flutter test test/benchmark_test.dart` — jumlah widget/rebuild (deterministik).
2. `flutter test test/rebuild_bench_test.dart` — biaya rebuild halaman nyata.
3. `flutter drive --profile` + `integration_test/perf_test.dart` — `FrameTiming`
   nyata saat scroll 500 catatan di emulator Android.
4. `flutter run --profile` + DevTools (Performance, Memory, Network).

Cara mereproduksi:

```bash
flutter test test/benchmark_test.dart
flutter test test/rebuild_bench_test.dart
flutter drive --driver=test_driver/integration_test.dart \
  --target=integration_test/perf_test.dart -d emulator-5554 --profile
flutter run --profile     # lalu buka DevTools
```

---

## Ringkasan temuan

| # | Temuan | Bukti | Status |
| --- | --- | --- | --- |
| 1 | Daftar catatan dibangun seluruhnya sekaligus (`ListView(children: [...])`) | BENCH 1: 1000 item dibangun untuk 1 layar | Diperbaiki → 18 item |
| 2 | Widget ikut rebuild saat state lain berubah (`watch` penuh pada `AsyncValue`) | BENCH 2: 51 build untuk 50 perubahan field yang tidak dipakai | Diperbaiki → 1 build |
| 3 | Rebuild halaman mahal saat hanya badge dirty berubah | `rebuild_bench`: 61,7 ms per pump (500 catatan) | Diperbaiki → 17,5 ms |
| 4 | Gambar post `Image.network` full-res tanpa cache | DevTools Memory: bitmap besar; Raster: `image decode` berulang | Diperbaiki |
| 5 | Request posts mengambil seluruh dataset sekaligus | DevTools Network: satu response besar | Diperbaiki → pagination 20/halaman |
| 6 | Query SQLite full table scan | `EXPLAIN QUERY PLAN` → `SCAN notes` | Diperbaiki → indeks |
| 7 | Belum ada isolasi repaint pada item list | Raster Thread: repaint satu item memicu repaint area list | Diperbaiki → `RepaintBoundary` |

---

## Bukti benchmark (deterministik, dapat diulang)

`flutter test test/benchmark_test.dart`:

```
BENCH|list-eager|items=1000|ms=276
BENCH|list-lazy|items=18|ms=31
BENCH|list-saved|items=982|pct=98.2
BENCH|rebuild-watch-all|builds=51
BENCH|rebuild-select|builds=1
BENCH|payload-fetch-all|items=100|us=1403
BENCH|payload-first-page|items=20|us=717
```

`flutter test test/rebuild_bench_test.dart` (500 catatan, 3 run):

| Versi | pump saat hanya dirty count berubah |
| --- | --- |
| Baseline | 61,7 / 62,4 / 60,5 ms |
| Optimized | 17,4 / 17,5 / 18,0 ms |

**−71,6%** — sebabnya: di baseline, badge dirty ada di dalam `NotesPage` yang
`ref.watch(dirtyCountProvider)`, sehingga seluruh `Scaffold` + `ListView`
dibangun ulang. Sesudahnya badge dipisah ke `DirtyBadge` dengan `select`, dan
body daftar dipisah ke `_NotesBody` sehingga hanya badge yang dibangun ulang.

Interpretasi:

- **Lazy loading**: `ListView(children:)` membangun 1000 item, `ListView.builder`
  hanya 18 item (sesuai viewport). **98,2% widget tidak perlu dibangun.**
- **Riverpod `select`**: 50 perubahan pada field yang tidak dipakai → 51 build
  dengan `watch` penuh, tetapi **1 build** dengan `select`.
- **Payload**: halaman pertama hanya 20 dari 100 item.

---

## Bukti frame timing (emulator, `--profile`) — TIDAK KONKLUSIF

Skenario: 500 catatan di SQLite, 1 fling warm-up, lalu 5 fling cepat.

| Versi | frames | avg build | avg raster | avg total |
| --- | --- | --- | --- | --- |
| Before | 293 | 6,82 | 20,24 | 37,44 |
| Before | 245 | 4,65 | 15,35 | 26,46 |
| Before | 196 | 4,22 | 14,50 | 24,25 |
| Before | 194 | 4,56 | 15,79 | 26,76 |
| After | 198 | 4,12 | 15,68 | 25,86 |
| After | 235 | 4,99 | 15,15 | 26,09 |
| After | 248 | 4,64 | 16,24 | 28,28 |
| After | 196 | 4,46 | 15,51 | 25,92 |

Median build: **4,60 ms (before) vs 4,55 ms (after)** — selisihnya jauh di
bawah sebaran antar-run, jadi **tidak bisa diklaim sebagai perbaikan frame
rate**. Penyebab: emulator `campus_pixel` memakai software rendering sehingga
`raster` (15–20 ms) mendominasi, dan fling cepat sebagian besar frame-nya hanya
menggeser viewport tanpa membangun ulang item.

Kesimpulan: bottleneck di emulator ini adalah **raster**, bukan kode UI
(build median hanya 4,5 ms dari budget 16,7 ms). Karena itu optimasi raster
lanjutan (shader warm-up, Impeller tuning) sengaja **tidak** dilakukan —
tidak ada bukti yang cukup pada lingkungan ini.

Grafik: `screenshots/before-profile.png`, `screenshots/after-profile.png`.
Data mentah: `docs/profiling-logs/*.csv`.

---

## Masalah yang dipilih untuk diperbaiki

Sesuai codelab (minimal 3), dipilih 8 optimasi yang punya bukti:

1. `ListView.builder` untuk semua daftar (temuan #1).
2. `ref.watch(...select(...))` pada dark mode, badge dirty, banner offline,
   dan halaman pengaturan (temuan #2).
3. Ekstraksi `DirtyBadge` + `_NotesBody` (temuan #3).
4. `CachedNetworkImage` + `memCacheWidth/Height` untuk thumbnail post (#4).
5. Pagination `_page`/`_limit` + cache SQLite (#5).
6. Indeks SQLite `idx_notes_dirty`, `idx_notes_updated_at` (#6).
7. `RepaintBoundary` pada item list dan banner (#7).
8. Ekstraksi widget `const` (chip dirty, tile post) untuk mengurangi rebuild.

Optimasi yang **sengaja tidak** diambil: shader warm-up, isolate untuk JSON
decode, dan `flutter_svg` — belum ada bukti bottleneck di project sebesar ini
(menghindari optimasi prematur).

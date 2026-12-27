# Offline Notes — Week 11: Performance Optimization

Project ini adalah kelanjutan **Offline Notes** (Mini Project Week 5) yang
dioptimalkan pada Minggu 11: profiling CPU/memori dengan Flutter DevTools,
mengurangi rebuild yang tidak perlu, lazy loading + pagination, optimasi
gambar, serta caching jaringan/offline-first.

- **Baseline**: `05-week-5-local-storage-offline-first/` (project sebelum optimasi)
- **Hasil optimasi**: folder ini (`11-week-11-performance-optimization/`)

---

## 1. Ringkasan optimasi yang diterapkan

| # | Teknik (codelab) | Lokasi kode | Alasan (berbasis bukti) |
| --- | --- | --- | --- |
| 1 | `ListView.builder` (lazy loading) | `lib/pages/notes_page.dart`, `lib/widgets/paginated_post_list.dart` | Benchmark: 1000 item eager vs 18 item lazy → **98,2% widget tidak perlu dibangun** |
| 2 | `ref.watch(provider.select(...))` | `lib/main.dart`, `lib/widgets/dirty_badge.dart`, `lib/pages/posts_page.dart`, `lib/pages/settings_page.dart` | Benchmark: 50 perubahan field tak terpakai → 51 build (`watch`) vs **1 build** (`select`) |
| 3 | `CachedNetworkImage` + `memCacheWidth/Height` | `lib/widgets/post_tile.dart` | Menghilangkan decode gambar full-res di Raster Thread & download berulang |
| 4 | Pagination / infinite scroll (`_page`, `_limit`) | `lib/data/repositories/post_repository.dart`, `lib/providers/post_providers.dart` | Payload awal 20 item, bukan seluruh dataset; scroll memuat bertahap |
| 5 | Repository cache (stale-while-revalidate) + SQLite | `lib/providers/post_providers.dart`, `lib/data/repositories/post_repository.dart` | Cache tampil instan, revalidasi di background, tetap jalan saat offline |
| 6 | `RepaintBoundary` + ekstraksi widget `const` | `lib/widgets/note_tile.dart`, `lib/widgets/offline_banner.dart`, `lib/widgets/post_tile.dart` | Repaint satu item tidak memicu repaint seluruh list |
| 7 | Indeks SQLite | `lib/data/local/db.dart` | `idx_notes_dirty`, `idx_notes_updated_at` → query tidak full table scan |
| 8 | Pemisahan `_NotesBody` dari `Scaffold` | `lib/pages/notes_page.dart` | Perubahan data catatan tidak membangun ulang AppBar + FAB |
| 9 | Dio timeout + kompresi | `lib/data/repositories/post_repository.dart` | `Accept-Encoding: gzip, br` (native), timeout eksplisit 5 s |

Semua perubahan tetap mempertahankan arsitektur Minggu 7: **UI → Riverpod →
Repository → SQLite/SharedPreferences**, tidak ada akses storage langsung dari
widget.

---

## 2. Struktur folder

```
lib/
├── data/
│   ├── local/           # db.dart (skema + indeks), note.dart
│   ├── remote/          # post.dart
│   ├── repositories/    # note_repository.dart, post_repository.dart
│   ├── prefs.dart       # SharedPreferences
│   └── sync.dart        # syncNotes, OfflineException, resolveConflict
├── providers/           # note, post (pagination), prefs, offline
├── pages/               # notes, note_detail, posts, settings
├── widgets/             # note_tile, post_tile, dirty_badge, offline_banner,
│                        # paginated_post_list, note_form_dialog
└── main.dart
docs/
├── perbandingan-storage.md
├── performance-findings.md      # temuan profiling
└── performance-report.md        # laporan baseline vs after
screenshots/                      # bukti visual aplikasi
test/                             # unit test + benchmark deterministik
integration_test/                 # pengukuran FrameTiming (flutter drive)
```

---

## 3. Cara menjalankan

```bash
flutter pub get
flutter analyze        # harus: No issues found!
flutter test           # semua test + benchmark lulus
flutter run            # jalankan aplikasi
```

Profiling (sesuai codelab):

```bash
flutter run --profile
# buka DevTools → tab Performance / Memory → Record → scroll & navigasi
```

Benchmark deterministik (angka dicetak ke terminal):

```bash
flutter test test/benchmark_test.dart
```

Pengukuran frame nyata di Android (butuh emulator/perangkat):

```bash
flutter drive --driver=test_driver/integration_test.dart \
  --target=integration_test/perf_test.dart -d emulator-5554 --profile
```

Untuk web (SQLite butuh worker):

```bash
dart run sqflite_common_ffi_web:setup
flutter run -d chrome --profile
```

---

## 4. Hasil verifikasi

```
$ flutter analyze
No issues found!

$ flutter test
00:02 +19: All tests passed!
```

Metrik before/after (ringkas):

| Metrik | Sebelum | Sesudah | Δ |
| --- | --- | --- | --- |
| Widget dibangun, daftar 1000 item | 1000 | 18 | −98,2% |
| Build saat 50 perubahan state tak terpakai | 51 | 1 | −98,0% |
| Pump rebuild halaman 500 catatan | 61,7 ms | 17,5 ms | −71,6% |
| Payload awal posts | 100 item | 20 item | −80% |

Laporan lengkap: [`docs/performance-report.md`](docs/performance-report.md),
temuan detail: [`docs/performance-findings.md`](docs/performance-findings.md).

Catatan penting: frame timing di emulator **tidak konklusif** karena software
rendering (raster ≈ 15–20 ms mendominasi). Alasannya dijelaskan jujur di
laporan, dan tidak diklaim sebagai perbaikan frame rate.

Screenshots (folder `screenshots/`):

**Aplikasi (emulator Android, mode profile)**
- `android-notes-list.png` — daftar 500 catatan + badge dirty
- `android-posts.png` — posts dengan thumbnail `CachedNetworkImage`
- `android-posts-pagination.png` — halaman berikutnya termuat saat scroll
- `android-posts-offline.png` — banner offline + data dari cache SQLite
- `android-settings.png` / `android-settings-offline.png` — pengaturan & toggle offline

**Profiling**
- `before-profile.png` — frame chart baseline (sebelum)
- `after-profile.png` — frame chart optimized (sesudah)
- `benchmark-summary.png` — ringkasan metrik deterministik

**Web (Chrome)**
- `app-notes-dirty.png`, `app-posts.png` — bukti aplikasi berjalan di web

---

## 5. Refleksi

**Optimasi dengan dampak terbesar.** Lazy loading (`ListView.builder`) dan
`select`. Keduanya memotong pekerjaan UI secara struktural — bukan sekadar
"terlihat lebih cepat" — dan terbukti dari jumlah widget/rebuild yang diukur.

**Cara memverifikasi (bukan placebo).** Semua klaim diuji ulang dengan alat
ukur: `addTimingsCallback` untuk frame timing, penghitung `build` di widget
test, dan `EXPLAIN QUERY PLAN` untuk indeks SQLite. Angka sebelum/sesudah
diambil dari kode yang sama pada mesin yang sama.

**Trade-off.** Pagination menambah kompleksitas state (`page`, `hasMore`,
`isLoadingMore`, merge halaman) dan satu kasus tepi: item yang dihapus di
server bisa tetap ada di cache lokal. `CachedNetworkImage` menambah
dependensi + ruang disk. `select` menuntut disiplin memilih field yang benar —
`select` yang salah bisa menyembunyikan perubahan UI.

**Kapan optimasi prematur dihindari.** Untuk daftar < 50 item tanpa gambar,
`ListView(children:)` masih wajar; menambah pagination dan cache di sana hanya
menambah kode dan bug. Optimasi dilakukan setelah profiling menunjukkan
masalah, bukan sebelum.

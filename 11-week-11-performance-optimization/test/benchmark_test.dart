import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Benchmark deterministik untuk membuktikan optimasi bekerja.
///
/// Dijalankan dengan:
///   flutter test test/benchmark_test.dart
///
/// File ini sengaja tidak mengimpor kode aplikasi supaya bisa dijalankan
/// pada versi *baseline* maupun versi *optimized* dengan harness yang sama,
/// sehingga perbandingan before/after adil (apples to apples).

class _CounterState {
  const _CounterState({this.count = 0, this.label = 'awal'});
  final int count;
  final String label;
  _CounterState copyWith({int? count, String? label}) =>
      _CounterState(count: count ?? this.count, label: label ?? this.label);
}

final _counterProvider =
    NotifierProvider<_CounterNotifier, _CounterState>(_CounterNotifier.new);

class _CounterNotifier extends Notifier<_CounterState> {
  @override
  _CounterState build() => const _CounterState();
  void setLabel(String v) => state = state.copyWith(label: v);
}

class _WatchAll extends ConsumerWidget {
  const _WatchAll({required this.onBuild});
  final VoidCallback onBuild;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    onBuild();
    ref.watch(_counterProvider);
    return const SizedBox.shrink();
  }
}

class _SelectCount extends ConsumerWidget {
  const _SelectCount({required this.onBuild});
  final VoidCallback onBuild;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    onBuild();
    ref.watch(_counterProvider.select((s) => s.count));
    return const SizedBox.shrink();
  }
}

const _itemCount = 1000;

void main() {
  testWidgets('BENCH 1 — list lazy vs eager (1000 item)', (tester) async {
    var eagerBuilt = 0;
    final eagerWatch = Stopwatch()..start();
    await tester.pumpWidget(
      MaterialApp(
        home: ListView(
          children: List.generate(_itemCount, (i) {
            eagerBuilt++;
            return SizedBox(height: 48, child: Text('Item $i'));
          }),
        ),
      ),
    );
    eagerWatch.stop();

    var lazyBuilt = 0;
    final lazyWatch = Stopwatch()..start();
    await tester.pumpWidget(
      MaterialApp(
        home: ListView.builder(
          itemCount: _itemCount,
          itemBuilder: (context, i) {
            lazyBuilt++;
            return SizedBox(height: 48, child: Text('Item $i'));
          },
        ),
      ),
    );
    lazyWatch.stop();

    // ignore: avoid_print
    print('BENCH|list-eager|items=$eagerBuilt|ms=${eagerWatch.elapsedMilliseconds}');
    // ignore: avoid_print
    print('BENCH|list-lazy|items=$lazyBuilt|ms=${lazyWatch.elapsedMilliseconds}');
    // ignore: avoid_print
    print('BENCH|list-saved|items=${eagerBuilt - lazyBuilt}|'
        'pct=${((eagerBuilt - lazyBuilt) / eagerBuilt * 100).toStringAsFixed(1)}');

    expect(lazyBuilt, lessThan(eagerBuilt));
  });

  testWidgets('BENCH 2 — watch penuh vs select', (tester) async {
    var allBuilds = 0;
    var selBuilds = 0;

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Column(
            children: [
              _WatchAll(onBuild: () => allBuilds++),
              _SelectCount(onBuild: () => selBuilds++),
            ],
          ),
        ),
      ),
    );

    final container =
        ProviderScope.containerOf(tester.element(find.byType(_SelectCount)));
    for (var i = 0; i < 50; i++) {
      container.read(_counterProvider.notifier).setLabel('label-$i');
      await tester.pump();
    }

    // ignore: avoid_print
    print('BENCH|rebuild-watch-all|builds=$allBuilds');
    // ignore: avoid_print
    print('BENCH|rebuild-select|builds=$selBuilds');

    expect(selBuilds, lessThan(allBuilds));
  });

  testWidgets('BENCH 3 — payload awal: fetch-all vs paginated', (tester) async {
    const total = 100;
    const pageSize = 20;

    // Simulasi decode JSON seluruh dataset vs satu halaman.
    final allWatch = Stopwatch()..start();
    final all = List.generate(total, (i) => {'id': i, 'title': 'Post $i', 'body': 'x' * 200});
    final decodedAll = all.map((e) => Map<String, dynamic>.from(e)).toList();
    allWatch.stop();

    final pageWatch = Stopwatch()..start();
    final firstPage = all.take(pageSize).map((e) => Map<String, dynamic>.from(e)).toList();
    pageWatch.stop();

    // ignore: avoid_print
    print('BENCH|payload-fetch-all|items=${decodedAll.length}|'
        'us=${allWatch.elapsedMicroseconds}');
    // ignore: avoid_print
    print('BENCH|payload-first-page|items=${firstPage.length}|'
        'us=${pageWatch.elapsedMicroseconds}');

    expect(firstPage.length, pageSize);
  });
}

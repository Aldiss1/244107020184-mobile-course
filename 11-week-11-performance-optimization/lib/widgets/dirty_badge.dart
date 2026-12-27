import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/note_providers.dart';

/// Badge jumlah catatan dirty.
///
/// Memakai `select` supaya widget ini hanya rebuild ketika **jumlah** dirty
/// berubah, bukan setiap kali provider lain pada halaman ikut berubah.
class DirtyBadge extends ConsumerWidget {
  const DirtyBadge({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dirty = ref.watch(
      dirtyCountProvider.select((value) => value.value ?? 0),
    );

    return Tooltip(
      message: 'Catatan belum tersinkron',
      child: Badge(
        isLabelVisible: dirty > 0,
        label: Text('$dirty'),
        child: const Icon(Icons.cloud_upload_outlined),
      ),
    );
  }
}

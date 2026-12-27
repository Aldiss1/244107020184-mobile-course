import 'package:flutter/material.dart';

import '../data/local/note.dart';

/// Tile catatan yang diisolasi dengan `RepaintBoundary`.
///
/// Saat satu catatan berubah (misalnya badge dirty hilang), hanya boundary
/// tile tersebut yang di-repaint — bukan seluruh daftar.
class NoteTile extends StatelessWidget {
  const NoteTile({
    super.key,
    required this.note,
    required this.onTap,
    required this.onDelete,
  });

  final Note note;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ListTile(
        title: Text(note.title),
        subtitle: Text(
          note.body,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (note.dirty) const _DirtyChip(),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: onDelete,
            ),
          ],
        ),
        onTap: onTap,
      ),
    );
  }
}

/// Chip statis yang diekstrak menjadi widget `const`.
class _DirtyChip extends StatelessWidget {
  const _DirtyChip();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(right: 8),
      child: Chip(
        avatar: Icon(
          Icons.cloud_upload_outlined,
          size: 14,
          color: Colors.orange,
        ),
        label: Text(
          'belum tersinkron',
          style: TextStyle(fontSize: 11, color: Colors.orange),
        ),
        visualDensity: VisualDensity.compact,
        side: BorderSide(color: Colors.orange),
      ),
    );
  }
}

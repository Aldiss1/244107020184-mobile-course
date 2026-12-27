import 'package:flutter/material.dart';

/// Banner statis mode offline.
///
/// `const` + `RepaintBoundary` supaya banner tidak ikut di-repaint ketika
/// daftar di bawahnya scroll.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Container(
        width: double.infinity,
        color: Colors.orange.shade100,
        padding: const EdgeInsets.all(12),
        child: const Text(
          'Mode offline: menampilkan data dari cache lokal',
          style: TextStyle(color: Colors.black87),
        ),
      ),
    );
  }
}

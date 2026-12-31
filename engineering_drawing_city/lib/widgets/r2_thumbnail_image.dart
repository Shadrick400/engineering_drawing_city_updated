import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:engineering_drawing_city/services/r2_library_service.dart';

/// Displays a private R2 lesson thumbnail when one exists, and a designed
/// technical-drawing preview when a lesson has not been given a custom image.
class R2ThumbnailImage extends StatefulWidget {
  final String videoId;
  final String title;
  final String category;
  final BoxFit fit;
  final int version;

  const R2ThumbnailImage({
    super.key,
    required this.videoId,
    this.title = '',
    this.category = 'Engineering Drawing',
    this.fit = BoxFit.cover,
    this.version = 0,
  });

  @override
  State<R2ThumbnailImage> createState() => _R2ThumbnailImageState();
}

class _R2ThumbnailImageState extends State<R2ThumbnailImage> {
  late Future<Uint8List?> _thumbnailFuture;

  @override
  void initState() {
    super.initState();
    _loadThumbnail();
  }

  @override
  void didUpdateWidget(covariant R2ThumbnailImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoId != widget.videoId || oldWidget.version != widget.version) {
      _loadThumbnail();
    }
  }

  void _loadThumbnail() {
    _thumbnailFuture = R2LibraryService().loadThumbnail(
      widget.videoId,
      version: widget.version,
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _thumbnailFuture,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes != null && bytes.isNotEmpty) {
          return Image.memory(bytes, fit: widget.fit, gaplessPlayback: true);
        }
        return _TechnicalLessonArtwork(
          title: widget.title,
          category: widget.category,
        );
      },
    );
  }
}

class _TechnicalLessonArtwork extends StatelessWidget {
  final String title;
  final String category;

  const _TechnicalLessonArtwork({required this.title, required this.category});

  @override
  Widget build(BuildContext context) {
    final isCad = category.toLowerCase().contains('autocad') ||
        title.toLowerCase().contains('autocad');

    return LayoutBuilder(
      builder: (context, constraints) {
        return Stack(
          fit: StackFit.expand,
          children: [
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF173B78), Color(0xFF08152F)],
                ),
              ),
            ),
            CustomPaint(
              painter: _TechnicalDrawingPainter(isCad: isCad),
            ),
            Positioned(
              top: 9,
              left: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xCC071329),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: const Color(0x665DE1F2)),
                ),
                child: Text(
                  isCad ? 'CAD • 2D DESIGN' : 'ENGINEERING • DRAWING',
                  style: const TextStyle(
                    color: Color(0xFF8CEBFA),
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
            ),
            if (title.isNotEmpty)
              Positioned(
                left: 12,
                right: 12,
                bottom: 9,
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    shadows: [Shadow(color: Colors.black87, blurRadius: 7)],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _TechnicalDrawingPainter extends CustomPainter {
  final bool isCad;
  const _TechnicalDrawingPainter({required this.isCad});

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = const Color(0x225DE1F2)
      ..strokeWidth = 0.7;
    for (double x = 0; x < size.width; x += 18) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 0; y < size.height; y += 18) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    final line = Paint()
      ..color = const Color(0xFF83E8F5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final thin = Paint()
      ..color = const Color(0xAAFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;

    final center = Offset(size.width * 0.55, size.height * 0.48);
    final w = size.width * 0.22;
    final h = size.height * 0.34;

    if (isCad) {
      final a = Offset(center.dx - w * 0.55, center.dy - h * 0.2);
      final b = Offset(center.dx + w * 0.45, center.dy - h * 0.2);
      final c = Offset(center.dx + w, center.dy + h * 0.25);
      final d = Offset(center.dx, center.dy + h * 0.25);
      final e = Offset(center.dx - w * 0.55, center.dy + h * 0.7);
      final f = Offset(center.dx + w * 0.45, center.dy + h * 0.7);
      final path = Path()
        ..moveTo(a.dx, a.dy)..lineTo(b.dx, b.dy)..lineTo(c.dx, c.dy)
        ..lineTo(f.dx, f.dy)..lineTo(e.dx, e.dy)..lineTo(a.dx, a.dy)
        ..moveTo(a.dx, a.dy)..lineTo(d.dx, d.dy)..lineTo(c.dx, c.dy)
        ..moveTo(d.dx, d.dy)..lineTo(e.dx, e.dy);
      canvas.drawPath(path, line);
      canvas.drawCircle(center.translate(w * 0.08, h * 0.2), size.height * 0.1, thin);
      canvas.drawLine(Offset(center.dx - w * 1.2, center.dy), Offset(center.dx + w * 1.3, center.dy), thin);
      canvas.drawLine(Offset(center.dx, center.dy - h * 0.65), Offset(center.dx, center.dy + h), thin);
    } else {
      final rect = Rect.fromCenter(center: center, width: w * 1.8, height: h * 1.2);
      canvas.drawRect(rect, line);
      canvas.drawCircle(center, size.height * 0.12, line);
      canvas.drawLine(Offset(rect.left - 12, center.dy), Offset(rect.right + 12, center.dy), thin);
      canvas.drawLine(Offset(center.dx, rect.top - 12), Offset(center.dx, rect.bottom + 12), thin);
      canvas.drawLine(Offset(rect.left, rect.top - 7), Offset(rect.right, rect.top - 7), thin);
      canvas.drawLine(Offset(rect.left, rect.top - 11), Offset(rect.left, rect.top - 3), thin);
      canvas.drawLine(Offset(rect.right, rect.top - 11), Offset(rect.right, rect.top - 3), thin);
    }
  }

  @override
  bool shouldRepaint(covariant _TechnicalDrawingPainter oldDelegate) =>
      oldDelegate.isCad != isCad;
}

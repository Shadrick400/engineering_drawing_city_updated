import 'package:flutter/material.dart';

import 'package:engineering_drawing_city/services/r2_library_service.dart';
import 'package:engineering_drawing_city/theme/app_theme.dart';

class R2ThumbnailImage extends StatelessWidget {
  final String videoId;
  final BoxFit fit;
  const R2ThumbnailImage({super.key, required this.videoId, this.fit = BoxFit.cover});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: R2LibraryService().loadThumbnail(videoId),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes != null && bytes.isNotEmpty) {
          return Image.memory(bytes, fit: fit, gaplessPlayback: true);
        }
        return const ColoredBox(
          color: AppTheme.darkNavy,
          child: Center(child: Icon(Icons.ondemand_video, color: Colors.white70, size: 42)),
        );
      },
    );
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:engineering_drawing_city/models/video_model.dart';

void main() {
  group('VideoModel catalogue identity', () {
    final createdAt = DateTime.utc(2026, 12, 1);

    VideoModel video({
      required String id,
      required String key,
      required DateTime updatedAt,
      String title = 'Introduction to AutoCAD',
    }) {
      return VideoModel(
        id: id,
        title: title,
        description: 'Lesson description',
        r2ObjectKey: key,
        thumbnailUrl: '',
        category: 'AutoCAD',
        order: 0,
        isPublished: true,
        createdAt: createdAt,
        updatedAt: updatedAt,
      );
    }

    test('shows one record for each R2 object and keeps the latest edit', () {
      final older = video(
        id: 'old-record',
        key: 'autocad/introduction.mp4',
        updatedAt: DateTime.utc(2026, 12, 2),
        title: 'Old title',
      );
      final newer = video(
        id: 'new-record',
        key: 'autocad/introduction.mp4',
        updatedAt: DateTime.utc(2026, 12, 3),
        title: 'Updated title',
      );
      final separate = video(
        id: 'part-two',
        key: 'autocad/part-two.mp4',
        updatedAt: DateTime.utc(2026, 12, 2),
        title: 'Introduction to AutoCAD Part 2',
      );

      final result = VideoModel.uniqueByR2ObjectKey([
        older,
        newer,
        separate,
      ]);

      expect(result, hasLength(2));
      expect(
        result.singleWhere((item) => item.r2ObjectKey == 'autocad/introduction.mp4').id,
        'new-record',
      );
      expect(result.map((item) => item.r2ObjectKey).toSet(), {
        'autocad/introduction.mp4',
        'autocad/part-two.mp4',
      });
    });

    test('ignores records without an R2 object key', () {
      final missingKey = video(
        id: 'legacy-record',
        key: ' ',
        updatedAt: DateTime.utc(2026, 12, 2),
      );

      expect(VideoModel.uniqueByR2ObjectKey([missingKey]), isEmpty);
    });
  });
}

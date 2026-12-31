class VideoModel {
  final String id;
  final String title;
  final String description;
  final String r2ObjectKey;
  final String thumbnailUrl;
  final String subtitleObjectKey;
  final String courseId;
  final String category;
  final int order;
  final bool isPublished;
  final DateTime createdAt;
  final DateTime updatedAt;

  VideoModel({
    required this.id,
    required this.title,
    required this.description,
    this.r2ObjectKey = '',
    required this.thumbnailUrl,
    this.subtitleObjectKey = '',
    this.courseId = '',
    this.category = 'Engineering Drawing',
    required this.order,
    required this.isPublished,
    required this.createdAt,
    required this.updatedAt,
  });


  /// Keeps one catalogue entry per private R2 object. Duplicate Firestore
  /// documents can exist after repeated imports; the most recently edited
  /// record is the canonical display record, without deleting stored data.
  static List<VideoModel> uniqueByR2ObjectKey(
    Iterable<VideoModel> videos,
  ) {
    final unique = <String, VideoModel>{};
    for (final video in videos) {
      final key = video.r2ObjectKey.trim();
      if (key.isEmpty) continue;
      final current = unique[key];
      if (current == null || video.updatedAt.isAfter(current.updatedAt) ||
          (video.updatedAt.isAtSameMomentAs(current.updatedAt) &&
              video.id.compareTo(current.id) < 0)) {
        unique[key] = video;
      }
    }
    return unique.values.toList();
  }

  factory VideoModel.fromMap(String id, Map<String, dynamic> data) {
    return VideoModel(
      id: id,
      title: data['title'] ?? '',
      description: data['description'] ?? '',
      r2ObjectKey: data['r2ObjectKey'] ?? '',
      thumbnailUrl: data['thumbnailUrl'] ?? '',
      subtitleObjectKey: data['subtitleObjectKey'] ?? '',
      courseId: data['courseId'] ?? '',
      category: data['category'] ?? 'Engineering Drawing',
      order: data['order'] ?? 0,
      isPublished: data['isPublished'] ?? true,
      createdAt: data['createdAt'] != null
          ? DateTime.parse(data['createdAt'])
          : DateTime.now(),
      updatedAt: data['updatedAt'] != null
          ? DateTime.parse(data['updatedAt'])
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'title': title,
      'description': description,
      'r2ObjectKey': r2ObjectKey,
      'thumbnailUrl': thumbnailUrl,
      'subtitleObjectKey': subtitleObjectKey,
      'courseId': courseId,
      'category': category,
      'order': order,
      'isPublished': isPublished,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }
}

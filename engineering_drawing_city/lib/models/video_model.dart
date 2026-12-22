class VideoModel {
  final String id;
  final String title;
  final String description;
  final String youtubeVideoId;
  final String r2ObjectKey;
  final String thumbnailUrl;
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
    required this.youtubeVideoId,
    this.r2ObjectKey = '',
    required this.thumbnailUrl,
    this.courseId = '',
    this.category = 'Engineering Drawing',
    required this.order,
    required this.isPublished,
    required this.createdAt,
    required this.updatedAt,
  });

  factory VideoModel.fromMap(String id, Map<String, dynamic> data) {
    return VideoModel(
      id: id,
      title: data['title'] ?? '',
      description: data['description'] ?? '',
      youtubeVideoId: data['youtubeVideoId'] ?? '',
      r2ObjectKey: data['r2ObjectKey'] ?? '',
      thumbnailUrl: data['thumbnailUrl'] ?? '',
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
      'youtubeVideoId': youtubeVideoId,
      'r2ObjectKey': r2ObjectKey,
      'thumbnailUrl': thumbnailUrl,
      'courseId': courseId,
      'category': category,
      'order': order,
      'isPublished': isPublished,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }
}

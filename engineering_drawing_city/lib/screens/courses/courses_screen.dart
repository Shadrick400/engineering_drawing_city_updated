import 'package:flutter/material.dart';

import 'package:engineering_drawing_city/models/video_model.dart';
import 'package:engineering_drawing_city/services/firebase_service.dart';
import 'package:engineering_drawing_city/theme/app_theme.dart';

class CoursesScreen extends StatefulWidget {
  static const String routeName = '/courses';
  const CoursesScreen({super.key});

  @override
  State<CoursesScreen> createState() => _CoursesScreenState();
}

class _CoursesScreenState extends State<CoursesScreen>
    with SingleTickerProviderStateMixin {
  final FirestoreService _firestoreService = FirestoreService();
  final AuthService _authService = AuthService();
  late final TabController _tabController;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = _authService.currentUser;
    final hasAccess = user?.role == 'admin' ||
        (user != null && _firestoreService.hasActiveSubscription(user.uid));

    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FB),
      appBar: AppBar(
        title: const Text('Video Library'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (Navigator.canPop(context)) {
              Navigator.pop(context);
            } else {
              Navigator.pushReplacementNamed(context, '/home');
            }
          },
        ),
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppTheme.accentCyan,
          unselectedLabelColor: Colors.white60,
          indicatorColor: AppTheme.accentCyan,
          tabs: const [
            Tab(icon: Icon(Icons.architecture), text: 'Engineering Drawing'),
            Tab(icon: Icon(Icons.computer), text: 'AutoCAD'),
          ],
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              onChanged: (value) =>
                  setState(() => _searchQuery = value.trim().toLowerCase()),
              decoration: InputDecoration(
                hintText: 'Search video title or description',
                prefixIcon: const Icon(Icons.search, color: AppTheme.primaryBlue),
                suffixIcon: _searchQuery.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () => setState(() => _searchQuery = ''),
                      ),
              ),
            ),
          ),
          Expanded(
            child: hasAccess
                ? StreamBuilder<List<VideoModel>>(
                    stream: _firestoreService.getVideos(),
                    builder: (context, snapshot) {
                      final videos = snapshot.data ??
                          _firestoreService.getVideosSync();
                      return TabBarView(
                        controller: _tabController,
                        children: [
                          _VideoList(
                            videos: _filterVideos(videos, 'engineering drawing'),
                            onPlay: _playVideo,
                          ),
                          _VideoList(
                            videos: _filterVideos(videos, 'autocad'),
                            onPlay: _playVideo,
                          ),
                        ],
                      );
                    },
                  )
                : const _SubscriptionRequired(),
          ),
        ],
      ),
    );
  }

  List<VideoModel> _filterVideos(List<VideoModel> source, String category) {
    final videos = source.where((video) {
      final normalized = video.category.trim().toLowerCase();
      final isAutoCad = normalized.contains('autocad') ||
          normalized.contains('auto cad');
      final matchesCategory = category == 'autocad'
          ? isAutoCad
          : !isAutoCad;
      final matchesSearch = _searchQuery.isEmpty ||
          video.title.toLowerCase().contains(_searchQuery) ||
          video.description.toLowerCase().contains(_searchQuery);
      return video.isPublished && matchesCategory && matchesSearch;
    }).toList()
      ..sort((a, b) {
        final titleOrder =
            a.title.toLowerCase().compareTo(b.title.toLowerCase());
        if (titleOrder != 0) return titleOrder;
        return a.description
            .toLowerCase()
            .compareTo(b.description.toLowerCase());
      });
    return videos;
  }

  void _playVideo(VideoModel video) {
    Navigator.pushNamed(context, '/video-player', arguments: video);
  }
}

class _VideoList extends StatelessWidget {
  final List<VideoModel> videos;
  final ValueChanged<VideoModel> onPlay;

  const _VideoList({required this.videos, required this.onPlay});

  @override
  Widget build(BuildContext context) {
    if (videos.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Text(
            'No videos have been published in this section yet.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.textMuted, fontSize: 15),
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: videos.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final video = videos[index];
        return Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onPlay(video),
            child: Row(
              children: [
                SizedBox(
                  width: 124,
                  height: 94,
                  child: video.thumbnailUrl.trim().isEmpty
                      ? const ColoredBox(
                          color: AppTheme.darkNavy,
                          child: Icon(Icons.play_circle_fill,
                              color: Colors.white, size: 38),
                        )
                      : Image.network(
                          video.thumbnailUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const ColoredBox(
                            color: AppTheme.darkNavy,
                            child: Icon(Icons.play_circle_fill,
                                color: Colors.white, size: 38),
                          ),
                        ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          video.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppTheme.darkNavy,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          video.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12, color: AppTheme.textMuted),
                        ),
                      ],
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(right: 12),
                  child: Icon(Icons.play_arrow, color: AppTheme.primaryBlue),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SubscriptionRequired extends StatelessWidget {
  const _SubscriptionRequired();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.lock_outline,
                size: 54, color: AppTheme.primaryBlue),
            const SizedBox(height: 14),
            const Text(
              'Subscription required',
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.darkNavy),
            ),
            const SizedBox(height: 8),
            const Text(
              'Subscribe to access the Engineering Drawing and AutoCAD video library.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textMuted),
            ),
            const SizedBox(height: 18),
            ElevatedButton.icon(
              onPressed: () => Navigator.pushNamed(context, '/profile'),
              icon: const Icon(Icons.workspace_premium),
              label: const Text('View Subscription'),
            ),
          ],
        ),
      ),
    );
  }
}

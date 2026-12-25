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
          indicatorWeight: 3,
          tabs: const [
            Tab(icon: Icon(Icons.architecture), text: 'Engineering Drawing'),
            Tab(icon: Icon(Icons.computer), text: 'AutoCAD'),
          ],
        ),
      ),
      body: Column(
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1200),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                child: TextField(
                  onChanged: (value) => setState(
                    () => _searchQuery = value.trim().toLowerCase(),
                  ),
                  decoration: InputDecoration(
                    hintText: 'Search video title or description',
                    prefixIcon: const Icon(
                      Icons.search,
                      color: AppTheme.primaryBlue,
                    ),
                    suffixIcon: _searchQuery.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.close),
                            onPressed: () => setState(() => _searchQuery = ''),
                          ),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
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
                      if (snapshot.hasError && videos.isEmpty) {
                        return const _VideoLibraryMessage(
                          icon: Icons.cloud_off_outlined,
                          title: 'Videos could not be loaded',
                          message:
                              'Check your internet connection and try opening the library again.',
                        );
                      }
                      return TabBarView(
                        controller: _tabController,
                        children: [
                          _VideoGrid(
                            videos: _filterVideos(videos, false),
                            onPlay: _playVideo,
                          ),
                          _VideoGrid(
                            videos: _filterVideos(videos, true),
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

  List<VideoModel> _filterVideos(
    List<VideoModel> source,
    bool autoCad,
  ) {
    final videos = source.where((video) {
      final category = video.category.trim().toLowerCase();
      final isAutoCad =
          category.contains('autocad') || category.contains('auto cad');
      final matchesCategory = autoCad ? isAutoCad : !isAutoCad;
      final matchesSearch = _searchQuery.isEmpty ||
          video.title.toLowerCase().contains(_searchQuery) ||
          video.description.toLowerCase().contains(_searchQuery);
      return video.isPublished &&
          video.r2ObjectKey.trim().isNotEmpty &&
          matchesCategory &&
          matchesSearch;
    }).toList()
      ..sort((a, b) {
        final titleOrder =
            a.title.toLowerCase().compareTo(b.title.toLowerCase());
        if (titleOrder != 0) return titleOrder;
        return a.description.toLowerCase().compareTo(b.description.toLowerCase());
      });
    return videos;
  }

  void _playVideo(VideoModel video) {
    Navigator.pushNamed(context, '/video-player', arguments: video);
  }
}

class _VideoGrid extends StatelessWidget {
  final List<VideoModel> videos;
  final ValueChanged<VideoModel> onPlay;

  const _VideoGrid({required this.videos, required this.onPlay});

  @override
  Widget build(BuildContext context) {
    if (videos.isEmpty) {
      return const _VideoLibraryMessage(
        icon: Icons.video_library_outlined,
        title: 'No videos yet',
        message: 'Published lessons will appear here when they are available.',
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 1050
            ? 3
            : constraints.maxWidth >= 680
                ? 2
                : 1;
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: 16,
            mainAxisSpacing: 16,
            mainAxisExtent: 286,
          ),
          itemCount: videos.length,
          itemBuilder: (context, index) {
            final video = videos[index];
            return _VideoCard(video: video, onTap: () => onPlay(video));
          },
        );
      },
    );
  }
}

class _VideoCard extends StatelessWidget {
  final VideoModel video;
  final VoidCallback onTap;

  const _VideoCard({required this.video, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final thumbnailUrl = video.thumbnailUrl.trim();

    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: 1.5,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (thumbnailUrl.isNotEmpty)
                    Image.network(
                    thumbnailUrl,
                    fit: BoxFit.cover,
                    loadingBuilder: (context, child, progress) {
                      if (progress == null) return child;
                      return const ColoredBox(
                        color: AppTheme.darkNavy,
                        child: Center(
                          child: CircularProgressIndicator(
                            color: AppTheme.accentCyan,
                            strokeWidth: 2,
                          ),
                        ),
                      );
                    },
                    errorBuilder: (_, __, ___) => const ColoredBox(
                      color: AppTheme.darkNavy,
                      child: Center(child: Icon(Icons.ondemand_video, color: Colors.white70, size: 42)),
                    ),
                  )
                  else
                    const ColoredBox(
                      color: AppTheme.darkNavy,
                      child: Center(child: Icon(Icons.ondemand_video, color: Colors.white70, size: 42)),
                    ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withOpacity(0.32),
                        ],
                      ),
                    ),
                  ),
                  Center(
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.72),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white70, width: 1.2),
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 34,
                      ),
                    ),
                  ),
                  Positioned(
                    left: 10,
                    bottom: 9,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.72),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'VIDEO LESSON',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      video.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.darkNavy,
                        fontSize: 14,
                        height: 1.25,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Expanded(
                      child: Text(
                        video.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 11,
                          height: 1.25,
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        const Icon(
                          Icons.play_circle_outline,
                          size: 14,
                          color: AppTheme.primaryBlue,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            video.category,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppTheme.primaryBlue,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.more_horiz,
                          color: AppTheme.textMuted,
                          size: 18,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoLibraryMessage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;

  const _VideoLibraryMessage({
    required this.icon,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 52, color: AppTheme.primaryBlue),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.darkNavy,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppTheme.textMuted, height: 1.4),
              ),
            ],
          ),
        ),
      ),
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
            const Icon(
              Icons.lock_outline,
              size: 54,
              color: AppTheme.primaryBlue,
            ),
            const SizedBox(height: 14),
            const Text(
              'Subscription required',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppTheme.darkNavy,
              ),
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

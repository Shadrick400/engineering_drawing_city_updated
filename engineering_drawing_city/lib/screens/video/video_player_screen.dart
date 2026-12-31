import 'dart:async';

import 'package:flutter/material.dart';

import 'package:engineering_drawing_city/models/video_model.dart';
import 'package:engineering_drawing_city/services/firebase_service.dart';
import 'package:engineering_drawing_city/theme/app_theme.dart';
import 'package:engineering_drawing_city/widgets/r2_thumbnail_image.dart';
import 'package:engineering_drawing_city/widgets/r2_video_player.dart';

class VideoPlayerScreen extends StatefulWidget {
  final VideoModel video;

  const VideoPlayerScreen({super.key, required this.video});

  static const String routeName = '/video-player';

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  late VideoModel _currentVideo;
  final FirestoreService _firestoreService = FirestoreService();
  final AuthService _authService = AuthService();

  StreamSubscription? _subscriptionUpdates;
  StreamSubscription<List<VideoModel>>? _videoUpdates;
  Timer? _subscriptionExpiryTimer;
  bool _isCompleted = false;
  bool _autoPlayNext = false;
  final Set<String> _completedLessonIds = {};

  @override
  void initState() {
    super.initState();
    _currentVideo = widget.video;
    _watchSubscription();
    _watchVideoUpdates();
  }

  void _watchSubscription() {
    final user = _authService.currentUser;
    if (user == null || user.role == 'admin') return;

    _subscriptionUpdates =
        _firestoreService.getSubscription(user.uid).listen((subscription) {
      _subscriptionExpiryTimer?.cancel();
      if (subscription != null) {
        final remaining = subscription.expiryDate.difference(DateTime.now());
        if (remaining > Duration.zero) {
          _subscriptionExpiryTimer = Timer(remaining, () {
            if (!mounted) return;
            setState(() {});
          });
        }
      }
      if (mounted) setState(() {});
    });
  }

  void _watchVideoUpdates() {
    _videoUpdates = _firestoreService.getVideos().listen((videos) {
      for (final video in videos) {
        if (video.id == _currentVideo.id &&
            video.updatedAt != _currentVideo.updatedAt) {
          if (mounted) setState(() => _currentVideo = video);
          break;
        }
      }
    });
  }

  bool _checkSubscription() {
    final user = _authService.currentUser;
    if (user == null) return false;
    return user.role == 'admin' ||
        _firestoreService.hasActiveSubscription(user.uid);
  }

  List<VideoModel> get _categoryPlaylist {
    final category = _currentVideo.category.trim().toLowerCase();
    return VideoModel.uniqueByR2ObjectKey(
      _firestoreService.getVideosSync(),
    ).where((video) =>
        video.isPublished &&
        video.category.trim().toLowerCase() == category &&
        video.r2ObjectKey.trim().isNotEmpty).toList()
      ..sort((a, b) {
        final titleOrder =
            a.title.toLowerCase().compareTo(b.title.toLowerCase());
        if (titleOrder != 0) return titleOrder;
        return a.description.toLowerCase().compareTo(b.description.toLowerCase());
      });
  }

  void _switchVideo(VideoModel video, {bool autoPlay = false}) {
    if (video.r2ObjectKey.trim().isEmpty) {
      _showMessage('This lesson has no Cloudflare R2 video file.');
      return;
    }
    setState(() {
      _currentVideo = video;
      _isCompleted = _completedLessonIds.contains(video.id);
      _autoPlayNext = autoPlay;
    });
  }

  void _navigateToPrevious(List<VideoModel> playlist) {
    final index = playlist.indexWhere((video) => video.id == _currentVideo.id);
    if (index > 0) {
      _switchVideo(playlist[index - 1]);
    } else {
      _showMessage('This is the first video in this section.');
    }
  }

  void _navigateToNext(List<VideoModel> playlist) {
    final index = playlist.indexWhere((video) => video.id == _currentVideo.id);
    if (index >= 0 && index < playlist.length - 1) {
      _switchVideo(playlist[index + 1]);
    } else {
      _showMessage('You have reached the end of this video section.');
    }
  }

  Widget _playerMessage(String title, String message, IconData icon) {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.darkNavy,
          borderRadius: BorderRadius.circular(14),
        ),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 46, color: AppTheme.accentGold),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              style: const TextStyle(color: Colors.white70),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _subscriptionUpdates?.cancel();
    _videoUpdates?.cancel();
    _subscriptionExpiryTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playlist = _categoryPlaylist;
    final isSubscribed = _checkSubscription();

    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FB),
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _currentVideo.title,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                  Text(
                    _currentVideo.category,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: AppTheme.accentCyan),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Video section playlist',
            icon: const Icon(Icons.playlist_play),
            onPressed: () => _showPlaylistSheet(playlist),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1440),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wideLayout = constraints.maxWidth >= 920;
              final playerColumn = ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: _buildVideoPlayer(isSubscribed),
                  ),
                  const SizedBox(height: 16),
                  _buildNavigationRow(playlist),
                  const SizedBox(height: 18),
                  _buildLessonDetails(),
                ],
              );

              if (!wideLayout) {
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: _buildVideoPlayer(isSubscribed),
                    ),
                    const SizedBox(height: 16),
                    _buildNavigationRow(playlist),
                    const SizedBox(height: 18),
                    _buildLessonDetails(),
                    const SizedBox(height: 22),
                    _buildPlaylistSection(playlist),
                  ],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 7, child: playerColumn),
                  const SizedBox(width: 4),
                  Expanded(
                    flex: 4,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(8, 16, 16, 28),
                      children: [
                        _buildPlaylistSection(playlist),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildVideoPlayer(bool isSubscribed) {
    if (!isSubscribed) {
      return AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          decoration: BoxDecoration(color: AppTheme.darkNavy, borderRadius: BorderRadius.circular(14)),
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.lock_outline, size: 46, color: AppTheme.accentGold),
            const SizedBox(height: 12),
            const Text('Premium Video Lesson', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Text('An active student subscription is required to watch this lesson.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () => Navigator.pushNamed(context, '/profile'),
              icon: const Icon(Icons.workspace_premium),
              label: const Text('View Subscription Options'),
            ),
          ]),
        ),
      );
    }
    if (_currentVideo.r2ObjectKey.trim().isEmpty) {
      return _playerMessage('Video not available', 'This lesson has not been synced from the private Cloudflare R2 library.', Icons.cloud_off);
    }
    final playlist = _categoryPlaylist;
    final currentIndex =
        playlist.indexWhere((video) => video.id == _currentVideo.id);
    final nextVideo = currentIndex >= 0 && currentIndex < playlist.length - 1
        ? playlist[currentIndex + 1]
        : null;

    return R2VideoPlayer(
      key: ValueKey('r2-${_currentVideo.id}'),
      videoId: _currentVideo.id,
      chapterTitle: _currentVideo.title,
      autoPlay: _autoPlayNext,
      onAutoPlayStarted: () {
        if (mounted && _autoPlayNext) {
          setState(() => _autoPlayNext = false);
        }
      },
      nextVideoTitle: nextVideo?.title,
      onNextVideo: nextVideo == null
          ? null
          : () => _switchVideo(nextVideo, autoPlay: true),
      onCompleted: () {
        if (!_completedLessonIds.contains(_currentVideo.id) && mounted) {
          setState(() {
            _completedLessonIds.add(_currentVideo.id);
            _isCompleted = true;
          });
        }
      },
    );
  }

  Widget _buildNavigationRow(List<VideoModel> playlist) {
    final index = playlist.indexWhere((video) => video.id == _currentVideo.id);
    final previousEnabled = index > 0;
    final nextEnabled = index >= 0 && index < playlist.length - 1;

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      runSpacing: 10,
      children: [
        OutlinedButton.icon(
          onPressed:
              previousEnabled ? () => _navigateToPrevious(playlist) : null,
          icon: const Icon(Icons.skip_previous),
          label: const Text('Previous'),
        ),
        ElevatedButton.icon(
          onPressed: () {
            setState(() {
              _isCompleted = !_isCompleted;
              if (_isCompleted) {
                _completedLessonIds.add(_currentVideo.id);
              } else {
                _completedLessonIds.remove(_currentVideo.id);
              }
            });
          },
          style: ElevatedButton.styleFrom(
            backgroundColor:
                _isCompleted ? AppTheme.successGreen : AppTheme.primaryBlue,
          ),
          icon: Icon(_isCompleted ? Icons.check_circle : Icons.check_circle_outline),
          label: Text(_isCompleted ? 'Completed' : 'Mark complete'),
        ),
        OutlinedButton.icon(
          onPressed: nextEnabled ? () => _navigateToNext(playlist) : null,
          icon: const Icon(Icons.skip_next),
          label: const Text('Next video'),
        ),
      ],
    );
  }

  Widget _buildLessonDetails() {
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.ondemand_video,
                    color: AppTheme.primaryBlue, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _currentVideo.category.toUpperCase(),
                    style: const TextStyle(
                      color: AppTheme.primaryBlue,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const Text(
                  'VIDEO LESSON',
                  style: TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              _currentVideo.title,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.bold,
                color: AppTheme.darkNavy,
              ),
            ),
            if (_currentVideo.description.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                _currentVideo.description,
                style: const TextStyle(
                  fontSize: 14,
                  color: Colors.black87,
                  height: 1.45,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPlaylistSection(List<VideoModel> playlist) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Up next',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.darkNavy,
                ),
              ),
            ),
            Text(
              '${_completedLessonIds.length}/${playlist.length} completed',
              style: const TextStyle(
                color: AppTheme.primaryBlue,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Card(
          clipBehavior: Clip.antiAlias,
          child: ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: playlist.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final item = playlist[index];
              final isCurrent = item.id == _currentVideo.id;
              final isDone = _completedLessonIds.contains(item.id);
              return ListTile(
                selected: isCurrent,
                selectedTileColor: AppTheme.accentCyanLight.withOpacity(0.35),
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    width: 92,
                    height: 56,
                    child: _thumbnail(item),
                  ),
                ),
                title: Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isCurrent ? FontWeight.bold : FontWeight.w500,
                  ),
                ),
                subtitle: Text(
                  item.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11),
                ),
                trailing: Icon(
                  isDone
                      ? Icons.check_circle
                      : isCurrent
                          ? Icons.equalizer
                          : Icons.play_circle_outline,
                  color: isDone ? AppTheme.successGreen : AppTheme.primaryBlue,
                ),
                onTap: () => _switchVideo(item),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _thumbnail(VideoModel video) {
    final url = video.thumbnailUrl.trim();
    if (url.isEmpty || url.startsWith('r2:')) {
      return R2ThumbnailImage(
        videoId: video.id,
        title: video.title,
        category: video.category,
        version: video.updatedAt.microsecondsSinceEpoch,
      );
    }
    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => R2ThumbnailImage(
        videoId: video.id,
        title: video.title,
        category: video.category,
        version: video.updatedAt.microsecondsSinceEpoch,
      ),
    );
  }

  void _showPlaylistSheet(List<VideoModel> playlist) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: true,
      enableDrag: true,
      useRootNavigator: true,
      useSafeArea: true,
      backgroundColor: const Color(0xFFF4F7FB),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        minChildSize: 0.35,
        maxChildSize: 0.95,
        builder: (context, scrollController) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 8, 10),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Video section playlist',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.darkNavy,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close playlist',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      if (Navigator.of(sheetContext, rootNavigator: true).canPop()) {
                        Navigator.of(sheetContext, rootNavigator: true).pop();
                      }
                    },
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.separated(
                controller: scrollController,
                itemCount: playlist.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final item = playlist[index];
                  final isCurrent = item.id == _currentVideo.id;
                  return ListTile(
                    leading: CircleAvatar(
                      backgroundColor: AppTheme.primaryBlue,
                      child: Text(
                        '${index + 1}',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                    title: Text(item.title),
                    subtitle: Text(
                      item.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: isCurrent
                        ? const Icon(Icons.equalizer,
                            color: AppTheme.primaryBlue)
                        : const Icon(Icons.play_arrow),
                    onTap: () {
                      Navigator.of(sheetContext, rootNavigator: true).pop();
                      _switchVideo(item);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

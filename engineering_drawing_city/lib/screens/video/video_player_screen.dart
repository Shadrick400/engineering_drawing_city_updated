import 'dart:async';

import 'package:flutter/material.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';

import 'package:engineering_drawing_city/models/video_model.dart';
import 'package:engineering_drawing_city/services/firebase_service.dart';
import 'package:engineering_drawing_city/theme/app_theme.dart';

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

  late YoutubePlayerController _youtubeController;
  StreamSubscription? _subscriptionUpdates;
  Timer? _subscriptionExpiryTimer;
  bool _isCompleted = false;
  String? _playerError;
  final Set<String> _completedLessonIds = {};

  @override
  void initState() {
    super.initState();
    _currentVideo = widget.video;
    _youtubeController = _createPlayer(_currentVideo);
    _watchSubscription();
  }

  String? _normaliseVideoId(String value) {
    final input = value.trim();
    final allowedId = RegExp(r'^[A-Za-z0-9_-]{11}');
    if (input.length == 11 && allowedId.hasMatch(input)) return input;

    final uri = Uri.tryParse(
      input.startsWith('http://') || input.startsWith('https://')
          ? input
          : 'https://$input',
    );
    if (uri == null) return null;

    final host = uri.host.toLowerCase().replaceFirst('www.', '');
    String? id;
    if (host == 'youtu.be') {
      id = uri.pathSegments.isEmpty ? null : uri.pathSegments.first;
    } else if (host == 'youtube.com' || host == 'm.youtube.com' ||
        host == 'youtube-nocookie.com') {
      if (uri.path == '/watch') {
        id = uri.queryParameters['v'];
      } else if (uri.pathSegments.length >= 2 &&
          ['embed', 'shorts', 'live', 'v'].contains(uri.pathSegments.first)) {
        id = uri.pathSegments[1];
      }
    }

    return id != null && id.length == 11 && allowedId.hasMatch(id) ? id : null;
  }

  YoutubePlayerController _createPlayer(VideoModel video) {
    final videoId = _normaliseVideoId(video.youtubeVideoId);
    final controller = YoutubePlayerController(
      onLoadError: (error) {
        if (!mounted) return;
        setState(() => _playerError = error.toString());
      },
      params: const YoutubePlayerParams(
        showControls: true,
        showFullscreenButton: true,
        enableCaption: true,
        playsInline: true,
        strictRelatedVideos: true,
        privacyEnhancedMode: true,
      ),
    );
    if (videoId != null) {
      controller.cueVideoById(videoId: videoId);
    }
    return controller;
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
            unawaited(_youtubeController.pauseVideo());
            setState(() {});
          });
        }
      }
      if (mounted) setState(() {});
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
    return _firestoreService
        .getVideosSync()
        .where((video) =>
            video.isPublished &&
            video.category.trim().toLowerCase() == category &&
            video.youtubeVideoId.trim().isNotEmpty)
        .toList()
      ..sort((a, b) {
        final titleOrder =
            a.title.toLowerCase().compareTo(b.title.toLowerCase());
        if (titleOrder != 0) return titleOrder;
        return a.description.toLowerCase().compareTo(b.description.toLowerCase());
      });
  }

  void _switchVideo(VideoModel video) {
    final videoId = _normaliseVideoId(video.youtubeVideoId);
    if (videoId == null) {
      _showMessage('This lesson has an invalid YouTube video link.');
      return;
    }
    setState(() {
      _currentVideo = video;
      _isCompleted = _completedLessonIds.contains(video.id);
      _playerError = null;
    });
    _youtubeController.cueVideoById(videoId: videoId);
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

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _subscriptionUpdates?.cancel();
    _subscriptionExpiryTimer?.cancel();
    unawaited(_youtubeController.close());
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
          constraints: const BoxConstraints(maxWidth: 1120),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              _buildVideoPlayer(isSubscribed),
              const SizedBox(height: 16),
              _buildNavigationRow(playlist),
              const SizedBox(height: 18),
              _buildLessonDetails(),
              const SizedBox(height: 22),
              _buildPlaylistSection(playlist),
            ],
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
          decoration: BoxDecoration(
            color: AppTheme.darkNavy,
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.lock_outline,
                  size: 46, color: AppTheme.accentGold),
              const SizedBox(height: 12),
              const Text(
                'Premium Video Lesson',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'An active student subscription is required to watch this lesson.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () => Navigator.pushNamed(context, '/profile'),
                icon: const Icon(Icons.workspace_premium),
                label: const Text('View Subscription Options'),
              ),
            ],
          ),
        ),
      );
    }

    final videoId = _normaliseVideoId(_currentVideo.youtubeVideoId);
    if (videoId == null) {
      return _playerMessage(
        'Invalid video link',
        'This lesson does not contain a valid YouTube video ID. Please ask an administrator to correct it.',
        Icons.link_off,
      );
    }
    if (_playerError != null) {
      return _playerMessage(
        'Video could not be loaded',
        'YouTube reported: $_playerError. Check your connection or try again.',
        Icons.cloud_off,
        onRetry: _retryCurrentVideo,
      );
    }

    return AspectRatio(
      aspectRatio: 16 / 9,
      child: ColoredBox(
        color: Colors.black,
        child: YoutubePlayer(
          key: ValueKey(_currentVideo.id),
          controller: _youtubeController,
          aspectRatio: 16 / 9,
          backgroundColor: Colors.black,
          autoFullScreen: true,
          enableFullScreenOnVerticalDrag: true,
          keepAlive: true,
        ),
      ),
    );
  }

  Widget _playerMessage(
    String title,
    String message,
    IconData icon, {
    VoidCallback? onRetry,
  }) {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.darkNavy,
          borderRadius: BorderRadius.circular(12),
        ),
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Colors.white70, size: 38),
            const SizedBox(height: 10),
            Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
                style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _retryCurrentVideo() {
    final videoId = _normaliseVideoId(_currentVideo.youtubeVideoId);
    if (videoId == null) return;
    setState(() => _playerError = null);
    unawaited(_youtubeController.close());
    _youtubeController = _createPlayer(_currentVideo);
    setState(() {});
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
    final url = video.thumbnailUrl.trim().isNotEmpty
        ? video.thumbnailUrl.trim()
        : 'https://img.youtube.com/vi/${video.youtubeVideoId}/hqdefault.jpg';
    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => const ColoredBox(
        color: AppTheme.darkNavy,
        child: Icon(Icons.play_circle_fill, color: Colors.white, size: 30),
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
).hasMatch(input)) return input;
    final match = RegExp(
      r'(?:youtu\\.be/|youtube\\.com/(?:watch\\?.*?v=|embed/|shorts/|live/))([A-Za-z0-9_-]{11})',
      caseSensitive: false,
    ).firstMatch(input);
    return match?.group(1);
  }

  YoutubePlayerController _createPlayer(VideoModel video) {
    final videoId = _normaliseVideoId(video.youtubeVideoId);
    return YoutubePlayerController.fromVideoId(
      videoId: videoId ?? '',
      // Browsers commonly block sound-on autoplay after a route change.
      // Let the learner start playback from YouTube's visible play control.
      autoPlay: false,
      onLoadError: (error) {
        if (!mounted) return;
        setState(() => _playerError = error.toString());
      },
      params: const YoutubePlayerParams(
        showControls: true,
        showFullscreenButton: true,
        enableCaption: true,
        playsInline: true,
        strictRelatedVideos: true,
        privacyEnhancedMode: true,
      ),
    );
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
            unawaited(_youtubeController.pauseVideo());
            setState(() {});
          });
        }
      }
      if (mounted) setState(() {});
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
    return _firestoreService
        .getVideosSync()
        .where((video) =>
            video.isPublished &&
            video.category.trim().toLowerCase() == category &&
            video.youtubeVideoId.trim().isNotEmpty)
        .toList()
      ..sort((a, b) {
        final titleOrder =
            a.title.toLowerCase().compareTo(b.title.toLowerCase());
        if (titleOrder != 0) return titleOrder;
        return a.description.toLowerCase().compareTo(b.description.toLowerCase());
      });
  }

  void _switchVideo(VideoModel video) {
    if (video.youtubeVideoId.trim().isEmpty) return;
    setState(() {
      _currentVideo = video;
      _isCompleted = _completedLessonIds.contains(video.id);
    });
    unawaited(_youtubeController.loadVideoById(
      videoId: video.youtubeVideoId.trim(),
    ));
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

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _subscriptionUpdates?.cancel();
    _subscriptionExpiryTimer?.cancel();
    unawaited(_youtubeController.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playlist = _categoryPlaylist;
    final isSubscribed = _checkSubscription();

    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FB),
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _currentVideo.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            Text(
              _currentVideo.category,
              style: const TextStyle(fontSize: 11, color: AppTheme.accentCyan),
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
          constraints: const BoxConstraints(maxWidth: 1120),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            children: [
              _buildVideoPlayer(isSubscribed),
              const SizedBox(height: 16),
              _buildNavigationRow(playlist),
              const SizedBox(height: 18),
              _buildLessonDetails(),
              const SizedBox(height: 22),
              _buildPlaylistSection(playlist),
            ],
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
          decoration: BoxDecoration(
            color: AppTheme.darkNavy,
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.lock_outline,
                  size: 46, color: AppTheme.accentGold),
              const SizedBox(height: 12),
              const Text(
                'Premium Video Lesson',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'An active student subscription is required to watch this lesson.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () => Navigator.pushNamed(context, '/profile'),
                icon: const Icon(Icons.workspace_premium),
                label: const Text('View Subscription Options'),
              ),
            ],
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: ColoredBox(
        color: Colors.black,
        child: YoutubePlayer(
          controller: _youtubeController,
          aspectRatio: 16 / 9,
          autoFullScreen: true,
          enableFullScreenOnVerticalDrag: true,
          keepAlive: true,
        ),
      ),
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
    final url = video.thumbnailUrl.trim().isNotEmpty
        ? video.thumbnailUrl.trim()
        : 'https://img.youtube.com/vi/${video.youtubeVideoId}/hqdefault.jpg';
    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => const ColoredBox(
        color: AppTheme.darkNavy,
        child: Icon(Icons.play_circle_fill, color: Colors.white, size: 30),
      ),
    );
  }

  void _showPlaylistSheet(List<VideoModel> playlist) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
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
                    onPressed: () => Navigator.pop(sheetContext),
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
                      Navigator.pop(sheetContext);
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

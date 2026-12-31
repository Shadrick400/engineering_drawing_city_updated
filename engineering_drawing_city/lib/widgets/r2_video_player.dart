import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import 'package:engineering_drawing_city/services/video_delivery_service.dart';
import 'package:engineering_drawing_city/services/r2_library_service.dart';
import 'package:engineering_drawing_city/theme/app_theme.dart';

/// Responsive EDC player for lessons stored in the private Cloudflare R2 bucket.
class R2VideoPlayer extends StatefulWidget {
  final String videoId;

  const R2VideoPlayer({super.key, required this.videoId});

  @override
  State<R2VideoPlayer> createState() => _R2VideoPlayerState();
}

class _R2VideoPlayerState extends State<R2VideoPlayer> {
  static const List<double> _speeds = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2];
  final VideoDeliveryService _delivery = VideoDeliveryService();
  final R2LibraryService _subtitleService = R2LibraryService();

  List<_CaptionCue> _captions = [];
  VideoPlayerController? _controller;
  Timer? _hideTimer;
  bool _captionsEnabled = true;
  bool _loading = true;
  bool _showControls = true;
  bool _muted = false;
  double _volume = 1;
  double _playbackSpeed = 1;
  String? _error;
  bool _fullscreen = false;
  double? _doubleTapX;

  @override
  void initState() {
    super.initState();
    _loadVideo();
    _loadCaptions();
  }

  Future<void> _loadVideo() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    VideoPlayerController? next;
    try {
      final playbackUrl = await _delivery.createPlaybackUrl(widget.videoId);
      next = VideoPlayerController.networkUrl(
        playbackUrl,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      await next.initialize();
      await next.setLooping(false);
      await next.setVolume(_muted ? 0 : _volume);
      await next.setPlaybackSpeed(_playbackSpeed);
      next.addListener(_onVideoChanged);
      if (!mounted) {
        await next.dispose();
        return;
      }
      final previous = _controller;
      setState(() {
        _controller = next;
        _loading = false;
      });
      if (previous != null) {
        previous.removeListener(_onVideoChanged);
        await previous.dispose();
      }
    } catch (error) {
      if (next != null) await next.dispose();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _loadCaptions() async {
    try {
      final source = await _subtitleService.loadSubtitles(widget.videoId);
      if (!mounted || source.trim().isEmpty) return;
      final parsed = _parseWebVtt(source);
      if (mounted) setState(() => _captions = parsed);
    } catch (_) {
      // Captions are optional; playback must continue if unavailable.
    }
  }

  List<_CaptionCue> _parseWebVtt(String source) {
    final cues = <_CaptionCue>[];
    final blocks = source.replaceAll('\r', '').split(RegExp(r'\n\s*\n'));
    final timestamp = RegExp(r'(?:(\d{2}):)?(\d{2}):(\d{2})[,.](\d{3})');
    Duration? parseTime(String value) {
      final match = timestamp.firstMatch(value.trim());
      if (match == null) return null;
      return Duration(
        hours: int.tryParse(match.group(1) ?? '0') ?? 0,
        minutes: int.tryParse(match.group(2) ?? '0') ?? 0,
        seconds: int.tryParse(match.group(3) ?? '0') ?? 0,
        milliseconds: int.tryParse(match.group(4) ?? '0') ?? 0,
      );
    }

    for (final block in blocks) {
      final lines = block.split('\n').map((line) => line.trim()).toList();
      final timingIndex = lines.indexWhere((line) => line.contains('-->'));
      if (timingIndex < 0) continue;
      final parts = lines[timingIndex].split('-->');
      if (parts.length != 2) continue;
      final start = parseTime(parts[0]);
      final end = parseTime(parts[1].trim().split(RegExp(r'\s+')).first);
      final text = lines.skip(timingIndex + 1).where((line) => line.isNotEmpty).join('\n');
      if (start != null && end != null && end > start && text.isNotEmpty) {
        cues.add(_CaptionCue(start, end, text.replaceAll(RegExp(r'<[^>]*>'), '')));
      }
    }
    return cues;
  }

  String? get _activeCaption {
    if (!_captionsEnabled || _captions.isEmpty || _controller == null) return null;
    final position = _controller!.value.position;
    for (final cue in _captions) {
      if (position >= cue.start && position < cue.end) return cue.text;
    }
    return null;
  }

  void _onVideoChanged() {
    final controller = _controller;
    if (!mounted || controller == null) return;
    if (controller.value.hasError) {
      setState(() => _error = 'Playback was interrupted. Check your connection and try again.');
    } else {
      setState(() {});
    }
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && (_controller?.value.isPlaying ?? false)) {
        setState(() => _showControls = false);
      }
    });
  }

  void _revealControls() {
    if (!_showControls && mounted) setState(() => _showControls = true);
    _scheduleHide();
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _scheduleHide();
  }

  Future<void> _togglePlay() async {
    final controller = _controller;
    if (controller == null) return;
    if (controller.value.isPlaying) {
      await controller.pause();
      _hideTimer?.cancel();
      if (mounted) setState(() => _showControls = true);
    } else {
      await controller.play();
      _scheduleHide();
    }
  }

  Future<void> _seekBy(int seconds) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final target = controller.value.position + Duration(seconds: seconds);
    final duration = controller.value.duration;
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > duration ? duration : target);
    await controller.seekTo(clamped);
    _revealControls();
  }

  Future<void> _setVolume(double volume) async {
    final controller = _controller;
    if (controller == null) return;
    final safeVolume = volume.clamp(0.0, 1.0).toDouble();
    setState(() {
      _volume = safeVolume;
      _muted = safeVolume == 0;
    });
    await controller.setVolume(safeVolume);
    _revealControls();
  }

  Future<void> _toggleMute() async {
    await _setVolume(_muted || _volume == 0 ? (_volume == 0 ? 1 : _volume) : 0);
  }

  Future<void> _setSpeed(double speed) async {
    final controller = _controller;
    if (controller == null) return;
    setState(() => _playbackSpeed = speed);
    await controller.setPlaybackSpeed(speed);
    _revealControls();
  }

  Future<void> _openFullscreen() async {
    final controller = _controller;
    if (controller == null) return;
    _hideTimer?.cancel();
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    if (!mounted) return;
    setState(() => _fullscreen = true);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => Scaffold(
          backgroundColor: Colors.black,
          body: SizedBox.expand(
            child: Center(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final ratio = controller.value.aspectRatio > 0
                      ? controller.value.aspectRatio
                      : 16 / 9;
                  final width = constraints.maxWidth;
                  final height = constraints.maxHeight;
                  final fittedWidth = width / height > ratio ? height * ratio : width;
                  final fittedHeight = width / height > ratio ? height : width / ratio;
                  return SizedBox(
                    width: fittedWidth,
                    height: fittedHeight,
                    child: _buildPlayerSurface(fullscreen: true),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _fullscreen = false);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    _scheduleHide();
  }

  String _time(Duration value) {
    final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return value.inHours > 0
        ? '${value.inHours}:$minutes:$seconds'
        : '$minutes:$seconds';
  }

  Widget _roundControl(
    IconData icon,
    String tooltip,
    VoidCallback onPressed, {
    bool large = false,
  }) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: large ? 42 : 27,
      color: Colors.white,
      style: IconButton.styleFrom(
        backgroundColor: Colors.black54,
        padding: EdgeInsets.all(large ? 12 : 8),
        minimumSize: Size(large ? 58 : 42, large ? 58 : 42),
      ),
      icon: Icon(icon),
    );
  }

  Widget _volumeControl({required bool compact}) {
    if (compact) {
      return PopupMenuButton<double>(
        tooltip: 'Volume',
        initialValue: _muted ? 0 : _volume,
        icon: Icon(
          _muted || _volume == 0
              ? Icons.volume_off
              : (_volume < 0.5 ? Icons.volume_down : Icons.volume_up),
          color: Colors.white,
        ),
        onSelected: _setVolume,
        itemBuilder: (_) => const [
          PopupMenuItem(value: 0, child: Text('Mute')),
          PopupMenuItem(value: 0.25, child: Text('25% volume')),
          PopupMenuItem(value: 0.5, child: Text('50% volume')),
          PopupMenuItem(value: 0.75, child: Text('75% volume')),
          PopupMenuItem(value: 1, child: Text('100% volume')),
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: _muted ? 'Unmute' : 'Mute',
          onPressed: _toggleMute,
          visualDensity: VisualDensity.compact,
          color: Colors.white,
          icon: Icon(_muted || _volume == 0
              ? Icons.volume_off
              : (_volume < 0.5 ? Icons.volume_down : Icons.volume_up)),
        ),
        SizedBox(
          width: 92,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 9),
              activeTrackColor: AppTheme.accentCyan,
              inactiveTrackColor: Colors.white38,
              thumbColor: Colors.white,
            ),
            child: Slider(
              min: 0,
              max: 1,
              value: _muted ? 0 : _volume,
              onChanged: _setVolume,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPlayerSurface({bool fullscreen = false}) {
    final controller = _controller;
    if (_loading) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(child: CircularProgressIndicator(color: AppTheme.accentCyan)),
      );
    }
    if (_error != null || controller == null || !controller.value.isInitialized) {
      return ColoredBox(
        color: AppTheme.darkNavy,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off, color: Colors.white70, size: 38),
                const SizedBox(height: 10),
                Text(
                  _error ?? 'Video could not be loaded.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _loadVideo,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Try again'),
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final value = controller.value;
    final durationMs = value.duration.inMilliseconds;
    final positionMs = value.position.inMilliseconds.clamp(0, durationMs > 0 ? durationMs : 0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 560;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleControls,
          onDoubleTapDown: (details) => _doubleTapX = details.localPosition.dx,
          onDoubleTap: () {
            final x = _doubleTapX ?? constraints.maxWidth / 2;
            _seekBy(x < constraints.maxWidth / 2 ? -10 : 10);
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: AspectRatio(
                  aspectRatio: value.aspectRatio > 0 ? value.aspectRatio : 16 / 9,
                  child: VideoPlayer(controller),
                ),
              ),
              if (_activeCaption != null)
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: _showControls ? 88 : 22,
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.82),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          _activeCaption!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (_showControls || !value.isPlaying)
                ColoredBox(
                  color: Colors.black.withValues(alpha: 0.16),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      if (fullscreen)
                        Align(
                          alignment: Alignment.topLeft,
                          child: IconButton(
                            tooltip: 'Exit fullscreen',
                            color: Colors.white,
                            icon: const Icon(Icons.fullscreen_exit),
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        )
                      else
                        const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _roundControl(Icons.replay_10, 'Back 10 seconds', () => _seekBy(-10)),
                          SizedBox(width: compact ? 12 : 26),
                          _roundControl(
                            value.isPlaying ? Icons.pause : Icons.play_arrow,
                            value.isPlaying ? 'Pause' : 'Play',
                            _togglePlay,
                            large: true,
                          ),
                          SizedBox(width: compact ? 12 : 26),
                          _roundControl(Icons.forward_10, 'Forward 10 seconds', () => _seekBy(10)),
                        ],
                      ),
                      Container(
                        padding: EdgeInsets.fromLTRB(compact ? 5 : 12, 5, compact ? 5 : 12, 6),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [Colors.black87, Colors.transparent],
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 3,
                                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                                overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                                activeTrackColor: AppTheme.accentCyan,
                                inactiveTrackColor: Colors.white38,
                                thumbColor: AppTheme.accentGold,
                              ),
                              child: Slider(
                                min: 0,
                                max: durationMs > 0 ? durationMs.toDouble() : 1,
                                value: durationMs > 0 ? positionMs.toDouble() : 0,
                                onChanged: (position) {
                                  _hideTimer?.cancel();
                                  controller.seekTo(Duration(milliseconds: position.round()));
                                },
                                onChangeStart: (_) => _hideTimer?.cancel(),
                                onChangeEnd: (_) => _scheduleHide(),
                              ),
                            ),
                            Row(
                              children: [
                                Text(
                                  '${_time(value.position)} / ${_time(value.duration)}',
                                  style: const TextStyle(color: Colors.white, fontSize: 11),
                                ),
                                const Spacer(),
                                if (_captions.isNotEmpty)
                                  IconButton(
                                    tooltip: _captionsEnabled ? 'Turn captions off' : 'Turn captions on',
                                    visualDensity: VisualDensity.compact,
                                    color: _captionsEnabled ? AppTheme.accentCyan : Colors.white,
                                    onPressed: () => setState(() => _captionsEnabled = !_captionsEnabled),
                                    icon: const Icon(Icons.closed_caption),
                                  ),
                                _volumeControl(compact: compact),
                                PopupMenuButton<double>(
                                  tooltip: 'Playback speed',
                                  initialValue: _playbackSpeed,
                                  icon: Text(
                                    '${_playbackSpeed}×',
                                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                                  ),
                                  onSelected: _setSpeed,
                                  itemBuilder: (_) => _speeds
                                      .map((speed) => PopupMenuItem<double>(
                                            value: speed,
                                            child: Text(speed == 1 ? 'Normal · 1×' : '${speed}×'),
                                          ))
                                      .toList(),
                                ),
                                if (!fullscreen)
                                  IconButton(
                                    tooltip: 'Fullscreen',
                                    visualDensity: VisualDensity.compact,
                                    color: Colors.white,
                                    onPressed: _openFullscreen,
                                    icon: const Icon(Icons.fullscreen),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              if (value.isBuffering)
                const IgnorePointer(
                  child: Center(
                    child: CircularProgressIndicator(color: AppTheme.accentCyan),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final aspect = _controller?.value.isInitialized == true &&
            _controller!.value.aspectRatio > 0
        ? _controller!.value.aspectRatio
        : 16 / 9;
    return ClipRRect(
      borderRadius: BorderRadius.circular(_fullscreen ? 0 : 14),
      child: AspectRatio(
        aspectRatio: aspect,
        child: _buildPlayerSurface(),
      ),
    );
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _controller?.removeListener(_onVideoChanged);
    _controller?.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    super.dispose();
  }
}

class _CaptionCue {
  final Duration start;
  final Duration end;
  final String text;
  const _CaptionCue(this.start, this.end, this.text);
}

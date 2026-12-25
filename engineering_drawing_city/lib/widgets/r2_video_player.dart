import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import 'package:engineering_drawing_city/services/video_delivery_service.dart';
import 'package:engineering_drawing_city/services/r2_library_service.dart';
import 'package:engineering_drawing_city/theme/app_theme.dart';

/// EDC-branded player for lessons stored in the private Cloudflare R2 bucket.
class R2VideoPlayer extends StatefulWidget {
  final String videoId;

  const R2VideoPlayer({super.key, required this.videoId});

  @override
  State<R2VideoPlayer> createState() => _R2VideoPlayerState();
}

class _R2VideoPlayerState extends State<R2VideoPlayer> {
  final VideoDeliveryService _delivery = VideoDeliveryService();
  final R2LibraryService _subtitleService = R2LibraryService();
  List<_CaptionCue> _captions = [];
  bool _captionsEnabled = true;
  VideoPlayerController? _controller;
  Timer? _hideTimer;
  bool _loading = true;
  bool _showControls = true;
  bool _muted = false;
  String? _error;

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
      await next.setVolume(_muted ? 0 : 1);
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
      // Captions are optional; video playback must continue if they are unavailable.
    }
  }

  List<_CaptionCue> _parseWebVtt(String source) {
    final cues = <_CaptionCue>[];
    final blocks = source.replaceAll('\r', '').split(RegExp(r'\n\s*\n'));
    final timestamp = RegExp(r'(?:(\d{2}):)?(\d{2}):(\d{2})[,.](\d{3})');
    Duration? parseTime(String value) {
      final match = timestamp.firstMatch(value.trim());
      if (match == null) return null;
      final hours = int.tryParse(match.group(1) ?? '0') ?? 0;
      final minutes = int.tryParse(match.group(2) ?? '0') ?? 0;
      final seconds = int.tryParse(match.group(3) ?? '0') ?? 0;
      final milliseconds = int.tryParse(match.group(4) ?? '0') ?? 0;
      return Duration(hours: hours, minutes: minutes, seconds: seconds, milliseconds: milliseconds);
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
      setState(() {
        _error = 'Playback was interrupted. Check your connection and try again.';
      });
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
    if (mounted) setState(() => _showControls = true);
    _scheduleHide();
  }

  Future<void> _openFullscreen() async {
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Center(
              child: AspectRatio(
                aspectRatio: _controller?.value.aspectRatio ?? 16 / 9,
                child: _buildPlayerSurface(fullscreen: true),
              ),
            ),
          ),
        ),
      ),
    );
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  String _time(Duration value) {
    final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    final hours = value.inHours;
    return hours > 0
        ? '$hours:$minutes:$seconds'
        : '$minutes:$seconds';
  }

  Widget _buildPlayerSurface({bool fullscreen = false}) {
    final controller = _controller;
    if (_loading) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(
          child: CircularProgressIndicator(color: AppTheme.accentCyan),
        ),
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
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _toggleControls,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(child: VideoPlayer(controller)),
          if (_activeCaption != null)
            Positioned(
              left: 18,
              right: 18,
              bottom: _showControls ? 92 : 24,
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(color: Colors.black.withOpacity(0.78), borderRadius: BorderRadius.circular(6)),
                    child: Text(
                      _activeCaption!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 16, height: 1.3, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
            ),
          if (_showControls || !value.isPlaying)
            ColoredBox(
              color: Colors.black.withOpacity(0.18),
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
                    const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _roundControl(Icons.replay_10, 'Back 10 seconds', () => _seekBy(-10)),
                      const SizedBox(width: 26),
                      _roundControl(
                        value.isPlaying ? Icons.pause : Icons.play_arrow,
                        value.isPlaying ? 'Pause' : 'Play',
                        _togglePlay,
                        large: true,
                      ),
                      const SizedBox(width: 26),
                      _roundControl(Icons.forward_10, 'Forward 10 seconds', () => _seekBy(10)),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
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
                            onChanged: (value) => controller.seekTo(
                              Duration(milliseconds: value.round()),
                            ),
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
                            PopupMenuButton<double>(
                              tooltip: 'Volume',
                              icon: Icon(_muted ? Icons.volume_off : Icons.volume_up, color: Colors.white),
                              onSelected: (volume) async {
                                _muted = volume == 0;
                                await controller.setVolume(volume);
                                if (mounted) setState(() {});
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 0, child: Text('Mute')),
                                PopupMenuItem(value: 0.25, child: Text('25% volume')),
                                PopupMenuItem(value: 0.5, child: Text('50% volume')),
                                PopupMenuItem(value: 0.75, child: Text('75% volume')),
                                PopupMenuItem(value: 1, child: Text('100% volume')),
                              ],
                            ),
                            PopupMenuButton<double>(
                              tooltip: 'Playback speed',
                              icon: const Icon(Icons.speed, color: Colors.white),
                              onSelected: (speed) => controller.setPlaybackSpeed(speed),
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 0.75, child: Text('0.75×')),
                                PopupMenuItem(value: 1, child: Text('Normal speed')),
                                PopupMenuItem(value: 1.25, child: Text('1.25×')),
                                PopupMenuItem(value: 1.5, child: Text('1.5×')),
                                PopupMenuItem(value: 2, child: Text('2×')),
                              ],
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
        ],
      ),
    );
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
      iconSize: large ? 42 : 30,
      color: Colors.white,
      style: IconButton.styleFrom(
        backgroundColor: Colors.black54,
        padding: EdgeInsets.all(large ? 14 : 10),
      ),
      icon: Icon(icon),
    );
  }

  @override
  Widget build(BuildContext context) {
    final aspect = _controller?.value.isInitialized == true
        ? _controller!.value.aspectRatio
        : 16 / 9;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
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

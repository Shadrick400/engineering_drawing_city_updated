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
  final bool autoPlay;
  final VoidCallback? onAutoPlayStarted;
  final VoidCallback? onNextVideo;
  final VoidCallback? onCompleted;
  final String? nextVideoTitle;
  final String chapterTitle;

  const R2VideoPlayer({
    super.key,
    required this.videoId,
    this.autoPlay = false,
    this.onAutoPlayStarted,
    this.onNextVideo,
    this.onCompleted,
    this.nextVideoTitle,
    this.chapterTitle = '',
  });

  @override
  State<R2VideoPlayer> createState() => _R2VideoPlayerState();
}

class _R2VideoPlayerState extends State<R2VideoPlayer> {
  final VideoDeliveryService _delivery = VideoDeliveryService();
  final R2LibraryService _subtitleService = R2LibraryService();

  VideoPlayerController? _controller;
  List<_CaptionCue> _captions = [];
  Timer? _hideTimer;
  Timer? _feedbackTimer;
  Timer? _autoNextTimer;

  bool _captionsEnabled = true;
  bool _loading = true;
  bool _showControls = true;
  bool _muted = false;
  bool _showEndScreen = false;
  bool _endHandled = false;
  bool _autoplayEnabled = true;
  bool _volumeHovered = false;
  bool _theaterMode = false;
  bool _miniPlayer = false;
  double? _hoverPositionMs;
  bool _seekInProgress = false;
  Duration? _queuedSeekTarget;
  Duration? _scrubPosition;
  String? _error;
  String? _seekFeedback;
  double? _doubleTapX;
  double _volume = 1;
  double _lastAudibleVolume = 1;
  double _playbackSpeed = 1;
  int _autoNextSeconds = 8;
  final FocusNode _keyboardFocusNode = FocusNode(debugLabel: 'EDC video player');
  final GlobalKey _progressTrackKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _loadVideo();
    _loadCaptions();
  }

  @override
  void didUpdateWidget(covariant R2VideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoId != widget.videoId) {
      _autoNextTimer?.cancel();
      _captions = [];
      _endHandled = false;
      _showEndScreen = false;
      _loadVideo();
      _loadCaptions();
    }
  }

  Future<void> _loadVideo() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
      _showEndScreen = false;
      _endHandled = false;
    });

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
      if (widget.autoPlay && mounted) {
        try {
          await next.play();
          widget.onAutoPlayStarted?.call();
          _scheduleHide();
        } catch (_) {
          // Browser autoplay policies may require one tap; controls remain visible.
          if (mounted) setState(() => _showControls = true);
        }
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
      // Captions are optional; video playback must continue if unavailable.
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
      return Duration(
        hours: hours,
        minutes: minutes,
        seconds: seconds,
        milliseconds: milliseconds,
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
      final text = lines
          .skip(timingIndex + 1)
          .where((line) => line.isNotEmpty)
          .join('\n');
      if (start != null && end != null && end > start && text.isNotEmpty) {
        cues.add(
          _CaptionCue(start, end, text.replaceAll(RegExp(r'<[^>]*>'), '')),
        );
      }
    }
    return cues;
  }

  String? get _activeCaption {
    if (!_captionsEnabled || _captions.isEmpty || _controller == null) {
      return null;
    }
    final position = _controller!.value.position;
    for (final cue in _captions) {
      if (position >= cue.start && position < cue.end) return cue.text;
    }
    return null;
  }

  void _onVideoChanged() {
    final controller = _controller;
    if (!mounted || controller == null) return;
    final value = controller.value;

    if (value.hasError) {
      if (_error == null) {
        setState(() {
          _error = 'Playback was interrupted. Check your connection and try again.';
        });
      }
      return;
    }

    if (value.isInitialized &&
        value.duration > Duration.zero &&
        value.position >= value.duration &&
        !value.isPlaying &&
        !_endHandled) {
      _handleVideoEnded();
    }

    setState(() {});
  }

  void _handleVideoEnded() {
    if (_endHandled || !mounted) return;
    _endHandled = true;
    _hideTimer?.cancel();
    widget.onCompleted?.call();
    setState(() {
      _showEndScreen = true;
      _showControls = true;
    });

    if (_autoplayEnabled && widget.onNextVideo != null) {
      _autoNextSeconds = 8;
      _autoNextTimer?.cancel();
      _autoNextTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted || !_showEndScreen || widget.onNextVideo == null) {
          timer.cancel();
          return;
        }
        if (_autoNextSeconds <= 1) {
          timer.cancel();
          _playNextVideo();
        } else {
          setState(() => _autoNextSeconds--);
        }
      });
    }
  }

  void _playNextVideo() {
    _autoNextTimer?.cancel();
    final callback = widget.onNextVideo;
    if (callback != null && mounted) callback();
  }

  Future<void> _replay() async {
    _autoNextTimer?.cancel();
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    _endHandled = false;
    setState(() {
      _showEndScreen = false;
      _showControls = true;
    });
    await controller.seekTo(Duration.zero);
    await controller.play();
    _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted &&
          (_controller?.value.isPlaying ?? false) &&
          !_showEndScreen) {
        setState(() => _showControls = false);
      }
    });
  }

  void _toggleControls() {
    if (_showEndScreen) return;
    setState(() => _showControls = !_showControls);
    if (_showControls) {
      _scheduleHide();
    } else {
      _hideTimer?.cancel();
    }
  }

  Future<void> _togglePlay() async {
    final controller = _controller;
    if (controller == null) return;
    if (_showEndScreen) {
      await _replay();
      return;
    }
    if (controller.value.isPlaying) {
      await controller.pause();
      _hideTimer?.cancel();
      if (mounted) setState(() => _showControls = true);
    } else {
      if (controller.value.duration > Duration.zero &&
          controller.value.position >= controller.value.duration) {
        await controller.seekTo(Duration.zero);
        _endHandled = false;
      }
      await controller.play();
      _scheduleHide();
    }
  }

  Future<void> _seekBy(int seconds) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final target = controller.value.position + Duration(seconds: seconds);
    _showSeekFeedback(seconds > 0 ? '+${seconds}s' : '${seconds}s');
    await _seekTo(target);
  }

  /// Serializes seeks and briefly pauses playback while the browser decodes the
  /// target frame. This prevents Chromium from continuing audio while its video
  /// frame is still waiting for a seek/decode operation to finish.
  Future<void> _seekTo(Duration requestedPosition) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final duration = controller.value.duration;
    final target = requestedPosition < Duration.zero
        ? Duration.zero
        : (requestedPosition > duration ? duration : requestedPosition);
    _queuedSeekTarget = target;
    if (target < duration) {
      _endHandled = false;
      _autoNextTimer?.cancel();
      if (mounted) setState(() => _showEndScreen = false);
    }
    if (_seekInProgress) return;

    _seekInProgress = true;
    final resumePlayback = controller.value.isPlaying;
    try {
      if (resumePlayback) await controller.pause();
      while (_queuedSeekTarget != null && mounted) {
        final nextTarget = _queuedSeekTarget!;
        _queuedSeekTarget = null;
        await controller.seekTo(nextTarget);
      }
      // Let the browser finish decoding the requested frame before resuming.
      // This avoids restarting audio while Chromium is still painting the frame,
      // without leaving a lesson paused after a seek.
      if (resumePlayback && mounted && controller.value.isInitialized) {
        final deadline = DateTime.now().add(const Duration(milliseconds: 1200));
        while (controller.value.isBuffering && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 60));
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (mounted && controller.value.isInitialized) {
          await controller.play();
          _scheduleHide();
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Seeking failed. Please try again.');
      }
    } finally {
      _seekInProgress = false;
      _scrubPosition = null;
      if (mounted) {
        setState(() => _showControls = true);
        _scheduleHide();
      }
    }
  }

  void _showSeekFeedback(String message) {
    _feedbackTimer?.cancel();
    setState(() => _seekFeedback = message);
    _feedbackTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _seekFeedback = null);
    });
  }

  KeyEventResult _handleKeyboard(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      _seekBy(-5);
    } else if (key == LogicalKeyboardKey.arrowRight) {
      _seekBy(5);
    } else if (key == LogicalKeyboardKey.keyJ) {
      _seekBy(-10);
    } else if (key == LogicalKeyboardKey.keyL) {
      _seekBy(10);
    } else if (key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.keyK) {
      _togglePlay();
    } else if (key == LogicalKeyboardKey.keyM) {
      _toggleMute();
    } else if (key == LogicalKeyboardKey.keyF) {
      _openFullscreen();
    } else if (key == LogicalKeyboardKey.keyT) {
      setState(() => _theaterMode = !_theaterMode);
    } else if (key == LogicalKeyboardKey.keyI) {
      setState(() => _miniPlayer = !_miniPlayer);
    } else {
      final digit = int.tryParse(key.keyLabel);
      final controller = _controller;
      if (digit != null && controller != null && controller.value.duration > Duration.zero) {
        final target = controller.value.duration.inMilliseconds * digit ~/ 10;
        _seekTo(Duration(milliseconds: target));
      } else {
        return KeyEventResult.ignored;
      }
    }
    return KeyEventResult.handled;
  }

  Future<void> _setVolume(double value) async {
    final controller = _controller;
    final volume = value.clamp(0.0, 1.0).toDouble();
    _volume = volume;
    _muted = volume == 0;
    if (volume > 0) _lastAudibleVolume = volume;
    if (controller != null) await controller.setVolume(volume);
    if (mounted) setState(() {});
  }

  Future<void> _toggleMute() async {
    await _setVolume(_muted ? _lastAudibleVolume : 0);
  }

  Future<void> _setSpeed(double speed) async {
    _playbackSpeed = speed;
    await _controller?.setPlaybackSpeed(speed);
    if (mounted) setState(() {});
  }

  Future<void> _openFullscreen() async {
    try {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } catch (_) {
      // Browser and some devices do not support orientation/system UI locking.
    }
    if (!mounted) return;

    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            backgroundColor: Colors.black,
            body: SafeArea(
              child: SizedBox.expand(
                child: _buildPlayerSurface(fullscreen: true),
              ),
            ),
          ),
        ),
      );
    } finally {
      try {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        await SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.portraitUp,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      } catch (_) {
        // Restore best-effort on platforms without orientation support.
      }
    }
  }

  String _time(Duration value) {
    final hours = value.inHours;
    final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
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

    if (_error != null ||
        controller == null ||
        !controller.value.isInitialized) {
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
    final positionMs = value.position.inMilliseconds
        .clamp(0, durationMs > 0 ? durationMs : 0)
        .toDouble();
    var bufferedFraction = 0.0;
    if (durationMs > 0) {
      for (final range in value.buffered) {
        final fraction = (range.end.inMilliseconds / durationMs).clamp(0.0, 1.0);
        if (fraction > bufferedFraction) bufferedFraction = fraction;
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 480;
        return MouseRegion(
          cursor: _showControls || !value.isPlaying
              ? SystemMouseCursors.basic
              : SystemMouseCursors.none,
          onHover: (_) {
            if (!_showControls && value.isPlaying && mounted) {
              setState(() => _showControls = true);
            }
            _scheduleHide();
          },
          child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () { _keyboardFocusNode.requestFocus(); _toggleControls(); },
          onDoubleTapDown: (details) =>
              _doubleTapX = details.localPosition.dx,
          onDoubleTap: () {
            final x = _doubleTapX ?? constraints.maxWidth / 2;
            if (x <= constraints.maxWidth * 0.35) {
              _seekBy(-10);
            } else if (x >= constraints.maxWidth * 0.65) {
              _seekBy(10);
            } else {
              _togglePlay();
            }
            _doubleTapX = null;
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Colors.black),
              Center(
                child: AspectRatio(
                  aspectRatio: value.aspectRatio > 0 ? value.aspectRatio : 16 / 9,
                  child: VideoPlayer(controller),
                ),
              ),
              if (value.isBuffering)
                const Center(
                  child: SizedBox(
                    width: 42,
                    height: 42,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: AppTheme.accentCyan,
                    ),
                  ),
                ),
              if (_activeCaption != null)
                Positioned(
                  left: 18,
                  right: 18,
                  bottom: _showControls ? 112 : 24,
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.82),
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
              if (_seekFeedback != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.68),
                          borderRadius: BorderRadius.circular(30),
                        ),
                        child: Text(
                          _seekFeedback!,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (_showEndScreen)
                Positioned.fill(
                  child: ColoredBox(
                    color: Colors.black.withOpacity(0.76),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 340),
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.check_circle_outline,
                                color: AppTheme.accentCyan,
                                size: 42,
                              ),
                              const SizedBox(height: 10),
                              const Text(
                                'Lesson finished',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (widget.nextVideoTitle != null) ...[
                                const SizedBox(height: 6),
                                Text(
                                  'Up next: ${widget.nextVideoTitle}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white70),
                                ),
                              ],
                              const SizedBox(height: 18),
                              Wrap(
                                alignment: WrapAlignment.center,
                                spacing: 10,
                                runSpacing: 10,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: _replay,
                                    icon: const Icon(Icons.replay),
                                    label: const Text('Replay'),
                                  ),
                                  if (widget.onNextVideo != null)
                                    FilledButton.icon(
                                      onPressed: _playNextVideo,
                                      icon: const Icon(Icons.skip_next),
                                      label: Text('Next ($_autoNextSeconds)'),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (!_showEndScreen && (_showControls || !value.isPlaying))
                Positioned.fill(
                  child: ColoredBox(
                    color: Colors.black.withOpacity(0.22),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Align(
                          alignment: Alignment.topRight,
                          child: fullscreen
                              ? IconButton(
                                  tooltip: 'Exit fullscreen',
                                  color: Colors.white,
                                  icon: const Icon(Icons.fullscreen_exit),
                                  onPressed: () => Navigator.of(context).pop(),
                                )
                              : const SizedBox(height: 8),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _roundControl(
                              Icons.replay_10,
                              'Back 10 seconds',
                              () => _seekBy(-10),
                            ),
                            const SizedBox(width: 22),
                            _roundControl(
                              value.isPlaying ? Icons.pause : Icons.play_arrow,
                              value.isPlaying ? 'Pause' : 'Play',
                              _togglePlay,
                              large: true,
                            ),
                            const SizedBox(width: 22),
                            _roundControl(
                              Icons.forward_10,
                              'Forward 10 seconds',
                              () => _seekBy(10),
                            ),
                          ],
                        ),
                        Container(
                          padding: EdgeInsets.fromLTRB(
                            compact ? 8 : 16,
                            8,
                            compact ? 8 : 16,
                            8,
                          ),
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
                              Row(
                                children: [
                                  Text(
                                    _time(value.position),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                    ),
                                  ),
                                  Expanded(
                                    child: SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        trackHeight: _hoverPositionMs == null ? 3 : 5,
                                        thumbShape:
                                            const RoundSliderThumbShape(
                                          enabledThumbRadius: _hoverPositionMs == null ? 6 : 8,
                                        ),
                                        overlayShape:
                                            const RoundSliderOverlayShape(
                                          overlayRadius: 12,
                                        ),
                                        activeTrackColor: Colors.transparent,
                                        inactiveTrackColor: Colors.transparent,
                                        thumbColor: const Color(0xFFFF0033),
                                      ),
                                      child: MouseRegion(
                                        key: _progressTrackKey,
                                        onHover: (event) {
                                          final box = _progressTrackKey.currentContext?.findRenderObject() as RenderBox?;
                                          if (box != null && durationMs > 0) {
                                            final local = box.globalToLocal(event.position);
                                            final fraction = (local.dx / box.size.width).clamp(0.0, 1.0);
                                            setState(() => _hoverPositionMs = fraction * durationMs);
                                          }
                                        },
                                        onExit: (_) => setState(() => _hoverPositionMs = null),
                                        child: Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            Positioned.fill(
                                              child: IgnorePointer(
                                                child: CustomPaint(
                                                  painter: _ProgressTrackPainter(
                                                    activeFraction: durationMs > 0 ? positionMs / durationMs : 0,
                                                    bufferedFraction: bufferedFraction,
                                                    ghostFraction: _hoverPositionMs == null || durationMs <= 0 ? null : _hoverPositionMs! / durationMs,
                                                    expanded: _hoverPositionMs != null,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            Slider(
                                        min: 0,
                                        max: durationMs > 0
                                            ? durationMs.toDouble()
                                            : 1,
                                        value: durationMs > 0
                                            ? (_scrubPosition?.inMilliseconds
                                                    .clamp(0, durationMs)
                                                    .toDouble() ?? positionMs)
                                            : 0,
                                        onChanged: (position) {
                                          setState(() {
                                            _scrubPosition = Duration(
                                              milliseconds: position.round(),
                                            );
                                          });
                                        },
                                        onChangeStart: (_) {
                                          _hideTimer?.cancel();
                                          _scrubPosition = controller.value.position;
                                        },
                                        onChangeEnd: (position) {
                                          _seekTo(Duration(
                                            milliseconds: position.round(),
                                          ));
                                        },
                                      ),
                                            if (_hoverPositionMs != null)
                                              Positioned(
                                                left: 0,
                                                right: 0,
                                                top: -25,
                                                child: IgnorePointer(
                                                  child: Center(
                                                    child: Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                                      decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(5)),
                                                      child: Text(
                                                        _time(Duration(milliseconds: _hoverPositionMs!.round())),
                                                        style: const TextStyle(color: Colors.white, fontSize: 10),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  Text(
                                    _time(value.duration),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 4, bottom: 3),
                                  child: Text(
                                    widget.chapterTitle.isEmpty ? 'EDC LESSON' : '•  ${widget.chapterTitle}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Colors.white70, fontSize: 10),
                                  ),
                                ),
                              ),
                              Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: compact ? 2 : 10,
                                runSpacing: 0,
                                children: [
                                  MouseRegion(
                                    onEnter: (_) => setState(() => _volumeHovered = true),
                                    onExit: (_) => setState(() => _volumeHovered = false),
                                    child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: _muted ? 'Unmute' : 'Mute',
                                        visualDensity: VisualDensity.compact,
                                        constraints: const BoxConstraints(
                                          minWidth: 40,
                                          minHeight: 40,
                                        ),
                                        padding: const EdgeInsets.all(9),
                                        color: Colors.white,
                                        onPressed: _toggleMute,
                                        style: IconButton.styleFrom(
                                          backgroundColor: Colors.white12,
                                          shape: const CircleBorder(),
                                        ),
                                        icon: Icon(
                                          _muted || _volume == 0
                                              ? Icons.volume_off_rounded
                                              : _volume < 0.5
                                                  ? Icons.volume_down_rounded
                                                  : Icons.volume_up_rounded,
                                        ),
                                      ),
                                      MouseRegion(
                                        onEnter: (_) => setState(() => _volumeHovered = true),
                                        onExit: (_) => setState(() => _volumeHovered = false),
                                        child: AnimatedContainer(
                                          duration: const Duration(milliseconds: 180),
                                          curve: Curves.easeOut,
                                          width: _volumeHovered || compact ? (compact ? 82 : 116) : 0,
                                          child: _volumeHovered || compact
                                              ? Slider(
                                                  min: 0,
                                                  max: 1,
                                                  divisions: 100,
                                                  value: _volume,
                                                  onChanged: _setVolume,
                                                )
                                              : const SizedBox.shrink(),
                                        ),
                                      ),
                                    ],
                                  ),
                                  ),
                                  IconButton(
                                      tooltip: _captionsEnabled
                                          ? 'Turn captions off'
                                          : 'Turn captions on',
                                      visualDensity: VisualDensity.compact,
                                      color: _captionsEnabled && _captions.isNotEmpty
                                          ? const Color(0xFFFF0033)
                                          : Colors.white,
                                      onPressed: () => setState(
                                        () => _captionsEnabled =
                                            !_captionsEnabled,
                                      ),
                                      icon: const Icon(Icons.closed_caption),
                                    ),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Text('Auto', style: TextStyle(color: Colors.white, fontSize: 11)),
                                      Switch.adaptive(
                                        value: _autoplayEnabled,
                                        activeColor: const Color(0xFFFF0033),
                                        onChanged: (enabled) {
                                          setState(() => _autoplayEnabled = enabled);
                                          if (!enabled) _autoNextTimer?.cancel();
                                        },
                                      ),
                                    ],
                                  ),
                                  PopupMenuButton<String>(
                                    tooltip: 'Video quality',
                                    icon: const Icon(Icons.hd_outlined, color: Colors.white),
                                    onSelected: (_) {},
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(value: 'source', enabled: false, child: Text('Original source quality')),
                                      PopupMenuItem(value: 'note', enabled: false, child: Text('Other qualities need encoded versions')),
                                    ],
                                  ),
                                  IconButton(
                                    tooltip: _miniPlayer ? 'Exit miniplayer (I)' : 'Miniplayer (I)',
                                    visualDensity: VisualDensity.compact,
                                    color: Colors.white,
                                    onPressed: () => setState(() => _miniPlayer = !_miniPlayer),
                                    icon: const Icon(Icons.picture_in_picture_alt),
                                  ),
                                  IconButton(
                                    tooltip: _theaterMode ? 'Exit theater mode (T)' : 'Theater mode (T)',
                                    visualDensity: VisualDensity.compact,
                                    color: _theaterMode ? const Color(0xFFFF0033) : Colors.white,
                                    onPressed: () => setState(() => _theaterMode = !_theaterMode),
                                    icon: const Icon(Icons.video_library_outlined),
                                  ),
                                  PopupMenuButton<double>(
                                    tooltip: 'Playback speed',
                                    initialValue: _playbackSpeed,
                                    icon: const Icon(
                                      Icons.speed,
                                      color: Colors.white,
                                    ),
                                    onSelected: _setSpeed,
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(
                                        value: 0.25,
                                        child: Text('0.25×'),
                                      ),
                                      PopupMenuItem(
                                        value: 0.5,
                                        child: Text('0.5×'),
                                      ),
                                      PopupMenuItem(
                                        value: 0.75,
                                        child: Text('0.75×'),
                                      ),
                                      PopupMenuItem(
                                        value: 1,
                                        child: Text('Normal speed'),
                                      ),
                                      PopupMenuItem(
                                        value: 1.25,
                                        child: Text('1.25×'),
                                      ),
                                      PopupMenuItem(
                                        value: 1.5,
                                        child: Text('1.5×'),
                                      ),
                                      PopupMenuItem(
                                        value: 1.75,
                                        child: Text('1.75×'),
                                      ),
                                      PopupMenuItem(
                                        value: 2,
                                        child: Text('2×'),
                                      ),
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
                ),
            ],
          ),
          ),
        );
      },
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
    final aspect = _controller?.value.isInitialized == true &&
            _controller!.value.aspectRatio > 0
        ? _controller!.value.aspectRatio
        : 16 / 9;
    final effectiveAspect = _theaterMode ? 21 / 9 : aspect;
    return Focus(
      focusNode: _keyboardFocusNode,
      autofocus: true,
      onKeyEvent: _handleKeyboard,
      child: Align(
        alignment: Alignment.center,
        child: SizedBox(
          width: _miniPlayer ? 340 : double.infinity,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(
              aspectRatio: effectiveAspect,
              child: _buildPlayerSurface(),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _feedbackTimer?.cancel();
    _autoNextTimer?.cancel();
    _keyboardFocusNode.dispose();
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

class _ProgressTrackPainter extends CustomPainter {
  final double activeFraction;
  final double bufferedFraction;
  final double? ghostFraction;
  final bool expanded;

  const _ProgressTrackPainter({
    required this.activeFraction,
    required this.bufferedFraction,
    required this.ghostFraction,
    required this.expanded,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final height = expanded ? 5.0 : 3.0;
    final top = (size.height - height) / 2;
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, top, size.width, height),
      Radius.circular(height),
    );
    canvas.drawRRect(rect, Paint()..color = const Color(0x66505050));
    if (bufferedFraction > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, top, size.width * bufferedFraction.clamp(0.0, 1.0).toDouble(), height),
          Radius.circular(height),
        ),
        Paint()..color = const Color(0xFFB8B8B8),
      );
    }
    if (ghostFraction != null) {
      canvas.drawRect(
        Rect.fromLTWH(0, top, size.width * ghostFraction!.clamp(0.0, 1.0).toDouble(), height),
        Paint()..color = Colors.white.withOpacity(0.28),
      );
    }
    if (activeFraction > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, top, size.width * activeFraction.clamp(0.0, 1.0).toDouble(), height),
          Radius.circular(height),
        ),
        Paint()..color = const Color(0xFFFF0033),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ProgressTrackPainter oldDelegate) =>
      oldDelegate.activeFraction != activeFraction ||
      oldDelegate.bufferedFraction != bufferedFraction ||
      oldDelegate.ghostFraction != ghostFraction ||
      oldDelegate.expanded != expanded;
}

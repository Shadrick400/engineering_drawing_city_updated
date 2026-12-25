import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<Uint8List> captureVideoThumbnail(Uri playbackUrl) async {
  final video = web.HTMLVideoElement()
    ..crossOrigin = 'anonymous'
    ..preload = 'auto'
    ..muted = true
    ..playsInline = true
    ..style.position = 'fixed'
    ..style.left = '-10000px'
    ..style.width = '1px'
    ..style.height = '1px'
    ..src = playbackUrl.toString();
  final ready = Completer<void>();
  final failed = Completer<void>();
  final loadedListener = ((web.Event event) {
    if (!ready.isCompleted) ready.complete();
  }).toJS;
  final errorListener = ((web.Event event) {
    if (!failed.isCompleted) failed.complete();
  }).toJS;
  video.addEventListener('loadeddata', loadedListener);
  video.addEventListener('error', errorListener);
  web.document.body?.append(video);
  try {
    video.load();
    await Future.any([
      ready.future,
      failed.future.then((_) => throw Exception('The video could not be decoded for its preview image.')),
    ]).timeout(const Duration(seconds: 35));
    final duration = video.duration.isFinite ? video.duration : 0.0;
    final captureAt = duration > 4 ? 2.0 : (duration > 0.5 ? duration * 0.35 : 0.0);
    if (captureAt > 0) {
      final seeked = Completer<void>();
      final seekListener = ((web.Event event) {
        if (!seeked.isCompleted) seeked.complete();
      }).toJS;
      video.addEventListener('seeked', seekListener);
      video.currentTime = captureAt;
      await seeked.future.timeout(const Duration(seconds: 15));
      video.removeEventListener('seeked', seekListener);
    }
    final width = video.videoWidth;
    final height = video.videoHeight;
    if (width == 0 || height == 0) throw Exception('The video has no readable picture frame.');
    const maxWidth = 1280;
    final outputWidth = width > maxWidth ? maxWidth : width;
    final outputHeight = (height * outputWidth / width).round();
    final canvas = web.HTMLCanvasElement()
      ..width = outputWidth
      ..height = outputHeight;
    final context = canvas.getContext('2d') as web.CanvasRenderingContext2D;
    context.drawImage(video, 0, 0, outputWidth.toDouble(), outputHeight.toDouble());
    final dataUrl = canvas.toDataURL('image/jpeg', 0.84.toJS);
    return base64Decode(dataUrl.split(',').last);
  } finally {
    video.pause();
    video.removeEventListener('loadeddata', loadedListener);
    video.removeEventListener('error', errorListener);
    video.remove();
  }
}

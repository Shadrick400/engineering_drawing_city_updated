import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

/// Requests a short-lived, subscription-checked playback URL from the EDC
/// Cloudflare Worker. The R2 bucket itself remains private.
class VideoDeliveryService {
  static const String workerBaseUrl =
      'https://edc-video-delivery.siameshadrick2468.workers.dev';

  Future<Uri> createPlaybackUrl(String videoId) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw Exception('Please sign in again to watch this lesson.');
    }

    final idToken = await user.getIdToken();
    if (idToken == null || idToken.isEmpty) {
      throw Exception('Your sign-in session could not be verified.');
    }

    final endpoint = Uri.parse(
      '$workerBaseUrl/playback/${Uri.encodeComponent(videoId)}',
    );
    final response = await http.post(
      endpoint,
      headers: {
        'Authorization': 'Bearer $idToken',
        'Content-Type': 'application/json',
      },
    );

    Map<String, dynamic> payload = {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) payload = decoded;
    } catch (_) {
      // A non-JSON response is reported below as a generic service error.
    }

    if (response.statusCode != 200) {
      final message = payload['error'] is String
          ? payload['error'] as String
          : 'The video service could not start playback.';
      throw Exception(message);
    }

    final value = payload['playbackUrl'];
    final uri = value is String ? Uri.tryParse(value) : null;
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw Exception('The video service returned an invalid playback address.');
    }
    return uri;
  }
}

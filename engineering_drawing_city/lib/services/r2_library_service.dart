import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

/// Reads the private R2 inventory. The Worker only returns object keys to
/// authenticated EDC administrators; it never exposes public bucket URLs.
class R2LibraryService {
  static const String workerBaseUrl =
      'https://edc-video-delivery.siameshadrick2468.workers.dev';

  Future<void> uploadSubtitle({
    required String videoId,
    required Uint8List bytes,
  }) async {
    if (!RegExp(r'^[A-Za-z0-9_-]{1,150}(String prefix) async {
    if (prefix != 'autocad/' && prefix != 'engineering-drawing/') {
      throw ArgumentError.value(prefix, 'prefix', 'Unsupported EDC video folder');
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw Exception('Sign in with the administrator account first.');
    }
    final idToken = await user.getIdToken();
    if (idToken == null || idToken.isEmpty) {
      throw Exception('Your administrator session could not be verified.');
    }

    final keys = <String>[];
    String? cursor;
    do {
      final query = <String, String>{'prefix': prefix};
      if (cursor != null && cursor.isNotEmpty) query['cursor'] = cursor;
      final endpoint = Uri.parse('$workerBaseUrl/admin/objects')
          .replace(queryParameters: query);
      final response = await http.get(
        endpoint,
        headers: {'Authorization': 'Bearer $idToken'},
      );

      Map<String, dynamic> payload = {};
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) payload = decoded;
      } catch (_) {
        // Report a clear service error below.
      }

      if (response.statusCode != 200) {
        final message = payload['error'] is String
            ? payload['error'] as String
            : 'The Cloudflare video library could not be loaded.';
        throw Exception(message);
      }

      final objects = payload['objects'];
      if (objects is List) {
        for (final item in objects) {
          if (item is Map<String, dynamic> && item['key'] is String) {
            final key = item['key'] as String;
            if (key.startsWith(prefix) && key.toLowerCase().endsWith('.mp4')) {
              keys.add(key);
            }
          }
        }
      }
      cursor = payload['truncated'] == true && payload['cursor'] is String
          ? payload['cursor'] as String
          : null;
    } while (cursor != null);

    return keys.toSet().toList()..sort();
  }
}
).hasMatch(videoId)) {
      throw ArgumentError('Invalid lesson identifier.');
    }
    if (bytes.isEmpty || bytes.length > 1024 * 1024) {
      throw Exception('Subtitle files must be between 1 byte and 1 MB.');
    }
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Sign in with the administrator account first.');
    final idToken = await user.getIdToken();
    if (idToken == null || idToken.isEmpty) throw Exception('Your administrator session could not be verified.');

    final response = await http.put(
      Uri.parse('$workerBaseUrl/admin/subtitles/$videoId'),
      headers: {
        'Authorization': 'Bearer $idToken',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({'contentBase64': base64Encode(bytes)}),
    );
    Map<String, dynamic> payload = {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) payload = decoded;
    } catch (_) {}
    if (response.statusCode != 200) {
      throw Exception(payload['error'] is String ? payload['error'] as String : 'Subtitle upload failed.');
    }
  }

  Future<String> loadSubtitles(String videoId) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Please sign in to load subtitles.');
    final idToken = await user.getIdToken();
    if (idToken == null || idToken.isEmpty) throw Exception('Your sign-in session could not be verified.');
    final response = await http.get(
      Uri.parse('$workerBaseUrl/captions/$videoId'),
      headers: {'Authorization': 'Bearer $idToken'},
    );
    if (response.statusCode == 404) return '';
    if (response.statusCode != 200) {
      throw Exception('Subtitles could not be loaded (${response.statusCode}).');
    }
    return utf8.decode(response.bodyBytes);
  }

  Future<List<String>> listVideoKeys(String prefix) async {
    if (prefix != 'autocad/' && prefix != 'engineering-drawing/') {
      throw ArgumentError.value(prefix, 'prefix', 'Unsupported EDC video folder');
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw Exception('Sign in with the administrator account first.');
    }
    final idToken = await user.getIdToken();
    if (idToken == null || idToken.isEmpty) {
      throw Exception('Your administrator session could not be verified.');
    }

    final keys = <String>[];
    String? cursor;
    do {
      final query = <String, String>{'prefix': prefix};
      if (cursor != null && cursor.isNotEmpty) query['cursor'] = cursor;
      final endpoint = Uri.parse('$workerBaseUrl/admin/objects')
          .replace(queryParameters: query);
      final response = await http.get(
        endpoint,
        headers: {'Authorization': 'Bearer $idToken'},
      );

      Map<String, dynamic> payload = {};
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) payload = decoded;
      } catch (_) {
        // Report a clear service error below.
      }

      if (response.statusCode != 200) {
        final message = payload['error'] is String
            ? payload['error'] as String
            : 'The Cloudflare video library could not be loaded.';
        throw Exception(message);
      }

      final objects = payload['objects'];
      if (objects is List) {
        for (final item in objects) {
          if (item is Map<String, dynamic> && item['key'] is String) {
            final key = item['key'] as String;
            if (key.startsWith(prefix) && key.toLowerCase().endsWith('.mp4')) {
              keys.add(key);
            }
          }
        }
      }
      cursor = payload['truncated'] == true && payload['cursor'] is String
          ? payload['cursor'] as String
          : null;
    } while (cursor != null);

    return keys.toSet().toList()..sort();
  }
}

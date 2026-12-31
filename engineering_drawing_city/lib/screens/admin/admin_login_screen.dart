import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:engineering_drawing_city/models/app_settings_model.dart';
import 'package:engineering_drawing_city/models/payment_model.dart';
import 'package:engineering_drawing_city/models/subscription_model.dart';
import 'package:engineering_drawing_city/models/user_model.dart';
import 'package:engineering_drawing_city/models/video_model.dart';
import 'package:engineering_drawing_city/services/firebase_service.dart';
import 'package:engineering_drawing_city/services/r2_library_service.dart';
import 'package:engineering_drawing_city/services/video_delivery_service.dart';
import 'package:engineering_drawing_city/widgets/r2_thumbnail_image.dart';
import 'package:engineering_drawing_city/services/thumbnail_capture_stub.dart'
    if (dart.library.js_interop) 'package:engineering_drawing_city/services/thumbnail_capture_web.dart';
import 'package:engineering_drawing_city/theme/app_theme.dart';

class AdminLoginScreen extends StatefulWidget {
  static const String routeName = '/admin-login';
  const AdminLoginScreen({super.key});

  @override
  State<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _authService = AuthService();
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleAdminLogin() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final user = await _authService.signInWithEmailPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text.trim(),
      );

      if (!mounted) return;

      if (user.role == 'admin') {
        Navigator.pushReplacementNamed(context, '/admin-dashboard');
      } else {
        setState(() {
          _errorMessage = 'Access denied. This account does not possess administrator credentials.';
          _isLoading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceAll('Exception:', '').trim();
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.darkNavy,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              color: Colors.white,
              elevation: 8,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              child: Padding(
                padding: const EdgeInsets.all(32.0),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 68,
                          height: 68,
                          decoration: const BoxDecoration(
                            color: Color(0xFF1E293B),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.admin_panel_settings,
                            size: 38,
                            color: AppTheme.accentGold,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Administrator Portal',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.darkNavy,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Manage videos, students and subscriptions',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                      ),
                      const SizedBox(height: 24),

                      TextFormField(
                        controller: _emailController,
                        decoration: const InputDecoration(
                          labelText: 'Admin Email',
                          prefixIcon: Icon(Icons.security, color: AppTheme.primaryBlue),
                        ),
                        validator: (value) =>
                            value == null || value.isEmpty ? 'Please enter email' : null,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _passwordController,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Admin Password',
                          prefixIcon: Icon(Icons.lock_outline, color: AppTheme.primaryBlue),
                        ),
                        validator: (value) =>
                            value == null || value.isEmpty ? 'Please enter password' : null,
                      ),

                      if (_errorMessage != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _errorMessage!,
                          style: const TextStyle(color: AppTheme.errorRed, fontSize: 12),
                        ),
                      ],

                      const SizedBox(height: 24),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF1E293B),
                          foregroundColor: AppTheme.accentGold,
                        ),
                        onPressed: _isLoading ? null : _handleAdminLogin,
                        child: _isLoading
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(color: AppTheme.accentGold),
                              )
                            : const Text('Enter Admin Console'),
                      ),
                      const SizedBox(height: 14),
                      TextButton(
                        onPressed: () => Navigator.pushReplacementNamed(context, '/login'),
                        child: const Text('Return to Student Login'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}


class AdminDashboardScreen extends StatefulWidget {
  static const String routeName = '/admin-dashboard';
  const AdminDashboardScreen({super.key});
  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final FirestoreService _db = FirestoreService();
  final AuthService _auth = AuthService();
  final R2LibraryService _r2Library = R2LibraryService();
  final VideoDeliveryService _videoDelivery = VideoDeliveryService();
  bool _isSyncingR2 = false;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 9, vsync: this);
    final user = _auth.currentUser;
    if (user != null && user.role == 'admin') _db.watchSubscription(user.uid);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final admin = _auth.currentUser;
    if (admin == null || admin.role != 'admin') {
      return const Scaffold(body: Center(child: Text('Administrator access is required.')));
    }
    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FB),
      appBar: AppBar(
        backgroundColor: AppTheme.darkNavy,
        foregroundColor: Colors.white,
        title: const Row(children: [
          Icon(Icons.admin_panel_settings, color: AppTheme.accentGold),
          SizedBox(width: 10),
          Text('Engineering Drawing City'),
        ]),
        actions: [
          Center(child: Text(admin.name.isEmpty ? 'Administrator' : admin.name,
            style: const TextStyle(color: Colors.white70, fontSize: 12))),
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await _auth.signOut();
              if (!mounted) return;
              Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false);
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          indicatorColor: AppTheme.accentGold,
          labelColor: AppTheme.accentGold,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(icon: Icon(Icons.dashboard_outlined), text: 'Overview'),
            Tab(icon: Icon(Icons.architecture), text: 'Engineering'),
            Tab(icon: Icon(Icons.computer), text: 'AutoCAD'),
            Tab(icon: Icon(Icons.people_outline), text: 'Students'),
            Tab(icon: Icon(Icons.check_circle_outline), text: 'Paid'),
            Tab(icon: Icon(Icons.hourglass_empty), text: 'Unpaid'),
            Tab(icon: Icon(Icons.workspace_premium_outlined), text: 'Subscriptions'),
            Tab(icon: Icon(Icons.payments_outlined), text: 'Payments'),
            Tab(icon: Icon(Icons.settings_outlined), text: 'Settings'),
          ],
        ),
      ),
      body: TabBarView(controller: _tabs, children: [
        _overview(), _videos('Engineering Drawing'), _videos('AutoCAD'),
        _students(), _paidUsers(), _unpaidUsers(), _subscriptions(), _payments(),
        _AdminSettingsTab(firestore: _db),
      ]),
    );
  }

  Widget _page(Widget child) => SingleChildScrollView(
    padding: const EdgeInsets.all(20),
    child: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1100), child: child,
    )),
  );

  Widget _heading(String title, String subtitle) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(color: AppTheme.darkNavy, fontSize: 21, fontWeight: FontWeight.bold)),
      const SizedBox(height: 5),
      Text(subtitle, style: const TextStyle(color: AppTheme.textMuted, fontSize: 13)),
    ]),
  );

  Widget _chip(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(20)),
    child: Text(text, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.bold)),
  );

  Widget _stat(String label, String value, IconData icon, Color color) => Container(
    width: 220, padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFE6EBF2))),
    child: Row(children: [
      Icon(icon, color: color, size: 30),
      const SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(value, style: const TextStyle(color: AppTheme.darkNavy, fontSize: 23, fontWeight: FontWeight.bold)),
        Text(label, style: const TextStyle(color: AppTheme.textMuted, fontSize: 11)),
      ])),
    ]),
  );

  Widget _overview() => StreamBuilder<List<UserModel>>(
    stream: _db.getAllUsers(),
    builder: (context, us) => StreamBuilder<List<VideoModel>>(
      stream: _db.getVideos(),
      builder: (context, vs) => StreamBuilder<List<PaymentModel>>(
        stream: _db.getAllPayments(),
        builder: (context, ps) => StreamBuilder<List<SubscriptionModel>>(
          stream: _db.getAllSubscriptions(),
          builder: (context, ss) {
            final users = us.data ?? const <UserModel>[];
            final videos = vs.data ?? const <VideoModel>[];
            final payments = ps.data ?? const <PaymentModel>[];
            final subs = ss.data ?? const <SubscriptionModel>[];
            final now = DateTime.now();
            return _page(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _heading('Admin overview', 'Live platform information. No demo accounts or sample lessons.'),
              Wrap(spacing: 12, runSpacing: 12, children: [
                _stat('Registered students', users.where((u) => u.role != 'admin').length.toString(), Icons.people_outline, AppTheme.primaryBlue),
                _stat('Published videos', VideoModel.uniqueByR2ObjectKey(videos.where((v) => v.isPublished && v.r2ObjectKey.trim().isNotEmpty)).length.toString(), Icons.ondemand_video, AppTheme.accentCyan),
                _stat('Active subscriptions', subs.where((s) => s.status == 'active' && s.expiryDate.isAfter(now)).length.toString(), Icons.verified, AppTheme.successGreen),
                _stat('Pending payments', payments.where((p) => p.status == 'pending').length.toString(), Icons.pending_actions, Colors.orange),
              ]),
              const SizedBox(height: 22),
              Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(
                crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Video-only learning platform', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.darkNavy)),
                  const SizedBox(height: 8),
                  const Text('Publish your own lessons under Engineering Drawing or AutoCAD. Books, past papers and demo course content are not part of the platform.',
                    style: TextStyle(color: AppTheme.textMuted, height: 1.4)),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, children: [
                    OutlinedButton.icon(onPressed: () => _tabs.animateTo(1), icon: const Icon(Icons.video_call), label: const Text('Manage videos')),
                    OutlinedButton.icon(onPressed: () => _tabs.animateTo(3), icon: const Icon(Icons.people_outline), label: const Text('Manage students')),
                    OutlinedButton.icon(onPressed: () => _tabs.animateTo(6), icon: const Icon(Icons.workspace_premium), label: const Text('Subscriptions')),
                  ]),
                ],
              ))),
              if (us.hasError || vs.hasError || ps.hasError || ss.hasError)
                const Text('Some live data could not be loaded. Check admin permissions and Firebase connectivity.',
                  style: TextStyle(color: AppTheme.errorRed)),
            ]));
          },
        ),
      ),
    ),
  );

  Widget _videos(String category) => StreamBuilder<List<VideoModel>>(
    stream: _db.getVideos(),
    builder: (context, snapshot) {
      final videos = VideoModel.uniqueByR2ObjectKey(
        (snapshot.data ?? const <VideoModel>[])
            .where((video) =>
                video.category.toLowerCase() == category.toLowerCase() &&
                video.r2ObjectKey.trim().isNotEmpty),
      )..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      return _page(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: _heading('$category videos', 'Cloudflare R2 inventory • ${videos.length} video records in EDC.')),
          ElevatedButton.icon(
            onPressed: _isSyncingR2 ? null : () => _syncR2Videos(category, videos),
            icon: _isSyncingR2
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.sync),
            label: Text(_isSyncingR2 ? 'Syncing…' : 'Sync from Cloudflare'),
          ),
        ]),
        const SizedBox(height: 8),
        const Text(
          'Upload MP4 files manually to the private EDC R2 bucket. Use the matching folder: engineering-drawing/ or autocad/. Then sync here to add new lessons to the student library.',
          style: TextStyle(color: AppTheme.textMuted, height: 1.4),
        ),
        const SizedBox(height: 14),
        if (snapshot.hasError)
          const Text('Could not load video records from Firestore.'),
        if (videos.isEmpty)
          const Card(child: Padding(
            padding: EdgeInsets.all(28),
            child: Center(child: Text('No synced R2 videos in this section yet. Upload MP4 files to Cloudflare, then select Sync from Cloudflare.')),
          ))
        else
          ...videos.map((v) => Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              leading: SizedBox(
                width: 72,
                height: 48,
                child: v.thumbnailUrl.startsWith('r2:thumbnails/')
                    ? R2ThumbnailImage(videoId: v.id, version: v.updatedAt.microsecondsSinceEpoch)
                    : (v.thumbnailUrl.trim().isEmpty
                        ? const ColoredBox(color: AppTheme.darkNavy, child: Icon(Icons.play_circle_fill, color: Colors.white))
                        : Image.network(v.thumbnailUrl, fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const ColoredBox(color: AppTheme.darkNavy, child: Icon(Icons.play_circle_fill, color: Colors.white)))),
              ),
              title: Text(v.title, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                (v.isPublished ? 'Published' : 'Draft') + ' • R2: ' + v.r2ObjectKey,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: PopupMenuButton<String>(
                tooltip: 'Manage lesson',
                onSelected: (action) {
                  if (action == 'edit') _editVideoDetails(v);
                  if (action == 'captions') _uploadSubtitles(v);
                  if (action == 'thumbnail') _generateThumbnail(v);
                  if (action == 'publish') _toggleVideoPublished(v);
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'thumbnail',
                    child: Row(children: [
                      Icon(Icons.image_outlined, size: 20),
                      SizedBox(width: 10),
                      Text('Generate preview thumbnail'),
                    ]),
                  ),
                  const PopupMenuItem(
                    value: 'edit',
                    child: Row(children: [
                      Icon(Icons.edit_outlined, size: 20),
                      SizedBox(width: 10),
                      Text('Edit title and description'),
                    ]),
                  ),
                  PopupMenuItem(
                    value: 'captions',
                    child: Row(children: [
                      const Icon(Icons.closed_caption, size: 20),
                      const SizedBox(width: 10),
                      Text(v.subtitleObjectKey.isEmpty ? 'Upload subtitles (.vtt)' : 'Replace subtitles (.vtt)'),
                    ]),
                  ),
                  PopupMenuItem(
                    value: 'publish',
                    child: Row(children: [
                      Icon(v.isPublished ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 20),
                      const SizedBox(width: 10),
                      Text(v.isPublished ? 'Unpublish lesson' : 'Publish lesson'),
                    ]),
                  ),
                ],
              ),
            ),
          )),
      ]));
    },
  );


  Future<void> _editVideoDetails(VideoModel video) async {
    final titleController = TextEditingController(text: video.title);
    final descriptionController = TextEditingController(text: video.description);
    final formKey = GlobalKey<FormState>();
    Uint8List? selectedThumbnailBytes;
    String? selectedThumbnailName;

    try {
      final saved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: const Text('Edit lesson'),
            content: SizedBox(
              width: 460,
              child: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: titleController,
                        decoration: const InputDecoration(
                          labelText: 'Video title',
                          hintText: 'e.g. Introduction to AutoCAD',
                          border: OutlineInputBorder(),
                        ),
                        maxLength: 100,
                        validator: (value) => value == null || value.trim().isEmpty
                            ? 'Enter a lesson title.'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: descriptionController,
                        decoration: const InputDecoration(
                          labelText: 'Subtitle / description',
                          hintText: 'A short explanation shown below the video title',
                          border: OutlineInputBorder(),
                          alignLabelWithHint: true,
                        ),
                        minLines: 3,
                        maxLines: 5,
                        maxLength: 240,
                      ),
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.image_outlined),
                          label: const Text('Choose thumbnail (JPG/JPEG)'),
                          onPressed: () async {
                            final result = await FilePicker.platform.pickFiles(
                              type: FileType.custom,
                              allowedExtensions: ['jpg', 'jpeg'],
                              withData: true,
                            );
                            if (result == null || result.files.isEmpty) return;
                            final file = result.files.single;
                            final bytes = file.bytes;
                            if (bytes == null || bytes.isEmpty || bytes.length > 2 * 1024 * 1024) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Choose a JPG image no larger than 2 MB.')),
                              );
                              return;
                            }
                            setDialogState(() {
                              selectedThumbnailBytes = bytes;
                              selectedThumbnailName = file.name;
                            });
                          },
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          selectedThumbnailName ?? 'Current thumbnail will be kept unless you choose a new one.',
                          style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                        ),
                      ),
                      if (selectedThumbnailBytes != null) ...[
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.memory(
                            selectedThumbnailBytes!,
                            height: 110,
                            width: double.infinity,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (formKey.currentState?.validate() ?? false) {
                    Navigator.pop(dialogContext, true);
                  }
                },
                child: const Text('Save changes'),
              ),
            ],
          ),
        ),
      );

      if (saved != true) return;
      if (selectedThumbnailBytes != null) {
        await _r2Library.uploadThumbnail(
          videoId: video.id,
          bytes: selectedThumbnailBytes!,
        );
      }
      await _db.updateVideo(VideoModel(
        id: video.id,
        title: titleController.text.trim(),
        description: descriptionController.text.trim(),
        r2ObjectKey: video.r2ObjectKey,
        thumbnailUrl: selectedThumbnailBytes == null
            ? video.thumbnailUrl
            : 'r2:thumbnails/' + video.id + '.jpg',
        subtitleObjectKey: video.subtitleObjectKey,
        courseId: video.courseId,
        category: video.category,
        order: video.order,
        isPublished: video.isPublished,
        createdAt: video.createdAt,
        updatedAt: DateTime.now(),
      ));
      if (mounted) _message('Lesson title, description and thumbnail saved.');
    } catch (e) {
      if (mounted) _message('Could not update lesson: $e');
    } finally {
      titleController.dispose();
      descriptionController.dispose();
    }
  }


  Future<void> _toggleVideoPublished(VideoModel video) async {
    try {
      await _db.updateVideo(VideoModel(
        id: video.id,
        title: video.title,
        description: video.description,
        r2ObjectKey: video.r2ObjectKey,
        thumbnailUrl: video.thumbnailUrl,
        subtitleObjectKey: video.subtitleObjectKey,
        courseId: video.courseId,
        category: video.category,
        order: video.order,
        isPublished: !video.isPublished,
        createdAt: video.createdAt,
        updatedAt: DateTime.now(),
      ));
    } catch (e) {
      _message('Could not update video: $e');
    }
  }


  Future<void> _generateThumbnail(VideoModel video, {bool showMessage = true}) async {
    try {
      if (showMessage) _message('Generating a preview image from "' + video.title + '"…');
      final playbackUrl = await _videoDelivery.createPlaybackUrl(video.id);
      final bytes = await captureVideoThumbnail(playbackUrl);
      await _r2Library.uploadThumbnail(videoId: video.id, bytes: bytes);
      await _db.updateVideo(VideoModel(
        id: video.id,
        title: video.title,
        description: video.description,
        r2ObjectKey: video.r2ObjectKey,
        thumbnailUrl: 'r2:thumbnails/' + video.id + '.jpg',
        subtitleObjectKey: video.subtitleObjectKey,
        courseId: video.courseId,
        category: video.category,
        order: video.order,
        isPublished: video.isPublished,
        createdAt: video.createdAt,
        updatedAt: DateTime.now(),
      ));
      if (mounted && showMessage) _message('Preview thumbnail generated for "' + video.title + '".');
    } catch (e) {
      if (mounted && showMessage) _message('Thumbnail generation failed: ' + e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _uploadSubtitles(VideoModel video) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['vtt'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        _message('Could not read that subtitle file. Please choose the .vtt file again.');
        return;
      }
      if (!file.name.toLowerCase().endsWith('.vtt')) {
        _message('Please select a WebVTT (.vtt) subtitle file.');
        return;
      }
      await _r2Library.uploadSubtitle(videoId: video.id, bytes: bytes);
      await _db.updateVideo(VideoModel(
        id: video.id,
        title: video.title,
        description: video.description,
        r2ObjectKey: video.r2ObjectKey,
        thumbnailUrl: video.thumbnailUrl,
        subtitleObjectKey: 'subtitles/${video.id}.vtt',
        courseId: video.courseId,
        category: video.category,
        order: video.order,
        isPublished: video.isPublished,
        createdAt: video.createdAt,
        updatedAt: DateTime.now(),
      ));
      if (mounted) _message('Subtitles uploaded for "${video.title}".');
    } catch (e) {
      if (mounted) _message('Subtitle upload failed: $e');
    }
  }

  Future<void> _syncR2Videos(String category, List<VideoModel> existingVideos) async {
    setState(() => _isSyncingR2 = true);
    try {
      final prefix = category == 'AutoCAD' ? 'autocad/' : 'engineering-drawing/';
      final keys = await _r2Library.listVideoKeys(prefix);
      // Check the full admin catalogue, not only the currently selected
      // category, and update the set as each key is processed. Repeated syncs
      // therefore cannot create a second Firestore record for one R2 object.
      final existingKeys = _db.getVideosSync()
          .map((video) => video.r2ObjectKey.trim())
          .where((key) => key.isNotEmpty)
          .toSet();
      var added = 0;
      for (final key in keys) {
        if (!existingKeys.add(key.trim())) continue;
        final fileName = key.split('/').last.replaceFirst(RegExp(r'\.mp4$', caseSensitive: false), '');
        final title = fileName
            .replaceAll(RegExp(r'[_-]+'), ' ')
            .split(' ')
            .where((part) => part.isNotEmpty)
            .map((part) => part[0].toUpperCase() + part.substring(1))
            .join(' ');
        final id = 'r2_${base64Url.encode(utf8.encode(key)).replaceAll('=', '')}';
        final now = DateTime.now();
        final syncedVideo = VideoModel(
          id: id,
          title: title.isEmpty ? 'Untitled video' : title,
          description: 'Video lesson uploaded to EDC Cloudflare storage.',
          r2ObjectKey: key,
          thumbnailUrl: '',
          category: category,
          order: 0,
          isPublished: true,
          createdAt: now,
          updatedAt: now,
        );
        await _db.saveVideo(syncedVideo);
        await _generateThumbnail(syncedVideo, showMessage: false);
        added++;
      }
      if (mounted) _message('Cloudflare sync complete: ${keys.length} MP4 files found, $added new lessons added.');
    } catch (e) {
      if (mounted) _message('Cloudflare sync failed: $e');
    } finally {
      if (mounted) setState(() => _isSyncingR2 = false);
    }
  }

  Widget _students() => StreamBuilder<List<UserModel>>(
    stream: _db.getAllUsers(),
    builder: (context, us) {
      final students = (us.data ?? const <UserModel>[]).where((u) => u.role != 'admin').toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return StreamBuilder<List<SubscriptionModel>>(
        stream: _db.getAllSubscriptions(),
        builder: (context, ss) {
          final subs = {for (final s in ss.data ?? const <SubscriptionModel>[]) s.userId: s};
          return _page(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _heading('Student accounts', 'Live student profiles, account status and subscription expiry.'),
            if (us.hasError) const Text('Could not load student profiles. Check admin Firestore permissions.'),
            if (students.isEmpty && !us.hasError)
              const Card(child: Padding(padding: EdgeInsets.all(28), child: Center(child: Text('No student accounts registered yet.'))))
            else
              ...students.map((u) {
                final s = subs[u.uid];
                final active = s != null && s.status == 'active' && s.expiryDate.isAfter(DateTime.now());
                final programme = (u.program ?? '').isEmpty ? 'Programme not provided' : u.program!;
                final year = (u.year ?? '').isEmpty ? 'Year not provided' : u.year!;
                return Card(margin: const EdgeInsets.only(bottom: 10), child: Padding(
                  padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      CircleAvatar(child: Text(u.name.isEmpty ? '?' : u.name.substring(0, 1).toUpperCase())),
                      const SizedBox(width: 12),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(u.name.isEmpty ? 'Unnamed student' : u.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                        Text(u.email, style: const TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                        if ((u.phoneNumber ?? '').isNotEmpty) Text(u.phoneNumber!, style: const TextStyle(fontSize: 12)),
                        Text(programme + ' • ' + year, style: const TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                      ])),
                      _chip(u.isSuspended ? 'SUSPENDED' : 'ACCOUNT ACTIVE',
                        u.isSuspended ? AppTheme.errorRed : AppTheme.successGreen),
                    ]),
                    const Divider(height: 22),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      _chip(active ? 'SUBSCRIPTION ACTIVE' : 'NO ACTIVE SUBSCRIPTION',
                        active ? AppTheme.successGreen : Colors.grey),
                      if (active) _chip('EXPIRES ' + s.expiryDate.toLocal().toString().split(' ').first, AppTheme.primaryBlue),
                      _chip('JOINED ' + (u.createdAt?.toLocal().toString().split(' ').first ?? 'Not recorded'), AppTheme.textMuted),
                    ]),
                    if (u.isSuspended && (u.suspensionReason ?? '').isNotEmpty)
                      Padding(padding: const EdgeInsets.only(top: 8),
                        child: Text('Suspension reason: ' + u.suspensionReason!, style: const TextStyle(color: AppTheme.errorRed, fontSize: 12))),
                    Align(alignment: Alignment.centerRight, child: u.isSuspended
                      ? OutlinedButton.icon(onPressed: () => _reactivate(u), icon: const Icon(Icons.check_circle_outline), label: const Text('Reactivate account'))
                      : OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(foregroundColor: AppTheme.errorRed),
                          onPressed: () => _suspend(u), icon: const Icon(Icons.block_outlined), label: const Text('Suspend account'))),
                  ]),
                ));
              }),
          ]));
        },
      );
    },
  );

  Future<void> _suspend(UserModel user) async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
      title: Text('Suspend ' + user.name + '?'),
      content: TextField(controller: controller, maxLines: 3, decoration: const InputDecoration(labelText: 'Reason for suspension')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: AppTheme.errorRed),
          onPressed: () { if (controller.text.trim().isNotEmpty) Navigator.pop(ctx, controller.text.trim()); },
          child: const Text('Suspend')),
      ],
    ));
    controller.dispose();
    if (reason == null || reason.isEmpty) return;
    try { await _auth.suspendUser(user.uid, reason: reason); _message(user.name + ' suspended.'); }
    catch (e) { _message('Could not suspend account: $e'); }
  }

  Future<void> _reactivate(UserModel user) async {
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Reactivate account?'), content: Text('Restore access for ' + user.name + '?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reactivate')),
      ],
    ));
    if (ok != true) return;
    try { await _auth.reactivateAccount(user.uid); _message(user.name + ' reactivated.'); }
    catch (e) { _message('Could not reactivate account: $e'); }
  }


  /// Shows only transactions confirmed by the trusted Airtel/MTN backend.
  Widget _paidUsers() => StreamBuilder<List<UserModel>>(
    stream: _db.getAllUsers(),
    builder: (context, userSnapshot) {
      final users = {for (final user in userSnapshot.data ?? const <UserModel>[]) user.uid: user};
      return StreamBuilder<List<SubscriptionModel>>(
        stream: _db.getAllSubscriptions(),
        builder: (context, subscriptionSnapshot) {
          final subscriptions = {for (final item in subscriptionSnapshot.data ?? const <SubscriptionModel>[]) item.userId: item};
          return StreamBuilder<List<PaymentModel>>(
            stream: _db.getAllPayments(),
            builder: (context, paymentSnapshot) {
              final payments = (paymentSnapshot.data ?? const <PaymentModel>[])
                  .where((payment) => payment.isProviderVerified).toList()
                ..sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
              return _page(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _heading('Paid students', 'Transactions confirmed by Airtel Money or MTN MoMo. Unverified requests are never counted as paid.'),
                if (paymentSnapshot.hasError || userSnapshot.hasError || subscriptionSnapshot.hasError)
                  const Text('Could not load all payment information. Check Firebase permissions and connectivity.'),
                if (payments.isEmpty)
                  const Card(child: Padding(padding: EdgeInsets.all(28), child: Center(child: Text('No provider-verified payments yet.'))))
                else ...payments.map((payment) {
                  final user = users[payment.userId];
                  final subscription = subscriptions[payment.userId];
                  final active = subscription != null && subscription.status == 'active' && subscription.expiryDate.isAfter(DateTime.now());
                  final name = user?.name.isNotEmpty == true ? user!.name : payment.userId;
                  return Card(margin: const EdgeInsets.only(bottom: 10), child: ListTile(
                    leading: const Icon(Icons.verified, color: AppTheme.successGreen),
                    title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      (user?.email.isNotEmpty == true ? user!.email + '\n' : '') +
                      (payment.provider ?? 'Mobile money') + ' • K' + payment.amount.toStringAsFixed(2) +
                      '\nReference: ' + (payment.providerReference ?? payment.paymentReference) +
                      '\nPaid: ' + payment.submittedAt.toLocal().toString().substring(0, 16) +
                      (subscription == null ? '\nSubscription record not found' :
                        '\nAccess: ' + (active ? 'Active until ' : 'Expired on ') + subscription.expiryDate.toLocal().toString().split(' ').first),
                    ),
                    isThreeLine: true,
                    trailing: _chip('VERIFIED', AppTheme.successGreen),
                  ));
                }),
              ]));
            },
          );
        },
      );
    },
  );

  /// Students without verified paid access are shown here, including free-access users.
  Widget _unpaidUsers() => StreamBuilder<List<UserModel>>(
    stream: _db.getAllUsers(),
    builder: (context, userSnapshot) {
      final students = (userSnapshot.data ?? const <UserModel>[])
          .where((user) => user.role != 'admin').toList();
      return StreamBuilder<List<SubscriptionModel>>(
        stream: _db.getAllSubscriptions(),
        builder: (context, subscriptionSnapshot) {
          final subscriptions = {
            for (final item in subscriptionSnapshot.data ?? const <SubscriptionModel>[]) item.userId: item,
          };
          return StreamBuilder<List<PaymentModel>>(
            stream: _db.getAllPayments(),
            builder: (context, paymentSnapshot) {
              final verifiedPaidUserIds = (paymentSnapshot.data ?? const <PaymentModel>[])
                  .where((payment) => payment.isProviderVerified)
                  .map((payment) => payment.userId).toSet();
              final now = DateTime.now();
              final unpaid = students.where((user) {
                final sub = subscriptions[user.uid];
                final paidActive = sub != null &&
                    sub.source != 'admin_free' &&
                    sub.amount > 0 &&
                    sub.status == 'active' &&
                    sub.expiryDate.isAfter(now) &&
                    verifiedPaidUserIds.contains(user.uid);
                return !paidActive;
              }).toList()
                ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
              return _page(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _heading('Unpaid students', 'Students without an active provider-verified paid subscription. Grant complimentary access for 30 days at no charge.'),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: ElevatedButton.icon(
                      onPressed: () => _activateFreeAccessForEveryone(),
                      icon: const Icon(Icons.card_giftcard),
                      label: const Text('Give all eligible students 1 month free'),
                    ),
                  ),
                ),
                if (userSnapshot.hasError || subscriptionSnapshot.hasError || paymentSnapshot.hasError)
                  const Text('Could not load student, subscription or payment records. Check Firebase permissions and connectivity.'),
                if (unpaid.isEmpty)
                  const Card(child: Padding(padding: EdgeInsets.all(28), child: Center(child: Text('All students currently have verified paid access.'))))
                else
                  ...unpaid.map((user) {
                    final sub = subscriptions[user.uid];
                    final freeActive = sub != null &&
                        sub.source == 'admin_free' &&
                        sub.status == 'active' &&
                        sub.expiryDate.isAfter(now);
                    final anyActive = sub != null &&
                        sub.status == 'active' &&
                        sub.expiryDate.isAfter(now);
                    final expiry = sub?.expiryDate.toLocal().toString().split(' ').first;
                    return Card(margin: const EdgeInsets.only(bottom: 10), child: ListTile(
                      leading: const Icon(Icons.person_outline, color: AppTheme.primaryBlue),
                      title: Text(user.name.isEmpty ? 'Unnamed student' : user.name,
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(user.email +
                        (user.phoneNumber?.isNotEmpty == true ? '\n' + user.phoneNumber! : '') +
                        (freeActive ? '\nComplimentary access active until ' + expiry! :
                          (anyActive ? '\nExisting access active until ' + expiry! :
                            (expiry == null ? '\nNo subscription record' : '\nLast access expired: ' + expiry)))),
                      isThreeLine: true,
                      trailing: user.isSuspended
                        ? _chip('SUSPENDED', AppTheme.errorRed)
                        : (anyActive
                          ? _chip(freeActive ? 'FREE ACTIVE' : 'UNVERIFIED ACCESS', AppTheme.successGreen)
                          : ElevatedButton.icon(
                              onPressed: () => _activateFreeAccess(user),
                              icon: const Icon(Icons.card_giftcard, size: 18),
                              label: const Text('Free 30 days'),
                            )),
                    ));
                  }),
              ]));
            },
          );
        },
      );
    },
  );

  Future<void> _activateFreeAccess(UserModel user) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Grant 30 days of free access?'),
        content: Text('This will activate video access for ' +
          (user.name.isEmpty ? user.email : user.name) +
          ' for 30 days at no charge. No payment will be created or marked as paid.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Activate free access')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final admin = _auth.currentUser;
      await _db.activateFreeSubscription(
        userId: user.uid,
        approvedBy: admin?.name.isNotEmpty == true ? admin!.name : (admin?.uid ?? 'admin'),
      );
      _message('Free 30-day access activated for ' + (user.name.isEmpty ? user.email : user.name) + '.');
    } catch (e) {
      _message('Could not activate free access: ' + e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _activateFreeAccessForEveryone() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Give all eligible students one month free?'),
        content: const Text(
          'Every student without an active subscription will receive immediate access for one calendar month. Existing active paid or free subscriptions will not be shortened or overwritten. Suspended accounts are skipped.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Activate for everyone')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final admin = _auth.currentUser;
      final count = await _db.activateFreeSubscriptionsForAllStudents(
        approvedBy: admin?.name.isNotEmpty == true ? admin!.name : (admin?.uid ?? 'admin'),
      );
      _message('One-month free access activated for $count eligible students.');
    } catch (e) {
      _message('Could not activate free access: ' + e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Widget _subscriptions() => StreamBuilder<List<SubscriptionModel>>(
    stream: _db.getAllSubscriptions(),
    builder: (context, ss) => StreamBuilder<List<UserModel>>(
      stream: _db.getAllUsers(),
      builder: (context, us) {
        final users = {for (final u in us.data ?? const <UserModel>[]) u.uid: u};
        final subs = [...?ss.data]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        final now = DateTime.now();
        return _page(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _heading('Subscriptions', 'Verified access records. Video access ends automatically when the expiry date passes.'),
          if (subs.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(28), child: Center(child: Text('No subscription records found.'))))
          else ...subs.map((s) {
            final active = s.status == 'active' && s.expiryDate.isAfter(now);
            final user = users[s.userId];
            final name = user?.name.isNotEmpty == true ? user!.name : s.userId;
            return Card(margin: const EdgeInsets.only(bottom: 10), child: ListTile(
              leading: Icon(active ? Icons.verified : Icons.history, color: active ? AppTheme.successGreen : Colors.grey),
              title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text((s.source == 'admin_free' ? 'Complimentary • K0.00' : 'K' + s.amount.toStringAsFixed(2)) + ' • ' + s.paymentReference +
                '\nStarted: ' + s.startDate.toLocal().toString().split(' ').first +
                ' • Expires: ' + s.expiryDate.toLocal().toString().split(' ').first),
              isThreeLine: true,
              trailing: _chip(active ? 'ACTIVE' : 'EXPIRED', active ? AppTheme.successGreen : Colors.grey),
            ));
          }),
        ]));
      },
    ),
  );

  Widget _payments() => StreamBuilder<List<UserModel>>(
    stream: _db.getAllUsers(),
    builder: (context, userSnapshot) {
      final users = {
        for (final user in userSnapshot.data ?? const <UserModel>[]) user.uid: user,
      };
      return StreamBuilder<List<PaymentModel>>(
        stream: _db.getAllPayments(),
        builder: (context, snapshot) {
          final payments = snapshot.data ?? const <PaymentModel>[];
          return _page(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _heading('Mobile-money payments', 'Airtel Money and MTN MoMo requests. Successful status is set only after provider verification.'),
            if (snapshot.hasError) const Text('Could not load payment records.'),
            if (payments.isEmpty)
              const Card(child: Padding(
                padding: EdgeInsets.all(28),
                child: Center(child: Text('No mobile-money payment records found.')),
              ))
            else
              ...payments.map((p) {
                final status = p.status.toLowerCase();
                final verified = p.isProviderVerified;
                final color = verified ? AppTheme.successGreen :
                    (status == 'rejected' || status == 'failed' ? AppTheme.errorRed : Colors.orange);
                final provider = (p.provider ?? '').toUpperCase();
                final providerColor = provider == 'AIRTEL'
                    ? const Color(0xFFE60000)
                    : (provider == 'MTN' ? const Color(0xFFFFCC00) : AppTheme.primaryBlue);
                final student = users[p.userId];
                final studentName = student == null || student.name.isEmpty ? p.userId : student.name;
                final studentEmail = student?.email ?? '';
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    leading: Icon(Icons.account_balance_wallet_outlined, color: providerColor),
                    title: Text(
                      studentName + ' • ' + (provider.isEmpty ? 'Mobile money' : provider) +
                          ' • K' + p.amount.toStringAsFixed(2),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      (studentEmail.isEmpty ? '' : studentEmail + '\n') +
                      'Student ID: ' + p.userId +
                      '\nReference: ' + p.paymentReference +
                      (p.providerReference == null ? '' : '\nProvider reference: ' + p.providerReference!) +
                      (p.phoneLast4 == null ? '' : '\nPhone ending: ' + p.phoneLast4!) +
                      '\nSubmitted: ' + p.submittedAt.toLocal().toString().substring(0, 16) +
                      '\nProvider status: ' + (p.providerStatus ?? p.status),
                    ),
                    isThreeLine: true,
                    trailing: _chip(verified ? 'VERIFIED' :
                      ((status == 'approved' || status == 'successful') ? 'UNVERIFIED' : status.toUpperCase()), color),
                  ),
                );
              }),
          ]));
        },
      );
    },
  );

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }
}

class _AdminSettingsTab extends StatefulWidget {
  final FirestoreService firestore;
  const _AdminSettingsTab({required this.firestore});
  @override
  State<_AdminSettingsTab> createState() => _AdminSettingsTabState();
}

class _AdminSettingsTabState extends State<_AdminSettingsTab> {
  final _name = TextEditingController();
  final _welcome = TextEditingController();
  final _contact = TextEditingController();
  final _instructions = TextEditingController();
  bool _aiEnabled = true;
  bool _loaded = false;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose(); _welcome.dispose(); _contact.dispose(); _instructions.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<AppSettingsModel>(
    stream: widget.firestore.watchAppSettings(),
    builder: (context, snapshot) {
      final settings = snapshot.data ?? widget.firestore.getAppSettingsSync();
      if (!_loaded && snapshot.hasData) {
        _name.text = settings.appName;
        _welcome.text = settings.welcomeMessage;
        _contact.text = settings.contactInformation;
        _instructions.text = settings.paymentInstructions;
        _aiEnabled = settings.aiEnabled;
        _loaded = true;
      }
      return SingleChildScrollView(padding: const EdgeInsets.all(20), child: Center(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: Card(
          child: Padding(padding: const EdgeInsets.all(20), child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Platform settings', style: TextStyle(color: AppTheme.darkNavy, fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              const Text('Update real information shown to students. Subscription pricing remains K50 for 30 days to match checkout.',
                style: TextStyle(color: AppTheme.textMuted, height: 1.4)),
              const SizedBox(height: 18),
              TextField(controller: _name, decoration: const InputDecoration(labelText: 'Platform name')),
              const SizedBox(height: 12),
              TextField(controller: _welcome, decoration: const InputDecoration(labelText: 'Welcome message')),
              const SizedBox(height: 12),
              TextField(controller: _contact, decoration: const InputDecoration(labelText: 'Support contact information')),
              const SizedBox(height: 12),
              TextField(controller: _instructions, maxLines: 3, decoration: const InputDecoration(labelText: 'Payment information for students')),
              const SizedBox(height: 12),
              const ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.workspace_premium_outlined, color: AppTheme.primaryBlue),
                title: Text('Student subscription'), subtitle: Text('K50 • 30 days • Airtel Money or MTN MoMo')),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Enable AI Drawing Assistant'),
                value: _aiEnabled, onChanged: (v) => setState(() => _aiEnabled = v)),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: _saving ? null : () async {
                  setState(() => _saving = true);
                  try {
                    await widget.firestore.updateAppSettings(AppSettingsModel(
                      appName: _name.text.trim().isEmpty ? 'Engineering Drawing City' : _name.text.trim(),
                      logo: settings.logo, welcomeMessage: _welcome.text.trim(),
                      subscriptionPrice: 50.0, subscriptionDuration: '30 days',
                      paymentInstructions: _instructions.text.trim(), aiEnabled: _aiEnabled,
                      contactInformation: _contact.text.trim(), maintenanceMode: settings.maintenanceMode,
                    ));
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Platform settings saved.')));
                  } catch (e) {
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save settings: $e')));
                  } finally {
                    if (mounted) setState(() => _saving = false);
                  }
                },
                child: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Save settings'),
              ),
            ],
          )),
        )),
      ));
    },
  );
}

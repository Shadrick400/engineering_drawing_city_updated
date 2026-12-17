import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'package:engineering_drawing_city/models/app_settings_model.dart';
import 'package:engineering_drawing_city/models/payment_model.dart';
import 'package:engineering_drawing_city/models/subscription_model.dart';
import 'package:engineering_drawing_city/models/user_model.dart';
import 'package:engineering_drawing_city/models/video_model.dart';

class AuthService {
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal() {
    _initializeSeedUsers();
  }

  final FirebaseAuth _auth = FirebaseAuth.instance;
  static Future<void>? _googleSignInInitialization;
  static const String _adminEmail = 'engineeringdrawingcity400@gmail.com';
  UserModel? _currentUser;

  final StreamController<UserModel?> _userStreamController =
      StreamController<UserModel?>.broadcast();

  UserModel? get currentUser => _currentUser;
  Stream<UserModel?> get authStateChanges => _userStreamController.stream;
  bool get isLoggedIn => _currentUser != null;
  bool get isAdmin => _currentUser?.role == 'admin';

  final Map<String, UserModel> _usersDb = {};
  void _initializeSeedUsers() {
    // Real student and administrator accounts are loaded only after Firebase
    // Authentication succeeds. No sample or demo accounts are created.
    _currentUser = null;
    _userStreamController.add(null);
  }

  void setCurrentUser(UserModel? user) {
    _currentUser = user;
    if (user != null) {
      _usersDb[user.uid] = user;
      _usersDb[user.email.toLowerCase()] = user;
    }
    _userStreamController.add(_currentUser);
  }

Future<UserModel> signInWithEmailPassword({
  required String email,
  required String password,
}) async {
  final cleanEmail = email.trim().toLowerCase();
  final cleanPassword = password.trim();

  try {
    final credential = await _auth.signInWithEmailAndPassword(
      email: cleanEmail,
      password: cleanPassword,
    );

    final firebaseUser = credential.user;

    if (firebaseUser == null) {
      throw Exception(
        'Unable to sign in. Please try again.',
      );
    }

    final userDocument = await FirebaseFirestore.instance
        .collection('users')
        .doc(firebaseUser.uid)
        .get();

    UserModel user;

    if (!userDocument.exists && cleanEmail == _adminEmail.toLowerCase()) {
      await _auth.signOut();
      throw Exception(
        'Administrator profile is not configured. Set this Firebase user\'s role to admin in the users collection, then sign in again.',
      );
    }

    if (userDocument.exists && userDocument.data() != null) {
      user = UserModel.fromMap(
        firebaseUser.uid,
        userDocument.data()!,
      );
    } else {
      user = UserModel(
        uid: firebaseUser.uid,
        email: firebaseUser.email ?? cleanEmail,
        name: firebaseUser.displayName ??
            cleanEmail.split('@').first,
        role: 'student',
        isSuspended: false,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      await FirebaseFirestore.instance
          .collection('users')
          .doc(firebaseUser.uid)
          .set(user.toMap());
    }

    if (cleanEmail == _adminEmail.toLowerCase() && user.role != 'admin') {
      await _auth.signOut();
      throw Exception(
        'This account is reserved for the administrator. Its Firestore profile must have role set to admin.',
      );
    }

    if (user.isSuspended) {
      final reason =
          user.suspensionReason ?? 'Violation of Terms and Conditions';

      await _auth.signOut();

      throw Exception(
        'ACCOUNT_SUSPENDED: Your account is currently suspended.\n'
        'Reason: $reason\n'
        'Please contact administrator for reactivation.',
      );
    }

    _currentUser = user;
    FirestoreService().watchSubscription(user.uid);

    _usersDb[user.uid] = user;
    _usersDb[cleanEmail] = user;

    _userStreamController.add(_currentUser);

    return user;
  } on FirebaseAuthException catch (e) {
    if (e.code == 'user-not-found') {
      throw Exception(
        'No account found for this email. Please register first.',
      );
    }

    if (e.code == 'wrong-password' ||
        e.code == 'invalid-credential') {
      throw Exception(
        'Incorrect email or password. Please try again.',
      );
    }

    if (e.code == 'invalid-email') {
      throw Exception(
        'Please enter a valid email address.',
      );
    }

    if (e.code == 'user-disabled') {
      throw Exception(
        'This Firebase account has been disabled.',
      );
    }

    if (e.code == 'network-request-failed') {
      throw Exception(
        'Network error. Please check your internet connection and try again.',
      );
    }

    throw Exception(
      e.message ?? 'Unable to sign in. Please try again.',
    );
  }
}


  /// Signs in with Google and creates a student profile on first sign-in.
  /// Google sign-in never grants administrator access.
  Future<UserModel> signInWithGoogle() async {
    try {
      final googleSignIn = GoogleSignIn.instance;
      _googleSignInInitialization ??= googleSignIn.initialize();
      await _googleSignInInitialization;

      final googleAccount = await googleSignIn.authenticate();
      final googleAuthentication = googleAccount.authentication;
      final idToken = googleAuthentication.idToken;

      if (idToken == null || idToken.isEmpty) {
        throw Exception(
          'Google did not return an authentication token. '
          'Please check the Google sign-in setup and try again.',
        );
      }

      final oauthCredential = GoogleAuthProvider.credential(
        idToken: idToken,
      );
      final userCredential = await _auth.signInWithCredential(oauthCredential);
      final firebaseUser = userCredential.user;

      if (firebaseUser == null) {
        throw Exception('Google sign-in could not be completed. Please try again.');
      }

      final usersCollection = FirebaseFirestore.instance.collection('users');
      final userDocument = await usersCollection.doc(firebaseUser.uid).get();

      late final UserModel user;
      if (userDocument.exists && userDocument.data() != null) {
        user = UserModel.fromMap(firebaseUser.uid, userDocument.data()!);

        if (user.role == 'admin') {
          await _auth.signOut();
          await googleSignIn.signOut();
          throw Exception(
            'Google sign-in is available for student accounts only. '
            'Please use the administrator login.',
          );
        }
      } else {
        user = UserModel(
          uid: firebaseUser.uid,
          email: firebaseUser.email ?? '',
          name: (firebaseUser.displayName?.trim().isNotEmpty ?? false)
              ? firebaseUser.displayName!.trim()
              : (firebaseUser.email ?? 'Student').split('@').first,
          role: 'student',
          photoUrl: firebaseUser.photoURL,
          isSuspended: false,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        await usersCollection.doc(firebaseUser.uid).set(user.toMap());
      }

      if (user.isSuspended) {
        await _auth.signOut();
        await googleSignIn.signOut();
        throw Exception(
          'ACCOUNT_SUSPENDED: Your account is currently suspended. '
          '${user.suspensionReason ?? 'Please contact the administrator.'}',
        );
      }

      _currentUser = user;
      FirestoreService().watchSubscription(user.uid);
      _usersDb[user.uid] = user;
      _usersDb[user.email.toLowerCase()] = user;
      _userStreamController.add(_currentUser);
      return user;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'account-exists-with-different-credential') {
        throw Exception(
          'An account already exists with this email using another sign-in method. '
          'Please sign in with your email and password.',
        );
      }
      if (e.code == 'network-request-failed') {
        throw Exception(
          'Network error. Please check your internet connection and try again.',
        );
      }
      throw Exception(e.message ?? 'Google sign-in failed. Please try again.');
    } catch (e) {
      final message = e.toString();
      if (message.toLowerCase().contains('cancel')) {
        throw Exception('Google sign-in was cancelled.');
      }
      if (message.startsWith('Exception:')) rethrow;
      throw Exception('Google sign-in failed. Please try again.');
    }
  }

  /// Send Firebase's real password reset email.
Future<void> sendPasswordResetEmail(String email) async {
  final cleanEmail = email.trim().toLowerCase();

  if (cleanEmail.isEmpty) {
    throw Exception('Please enter your email address.');
  }

  try {
    await _auth.sendPasswordResetEmail(
      email: cleanEmail,
    );
  } on FirebaseAuthException catch (e) {
    switch (e.code) {
      case 'invalid-email':
        throw Exception('Please enter a valid email address.');

      case 'user-not-found':
        throw Exception(
          'No account was found with this email address.',
        );

      default:
        throw Exception(
          e.message ?? 'Unable to send the password reset email.',
        );
    }
  }
}

  Future<UserModel> registerWithEmailPassword({
  required String email,
  required String password,
  required String name,
  String? year,
  String? program,
  String? institution,
  String? phoneNumber,
}) async {
  final cleanEmail = email.trim().toLowerCase();
  final cleanName = name.trim();
  final cleanPassword = password.trim();

  if (cleanEmail == _adminEmail.toLowerCase()) {
    throw Exception('This email is reserved for the administrator.');
  }

  UserCredential? credential;

  try {
    // ============================================================
    // 1. CREATE ACCOUNT IN FIREBASE AUTHENTICATION
    // ============================================================
    credential = await _auth.createUserWithEmailAndPassword(
      email: cleanEmail,
      password: cleanPassword,
    );

    final firebaseUser = credential.user;

    if (firebaseUser == null) {
      throw Exception(
        'Firebase could not create the account. Please try again.',
      );
    }

    // ============================================================
    // 2. CREATE THE USER PROFILE
    // ============================================================
    final userModel = UserModel(
      uid: firebaseUser.uid,
      email: cleanEmail,
      name: cleanName,
      role: 'student',
      year: year,
      program: program,
      institution: institution,
      phoneNumber: phoneNumber,
      isSuspended: false,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    // ============================================================
    // 3. SAVE USER PROFILE TO FIRESTORE
    // ============================================================
    await FirebaseFirestore.instance
    .collection('users')
    .doc(firebaseUser.uid)
    .set(userModel.toMap());

    // ============================================================
    // 4. UPDATE CURRENT APP USER
    // ============================================================
    _currentUser = userModel;

    // Keep the local cache updated.
    _usersDb[userModel.uid] = userModel;
    _usersDb[cleanEmail] = userModel;


    // Notify the rest of the application.
    _userStreamController.add(_currentUser);

    return userModel;
  } on FirebaseAuthException catch (e) {
    // ============================================================
    // FIREBASE AUTHENTICATION ERRORS
    // ============================================================

    if (e.code == 'email-already-in-use') {
      throw Exception(
        'An account already exists with this email. Please sign in.',
      );
    }

    if (e.code == 'weak-password') {
      throw Exception(
        'The password is too weak. Please use a stronger password.',
      );
    }

    if (e.code == 'invalid-email') {
      throw Exception(
        'Please enter a valid email address.',
      );
    }

    if (e.code == 'operation-not-allowed') {
      throw Exception(
        'Email and password registration is not enabled in Firebase.',
      );
    }

    if (e.code == 'network-request-failed') {
      throw Exception(
        'Network error. Please check your internet connection and try again.',
      );
    }

    throw Exception(
      e.message ?? 'Unable to create your account. Please try again.',
    );
  } catch (e) {
    // ============================================================
    // FIRESTORE ERROR / OTHER ERROR
    // ============================================================

    // Firebase Authentication may have successfully created the
    // account while Firestore failed to save the profile.
    //
    // Remove the Firebase account so we don't leave an incomplete
    // account behind.
    if (credential?.user != null) {
      try {
        await credential!.user!.delete();
      } catch (_) {
        // Ignore cleanup failure.
      }
    }

    debugPrint('Registration error: $e');

    throw Exception(
      'Account creation failed. Please check your internet connection and try again.',
    );
  }
}
        

  /// Reactivate a real Firestore account (admin action).
  Future<void> reactivateAccount(String uid) async {
    final reference = FirebaseFirestore.instance.collection('users').doc(uid);
    final document = await reference.get();
    if (!document.exists || document.data() == null) {
      throw Exception('Student account not found.');
    }
    final user = UserModel.fromMap(uid, document.data()!);
    final reactivated = user.copyWith(
      isSuspended: false,
      clearSuspensionReason: true,
      updatedAt: DateTime.now(),
    );
    await reference.set(reactivated.toMap());
    _usersDb[uid] = reactivated;
    _usersDb[reactivated.email.toLowerCase()] = reactivated;
    if (_currentUser?.uid == uid) _currentUser = reactivated;
    _userStreamController.add(_currentUser);
  }

  /// Activate suspended user (alias for reactivateAccount).
  Future<void> activateUser(String uid) => reactivateAccount(uid);

  /// Persist suspension state and reason to the real student profile.
  Future<void> suspendUser(String uid, {required String reason}) async {
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) throw Exception('A suspension reason is required.');
    final reference = FirebaseFirestore.instance.collection('users').doc(uid);
    final document = await reference.get();
    if (!document.exists || document.data() == null) {
      throw Exception('Student account not found.');
    }
    final user = UserModel.fromMap(uid, document.data()!);
    final suspended = user.copyWith(
      isSuspended: true,
      suspensionReason: cleanReason,
      suspendedAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    await reference.set(suspended.toMap());
    _usersDb[uid] = suspended;
    _usersDb[suspended.email.toLowerCase()] = suspended;
    if (_currentUser?.uid == uid) _currentUser = suspended;
    _userStreamController.add(_currentUser);
  }

  Future<void> signOut() async {
    final signedOutUserId = _currentUser?.uid;
    try {
      await _auth.signOut();
    } catch (_) {}
    FirestoreService().clearPremiumContentForSignOut(signedOutUserId);
    _currentUser = null;
    _userStreamController.add(null);
  }

  Future<void> sendPasswordReset({required String email}) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } catch (_) {}
  }

  /// Get all users (for admin)
  List<UserModel> getAllUsers() {
    final seen = <String>{};
    return _usersDb.values.where((u) {
      if (seen.contains(u.uid)) return false;
      seen.add(u.uid);
      return true;
    }).toList();
  }
}

class FirestoreService {
  static final FirestoreService _instance = FirestoreService._internal();
  factory FirestoreService() => _instance;
  FirestoreService._internal() {
    _initializeSeedData();
  }

  final FirebaseFirestore _db = FirebaseFirestore.instance;

  // In-memory data store with reactive StreamControllers
  final Map<String, VideoModel> _videos = {};
  final Map<String, SubscriptionModel> _subscriptions = {};
  final Map<String, PaymentModel> _payments = {};
  final Map<String, StreamSubscription<QuerySnapshot<Map<String, dynamic>>>> _subscriptionWatchers = {};
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _videosContentSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _appSettingsSubscription;
  String? _premiumContentUserId;
  Timer? _subscriptionExpiryTimer;
  bool _legacySubscriptionMigrationStarted = false;
  final Map<String, UserModel> _users = {};
  final Set<String> _remoteVideoIds = {};
  late AppSettingsModel _appSettings;

  final StreamController<List<VideoModel>> _videosController =
      StreamController<List<VideoModel>>.broadcast();
  final StreamController<List<SubscriptionModel>> _subscriptionsController =
      StreamController<List<SubscriptionModel>>.broadcast();
  final StreamController<List<PaymentModel>> _paymentsController =
      StreamController<List<PaymentModel>>.broadcast();

  void _listenToAppSettings() {
    if (_appSettingsSubscription != null) return;
    _appSettingsSubscription =
        _db.collection('app_settings').doc('current').snapshots().listen((doc) {
      if (doc.exists && doc.data() != null) {
        _appSettings = AppSettingsModel.fromMap(doc.data()!);
      }
    }, onError: (_) {
      _appSettingsSubscription = null;
    });
  }

  void _refreshPremiumContentAccess(String userId) {
    final user = AuthService().currentUser;
    if (user == null || user.uid != userId) return;
    if (user.role == 'admin') {
      _subscriptionExpiryTimer?.cancel();
      _listenToPremiumContent(userId);
    } else if (hasActiveSubscription(userId)) {
      _listenToPremiumContent(userId);
      _scheduleSubscriptionExpiry(userId);
    } else if (_premiumContentUserId == userId) {
      _stopPremiumContentListeners();
    }
  }

  void _scheduleSubscriptionExpiry(String userId) {
    _subscriptionExpiryTimer?.cancel();
    final subscription = _subscriptions[userId];
    if (subscription == null) return;
    final remaining = subscription.expiryDate.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      _stopPremiumContentListeners();
      return;
    }
    _subscriptionExpiryTimer = Timer(remaining, () {
      if (AuthService().currentUser?.uid == userId &&
          !hasActiveSubscription(userId)) {
        _stopPremiumContentListeners();
      }
    });
  }

  void _listenToPremiumContent(String userId) {
    final user = AuthService().currentUser;
    if (user == null || user.uid != userId) return;
    if (user.role != 'admin' && !hasActiveSubscription(userId)) return;
    if (_premiumContentUserId == userId && _videosContentSubscription != null) return;

    _stopPremiumContentListeners();
    _premiumContentUserId = userId;

    _videosContentSubscription = _db.collection('videos').snapshots().listen((snapshot) {
      final ids = snapshot.docs.map((doc) => doc.id).toSet();
      _videos.removeWhere((id, _) => _remoteVideoIds.contains(id) && !ids.contains(id));
      _remoteVideoIds
        ..clear()
        ..addAll(ids);
      for (final doc in snapshot.docs) {
        _videos[doc.id] = VideoModel.fromMap(doc.id, doc.data());
      }
      _videosController.add(getVideosSync());
    }, onError: (_) => _stopPremiumContentListeners());


  }

  void _stopPremiumContentListeners() {
    _subscriptionExpiryTimer?.cancel();
    _subscriptionExpiryTimer = null;
    _videosContentSubscription?.cancel();
    _videosContentSubscription = null;
    _premiumContentUserId = null;

    _videos.removeWhere((id, _) => _remoteVideoIds.contains(id));
    _remoteVideoIds.clear();
    _videosController.add(getVideosSync());
  }

  void clearPremiumContentForSignOut(String? userId) {
    _stopPremiumContentListeners();
    _appSettingsSubscription?.cancel();
    _appSettingsSubscription = null;
    if (userId != null) {
      _subscriptionWatchers.remove(userId)?.cancel();
      _subscriptions.remove(userId);
      _subscriptionsController.add(_subscriptions.values.toList());
    }
  }

  void _initializeSeedData() {
    // Start with clean catalogue data. Administrators add the platform's
    // real videos and descriptions from the admin console.
    _appSettings = AppSettingsModel(
      appName: 'Engineering Drawing City',
      logo: 'assets/images/logo.png',
      welcomeMessage: 'Learn Engineering Drawing and AutoCAD through video lessons.',
      subscriptionPrice: 50.0,
      subscriptionDuration: '30 days',
      paymentInstructions: 'K50 provides 30 days of access to the video library.',
      aiEnabled: true,
      contactInformation: 'Contact the administrator for support.',
      maintenanceMode: false,
    );
  }

  // ================= USERS =================
  Future<void> saveUser(UserModel user) async {
    await _db.collection('users').doc(user.uid).set(user.toMap());
    _users[user.uid] = user;
  }

  /// Live student directory. Firestore rules restrict this collection query to admins.
  Stream<List<UserModel>> getAllUsers() {
    return _db.collection('users').snapshots().map((snapshot) {
      final users = snapshot.docs
          .map((doc) => UserModel.fromMap(doc.id, doc.data()))
          .toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _users
        ..clear()
        ..addEntries(users.map((user) => MapEntry(user.uid, user)));
      return users;
    });
  }

  Stream<UserModel?> getUser(String uid) {
    if (_users.containsKey(uid)) {
      return Stream.value(_users[uid]);
    }
    final user = AuthService().currentUser;
    if (user != null && user.uid == uid) {
      return Stream.value(user);
    }
    return Stream.value(null);
  }

  // ================= VIDEOS =================
  Future<void> saveVideo(VideoModel video) async {
    await _db.collection('videos').doc(video.id).set(video.toMap());
    _videos[video.id] = video;
    _videosController.add(_videos.values.toList()..sort((a, b) => a.order.compareTo(b.order)));
  }

  Stream<List<VideoModel>> getVideos() {
    final list = getVideosSync();
    return _videosController.stream.asBroadcastStream(
      onListen: (sub) {
        _videosController.add(list);
      },
    );
  }

  List<VideoModel> getVideosSync() {
    final user = AuthService().currentUser;
    if (user == null ||
        (user.role != 'admin' && !hasActiveSubscription(user.uid))) {
      return [];
    }
    return _videos.values.toList()
      ..sort((a, b) {
        final titleOrder = a.title.toLowerCase().compareTo(b.title.toLowerCase());
        if (titleOrder != 0) return titleOrder;
        return a.description.toLowerCase().compareTo(b.description.toLowerCase());
      });
  }

  Future<VideoModel?> getVideo(String videoId) async {
    final videos = getVideosSync();
    for (final video in videos) {
      if (video.id == videoId) return video;
    }
    return null;
  }

  Future<void> updateVideo(VideoModel video) async {
    await _db.collection('videos').doc(video.id).update(video.toMap());
    _videos[video.id] = video;
    _videosController.add(getVideosSync());
  }

  Future<void> deleteVideo(String videoId) async {
    await _db.collection('videos').doc(videoId).delete();
    _videos.remove(videoId);
    _videosController.add(getVideosSync());
  }

  // ================= SUBSCRIPTIONS =================
  Future<void> saveSubscription(SubscriptionModel subscription) async {
    await _db
        .collection('subscriptions')
        .doc(subscription.userId)
        .set(subscription.toMap());
    _subscriptions[subscription.userId] = subscription;
    _subscriptionsController.add(_subscriptions.values.toList());
  }

  Future<void> _migrateLegacySubscriptionDates() async {
    final snapshot = await _db.collection('subscriptions').get();
    for (final document in snapshot.docs) {
      final data = document.data();
      final updates = <String, dynamic>{};
      for (final field in ['startDate', 'expiryDate', 'createdAt']) {
        final value = data[field];
        if (value is String) {
          final parsed = DateTime.tryParse(value);
          if (parsed != null) {
            updates[field] = Timestamp.fromDate(parsed);
          }
        }
      }
      if (updates.isNotEmpty) {
        await document.reference.update(updates);
      }
    }
  }

  void watchSubscription(String userId) {
    _listenToAppSettings();
    if (AuthService().currentUser?.role == 'admin' &&
        !_legacySubscriptionMigrationStarted) {
      _legacySubscriptionMigrationStarted = true;
      unawaited(_migrateLegacySubscriptionDates().catchError((_) {}));
    }
    if (_subscriptionWatchers.containsKey(userId)) {
      _refreshPremiumContentAccess(userId);
      return;
    }
    _subscriptionWatchers[userId] = _db
        .collection('subscriptions')
        .where('userId', isEqualTo: userId)
        .snapshots()
        .listen((snapshot) {
      if (snapshot.docs.isEmpty) {
        _subscriptions.remove(userId);
      } else {
        final doc = snapshot.docs.first;
        _subscriptions[userId] = SubscriptionModel.fromMap(doc.id, doc.data());
      }
      _subscriptionsController.add(_subscriptions.values.toList());
      _refreshPremiumContentAccess(userId);
    }, onError: (_) {});
  }

  Stream<SubscriptionModel?> getSubscription(String userId) {
    return _db
        .collection('subscriptions')
        .where('userId', isEqualTo: userId)
        .snapshots()
        .map((snapshot) {
      if (snapshot.docs.isEmpty) {
        _subscriptions.remove(userId);
        _subscriptionsController.add(_subscriptions.values.toList());
        return null;
      }
      final doc = snapshot.docs.first;
      final subscription = SubscriptionModel.fromMap(doc.id, doc.data());
      _subscriptions[userId] = subscription;
      _subscriptionsController.add(_subscriptions.values.toList());
      return subscription;
    });
  }

  SubscriptionModel? getSubscriptionSync(String userId) {
    return _subscriptions[userId];
  }

  Stream<List<SubscriptionModel>> getAllSubscriptions() {
    return _db.collection('subscriptions').snapshots().map((snapshot) {
      _subscriptions
        ..clear()
        ..addEntries(snapshot.docs.map((doc) {
          final subscription = SubscriptionModel.fromMap(doc.id, doc.data());
          return MapEntry(subscription.userId, subscription);
        }));
      return _subscriptions.values.toList();
    });
  }

  bool hasActiveSubscription(String userId) {
    // Administrators have complimentary access to every premium feature.
    final user = AuthService().currentUser;
    if (user?.uid == userId && user?.role == 'admin') {
      return true;
    }
    final sub = _subscriptions[userId];
    return sub != null &&
        sub.status == 'active' &&
        sub.expiryDate.isAfter(DateTime.now());
  }

  // Activate 30 days subscription for user
  Future<SubscriptionModel> activateSubscription({
    required String userId,
    required String paymentReference,
    double amount = 50.0,
    String approvedBy = 'admin',
  }) async {
    final sub = SubscriptionModel(
      id: userId,
      userId: userId,
      status: 'active',
      startDate: DateTime.now(),
      expiryDate: DateTime.now().add(const Duration(days: 30)),
      amount: amount,
      paymentReference: paymentReference,
      approvedBy: approvedBy,
      createdAt: DateTime.now(),
    );
    await saveSubscription(sub);
    return sub;
  }


  /// Grants complimentary 30-day access without creating a payment record.
  Future<SubscriptionModel> activateFreeSubscription({
    required String userId,
    required String approvedBy,
  }) async {
    final admin = AuthService().currentUser;
    if (admin == null || admin.role != 'admin') {
      throw Exception('Administrator access is required.');
    }
    final userDocument = await _db.collection('users').doc(userId).get();
    if (!userDocument.exists || userDocument.data()?['role'] == 'admin') {
      throw Exception('Select a valid student account.');
    }

    final now = DateTime.now();
    final reference = _db.collection('subscriptions').doc(userId);
    late SubscriptionModel subscription;
    await _db.runTransaction((transaction) async {
      final existingDocument = await transaction.get(reference);
      if (existingDocument.exists) {
        final existing = SubscriptionModel.fromMap(
          existingDocument.id, existingDocument.data() ?? <String, dynamic>{},
        );
        if (existing.status == 'active' && existing.expiryDate.isAfter(now)) {
          throw Exception('This student already has active access.');
        }
      }
      subscription = SubscriptionModel(
        id: userId,
        userId: userId,
        status: 'active',
        startDate: now,
        expiryDate: now.add(const Duration(days: 30)),
        amount: 0,
        paymentReference: 'FREE-ADMIN-${now.microsecondsSinceEpoch}',
        source: 'admin_free',
        approvedBy: approvedBy,
        createdAt: now,
      );
      transaction.set(reference, subscription.toMap());
    });
    _subscriptions[userId] = subscription;
    _subscriptionsController.add(_subscriptions.values.toList());
    return subscription;
  }

  // ================= PAYMENTS =================
  // Payment references remain pending until a trusted administrator or
  // verified payment provider confirms the transaction.
  Future<void> savePayment(PaymentModel payment) async {
    final pending = PaymentModel(
      id: payment.id,
      userId: payment.userId,
      amount: payment.amount,
      paymentReference: payment.paymentReference,
      proofUrl: payment.proofUrl,
      status: 'pending',
      submittedAt: payment.submittedAt,
      provider: payment.provider,
      providerReference: payment.providerReference,
      phoneLast4: payment.phoneLast4,
      requestId: payment.requestId,
      providerStatus: payment.providerStatus,
      paymentMethod: payment.paymentMethod,
    );
    await _db.collection('payments').doc(pending.id).set(pending.toMap());
    _payments[pending.id] = pending;
    _paymentsController.add(_payments.values.toList());
  }

  Stream<List<PaymentModel>> getPaymentsByUser(String userId) {
    return _db
        .collection('payments')
        .where('userId', isEqualTo: userId)
        .snapshots()
        .map((snapshot) {
      final payments = snapshot.docs
          .map((doc) => PaymentModel.fromMap(doc.id, doc.data()))
          .toList()
        ..sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
      for (final payment in payments) {
        _payments[payment.id] = payment;
      }
      return payments;
    });
  }

  Stream<List<PaymentModel>> getAllPayments() {
    return _db.collection('payments').snapshots().map((snapshot) {
      final payments = snapshot.docs
          .map((doc) => PaymentModel.fromMap(doc.id, doc.data()))
          .toList()
        ..sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
      _payments
        ..clear()
        ..addEntries(payments.map((payment) => MapEntry(payment.id, payment)));
      _paymentsController.add(payments);
      return payments;
    });
  }

  List<PaymentModel> getAllPaymentsSync() {
    return _payments.values.toList()
      ..sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
  }

  @Deprecated('Payments must be approved by the trusted provider backend.')
  Future<void> approvePayment(String paymentId, {String approvedBy = 'admin'}) async {
    throw Exception(
      'Administrators cannot manually approve payments. Access is activated only after provider verification.',
    );
  }

  Future<void> rejectPayment(String paymentId, {String rejectedBy = 'admin'}) async {
    final document = await _db.collection('payments').doc(paymentId).get();
    if (!document.exists || document.data() == null) {
      throw Exception('Payment record not found.');
    }

    final payment = PaymentModel.fromMap(document.id, document.data()!);
    if (payment.status != 'pending') {
      throw Exception('This payment has already been reviewed.');
    }

    final updated = PaymentModel(
      id: payment.id,
      userId: payment.userId,
      amount: payment.amount,
      paymentReference: payment.paymentReference,
      proofUrl: payment.proofUrl,
      status: 'rejected',
      submittedAt: payment.submittedAt,
      reviewedAt: DateTime.now(),
      reviewedBy: rejectedBy,
      provider: payment.provider,
      providerReference: payment.providerReference,
      phoneLast4: payment.phoneLast4,
      requestId: payment.requestId,
      providerStatus: payment.providerStatus,
      paymentMethod: payment.paymentMethod,
    );

    await _db.collection('payments').doc(paymentId).set(updated.toMap());
    _payments[paymentId] = updated;
    _paymentsController.add(_payments.values.toList());
  }

  // ================= APP SETTINGS =================
  Future<AppSettingsModel> getAppSettings() async {
    return _appSettings;
  }

  AppSettingsModel getAppSettingsSync() {
    return _appSettings;
  }

  /// Live app settings for the administrator console.
  Stream<AppSettingsModel> watchAppSettings() {
    return _db.collection('app_settings').doc('current').snapshots().map((document) {
      if (document.exists && document.data() != null) {
        _appSettings = AppSettingsModel.fromMap(document.data()!);
      }
      return _appSettings;
    });
  }

  Future<void> updateAppSettings(AppSettingsModel settings) async {
    await _db.collection('app_settings').doc('current').set(settings.toMap());
    _appSettings = settings;
  }
}

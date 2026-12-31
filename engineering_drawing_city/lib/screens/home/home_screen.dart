import 'dart:async';
import 'package:flutter/material.dart';

import 'package:engineering_drawing_city/services/firebase_service.dart';
import 'package:engineering_drawing_city/theme/app_theme.dart';

class HomeScreen extends StatefulWidget {
  static const String routeName = '/home';
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final FirestoreService _firestoreService = FirestoreService();
  final AuthService _authService = AuthService();
  int _currentIndex = 0;
  StreamSubscription? _subscriptionUpdates;
  Timer? _subscriptionExpiryTimer;

  @override
  void initState() {
    super.initState();
    final user = _authService.currentUser;
    if (user != null && user.role != 'admin') {
      _subscriptionUpdates = _firestoreService.getSubscription(user.uid).listen((subscription) {
        _subscriptionExpiryTimer?.cancel();
        if (subscription != null) {
          final remaining = subscription.expiryDate.difference(DateTime.now());
          if (remaining > Duration.zero) {
            _subscriptionExpiryTimer = Timer(remaining, () {
              if (mounted) setState(() {});
            });
          }
        }
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _subscriptionUpdates?.cancel();
    _subscriptionExpiryTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = _authService.currentUser;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FB),
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: AppTheme.accentCyan.withOpacity(0.2),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.architecture, color: AppTheme.accentCyan, size: 22),
            ),
            const SizedBox(width: 10),
            const Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Engineering Drawing City',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    'Technical Drafting Portal',
                    style: TextStyle(fontSize: 11, color: AppTheme.accentCyan),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (_authService.isAdmin)
            Padding(
              padding: const EdgeInsets.only(right: 8.0),
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  backgroundColor: AppTheme.accentGold.withOpacity(0.2),
                  foregroundColor: AppTheme.accentGold,
                ),
                icon: const Icon(Icons.admin_panel_settings, size: 18),
                label: const Text('Admin Panel', style: TextStyle(fontSize: 12)),
                onPressed: () => Navigator.pushNamed(context, '/admin-dashboard'),
              ),
            ),
          IconButton(
            tooltip: 'My Profile',
            icon: CircleAvatar(
              radius: 16,
              backgroundColor: AppTheme.accentCyan,
              child: Text(
                (user?.name.isNotEmpty == true ? user!.name[0] : 'S').toUpperCase(),
                style: const TextStyle(
                  color: AppTheme.darkNavy,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ),
            onPressed: () => Navigator.pushNamed(context, '/profile'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (index) {
          if (index == 1) {
            Navigator.pushNamed(context, '/courses');
          } else if (index == 2) {
            Navigator.pushNamed(context, '/ai-assistant');
          } else if (index == 3) {
            Navigator.pushNamed(context, '/profile');
          } else {
            setState(() => _currentIndex = index);
          }
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home, color: AppTheme.primaryBlue),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.video_library_outlined),
            selectedIcon: Icon(Icons.video_library, color: AppTheme.primaryBlue),
            label: 'Videos',
          ),
          NavigationDestination(
            icon: Icon(Icons.psychology_outlined),
            selectedIcon: Icon(Icons.psychology, color: AppTheme.primaryBlue),
            label: 'AI Tutor',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person, color: AppTheme.primaryBlue),
            label: 'Profile',
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildMarketingHero(),
                const SizedBox(height: 22),
                _buildLearningBenefits(),
                const SizedBox(height: 22),
                _buildSubscriptionCallout(),
                const SizedBox(height: 22),
                _buildAITutorCallout(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMarketingHero() {
    final user = _authService.currentUser;
    final isSubscribed = user?.role == 'admin' ||
        (user != null && _firestoreService.hasActiveSubscription(user.uid));
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF07152E), Color(0xFF123B72), Color(0xFF087E9A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(color: Color(0x26071935), blurRadius: 24, offset: Offset(0, 12)),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -16,
            top: -18,
            child: Icon(Icons.architecture, size: 170, color: Colors.white.withOpacity(0.06)),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: Colors.white24),
                ),
                child: const Text(
                  'ENGINEERING DRAWING • AUTOCAD • PRACTICAL LEARNING',
                  style: TextStyle(color: Color(0xFF9DECF5), fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.8),
                ),
              ),
              const SizedBox(height: 22),
              const Text(
                'Turn technical\nideas into skills.',
                style: TextStyle(color: Colors.white, fontSize: 34, height: 1.08, fontWeight: FontWeight.w900, letterSpacing: -0.7),
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 580),
                child: const Text(
                  'Learn engineering drawing and AutoCAD through focused video lessons built to help you understand the process, develop confidence and improve your practical skills.',
                  style: TextStyle(color: Color(0xFFDCEAF8), fontSize: 15, height: 1.55),
                ),
              ),
              const SizedBox(height: 22),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFFFD166),
                      foregroundColor: const Color(0xFF10213D),
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
                    ),
                    onPressed: () => Navigator.pushNamed(context, '/courses'),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Explore video lessons', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white70),
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
                    ),
                    onPressed: () => Navigator.pushNamed(context, '/profile'),
                    icon: Icon(isSubscribed ? Icons.verified_rounded : Icons.workspace_premium_outlined),
                    label: Text(isSubscribed ? 'View your account' : 'Unlock full access'),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 18,
                runSpacing: 10,
                children: const [
                  _HeroPoint(icon: Icons.ondemand_video, label: 'Video-based lessons'),
                  _HeroPoint(icon: Icons.draw_outlined, label: 'Engineering drawing'),
                  _HeroPoint(icon: Icons.computer, label: 'AutoCAD learning'),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLearningBenefits() {
    const items = [
      (Icons.view_in_ar_outlined, 'Understand the drawing', 'Follow visual explanations of technical drawing concepts and methods.'),
      (Icons.design_services_outlined, 'Build CAD confidence', 'Develop your AutoCAD knowledge through dedicated video lessons.'),
      (Icons.play_circle_outline, 'Learn at your pace', 'Revisit lessons and move through the library when it suits you.'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('A clearer way to learn', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: AppTheme.darkNavy)),
        const SizedBox(height: 6),
        const Text('Focused learning. Practical explanations. Skills you can keep building.', style: TextStyle(color: AppTheme.textMuted, height: 1.4)),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 720;
            final cardWidth = wide ? (constraints.maxWidth - 24) / 3 : constraints.maxWidth;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: items.map((item) => SizedBox(
                width: cardWidth,
                child: Card(
                  elevation: 0,
                  color: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0xFFE3EAF2))),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(11),
                          decoration: BoxDecoration(color: AppTheme.accentCyan.withOpacity(0.13), borderRadius: BorderRadius.circular(12)),
                          child: Icon(item.$1, color: AppTheme.primaryBlue, size: 25),
                        ),
                        const SizedBox(height: 14),
                        Text(item.$2, style: const TextStyle(fontWeight: FontWeight.w800, color: AppTheme.darkNavy, fontSize: 15)),
                        const SizedBox(height: 6),
                        Text(item.$3, style: const TextStyle(color: AppTheme.textMuted, fontSize: 13, height: 1.45)),
                      ],
                    ),
                  ),
                ),
              )).toList(),
            );
          },
        ),
      ],
    );
  }

  Widget _buildSubscriptionCallout() {
    final user = _authService.currentUser;
    final isSubscribed = user?.role == 'admin' ||
        (user != null && _firestoreService.hasActiveSubscription(user.uid));
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: const Color(0xFF10213D),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF1E4778)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 600;
          final copy = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isSubscribed ? 'Your learning journey continues' : 'Ready to unlock the full video library?',
                style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 7),
              Text(
                isSubscribed
                    ? 'Head to the video library and continue learning from where you left off.'
                    : 'Choose a subscription option to access the Engineering Drawing and AutoCAD lessons.',
                style: const TextStyle(color: Color(0xFFD4E0EF), fontSize: 13, height: 1.5),
              ),
            ],
          );
          final action = FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFFD166),
              foregroundColor: const Color(0xFF10213D),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            ),
            onPressed: () => Navigator.pushNamed(context, isSubscribed ? '/courses' : '/profile'),
            child: Text(isSubscribed ? 'Browse lessons' : 'View subscription options', style: const TextStyle(fontWeight: FontWeight.w800)),
          );
          if (narrow) {
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [copy, const SizedBox(height: 16), action]);
          }
          return Row(children: [Expanded(child: copy), const SizedBox(width: 18), action]);
        },
      ),
    );
  }

  Widget _buildAITutorCallout() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.accentCyan.withOpacity(0.3), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 520;
          final button = ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryBlue,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
            onPressed: () => Navigator.pushNamed(context, '/ai-assistant'),
            child: const Text('Open AI Tutor', style: TextStyle(fontSize: 13, color: Colors.white)),
          );

          if (isNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryBlue.withOpacity(0.1),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.psychology, size: 28, color: AppTheme.primaryBlue),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'Questions on Projections or GD&T?',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.darkNavy,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Ask our AI Drawing Tutor for instant guidance on standards, symbols, and drafting rules.',
                  style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                ),
                const SizedBox(height: 14),
                SizedBox(width: double.infinity, child: button),
              ],
            );
          }

          return Row(
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.primaryBlue.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.psychology, size: 36, color: AppTheme.primaryBlue),
              ),
              const SizedBox(width: 18),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Have Questions on Projections or GD&T?',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.darkNavy,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Ask our AI Drawing Tutor for instant guidance on standards, symbols, and drafting rules.',
                      style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              button,
            ],
          );
        },
      ),
    );
  }


}

class GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.0;

    const step = 20.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
class _HeroPoint extends StatelessWidget {
  final IconData icon;
  final String label;
  const _HeroPoint({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, color: const Color(0xFFFFD166), size: 17),
      const SizedBox(width: 7),
      Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
    ],
  );
}

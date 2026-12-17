import 'package:flutter/material.dart';

import 'package:engineering_drawing_city/models/user_model.dart';
import 'package:engineering_drawing_city/services/firebase_service.dart';
import 'package:engineering_drawing_city/theme/app_theme.dart';

class SettingsScreen extends StatefulWidget {
  static const String routeName = '/settings';
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _auth = AuthService();
  final _firestore = FirestoreService();

  UserModel? get _user => _auth.currentUser;

  Future<void> _editField({
    required String title,
    required String label,
    required String initialValue,
    required String Function(UserModel, String) update,
  }) async {
    final user = _user;
    if (user == null) return;
    final controller = TextEditingController(text: initialValue);
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value.isEmpty || !mounted) return;
    try {
      final updated = user.copyWith(
        name: title == 'Update name' ? value : user.name,
        phoneNumber: title == 'Update phone number' ? value : user.phoneNumber,
        program: title == 'Update programme' ? value : user.program,
        year: title == 'Update year of study' ? value : user.year,
        updatedAt: DateTime.now(),
      );
      await _firestore.saveUser(updated);
      _auth.setCurrentUser(updated);
      if (mounted) setState(() {});
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save settings: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = _user;
    if (user == null) {
      return const Scaffold(body: Center(child: Text('Please sign in again.')));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.person_outline,
                          color: AppTheme.primaryBlue),
                      title: const Text('Full name'),
                      subtitle: Text(user.name),
                      trailing: const Icon(Icons.edit_outlined),
                      onTap: () => _editField(
                        title: 'Update name',
                        label: 'Full name',
                        initialValue: user.name,
                        update: (_, value) => value,
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.phone_android,
                          color: AppTheme.primaryBlue),
                      title: const Text('Phone number'),
                      subtitle: Text(user.phoneNumber?.isNotEmpty == true
                          ? user.phoneNumber!
                          : 'Not set'),
                      trailing: const Icon(Icons.edit_outlined),
                      onTap: () => _editField(
                        title: 'Update phone number',
                        label: 'Mobile number',
                        initialValue: user.phoneNumber ?? '',
                        update: (_, value) => value,
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.school,
                          color: AppTheme.primaryBlue),
                      title: const Text('Programme'),
                      subtitle: Text(user.program ?? 'Not specified'),
                      trailing: const Icon(Icons.edit_outlined),
                      onTap: () => _editField(
                        title: 'Update programme',
                        label: 'Programme',
                        initialValue: user.program ?? '',
                        update: (_, value) => value,
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.calendar_today,
                          color: AppTheme.primaryBlue),
                      title: const Text('Year of study'),
                      subtitle: Text(user.year ?? 'Not specified'),
                      trailing: const Icon(Icons.edit_outlined),
                      onTap: () => _editField(
                        title: 'Update year of study',
                        label: 'Year of study',
                        initialValue: user.year ?? '',
                        update: (_, value) => value,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.logout, color: AppTheme.errorRed),
                  title: const Text('Sign out',
                      style: TextStyle(color: AppTheme.errorRed)),
                  onTap: () async {
                    await _auth.signOut();
                    if (!mounted) return;
                    Navigator.pushNamedAndRemoveUntil(
                        context, '/login', (route) => false);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

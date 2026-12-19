import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';

import '../main.dart';
import '../services/updater.dart';
import 'phone_login_screen.dart';
import 'chat_list_screen.dart';
import 'contacts_screen.dart';
import 'profile_screen.dart';
import 'settings_screen.dart';

/// The 4 tabs: Chats, Contacts, Settings, Profile.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (PendingProfile.askName) {
        PendingProfile.askName = false;
        await _askName();
      }
      if (mounted) Updater.check(context);
    });
  }

  /// New phone accounts get a random username, so ask what to show people.
  Future<void> _askName() async {
    final client = AppScope.of(context).client;
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Welcome to Doves'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Your name'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Continue')),
        ],
      ),
    );
    final n = name?.trim() ?? '';
    if (n.isEmpty || client.userID == null) return;
    try {
      await client.setProfileField(client.userID!, 'displayname', {'displayname': n});
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final client = AppScope.of(context).client;
    return Scaffold(
      body: IndexedStack(index: _tab, children: const [
        ChatListScreen(),
        ContactsScreen(),
        SettingsScreen(),
        ProfileScreen(),
      ]),
      bottomNavigationBar: StreamBuilder(
        stream: client.onSync.stream,
        builder: (context, _) {
          final unread = client.rooms
              .where((r) => r.membership == Membership.join)
              .fold<int>(0, (a, r) => a + r.notificationCount);
          return NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: (i) => setState(() => _tab = i),
            destinations: [
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: unread > 0,
                  label: Text(unread > 99 ? '99+' : '$unread'),
                  child: const Icon(Icons.chat_bubble_outline_rounded),
                ),
                selectedIcon: const Icon(Icons.chat_bubble_rounded),
                label: 'Chats',
              ),
              const NavigationDestination(
                  icon: Icon(Icons.people_outline_rounded),
                  selectedIcon: Icon(Icons.people_rounded),
                  label: 'Contacts'),
              const NavigationDestination(
                  icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'Settings'),
              const NavigationDestination(
                  icon: Icon(Icons.badge_outlined), selectedIcon: Icon(Icons.badge), label: 'Profile'),
            ],
          );
        },
      ),
    );
  }
}

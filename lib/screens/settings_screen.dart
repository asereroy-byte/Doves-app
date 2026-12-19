import 'package:flutter/material.dart';

import '../config.dart';
import '../main.dart';
import 'premium_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _logout(BuildContext context) async {
    final client = AppScope.of(context).client;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Log out?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Log out')),
        ],
      ),
    );
    if (ok == true) await client.logout();
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.settings;
    final cs = Theme.of(context).colorScheme;
    Widget section(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
          child: Text(t, style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700, fontSize: 13)),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: s,
        builder: (context, _) => ListView(children: [
          section('Account'),
          ValueListenableBuilder<bool>(
            valueListenable: scope.premium,
            builder: (context, isPremium, _) => ListTile(
              leading: const Icon(Icons.star_rounded, color: Brand.orange),
              title: const Text('Doves Premium'),
              subtitle: Text(isPremium ? 'Active' : '\$1 a month'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PremiumScreen())),
            ),
          ),
          section('Appearance'),
          for (final m in const [
            (ThemeMode.system, 'Same as phone', Icons.phone_android),
            (ThemeMode.light, 'Day mode', Icons.light_mode_outlined),
            (ThemeMode.dark, 'Night mode', Icons.dark_mode_outlined),
          ])
            ListTile(
              leading: Icon(m.$3),
              title: Text(m.$2),
              trailing: s.themeMode == m.$1 ? Icon(Icons.check_circle, color: cs.primary) : null,
              onTap: () => s.themeMode = m.$1,
            ),
          section('Data and connection'),
          SwitchListTile(
            value: s.dataSaver,
            onChanged: (v) => s.dataSaver = v,
            title: const Text('Data saver'),
            subtitle: const Text("Don't download photos until you tap them"),
          ),
          section('Privacy'),
          const ListTile(
            leading: Icon(Icons.lock_outline),
            title: Text('Privacy policy'),
            subtitle: Text('Draft – to be reviewed by a lawyer before launch'),
          ),
          const SizedBox(height: 10),
          ListTile(
            leading: Icon(Icons.logout, color: cs.error),
            title: Text('Log out', style: TextStyle(color: cs.error)),
            onTap: () => _logout(context),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text('Doves 0.1 · test version',
                textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
          ),
        ]),
      ),
    );
  }
}

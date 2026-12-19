import 'package:flutter/material.dart';

import '../main.dart';
import '../widgets/common.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _name = TextEditingController();
  String? _shown;
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_shown == null) _loadName();
  }

  Future<void> _loadName() async {
    final client = AppScope.of(context).client;
    final id = client.userID;
    if (id == null) return;
    try {
      final p = await client.getProfileFromUserId(id);
      if (!mounted) return;
      setState(() {
        _shown = p.displayName ?? id.toString();
        _name.text = _shown!;
      });
    } catch (_) {
      if (mounted) setState(() => _shown = id.toString());
    }
  }

  Future<void> _save() async {
    final client = AppScope.of(context).client;
    final n = _name.text.trim();
    if (n.isEmpty || client.userID == null) return;
    setState(() => _saving = true);
    try {
      await client.setProfileField(client.userID!, 'displayname', {'displayname': n});
      setState(() => _shown = n);
      if (mounted) showSnack(context, 'Saved');
    } catch (_) {
      if (mounted) showSnack(context, "Couldn't save. Try again.");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final id = scope.client.userID?.toString() ?? '';
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Center(child: NameAvatar(name: _shown ?? id, size: 96, online: true)),
        const SizedBox(height: 12),
        Center(
          child: ValueListenableBuilder<bool>(
            valueListenable: scope.premium,
            builder: (context, isPremium, _) => Row(mainAxisSize: MainAxisSize.min, children: [
              Text(_shown ?? '…', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
              if (isPremium) ...[
                const SizedBox(width: 6),
                const Icon(Icons.star_rounded, color: Color(0xFFD97757)),
              ],
            ]),
          ),
        ),
        Center(child: Text(id, style: TextStyle(color: cs.onSurfaceVariant))),
        const SizedBox(height: 28),
        Text('Edit profile', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'Your name')),
        const SizedBox(height: 12),
        FilledButton(onPressed: _saving ? null : _save, child: const Text('Save')),
      ]),
    );
  }
}

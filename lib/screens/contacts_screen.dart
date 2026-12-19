import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';

import '../main.dart';
import '../widgets/common.dart';
import 'new_chat_screen.dart';

/// People you chat with privately, plus a search to find new people.
class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key});

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  final _q = TextEditingController();
  List<Profile> _found = [];
  bool _searching = false;

  Future<void> _search() async {
    final term = _q.text.trim();
    if (term.isEmpty) return;
    setState(() => _searching = true);
    try {
      final res = await AppScope.of(context).client.searchUserDirectory(term, limit: 20);
      setState(() => _found = res.results);
    } catch (_) {
      if (mounted) showSnack(context, "Couldn't search right now.");
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final client = AppScope.of(context).client;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Contacts')),
      body: StreamBuilder(
        stream: client.onSync.stream,
        builder: (context, _) {
          final direct = client.rooms
              .where((r) => r.isDirectChat && r.membership == Membership.join && r.directChatMatrixID != null)
              .toList();
          return ListView(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: TextField(
                controller: _q,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  hintText: 'Find people by name or username',
                  prefixIcon: const Icon(Icons.person_search_outlined),
                  suffixIcon: _searching
                      ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                      : IconButton(icon: const Icon(Icons.arrow_forward), onPressed: _search),
                ),
              ),
            ),
            if (_found.isNotEmpty) ...[
              _Section('Search results', cs),
              for (final p in _found)
                ListTile(
                  leading: NameAvatar(name: p.displayName ?? p.userId.toString(), size: 42),
                  title: Text(p.displayName ?? p.userId.toString()),
                  subtitle: Text(p.userId.toString()),
                  trailing: Icon(Icons.chat_bubble_outline_rounded, color: cs.primary),
                  onTap: () => openDirectChat(context, p.userId.toString()),
                ),
            ],
            _Section('Your contacts', cs),
            if (direct.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text('People you chat with privately show up here.', style: TextStyle(color: cs.onSurfaceVariant)),
              ),
            for (final r in direct)
              ListTile(
                leading: NameAvatar(name: r.getLocalizedDisplayname(), size: 42),
                title: Text(r.getLocalizedDisplayname()),
                subtitle: Text(r.directChatMatrixID.toString()),
                trailing: Icon(Icons.chat_bubble_outline_rounded, color: cs.primary),
                onTap: () => openDirectChat(context, r.directChatMatrixID.toString()),
              ),
          ]);
        },
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String text;
  final ColorScheme cs;
  const _Section(this.text, this.cs);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Text(text, style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700, fontSize: 13)),
      );
}

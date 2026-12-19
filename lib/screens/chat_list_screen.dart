import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';

import '../config.dart';
import '../main.dart';
import '../widgets/common.dart';
import 'chat_screen.dart';
import 'new_chat_screen.dart';
import 'premium_screen.dart';

enum Folder { all, personal, groups, unread }

class ChatListScreen extends StatefulWidget {
  const ChatListScreen({super.key});

  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen> {
  final _search = TextEditingController();
  Folder _folder = Folder.all;

  bool _matches(Room r) {
    final q = _search.text.trim().toLowerCase();
    final name = r.getLocalizedDisplayname().toLowerCase();
    final last = (r.lastEvent?.body ?? '').toLowerCase();
    final inFolder = switch (_folder) {
      Folder.all => true,
      Folder.personal => r.isDirectChat,
      Folder.groups => !r.isDirectChat,
      Folder.unread => r.notificationCount > 0 || r.membership == Membership.invite,
    };
    return inFolder && (q.isEmpty || name.contains(q) || last.contains(q));
  }

  Future<void> _open(Room room) async {
    if (room.membership == Membership.invite) {
      try {
        await room.join();
      } catch (_) {
        if (mounted) showSnack(context, "Couldn't join. Try again.");
        return;
      }
    }
    if (!mounted) return;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => ChatScreen(room: room)));
  }

  void _menu(String v) {
    final s = AppScope.of(context).settings;
    switch (v) {
      case 'group':
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NewChatScreen(groupFirst: true)));
      case 'day':
        s.themeMode = s.themeMode == ThemeMode.light ? ThemeMode.system : ThemeMode.light;
      case 'night':
        s.themeMode = s.themeMode == ThemeMode.dark ? ThemeMode.system : ThemeMode.dark;
      case 'premium':
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PremiumScreen()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final client = scope.client;
    final cs = Theme.of(context).colorScheme;
    final mode = scope.settings.themeMode;

    return Scaffold(
      floatingActionButton: FloatingActionButton(
        tooltip: 'New chat',
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NewChatScreen())),
        child: const Icon(Icons.edit_rounded),
      ),
      body: StreamBuilder(
        stream: client.onSync.stream,
        builder: (context, _) {
          final rooms = client.rooms.where((r) => r.membership != Membership.leave).where(_matches).toList();
          return NestedScrollView(
            floatHeaderSlivers: true,
            headerSliverBuilder: (context, _) => [
              SliverAppBar(
                pinned: true,
                title: const Row(children: [DoveLogo(size: 30), SizedBox(width: 10), Text('Doves')]),
                actions: [
                  IconButton(
                    tooltip: 'Premium',
                    icon: const Icon(Icons.star_rounded, color: Brand.orange),
                    onPressed: () => _menu('premium'),
                  ),
                  PopupMenuButton<String>(
                    onSelected: _menu,
                    itemBuilder: (_) => [
                      const PopupMenuItem(value: 'group', child: ListTile(leading: Icon(Icons.group_add_outlined), title: Text('New group'))),
                      PopupMenuItem(
                          value: 'day',
                          child: ListTile(
                              leading: const Icon(Icons.light_mode_outlined),
                              title: const Text('Day mode'),
                              trailing: mode == ThemeMode.light ? const Icon(Icons.check) : null)),
                      PopupMenuItem(
                          value: 'night',
                          child: ListTile(
                              leading: const Icon(Icons.dark_mode_outlined),
                              title: const Text('Night mode'),
                              trailing: mode == ThemeMode.dark ? const Icon(Icons.check) : null)),
                    ],
                  ),
                ],
              ),
              // Search and folders slide away when you scroll down.
              SliverAppBar(
                floating: true,
                snap: true,
                automaticallyImplyLeading: false,
                toolbarHeight: 108,
                titleSpacing: 0,
                title: Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                    child: TextField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Search chats',
                        prefixIcon: const Icon(Icons.search),
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 40,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      children: [
                        for (final f in Folder.values)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 6),
                            child: ChoiceChip(
                              label: Text(switch (f) {
                                Folder.all => 'All',
                                Folder.personal => 'Personal',
                                Folder.groups => 'Groups',
                                Folder.unread => 'Unread',
                              }),
                              selected: _folder == f,
                              onSelected: (_) => setState(() => _folder = f),
                              selectedColor: cs.onSurface,
                              labelStyle: TextStyle(
                                  color: _folder == f ? cs.surface : cs.onSurface, fontWeight: FontWeight.w600),
                              showCheckmark: false,
                            ),
                          ),
                      ],
                    ),
                  ),
                ]),
              ),
            ],
            body: Column(children: [
              ConnectionBanner(client: client),
              Expanded(
                child: rooms.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(30),
                          child: Text(
                            _search.text.isEmpty && _folder == Folder.all
                                ? 'No chats yet. Tap ✏️ to start one.'
                                : 'No chats found',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: cs.onSurfaceVariant),
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.only(bottom: 90),
                        itemCount: rooms.length,
                        itemBuilder: (context, i) => _RoomTile(room: rooms[i], onTap: () => _open(rooms[i])),
                      ),
              ),
            ]),
          );
        },
      ),
    );
  }
}

class _RoomTile extends StatelessWidget {
  final Room room;
  final VoidCallback onTap;
  const _RoomTile({required this.room, required this.onTap});

  String _time(DateTime? t) {
    if (t == null) return '';
    final now = DateTime.now();
    if (t.year == now.year && t.month == now.month && t.day == now.day) {
      return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    }
    return '${t.day}/${t.month}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final name = room.getLocalizedDisplayname();
    final invite = room.membership == Membership.invite;
    final last = room.lastEvent;
    final preview = invite
        ? 'Invitation · tap to join'
        : (last?.calcLocalizedBodyFallback(MatrixDefaultLocalizations(), hideReply: true) ?? '');
    final unread = room.notificationCount;
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      leading: NameAvatar(name: name, group: !room.isDirectChat),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(preview, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(_time(last?.originServerTs), style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          const SizedBox(height: 4),
          if (unread > 0 || invite)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
              decoration: BoxDecoration(color: Brand.orange, borderRadius: BorderRadius.circular(10)),
              child: Text(invite ? 'new' : '$unread',
                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }
}

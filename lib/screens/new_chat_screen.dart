import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';

import '../main.dart';
import '../widgets/common.dart';
import 'chat_screen.dart';

/// Start a private chat with a user, or create a group.
class NewChatScreen extends StatefulWidget {
  final bool groupFirst;
  const NewChatScreen({super.key, this.groupFirst = false});

  @override
  State<NewChatScreen> createState() => _NewChatScreenState();
}

class _NewChatScreenState extends State<NewChatScreen> {
  final _user = TextEditingController();
  final _group = TextEditingController();
  bool _busy = false;
  String? _error;

  Client get _client => AppScope.of(context).client;

  /// Turns "ahmed" into "@ahmed:your-server".
  String _toUserId(String input) {
    final v = input.trim();
    if (v.startsWith('@')) return v;
    return '@$v:${_client.userID!.domain}';
  }

  Future<void> _openRoom(Future<RoomId> Function() create) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final roomId = await create();
      await _client.waitForRoomInSync(roomId);
      final room = _client.getRoomById(roomId);
      if (room != null && mounted) {
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => ChatScreen(room: room)));
      }
    } on MatrixException catch (e) {
      setState(() => _error = e.errorMessage);
    } catch (_) {
      setState(() => _error = 'Something went wrong. Check the name and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final privateForm = [
      Text('Private chat', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      TextField(
        controller: _user,
        autocorrect: false,
        decoration: const InputDecoration(labelText: 'Username, like sardar or @sardar:matrix.org'),
      ),
      const SizedBox(height: 10),
      FilledButton(
        onPressed: _busy
            ? null
            : () {
                if (_user.text.trim().isEmpty) return;
                _openRoom(() => _client.startDirectChat(UserId(_toUserId(_user.text))));
              },
        child: const Text('Start chat'),
      ),
    ];
    final groupForm = [
      Text('New group', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 4),
      Text('Up to ${AppScope.of(context).premium.limits.maxGroupMembers} members on your plan.'),
      const SizedBox(height: 8),
      TextField(controller: _group, decoration: const InputDecoration(labelText: 'Group name')),
      const SizedBox(height: 10),
      FilledButton(
        onPressed: _busy
            ? null
            : () {
                if (_group.text.trim().isEmpty) return;
                _openRoom(() => _client.createGroupChat(groupName: _group.text.trim()));
              },
        child: const Text('Create group'),
      ),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(widget.groupFirst ? 'New group' : 'New chat')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        ...(widget.groupFirst ? groupForm : privateForm),
        const Divider(height: 40),
        ...(widget.groupFirst ? privateForm : groupForm),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        if (_busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
      ]),
    );
  }
}

/// Used by Contacts: open (or create) the private chat with a user.
Future<void> openDirectChat(BuildContext context, String userId) async {
  final client = AppScope.of(context).client;
  try {
    final roomId = await client.startDirectChat(UserId(userId));
    await client.waitForRoomInSync(roomId);
    final room = client.getRoomById(roomId);
    if (room != null && context.mounted) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => ChatScreen(room: room)));
    }
  } catch (_) {
    if (context.mounted) showSnack(context, "Couldn't open the chat. Try again.");
  }
}

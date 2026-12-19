import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';

import '../config.dart';
import '../main.dart';
import '../premium.dart';
import '../widgets/common.dart';
import 'premium_screen.dart';

const _reactions = ['❤️', '😂', '👍', '😮', '😢', '🔥'];

class ChatScreen extends StatefulWidget {
  final Room room;
  const ChatScreen({super.key, required this.room});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  Timeline? _timeline;
  Event? _replyTo;
  Event? _editing;
  Timer? _typingTimer;
  bool _showJump = false;

  Room get room => widget.room;

  @override
  void initState() {
    super.initState();
    room.getTimeline(onUpdate: () {
      if (mounted) setState(() {});
    }).then((t) {
      if (!mounted) return;
      setState(() => _timeline = t);
      t.setReadMarker();
    });
    _scroll.addListener(() {
      final show = _scroll.offset > 400;
      if (show != _showJump) setState(() => _showJump = show);
      // Load older messages when you reach the top.
      final t = _timeline;
      if (t != null && _scroll.position.pixels > _scroll.position.maxScrollExtent - 300 && t.canRequestHistory) {
        t.requestHistory();
      }
    });
  }

  @override
  void dispose() {
    _typingTimer?.cancel();
    room.setTyping(false).catchError((_) {});
    _timeline?.cancelSubscriptions();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onTyping(String _) {
    if (_typingTimer == null) room.setTyping(true, timeout: 5000).catchError((_) {});
    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(seconds: 4), () {
      _typingTimer = null;
      room.setTyping(false).catchError((_) {});
    });
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    final reply = _replyTo, edit = _editing;
    setState(() {
      _replyTo = null;
      _editing = null;
    });
    try {
      if (edit != null) {
        await room.sendTextEvent(text, editEventId: edit.eventId);
      } else {
        await room.sendTextEvent(text, inReplyTo: reply);
      }
    } catch (_) {
      if (mounted) showSnack(context, "Couldn't send. It will retry when you're back online.");
    }
  }

  Future<void> _attach() async {
    final premium = AppScope.of(context).premium;
    final files = await FilePicker.pickFiles();
    if (files.isEmpty) return;
    final picked = files.first;
    final pickedSize = picked.lengthSync() ?? await picked.length() ?? 0;

    final limitMb = premium.limits.maxUploadMb;
    if (pickedSize > limitMb * 1024 * 1024) {
      if (!mounted) return;
      final upgrade = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('File too large'),
          content: Text('Your limit is ${formatMb(limitMb)} per file. '
              'Premium lets you send up to ${formatMb(Limits.premium.maxUploadMb)}.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Not now')),
            if (!premium.isPremium)
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Get Premium')),
          ],
        ),
      );
      if (upgrade == true && mounted) {
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PremiumScreen()));
      }
      return;
    }

    // NOTE(developer): reads the whole file into memory; switch to streamed
    // uploads before allowing multi-GB files.
    final bytes = await picked.readAsBytes();
    final name = picked.name;
    final lower = name.toLowerCase();
    final isImage = ['.jpg', '.jpeg', '.png', '.gif', '.webp'].any(lower.endsWith);
    try {
      await room.sendFileEvent(
        isImage ? MatrixImageFile(bytes: bytes, name: name) : MatrixFile.fromMimeType(bytes: bytes, name: name),
      );
    } catch (_) {
      if (mounted) showSnack(context, "Couldn't send the file. Try again.");
    }
  }

  void _actions(Event e) {
    final me = e.senderId == room.client.userID;
    final isText = e.messageType == MessageTypes.Text || e.messageType == MessageTypes.Emote;
    HapticFeedback.selectionClick();
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final r in _reactions)
                  InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: () {
                      Navigator.pop(ctx);
                      room.sendReaction(e.eventId, r).catchError((_) => null);
                    },
                    child: Padding(padding: const EdgeInsets.all(8), child: Text(r, style: const TextStyle(fontSize: 26))),
                  ),
              ],
            ),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.reply_rounded),
            title: const Text('Reply'),
            onTap: () {
              Navigator.pop(ctx);
              setState(() {
                _replyTo = e;
                _editing = null;
              });
            },
          ),
          if (isText)
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('Copy'),
              onTap: () {
                Navigator.pop(ctx);
                Clipboard.setData(ClipboardData(text: _body(e)));
                showSnack(context, 'Copied');
              },
            ),
          ListTile(
            leading: const Icon(Icons.shortcut_rounded),
            title: const Text('Forward'),
            onTap: () {
              Navigator.pop(ctx);
              _forward(e);
            },
          ),
          if (me && isText)
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit'),
              onTap: () {
                Navigator.pop(ctx);
                setState(() {
                  _editing = e;
                  _replyTo = null;
                  _input.text = _body(e);
                });
              },
            ),
          if (me || room.canRedact)
            ListTile(
              leading: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.error),
              title: Text('Delete', style: TextStyle(color: Theme.of(context).colorScheme.error)),
              onTap: () async {
                Navigator.pop(ctx);
                try {
                  await e.redactEvent();
                } catch (_) {
                  if (mounted) showSnack(context, "Couldn't delete the message.");
                }
              },
            ),
        ]),
      ),
    );
  }

  Future<void> _forward(Event e) async {
    final rooms = room.client.rooms.where((r) => r.membership == Membership.join && r.id != room.id).toList();
    final to = await showModalBottomSheet<Room>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 8), child: Text('Forward to', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18))),
          for (final r in rooms)
            ListTile(
              leading: NameAvatar(name: r.getLocalizedDisplayname(), size: 38, group: !r.isDirectChat),
              title: Text(r.getLocalizedDisplayname()),
              onTap: () => Navigator.pop(ctx, r),
            ),
        ]),
      ),
    );
    if (to == null) return;
    try {
      await to.sendEvent(Map<String, dynamic>.from(e.content)..remove('m.relates_to'));
      if (mounted) showSnack(context, 'Forwarded to ${to.getLocalizedDisplayname()}');
    } catch (_) {
      if (mounted) showSnack(context, "Couldn't forward.");
    }
  }

  String _body(Event e) {
    final t = _timeline;
    final shown = t == null ? e : e.getDisplayEvent(t);
    return shown.calcLocalizedBodyFallback(MatrixDefaultLocalizations(), hideReply: true);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = _timeline;
    final me = room.client.userID;
    final events = t?.events
            .where((e) =>
                e.type == EventTypes.Message &&
                !e.redacted &&
                e.relationshipType != RelationshipTypes.edit)
            .toList() ??
        [];
    final typing = room.typingUsers.where((u) => u.id != me).toList();
    final subtitle = typing.isNotEmpty
        ? '${typing.first.calcDisplayname()} is typing…'
        : room.isDirectChat
            ? 'private chat'
            : '${room.summary.mJoinedMemberCount ?? 0} members';

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(children: [
          NameAvatar(name: room.getLocalizedDisplayname(), size: 38, group: !room.isDirectChat),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(room.getLocalizedDisplayname(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17)),
              Text(subtitle,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: typing.isNotEmpty ? cs.primary : cs.onSurfaceVariant)),
            ]),
          ),
        ]),
      ),
      body: Column(children: [
        ConnectionBanner(client: room.client),
        Expanded(
          child: Container(
            color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF0F0F0E) : const Color(0xFFFAF6F0),
            child: t == null
                ? const Center(child: CircularProgressIndicator())
                : Stack(children: [
                    ListView.builder(
                      controller: _scroll,
                      reverse: true,
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                      itemCount: events.length,
                      itemBuilder: (context, i) {
                        final e = events[i];
                        final newer = i > 0 ? events[i - 1] : null;
                        final older = i + 1 < events.length ? events[i + 1] : null;
                        return _Bubble(
                          event: e,
                          timeline: t,
                          mine: e.senderId == me,
                          showName: !room.isDirectChat && older?.senderId != e.senderId && e.senderId != me,
                          tail: newer?.senderId != e.senderId,
                          onLongPress: () => _actions(e),
                        );
                      },
                    ),
                    if (_showJump)
                      PositionedDirectional(
                        end: 12,
                        bottom: 12,
                        child: FloatingActionButton.small(
                          heroTag: 'jump',
                          backgroundColor: cs.surface,
                          foregroundColor: cs.primary,
                          onPressed: () => _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut),
                          child: const Icon(Icons.keyboard_arrow_down_rounded),
                        ),
                      ),
                  ]),
          ),
        ),
        if (_replyTo != null || _editing != null)
          Container(
            color: cs.surface,
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 0),
            child: Row(children: [
              Icon(_editing != null ? Icons.edit_outlined : Icons.reply_rounded, color: cs.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    border: BorderDirectional(start: BorderSide(color: Brand.orange, width: 3)),
                    color: Brand.orange.withValues(alpha: 0.08),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      _editing != null ? 'Edit message' : 'Reply to ${(_replyTo!).senderFromMemoryOrFallback.calcDisplayname()}',
                      style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    Text(_body((_editing ?? _replyTo)!), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ]),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => setState(() {
                  if (_editing != null) _input.clear();
                  _replyTo = null;
                  _editing = null;
                }),
              ),
            ]),
          ),
        SafeArea(
          top: false,
          child: Container(
            color: cs.surface,
            padding: const EdgeInsets.fromLTRB(4, 6, 6, 6),
            child: Row(children: [
              IconButton(icon: const Icon(Icons.attach_file_rounded), onPressed: _attach, tooltip: 'Attach'),
              Expanded(
                child: TextField(
                  controller: _input,
                  onChanged: _onTyping,
                  minLines: 1,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText: 'Message',
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              IconButton.filled(
                style: IconButton.styleFrom(backgroundColor: Brand.orange, foregroundColor: Colors.white),
                icon: Icon(_editing != null ? Icons.check : Icons.send_rounded),
                onPressed: _send,
                tooltip: 'Send',
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  final Event event;
  final Timeline timeline;
  final bool mine;
  final bool showName;
  final bool tail;
  final VoidCallback onLongPress;
  const _Bubble({
    required this.event,
    required this.timeline,
    required this.mine,
    required this.showName,
    required this.tail,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final shown = event.getDisplayEvent(timeline);
    final edited = shown.eventId != event.eventId;
    final t = event.originServerTs;
    final hhmm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final isImage = event.messageType == MessageTypes.Image;
    final isFile = [MessageTypes.File, MessageTypes.Video, MessageTypes.Audio].contains(event.messageType);

    // Reactions, counted.
    final counts = <String, int>{};
    for (final r in event.aggregatedEvents(timeline, RelationshipTypes.reaction)) {
      final key = r.content.tryGetMap<String, Object?>('m.relates_to')?.tryGet<String>('key');
      if (key != null) counts[key] = (counts[key] ?? 0) + 1;
    }

    IconData status = Icons.done;
    if (event.status == EventStatus.error) status = Icons.error_outline;
    if (event.status == EventStatus.sending) status = Icons.schedule;

    final r = Radius.circular(18);
    final small = Radius.circular(tail ? 5 : 9);

    return Align(
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: GestureDetector(
        onLongPress: onLongPress,
        child: Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.8),
          margin: EdgeInsets.only(top: showName ? 8 : 2, bottom: tail ? 4 : 0),
          padding: EdgeInsets.all(isImage ? 4 : 10).copyWith(bottom: 6),
          decoration: BoxDecoration(
            color: mine ? (dark ? Brand.mineDark : Brand.mineLight) : cs.surface,
            borderRadius: BorderRadiusDirectional.only(
              topStart: r,
              topEnd: r,
              bottomStart: mine ? r : small,
              bottomEnd: mine ? small : r,
            ),
            boxShadow: const [BoxShadow(color: Color(0x0F141413), blurRadius: 1, offset: Offset(0, 1))],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            if (showName)
              Text(event.senderFromMemoryOrFallback.calcDisplayname(),
                  style: TextStyle(fontWeight: FontWeight.w700, color: cs.primary, fontSize: 13)),
            if (event.content.tryGetMap<String, Object?>('m.relates_to')?.tryGetMap<String, Object?>('m.in_reply_to') != null)
              FutureBuilder<Event?>(
                future: event.getReplyEvent(timeline),
                builder: (context, snap) {
                  final rep = snap.data;
                  if (rep == null) return const SizedBox.shrink();
                  return Container(
                    margin: const EdgeInsets.only(bottom: 6, top: 2),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      border: const BorderDirectional(start: BorderSide(color: Brand.orange, width: 3)),
                      color: Brand.orange.withValues(alpha: 0.08),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(rep.senderFromMemoryOrFallback.calcDisplayname(),
                          style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700, fontSize: 12.5)),
                      Text(rep.calcLocalizedBodyFallback(MatrixDefaultLocalizations(), hideReply: true),
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13.5)),
                    ]),
                  );
                },
              ),
            if (isImage)
              _ImagePreview(event: event)
            else if (isFile)
              Row(mainAxisSize: MainAxisSize.min, children: [
                const CircleAvatar(radius: 20, backgroundColor: Brand.orange, child: Icon(Icons.insert_drive_file, color: Colors.white)),
                const SizedBox(width: 10),
                Flexible(child: Text(event.body, style: const TextStyle(fontWeight: FontWeight.w600))),
              ])
            else
              Text(shown.calcLocalizedBodyFallback(MatrixDefaultLocalizations(), hideReply: true),
                  style: const TextStyle(fontSize: 15.5)),
            const SizedBox(height: 2),
            Row(mainAxisSize: MainAxisSize.min, children: [
              if (edited) Text('edited · ', style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
              Text(hhmm, style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
              if (mine) ...[
                const SizedBox(width: 3),
                Icon(status, size: 14, color: event.status == EventStatus.error ? cs.error : cs.onSurfaceVariant),
              ],
            ]),
            if (counts.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(spacing: 4, children: [
                  for (final c in counts.entries)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                      decoration: BoxDecoration(
                        color: cs.surface,
                        border: Border.all(color: cs.outlineVariant),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text('${c.key} ${c.value}', style: const TextStyle(fontSize: 13.5)),
                    ),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Shows a photo. With Data saver on, it waits for a tap before downloading.
class _ImagePreview extends StatefulWidget {
  final Event event;
  const _ImagePreview({required this.event});

  @override
  State<_ImagePreview> createState() => _ImagePreviewState();
}

class _ImagePreviewState extends State<_ImagePreview> {
  Future<MatrixFile>? _file;

  void _load() => setState(() => _file = widget.event.downloadAndDecryptAttachment(getThumbnail: true));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_file == null && !AppScope.of(context).settings.dataSaver) _load();
  }

  @override
  Widget build(BuildContext context) {
    const w = 240.0, h = 180.0;
    final f = _file;
    if (f == null) {
      return InkWell(
        onTap: _load,
        child: Container(
          width: w,
          height: h,
          decoration: BoxDecoration(color: Brand.orange.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(14)),
          alignment: Alignment.center,
          child: const Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.download_rounded, size: 34),
            Text('Tap to download'),
          ]),
        ),
      );
    }
    return FutureBuilder<MatrixFile>(
      future: f,
      builder: (context, snap) {
        if (snap.hasError) {
          return const SizedBox(width: w, height: h, child: Center(child: Icon(Icons.broken_image_outlined)));
        }
        if (!snap.hasData) {
          return const SizedBox(width: w, height: h, child: Center(child: CircularProgressIndicator()));
        }
        final bytes = snap.data!.bytes;
        return GestureDetector(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => Scaffold(
              backgroundColor: Colors.black,
              appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
              body: Center(child: InteractiveViewer(child: Image.memory(bytes))),
            ),
          )),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.memory(bytes, width: w, height: h, fit: BoxFit.cover),
          ),
        );
      },
    );
  }
}

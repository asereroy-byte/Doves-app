import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:matrix/matrix.dart';

import '../config.dart';

class DoveLogo extends StatelessWidget {
  final double size;
  const DoveLogo({super.key, this.size = 32});

  @override
  Widget build(BuildContext context) =>
      SvgPicture.string(doveLogoSvg, width: size, height: size);
}

const _avatarColors = [
  Color(0xFFD97757),
  Color(0xFFB8875A),
  Color(0xFF7F8F5A),
  Color(0xFFA65F3F),
  Color(0xFF9C7B6A),
  Color(0xFFC9915F),
  Color(0xFF6D8068),
];

Color avatarColor(String name) =>
    _avatarColors[name.codeUnits.fold<int>(0, (a, c) => a + c) % _avatarColors.length];

class NameAvatar extends StatelessWidget {
  final String name;
  final double size;
  final bool group;
  final bool online;
  const NameAvatar({super.key, required this.name, this.size = 46, this.group = false, this.online = false});

  @override
  Widget build(BuildContext context) {
    final letter = name.trim().isEmpty ? '?' : name.trim().characters.first.toUpperCase();
    return SizedBox(
      width: size,
      height: size,
      child: Stack(children: [
        CircleAvatar(
          radius: size / 2,
          backgroundColor: avatarColor(name),
          child: group
              ? Icon(Icons.group, color: Colors.white, size: size * 0.45)
              : Text(letter,
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: size * 0.38)),
        ),
        if (online)
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: size * 0.28,
              height: size * 0.28,
              decoration: BoxDecoration(
                color: const Color(0xFF3FB950),
                shape: BoxShape.circle,
                border: Border.all(color: Theme.of(context).colorScheme.surface, width: 2.5),
              ),
            ),
          ),
      ]),
    );
  }
}

/// "Connecting…" bar when the server can't be reached.
class ConnectionBanner extends StatelessWidget {
  final Client client;
  const ConnectionBanner({super.key, required this.client});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<SyncStatusUpdate>(
      stream: client.onSyncStatus.stream,
      builder: (context, snap) {
        if (snap.data?.status != SyncStatus.error) return const SizedBox.shrink();
        return Container(
          width: double.infinity,
          color: Theme.of(context).colorScheme.errorContainer,
          padding: const EdgeInsets.all(6),
          child: Text('Connecting…',
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer)),
        );
      },
    );
  }
}

void showSnack(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';

/// Checks GitHub Releases for a newer Doves build and offers to install it.
/// Each build is published as tag "v1.0.<build number>" with the APK attached.
class Updater {
  static bool _checked = false;

  static Future<void> check(BuildContext context) async {
    if (_checked) return;
    _checked = true;
    try {
      final info = await PackageInfo.fromPlatform();
      final current = int.tryParse(info.buildNumber) ?? 0;
      final res = await http
          .get(Uri.parse('https://api.github.com/repos/${AppConfig.updateRepo}/releases/latest'),
              headers: {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final tag = (data['tag_name'] ?? '') as String;
      final latest = int.tryParse(tag.split('.').last) ?? 0;
      if (latest <= current) return;
      final assets = (data['assets'] as List? ?? []).cast<Map<String, dynamic>>();
      final apk = assets.firstWhere(
        (a) => (a['name'] as String? ?? '').endsWith('.apk'),
        orElse: () => const {},
      );
      final url = apk['browser_download_url'] as String?;
      if (url == null || !context.mounted) return;

      final notes = (data['body'] as String? ?? '').trim();
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Update available'),
          content: Text('A new version of Doves (${tag.replaceFirst('v', '')}) is ready.'
              '${notes.isEmpty ? '' : '\n\n$notes'}\n\n'
              'Tap Update, then open the downloaded file and tap Install.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Later')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Update')),
          ],
        ),
      );
      if (go == true) {
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      }
    } catch (_) {
      // No internet or GitHub unreachable: try again next time the app opens.
    }
  }
}

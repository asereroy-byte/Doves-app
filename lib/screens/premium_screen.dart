import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../config.dart';
import '../main.dart';
import '../premium.dart';

class PremiumScreen extends StatelessWidget {
  const PremiumScreen({super.key});

  void _pay(BuildContext context, String method) {
    // TODO(developer): open the payment flow (Google Play Billing for users
    // abroad, FastPay/ZainCash for Iraq), let the server confirm, then call
    // premium.refreshFromServer().
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(method),
        content: const Text('Payments are not connected yet in this test version.'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final premium = AppScope.of(context).premium;
    const f = Limits.free, p = Limits.premium;
    final rows = <(String, String, String)>[
      ('File uploads', formatMb(f.maxUploadMb), formatMb(p.maxUploadMb)),
      ('Voice-to-text', 'No', 'Kurdish, Arabic'),
      ('Ads', 'In channels', 'None'),
      ('Group size', '${f.maxGroupMembers}', '${p.maxGroupMembers}'),
      ('Download speed', 'Normal', 'Faster'),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Premium')),
      body: ValueListenableBuilder<bool>(
        valueListenable: premium,
        builder: (context, isPremium, _) => ListView(padding: const EdgeInsets.all(18), children: [
          const Center(
            child: CircleAvatar(radius: 42, backgroundColor: Brand.orange, child: Icon(Icons.star_rounded, color: Colors.white, size: 46)),
          ),
          const SizedBox(height: 12),
          Text(isPremium ? 'You have Premium' : '\$${AppConfig.premiumMonthlyUsd} a month',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          if (!isPremium)
            Text('or \$${AppConfig.premiumYearlyUsd} a year (2 months free)', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          Table(columnWidths: const {0: FlexColumnWidth(1.3)}, children: [
            const TableRow(children: [
              SizedBox(),
              Padding(padding: EdgeInsets.all(6), child: Text('Free', style: TextStyle(fontWeight: FontWeight.w700))),
              Padding(padding: EdgeInsets.all(6), child: Text('Premium', style: TextStyle(fontWeight: FontWeight.w700))),
            ]),
            for (final r in rows)
              TableRow(children: [
                Padding(padding: const EdgeInsets.all(6), child: Text(r.$1)),
                Padding(padding: const EdgeInsets.all(6), child: Text(r.$2)),
                Padding(
                    padding: const EdgeInsets.all(6),
                    child: Text(r.$3, style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w600))),
              ]),
          ]),
          const SizedBox(height: 20),
          if (!isPremium)
            for (final m in ['Google Play', 'FastPay', 'ZainCash', 'Asia Hawala'])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OutlinedButton(onPressed: () => _pay(context, m), child: Text('Pay with $m')),
              ),
          if (kDebugMode)
            SwitchListTile(
              title: const Text('Test Premium (debug only)'),
              value: isPremium,
              onChanged: premium.setTestPremium,
            ),
        ]),
      ),
    );
  }
}

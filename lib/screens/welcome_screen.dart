import 'package:flutter/material.dart';

import '../config.dart';
import '../main.dart';
import '../widgets/common.dart';

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  final _pages = PageController();
  int _i = 0;

  static const _slides = [
    (Icons.flutter_dash, 'Long ago, doves carried our messages.',
        'Now Doves does: fast, simple messaging for Kurdistan and Iraq.'),
    (Icons.wifi_off_rounded, 'Keeps working on weak internet',
        'Messages wait and send as soon as the signal comes back.'),
    (Icons.lock_outline_rounded, 'Made for us',
        'Private, free to use, and extras for \$1 a month.'),
  ];

  void _done() => AppScope.of(context).settings.welcomed = true;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(onPressed: _done, child: const Text('Skip')),
          ),
          Expanded(
            child: PageView.builder(
              controller: _pages,
              itemCount: _slides.length,
              onPageChanged: (i) => setState(() => _i = i),
              itemBuilder: (context, i) {
                final s = _slides[i];
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Container(
                      width: 180,
                      height: 180,
                      decoration: BoxDecoration(
                        color: Brand.orange.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(46),
                      ),
                      alignment: Alignment.center,
                      child: i == 0 ? const DoveLogo(size: 116) : Icon(s.$1, size: 72, color: cs.primary),
                    ),
                    const SizedBox(height: 30),
                    Text(s.$2,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 12),
                    Text(s.$3,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: cs.onSurfaceVariant)),
                  ]),
                );
              },
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(
              _slides.length,
              (j) => AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.all(3),
                width: j == _i ? 22 : 7,
                height: 7,
                decoration: BoxDecoration(
                  color: j == _i ? Brand.orange : cs.outlineVariant,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
            child: FilledButton(
              onPressed: () => _i == _slides.length - 1
                  ? _done()
                  : _pages.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOut),
              child: Text(_i == _slides.length - 1 ? 'Get started' : 'Next'),
            ),
          ),
        ]),
      ),
    );
  }
}

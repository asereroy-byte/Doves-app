import 'package:flutter/material.dart';

/// Change these values to rename the app or point it at your own server.
class AppConfig {
  static const appName = 'Doves';

  /// For testing, Doves uses the free public matrix.org server.
  /// When your own server is ready (see server/README.md), put its address here.
  static const defaultHomeserver = 'https://matrix.org';

  /// GitHub repo whose Releases hold new Doves builds (used by the updater).
  static const updateRepo = 'asereroy-byte/Doves-app';

  /// Where to sign up while testing on matrix.org (it blocks sign-up from other apps).
  static const matrixOrgSignUp = 'https://app.element.io/#/register';

  static const premiumMonthlyUsd = 1;
  static const premiumYearlyUsd = 10;
}

/// Brand colours: white, warm orange and black.
class Brand {
  static const orange = Color(0xFFD97757);
  static const orangeDark = Color(0xFFB9542F);
  static const ink = Color(0xFF141413);
  static const paper = Color(0xFFFBF8F3);
  static const sand = Color(0xFFF4F3EE);
  static const mineLight = Color(0xFFFBE8DF);
  static const mineDark = Color(0xFF4A281B);
}

/// The dove logo (white dove on an orange rounded square).
const doveLogoSvg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
<rect width="64" height="64" rx="15" fill="#d97757"/>
<path fill="#ffffff" opacity=".8" d="M25 32c-5-7-5-16 1-23 3 7 6 11 12 14z"/>
<path fill="#ffffff" d="M11 38c5 1 10-1 14-6l6-9c2-4 6-6 10-6 3 0 6 2 7 4h5l-4 3c0 10-7 18-18 20l-5 1-8 6 2-7c-5-1-8-3-9-6z"/>
<circle cx="44" cy="22" r="1.8" fill="#d97757"/>
</svg>''';

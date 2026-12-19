import 'package:flutter/foundation.dart';

/// Limits for the free and Premium tiers.
class Limits {
  final int maxUploadMb;
  final int maxGroupMembers;
  final bool showAds;
  final bool voiceToText;

  const Limits({
    required this.maxUploadMb,
    required this.maxGroupMembers,
    required this.showAds,
    required this.voiceToText,
  });

  static const free = Limits(maxUploadMb: 1024, maxGroupMembers: 1000, showAds: true, voiceToText: false);
  static const premium = Limits(maxUploadMb: 4096, maxGroupMembers: 10000, showAds: false, voiceToText: true);
}

/// Whether the signed-in user has Premium.
///
/// IMPORTANT: the real Premium status must come from YOUR server after a
/// payment is confirmed (Google Play, FastPay, ZainCash...). Never trust a
/// value the app sets for itself. See README.md.
class PremiumService extends ValueNotifier<bool> {
  PremiumService() : super(false);

  bool get isPremium => value;
  Limits get limits => value ? Limits.premium : Limits.free;

  /// TODO(developer): ask your payment backend and set the real status.
  Future<void> refreshFromServer() async {}

  /// Test-only switch, shown in debug builds.
  void setTestPremium(bool on) {
    if (kDebugMode) value = on;
  }
}

String formatMb(int mb) => mb >= 1024 ? '${(mb / 1024).toStringAsFixed(mb % 1024 == 0 ? 0 : 1)} GB' : '$mb MB';

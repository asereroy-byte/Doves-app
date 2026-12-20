import 'package:firebase_core/firebase_core.dart';

/// Firebase sends the SMS sign-in codes.
/// Fill these in from Firebase console > Project settings > Your apps > Android app.
/// (These values are not secret: every Android app that uses Firebase contains them.)
class FirebaseConfig {
  static const apiKey = '';
  static const appId = '';
  static const messagingSenderId = '';
  static const projectId = '';

  static bool get isConfigured => apiKey.isNotEmpty && appId.isNotEmpty && projectId.isNotEmpty;

  static FirebaseOptions get options => const FirebaseOptions(
        apiKey: apiKey,
        appId: appId,
        messagingSenderId: messagingSenderId,
        projectId: projectId,
      );

  /// True once Firebase started successfully on this phone.
  static bool ready = false;

  static Future<void> init() async {
    if (!isConfigured) return;
    try {
      await Firebase.initializeApp(options: options);
      ready = true;
    } catch (_) {
      ready = false;
    }
  }
}

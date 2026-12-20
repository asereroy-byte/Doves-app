import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' as sqflite;

import 'config.dart';
import 'firebase_config.dart';
import 'premium.dart';
import 'screens/home_screen.dart';
import 'screens/phone_login_screen.dart';
import 'screens/welcome_screen.dart';
import 'settings_store.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final settings = await SettingsStore.load();
  await FirebaseConfig.init();

  // Local database: chats open instantly and work offline.
  final dbPath = p.join(await sqflite.getDatabasesPath(), 'doves.sqlite');
  final database = await MatrixSdkDatabase.init(
    'doves',
    database: await sqflite.openDatabase(dbPath),
    sqfliteFactory: sqflite.databaseFactory,
  );

  final client = Client(AppConfig.appName, database: database);
  // Don't wait for the network on start (important on weak internet).
  await client.init(waitForFirstSync: false, waitUntilLoadCompletedLoaded: false);

  runApp(AppScope(
    client: client,
    premium: PremiumService(),
    settings: settings,
    child: const DovesApp(),
  ));
}

/// Gives every screen access to the chat client, Premium and settings.
class AppScope extends InheritedWidget {
  final Client client;
  final PremiumService premium;
  final SettingsStore settings;

  const AppScope({
    super.key,
    required this.client,
    required this.premium,
    required this.settings,
    required super.child,
  });

  static AppScope of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!;

  @override
  bool updateShouldNotify(AppScope old) => false;
}

class DovesApp extends StatelessWidget {
  const DovesApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: scope.settings,
      builder: (context, _) => MaterialApp(
        title: AppConfig.appName,
        debugShowCheckedModeBanner: false,
        theme: lightTheme,
        darkTheme: darkTheme,
        themeMode: scope.settings.themeMode,
        home: !scope.settings.welcomed
            ? const WelcomeScreen()
            : StreamBuilder<LoginState>(
                stream: scope.client.onLoginStateChanged.stream,
                builder: (context, _) =>
                    scope.client.isLogged() ? const HomeScreen() : const PhoneLoginScreen(),
              ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:matrix/matrix.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../main.dart';
import '../services/updater.dart';
import '../widgets/common.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _server = TextEditingController(text: AppConfig.defaultHomeserver);
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  Client get _client => AppScope.of(context).client;

  Future<void> _run(Future<void> Function() action) async {
    if (_username.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Enter your username and password.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _client.checkHomeserver(Uri.parse(_server.text.trim()));
      await action();
      // Opened from the phone screen: go back to the root, which is now the home screen.
      if (mounted && _client.isLogged()) Navigator.of(context).popUntil((r) => r.isFirst);
    } on MatrixException catch (e) {
      setState(() => _error = e.errorMessage);
    } catch (_) {
      setState(() => _error = "Couldn't connect. Check your internet and the server address.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _login() => _run(() async {
        await _client.login(
          'm.login.password',
          identifier: AuthenticationUserIdentifier(user: _username.text.trim()),
          password: _password.text,
        );
      });

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => Updater.check(context));
  }

  bool get _onMatrixOrg => Uri.tryParse(_server.text.trim())?.host == 'matrix.org';

  Future<void> _createAccount() async {
    if (_onMatrixOrg) {
      // matrix.org only allows sign-up on its own pages.
      await launchUrl(Uri.parse(AppConfig.matrixOrgSignUp), mode: LaunchMode.externalApplication);
      if (mounted) {
        showSnack(context, 'Finish signing up in the browser, then come back and log in here.');
      }
      return;
    }
    await _register();
  }

  Future<void> _register() => _run(() async {
        final user = _username.text.trim();
        final pass = _password.text;
        try {
          await _client.register(username: user, password: pass);
        } on MatrixException catch (e) {
          // Servers ask for an extra step first. The "dummy" step works when
          // your own server has phone/email checks turned off for testing.
          if (e.session == null) rethrow;
          await _client.register(
            username: user,
            password: pass,
            auth: AuthenticationData(type: AuthenticationTypes.dummy, session: e.session),
          );
        }
      });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Center(child: DoveLogo(size: 84)),
              const SizedBox(height: 14),
              Text('Doves',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
              Text('Fast messaging for Kurdistan and Iraq',
                  textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant)),
              const SizedBox(height: 30),
              TextField(
                controller: _username,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Username'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Password'),
                onSubmitted: (_) => _login(),
              ),
              ExpansionTile(
                title: const Text('Server'),
                tilePadding: EdgeInsets.zero,
                children: [TextField(controller: _server, decoration: const InputDecoration())],
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(_error!, style: TextStyle(color: cs.error)),
                ),
              FilledButton(
                onPressed: _busy ? null : _login,
                child: _busy
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Log in'),
              ),
              const SizedBox(height: 10),
              OutlinedButton(onPressed: _busy ? null : _createAccount, child: const Text('Create account')),
              const SizedBox(height: 16),
              Text(
                'Testing on matrix.org? Create a free account at app.element.io first, '
                'then log in here. "Create account" works on your own Doves server. '
                'Phone number sign-in comes when your server and SMS/WhatsApp provider are ready.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

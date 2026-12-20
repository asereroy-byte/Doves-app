import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart' show Client;

import '../config.dart';
import '../firebase_config.dart';
import '../main.dart';
import '../services/updater.dart';
import '../widgets/common.dart';
import 'login_screen.dart';

/// Set after a brand-new account signs in, so the home screen asks for a name.
class PendingProfile {
  static bool askName = false;
}

class _AuthError implements Exception {
  _AuthError(this.message);
  final String message;
}

/// Talks to the Doves sign-in service on your server (server/auth).
class PhoneAuthApi {
  PhoneAuthApi(String homeserver) : _base = Uri.parse(homeserver);
  final Uri _base;

  Future<Map<String, dynamic>> _post(String path, Map<String, String> body) async {
    final http.Response res;
    try {
      res = await http
          .post(_base.resolve(path), headers: {'Content-Type': 'application/json'}, body: jsonEncode(body))
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw _AuthError("Couldn't connect. Check your internet and try again.");
    }
    Map<String, dynamic> data = {};
    try {
      data = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {}
    if (res.statusCode == 404 || res.statusCode == 405) {
      throw _AuthError('Phone sign-in turns on when your Doves server is ready. '
          'For now, use username and password.');
    }
    if (res.statusCode >= 400) {
      throw _AuthError((data['detail'] as String?) ?? 'Something went wrong. Please try again.');
    }
    return data;
  }

  Future<void> sendCode(String phone, String channel) =>
      _post('/auth/phone/start', {'phone': phone, 'channel': channel});

  Future<({String token, bool newUser})> checkCode(String phone, String code) async {
    final data = await _post('/auth/phone/check', {'phone': phone, 'code': code});
    return (token: data['token'] as String, newUser: data['new_user'] == true);
  }

  /// After Firebase has checked the SMS code: swap Firebase's proof for a Doves sign-in token.
  Future<({String token, bool newUser})> exchangeFirebase(String idToken) async {
    final data = await _post('/auth/firebase', {'id_token': idToken});
    return (token: data['token'] as String, newUser: data['new_user'] == true);
  }
}

/// Firebase SMS errors in plain words.
String firebaseErrorText(FirebaseAuthException e) {
  switch (e.code) {
    case 'invalid-phone-number':
      return "That phone number doesn't look right.";
    case 'invalid-verification-code':
      return 'Wrong code. Check it and try again.';
    case 'session-expired':
    case 'code-expired':
      return 'That code has expired. Ask for a new one.';
    case 'too-many-requests':
    case 'quota-exceeded':
      return 'Too many tries. Please wait a little and try again.';
    case 'network-request-failed':
      return "Couldn't connect. Check your internet and try again.";
    default:
      return "Couldn't send the code right now. Please try again.";
  }
}

/// Last step for every sign-in method: log in to the chat server with a Doves token.
Future<void> finishDovesSignIn(Client client, ({String token, bool newUser}) result) async {
  PendingProfile.askName = result.newUser;
  await client.checkHomeserver(Uri.parse(AppConfig.defaultHomeserver));
  await client.login(
    'org.matrix.login.jwt',
    token: result.token,
    initialDeviceDisplayName: 'Doves Android',
  );
}

/// Firebase SMS sign-in, shared by the phone and code screens.
class FirebaseSms {
  /// Sends the SMS. Calls exactly one of: onCodeSent, onAutoVerified (Android read the SMS
  /// by itself), or onError.
  static Future<void> send({
    required String phone,
    int? resendToken,
    required void Function(String verificationId, int? resendToken) onCodeSent,
    required void Function(PhoneAuthCredential credential) onAutoVerified,
    required void Function(String message) onError,
  }) {
    return FirebaseAuth.instance.verifyPhoneNumber(
      phoneNumber: phone,
      forceResendingToken: resendToken,
      timeout: const Duration(seconds: 60),
      verificationCompleted: onAutoVerified,
      verificationFailed: (e) => onError(firebaseErrorText(e)),
      codeSent: onCodeSent,
      codeAutoRetrievalTimeout: (_) {},
    );
  }

  /// Signs in to Firebase with the code, then to Doves.
  static Future<void> complete(Client client, PhoneAuthCredential credential) async {
    final cred = await FirebaseAuth.instance.signInWithCredential(credential);
    final idToken = await cred.user?.getIdToken(true);
    if (idToken == null) throw _AuthError("Couldn't sign in. Please try again.");
    final result = await PhoneAuthApi(AppConfig.defaultHomeserver).exchangeFirebase(idToken);
    await finishDovesSignIn(client, result);
    // Doves keeps its own session; Firebase is only used to check the code.
    await FirebaseAuth.instance.signOut();
  }
}

/// Step 1: phone number.
class PhoneLoginScreen extends StatefulWidget {
  const PhoneLoginScreen({super.key});

  @override
  State<PhoneLoginScreen> createState() => _PhoneLoginScreenState();
}

class _PhoneLoginScreenState extends State<PhoneLoginScreen> {
  final _country = TextEditingController(text: '+964');
  final _number = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => Updater.check(context));
  }

  bool get _onMatrixOrg => Uri.tryParse(AppConfig.defaultHomeserver)?.host == 'matrix.org';

  /// With Firebase set up, SMS is the main way to get a code.
  bool get _smsFirst => FirebaseConfig.ready;

  /// "+964" + "0750 123 4567" -> "+9647501234567"
  String? _fullNumber() {
    final cc = _country.text.replaceAll(RegExp(r'[^\d]'), '');
    var n = _number.text.replaceAll(RegExp(r'[^\d+]'), '');
    if (n.startsWith('+')) return RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(n) ? n : null;
    if (n.startsWith('00')) return '+${n.substring(2)}';
    n = n.replaceFirst(RegExp(r'^0+'), '');
    final full = '+$cc$n';
    return RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(full) ? full : null;
  }

  Future<void> _send(String channel) async {
    final phone = _fullNumber();
    if (phone == null) {
      setState(() => _error = 'Enter your phone number, for example 0750 123 4567.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    if (channel == 'sms' && FirebaseConfig.ready) return _sendFirebase(phone);
    try {
      await PhoneAuthApi(AppConfig.defaultHomeserver).sendCode(phone, channel);
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => CodeScreen(phone: phone, channel: channel)),
      );
    } on _AuthError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendFirebase(String phone) async {
    final client = AppScope.of(context).client;
    final navigator = Navigator.of(context);
    try {
      await FirebaseSms.send(
        phone: phone,
        onCodeSent: (verificationId, resendToken) {
          if (!mounted) return;
          setState(() => _busy = false);
          navigator.push(MaterialPageRoute(
            builder: (_) => CodeScreen(
              phone: phone,
              channel: 'sms',
              verificationId: verificationId,
              resendToken: resendToken,
            ),
          ));
        },
        onAutoVerified: (credential) async {
          try {
            await FirebaseSms.complete(client, credential);
            navigator.popUntil((r) => r.isFirst);
          } on _AuthError catch (e) {
            if (mounted) setState(() => _error = e.message);
          } catch (_) {
            // The code screen (if open) still lets the person type the code.
          }
        },
        onError: (message) {
          if (mounted) {
            setState(() {
              _busy = false;
              _error = message;
            });
          }
        },
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = "Couldn't send the code right now. Please try again.";
        });
      }
    }
  }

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
              Text('Sign in with your phone number',
                  textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant)),
              const SizedBox(height: 30),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: 92,
                  child: TextField(
                    controller: _country,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Code'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _number,
                    keyboardType: TextInputType.phone,
                    autofillHints: const [AutofillHints.telephoneNumber],
                    decoration: const InputDecoration(labelText: 'Phone number', hintText: '0750 123 4567'),
                    onSubmitted: (_) => _send(_smsFirst ? 'sms' : 'whatsapp'),
                  ),
                ),
              ]),
              const SizedBox(height: 16),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(_error!, style: TextStyle(color: cs.error)),
                ),
              FilledButton.icon(
                onPressed: _busy ? null : () => _send(_smsFirst ? 'sms' : 'whatsapp'),
                icon: _busy
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : Icon(_smsFirst ? Icons.sms_rounded : Icons.chat_rounded),
                label: Text(_smsFirst ? 'Send code by SMS' : 'Send code by WhatsApp'),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: _busy ? null : () => _send(_smsFirst ? 'whatsapp' : 'sms'),
                child: Text(_smsFirst ? 'Send code by WhatsApp instead' : 'No WhatsApp? Send code by SMS'),
              ),
              const SizedBox(height: 20),
              Text(
                "We'll send you a 6-digit code. New here? Your account is created automatically.",
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
              ),
              if (_onMatrixOrg) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cs.primary.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    'Test mode: phone sign-in works once your Doves server is ready. '
                    'Until then, use username and password.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: cs.onSurface),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              TextButton(
                onPressed: () =>
                    Navigator.push(context, MaterialPageRoute(builder: (_) => const LoginScreen())),
                child: const Text('Use username and password instead'),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Step 2: the code from WhatsApp / SMS.
class CodeScreen extends StatefulWidget {
  const CodeScreen({
    super.key,
    required this.phone,
    required this.channel,
    this.verificationId,
    this.resendToken,
  });
  final String phone;
  final String channel;

  /// Set when Firebase sent the SMS.
  final String? verificationId;
  final int? resendToken;

  @override
  State<CodeScreen> createState() => _CodeScreenState();
}

class _CodeScreenState extends State<CodeScreen> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;
  int _wait = 60;
  Timer? _timer;
  late String _channel = widget.channel;
  late String? _verificationId = widget.verificationId;
  late int? _resendToken = widget.resendToken;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    setState(() => _wait = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _wait <= 1) {
        t.cancel();
        if (mounted) setState(() => _wait = 0);
        return;
      }
      setState(() => _wait--);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (code.length < 4 || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final client = AppScope.of(context).client;
    final navigator = Navigator.of(context);
    try {
      final verificationId = _verificationId;
      if (verificationId != null) {
        await FirebaseSms.complete(
          client,
          PhoneAuthProvider.credential(verificationId: verificationId, smsCode: code),
        );
      } else {
        final result = await PhoneAuthApi(AppConfig.defaultHomeserver).checkCode(widget.phone, code);
        await finishDovesSignIn(client, result);
      }
      navigator.popUntil((r) => r.isFirst);
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = firebaseErrorText(e));
    } on _AuthError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't sign in. Please try again.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend(String channel) async {
    setState(() => _error = null);
    if (channel == 'sms' && FirebaseConfig.ready) {
      final client = AppScope.of(context).client;
      final navigator = Navigator.of(context);
      await FirebaseSms.send(
        phone: widget.phone,
        resendToken: _resendToken,
        onCodeSent: (verificationId, resendToken) {
          if (!mounted) return;
          setState(() {
            _channel = 'sms';
            _verificationId = verificationId;
            _resendToken = resendToken;
          });
          _startTimer();
          showSnack(context, 'Code sent by SMS.');
        },
        onAutoVerified: (credential) async {
          try {
            await FirebaseSms.complete(client, credential);
            navigator.popUntil((r) => r.isFirst);
          } catch (_) {}
        },
        onError: (message) {
          if (mounted) setState(() => _error = message);
        },
      );
      return;
    }
    try {
      await PhoneAuthApi(AppConfig.defaultHomeserver).sendCode(widget.phone, channel);
      if (!mounted) return;
      setState(() {
        _channel = channel;
        _verificationId = null;
      });
      _startTimer();
      if (mounted) showSnack(context, channel == 'sms' ? 'Code sent by SMS.' : 'Code sent by WhatsApp.');
    } on _AuthError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final via = _channel == 'sms' ? 'SMS' : 'WhatsApp';
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(24), children: [
          Text('Enter the code',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text('We sent a code by $via to ${widget.phone}.', style: TextStyle(color: cs.onSurfaceVariant)),
          const SizedBox(height: 24),
          TextField(
            controller: _code,
            autofocus: true,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 28, letterSpacing: 12, fontWeight: FontWeight.w700),
            decoration: const InputDecoration(hintText: '••••••'),
            onChanged: (v) {
              if (v.length == 6) _verify();
            },
          ),
          const SizedBox(height: 16),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(_error!, style: TextStyle(color: cs.error)),
            ),
          FilledButton(
            onPressed: _busy ? null : _verify,
            child: _busy
                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Continue'),
          ),
          const SizedBox(height: 16),
          if (_wait > 0)
            Text('You can ask for a new code in $_wait s',
                textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant))
          else
            Wrap(alignment: WrapAlignment.center, children: [
              TextButton(onPressed: () => _resend('whatsapp'), child: const Text('Resend by WhatsApp')),
              TextButton(onPressed: () => _resend('sms'), child: const Text('Send by SMS')),
            ]),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Change number')),
        ]),
      ),
    );
  }
}

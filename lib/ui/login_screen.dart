import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/backend.dart';
import '../data/device.dart';
import '../src/rust/account.dart';
import '../src/rust/api/login.dart';

typedef StartLogin = Future<LoginAttempt> Function({
  required String server,
  required String email,
});

const enteServer = 'https://api.ente.io';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.startLogin,
    required this.onAccount,
  });

  final StartLogin startLogin;

  /// Called with the account to keep once logged in.
  final Future<void> Function(String account) onAccount;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with WidgetsBindingObserver {
  final _email = TextEditingController();
  final _server = TextEditingController(text: enteServer);
  final _answer = TextEditingController();

  LoginAttempt? _attempt;
  NextStep? _step;
  bool _busy = false;
  String? _error;
  bool _waitingForPasskey = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _email.dispose();
    _server.dispose();
    _answer.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _waitingForPasskey) {
      _checkPasskey();
    }
  }

  /// Goes on while the user gets a code from another app. It is not repeated if it
  /// fails all the same: a code only works once.
  Future<void> _do(Future<NextStep?> Function() work) =>
      _show(() => Device.keepRunning(work));

  Future<void> _show(Future<NextStep?> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final next = await work();
      if (!mounted) return;
      if (next is NextStep_Done) {
        _stopWaiting();
        await widget.onAccount(next.account);
      } else if (next != null) {
        _answer.clear();
        setState(() => _step = next);
      }
    } catch (error) {
      if (mounted) setState(() => _error = describeError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _start() => _do(() async {
    final attempt = await widget.startLogin(
      server: _server.text,
      email: _email.text.trim(),
    );
    _attempt = attempt;
    return attempt.firstStep();
  });

  void _submit() => _do(
    () => _step is NextStep_Password
        ? _attempt!.submitPassword(password: _answer.text)
        : _attempt!.submitCode(code: _answer.text.trim()),
  );

  void _resend() => _do(() async {
    await _attempt!.resendCode();
    return null;
  });

  void _openPasskey() => _do(() async {
    final url = await _attempt!.passkeyUrl();
    if (!await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    )) {
      throw const AppError(
        kind: ErrorKind.other,
        message: 'No browser could be opened for the passkey.',
      );
    }
    _waitingForPasskey = true;
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _checkPasskey());
    return null;
  });

  void _checkPasskey() => _show(() => _attempt!.checkPasskey());

  void _stopWaiting() {
    _waitingForPasskey = false;
    _poll?.cancel();
  }

  void _startOver() {
    _stopWaiting();
    setState(() {
      _attempt = null;
      _step = null;
      _error = null;
      _answer.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final step = _step;
    return PopScope(
      canPop: step == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _startOver();
      },
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 16,
                    children: [
                      Text(
                        'Ente Cell',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      ...switch (step) {
                        null => _emailFields(),
                        NextStep_SecondFactor(:final totp, :final passkey) =>
                          _secondFactor(totp: totp, passkey: passkey),
                        NextStep_Password() => _answerField(
                          'Password',
                          'Your password never leaves this device.',
                          secret: true,
                        ),
                        _ => [
                          ..._answerField(
                            'Code',
                            'Ente sent a code to ${_email.text.trim()}.',
                          ),
                          TextButton(
                            onPressed: _busy ? null : _resend,
                            child: const Text('Send another code'),
                          ),
                        ],
                      },
                      if (_error case final error?)
                        Text(
                          error,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      if (step != null)
                        TextButton(
                          onPressed: _startOver,
                          child: const Text('Use another email'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _emailFields() => [
    const Text(
      'Log in to your Ente Photos account to sort its faces.\n'
      'This app is not made by Ente.',
      textAlign: TextAlign.center,
    ),
    TextField(
      controller: _email,
      keyboardType: TextInputType.emailAddress,
      autofillHints: const [AutofillHints.email],
      autocorrect: false,
      decoration: const InputDecoration(
        labelText: 'Email',
        border: OutlineInputBorder(),
      ),
      onSubmitted: (_) => _start(),
    ),
    ExpansionTile(
      title: const Text('Self-hosted server'),
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(top: 8, bottom: 8),
      children: [
        TextField(
          controller: _server,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'Server address',
            border: OutlineInputBorder(),
          ),
        ),
      ],
    ),
    _button('Continue', _start),
  ];

  List<Widget> _answerField(String label, String help, {bool secret = false}) =>
      [
        Text(help, textAlign: TextAlign.center),
        TextField(
          key: ValueKey(label),
          controller: _answer,
          obscureText: secret,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: secret ? null : TextInputType.number,
          autofillHints: [
            secret ? AutofillHints.password : AutofillHints.oneTimeCode,
          ],
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (_) => _submit(),
        ),
        _button(secret ? 'Log in' : 'Continue', _submit),
      ];

  List<Widget> _secondFactor({required bool totp, required bool passkey}) => [
    if (totp)
      ..._answerField('Code', 'Enter the code from your authenticator app.'),
    if (passkey) ...[
      const Text(
        'Confirm with your passkey in the browser, then come back here.',
        textAlign: TextAlign.center,
      ),
      _button('Use passkey', _openPasskey),
    ],
  ];

  Widget _button(String text, VoidCallback onPressed) => FilledButton(
    onPressed: _busy ? null : onPressed,
    child: _busy
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Text(text),
  );
}

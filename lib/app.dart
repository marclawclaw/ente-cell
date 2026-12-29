import 'package:material_ui/material_ui.dart';

import 'data/account_store.dart';
import 'data/backend.dart';
import 'data/settings.dart';
import 'ui/common.dart';
import 'ui/home_screen.dart';
import 'ui/login_screen.dart';

class PeopleGameApp extends StatelessWidget {
  const PeopleGameApp({
    super.key,
    required this.store,
    required this.settings,
    required this.startLogin,
  });

  final AccountStore store;
  final Settings settings;
  final StartLogin startLogin;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Ente Cell',
    debugShowCheckedModeBanner: false,
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    home: _Gate(store: store, settings: settings, startLogin: startLogin),
  );

  ThemeData _theme(Brightness brightness) => ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF1DB954),
      brightness: brightness,
    ),
  );
}

/// Shows the login or the home screen, whichever applies.
class _Gate extends StatefulWidget {
  const _Gate({
    required this.store,
    required this.settings,
    required this.startLogin,
  });

  final AccountStore store;
  final Settings settings;
  final StartLogin startLogin;

  @override
  State<_Gate> createState() => _GateState();
}

class _GateState extends State<_Gate> {
  late Future<Backend?> _backend = widget.store.restore();

  /// For a saved login or data that can no longer be read.
  Future<void> _startAfresh() async {
    if (!await confirm(
          context,
          title: 'Log in again?',
          text:
              'Pictures and face data kept by this app are deleted from this '
              'device. Nothing changes in your Ente account.',
          yes: 'Continue',
        ) ||
        !mounted) {
      return;
    }
    setState(() {
      widget.settings.unsaved = const [];
      _backend = widget.store.reset().then((_) => null);
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _backend,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      if (snapshot.error case final error?) {
        return Scaffold(
          body: Message(
            icon: Icons.error_outline,
            text: describeError(error),
            action: 'Try again',
            onAction: () => setState(() {
              _backend = widget.store.restore();
            }),
            otherAction: 'Log in again',
            onOtherAction: _startAfresh,
          ),
        );
      }
      final backend = snapshot.data;
      if (backend == null) {
        return LoginScreen(
          startLogin: widget.startLogin,
          onAccount: (account) async {
            final opened = await widget.store.save(account);
            if (mounted) {
              setState(() {
                _backend = Future.value(opened);
              });
            }
          },
        );
      }
      return HomeScreen(
        backend: backend,
        settings: widget.settings,
        onLogout: () async {
          // The device forgets the login only once its data is gone.
          await backend.logout();
          await widget.store.forget();
          widget.settings.clearAccount();
          if (mounted) {
            setState(() {
              _backend = Future.value();
            });
          }
        },
      );
    },
  );
}

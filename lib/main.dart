import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'data/account_store.dart';
import 'data/settings.dart';
import 'src/rust/api/login.dart';
import 'src/rust/frb_generated.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await PeopleGameRust.init();
  final settings = await Settings.load();
  runApp(
    PeopleGameApp(
      store: SecureAccountStore(),
      settings: settings,
      startLogin: startLogin,
    ),
  );
}

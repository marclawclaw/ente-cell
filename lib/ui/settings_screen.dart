import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/backend.dart';
import '../data/processing.dart';
import '../data/settings.dart';
import 'common.dart';

const sourceCode = 'https://github.com/marclawclaw/ente-cell';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.settings,
    required this.processing,
    required this.onLogout,
  });

  final Settings settings;
  final Processing processing;
  final Future<void> Function() onLogout;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Settings get settings => widget.settings;
  Processing get processing => widget.processing;

  Future<void> _logout() async {
    if (!await confirm(
      context,
      title: 'Log out?',
      text:
          'Pictures and face data kept by this app are deleted from this '
          'device. Nothing changes in your Ente account.',
      yes: 'Log out',
    )) {
      return;
    }
    try {
      await widget.onLogout();
      if (mounted) Navigator.popUntil(context, (route) => route.isFirst);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(describeError(error))));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: ListenableBuilder(
      listenable: Listenable.merge([settings, processing]),
      builder: (context, _) {
        final status = processing.status;
        final backend = processing.backend;
        return ListView(
          children: [
            _choice(
              'Grid',
              settings.grid,
              GridSize.options,
              (value) => settings.grid = value,
              (value) => '$value',
            ),
            _choice(
              'Faces to sort',
              settings.minPhotos,
              Settings.minPhotosOptions,
              (value) => settings.minPhotos = value,
              (value) => value == 1 ? 'All' : 'In $value+ pictures',
            ),
            _choice(
              'Keep pictures up to',
              settings.cacheMegabytes,
              Settings.cacheOptions,
              (value) => settings.cacheMegabytes = value,
              (value) => formatBytes(value * 1e6),
            ),
            const _Heading('Storage on this device'),
            _storage(
              'Pictures',
              status?.pictureCacheBytes,
              'Clear',
              () => processing.maintain(
                'Clearing pictures',
                backend.clearPictures,
              ),
            ),
            _storage('Face data', status?.faceDataBytes, 'Reset', () async {
              if (await confirm(
                context,
                title: 'Reset face data?',
                text:
                    'It is deleted from this device and downloaded again at '
                    'the next sync. Your Ente account keeps its copy.',
                yes: 'Reset',
              )) {
                await processing.maintain(
                  'Resetting face data',
                  backend.resetFaceData,
                );
              }
            }),
            _storage(
              'Recognition models',
              status?.modelBytes,
              'Delete',
              () =>
                  processing.maintain('Deleting models', backend.deleteModels),
            ),
            ListTile(
              title: const Text('Group faces again'),
              subtitle: const Text(
                'Sorts the faces without a name into groups from scratch. '
                'Try it if one person comes up many times, or if a group mixes '
                'people. Those you named or ignored stay as they are.',
              ),
              trailing: TextButton(
                onPressed: processing.isBusy
                    ? null
                    : () => processing.maintain(
                        'Grouping faces',
                        backend.regroup,
                      ),
                child: const Text('Regroup'),
              ),
            ),
            if (processing.isBusy) const LinearProgressIndicator(),
            const _Heading('Account'),
            ListTile(
              title: Text(backend.email),
              trailing: TextButton(
                onPressed: processing.isBusy ? null : _logout,
                child: const Text('Log out'),
              ),
            ),
            const _Heading('About'),
            ListTile(
              title: const Text('Source code'),
              subtitle: const Text(
                'Free software under AGPL-3.0, built on Ente\'s own code. '
                'Not affiliated with Ente.',
              ),
              trailing: const Icon(Icons.open_in_new),
              onTap: () => launchUrl(
                Uri.parse(sourceCode),
                mode: LaunchMode.externalApplication,
              ),
            ),
            ListTile(
              title: const Text('Licences'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showLicensePage(
                context: context,
                applicationName: 'Ente Cell',
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _choice<T>(
    String title,
    T value,
    List<T> options,
    ValueChanged<T> onChanged,
    String Function(T) label,
  ) => ListTile(
    title: Text(title),
    trailing: DropdownButton<T>(
      value: value,
      underline: const SizedBox.shrink(),
      items: [
        for (final option in options)
          DropdownMenuItem(value: option, child: Text(label(option))),
      ],
      onChanged: (value) {
        if (value != null) onChanged(value);
      },
    ),
  );

  Widget _storage(
    String title,
    BigInt? bytes,
    String action,
    VoidCallback onPressed,
  ) => ListTile(
    title: Text(title),
    subtitle: Text(bytes == null ? '' : formatBytes(bytes.toDouble())),
    trailing: TextButton(
      onPressed: processing.isBusy || bytes == null || bytes == BigInt.zero
          ? null
          : onPressed,
      child: Text(action),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelLarge
          ?.copyWith(color: Theme.of(context).colorScheme.primary),
    ),
  );
}

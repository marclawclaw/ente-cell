import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../data/connection.dart';
import '../data/settings.dart';

/// Turns the path of a picture into an image. Tests replace it.
ImageProvider Function(String path) imageFrom = (path) => FileImage(File(path));

/// Reads a picture into memory, so that it shows without delay later on.
Future<void> warmImage(String path) {
  final done = Completer<void>();
  final stream = imageFrom(path).resolve(ImageConfiguration.empty);
  late final ImageStreamListener listener;
  void finish() {
    if (done.isCompleted) return;
    done.complete();
    // Not at once: the listener may be called while it is being added.
    scheduleMicrotask(() => stream.removeListener(listener));
  }

  listener = ImageStreamListener((info, _) {
    info.dispose();
    finish();
  }, onError: (_, _) => finish());
  stream.addListener(listener);
  return done.future;
}

/// A picture that is fetched first, such as a face.
class FetchedImage extends StatefulWidget {
  const FetchedImage({
    super.key,
    required this.id,
    required this.fetch,
    this.fetchQuick,
    this.fit = BoxFit.cover,
  });

  /// The picture is fetched again when this changes.
  final Object id;
  final Future<String> Function() fetch;

  /// Gives something to show until the picture is there, or in place of it.
  final Future<String> Function()? fetchQuick;
  final BoxFit fit;

  @override
  State<FetchedImage> createState() => _FetchedImageState();
}

class _FetchedImageState extends State<FetchedImage> {
  String? _path, _quick;
  bool _failed = false;
  late PatientFetch _fetch;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(FetchedImage old) {
    super.didUpdateWidget(old);
    if (old.id == widget.id) return;
    _fetch.dispose();
    _path = _quick = null;
    _failed = false;
    _load();
  }

  @override
  void dispose() {
    _fetch.dispose();
    super.dispose();
  }

  void _load() {
    final id = widget.id;
    // What is there at once is shown by the build that follows.
    var building = true;
    void update(VoidCallback change) {
      if (!mounted || id != widget.id) return;
      building ? change() : setState(change);
    }

    _fetch = PatientFetch(
      () {
        if (_quick == null) {
          widget.fetchQuick?.call().then(
            (path) => update(() => _quick = path),
            onError: (_) {}, // The picture itself may still come.
          );
        }
        return widget.fetch();
      },
      onPath: (path) => update(() => _path = path),
      onFailure: () => update(() => _failed = true),
    );
    building = false;
  }

  @override
  Widget build(BuildContext context) {
    final colours = Theme.of(context).colorScheme;
    final missing = ColoredBox(
      color: colours.surfaceContainerHighest,
      child: Center(
        child: Icon(Icons.broken_image_outlined, color: colours.outline),
      ),
    );
    final path = _path ?? _quick;
    if (path == null) {
      return _failed
          ? missing
          : ColoredBox(color: colours.surfaceContainerHighest);
    }
    return Image(
      // Keyed, so that the previous picture never shows under a new face.
      key: ValueKey(widget.id),
      image: imageFrom(path),
      // The blurry one stays until the sharp one is there.
      gaplessPlayback: true,
      fit: widget.fit,
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (_, _, _) => missing,
    );
  }
}

/// A full page message with a way out, or two.
class Message extends StatelessWidget {
  const Message({
    super.key,
    required this.icon,
    required this.text,
    this.action,
    this.onAction,
    this.otherAction,
    this.onOtherAction,
  });

  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;
  final String? otherAction;
  final VoidCallback? onOtherAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
          Text(text, textAlign: TextAlign.center),
          if (action case final action?)
            FilledButton(onPressed: onAction, child: Text(action)),
          if (otherAction case final action?)
            TextButton(onPressed: onOtherAction, child: Text(action)),
        ],
      ),
    ),
  );
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String text,
  required String yes,
  String no = 'Cancel',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(no),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(yes),
          ),
        ],
      ),
    ) ??
    false;

String formatBytes(num bytes) {
  if (bytes < 1000 * 1000) return '${(bytes / 1000).ceil()} kB';
  if (bytes < 1000 * 1000 * 1000) return '${(bytes / 1e6).round()} MB';
  return '${(bytes / 1e9).toStringAsFixed(1)} GB';
}

String count(num number, String one, [String? many]) =>
    '$number ${number == 1 ? one : many ?? '${one}s'}';

/// What logging out does, for the player to agree to.
String logoutWarning(Settings settings) {
  final lost = settings.unsaved.length;
  return [
    if (lost > 0)
      '${count(lost, 'change')} from your games did not reach Ente yet and '
          'will be lost.\n\n',
    'Pictures and face data kept by this app are deleted from this device. '
        'Nothing changes in your Ente account.',
  ].join();
}

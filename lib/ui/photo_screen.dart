import 'dart:math';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/backend.dart';
import '../data/connection.dart';
import '../game/favourites.dart';
import 'common.dart';

/// The pictures a face was found in. A tap goes back.
class PhotoScreen extends StatefulWidget {
  const PhotoScreen({
    super.key,
    required this.backend,
    required this.groupIds,
    required this.favourites,
    this.first,
  });

  final Backend backend;
  final List<String> groupIds;
  final Favourites favourites;

  /// The file to show first, if not the newest.
  final int? first;

  @override
  State<PhotoScreen> createState() => _PhotoScreenState();
}

class _PhotoScreenState extends State<PhotoScreen> {
  late Future<List<Photo>> _photos = _load();
  int _page = 0;
  PageController? _controller;

  /// Swiping between pictures would get in the way of moving a zoomed one.
  bool _zoomed = false;
  int _fingers = 0;

  Future<List<Photo>> _load() async {
    final photos = await widget.backend.groupPhotos(widget.groupIds);
    if (!mounted) return photos;
    _page = max(0, photos.indexWhere((photo) => photo.fileId == widget.first));
    _controller?.dispose();
    _controller = PageController(initialPage: _page);
    _prepareAfter(photos, _page).ignore();
    return photos;
  }

  void _toggleFavourite(Photo photo) {
    if (!photo.owned) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Somebody shared this picture with you. Only your own can be '
              'favourites here.',
            ),
          ),
        );
      return;
    }
    HapticFeedback.selectionClick();
    setState(
      () => widget.favourites.toggle(
        photo.fileId,
        inEnte: photo.favourite,
        groupIds: widget.groupIds,
      ),
    );
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  /// Fetches the next picture, so that a swipe shows it sooner. Waits for the one
  /// being looked at, which would otherwise queue behind it.
  Future<void> _prepareAfter(List<Photo> photos, int page) async {
    if (!mounted || page + 1 >= photos.length) return;
    final shown = photos[page].fileId;
    widget.backend.thumbnail(shown).ignore();
    try {
      await widget.backend.photo(shown);
    } catch (_) {
      // Reported where the picture is shown.
    }
    if (!mounted || page != _page) return;
    final next = photos[page + 1].fileId;
    widget.backend.thumbnail(next).ignore();
    widget.backend.photo(next).ignore();
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: ThemeData.dark(),
    child: Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: FutureBuilder(
          future: _photos,
          builder: (context, snapshot) {
            if (snapshot.error case final error?) {
              return Message(
                icon: Icons.error_outline,
                text: describeError(error),
                action: 'Try again',
                onAction: () => setState(() {
                  _photos = _load();
                }),
              );
            }
            final photos = snapshot.data;
            if (photos == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (photos.isEmpty) {
              return Message(
                icon: Icons.photo_outlined,
                text: 'These pictures are no longer in your library.',
                action: 'Back',
                onAction: () => Navigator.pop(context),
              );
            }
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.pop(context),
              child: Column(
                children: [
                  Expanded(child: _pages(photos)),
                  _Info(
                    photo: photos[_page],
                    position: '${_page + 1} of ${photos.length}',
                    favourite: widget.favourites.has(
                      photos[_page].fileId,
                      inEnte: photos[_page].favourite,
                    ),
                    onFavourite: () => _toggleFavourite(photos[_page]),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    ),
  );

  Widget _pages(List<Photo> photos) => Listener(
    onPointerDown: (_) => setState(() => _fingers++),
    onPointerUp: (_) => setState(() => _fingers = max(0, _fingers - 1)),
    onPointerCancel: (_) => setState(() => _fingers = max(0, _fingers - 1)),
    child: PageView.builder(
      controller: _controller,
      physics: _zoomed || _fingers > 1
          ? const NeverScrollableScrollPhysics()
          : null,
      itemCount: photos.length,
      onPageChanged: (page) {
        setState(() {
          _page = page;
          _zoomed = false;
        });
        _prepareAfter(photos, page).ignore();
      },
      itemBuilder: (context, index) => _Picture(
        key: ValueKey(photos[index].fileId),
        backend: widget.backend,
        photo: photos[index],
        onZoomed: (zoomed) {
          if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
        },
      ),
    ),
  );
}

/// One picture that can be zoomed, with a circle around the face in question.
class _Picture extends StatefulWidget {
  const _Picture({
    super.key,
    required this.backend,
    required this.photo,
    required this.onZoomed,
  });

  final Backend backend;
  final Photo photo;
  final ValueChanged<bool> onZoomed;

  @override
  State<_Picture> createState() => _PictureState();
}

class _PictureState extends State<_Picture> {
  final _view = TransformationController();
  ImageInfo? _image;
  bool _sharp = false;
  bool _failed = false;
  late final PatientFetch _fetch;
  final List<(ImageStream, ImageStreamListener)> _streams = [];

  @override
  void initState() {
    super.initState();
    _view.addListener(_reportZoom);
    _fetch = PatientFetch(
      _load,
      onPath: (path) => _show(path, sharp: true),
      onFailure: _fail,
    );
  }

  @override
  void dispose() {
    _fetch.dispose();
    for (final (stream, listener) in _streams) {
      stream.removeListener(listener);
    }
    _image?.dispose();
    _view.dispose();
    super.dispose();
  }

  void _reportZoom() {
    widget.onZoomed(_view.value.getMaxScaleOnAxis() > 1.01);
    setState(() {});
  }

  /// The thumbnail is there quickly; the picture itself takes its place.
  Future<String> _load() {
    final id = widget.photo.fileId;
    if (_image == null) {
      widget.backend
          .thumbnail(id)
          .then((path) => _show(path, sharp: false), onError: (_) {});
    }
    return widget.backend.photo(id);
  }

  void _fail() {
    if (mounted) setState(() => _failed = true);
  }

  void _show(String path, {required bool sharp}) {
    if (!mounted) return;
    final stream = imageFrom(path).resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener((info, _) {
      if (!mounted || (_sharp && !sharp)) return info.dispose();
      setState(() {
        _image?.dispose();
        _image = info;
        _sharp = sharp;
      });
    }, onError: (_, _) => sharp ? _fail() : null);
    _streams.add((stream, listener));
    stream.addListener(listener);
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) {
      return Center(
        child: _failed
            ? const Text('This picture could not be loaded.')
            : const CircularProgressIndicator(),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        InteractiveViewer(
          transformationController: _view,
          maxScale: 8,
          panEnabled: _view.value.getMaxScaleOnAxis() > 1.01,
          child: Center(
            child: AspectRatio(
              aspectRatio: image.image.width / image.image.height,
              child: CustomPaint(
                foregroundPainter: FaceCircles(
                  faces: widget.photo.faces,
                  scale: _view.value.getMaxScaleOnAxis(),
                ),
                child: RawImage(image: image.image, fit: BoxFit.fill),
              ),
            ),
          ),
        ),
        if (!_sharp)
          Align(
            alignment: Alignment.bottomCenter,
            child: _failed
                ? const Padding(
                    padding: EdgeInsets.all(8),
                    child: Text('Only a preview could be loaded.'),
                  )
                : const LinearProgressIndicator(minHeight: 2),
          ),
      ],
    );
  }
}

/// Circles the faces being sorted. The line stays as thin when zoomed in.
class FaceCircles extends CustomPainter {
  const FaceCircles({required this.faces, required this.scale});

  final List<FaceBounds> faces;
  final double scale;

  /// Around the whole face with some room, but never too small to notice.
  static (Offset, double) circle(FaceBounds face, Size size, double scale) {
    final width = face.width * size.width, height = face.height * size.height;
    final centre = Offset(
      face.x * size.width + width / 2,
      face.y * size.height + height / 2,
    );
    return (centre, max(max(width, height) * 0.7, 14 / scale));
  }

  @override
  void paint(Canvas canvas, Size size) {
    Paint line(Color colour, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..color = colour
      ..strokeWidth = width / scale;
    for (final face in faces) {
      final (centre, radius) = circle(face, size, scale);
      // Dark underneath, so that it shows on bright pictures too.
      canvas
        ..drawCircle(centre, radius, line(Colors.black54, 6))
        ..drawCircle(centre, radius, line(const Color(0xFFFFD54F), 3));
    }
  }

  @override
  bool shouldRepaint(FaceCircles old) =>
      old.faces != faces || old.scale != scale;
}

class _Info extends StatelessWidget {
  const _Info({
    required this.photo,
    required this.position,
    required this.favourite,
    required this.onFavourite,
  });

  final Photo photo;
  final String position;
  final bool favourite;
  final VoidCallback onFavourite;

  @override
  Widget build(BuildContext context) {
    final taken = DateTime.fromMicrosecondsSinceEpoch(photo.takenAtMicros);
    final small = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: Colors.white70);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  DateFormat('EEE d MMM y, HH:mm').format(taken),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              Text(position, style: small),
              const SizedBox(width: 8),
              photo.hidden ? _hidden() : _star(),
            ],
          ),
          if (photo.albums.isNotEmpty)
            _line(Icons.photo_album_outlined, photo.albums.join(', '), small),
          if (photo.caption case final caption? when caption.isNotEmpty)
            _line(Icons.notes, caption, small),
          if ((photo.latitude, photo.longitude) case (
            final latitude?,
            final longitude?,
          ))
            _line(
              Icons.place_outlined,
              '${latitude.toStringAsFixed(4)}, ${longitude.toStringAsFixed(4)}',
              small,
            ),
          _line(
            photo.kind == MediaKind.video
                ? Icons.videocam_outlined
                : Icons.image_outlined,
            photo.kind == MediaKind.video
                ? '${photo.name} (video, first frame)'
                : photo.name,
            small,
          ),
        ],
      ),
    );
  }

  Widget _star() => IconButton(
    tooltip: favourite ? 'Remove from favourites' : 'Add to favourites',
    iconSize: 32,
    color: favourite ? const Color(0xFFFFD54F) : Colors.white70,
    onPressed: onFavourite,
    icon: Icon(favourite ? Icons.star : Icons.star_border),
  );

  /// In place of the star: Ente would show the picture among the favourites.
  Widget _hidden() => const Tooltip(
    message: 'Hidden in Ente, so it cannot be a favourite',
    triggerMode: TooltipTriggerMode.tap,
    child: Padding(
      padding: EdgeInsets.all(8),
      child: Icon(
        Icons.visibility_off_outlined,
        size: 32,
        color: Colors.white70,
      ),
    ),
  );

  Widget _line(IconData icon, String text, TextStyle? style) => Row(
    spacing: 8,
    children: [
      Icon(icon, size: 16, color: Colors.white70),
      Expanded(
        child: Text(
          text,
          style: style,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ],
  );
}

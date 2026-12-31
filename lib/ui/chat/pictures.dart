// Pictures and files on your messages (Turn.svelte `.atts`) and the picture
// viewer (PhoneChat.svelte `#viewer`):
//
// - A message with pictures shows a 72 px thumbnail per picture (the
//   computer's small JPEG, `ims[n]`; a picture icon until it is ready) and a
//   chip per file, above the text.
// - A tap opens the viewer: black, the thumbnail at once, the full picture
//   once the computer sends it (`ui_pic`). Tap the picture to zoom, pinch to
//   zoom further, tap around it or ✕ to close. A picture that does not come
//   says so, with Try again.

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../data/sync/chat_sync.dart' show PictureError;
import '../chrome/screen_image.dart';
import 'look.dart';
import 'markdown.dart';

/// Texts of the viewer (PhoneChat.svelte; the failure lines are this app's).
abstract final class PictureTexts {
  static const loading = 'Loading the full picture…';
  static const zoom = 'Tap the picture to zoom';
  static const failed = 'Could not load the full picture.';
  static const offline = 'Not connected to the computer.';
  static const again = 'Try again';
  static const open = 'Open picture';
}

TextStyle _t(double size, {Color color = PdColors.text, FontWeight weight = FontWeight.w400}) =>
    MdStyle.chat.text(size: size, color: color, weight: weight).copyWith(height: 1.3);

/// Thumbnails and file chips above the text of your message.
class BubbleAttachments extends StatelessWidget {
  const BubbleAttachments({super.key, this.pictures = const [], this.files = const [], this.onOpen});

  /// One entry per picture: its thumbnail bytes, or null while not ready.
  final List<Uint8List?> pictures;
  final List<String> files;

  /// A tap on picture [n].
  final void Function(int n, Uint8List? thumb)? onOpen;

  static const thumb = 72.0;

  @override
  Widget build(BuildContext context) {
    if (ChatLook.attachments case final look?) return look(context, this);
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: 6,
      runSpacing: 6,
      children: [
        for (var n = 0; n < pictures.length; n++)
          Semantics(
            button: true,
            label: PictureTexts.open,
            child: GestureDetector(
              key: ValueKey('pic-$n'),
              onTap: onOpen == null ? null : () => onOpen!(n, pictures[n]),
              child: Container(
                width: thumb,
                height: thumb,
                decoration: BoxDecoration(
                  color: PdColors.pc,
                  border: Border.all(color: PdColors.onPc.withValues(alpha: .25)),
                  borderRadius: BorderRadius.circular(PdRadius.r10),
                ),
                clipBehavior: Clip.antiAlias,
                child: pictures[n] == null
                    ? const Icon(Icons.image_outlined, size: 24, color: PdColors.onPc)
                    : Image(
                        // Twice the box: cover shows the middle of a wide one.
                        image: sizedPicture(context, pictures[n]!, size: const Size.square(thumb), zoom: 2),
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                      ),
              ),
            ),
          ),
        for (final f in files)
          Container(
            constraints: const BoxConstraints(maxWidth: 240),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: PdColors.pc,
              border: Border.all(color: PdColors.onPc.withValues(alpha: .25)),
              borderRadius: BorderRadius.circular(PdRadius.r10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.description_outlined, size: 15, color: PdColors.onPc),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(f, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(PdFontSize.s12_5)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Opens the viewer over everything: [thumb] at once, the full picture from
/// [load] when it comes.
Future<void> showPictureViewer(BuildContext context, {Uint8List? thumb, required Future<Uint8List> Function() load}) =>
    Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: false,
        transitionDuration: const Duration(milliseconds: 120),
        reverseTransitionDuration: const Duration(milliseconds: 100),
        pageBuilder: (_, _, _) => PictureViewer(thumb: thumb, load: load),
        transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
      ),
    );

class PictureViewer extends StatefulWidget {
  const PictureViewer({super.key, this.thumb, required this.load});

  final Uint8List? thumb;
  final Future<Uint8List> Function() load;

  @override
  State<PictureViewer> createState() => _PictureViewerState();
}

class _PictureViewerState extends State<PictureViewer> {
  final _zoom = TransformationController();
  Uint8List? _full;
  String? _error;
  int _try = 0;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  Future<void> _fetch() async {
    final my = ++_try;
    setState(() => _error = null);
    try {
      final b = await widget.load();
      if (!mounted || my != _try) return;
      setState(() => _full = b);
    } catch (e) {
      if (!mounted || my != _try) return;
      setState(() => _error = e is PictureError && e.code == 'offline' ? PictureTexts.offline : PictureTexts.failed);
    }
  }

  void _close() => Navigator.of(context).pop();

  void _toggleZoom(TapUpDetails d) {
    if (_full == null) return;
    if (_zoom.value.getMaxScaleOnAxis() > 1.01) {
      _zoom.value = Matrix4.identity();
    } else {
      const s = 2.5;
      final p = d.localPosition;
      _zoom.value = Matrix4.identity()
        ..translateByDouble(-p.dx * (s - 1), -p.dy * (s - 1), 0, 1)
        ..scaleByDouble(s, s, 1, 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final src = _full ?? widget.thumb;
    final note = _error ?? (_full != null ? PictureTexts.zoom : PictureTexts.loading);
    return Material(
      color: const Color(0xFA000000), // rgba(0,0,0,.98), black in every theme
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _close),
          ),
          if (src != null)
            Positioned.fill(
              child: InteractiveViewer(
                transformationController: _zoom,
                maxScale: 6,
                child: Center(
                  child: GestureDetector(
                    onTapUp: _toggleZoom,
                    child: Image(
                      image: screenPicture(context, src),
                      key: ValueKey(_full != null ? 'full' : 'thumb'),
                      gaplessPlayback: true,
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            top: pad.top + 10,
            right: 12,
            child: Semantics(
              button: true,
              label: 'Close',
              child: GestureDetector(
                onTap: _close,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(color: Color(0xE6282C34), shape: BoxShape.circle),
                  child: const Icon(Icons.close, size: 22, color: Colors.white),
                ),
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: pad.bottom + 14,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(note, textAlign: TextAlign.center, style: _t(PdFontSize.s12_5, color: PdColors.muted)),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: _fetch,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: PdColors.primary,
                      side: const BorderSide(color: PdColors.outline),
                      shape: const StadiumBorder(),
                    ),
                    child: Text(PictureTexts.again, style: _t(PdFontSize.s14, color: PdColors.primary, weight: FontWeight.w500)),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

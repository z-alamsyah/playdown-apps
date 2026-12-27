// A picture file opened from the files (FILE-3 "An image opens in the
// viewer"): `read_image_data_url` (≤ 25 MB on the computer), pinch to
// zoom, the error text with Try again (D-3: the Tauri image viewer).
//
// Owner: W4-C (editor).

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../../../ui/chrome/screen_image.dart';
import '../data/doc_store.dart';
import '../data/editor_files.dart';
import '../data/editor_texts.dart';
import '../../downloads/data/downloads.dart' show downloadsProvider;
import '../../downloads/ui/download_texts.dart';

/// The bytes of a picture on a computer (kept while shown).
final editorImageProvider = FutureProvider.autoDispose.family<Uint8List, DocKey>((ref, key) async {
  final docs = ref.watch(editorDocsProvider(key.computer));
  if (!docs.link.online) {
    // From the project's offline copy, as large as the computer would send.
    final copy = await docs.copied?.call(key.path);
    if (copy != null && copy.size <= 25 * 1024 * 1024) return copy.file.readAsBytes();
  }
  return docs.files.image(key.path);
});

class EditorImageView extends ConsumerWidget {
  const EditorImageView({super.key, required this.docKey});

  final DocKey docKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final img = ref.watch(editorImageProvider(docKey));
    void download() => ref.read(downloadsProvider.notifier).start(docKey.computer, docKey.path);
    return img.when(
      loading: () => Center(child: Text(EditorTexts.loading, style: PdText.small)),
      error: (e, _) => EditorMessage(
        text: editorErrorText(e),
        action: EditorTexts.tryAgain,
        onAction: () => ref.invalidate(editorImageProvider(docKey)),
        onDownload: download,
      ),
      data: (bytes) => InteractiveViewer(
        minScale: .5,
        maxScale: 8,
        child: Center(
          child: Image(
            image: screenPicture(context, bytes),
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => EditorMessage(text: EditorTexts.notText, onDownload: download),
          ),
        ),
      ),
    );
  }
}

/// A centred message with an optional action (loading errors, empty states).
class EditorMessage extends StatelessWidget {
  const EditorMessage({super.key, required this.text, this.action, this.onAction, this.onDownload});

  final String text;
  final String? action;
  final VoidCallback? onAction;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(PdSpace.s24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center, style: PdText.small.copyWith(height: 1.4)),
          if (action != null && onAction != null) ...[
            const SizedBox(height: PdSpace.s12),
            PdButton(action!, onPressed: onAction),
          ],
          if (onDownload != null) ...[
            const SizedBox(height: PdSpace.s12),
            PdButton.tonal(DownloadTexts.download, onPressed: onDownload),
          ],
        ],
      ),
    ),
  );
}

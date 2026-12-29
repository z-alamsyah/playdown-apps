// Phone search page (FILE-4): P7 project card "Search" (search in file
// contents) and P7c app bar 🔍 (file names and contents). Not drawn in the
// design (D-3): `.appbar.back` with the two-line title (folder icon,
// "computer · folder") and the `.search` field, then the results.
//
// A tap opens the file — at the line for a content match — through
// [onOpen]; the integrator pushes the editor route (`/files/:cid/edit`).
//
// Owner: W4-D (search).

import 'package:material_ui/material_ui.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../data/content_search.dart';
import '../data/search_models.dart';
import '../search_texts.dart';
import 'search_view.dart';

class PhoneSearchPage extends StatelessWidget {
  const PhoneSearchPage({
    super.key,
    required this.computerId,
    required this.root,
    required this.onOpen,
    this.mode = SearchMode.contents,
    this.computerName,
    this.folderName,
    this.initialQuery,
    this.controller,
    this.onBack,
    this.timer,
  });

  final String computerId;

  /// The project folder (absolute path on the computer).
  final String root;

  /// [SearchMode.contents] for P7 Search, [SearchMode.all] for P7c 🔍.
  final SearchMode mode;
  final SearchOpen onOpen;

  /// Subtitle parts; the folder defaults to the last part of [root].
  final String? computerName;
  final String? folderName;
  final String? initialQuery;

  /// The field's text, owned by the caller when given (the route keeps it
  /// in its location, W4-DEV-12).
  final TextEditingController? controller;

  /// Back arrow; default pops the route.
  final VoidCallback? onBack;

  /// Debounce timer (tests).
  final SearchTimer? timer;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final folder = folderName ?? searchBaseName(root);
    final subtitle = computerName == null || computerName!.isEmpty ? folder : '$computerName · $folder';
    return Material(
      color: PdColors.bg,
      child: DefaultTextStyle(
        style: PdText.body,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: pad.top),
            PdAppBar(
              title: SearchTexts.title,
              onBack: onBack ?? () => Navigator.maybeOf(context)?.maybePop(),
              subtitle: [PdIcons.folder, subtitle],
            ),
            Expanded(
              child: SearchView(
                computerId: computerId,
                root: root,
                mode: mode,
                onOpen: onOpen,
                initialQuery: initialQuery,
                controller: controller,
                timer: timer,
              ),
            ),
            SizedBox(height: pad.bottom),
          ],
        ),
      ),
    );
  }
}

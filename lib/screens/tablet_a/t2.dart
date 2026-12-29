// T2 · New session dialog
// Owner: tablet_a screen builder. Reference: design/reference/23-T2.png
// State of T1/T3 (dialog); not a route. The folder bar "+" opens it from any
// tablet screen (showNewSessionDialog); T2Screen draws the mockup picture:
// the web-app workspace with the Files rail item on, scrim and the dialog.
// The dialog itself (live data, SESS-5) is in
// lib/features/sessions/ui/tablet/new_session_dialog.dart.
// Owner (wave 2): W2-D.

import 'package:material_ui/material_ui.dart';

import '../../app/shell/tablet_shell.dart' show RailItem;
import '../../data/mock/fixtures.dart';
import '../../features/sessions/ui/tablet/new_session_dialog.dart';
import 'widgets/tablet_scaffold.dart';

export '../../features/sessions/ui/tablet/new_session_dialog.dart' show NewSessionDialog, showNewSessionDialog;

class T2Screen extends StatefulWidget {
  const T2Screen({super.key});

  @override
  State<T2Screen> createState() => _T2ScreenState();
}

class _T2ScreenState extends State<T2Screen> {
  @override
  void initState() {
    super.initState();
    // The dialog is the state this screen shows: open it like the "+" does.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showNewSessionDialog(context);
    });
  }

  @override
  Widget build(BuildContext context) =>
      const TabletScaffold(selected: RailItem.files, folderTabs: Mock.folderTabsT0, child: SizedBox.expand());
}


// Phone "Terminal & editor" page (SET-4), opened from P9. The design draws
// only the tablet version (T6b); per D-3 the phone page reuses the T6b
// sections, one above the other, with the phone's row paddings.
//
// Owner: W5-B (settings + theme).

import 'package:material_ui/material_ui.dart';

import '../../../data/mock/fixtures.dart';
import '../../../screens/phone_c/widgets/common.dart' show PcPage;
import '../../../ui/chrome/chrome.dart';
import '../../terminal/terminal_prefs.dart' show TerminalLayout;
import 'settings_widgets.dart' show settingsBack;
import 'terminal_editor_sections.dart';

class PhoneTerminalEditorPage extends StatelessWidget {
  const PhoneTerminalEditorPage({super.key});

  @override
  Widget build(BuildContext context) {
    return PcPage(
      content: [
        PdAppBar(onBack: () => settingsBack(context), title: Mock.terminalEditorTitle),
        Expanded(
          child: ListView(
            key: const ValueKey('terminal-editor-list'),
            padding: const EdgeInsets.only(bottom: 10),
            children: const [
              TerminalPrefsSection(layout: TerminalLayout.phone, style: SettingsSectionStyle.phone),
              EditorPrefsSection(style: SettingsSectionStyle.phone),
            ],
          ),
        ),
      ],
    );
  }
}

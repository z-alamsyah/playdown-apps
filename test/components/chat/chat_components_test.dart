// Goldens for the chat components (lib/ui/chat). Owner: chat components agent.
//
// Update:  flutter test --update-goldens test/components/chat/
// Compare: python3 tool/compare.py test/goldens/chat_p4.png design/reference/07-P4.png
//          python3 tool/compare.py test/goldens/chat_p4e.png design/reference/12-P4e.png
// (the app bar area is left empty in chat_p4/chat_p4e; it belongs to the
// screen, so only the chat + composer area is meant to match.)
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/app/theme/tokens.dart';
import 'package:playdown_mobile/data/mock/fixtures.dart';
import 'package:playdown_mobile/data/models.dart';
import 'package:playdown_mobile/ui/chat/chat.dart';
import 'package:playdown_mobile/ui/chat/gallery.dart';

import '../../support/golden.dart';

/// Phone screen with the session app bar area left blank (30 status + 60).
Widget _phoneChat(List<ChatItem> items, {ComposerVoice? voice}) => Material(
  color: PdColors.bg,
  child: Column(
    children: [
      const SizedBox(height: PdSize.statusBar + PdSize.appBar),
      Expanded(
        child: ChatList(items: items, physics: const NeverScrollableScrollPhysics()),
      ),
      Composer(modeLabel: Mock.composerMode, modelLabel: Mock.composerModel, voice: voice),
      const SizedBox(height: PdSize.gestureBar),
    ],
  ),
);

Widget _panel(Widget child) => Material(color: PdColors.bg, child: child);

void main() {
  testWidgets('chat_p4: transcript + composer as on P4', (t) async {
    await goldenScreen(t, 'chat_p4', _phoneChat(Mock.chatP4), tablet: false, time: '14:03');
  });

  testWidgets('chat_p4e: voice-on composer as on P4e', (t) async {
    await goldenScreen(
      t,
      'chat_p4e',
      _phoneChat(
        Mock.chatShortNoTool,
        voice: const ComposerVoice(
          timer: Mock.voiceTimer,
          wave: Mock.voiceWave,
          listeningLabel: Mock.voiceListening,
          transcript: Mock.voiceTranscript,
          tentative: Mock.voiceTentative,
        ),
      ),
      tablet: false,
      time: '14:03',
    );
  });

  // T3 chat panel: x 320..1170, y 138..710 of 24-T3.png (850 x 572).
  testWidgets('chat_t3_panel: centred tablet transcript + composer', (t) async {
    await goldenScreen(
      t,
      'chat_t3_panel',
      _panel(
        Column(
          children: [
            Expanded(
              child: ChatList.centered(
                items: Mock.chatTablet,
                maxWidth: 740,
                physics: const NeverScrollableScrollPhysics(),
              ),
            ),
            const Composer(modeLabel: Mock.composerMode, modelLabel: Mock.composerModel, maxWidth: 740),
          ],
        ),
      ),
      size: const Size(850, 572),
    );
  });

  // T4 chat panel: x 330..744, y 138..710 of 29-T4.png (414 x 572).
  testWidgets('chat_t4_panel: split-panel transcript', (t) async {
    await goldenScreen(
      t,
      'chat_t4_panel',
      _panel(
        Column(
          children: [
            Expanded(
              child: ChatList(
                items: Mock.chatT4,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                physics: const NeverScrollableScrollPhysics(),
              ),
            ),
            const Composer(modeLabel: Mock.composerMode, modelLabel: Mock.composerModel),
          ],
        ),
      ),
      size: const Size(414, 572),
    );
  });

  // T3c README preview: x 655..1170, y 185..710 of 26-T3c.png (515 x 525).
  testWidgets('chat_preview: README in the .prev style', (t) async {
    await goldenScreen(
      t,
      'chat_preview',
      _panel(
        const Align(
          alignment: Alignment.topLeft,
          child: MarkdownView(Mock.readmeMarkdown, style: MdStyle.preview, padding: MarkdownView.previewPadding),
        ),
      ),
      size: const Size(515, 525),
    );
  });

  testWidgets('chat_markdown: every markdown element (chat style)', (t) async {
    await goldenScreen(
      t,
      'chat_markdown',
      _panel(
        const Padding(
          padding: EdgeInsets.all(16),
          child: Align(alignment: Alignment.topLeft, child: MarkdownView(chatGalleryMarkdown)),
        ),
      ),
      size: const Size(344, 900),
    );
  });

  testWidgets('chat_parts: tool rows, permission card, composer states', (t) async {
    await goldenScreen(
      t,
      'chat_parts',
      _panel(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  children: [
                    ToolRow(name: 'Bash', detail: 'Check workflow progress'),
                    SizedBox(height: 8),
                    ToolRow(name: 'Bash', detail: 'pnpm test --filter chats', dot: Dot.run),
                    SizedBox(height: 8),
                    ToolRow.workflow(workflow: 'dg-wave', trailing: '12 agents · 1h 2m'),
                    SizedBox(height: 8),
                    ToolRow(
                      name: 'Read',
                      detail: 'a/very/long/path/that/does/not/fit/in/the/row/at/all/file.ts',
                      dot: Dot.off,
                    ),
                    SizedBox(height: 8),
                    PermissionCard(prompt: 'Allow Bash: `pnpm test`?'),
                    SizedBox(height: 16),
                  ],
                ),
              ),
              const Composer(modeLabel: Mock.composerMode, modelLabel: Mock.composerModel, open: ComposerOpen.mode),
              const SizedBox(height: 10),
              const Composer(modeLabel: Mock.composerMode, modelLabel: Mock.composerModel, open: ComposerOpen.attach),
              const SizedBox(height: 10),
              Composer(
                modeLabel: 'Bypass permissions',
                modelLabel: Mock.composerModel,
                bypass: true,
                attachments: [ComposerAttachment(label: 'screenshot.png', onRemove: () {})],
              ),
            ],
          ),
        ),
      ),
      size: const Size(344, 696),
    );
  });

  testWidgets('chat list scrolls and taps', (t) async {
    final tapped = <String>[];
    final sent = <String>[];
    t.view.physicalSize = const Size(344, 300);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      pdTestApp(
        Material(
          color: PdColors.bg,
          child: Column(
            children: [
              Expanded(
                child: ChatList(
                  items: [
                    ...Mock.chatP4,
                    const AssistantMarkdown('See [the docs](https://example.com/docs).'),
                    ...Mock.chatP4,
                  ],
                  onTapLink: tapped.add,
                  onTapTool: (c) => tapped.add('tool:${c.name}'),
                ),
              ),
              Composer(modeLabel: 'Manual', modelLabel: 'Opus 5.5', onSend: sent.add),
            ],
          ),
        ),
      ),
    );
    await t.tap(find.byType(ToolRow).first);
    expect(tapped, ['tool:Bash']);
    await t.scrollUntilVisible(
      find.text('See the docs.', findRichText: true),
      200,
      // Not that of a table in it.
      scrollable: find.descendant(of: find.byType(ChatList), matching: find.byType(Scrollable)).first,
    );
    await t.tapOnText(find.textRange.ofSubstring('the docs'));
    expect(tapped.last, 'https://example.com/docs');
    await t.enterText(find.byType(TextField), 'hello');
    await t.tap(find.byIcon(PdIcons.up));
    expect(sent.last, 'hello');
  });

  testWidgets('chat gallery builds', (t) async {
    t.view.physicalSize = const Size(400, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(pdTestApp(const ChatGallery()));
    expect(find.byType(Composer), findsWidgets);
    expect(t.takeException(), isNull);
  });
}

// Review gallery for the chat components (every component and state on one
// scrolling page). Uses the mock fixtures only to feed the components.

import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../data/mock/fixtures.dart';
import '../../data/models.dart';
import 'chat.dart';

/// Markdown sample covering everything the renderer supports.
const chatGalleryMarkdown =
    '# Heading 1\n\n'
    '## Heading 2\n\n'
    '### Heading 3\n\n'
    'Plain paragraph with **bold**, *italic*, ~~strike~~, `inline code` and a '
    '[link](https://example.com).\n\n'
    '- First bullet\n'
    '- Second bullet with `code`\n'
    '  - Nested bullet\n\n'
    '1. Step one\n'
    '2. Step two\n\n'
    '- [x] Done task\n'
    '- [ ] Open task\n\n'
    '> A quote: the review found a serious issue.\n\n'
    '```ts\n'
    'export function canRead(user, chat) {\n'
    '  return chat.members.includes(user.id);\n'
    '}\n'
    '```\n\n'
    '---\n\n'
    '| Left | Center | Right |\n'
    '|:---|:---:|---:|\n'
    '| a | b | c |\n'
    '| longer cell text | x | 42 |\n';

class ChatGallery extends StatelessWidget {
  const ChatGallery({super.key});

  @override
  Widget build(BuildContext context) {
    Widget label(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Text(text, style: PdText.section),
    );
    return Scaffold(
      backgroundColor: PdColors.bg,
      body: SafeArea(
        child: ListView(
          children: [
            label('Chat transcript (P4)'),
            const SizedBox(
              height: 470,
              child: ChatList(items: Mock.chatP4, physics: NeverScrollableScrollPhysics()),
            ),
            label('Tablet transcript with workflow row (T3)'),
            const SizedBox(
              height: 380,
              child: ChatList(items: Mock.chatTablet, physics: NeverScrollableScrollPhysics()),
            ),
            label('Tool rows'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: const [
                  ToolRow(name: 'Bash', detail: 'Check workflow progress'),
                  SizedBox(height: 8),
                  ToolRow(name: 'Bash', detail: 'pnpm test --filter chats', dot: Dot.run),
                  SizedBox(height: 8),
                  ToolRow.workflow(workflow: 'dg-wave', trailing: '12 agents · 1h 2m'),
                  SizedBox(height: 8),
                  ToolRow(name: 'Edit', detail: 'src/chats/list.ts', dot: Dot.ask),
                ],
              ),
            ),
            label('Permission card'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: PermissionCard(prompt: 'Allow Bash: `pnpm test`?', onAllow: () {}, onDeny: () {}),
            ),
            label('Markdown: chat style'),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: MarkdownView(chatGalleryMarkdown)),
            label('Markdown: preview style (T3c)'),
            const MarkdownView(Mock.readmeMarkdown, style: MdStyle.preview, padding: MarkdownView.previewPadding),
            label('Composer'),
            const Composer(modeLabel: Mock.composerMode, modelLabel: Mock.composerModel),
            label('Composer: mode sheet open'),
            const Composer(modeLabel: Mock.composerMode, modelLabel: Mock.composerModel, open: ComposerOpen.mode),
            label('Composer: bypass + attachment'),
            Composer(
              modeLabel: 'Bypass permissions',
              modelLabel: Mock.composerModel,
              bypass: true,
              attachments: [ComposerAttachment(label: 'screenshot.png', onRemove: () {})],
            ),
            label('Composer: voice on (P4e)'),
            const Composer(
              modeLabel: Mock.composerMode,
              modelLabel: Mock.composerModel,
              voice: ComposerVoice(
                timer: Mock.voiceTimer,
                wave: Mock.voiceWave,
                listeningLabel: Mock.voiceListening,
                transcript: Mock.voiceTranscript,
                tentative: Mock.voiceTentative,
              ),
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }
}

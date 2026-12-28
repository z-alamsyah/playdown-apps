# lib/ui/chat — chat components

**Owner: chat components agent.** Nobody else edits this folder. Screens import
`package:playdown_mobile/ui/chat/chat.dart`.

Built from `design/mockup.html` (CSS rules named in each file) with `PdColors` /
`PdFontSize` / `PdRadius` / `PdSize` from `lib/app/theme/tokens.dart` and icons
from `lib/app/icons.dart`. No mock data inside components; feed them from
`Mock.*` / providers.

| Component | Mockup CSS | Use |
|---|---|---|
| `ChatList(items:, extra:, padding:, maxWidth:, contentPadding:, controller:, physics:, onTapLink:, onTapTool:)` | `.chat` | Phone default padding 6 16 (P4, P4e, P1b, P4a, P5). Tablet split panels: `padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12)` (T3c left; T4 uses vertical 10). |
| `ChatList.centered(items:, maxWidth: 740)` | `.chat` 12 0 + inner max-width 740 (800 on T3d), padding 0 20 | T3, T3d, T3e |
| `chatBlocks(items, …)` | | The same blocks for a custom list |
| `UserBubble(text)` / `UserTime(time)` | `.ububble` / `.utime` | |
| `ToolRow(name:, detail:, dot:, trailing:, onTap:)`, `ToolRow.workflow(workflow:, trailing:)`, `ToolRow.fromItem(ToolCall)` | `.tool` | Workflow row = blue dot + right text |
| `MetaText(text)` | `.meta` | |
| `PermissionCard(prompt:, title:, allowLabel:, denyLabel:, onAllow:, onDeny:)` | `.card.ask` + `.pv` + `.acts` (P1 look, no avatar) | Add to a chat with `ChatList(extra: [PermissionCard(...).block()])` |
| `ChatButton(label:, filled:, onTap:)` | `.btn` / `.btn.fill` | |
| `MarkdownView(source, style:, padding:, onTapLink:)` | `.chat p`, `table.md`, `code.k`, `.prev` | `MdStyle.chat` (14.5/1.5) or `MdStyle.preview` + `MarkdownView.previewPadding` (T3c README) |
| `markdownBlocks(source, style:)`, `MarkdownInline(source, style:)` | | Blocks for lists; inline markdown for one line (card previews) |
| `Composer(modeLabel:, modelLabel:, placeholder:, controller:, open:, bypass:, voice:, attachments:, maxWidth:, margin:, on…)` | `.composer`, `.cb`, `.model(.mode)`, `.send`, `.open`, `.dim`, `.cb.rec`, `.wave`, `.attach` | `voice: ComposerVoice(timer:, wave:, listeningLabel:, transcript:, tentative:)` = P4e; tablet: `maxWidth: 740` (800 on T3d) |
| `ComposerPill`, `ComposerIconButton`, `VoiceRow`, `VoiceWave` | | Pieces of the composer |
| `ChatBlock`, `BlockColumn`, `collapsedGaps` | | CSS margin collapsing |
| `CssText`, `SnapBox` | | Browser line boxes (21.75px lines, not 22) and pixel snapping; reuse for any 1.5-line-height text that must line up with a reference |

Dim a background chat (P4a 0.5, P5 0.55) with `Opacity` in the screen.

## Live chat (chat sync v2, wave 3)

| Component | Use |
|---|---|
| `LiveChatBody(chat:)` | The whole live chat: list, cards, error box, background pill, status line, composer. |
| `LiveChatList(view:, ui:, now:, extra:, …)` / `LiveChatController.revealTurn(ix)` | Bottom-anchored list, day dividers, scroll to a turn. |
| `ChatUiState` + `ChatScope` / `ChatStepsScope` | Open/closed rows, picks, reasons, copy ✓, flash line, 1 s ticks; hooks `onLoadSteps`, `onLoadPicture`, `onOpenLink`, `isOnline`. Rows listen themselves, so the list's row cache stays. |
| `LiveToolRow`, `ChatCodeBlock`, `ChatDiffBlock`, `ChatTodoList` | `.tool` that opens: `$ cmd`, diff, todos (open by default), plan, an agent's rows, result, output. |
| `WorkflowCard`, `AgentRow`, `WorkflowDot` | Workflow card: phases, agents, steps on request (`ui_steps`). |
| `LivePendingCard`, `PendingTexts` | Question / plan / permission cards (`.card.ask`). |
| `TurnBubble`, `TurnTime`, `BubbleAttachments`, `PictureViewer` / `showPictureViewer` | Your message: thumbnails (`ims`), files, command, long-press copy; full picture via `ui_pic`. |
| `ChatErrorBox`, `BackgroundPill`, `BackgroundSheet`, `ChatStatusBar` | Above the composer. |
| `ChatStatusMark` | The small moving picture before the status text (`status_mark.dart`). |
| `liveComposerBuilderProvider`, `LiveComposerInput` | Plug-in point for the composer unit's composer. |
| `chatCommandsProvider`, `chatMetaProvider` | Slash commands (`cmds`) and `meta` of a chat. |
| `live_format.dart` | Pure helpers: `dayBreak`, `chatStatus`, `ChatBackground`, `PendingRequest`, `diffLine`, `safePicBytes`. |

Tests: `test/ui/chat/` (`live_*_test.dart`), engine: `test/data/chat_sync_test.dart`.

Goldens: `test/components/chat/` → `test/goldens/chat_*.png`
(`chat_p4`, `chat_p4e` in the phone frame with the app bar left blank;
`chat_t3_panel`, `chat_t4_panel`, `chat_preview` are panel crops; see the test
file for the crop rectangles of the references).

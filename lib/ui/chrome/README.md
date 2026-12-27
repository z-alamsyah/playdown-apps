# lib/ui/chrome — app chrome components

**Owner: chrome components agent.** Nobody else edits this folder. The same agent also owns
the internals of `lib/app/shell/phone_shell.dart` and `lib/app/shell/tablet_shell.dart`
(their public constructors are frozen: screens already call them).

Build from `design/mockup.html` (CSS rules named below) with `PdColors` / `PdText` /
`PdSize` / `PdRadius` from `lib/app/theme/tokens.dart` and icons from `lib/app/icons.dart`.

| Component | Mockup CSS |
|---|---|
| App bars: title, back + two-line title (with ⌄ and badge), actions | `.appbar`, `.appbar.back`, `.tt`, `.ib`, `.ib.on` |
| Search bar + Filter button | `.search`, `.search .fb` |
| Chips (filter, status dot, selectable, ✕) | `.chips`, `.chip`, `.chip.on`, `.chip .x`, `.d` |
| Section header | `.sec`, `.sec.warn`, `.sec .n`, `.sec .tg` |
| Session card + avatar + status | `.card`, `.card.ask`, `.card.cur`, `.av`, `.av.term`, `.av .st`, `.t`, `.badge`, `.where`, `.pv`, `.acts`, `.time`, `.prog` |
| Buttons | `.btn`, `.btn.fill`, `.btn.tonal`, `.btn.text`, `.btn.sm`, `.full .btn` |
| Bottom nav + badge, FAB, FAB menu | `.nav`, `.pill`, `.bdg`, `.fab`, `.fab.x`, `.fabmenu .mi` |
| Bottom sheet pieces | `.scrim`, `.sheet`, `.handle`, `.sheet h3`, `.sub`, `.lbl`, `.row`, `.row.sel`, `.row .ic`, `.radio`, `.check`, `.seg`, `.tiles`, `.slider`, `.chk`, `.row.danger` |
| Menu | `.menu`, `.menu .red` |
| In-app banner / toast | `.toast`, `.toast .timer`, `.toast-more` |
| Meters | `.mcard`, `.stat`, `.bar`, `.ring`, `.ring.sm`, `.rings`, `.rcap`, `.legend`, `.minibar`, `.proc` |
| Settings | `.set h5`, `.srow`, `.sw`, `.themes`, `.th`, `.note2`, `.offcard`, `.navitem`, `.kbd` |
| Tablet rail | `.rail`, `.ri`, `.pill`, `.rl`, `.rb`, `.rsep` (v5b rules) |
| Folder bar | `.fbar`, `.ptab`, `.ptab .nb`, `.fbar .ti` |
| Mixed session/file tab strip | `.stabs`, `.stab`, `.stab.on`, `.sic`, `.sic i`, `.ext`, `.stab .x`, `.x.dirty`, `.stab.drag`, `.dropline`, `.vsep` |
| Files | `.crumbs`, `.flist .fr`, `.tree`, `.tree .inp`, `.ftabs .ftab`, `.ptabs` |
| Code view | `.code`, `.kw .str .fn .cm`, `.ga .gm .an .fm .fm2`, `.note`, `.etb`, `.tb`, `.findbar`, `.finp`, `.sendbar` |
| Panels | `.panel`, `.rz`, `.phead`, `.dialog`, `.sysdlg`, `.hero`, `.logo` |

Golden tests for components (optional): `test/ui/chrome/`, golden names prefixed `chrome_`.

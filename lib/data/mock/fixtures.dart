// Mock fixtures: every piece of content shown in design/mockup.html, copied
// verbatim (strings, numbers, punctuation such as "·", "…", "✕").
//
// Screens read these through the providers in providers.dart. When a screen
// shows a variant (e.g. a shorter chat on P1b), there is a named fixture for it
// below, so screen builders never retype mockup strings.

import '../models.dart';

abstract final class Mock {
  // ---------------------------------------------------------------- computers
  static const macbook = Computer(
    id: 'macbook',
    name: 'MacBook Kerja',
    online: true,
    link: 'Tailscale',
    access: 'Full access',
    statusLine: 'Connected · Tailscale · Full access',
    shortStatus: 'Tailscale · Full access',
    summary: '5 sessions · 1 needs you · 3 projects',
    cpu: 23,
    ram: 78,
    companionVersion: '0.7.0',
    cores: '10 cores',
    ramUsed: '25.0 / 32 GiB',
    cpuState: 'Normal',
    ramState: 'Busy',
    keepConnected: true,
  );

  static const macMini = Computer(
    id: 'macmini',
    name: 'Mac mini',
    online: true,
    link: 'Wi-Fi',
    access: 'Full access',
    statusLine: 'Connected · Wi-Fi · Full access',
    shortStatus: 'Wi-Fi · Full access',
    summary: '2 sessions · 1 needs you · 2 projects',
    cpu: 91,
    ram: 44,
    keepConnected: true,
  );

  static const linuxBox = Computer(
    id: 'linux',
    name: 'Linux box',
    online: false,
    link: '',
    access: 'View only',
    statusLine: 'Offline since 13:10 · View only',
    shortStatus: 'Offline · View only',
    offlineSince: '13:10',
    keepConnected: false,
  );

  static const computers = [macbook, macMini, linuxBox];

  /// T5 detail subtitle.
  static const macbookDetailLine =
      'Connected through Tailscale · Full access · Companion 0.7.0';

  /// T2 computer picker subtitles.
  static const newSessionComputerSub = {
    'macbook': 'Tailscale',
    'macmini': 'Wi-Fi',
    'linux': 'offline',
  };

  // ------------------------------------------------------------------ folders
  static const webApp = Folder(
    id: 'web-app',
    name: 'web-app',
    path: '~/work/web-app',
    computerId: 'macbook',
    branch: 'feat/chats',
    sessionCount: 4,
    needsYouCount: 1,
  );
  static const playdownMb = Folder(
    id: 'playdown-mb',
    name: 'playdown',
    path: '~/oss/playdown',
    computerId: 'macbook',
    branch: 'main',
    sessionCount: 1,
  );
  static const apiGateway = Folder(
    id: 'api-gateway',
    name: 'api-gateway',
    path: '~/work/api-gateway',
    computerId: 'macbook',
    sessionCount: 0,
    open: false,
    recent: true,
  );
  static const playdownMini = Folder(
    id: 'playdown',
    name: 'playdown',
    path: '~/oss/playdown',
    computerId: 'macmini',
    sessionCount: 2,
    needsYouCount: 1,
  );
  static const playdownRemote = Folder(
    id: 'playdown-remote',
    name: 'playdown-remote',
    path: '~/oss/playdown-remote',
    computerId: 'macmini',
    sessionCount: 1,
  );
  static const dotfiles = Folder(
    id: 'dotfiles',
    name: 'dotfiles',
    path: '~/dotfiles',
    computerId: 'macmini',
    open: false,
    recent: true,
  );

  static const folders = [webApp, playdownMb, apiGateway, playdownMini, playdownRemote, dotfiles];

  // ----------------------------------------------------------------- sessions
  static const projectModuleRevamp = Session(
    id: 'project-module-revamp',
    title: 'Project module revamp',
    shortTitle: 'Project module…',
    kind: SessionKind.agent,
    status: SessionStatus.needsYou,
    computerId: 'macbook',
    folderId: 'web-app',
    badge: 'UI',
    preview: 'Allow Bash: `pnpm test`?',
    time: 'now',
  );
  static const wave2Build = Session(
    id: 'wave-2-build',
    title: 'Wave 2 build',
    kind: SessionKind.agent,
    status: SessionStatus.working,
    computerId: 'macbook',
    folderId: 'web-app',
    badge: 'UI',
    preview: 'Workflow dg-wave · phase 3 of 7 · 1h 2m',
    previewMuted: true,
    progress: 0.43,
  );
  static const pnpmDev = Session(
    id: 'pnpm-dev',
    title: 'pnpm dev',
    kind: SessionKind.terminal,
    status: SessionStatus.working,
    computerId: 'macbook',
    folderId: 'web-app',
    time: 'now',
  );
  static const releaseNotes = Session(
    id: 'release-notes',
    title: 'Release notes',
    kind: SessionKind.agent,
    status: SessionStatus.needsYou,
    computerId: 'macmini',
    folderId: 'playdown',
    preview: 'Asks: "Ship 1.0.1 to the store?"',
    time: '2m',
  );
  static const claudeMini = Session(
    id: 'claude-mini',
    title: 'claude',
    kind: SessionKind.agent,
    status: SessionStatus.working,
    computerId: 'macmini',
    folderId: 'playdown-remote',
  );
  static const apiTests = Session(
    id: 'api-tests',
    title: 'api tests',
    kind: SessionKind.terminal,
    status: SessionStatus.idle,
    computerId: 'macbook',
    folderId: 'api-gateway',
  );

  static const sessions = [projectModuleRevamp, wave2Build, pnpmDev, releaseNotes, claudeMini, apiTests];

  /// P1 (filtered to MacBook Kerja + web-app): section counts as shown.
  static const p1Filters = ['MacBook Kerja', 'web-app'];
  static const p1FilterButton = 'Filter · 2';
  static const p1NeedsYou = [projectModuleRevamp];
  static const p1Working = [wave2Build, pnpmDev];
  static const p1IdleCount = 1;

  /// T1 (no filter).
  static const t1NeedsYou = [projectModuleRevamp, releaseNotes];
  static const t1Working = [wave2Build, pnpmDev, claudeMini];
  static const t1IdleCount = 2;

  /// Home badge on the phone nav (Sessions) and tablet rail (Home).
  static const needsYouBadge = 2;

  /// P4a "Open sessions · 6" chips: (label, dot, selected).
  static const openSessionChips = [
    ('Project module revamp', Dot.ask, false),
    ('Wave 2 build', Dot.run, true),
    ('pnpm dev', Dot.run, false),
    ('Release notes · Mac mini', Dot.ask, false),
    ('claude · Mac mini', Dot.run, false),
    ('api tests', Dot.off, false),
  ];
  static const openSessionsLabel = 'Open sessions · 6';

  // ------------------------------------------------------------------- P0
  static const welcomeTitle = 'Welcome to Playdown';
  static const welcomeBody = 'Watch and answer your Claude and terminal sessions from your phone.';
  static const welcomeButton = 'Pair a computer';
  static const logoLetter = 'P';
  static const notifDialogTitle = ('Allow ', 'Playdown', ' to send you notifications?');
  static const notifAllow = 'Allow';
  static const notifDeny = "Don't allow";

  // ------------------------------------------------------------- P2 filter
  static const filterTitle = 'Filter';
  static const filterReset = 'Reset';
  static const filterStatusLabel = 'Status';
  /// (label, selected)
  static const filterStatus = [('Needs you', true), ('Working', true), ('Idle', false)];
  static const filterTreeLabel = 'Computers and folders';
  /// Computers: (name, checked, online, expanded, offlineTag)
  static const filterComputers = [
    ('MacBook Kerja', true, true, true, null),
    ('Mac mini', false, true, false, null),
    ('Linux box', false, false, false, 'offline'),
  ];
  /// Folders under MacBook Kerja: (name, 'path · count', checked)
  static const filterFolders = [
    ('web-app', '~/work/web-app · 4', true),
    ('playdown', '~/oss/playdown · 1', false),
    ('api-gateway', '~/work/api-gateway · 0', false),
  ];
  static const filterApply = 'Show 3 sessions';

  // -------------------------------------------------------- P3 new session
  static const newSessionTitle = 'New session';
  static const whereLabel = 'Where';
  static const whereFolder = 'web-app';
  static const whereSub = 'MacBook Kerja · ~/work/web-app';
  static const whereChange = 'Change';
  static const whatLabel = 'What do you need?';
  static const kindAgent = 'Agent';
  static const kindTerminal = 'Terminal';
  static const resumeLabel = 'Resume in web-app';
  static const resumeAll = 'All';
  static const startAgent = 'Start agent';
  static const cancel = 'Cancel';
  static const resumeRecent = [
    ResumeEntry(title: 'Project module revamp', subtitle: 'Yesterday 21:40 · 142 messages'),
    ResumeEntry(title: 'Fix pagination on chats list', subtitle: 'Mon · 38 messages'),
    ResumeEntry(title: 'Wave 1 release notes', subtitle: 'Dec 19 · 12 messages'),
  ];

  // ------------------------------------------------------- P3b where picker
  static const wherePickerTitle = 'Where';
  static const computerLabel = 'Computer';
  /// (name, online, selected)
  static const wherePickerComputers = [
    ('MacBook Kerja', true, false),
    ('Mac mini', true, true),
    ('Linux box', false, false),
  ];
  static const openOnLabel = 'Open on Mac mini';
  /// (name, path, trailing, selected)
  static const wherePickerOpen = [
    ('playdown', '~/oss/playdown', '2 sessions', true),
    ('playdown-remote', '~/oss/playdown-remote', '1 session', false),
  ];
  static const recentLabel = 'Recent';
  static const wherePickerRecent = [('dotfiles', '~/dotfiles')];
  static const anotherFolder = 'Another folder…';
  static const usePlaydown = 'Use playdown';

  // ------------------------------------------------------------ P3c resume
  static const resumeTitle = 'Resume a session';
  static const resumeSubtitle = 'MacBook Kerja · web-app';
  static const resumeSearch = 'Search messages';
  static const resumeAllEntries = [
    ResumeEntry(
      group: 'Yesterday',
      title: 'Project module revamp',
      subtitle: '',
      firstMessage: '"bikin modul project baru sesuai PRD…"',
      detail: '21:40 · 142 messages · feat/projects',
    ),
    ResumeEntry(
      group: 'This week',
      title: 'Fix pagination on chats list',
      subtitle: '',
      firstMessage: '"page 2 kosong padahal ada 40 chat"',
      detail: 'Mon · 38 messages · fix/chats-page',
    ),
    ResumeEntry(
      group: 'This week',
      title: 'Wave 2 build',
      subtitle: '',
      firstMessage: '"jalankan dg-wave untuk wave 2"',
      detail: 'Sun · 410 messages · feat/chats',
      open: true,
    ),
    ResumeEntry(
      group: 'Earlier',
      title: 'Wave 1 release notes',
      subtitle: '',
      firstMessage: '"rangkum perubahan wave 1"',
      detail: 'Dec 19 · 12 messages · main',
    ),
    ResumeEntry(
      group: 'Earlier',
      title: 'Set up Playwright',
      subtitle: '',
      firstMessage: '"pasang playwright dan 1 test login"',
      detail: 'Dec 12 · 64 messages · main',
    ),
  ];
  static const resumeOpenTag = 'open';

  // ------------------------------------------------------------ P4 session
  static const sessionHeaderSub = 'MacBook Kerja · web-app';
  static const composerPlaceholder = 'Message Claude…';
  static const composerMode = 'Manual';
  static const composerModel = 'Opus 5.5';

  static const _userAsk = UserMessage('udah sampe mana?', time: '14:00');
  static const _toolCheck = ToolCall(name: 'Bash', detail: 'Check workflow progress');
  static const _checked = 'Checked at 14:01: **phase 4 (Chats)** is being checked.';
  static const _meta = MetaLine(r'14:01 · 28s · $0.42 total');

  /// P4 full chat (includes the 4-row markdown table).
  static const chatP4 = <ChatItem>[
    _userAsk,
    _toolCheck,
    AssistantMarkdown('$_checked\n\n'
        '| Step | Status |\n'
        '|---|---|\n'
        '| Merge phase 6 into phase 4 | ✅ 13:58 |\n'
        '| Code review | ✅ |\n'
        '| Tests | 🔄 running |\n'
        '| Fix findings, merge | ⏳ |\n\n'
        '**The review found a serious issue**, fixed before merge: a private chat could still be read in *two* indirect ways.'),
    _meta,
  ];

  /// P1b background chat (2-row table).
  static const chatShortWithTool = <ChatItem>[
    _userAsk,
    _toolCheck,
    AssistantMarkdown('$_checked\n\n'
        '| Step | Status |\n'
        '|---|---|\n'
        '| Code review | ✅ |\n'
        '| Tests | 🔄 running |'),
    _meta,
  ];

  /// P4e background chat (no tool row, 2-row table).
  static const chatShortNoTool = <ChatItem>[
    _userAsk,
    AssistantMarkdown('$_checked\n\n'
        '| Step | Status |\n'
        '|---|---|\n'
        '| Code review | ✅ |\n'
        '| Tests | 🔄 running |'),
    _meta,
  ];

  /// P4a dimmed background chat.
  static const chatP4a = <ChatItem>[_userAsk, _toolCheck, AssistantMarkdown(_checked)];

  /// P5 dimmed background chat (bubble without time).
  static const chatP5 = <ChatItem>[
    UserMessage('udah sampe mana?'),
    _toolCheck,
    AssistantMarkdown(_checked),
  ];

  /// Tablet chat (T3, T3c, T3d, T3e): 3-row table, finding, workflow row.
  static const chatTablet = <ChatItem>[
    _userAsk,
    _toolCheck,
    AssistantMarkdown('$_checked\n\n'
        '| Step | Status |\n'
        '|---|---|\n'
        '| Code review | ✅ |\n'
        '| Security review | ✅ |\n'
        '| Tests | 🔄 running |\n\n'
        'Two findings in `src/chats/list.ts:58` are being fixed.'),
    ToolCall(name: 'Workflow', detail: 'dg-wave', dot: Dot.run, trailing: '12 agents · 1h 2m'),
  ];

  /// T4 chat.
  static const chatT4 = <ChatItem>[
    UserMessage('jalankan test chats lagi'),
    ToolCall(name: 'Bash', detail: 'pnpm test --filter chats', dot: Dot.run),
    AssistantMarkdown('Running the chats tests. The dev server output is in the right panel.'),
  ];

  // P4b add sheet
  static const addTitle = 'Add to message';
  /// (label, sprite id)
  static const addTiles = [('Photos', 'photo'), ('Camera', 'camera'), ('Project file', 'folder'), ('Device file', 'upload')];

  // P4c modes
  static const modeTitle = 'Mode';
  static const modeSub = 'For this session. Claude asks less as you go down.';
  static const modes = [
    ModeOption('manual', 'Manual', 'Asks before edits and most commands', 'shield'),
    ModeOption('accept-edits', 'Accept edits', 'Edits and deletes project files without asking', 'edit'),
    ModeOption('plan', 'Plan', 'Explores and presents a plan before editing', 'list'),
    ModeOption('auto', 'Auto', 'Runs what it judges lower-risk, rarely asks', 'spark'),
    ModeOption('bypass', 'Bypass permissions', 'Runs even dangerous commands without asking', 'shield', danger: true),
  ];
  static const selectedMode = 'manual';

  // P4d models
  static const modelTitle = 'Model';
  static const models = [
    ModelOption('Opus 5.5', 'Most capable, for hard work'),
    ModelOption('Sonnet 5.5', 'Fast and capable, for everyday work'),
    ModelOption('Haiku 5.5', 'Fastest, for quick answers'),
  ];
  static const selectedModel = 'Opus 5.5';
  static const earlierVersions = 'Earlier versions';
  static const effortLabel = 'Effort · High';
  static const effortAuto = 'Auto';
  static const effortLevels = ['Low', 'Medium', 'High', 'Extra high', 'Max'];
  static const effortSelected = 2; // High

  // P4e voice
  static const voiceTimer = '● 0:07';
  static const voiceListening = 'Listening…';
  static const voiceTranscript = 'cek lagi test chats, terus kasih tau ';
  static const voiceTentative = 'hasilnya';
  static const voiceWave = <double>[8, 14, 22, 12, 18, 26, 16, 9, 20, 24, 11, 6, 15, 21, 10, 5, 4, 4];

  // P5 session menu: (label, sprite id, danger); null = divider
  static const sessionMenu = <(String, String, bool)?>[
    ('Rename', 'edit', false),
    ('Meters', 'speed', false),
    ('Mute alerts', 'mute', false),
    null,
    ('Stop', 'stop', false),
    ('Close session', 'close', true),
  ];

  // P5b session meters
  static const metersTitle = 'Meters';
  static const metersSubtitle = 'Wave 2 build · MacBook Kerja';
  static const thisSession = 'This session';
  static const sessionMeters = SessionMeters(
    tokens: '240k',
    cost: r'$0.42',
    running: '1h 2m',
    contextUsed: 68,
    agentsLine: '9 agents running in the workflow',
  );
  static const statLabels = ['tokens', 'cost', 'running'];
  static const contextUsedLabel = 'Context used';
  static const more = 'More';
  static const claudeLimitsTitle = 'Claude limits';
  static const claudeLimits = ClaudeLimits(
    fiveHour: 72,
    fiveHourResets: 'resets in 2h 10m',
    weekly: 41,
    codexLine: 'Codex · not logged in · ',
  );
  static const fiveHourLabel = '5-hour';
  static const weeklyLabel = 'Weekly';
  static const codexLogin = 'Log in';

  // ------------------------------------------------------------ P6 / P7
  static const computersTitle = 'Computers';
  static const addComputer = 'Add computer';
  static const retry = 'Retry';
  static const computerTabs = ['Projects', 'Meters', 'Sessions'];
  static const filesAction = 'Files';
  static const searchAction = 'Search';
  static const newAction = 'New';
  static const openAction = 'Open';
  static const openAnotherFolder = 'Open another folder…';
  /// P7 folder cards: (folder, branch line)
  static const p7BranchLines = {
    'web-app': 'feat/chats · 4 sessions · 1 needs you',
    'playdown-mb': 'main · 1 session',
  };

  // P7b
  static const meterLegend = ['Normal <60%', 'Busy 60–85%', 'High >85%'];
  static const topProcesses = 'Top processes';
  static const topProcessesSort = 'CPU ▾';
  static const processes = [
    ProcessUsage('node · pnpm dev', 62),
    ProcessUsage('claude', 12),
    ProcessUsage('Chrome Helper', 9),
  ];

  // P7c files page
  static const filesBranch = 'feat/chats';
  static const crumbs = ['web-app', 'src', 'chats'];
  static const filesInChats = [
    FileEntry(name: 'components', isDir: true, meta: '6 items'),
    FileEntry(name: '__tests__', isDir: true, meta: '3 items'),
    FileEntry(name: 'api.ts', meta: '4.1 KB · 14:01', git: GitMark.modified),
    FileEntry(name: 'export.ts', meta: '2.3 KB · Mon'),
    FileEntry(name: 'list.ts', meta: '3.8 KB · 13:58', git: GitMark.modified),
    FileEntry(name: 'privacy.ts', meta: '1.2 KB · 13:40', git: GitMark.untracked),
    FileEntry(name: 'README.md', meta: '0.9 KB · Dec 19'),
  ];
  /// FAB menu: (label, sprite id), top to bottom.
  static const filesFabMenu = [
    ('Upload from phone', 'upload'),
    ('New folder', 'newfolder'),
    ('New file', 'newfile'),
  ];

  // P8 editor + outline
  static const editorFile = 'list.ts';
  static const editorPath = 'web-app › src › chats';
  static const editorTabs = ['README.md', 'list.ts', 'api.ts'];
  static const editorActiveTab = 1;
  static const outlineTitle = 'Outline';
  static const outlineP8 = [
    OutlineSymbol('listChats', line: 4, selected: true),
    OutlineSymbol('canRead', line: 22, depth: 1),
    OutlineSymbol('exportCompany', line: 41),
    OutlineSymbol('filterPrivate', line: 58, depth: 1),
    OutlineSymbol('searchMessages', line: 77),
  ];
  static const codeListTs = [
    CodeLine(1, [
      CodeToken('import', CodeTokenKind.keyword),
      CodeToken(' { db } '),
      CodeToken('from', CodeTokenKind.keyword),
      CodeToken(' '),
      CodeToken('"../db"', CodeTokenKind.string),
      CodeToken(';'),
    ]),
    CodeLine(2, []),
    CodeLine(3, [CodeToken('// A page of chats the user may read.', CodeTokenKind.comment)]),
    CodeLine(4, [
      CodeToken('export async function', CodeTokenKind.keyword),
      CodeToken(' '),
      CodeToken('listChats', CodeTokenKind.function),
      CodeToken('(user, page) {'),
    ]),
    CodeLine(5, [
      CodeToken('  '),
      CodeToken('const', CodeTokenKind.keyword),
      CodeToken(' rows = '),
      CodeToken('await', CodeTokenKind.keyword),
      CodeToken(' db.chats.find({'),
    ]),
    CodeLine(6, [CodeToken('    members: user.id,')]),
    CodeLine(7, [CodeToken('  });')]),
  ];

  // ------------------------------------------------------------ P9 settings
  static const settingsTitle = 'Settings';
  static const notificationsHeader = 'Notifications';
  static const notificationsHelp =
      'While Playdown is open, alerts show as a banner inside the app. Phone notifications are only sent when the app is in the background.';
  static const notificationsOffTitle = 'Notifications are off';
  static const notificationsOffBody = "You won't hear when a session needs you.";
  static const turnOn = 'Turn on';
  /// (title, subtitle, sprite id, on, dimmed, trailing chevron instead of switch)
  static const notificationRows = [
    ('Needs you', 'A terminal or agent is waiting for an answer.', 'bell', true, true, false),
    ('Finished', 'A session that was working has stopped.', 'bell', true, true, false),
    ('Details on the lock screen', 'Off: only "A session needs you".', 'info', false, true, false),
    ('Muted projects', '2 muted', 'mute', false, false, true),
  ];
  static const stayingConnectedHeader = 'Staying connected';
  static const keepConnectedTitle = 'Keep connected in the background';
  static const keepConnectedSub = '2 of 3 computers connected now';
  static const batteryNote = 'Battery optimisation may stop the connection. ';
  static const batteryLink = 'Open battery settings';
  static const appearanceHeader = 'Appearance';
  static const themes = ['Auto', 'Dark', 'Dimmed', 'Light'];
  static const selectedTheme = 'Auto';
  static const wallpaperTitle = 'Wallpaper colours';
  static const wallpaperSub = 'Accent colour follows your Android wallpaper.';
  static const wallpaperSubTablet = 'Accent colour follows your Android wallpaper (Material You).';
  static const terminalEditorTitle = 'Terminal & editor';
  static const terminalEditorSub = 'Text size, keys row, cursor, word wrap';
  static const aboutHeader = 'About';
  static const aboutTitle = 'Playdown 1.0.0';
  static const aboutSub = 'Build 1000001';
  static const licences = 'Open-source licences';

  // ------------------------------------------------------- notifications
  static const toastP1b = InAppNotification(
    title: 'Project module revamp needs you',
    where: 'MacBook Kerja · web-app',
    status: SessionStatus.needsYou,
    kind: SessionKind.agent,
    preview: 'Allow Bash: `pnpm test`?',
  );
  static const toastMoreP1b = '+1 more · Release notes finished';
  static const toastsT3e = [
    InAppNotification(
      title: 'Release notes needs you',
      where: 'Mac mini · playdown',
      status: SessionStatus.needsYou,
      kind: SessionKind.agent,
      preview: 'Asks: "Ship 1.0.1 to the store?"',
    ),
    InAppNotification(
      title: 'api tests finished',
      where: 'MacBook Kerja · api-gateway',
      status: SessionStatus.finished,
      kind: SessionKind.terminal,
      timerProgress: 0.6,
    ),
  ];

  // ------------------------------------------------------------- tablet
  static const folderTabs = [
    FolderTab('web-app', 'MacBook Kerja', count: 1),
    FolderTab('playdown', 'Mac mini', count: 1),
    FolderTab('playdown-remote', 'Mac mini'),
  ];

  /// Rail items top to bottom: (label, sprite id). null = separator, 'spacer' = flex gap.
  static const railTop = [('Home', 'home')];
  static const railPanels = [('Files', 'file'), ('Search', 'search'), ('Meters', 'speed'), ('Outline', 'list')];
  static const railToggles = [('Split', 'split'), ('Hide bar', 'topbar')];
  static const railShowBar = 'Show bar';
  static const railBottom = [('Computers', 'pc'), ('Settings', 'gear')];

  static const t1Title = 'Sessions';
  static const t1Search = 'Search sessions';
  static const t1Filter = 'Filter';
  static const sectionNeedsYou = 'Needs you';
  static const sectionWorking = 'Working';
  static const sectionIdle = 'Idle';
  static const show = 'Show';

  /// T2 dialog folder picker: (name, path, selected)
  static const t2Folders = [('web-app', '~/work/web-app', true), ('playdown', '~/oss/playdown', false)];
  static const folderLabel = 'Folder';

  /// T3 tree (Files panel, header "WEB-APP").
  static const treeHeader = 'WEB-APP';
  static const treeT3 = [
    FileEntry(name: 'src', isDir: true),
    FileEntry(name: 'chats', isDir: true, depth: 1),
    FileEntry(name: 'privacy.test.ts', depth: 2, editing: true),
    FileEntry(name: 'list.ts', depth: 2, git: GitMark.modified),
    FileEntry(name: 'api.ts', depth: 2, git: GitMark.modified),
    FileEntry(name: 'export.ts', depth: 2),
    FileEntry(name: 'db', isDir: true, depth: 1),
    FileEntry(name: 'README.md'),
    FileEntry(name: 'package.json'),
  ];

  // T3 tab strips
  static const _tWave = WorkspaceTab(kind: WorkspaceTabKind.agent, label: 'Wave 2 build', badge: 'UI', dot: Dot.run);
  static const _tWaveOn = WorkspaceTab(
      kind: WorkspaceTabKind.agent, label: 'Wave 2 build', badge: 'UI', dot: Dot.run, active: true);
  static const _tProject = WorkspaceTab(kind: WorkspaceTabKind.agent, label: 'Project module…', dot: Dot.ask);
  static const _tProjectShort = WorkspaceTab(kind: WorkspaceTabKind.agent, label: 'Project…', dot: Dot.ask);
  static const _tPnpm = WorkspaceTab(kind: WorkspaceTabKind.terminal, label: 'pnpm dev', dot: Dot.run);
  static const _tListTs = WorkspaceTab(kind: WorkspaceTabKind.file, label: 'list.ts', ext: 'TS');
  static const _tReadme = WorkspaceTab(kind: WorkspaceTabKind.file, label: 'README.md', ext: 'MD');
  static const _tAdd = WorkspaceTab(kind: WorkspaceTabKind.add);

  /// T3: README.md is being dragged (drawn floating), drop line after "Project module…".
  static const tabsT3 = [_tWaveOn, _tProject, _tPnpm, _tListTs, _tAdd];
  static const tabsT3Dragged = _tReadme;

  static const tabsT3b = [
    _tWave,
    _tProject,
    _tPnpm,
    WorkspaceTab(kind: WorkspaceTabKind.file, label: 'list.ts', ext: 'TS', active: true, dirty: true),
    _tReadme,
    _tAdd,
  ];
  static const tabsT3cLeft = [_tWaveOn, _tProjectShort, _tAdd];
  static const tabsT3cRight = [
    WorkspaceTab(kind: WorkspaceTabKind.file, label: 'README.md', ext: 'MD', active: true),
    _tListTs,
    _tPnpm,
    _tAdd,
  ];
  static const tabsT3d = [
    WorkspaceTab(kind: WorkspaceTabKind.folderLabel, label: 'web-app'),
    _tWaveOn,
    _tProject,
    _tPnpm,
    _tListTs,
    _tReadme,
    _tAdd,
  ];
  static const tabsT3e = [_tWaveOn, _tProject, _tPnpm, _tListTs, _tAdd];
  static const tabsT4Left = [_tWaveOn, _tProjectShort, _tAdd];
  static const tabsT4Right = [
    WorkspaceTab(kind: WorkspaceTabKind.terminal, label: 'pnpm dev', dot: Dot.run, active: true),
    _tAdd,
  ];

  /// T0 legend examples (each a single active tab) and the chosen strip.
  static const tabsT0Legend = [
    WorkspaceTab(kind: WorkspaceTabKind.agent, label: 'Wave 2 build', badge: 'UI', dot: Dot.run, active: true),
    WorkspaceTab(kind: WorkspaceTabKind.terminal, label: 'pnpm dev', dot: Dot.run, active: true),
    WorkspaceTab(kind: WorkspaceTabKind.file, label: 'list.ts', ext: 'TS', active: true),
    WorkspaceTab(kind: WorkspaceTabKind.file, label: 'list.ts', ext: 'TS', active: true, dirty: true),
  ];
  static const tabsT0Strip = [
    _tWaveOn,
    WorkspaceTab(kind: WorkspaceTabKind.agent, label: 'Project module revamp', dot: Dot.ask),
    _tPnpm,
    _tListTs,
    _tReadme,
    _tAdd,
  ];
  static const folderTabsT0 = [
    FolderTab('web-app', 'MacBook Kerja', count: 1, active: true),
    FolderTab('playdown', 'Mac mini', count: 1),
    FolderTab('playdown-remote', 'Mac mini'),
  ];

  // T3b editor
  static const editorModes = ['Edit', 'Preview'];
  /// (label, sprite id, on)
  static const editorTools = [
    ('Annotate', 'comment', true),
    ('Find', 'search', true),
    ('Go to line', 'hash', false),
    ('Changes', 'diff', false),
  ];
  static const save = 'Save';
  static const findQuery = 'canRead';
  static const findCount = '2 of 4';
  static const replacePlaceholder = 'Replace with…';
  static const replace = 'Replace';
  static const replaceAll = 'All';
  static const outlinePanelHeader = 'OUTLINE · LIST.TS';
  static const outlineT3b = [
    OutlineSymbol('listChats'),
    OutlineSymbol('canRead', selected: true),
    OutlineSymbol('filterPrivate'),
    OutlineSymbol('exportCompany'),
    OutlineSymbol('searchMessages'),
  ];
  static const codeCanRead = [
    CodeLine(51, []),
    CodeLine(52, [CodeToken('// Members only: a private chat is never listed.', CodeTokenKind.comment)]),
    CodeLine(53, [
      CodeToken('export function', CodeTokenKind.keyword),
      CodeToken(' '),
      CodeToken('canRead', CodeTokenKind.function, FindMark.current),
      CodeToken('(user, chat) {'),
    ]),
    CodeLine(54, [
      CodeToken('  '),
      CodeToken('if', CodeTokenKind.keyword),
      CodeToken(' (!chat.private) '),
      CodeToken('return true', CodeTokenKind.keyword),
      CodeToken(';'),
    ], mark: LineMark.gitModified),
    CodeLine(55, [
      CodeToken('  '),
      CodeToken('if', CodeTokenKind.keyword),
      CodeToken(' (chat.archived) '),
      CodeToken('return false', CodeTokenKind.keyword),
      CodeToken(';'),
    ], mark: LineMark.gitAdded),
    CodeLine(56, [
      CodeToken('  '),
      CodeToken('return', CodeTokenKind.keyword),
      CodeToken(' chat.members.includes(user.id);'),
    ]),
    CodeLine(57, [CodeToken('}')]),
    CodeLine(58, []),
    CodeLine(59, [
      CodeToken('export function', CodeTokenKind.keyword),
      CodeToken(' '),
      CodeToken('filterPrivate', CodeTokenKind.function),
      CodeToken('(user, rows) {'),
    ], mark: LineMark.annotated, note: (
      'Note · line 59',
      'Also drop chats the user left; they still show up after leaving.'
    )),
    CodeLine(60, [
      CodeToken('  '),
      CodeToken('return', CodeTokenKind.keyword),
      CodeToken(' rows.filter((c) => '),
      CodeToken('canRead', CodeTokenKind.function, FindMark.match),
      CodeToken('(user, c));'),
    ]),
    CodeLine(61, [CodeToken('}')]),
  ];
  static const sendBarText = '2 notes in 1 file';
  static const sendBarClear = 'Clear';
  static const sendBarSend = 'Send to Wave 2 build ▾';

  /// T3c README preview (Markdown).
  static const readmeMarkdown = '# web-app\n\n'
      'The company chat app: web client, API and workers.\n\n'
      '## Run it\n\n'
      '- `pnpm install`\n'
      '- `pnpm dev`, then open localhost:5173\n\n'
      '## Chats\n\n'
      '| Kind | Who can read |\n'
      '|---|---|\n'
      '| Public | Everyone in the company |\n'
      '| Private | Members only |\n';

  // T4
  static const metersPanelHeader = 'METERS · MACBOOK KERJA';
  static const t4SessionLine = r'240k · $0.42';
  static const t4ContextLabel = 'Context';
  static const t4LimitTitle = 'Claude · 5-hour';
  static const t4LimitSub = 'resets in 2h 10m · weekly 41%';
  static const terminalT4 = [
    TermLine([('  ', TermRole.plain), ('VITE v6.2', TermRole.ok), ('  ready in 412 ms', TermRole.plain)]),
    TermLine([('  ➜  Local:   http://localhost:5173/', TermRole.plain)]),
    TermLine([('  ', TermRole.plain), ('14:03:12', TermRole.faint), (' [hmr] update /src/chats/list.ts', TermRole.plain)]),
    TermLine([
      ('  ', TermRole.plain),
      ('14:03:40', TermRole.faint),
      (' GET /api/chats?page=2 ', TermRole.plain),
      ('200', TermRole.ok),
      (' 38ms', TermRole.plain),
    ]),
    TermLine([
      ('  ', TermRole.plain),
      ('14:03:41', TermRole.faint),
      (' GET /api/chats/91 ', TermRole.plain),
      ('403', TermRole.danger),
      (' 4ms', TermRole.plain),
    ]),
  ];
  static const terminalKeys = ['ctrl', 'esc', 'tab', '↑', '↓', '^C'];

  // T5
  static const addShort = 'Add';
  static const rename = 'Rename';
  static const forget = 'Forget';
  static const keepConnectedTabletSub = 'Alerts from this computer when the app is closed';
  static const t5FolderLines = {
    'web-app': ('~/work/web-app · feat/chats', '4 sessions · 1 needs you'),
    'playdown-mb': ('~/oss/playdown · main', '1 session'),
  };
  static const newWithPlus = '+ New';

  // T6 / T6b settings
  /// (label, sprite id, trailing)
  static const settingsNav = [
    ('Notifications', 'bell', 'on'),
    ('Staying connected', 'link', '2 of 3'),
    ('Appearance', 'palette', null),
    ('Terminal & editor', 'kbd', null),
    ('Muted projects', 'mute', '2'),
    ('About', 'info', '1.0.0'),
  ];
  static const themeHeader = 'Theme';
  static const themeAutoNote = 'Auto follows the time of day, the same as on the computer.';
  static const terminalHeader = 'Terminal';
  static const editorHeader = 'Editor';
  static const textSize = 'Text size';
  static const textSizeValue = '13 px';
  static const extraKeysTitle = 'Extra keys row';
  static const extraKeysSub = 'Keys above the keyboard';
  static const extraKeys = ['esc', 'tab', 'ctrl', 'alt', '↑', '↓', '←', '→', '^C'];
  static const extraKeysEdit = 'Edit';
  static const cursorTitle = 'Cursor';
  static const cursorOptions = ['Block', 'Bar', 'Line'];
  static const vibrateOnBell = 'Vibrate on bell';
  static const copyOnSelect = 'Copy when text is selected';
  static const wrapLines = 'Wrap long lines';
  static const lineNumbers = 'Line numbers';
  static const tabSize = 'Tab size';
  static const tabSizes = ['2', '4'];
  static const saveAutomatically = 'Save automatically';
  static const saveAutomaticallySub = 'One second after you stop typing';
  static const openMarkdownPreview = 'Open Markdown as preview';
}

// Add a computer (PAIR-2, D-3): how-to line, Scan QR code, Enter code
// manually (Address, Code, This device's name, Connect). Ported from the
// Tauri "add" screen (PD/src/tablet/TabletApp.svelte).
//
// Owner: W1-D (pairing + computers UI).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../platform/device_name.dart' show deviceNameSettingProvider, maxDeviceName;
import '../../../ui/chrome/chrome.dart';
import '../../computers/ui/dialogs.dart' show ComputerTextField;
import '../../computers/ui/providers.dart' show computersLiveProvider;
import '../../computers/ui/wiring.dart' show fallbackDeviceName;
import '../data/pairing.dart';
import 'pair_flow.dart';
import 'pair_routes.dart';
import 'pair_widgets.dart';

class PairAddScreen extends ConsumerStatefulWidget {
  const PairAddScreen({super.key, this.link});

  /// A `playdown://pair` deep link: fills in the address and code.
  final PairLink? link;

  @override
  ConsumerState<PairAddScreen> createState() => _PairAddScreenState();
}

class _PairAddScreenState extends ConsumerState<PairAddScreen> {
  final _addr = TextEditingController();
  final _code = TextEditingController();
  final _name = TextEditingController();
  late bool _manual = widget.link != null;

  @override
  void initState() {
    super.initState();
    final link = widget.link;
    if (link != null) {
      _addr.text = link.addrs.join(', ');
      _code.text = link.code;
    }
    // The first value is set before the listener: providers must not change
    // while the tree builds. The scanner falls back to the same default.
    final typed = ref.read(pairDeviceNameProvider);
    final live = ref.read(computersLiveProvider);
    if (typed.isNotEmpty) {
      _name.text = typed;
    } else if (!live) {
      _name.text = fallbackDeviceName();
    }
    _name.addListener(() => ref.read(pairDeviceNameProvider.notifier).set(_name.text));
    if (typed.isEmpty && live) _loadName();
  }

  /// The remembered device name (live), else the platform default.
  Future<void> _loadName() async {
    String name;
    try {
      name = await ref.read(deviceNameSettingProvider.future);
    } catch (_) {
      name = fallbackDeviceName();
    }
    if (mounted && _name.text.isEmpty) _name.text = name;
  }

  /// A second pairing link while this screen is open (the router keeps the
  /// page and passes the new link): its address and code replace the old.
  @override
  void didUpdateWidget(PairAddScreen old) {
    super.didUpdateWidget(old);
    final link = widget.link;
    if (link == null) return;
    final prev = old.link;
    final addrs = link.addrs.join(', ');
    if (prev != null && prev.code == link.code && prev.addrs.join(', ') == addrs) return;
    _addr.text = addrs;
    _code.text = link.code;
    _manual = true;
  }

  @override
  void dispose() {
    _addr.dispose();
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  bool get _canConnect => _addr.text.trim().isNotEmpty && _code.text.trim().isNotEmpty;

  void _scan() {
    ref.read(pairScanNoteProvider.notifier).set('');
    pushPairScan(context);
  }

  void _connect() {
    if (!_canConnect) return;
    final addrs = parseAddrs(_addr.text);
    if (addrs.isEmpty) return;
    ref.read(pairScanNoteProvider.notifier).set('');
    final name = _name.text.trim().isEmpty ? fallbackDeviceName() : _name.text.trim();
    ref.read(pairFlowProvider.notifier).start(addrs: addrs, code: _code.text.trim(), deviceName: name);
    pushPairWait(context);
  }

  @override
  Widget build(BuildContext context) {
    final note = ref.watch(pairScanNoteProvider);
    return PairPage(
      title: PairTexts.addTitle,
      onBack: () => pairBack(context),
      children: [
        richRuns(PairTexts.howTo, PdText.body.copyWith(color: PdColors.muted, height: PdLineHeight.preview)),
        const SizedBox(height: PdSpace.s18),
        PdButton.fill(PairTexts.scan, icon: PdIcons.qr, size: PdButtonSize.large, expand: true, onPressed: _scan),
        if (note.isNotEmpty) ...[
          const SizedBox(height: PdSpace.s10),
          Text(note, style: PdText.where.copyWith(color: PdColors.danger, height: PdLineHeight.preview)),
        ],
        const SizedBox(height: PdSpace.s12),
        PdButton(
          PairTexts.manual,
          icon: PdIcons.kbd,
          size: PdButtonSize.large,
          expand: true,
          onPressed: () => setState(() => _manual = !_manual),
        ),
        if (_manual) ...[
          const SizedBox(height: PdSpace.s12),
          ComputerTextField(
            controller: _addr,
            label: PairTexts.address,
            hint: PairTexts.addressHint,
            mono: true,
            keyboardType: TextInputType.url,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: PdSpace.s12),
          ComputerTextField(
            controller: _code,
            label: PairTexts.code,
            hint: PairTexts.codeHint,
            mono: true,
            textCapitalization: TextCapitalization.characters,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: PdSpace.s12),
          ComputerTextField(controller: _name, label: PairTexts.deviceName, onSubmitted: (_) => _connect()),
          if (_name.text.length > maxDeviceName) ...[
            const SizedBox(height: PdSpace.s6),
            Text('At most $maxDeviceName characters.', style: PdText.small.copyWith(color: PdColors.danger)),
          ],
          const SizedBox(height: PdSpace.s18),
          dimUnless(
            _canConnect && _name.text.length <= maxDeviceName,
            PdButton.fill(PairTexts.connect, size: PdButtonSize.large, expand: true, onPressed: _connect),
          ),
        ],
      ],
    );
  }
}

// While this device asks a computer for what is new and something older is
// on screen: a thin moving line at the top of it (takes no room, nothing
// moves). The states of anything that comes from a computer:
//
//   up to date    nothing
//   fetching      this line (chats also say "Updating…" by the composer)
//   offline       PdOfflineBar in the same place
//
// A quick answer shows nothing at all, and the line never stays for good.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';

/// Builds with true while [active] for longer than [delay], then for at least
/// [least] and at most [most].
class PdFetching extends StatefulWidget {
  const PdFetching({super.key, required this.active, required this.builder});

  static const delay = Duration(milliseconds: 300);
  static const least = Duration(milliseconds: 500);
  static const most = Duration(seconds: 15);

  final bool active;
  final Widget Function(BuildContext context, bool shown) builder;

  @override
  State<PdFetching> createState() => _PdFetchingState();
}

class _PdFetchingState extends State<PdFetching> {
  bool _shown = false;
  bool _settled = false; // shown for [PdFetching.least]
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.active) _wait();
  }

  @override
  void didUpdateWidget(PdFetching old) {
    super.didUpdateWidget(old);
    if (old.active == widget.active) return;
    if (widget.active) {
      if (!_shown) _wait();
    } else if (!_shown) {
      _timer?.cancel();
    } else if (_settled) {
      _hide();
    }
  }

  void _wait() {
    _timer?.cancel();
    _timer = Timer(PdFetching.delay, () {
      setState(() => _shown = true);
      _settled = false;
      _timer = Timer(PdFetching.least, () {
        _settled = true;
        if (!widget.active) return setState(_hide);
        _timer = Timer(PdFetching.most - PdFetching.least, () => setState(_hide));
      });
    });
  }

  void _hide() {
    _timer?.cancel();
    _shown = false;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _shown);
}

/// The line, over the top edge of [child]; without one, just above where it
/// stands (it takes no height).
class PdFetchLine extends StatelessWidget {
  const PdFetchLine(this.active, {super.key, this.child});

  static const height = 2.0;

  final bool active;
  final Widget? child;

  static const _line = IgnorePointer(
    child: LinearProgressIndicator(
      minHeight: height,
      color: PdColors.primary,
      backgroundColor: Color(0x00000000),
      semanticsLabel: 'Updating',
    ),
  );

  @override
  Widget build(BuildContext context) => PdFetching(
    active: active,
    builder: (context, shown) => child == null
        ? SizedBox(
            height: 0,
            width: double.infinity,
            child: !shown
                ? null
                : const OverflowBox(
                    alignment: Alignment.bottomCenter,
                    minHeight: height,
                    maxHeight: height,
                    child: _line,
                  ),
          )
        : Stack(
            children: [
              Positioned.fill(child: child!),
              if (shown) const Positioned(left: 0, right: 0, top: 0, height: height, child: _line),
            ],
          ),
  );
}

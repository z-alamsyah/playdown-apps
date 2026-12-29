// The small picture left of the chat's status text: what the chat does,
// seen without reading.
//
//   working    a star whose rays grow and shrink, turning slowly
//   starting   a turning arc (also "Updating…")
//   asking     an amber dot with a ring going out: Claude waits for you
//   idle       a still folder, before the folder's name
//
// A turn can take an hour with the screen on, so the moving ones are drawn
// [ChatStatusMark.step] apart (about 8 pictures a second, not 60), alone in
// their own layer, and only while they can be seen: not on a hidden tab, not
// with the app off screen, not with "Remove animations" on.

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import 'live_format.dart' show ChatStatusKind;

class ChatStatusMark extends StatefulWidget {
  const ChatStatusMark(this.kind, {super.key, this.size = 14});

  static const step = Duration(milliseconds: 120);

  /// Pictures in one round.
  static const frames = 12;

  final ChatStatusKind kind;
  final double size;

  @override
  State<ChatStatusMark> createState() => _ChatStatusMarkState();
}

class _ChatStatusMarkState extends State<ChatStatusMark> with WidgetsBindingObserver {
  final _frame = ValueNotifier<int>(0);
  Timer? _timer;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled && !MediaQuery.disableAnimationsOf(context);
    _set();
  }

  @override
  void didUpdateWidget(ChatStatusMark old) {
    super.didUpdateWidget(old);
    _set();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _set();

  void _set() {
    final app = WidgetsBinding.instance.lifecycleState;
    final run =
        _visible &&
        widget.kind != ChatStatusKind.idle &&
        (app == null || app == AppLifecycleState.resumed || app == AppLifecycleState.inactive);
    if (!run) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(ChatStatusMark.step, (_) => _frame.value = (_frame.value + 1) % ChatStatusMark.frames);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.kind == ChatStatusKind.idle) return Icon(PdIcons.folder, size: widget.size, color: PdColors.faint);
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _MarkPainter(
          widget.kind,
          _frame,
          widget.kind == ChatStatusKind.asking ? PdColors.warn : PdColors.primary,
        ),
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.kind, this.frame, this.color) : super(repaint: frame);

  final ChatStatusKind kind;
  final ValueNotifier<int> frame;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final t = frame.value / ChatStatusMark.frames; // 0..1, one round
    canvas.translate(size.width / 2, size.height / 2);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    switch (kind) {
      case ChatStatusKind.idle:
        break;
      case ChatStatusKind.working:
        // Six rays; one round turns them by one ray, so it goes on smoothly.
        final grow = .5 - .5 * math.cos(2 * math.pi * t); // 0 → 1 → 0
        final len = r * (.45 + .47 * grow);
        line.strokeWidth = r * .27;
        for (var i = 0; i < 6; i++) {
          final a = (i + t) * math.pi / 3;
          canvas.drawLine(Offset.zero, Offset(math.sin(a), -math.cos(a)) * len, line);
        }
      case ChatStatusKind.starting:
        line.strokeWidth = r * .24;
        final box = Rect.fromCircle(center: Offset.zero, radius: r * .8);
        canvas.drawArc(box, 2 * math.pi * t, math.pi * 1.4, false, line);
      case ChatStatusKind.asking:
        canvas.drawCircle(Offset.zero, r * .48, Paint()..color = color);
        line
          ..strokeWidth = r * .18
          ..color = color.withValues(alpha: .8 * (1 - t));
        canvas.drawCircle(Offset.zero, r * (.48 + .42 * t), line);
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.kind != kind || old.color != color || old.frame != frame;
}

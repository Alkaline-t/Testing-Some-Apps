import 'package:flutter/material.dart';

import 'app_state.dart';
import 'logic.dart';
import 'models.dart';
import 'theme.dart';

/// Turns pad messages and finger touches into strokes on a list.
class StrokeRecorder {
  StrokeRecorder({
    required this.strokes,
    required this.page,
    required this.onBegin,
    required this.onPoint,
    required this.onEnd,
  });

  final List<InkStroke> Function() strokes;
  final int Function() page;
  final VoidCallback onBegin, onPoint, onEnd;

  InkStroke? _pad, _finger;
  int _clockOffset = 0; // pad uptime to wall clock

  InkStroke _start() {
    onBegin();
    final stroke = InkStroke(page());
    strokes().add(stroke);
    return stroke;
  }

  /// Forget half-drawn strokes, for example after undo or a page change.
  void reset() => _pad = _finger = null;

  void fingerDown(InkPoint p) {
    _finger = _start()..points.add(p);
    onPoint();
  }

  void fingerMove(InkPoint p) {
    if (_finger == null) return;
    _finger!.points.add(p);
    onPoint();
  }

  void fingerUp() {
    if (_finger == null) return;
    _finger = null;
    onEnd();
  }

  /// Returns false when the message is not about a stroke.
  bool pad(Map<String, dynamic> m) {
    switch (m['type']) {
      case 'stroke_start':
        _endPad();
        _pad = _start();
        if (m['x'] != null) _add(m);
      case 'point':
        _pad ??= _start();
        _add(m);
      case 'stroke_end':
        _endPad();
      default:
        return false;
    }
    return true;
  }

  void _add(Map<String, dynamic> m) {
    final p = pointFrom(m);
    final points = _pad!.points;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (points.isEmpty) _clockOffset = now - p.t;
    // A full note stays usable: stop one runaway stroke from growing forever.
    if (points.length < 20000) {
      points.add(InkPoint(p.x, p.y, p.t + _clockOffset, p.p));
    }
    onPoint();
  }

  void _endPad() {
    final stroke = _pad;
    if (stroke == null) return;
    _pad = null;
    if (stroke.points.isEmpty) strokes().remove(stroke);
    onEnd();
  }
}

class InkPainter extends CustomPainter {
  InkPainter({
    required this.strokes,
    required this.page,
    required this.colors,
    required this.paper,
    this.timeline,
    this.until,
    super.repaint,
  });

  final List<InkStroke> Function() strokes;
  final int page;
  final PaperColors colors;
  final Paper paper;
  final List<List<int>>? timeline; // set while replaying
  final int Function()? until;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = colors.paper);
    final rule = Paint()
      ..color = colors.rule
      ..strokeWidth = 1;
    final gap = size.height / (paper == Paper.ruled ? 8 : 14);
    if (paper == Paper.ruled || paper == Paper.grid) {
      for (var y = gap; y < size.height - 1; y += gap) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), rule);
      }
    }
    if (paper == Paper.grid) {
      for (var x = gap; x < size.width - 1; x += gap) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), rule);
      }
    }
    if (paper == Paper.dots) {
      for (var y = gap; y < size.height - 1; y += gap) {
        for (var x = gap; x < size.width - 1; x += gap) {
          canvas.drawCircle(Offset(x, y), 1.3, rule);
        }
      }
    }

    final ink = Paint()
      ..color = colors.ink
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    final base = size.shortestSide * 0.009;
    final limit = until?.call();
    final visible = strokes().where((s) => s.page == page).toList();
    for (var j = 0; j < visible.length; j++) {
      Offset? previous;
      final points = visible[j].points;
      for (var i = 0; i < points.length; i++) {
        if (limit != null && timeline![j][i] > limit) return;
        final p = points[i];
        final at = Offset(p.x * size.width, p.y * size.height);
        ink.strokeWidth = base * (0.5 + p.p);
        if (previous != null) {
          canvas.drawLine(previous, at, ink);
        } else if (points.length == 1) {
          canvas.drawCircle(at, ink.strokeWidth / 2, ink);
        }
        previous = at;
      }
    }
  }

  @override
  bool shouldRepaint(InkPainter oldDelegate) => true;
}

/// The writing surface at a fixed shape, with optional finger input.
class InkSurface extends StatefulWidget {
  const InkSurface({
    super.key,
    required this.aspect,
    required this.painter,
    this.recorder,
  });

  final double aspect;
  final InkPainter painter;
  final StrokeRecorder? recorder; // null means read only

  @override
  State<InkSurface> createState() => _InkSurfaceState();
}

class _InkSurfaceState extends State<InkSurface> {
  int? _pointer; // one finger at a time, so a resting palm is ignored

  @override
  Widget build(BuildContext context) => Center(
    child: AspectRatio(
      aspectRatio: widget.aspect,
      child: LayoutBuilder(
        builder: (context, box) {
          InkPoint point(PointerEvent e) => InkPoint(
            (e.localPosition.dx / box.maxWidth).clamp(0.0, 1.0),
            (e.localPosition.dy / box.maxHeight).clamp(0.0, 1.0),
            DateTime.now().millisecondsSinceEpoch,
            e.pressureMax > e.pressureMin
                ? ((e.pressure - e.pressureMin) /
                          (e.pressureMax - e.pressureMin))
                      .clamp(0.1, 1.0)
                : 0.5,
          );
          void end(PointerEvent e) {
            if (e.pointer != _pointer) return;
            _pointer = null;
            widget.recorder?.fingerUp();
          }

          return Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) {
              if (widget.recorder == null || _pointer != null) return;
              _pointer = e.pointer;
              widget.recorder!.fingerDown(point(e));
            },
            onPointerMove: (e) {
              if (e.pointer == _pointer) {
                widget.recorder?.fingerMove(point(e));
              }
            },
            onPointerUp: end,
            onPointerCancel: end,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: widget.painter,
                  size: Size.infinite,
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}

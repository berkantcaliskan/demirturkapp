import 'package:flutter/material.dart';
import 'package:path_parsing/path_parsing.dart';

/// Single-colour brand marks. Sahibinden and Hepsiemlak use the same drawings
/// as demirturkinsaat.com.
enum BrandMark {
  instagram(
    'M7 2H17A5 5 0 0 1 22 7V17A5 5 0 0 1 17 22H7A5 5 0 0 1 2 17V7A5 5 0 0 1 7 2Z'
        'M16 12A4 4 0 1 1 8 12A4 4 0 1 1 16 12ZM17.5 6.5H17.51',
    stroke: 1.8,
  ),
  youtube(
    'M5 4.5H19A4 4 0 0 1 23 8.5V15.5A4 4 0 0 1 19 19.5H5A4 4 0 0 1 1 15.5V8.5A4 4 0 0 1 5 4.5Z'
        'M9.75 8.4V15.6L16 12Z',
  ),
  tiktok(
    'M12.525.02c1.31-.02 2.61-.01 3.91-.02.08 1.53.63 3.09 1.75 4.17 1.12 1.11 2.7 1.62 4.24 1.79v4.03c-1.44-.05-2.89-.35-4.2-.97-.57-.26-1.1-.59-1.62-.93-.01 2.92.01 5.84-.02 8.75-.08 1.4-.54 2.79-1.35 3.94-1.31 1.92-3.58 3.17-5.91 3.21-1.43.08-2.86-.31-4.08-1.03-2.02-1.19-3.44-3.37-3.65-5.71-.02-.5-.03-1-.01-1.49.18-1.9 1.12-3.72 2.58-4.96 1.66-1.44 3.98-2.13 6.15-1.72.02 1.48-.04 2.96-.04 4.44-.99-.32-2.15-.23-3.02.37-.63.41-1.11 1.04-1.36 1.75-.21.51-.15 1.07-.14 1.61.24 1.64 1.82 3.02 3.5 2.87 1.12-.01 2.19-.66 2.77-1.61.19-.33.4-.67.41-1.06.1-1.79.06-3.57.07-5.36.01-4.03-.01-8.05.02-12.07z',
  ),
  sahibinden(
    'M15.354 6.297c0.75-0.010 1.51-0.005 2.255 0.083 3.214 0.073 6.469 2.906 6.505 6.010h-4.427c0.016-0.922-0.802-2.073-1.703-2.307-1.474-0.359-3.281-0.474-4.573 0.391-0.984 0.594-1.422 2.229-0.125 2.74 3.047 1.448 6.875 1.13 9.63 3.167 2.266 1.609 2.13 4.885 0.365 6.781-2.292 2.453-6.182 2.844-9.464 2.375-3.266-0.156-6.344-2.995-6.427-6.083h4.417c-0.078 1.109 0.849 2.078 1.943 2.427 1.698 0.37 3.635 0.479 5.24-0.25 1.281-0.432 1.37-2.057 0.38-2.807-2.125-1.193-4.75-1.229-7.063-2.021-2.682-0.521-4.854-3.036-4.344-5.599 0.563-3.12 4.167-4.969 7.391-4.906z',
    box: Rect.fromLTWH(5.5, 5.5, 20, 20),
  ),
  hepsiemlak(
    'M3 10L12 3L21 10V20A1 1 0 0 1 20 21H4A1 1 0 0 1 3 20ZM9 21V12H15V21',
    stroke: 1.8,
  );

  const BrandMark(
    this.data, {
    this.stroke,
    this.box = const Rect.fromLTWH(0, 0, 24, 24),
  });

  final String data;

  /// Line width, or null for a filled mark.
  final double? stroke;
  final Rect box;
}

class BrandIcon extends StatelessWidget {
  const BrandIcon(this.mark, {super.key, this.size = 22, required this.color});

  final BrandMark mark;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _BrandPainter(mark, color));
}

class _BrandPainter extends CustomPainter {
  const _BrandPainter(this.mark, this.color);

  static final _paths = <BrandMark, Path>{};

  final BrandMark mark;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = _paths.putIfAbsent(mark, () {
      final target = _PathTarget();
      writeSvgPathDataToPath(mark.data, target);
      return target.path;
    });
    final paint = Paint()..color = color;
    if (mark.stroke case final width?) {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
    }
    canvas
      ..scale(size.width / mark.box.width, size.height / mark.box.height)
      ..translate(-mark.box.left, -mark.box.top)
      ..drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_BrandPainter old) =>
      old.mark != mark || old.color != color;
}

class _PathTarget extends PathProxy {
  // Even-odd keeps YouTube's triangle open.
  final path = Path()..fillType = PathFillType.evenOdd;

  @override
  void close() => path.close();

  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) => path.cubicTo(x1, y1, x2, y2, x3, y3);

  @override
  void lineTo(double x, double y) => path.lineTo(x, y);

  @override
  void moveTo(double x, double y) => path.moveTo(x, y);
}

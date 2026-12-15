import 'package:flutter/material.dart';

/// Consistent 1.65px-stroke Quantix minimalist vector icons.
enum QuantixIconKind {
  deduct,
  ledger,
  catalog,
  sync,
  spark,
  palette,
  search,
  trends,
  beaker,
}

class QuantixVectorIcon extends StatelessWidget {
  final QuantixIconKind kind;
  final Color color;
  final double size;
  final bool filled;

  const QuantixVectorIcon({
    super.key,
    required this.kind,
    required this.color,
    this.size = 20,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _QuantixIconPainter(kind: kind, color: color, filled: filled),
      ),
    );
  }
}

class _QuantixIconPainter extends CustomPainter {
  final QuantixIconKind kind;
  final Color color;
  final bool filled;

  _QuantixIconPainter({
    required this.kind,
    required this.color,
    required this.filled,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 24.0;
    canvas.save();
    canvas.scale(scale, scale);

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fill = Paint()
      ..color = color.withValues(alpha: 0.16)
      ..style = PaintingStyle.fill;

    switch (kind) {
      case QuantixIconKind.deduct:
        final box = RRect.fromRectAndRadius(
          const Rect.fromLTWH(3.5, 3.5, 17, 17),
          const Radius.circular(4.5),
        );
        if (filled) canvas.drawRRect(box, fill);
        canvas.drawRRect(box, stroke);
        canvas.drawLine(const Offset(8, 12), const Offset(16, 12), stroke);
        break;

      case QuantixIconKind.ledger:
        final doc = RRect.fromRectAndRadius(
          const Rect.fromLTWH(4.5, 3, 15, 18),
          const Radius.circular(3),
        );
        if (filled) canvas.drawRRect(doc, fill);
        canvas.drawRRect(doc, stroke);
        canvas.drawLine(const Offset(8.5, 8.5), const Offset(15.5, 8.5), stroke);
        canvas.drawLine(const Offset(8.5, 12.5), const Offset(15.5, 12.5), stroke);
        canvas.drawLine(const Offset(8.5, 16.5), const Offset(12.5, 16.5), stroke);
        break;

      case QuantixIconKind.catalog:
        final hex = Path()
          ..moveTo(12, 2.8)
          ..lineTo(20, 7.2)
          ..lineTo(20, 16.8)
          ..lineTo(12, 21.2)
          ..lineTo(4, 16.8)
          ..lineTo(4, 7.2)
          ..close();
        if (filled) canvas.drawPath(hex, fill);
        canvas.drawPath(hex, stroke);
        canvas.drawLine(const Offset(4, 7.2), const Offset(12, 11.8), stroke);
        canvas.drawLine(const Offset(20, 7.2), const Offset(12, 11.8), stroke);
        canvas.drawLine(const Offset(12, 11.8), const Offset(12, 21.2), stroke);
        break;

      case QuantixIconKind.sync:
        final top = Path()
          ..moveTo(4.5, 8.5)
          ..lineTo(19.5, 8.5)
          ..moveTo(15.5, 4.5)
          ..lineTo(19.5, 8.5)
          ..lineTo(15.5, 12.5);
        final bot = Path()
          ..moveTo(19.5, 16)
          ..lineTo(4.5, 16)
          ..moveTo(8.5, 12)
          ..lineTo(4.5, 16)
          ..lineTo(8.5, 20);
        canvas.drawPath(top, stroke);
        canvas.drawPath(bot, stroke);
        break;

      case QuantixIconKind.spark:
        Path buildSparkle(Offset c, double r) {
          final curve = r * 0.24;
          return Path()
            ..moveTo(c.dx, c.dy - r)
            ..cubicTo(c.dx + curve, c.dy - curve, c.dx + curve, c.dy - curve, c.dx + r, c.dy)
            ..cubicTo(c.dx + curve, c.dy + curve, c.dx + curve, c.dy + curve, c.dx, c.dy + r)
            ..cubicTo(c.dx - curve, c.dy + curve, c.dx - curve, c.dy + curve, c.dx - r, c.dy)
            ..cubicTo(c.dx - curve, c.dy - curve, c.dx - curve, c.dy - curve, c.dx, c.dy - r)
            ..close();
        }

        final mainStar = buildSparkle(const Offset(9.8, 9.6), 6.5);
        final miniStar = buildSparkle(const Offset(17.8, 17.5), 3.4);
        if (filled) {
          canvas.drawPath(mainStar, fill);
          canvas.drawPath(miniStar, fill);
        }
        canvas.drawPath(mainStar, stroke);
        canvas.drawPath(miniStar, stroke);
        break;

      case QuantixIconKind.palette:
        final circle = Path()
          ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 8.5));
        if (filled) canvas.drawPath(circle, fill);
        canvas.drawPath(circle, stroke);
        canvas.drawCircle(const Offset(9, 9.5), 1.1, Paint()..color = color);
        canvas.drawCircle(const Offset(14.5, 9), 1.1, Paint()..color = color);
        canvas.drawCircle(const Offset(15.5, 14), 1.1, Paint()..color = color);
        break;

      case QuantixIconKind.search:
        canvas.drawCircle(const Offset(11, 11), 6.5, stroke);
        canvas.drawLine(const Offset(16, 16), const Offset(20.5, 20.5), stroke);
        break;

      case QuantixIconKind.trends:
        final frame = RRect.fromRectAndRadius(
          const Rect.fromLTWH(3.5, 4, 17, 16),
          const Radius.circular(3.5),
        );
        if (filled) canvas.drawRRect(frame, fill);
        canvas.drawRRect(frame, stroke);
        final trend = Path()
          ..moveTo(7, 14.5)
          ..lineTo(10.5, 11)
          ..lineTo(13.5, 13.5)
          ..lineTo(17, 9);
        canvas.drawPath(trend, stroke);
        break;

      case QuantixIconKind.beaker:
        canvas.drawLine(const Offset(6.5, 4), const Offset(17.5, 4), stroke);
        final body = Path()
          ..moveTo(8, 4)
          ..lineTo(8, 17.5)
          ..quadraticBezierTo(8, 20.5, 11, 20.5)
          ..lineTo(14.5, 20.5)
          ..quadraticBezierTo(17, 20.5, 17, 17.5)
          ..lineTo(17, 4);
        canvas.drawPath(body, stroke);
        final liquid = Path()
          ..moveTo(8.3, 13.2)
          ..quadraticBezierTo(10.5, 12.2, 12.5, 13.4)
          ..quadraticBezierTo(14.6, 14.4, 16.7, 13.0)
          ..lineTo(16.7, 17.5)
          ..quadraticBezierTo(16.7, 20.2, 14.4, 20.2)
          ..lineTo(11.1, 20.2)
          ..quadraticBezierTo(8.3, 20.2, 8.3, 17.5)
          ..close();
        canvas.drawPath(
          liquid,
          Paint()
            ..color = color.withValues(alpha: 0.28)
            ..style = PaintingStyle.fill,
        );
        canvas.drawPath(
          Path()
            ..moveTo(8.3, 13.2)
            ..quadraticBezierTo(10.5, 12.2, 12.5, 13.4)
            ..quadraticBezierTo(14.6, 14.4, 16.7, 13.0),
          stroke,
        );
        canvas.drawLine(const Offset(13.5, 8), const Offset(16.5, 8), stroke);
        canvas.drawLine(const Offset(14.2, 10.6), const Offset(16.5, 10.6), stroke);
        break;
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _QuantixIconPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.color != color ||
      oldDelegate.filled != filled;
}

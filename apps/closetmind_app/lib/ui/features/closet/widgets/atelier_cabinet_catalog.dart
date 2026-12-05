import 'package:flutter/material.dart';

/// Visual silhouette style for each of the 7 Atelier walk-in cabinets.
enum AtelierCabinetStyle {
  doubleDoor,
  tallCoat,
  drawers,
  rattanDoor,
  archedSlats,
  openShoeRack,
  glassVelvetCase,
}

/// Configuration for one Atelier walk-in wardrobe cabinet.
@immutable
class AtelierCabinetSpec {
  const AtelierCabinetSpec({
    required this.category,
    required this.label,
    required this.style,
    required this.usesHangerRail,
  });

  final String category;
  final String label;
  final AtelierCabinetStyle style;
  final bool usesHangerRail;
}

/// Canonical 7-cabinet walk-in catalog matching `docs/DESIGN.md` & `01a`.
class AtelierCabinetCatalog {
  const AtelierCabinetCatalog._();

  static const List<AtelierCabinetSpec> cabinets = [
    AtelierCabinetSpec(
      category: 'top',
      label: 'Áo',
      style: AtelierCabinetStyle.doubleDoor,
      usesHangerRail: true,
    ),
    AtelierCabinetSpec(
      category: 'outerwear',
      label: 'Áo khoác',
      style: AtelierCabinetStyle.tallCoat,
      usesHangerRail: true,
    ),
    AtelierCabinetSpec(
      category: 'pants',
      label: 'Quần',
      style: AtelierCabinetStyle.drawers,
      usesHangerRail: true,
    ),
    AtelierCabinetSpec(
      category: 'skirt',
      label: 'Chân váy',
      style: AtelierCabinetStyle.rattanDoor,
      usesHangerRail: true,
    ),
    AtelierCabinetSpec(
      category: 'dress',
      label: 'Váy liền',
      style: AtelierCabinetStyle.archedSlats,
      usesHangerRail: true,
    ),
    AtelierCabinetSpec(
      category: 'shoes',
      label: 'Giày',
      style: AtelierCabinetStyle.openShoeRack,
      usesHangerRail: false,
    ),
    AtelierCabinetSpec(
      category: 'accessory',
      label: 'Phụ kiện',
      style: AtelierCabinetStyle.glassVelvetCase,
      usesHangerRail: false,
    ),
  ];

  static AtelierCabinetSpec specFor(String category) {
    for (final spec in cabinets) {
      if (spec.category == category) return spec;
    }
    return cabinets.first;
  }

  static int indexFor(String category) {
    for (var i = 0; i < cabinets.length; i++) {
      if (cabinets[i].category == category) return i;
    }
    return 0;
  }
}

/// Fine line-art category glyph matching the 7-icon quick-jump strip in `01a`.
class AtelierCategoryGlyph extends StatelessWidget {
  const AtelierCategoryGlyph({
    super.key,
    required this.category,
    required this.color,
    this.size = 20,
  });

  final String category;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _CategoryGlyphPainter(category: category, color: color),
    );
  }
}

class _CategoryGlyphPainter extends CustomPainter {
  const _CategoryGlyphPainter({required this.category, required this.color});

  final String category;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.45 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (category) {
      case 'top':
        final p = Path()
          ..moveTo(9 * s, 4.5 * s)
          ..quadraticBezierTo(12 * s, 7 * s, 15 * s, 4.5 * s)
          ..lineTo(19.5 * s, 7 * s)
          ..lineTo(18 * s, 11 * s)
          ..lineTo(16 * s, 10.2 * s)
          ..lineTo(16 * s, 19.5 * s)
          ..lineTo(8 * s, 19.5 * s)
          ..lineTo(8 * s, 10.2 * s)
          ..lineTo(6 * s, 11 * s)
          ..lineTo(4.5 * s, 7 * s)
          ..close();
        canvas.drawPath(p, paint);
        canvas.drawLine(
          Offset(12 * s, 6.2 * s),
          Offset(12 * s, 19.5 * s),
          paint..strokeWidth = 1.1 * s,
        );
      case 'outerwear':
        final p = Path()
          ..moveTo(9 * s, 4 * s)
          ..lineTo(15 * s, 4 * s)
          ..lineTo(19.5 * s, 7 * s)
          ..lineTo(18.5 * s, 14.5 * s)
          ..lineTo(16.2 * s, 14.5 * s)
          ..lineTo(16.2 * s, 20 * s)
          ..lineTo(7.8 * s, 20 * s)
          ..lineTo(7.8 * s, 14.5 * s)
          ..lineTo(5.5 * s, 14.5 * s)
          ..lineTo(4.5 * s, 7 * s)
          ..close();
        canvas.drawPath(p, paint);
        canvas.drawLine(
          Offset(12 * s, 4 * s),
          Offset(12 * s, 20 * s),
          paint,
        );
        canvas.drawLine(
          Offset(9 * s, 4 * s),
          Offset(10.5 * s, 8 * s),
          paint,
        );
        canvas.drawLine(
          Offset(15 * s, 4 * s),
          Offset(13.5 * s, 8 * s),
          paint,
        );
      case 'pants':
        final p = Path()
          ..moveTo(7.5 * s, 4 * s)
          ..lineTo(16.5 * s, 4 * s)
          ..lineTo(17.5 * s, 20 * s)
          ..lineTo(13.5 * s, 20 * s)
          ..lineTo(12 * s, 10.5 * s)
          ..lineTo(10.5 * s, 20 * s)
          ..lineTo(6.5 * s, 20 * s)
          ..close();
        canvas.drawPath(p, paint);
        canvas.drawLine(
          Offset(7.5 * s, 7 * s),
          Offset(16.5 * s, 7 * s),
          paint,
        );
      case 'skirt':
        final p = Path()
          ..moveTo(8.5 * s, 5.5 * s)
          ..lineTo(15.5 * s, 5.5 * s)
          ..lineTo(19 * s, 18.5 * s)
          ..quadraticBezierTo(12 * s, 20 * s, 5 * s, 18.5 * s)
          ..close();
        canvas.drawPath(p, paint);
        canvas.drawLine(
          Offset(8.3 * s, 8 * s),
          Offset(15.7 * s, 8 * s),
          paint,
        );
        canvas.drawLine(
          Offset(12 * s, 8 * s),
          Offset(12 * s, 18.8 * s),
          paint..strokeWidth = 1.05 * s,
        );
      case 'dress':
        final p = Path()
          ..moveTo(9 * s, 4.5 * s)
          ..lineTo(10 * s, 4.5 * s)
          ..quadraticBezierTo(12 * s, 7 * s, 14 * s, 4.5 * s)
          ..lineTo(15 * s, 4.5 * s)
          ..lineTo(14.5 * s, 10 * s)
          ..lineTo(18 * s, 19.5 * s)
          ..quadraticBezierTo(12 * s, 20.5 * s, 6 * s, 19.5 * s)
          ..lineTo(9.5 * s, 10 * s)
          ..close();
        canvas.drawPath(p, paint);
        canvas.drawLine(
          Offset(9.5 * s, 10 * s),
          Offset(14.5 * s, 10 * s),
          paint,
        );
      case 'shoes':
        final p = Path()
          ..moveTo(4 * s, 15.5 * s)
          ..lineTo(4.5 * s, 10.5 * s)
          ..lineTo(8 * s, 10.5 * s)
          ..quadraticBezierTo(11 * s, 13.5 * s, 15 * s, 14 * s)
          ..quadraticBezierTo(19.5 * s, 14.5 * s, 20 * s, 17 * s)
          ..lineTo(4 * s, 17 * s)
          ..close();
        canvas.drawPath(p, paint);
        canvas.drawLine(
          Offset(4 * s, 18.8 * s),
          Offset(20 * s, 18.8 * s),
          paint,
        );
      case 'accessory':
      default:
        // Scarf / accessory silhouette
        final collar = RRect.fromRectAndRadius(
          Rect.fromLTWH(6.5 * s, 5 * s, 11 * s, 5 * s),
          Radius.circular(2.5 * s),
        );
        canvas.drawRRect(collar, paint);
        final leftTail = Path()
          ..moveTo(8 * s, 10 * s)
          ..lineTo(6.5 * s, 19 * s)
          ..lineTo(10.5 * s, 18.2 * s)
          ..lineTo(11.5 * s, 10 * s);
        canvas.drawPath(leftTail, paint);
        final rightTail = Path()
          ..moveTo(13 * s, 10 * s)
          ..lineTo(14 * s, 17 * s)
          ..lineTo(17.5 * s, 16.5 * s)
          ..lineTo(16 * s, 10 * s);
        canvas.drawPath(rightTail, paint);
    }
  }

  @override
  bool shouldRepaint(_CategoryGlyphPainter oldDelegate) =>
      oldDelegate.category != category || oldDelegate.color != color;
}

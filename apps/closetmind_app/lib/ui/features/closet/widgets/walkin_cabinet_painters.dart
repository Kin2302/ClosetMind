part of 'walkin_cabinet_card.dart';

class _AtelierHangingRack extends StatelessWidget {
  const _AtelierHangingRack({
    required this.items,
    required this.colors,
  });

  final List<GarmentItem> items;
  final ClosetColors colors;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.infinite,
      painter: _AtelierHangingRackPainter(items: items, colors: colors),
    );
  }
}

class _AtelierHangingRackPainter extends CustomPainter {
  const _AtelierHangingRackPainter({
    required this.items,
    required this.colors,
  });

  final List<GarmentItem> items;
  final ClosetColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    if (items.isEmpty || size.width <= 0 || size.height <= 0) return;
    final count = items.length;
    final slotStep = count == 1 ? 0.0 : size.width / (count + 0.6);
    final garmentWidth = math.min(size.width * 0.42, 66.0);

    for (var i = 0; i < count; i++) {
      final cx = count == 1
          ? size.width / 2
          : (garmentWidth * 0.46) +
              i * ((size.width - garmentWidth * 0.92) / math.max(1, count - 1));
      final item = items[i];
      final tint = _atelierTintFor(item, colors);
      _drawHangerAndGarment(
        canvas: canvas,
        cx: cx,
        width: math.max(garmentWidth, slotStep * 1.15).clamp(36.0, 68.0),
        maxHeight: size.height,
        category: item.category,
        fillColor: tint,
      );
    }
  }

  void _drawHangerAndGarment({
    required Canvas canvas,
    required double cx,
    required double width,
    required double maxHeight,
    required String category,
    required Color fillColor,
  }) {
    final ink = Paint()
      ..color = colors.cabinetInk
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final hookPaint = Paint()
      ..color = colors.brushedBrass
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.45
      ..strokeCap = StrokeCap.round;

    // Brass hook gripping the rod at y = 0
    canvas.drawArc(
      Rect.fromCenter(center: Offset(cx, 3), width: 6.5, height: 6.5),
      math.pi,
      math.pi * 1.25,
      false,
      hookPaint,
    );
    canvas.drawLine(Offset(cx, 6), Offset(cx, 12), hookPaint);

    // Wooden hanger shoulders right at y = 12..21
    final shoulderSpan = width * 0.36;
    const hangerTop = 11.5;
    const shoulderY = 20.5;
    final hangerPath = Path()
      ..moveTo(cx, hangerTop)
      ..lineTo(cx - shoulderSpan, shoulderY)
      ..lineTo(cx + shoulderSpan, shoulderY)
      ..close();
    canvas.drawPath(hangerPath, Paint()..color = colors.oakShade);
    canvas.drawPath(hangerPath, ink..strokeWidth = 1.0);

    // Garment starts flush at hanger shoulders (zero gap!)
    const topY = shoulderY - 1.5;
    final bodyH = switch (category) {
      'dress' => math.min(maxHeight * 0.84, maxHeight - topY - 4),
      'outerwear' => math.min(maxHeight * 0.72, maxHeight - topY - 8),
      'skirt' => math.min(maxHeight * 0.50, maxHeight - topY - 14),
      _ => math.min(maxHeight * 0.56, maxHeight - topY - 12),
    };
    final bottomY = topY + bodyH;
    final fill = Paint()..color = fillColor;
    final stroke = ink..strokeWidth = 1.2;

    if (category == 'skirt') {
      final waistW = shoulderSpan * 0.85;
      final hemW = width * 0.44;
      final skirt = Path()
        ..moveTo(cx - waistW, topY)
        ..lineTo(cx + waistW, topY)
        ..lineTo(cx + hemW, bottomY)
        ..quadraticBezierTo(cx, bottomY + 5, cx - hemW, bottomY)
        ..close();
      canvas.drawPath(skirt, fill);
      canvas.drawPath(skirt, stroke);
      canvas.drawLine(
        Offset(cx - waistW, topY + 6),
        Offset(cx + waistW, topY + 6),
        stroke..strokeWidth = 0.9,
      );
      return;
    }

    if (category == 'dress') {
      final torsoW = shoulderSpan * 0.82;
      final hemW = width * 0.46;
      final waistY = topY + bodyH * 0.34;
      final dress = Path()
        ..moveTo(cx - torsoW * 0.42, topY)
        ..quadraticBezierTo(cx, topY + 7, cx + torsoW * 0.42, topY)
        ..lineTo(cx + torsoW, topY + 6)
        ..lineTo(cx + torsoW * 0.78, waistY)
        ..lineTo(cx + hemW, bottomY)
        ..quadraticBezierTo(cx, bottomY + 5, cx - hemW, bottomY)
        ..lineTo(cx - torsoW * 0.78, waistY)
        ..lineTo(cx - torsoW, topY + 6)
        ..close();
      canvas.drawPath(dress, fill);
      canvas.drawPath(dress, stroke);
      canvas.drawLine(
        Offset(cx - torsoW * 0.78, waistY),
        Offset(cx + torsoW * 0.78, waistY),
        stroke..strokeWidth = 0.85,
      );
      return;
    }

    // Top / Outerwear with natural sleeves & center placket
    final torsoW = width * 0.28;
    final sleeveDrop = category == 'outerwear' ? bodyH * 0.68 : bodyH * 0.56;
    final sleeveOut = width * 0.47;
    final garment = Path()
      ..moveTo(cx - torsoW * 0.45, topY)
      ..quadraticBezierTo(cx, topY + 6, cx + torsoW * 0.45, topY)
      ..lineTo(cx + shoulderSpan * 0.92, topY + 5)
      ..lineTo(cx + sleeveOut, topY + sleeveDrop)
      ..lineTo(cx + torsoW * 1.15, topY + sleeveDrop + 2)
      ..lineTo(cx + torsoW, topY + 24)
      ..lineTo(cx + torsoW * 1.04, bottomY)
      ..quadraticBezierTo(cx, bottomY + 3, cx - torsoW * 1.04, bottomY)
      ..lineTo(cx - torsoW, topY + 24)
      ..lineTo(cx - torsoW * 1.15, topY + sleeveDrop + 2)
      ..lineTo(cx - sleeveOut, topY + sleeveDrop)
      ..lineTo(cx - shoulderSpan * 0.92, topY + 5)
      ..close();
    canvas.drawPath(garment, fill);
    canvas.drawPath(garment, stroke);
    // Subtle collar/placket line
    canvas.drawLine(
      Offset(cx, topY + 6),
      Offset(cx, bottomY - 4),
      stroke..strokeWidth = 0.85,
    );
  }

  @override
  bool shouldRepaint(_AtelierHangingRackPainter oldDelegate) =>
      oldDelegate.items != items || oldDelegate.colors != colors;
}

class _FoldedStackPainter extends CustomPainter {
  const _FoldedStackPainter({
    required this.fillColor,
    required this.inkColor,
  });

  final Color fillColor;
  final Color inkColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = math.min(size.width * 0.86, 48.0);
    final h = math.min(size.height * 0.72, 42.0);
    final left = (size.width - w) / 2;
    final top = (size.height - h) / 2;
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, w, h),
      const Radius.circular(6),
    );
    final ink = Paint()
      ..color = inkColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    canvas.drawRRect(rect, Paint()..color = fillColor);
    canvas.drawRRect(rect, ink);
    canvas.drawLine(
      Offset(left + 4, top + h * 0.45),
      Offset(left + w - 4, top + h * 0.45),
      ink..strokeWidth = 0.85,
    );
  }

  @override
  bool shouldRepaint(_FoldedStackPainter oldDelegate) =>
      oldDelegate.fillColor != fillColor || oldDelegate.inkColor != inkColor;
}

class _ShoeSilhouettePainter extends CustomPainter {
  const _ShoeSilhouettePainter({
    required this.fillColor,
    required this.soleColor,
    required this.inkColor,
  });

  final Color fillColor;
  final Color soleColor;
  final Color inkColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = math.min(size.width * 0.78, 56.0);
    final h = math.min(size.height * 0.65, 30.0);
    final left = (size.width - w) / 2;
    final bottom = size.height - 2;
    final top = bottom - h;

    final upper = Path()
      ..moveTo(left + w * 0.08, bottom - 4)
      ..lineTo(left + w * 0.12, top + h * 0.2)
      ..lineTo(left + w * 0.38, top + h * 0.25)
      ..quadraticBezierTo(
        left + w * 0.56,
        top + h * 0.52,
        left + w * 0.82,
        top + h * 0.56,
      )
      ..quadraticBezierTo(left + w, top + h * 0.64, left + w * 0.96, bottom - 4)
      ..close();
    final ink = Paint()
      ..color = inkColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(upper, Paint()..color = fillColor);
    canvas.drawPath(upper, ink);
    final sole = Rect.fromLTWH(left + w * 0.06, bottom - 4, w * 0.9, 4);
    canvas.drawRect(sole, Paint()..color = soleColor);
    canvas.drawRect(sole, ink..strokeWidth = 0.9);
  }

  @override
  bool shouldRepaint(_ShoeSilhouettePainter oldDelegate) =>
      oldDelegate.fillColor != fillColor;
}

class _AccessorySilhouettePainter extends CustomPainter {
  const _AccessorySilhouettePainter({
    required this.variant,
    required this.fillColor,
    required this.inkColor,
  });

  final int variant;
  final Color fillColor;
  final Color inkColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final s = math.min(size.width, size.height) * 0.38;
    final fill = Paint()..color = fillColor;
    final ink = Paint()
      ..color = inkColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;

    if (variant % 2 == 0) {
      // Structured handbag silhouette
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(cx, cy - s * 0.45),
          width: s * 0.85,
          height: s * 0.7,
        ),
        math.pi,
        math.pi,
        false,
        ink,
      );
      final body = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(cx, cy + s * 0.2),
          width: s * 1.35,
          height: s * 0.95,
        ),
        const Radius.circular(5),
      );
      canvas.drawRRect(body, fill);
      canvas.drawRRect(body, ink);
    } else {
      // Folded scarf / hat accent
      final circle = Rect.fromCircle(center: Offset(cx, cy), radius: s * 0.68);
      canvas.drawOval(circle, fill);
      canvas.drawOval(circle, ink);
    }
  }

  @override
  bool shouldRepaint(_AccessorySilhouettePainter oldDelegate) =>
      oldDelegate.variant != variant || oldDelegate.fillColor != fillColor;
}

class _DoorTexturePainter extends CustomPainter {
  const _DoorTexturePainter({
    required this.isRattan,
    required this.isSlats,
    required this.shadeColor,
    required this.interiorColor,
    required this.inkColor,
  });

  final bool isRattan;
  final bool isSlats;
  final Color shadeColor;
  final Color interiorColor;
  final Color inkColor;

  @override
  void paint(Canvas canvas, Size size) {
    final inset = Rect.fromLTWH(2, 2, size.width - 4, size.height - 4);
    final framePaint = Paint()
      ..color = inkColor.withValues(alpha: 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    if (isRattan) {
      canvas.drawRect(
        inset,
        Paint()..color = interiorColor.withValues(alpha: 0.85),
      );
      canvas.drawRect(inset, framePaint);
      final weavePaint = Paint()
        ..color = shadeColor.withValues(alpha: 0.55)
        ..strokeWidth = 0.9;
      for (double y = inset.top + 8; y < inset.bottom; y += 8) {
        canvas.drawLine(
          Offset(inset.left, y),
          Offset(inset.right, y),
          weavePaint,
        );
      }
      for (double x = inset.left + 8; x < inset.right; x += 8) {
        canvas.drawLine(
          Offset(x, inset.top),
          Offset(x, inset.bottom),
          weavePaint,
        );
      }
    } else if (isSlats) {
      canvas.drawRect(inset, framePaint);
      final slatPaint = Paint()
        ..color = shadeColor.withValues(alpha: 0.6)
        ..strokeWidth = 1.1;
      for (double x = inset.left + 6; x < inset.right; x += 7) {
        canvas.drawLine(
          Offset(x, inset.top + 2),
          Offset(x, inset.bottom - 2),
          slatPaint,
        );
      }
    } else {
      // Classic upper & lower inset wood panels
      final split = inset.height * 0.56;
      final topPanel = Rect.fromLTWH(
        inset.left,
        inset.top,
        inset.width,
        split - 4,
      );
      final bottomPanel = Rect.fromLTWH(
        inset.left,
        inset.top + split + 4,
        inset.width,
        inset.height - split - 4,
      );
      canvas.drawRect(topPanel, framePaint);
      canvas.drawRect(bottomPanel, framePaint);
    }
  }

  @override
  bool shouldRepaint(_DoorTexturePainter oldDelegate) =>
      oldDelegate.isRattan != isRattan || oldDelegate.isSlats != isSlats;
}

class _GlassSheenPainter extends CustomPainter {
  const _GlassSheenPainter(this.sheenColor);

  final Color sheenColor;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.15, 0)
      ..lineTo(size.width * 0.38, 0)
      ..lineTo(size.width * 0.08, size.height)
      ..lineTo(0, size.height)
      ..lineTo(0, size.height * 0.65)
      ..close();
    canvas.drawPath(
      path,
      Paint()..color = sheenColor.withValues(alpha: 0.24),
    );
  }

  @override
  bool shouldRepaint(_GlassSheenPainter oldDelegate) => false;
}

part of 'walkin_cabinet_card.dart';

class _SwingingDoorCabinetBody extends StatelessWidget {
  const _SwingingDoorCabinetBody({
    required this.style,
    required this.previewItems,
    required this.doorAngle,
    required this.interiorDarkness,
    required this.colors,
  });

  final AtelierCabinetStyle style;
  final List<GarmentItem> previewItems;
  final double doorAngle;
  final double interiorDarkness;
  final ClosetColors colors;

  @override
  Widget build(BuildContext context) {
    final isRattan = style == AtelierCabinetStyle.rattanDoor;
    final isSlats = style == AtelierCabinetStyle.archedSlats;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Interior oak recess + spotlight + brass rod + hanging items
        Container(
          decoration: BoxDecoration(
            color: colors.oakInterior,
            border: Border.all(color: colors.cabinetInk, width: 1.1),
            gradient: RadialGradient(
              center: const Alignment(0, -0.85),
              radius: 1.15,
              colors: [
                colors.canvas.withValues(alpha: 0.65),
                colors.oakInterior,
              ],
            ),
          ),
          child: Column(
            children: [
              const SizedBox(height: 14),
              // Brushed brass hanging rod
              Container(
                height: 5,
                margin: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  color: colors.brushedBrass,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: colors.cabinetInk, width: 0.9),
                ),
              ),
              Expanded(
                child: previewItems.isEmpty
                    ? Center(
                        child: Icon(
                          Icons.checkroom_outlined,
                          size: 32,
                          color: colors.oakShade.withValues(alpha: 0.45),
                        ),
                      )
                    : Stack(
                        fit: StackFit.expand,
                        children: [
                          // Subtle interior wooden floor depth at cabinet base
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            height: 20,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: colors.oakShade.withValues(alpha: 0.16),
                                border: Border(
                                  top: BorderSide(
                                    color: colors.oakShade.withValues(
                                      alpha: 0.35,
                                    ),
                                    width: 1,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                            child: _AtelierHangingRack(
                              items: previewItems,
                              colors: colors,
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
        // Interior shadow veil that fades out as the doors swing open
        if (interiorDarkness > 0.005)
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(
                color: colors.cabinetInk.withValues(alpha: interiorDarkness),
              ),
            ),
          ),
        // Left & Right 3D swinging doors (open outward toward the viewer)
        Positioned.fill(
          child: Row(
            children: [
              Expanded(
                child: Transform(
                  alignment: Alignment.centerLeft,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0008)
                    ..rotateY(doorAngle),
                  child: _CabinetDoorPanel(
                    isLeft: true,
                    isRattan: isRattan,
                    isSlats: isSlats,
                    colors: colors,
                  ),
                ),
              ),
              Expanded(
                child: Transform(
                  alignment: Alignment.centerRight,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0008)
                    ..rotateY(-doorAngle),
                  child: _CabinetDoorPanel(
                    isLeft: false,
                    isRattan: isRattan,
                    isSlats: isSlats,
                    colors: colors,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CabinetDoorPanel extends StatelessWidget {
  const _CabinetDoorPanel({
    required this.isLeft,
    required this.isRattan,
    required this.isSlats,
    required this.colors,
  });

  final bool isLeft;
  final bool isRattan;
  final bool isSlats;
  final ClosetColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: colors.honeyOak,
        border: Border.all(color: colors.cabinetInk, width: 1.1),
        boxShadow: [
          BoxShadow(
            color: colors.cabinetInk.withValues(alpha: 0.16),
            blurRadius: 8,
            offset: Offset(isLeft ? 3 : -3, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(6),
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _DoorTexturePainter(
                isRattan: isRattan,
                isSlats: isSlats,
                shadeColor: colors.oakShade,
                interiorColor: colors.oakInterior,
                inkColor: colors.cabinetInk,
              ),
            ),
          ),
          Align(
            alignment: isLeft ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 4,
              height: 28,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                color: colors.brushedBrass,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: colors.cabinetInk, width: 0.8),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DrawersCabinetBody extends StatelessWidget {
  const _DrawersCabinetBody({
    required this.previewItems,
    required this.drawerPull,
    required this.interiorDarkness,
    required this.colors,
  });

  final List<GarmentItem> previewItems;
  final double drawerPull;
  final double interiorDarkness;
  final ClosetColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: colors.oakInterior,
        border: Border.all(color: colors.cabinetInk, width: 1.1),
      ),
      padding: const EdgeInsets.all(6),
      child: Column(
        children: [
          // Top openable preview recess
          Expanded(
            flex: 5,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: colors.oakInterior,
                    border: Border.all(color: colors.cabinetInk, width: 1),
                  ),
                  padding: const EdgeInsets.all(6),
                  child: previewItems.isEmpty
                      ? Center(
                          child: Icon(
                            Icons.dry_cleaning_outlined,
                            color: colors.oakShade.withValues(alpha: 0.5),
                          ),
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            for (final item in previewItems.take(3))
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 8,
                                  ),
                                  child: CustomPaint(
                                    size: Size.infinite,
                                    painter: _FoldedStackPainter(
                                      fillColor: _atelierTintFor(item, colors),
                                      inkColor: colors.cabinetInk,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
                if (interiorDarkness > 0.005)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ColoredBox(
                        color: colors.cabinetInk.withValues(
                          alpha: interiorDarkness,
                        ),
                      ),
                    ),
                  ),
                // Sliding top drawer front
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: -drawerPull * 14,
                  top: drawerPull * 54,
                  child: _DrawerFront(colors: colors),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(flex: 3, child: _DrawerFront(colors: colors)),
          const SizedBox(height: 6),
          Expanded(flex: 3, child: _DrawerFront(colors: colors)),
        ],
      ),
    );
  }
}

class _DrawerFront extends StatelessWidget {
  const _DrawerFront({required this.colors});

  final ClosetColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: colors.honeyOak,
        border: Border.all(color: colors.cabinetInk, width: 1.1),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Center(
        child: Container(
          width: 34,
          height: 5,
          decoration: BoxDecoration(
            color: colors.brushedBrass,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: colors.cabinetInk, width: 0.8),
          ),
        ),
      ),
    );
  }
}

class _OpenShoeRackBody extends StatelessWidget {
  const _OpenShoeRackBody({
    required this.previewItems,
    required this.colors,
  });

  final List<GarmentItem> previewItems;
  final ClosetColors colors;

  @override
  Widget build(BuildContext context) {
    final topRow = previewItems.take(2).toList(growable: false);
    final midRow = previewItems.skip(2).take(2).toList(growable: false);
    final botRow = previewItems.skip(4).take(1).toList(growable: false);

    Widget buildShelf(List<GarmentItem> rowItems) {
      return Expanded(
        child: Column(
          children: [
            Expanded(
              child: rowItems.isEmpty
                  ? const SizedBox.shrink()
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        for (final item in rowItems)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: CustomPaint(
                                size: Size.infinite,
                                painter: _ShoeSilhouettePainter(
                                  fillColor: _atelierTintFor(item, colors),
                                  soleColor: colors.canvas,
                                  inkColor: colors.cabinetInk,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
            Container(
              height: 6,
              decoration: BoxDecoration(
                color: colors.oakShade,
                border: Border.all(color: colors.cabinetInk, width: 0.9),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: colors.oakInterior,
        border: Border.all(color: colors.cabinetInk, width: 1.1),
      ),
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
      child: Column(
        children: [
          buildShelf(topRow),
          const SizedBox(height: 4),
          buildShelf(midRow),
          const SizedBox(height: 4),
          buildShelf(botRow),
        ],
      ),
    );
  }
}

class _GlassVelvetCaseBody extends StatelessWidget {
  const _GlassVelvetCaseBody({
    required this.previewItems,
    required this.colors,
  });

  final List<GarmentItem> previewItems;
  final ClosetColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: colors.softStone,
        border: Border.all(color: colors.cabinetInk, width: 1.1),
      ),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              children: [
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: colors.canvas,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: colors.hairlineSand),
                    ),
                    padding: const EdgeInsets.all(4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        for (var i = 0;
                            i < previewItems.take(3).length;
                            i++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: CustomPaint(
                                size: Size.infinite,
                                painter: _AccessorySilhouettePainter(
                                  variant: i,
                                  fillColor: _atelierTintFor(
                                    previewItems[i],
                                    colors,
                                  ),
                                  inkColor: colors.cabinetInk,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: colors.canvas,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: colors.hairlineSand),
                    ),
                    padding: const EdgeInsets.all(4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        for (var i = 0;
                            i < previewItems.skip(3).take(2).length;
                            i++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: CustomPaint(
                                size: Size.infinite,
                                painter: _AccessorySilhouettePainter(
                                  variant: i + 1,
                                  fillColor: _atelierTintFor(
                                    previewItems.skip(3).elementAt(i),
                                    colors,
                                  ),
                                  inkColor: colors.cabinetInk,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Subtle diagonal glass reflection
          IgnorePointer(
            child: CustomPaint(
              size: Size.infinite,
              painter: _GlassSheenPainter(colors.canvas),
            ),
          ),
        ],
      ),
    );
  }
}

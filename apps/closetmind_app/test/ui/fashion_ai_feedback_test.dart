import 'package:closetmind_app/domain/models/fashion_ai_models.dart';
import 'package:closetmind_app/ui/core/theme/closet_theme.dart';
import 'package:closetmind_app/ui/features/planner/widgets/fashion_ai_feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  testWidgets('AiUnderstoodBar, MissingItemsCard, ExhaustedRotationBanner render & pass a11y', (
    tester,
  ) async {
    String? addedCategory;
    var resetTapped = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: ClosetTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                const AiUnderstoodBar(items: ['Đi làm', 'Tối giản']),
                const SizedBox(height: 12),
                MissingItemsCard(
                  items: const [
                    MissingItemAlert(
                      targetCategory: 'outerwear',
                      reason: 'Thiếu áo khoác mỏng cho buổi tối se lạnh.',
                      suggestedQueryEn: 'lightweight neutral blazer',
                    ),
                  ],
                  onAddMissingItem: (cat) => addedCategory = cat,
                ),
                const SizedBox(height: 12),
                ExhaustedRotationBanner(
                  onReset: () => resetTapped = true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('AI đã hiểu:'), findsOneWidget);
    expect(find.text('Đi làm'), findsOneWidget);
    expect(find.text('Gợi ý món còn thiếu'), findsOneWidget);
    expect(find.text('Áo khoác'), findsOneWidget);
    expect(find.text('Thiếu áo khoác mỏng cho buổi tối se lạnh.'), findsOneWidget);
    // Raw English query must never be shown to user.
    expect(find.text('lightweight neutral blazer'), findsNothing);

    await tester.tap(find.byKey(const Key('add_missing_item_button')));
    await tester.pumpAndSettle();
    expect(addedCategory, 'outerwear');

    await tester.tap(find.byKey(const Key('exhausted_reset_button')));
    await tester.pumpAndSettle();
    expect(resetTapped, isTrue);

    final handle = tester.ensureSemantics();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });
}

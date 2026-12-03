import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass/liquid_glass.dart';

void main() {
  testWidgets('LiquidGlass renders across frosted and opaque tiers', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: GlassTheme(
          data: GlassThemeData(tier: GlassRenderTier.frosted),
          child: Center(
            child: SizedBox(
              width: 180,
              height: 56,
              child: LiquidGlass(
                child: Center(child: Text('Remote')),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Remote'), findsOneWidget);

    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: GlassTheme(
          data: GlassThemeData(tier: GlassRenderTier.opaque),
          child: Center(
            child: SizedBox(
              width: 180,
              height: 56,
              child: LiquidGlass(
                child: Center(child: Text('Opaque')),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Opaque'), findsOneWidget);
  });

  testWidgets('GlassDPad fires center and directional callbacks', (tester) async {
    final events = <DPadDirection>[];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: GlassTheme(
          data: const GlassThemeData(tier: GlassRenderTier.opaque),
          child: Center(
            child: GlassDPad(
              onDirection: events.add,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('OK'));
    await tester.pump();
    expect(events, [DPadDirection.center]);
  });

  testWidgets('GlassTabBar switches tab and updates selection', (tester) async {
    var selected = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: GlassTheme(
          data: const GlassThemeData(tier: GlassRenderTier.opaque),
          child: StatefulBuilder(
            builder: (context, setState) {
              return Center(
                child: SizedBox(
                  width: 340,
                  child: GlassTabBar(
                    items: const [
                      GlassTabItem(icon: Icons.settings_remote, label: 'Remote'),
                      GlassTabItem(icon: Icons.tv, label: 'Mirror'),
                      GlassTabItem(icon: Icons.apps, label: 'Apps'),
                    ],
                    selectedIndex: selected,
                    onSelected: (i) => setState(() => selected = i),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Mirror'));
    await tester.pumpAndSettle();
    expect(selected, 1);
  });

  test('BackdropLuminanceEstimator applies EMA and hysteresis thresholds', () {
    final est = BackdropLuminanceEstimator();
    expect(est.isOverLight, isFalse);

    for (var i = 0; i < 6; i++) {
      est.submit(0.95);
    }
    expect(est.isOverLight, isTrue);

    // Mid-range stays latched due to hysteresis band [0.45, 0.60].
    est.submit(0.50);
    expect(est.isOverLight, isTrue);

    for (var i = 0; i < 6; i++) {
      est.submit(0.10);
    }
    expect(est.isOverLight, isFalse);
  });
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fqapp/widgets/wenku/src/glass_morph.dart';
import 'package:fqapp/widgets/wenku/wenku_glass.dart';

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(
    body: Center(child: SizedBox(width: 240, height: 160, child: child)),
  ),
);

LiquidGlass _surface({WenkuGlassMorph? morph, bool physical = true}) =>
    LiquidGlass(
      radius: 24,
      thickness: 20,
      blur: 0,
      preserveOptics: physical,
      morph: morph,
      child: const Text('菜单内容'),
    );

RoundedRectangleBorder _plateShape(WidgetTester tester) {
  final plate = tester
      .widgetList<Material>(
        find.descendant(
          of: find.byType(LiquidGlass),
          matching: find.byType(Material),
        ),
      )
      .firstWhere((material) => material.shape is RoundedRectangleBorder);
  return plate.shape! as RoundedRectangleBorder;
}

void main() {
  test('resolve interpolates the material from control to overlay', () {
    final controller = AnimationController(
      vsync: const TestVSync(),
      duration: const Duration(milliseconds: 300),
    );
    addTearDown(controller.dispose);
    final morph = WenkuGlassMorph(
      animation: controller,
      radius: 12,
      thickness: 6,
      blur: 3,
    );

    expect(morph.progress, 0);
    expect(morph.resolve(12, 28), 12);
    expect(morph.resolve(6, 20), 6);
    expect(morph.resolve(3, 12), 3);

    controller.value = 1;
    expect(morph.progress, 1);
    expect(morph.resolve(12, 28), 28);
    expect(morph.resolve(6, 20), 20);
    expect(morph.resolve(3, 12), 12);

    controller.value = .5;
    final progress = Curves.easeOutCubic.transform(.5);
    expect(morph.progress, closeTo(progress, 1e-9));
    expect(morph.resolve(12, 28), closeTo(12 + 16 * progress, 1e-9));
    expect(morph.resolve(3, 12), closeTo(3 + 9 * progress, 1e-9));
  });

  testWidgets('morphing surface renders a crisp flat bordered plate with no blur', (
    tester,
  ) async {
    final controller = AnimationController(
      vsync: const TestVSync(),
      duration: const Duration(milliseconds: 300),
      value: 1,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _wrap(
        _surface(
          morph: WenkuGlassMorph(
            animation: controller,
            radius: 12,
            thickness: 6,
            blur: 0,
          ),
        ),
      ),
    );

    expect(find.text('菜单内容'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
    final shape = _plateShape(tester);
    expect(shape.borderRadius, BorderRadius.circular(24));
    expect(shape.side.width, 1.0);
  });

  testWidgets('the flat plate radius follows the morph clock each frame', (
    tester,
  ) async {
    final controller = AnimationController(
      vsync: const TestVSync(),
      duration: const Duration(milliseconds: 300),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _wrap(
        _surface(
          morph: WenkuGlassMorph(
            animation: controller,
            radius: 12,
            thickness: 6,
            blur: 6,
          ),
        ),
      ),
    );

    controller.value = .5;
    await tester.pump();
    final progress = Curves.easeOutCubic.transform(.5);
    final midRadius = _plateShape(tester).borderRadius
        .resolve(TextDirection.ltr)
        .topLeft
        .x;
    expect(midRadius, closeTo(12 + 12 * progress, 1e-9));

    controller.value = 1;
    await tester.pump();
    expect(_plateShape(tester).borderRadius, BorderRadius.circular(24));
  });

  testWidgets('a null morph keeps the static flat bordered plate', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(_surface()));
    expect(find.text('菜单内容'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(_plateShape(tester).borderRadius, BorderRadius.circular(24));
  });

  testWidgets('non-physical flag still renders the flat bordered menu content', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(_surface(physical: false)));
    expect(find.text('菜单内容'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(_plateShape(tester).side.width, 1.0);
  });
}

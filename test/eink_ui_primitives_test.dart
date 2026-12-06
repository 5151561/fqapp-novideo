import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fqapp/services/eink_refresh.dart';
import 'package:fqapp/services/reader_preferences.dart';
import 'package:fqapp/ui/core/eink/eink_flash_overlay.dart';
import 'package:fqapp/ui/core/eink/eink_loading.dart';
import 'package:fqapp/ui/core/eink/eink_overlays.dart';
import 'package:fqapp/widgets/home/classic_home_skeleton.dart';
import 'package:fqapp/widgets/reader/reader_classic_chrome.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('EinkLoadingIndicator & EinkSkeletonBox', () {
    testWidgets('EinkLoadingIndicator renders static black-bordered pill with zero tickers', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                EinkLoadingIndicator(),
                EinkLoadingIndicator(label: '正在刷新内容', compact: true),
              ],
            ),
          ),
        ),
      );

      // Static widget: pumpAndSettle completes immediately with zero animations.
      await tester.pumpAndSettle();

      expect(find.text('加载中…'), findsOneWidget);
      expect(find.text('正在刷新内容'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      final container = tester.widget<Container>(
        find.descendant(
          of: find.byType(EinkLoadingIndicator).first,
          matching: find.byType(Container),
        ),
      );
      final decoration = container.decoration! as BoxDecoration;
      expect(decoration.color, Colors.white);
      expect(decoration.border, Border.all(color: Colors.black, width: 1.0));
    });

    testWidgets('EinkSkeletonBox renders white fill with 1.0dp black border', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EinkSkeletonBox(
              width: 120,
              height: 24,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final box = tester.widget<Container>(
        find.descendant(
          of: find.byType(EinkSkeletonBox),
          matching: find.byType(Container),
        ),
      );
      final decoration = box.decoration! as BoxDecoration;
      expect(decoration.color, Colors.white);
      expect(decoration.border, Border.all(color: Colors.black, width: 1.0));
      expect(decoration.borderRadius, BorderRadius.circular(6));
      expect(tester.getSize(find.byType(EinkSkeletonBox)), const Size(120, 24));
    });

    testWidgets('ClassicHomeSkeleton is static with EinkSkeletonBox and zero tickers', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: ClassicHomeSkeleton()),
          ),
        ),
      );

      // Previously this hung pumpAndSettle because of _pulse AnimationController.
      await tester.pumpAndSettle();

      expect(find.byType(EinkSkeletonBox), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(ClassicHomeSkeleton),
          matching: find.byType(FadeTransition),
        ),
        findsNothing,
      );
    });
  });

  group('Eink overlays & routes', () {
    testWidgets('EinkPageRoute swaps instantaneously with zero durations', (
      tester,
    ) async {
      final route = EinkPageRoute<String>(
        builder: (_) => const Scaffold(body: Text('second-page')),
      );
      expect(route.transitionDuration, Duration.zero);
      expect(route.reverseTransitionDuration, Duration.zero);

      late BuildContext rootContext;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              rootContext = context;
              return const Scaffold(body: Text('first-page'));
            },
          ),
        ),
      );

      final resultFuture = Navigator.of(rootContext).push(route);
      await tester.pump();
      expect(find.text('second-page'), findsOneWidget);

      Navigator.of(rootContext).pop('done');
      await tester.pump();
      expect(find.text('first-page'), findsOneWidget);
      expect(await resultFuture, 'done');
    });

    testWidgets('showEinkModalBottomSheet applies white bg, 1.5dp black border, no animation', (
      tester,
    ) async {
      late BuildContext hostContext;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              hostContext = context;
              return const Scaffold(body: SizedBox.shrink());
            },
          ),
        ),
      );

      final resultFuture = showEinkModalBottomSheet<String>(
        context: hostContext,
        builder: (sheetContext) => TextButton(
          onPressed: () => Navigator.of(sheetContext).pop('picked'),
          child: const Text('sheet-item'),
        ),
      );
      await tester.pump();

      expect(find.text('sheet-item'), findsOneWidget);

      final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
      expect(sheet.backgroundColor, Colors.white);
      expect(sheet.elevation, 0);
      final shape = sheet.shape! as RoundedRectangleBorder;
      expect(shape.side, const BorderSide(color: Colors.black, width: 1.5));

      await tester.tap(find.text('sheet-item'));
      await tester.pump();
      expect(await resultFuture, 'picked');
    });

    testWidgets('showEinkDialog opens instantaneously with crisp bordered DialogTheme', (
      tester,
    ) async {
      late BuildContext hostContext;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              hostContext = context;
              return const Scaffold(body: SizedBox.shrink());
            },
          ),
        ),
      );

      final resultFuture = showEinkDialog<bool>(
        context: hostContext,
        builder: (dialogContext) => AlertDialog(
          title: const Text('eink-dialog-title'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('确定'),
            ),
          ],
        ),
      );
      await tester.pump();

      expect(find.text('eink-dialog-title'), findsOneWidget);
      final dialogTheme = Theme.of(
        tester.element(find.text('eink-dialog-title')),
      ).dialogTheme;
      expect(dialogTheme.backgroundColor, Colors.white);
      expect(dialogTheme.elevation, 0);
      final shape = dialogTheme.shape! as RoundedRectangleBorder;
      expect(shape.side, const BorderSide(color: Colors.black, width: 1.5));

      await tester.tap(find.text('确定'));
      await tester.pump();
      expect(await resultFuture, isTrue);
    });
  });

  group('EinkFlashOverlay & ReaderClassicToolbar manual refresh', () {
    testWidgets('EinkFlashOverlay flashes white for 150ms then clears', (
      tester,
    ) async {
      final flash = ValueNotifier<int>(0);
      addTearDown(flash.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: EinkFlashOverlay(
            flashRequest: flash,
            child: const Scaffold(body: Text('reader-body')),
          ),
        ),
      );

      const scrimKey = ValueKey('eink-flash-overlay-scrim');
      expect(find.byKey(scrimKey), findsNothing);

      flash.value++;
      await tester.pump();
      expect(find.byKey(scrimKey), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(scrimKey), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byKey(scrimKey), findsNothing);
    });

    testWidgets('ReaderClassicToolbar 全刷 button triggers EinkRefreshService.requestRefresh', (
      tester,
    ) async {
      const channel = MethodChannel('fqapp/eink-refresh');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'isSupported') return false;
        return null;
      });
      EinkRefreshService.instance.resetCacheForTesting();
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        EinkRefreshService.instance.resetCacheForTesting();
      });
      final before = EinkRefreshService.instance.flashRequest.value;

      await tester.pumpWidget(
        MaterialApp(
          home: EinkFlashOverlay(
            child: Scaffold(
              body: ReaderClassicToolbar(
                preset: ReaderThemePreset.eink,
                showCache: true,
                showComments: false,
                inShelf: false,
                onBack: () {},
                onCache: () {},
                onComments: () {},
                onShelf: () {},
                onShare: () {},
                onMore: () {},
              ),
            ),
          ),
        ),
      );

      final refreshBtn = find.byKey(const ValueKey('reader-eink-refresh'));
      expect(refreshBtn, findsOneWidget);
      expect(find.text('全刷'), findsOneWidget);
      expect(find.byTooltip('全刷屏幕'), findsOneWidget);

      await tester.tap(refreshBtn);
      await tester.pump();
      await tester.pump();

      expect(EinkRefreshService.instance.flashRequest.value, before + 1);
      expect(
        find.byKey(const ValueKey('eink-flash-overlay-scrim')),
        findsOneWidget,
      );

      await tester.pump(const Duration(milliseconds: 160));
      expect(
        find.byKey(const ValueKey('eink-flash-overlay-scrim')),
        findsNothing,
      );
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/app/router.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../support/routed_app.dart';

void main() {
  // 迁到 go_router 的页面仍用 Navigator.pop(context, result) 回传结果（弹窗与
  // 页面共用同一套关闭写法），这里钉住两者之间的契约。
  testWidgets('Navigator.pop 的结果会交还给 pushPage 的调用方', (tester) async {
    Object? result = 'unset';
    await tester.pumpWidget(
      RoutedTestApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await context.pushPage<String>(
                AppRoutes.imageViewer,
                Builder(
                  builder: (inner) => TextButton(
                    onPressed: () => Navigator.pop(inner, 'picked'),
                    child: const Text('pick'),
                  ),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('pick'), findsOneWidget);
    expect(find.text('open'), findsNothing);

    await tester.tap(find.text('pick'));
    await tester.pumpAndSettle();
    expect(result, 'picked');
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('replacePage 顶掉当前页，返回时回到更早的一页', (tester) async {
    await tester.pumpWidget(
      RoutedTestApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => context.pushPage<void>(
              AppRoutes.imageViewer,
              Builder(
                builder: (middle) => TextButton(
                  onPressed: () => middle.replacePage<void>(
                    AppRoutes.imageViewer,
                    Builder(
                      builder: (last) => TextButton(
                        onPressed: () => Navigator.pop(last),
                        child: const Text('last'),
                      ),
                    ),
                  ),
                  child: const Text('middle'),
                ),
              ),
            ),
            child: const Text('first'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('first'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('middle'));
    await tester.pumpAndSettle();
    expect(find.text('last'), findsOneWidget);
    expect(find.text('middle'), findsNothing);

    await tester.tap(find.text('last'));
    await tester.pumpAndSettle();
    expect(find.text('first'), findsOneWidget);
  });

  testWidgets('缺少页面参数的路径落到错误页，而不是半初始化的页面', (tester) async {
    await tester.pumpWidget(
      RoutedTestApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => context.push(AppRoutes.reader),
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('页面不存在'), findsOneWidget);
  });
}

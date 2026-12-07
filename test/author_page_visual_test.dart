import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/author_profile.dart';
import 'package:fqapp/pages/author_page.dart';
import 'package:material_ui/material_ui.dart';

/// 作者页：下拉刷新重新加载资料，等级章跟随色板（墨水屏黑）。
const _author = AuthorProfile(
  id: '1988336383174046',
  name: '七彩虹桥的吕师傅',
  description: '人生是旷野呀朋友！',
  level: '作家Lv.5',
  followerCount: 20905,
  workCount: 5,
  works: [
    AuthorWork(
      id: '7676082357077543960',
      title: '发现青梅真香且喜欢我，我重生了',
      abstract: '【轻松校园】',
      category: '都市脑洞',
      creationStatus: 1,
      wordNumber: 115815,
    ),
    AuthorWork(
      id: '7491705400958405694',
      title: '霸凌？穿书黄毛！学霸也是霸！',
      category: '都市脑洞',
      creationStatus: 0,
      wordNumber: 1328318,
    ),
  ],
);

void main() {
  Future<void> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pumpWidget(
      MaterialApp(
        home: AuthorPage(
          authorId: _author.id,
          fallbackName: _author.name,
          loader: (_) async => _author,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('下拉刷新会重新加载作者资料', (tester) async {
    var calls = 0;
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pumpWidget(
      MaterialApp(
        home: AuthorPage(
          authorId: _author.id,
          fallbackName: _author.name,
          loader: (_) async {
            calls++;
            return _author;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, 1);
    await tester.fling(
      find.byKey(const Key('author_scroll')),
      const Offset(0, 320),
      1000,
    );
    await tester.pumpAndSettle();
    expect(calls, 2);
  });

  testWidgets('墨水屏等级章白底黑字黑描边', (tester) async {
    await pump(tester);

    final level = tester.widget<Text>(find.text('作家Lv.5'));
    expect(level.style?.color, Colors.black);
    final chip = tester
        .widgetList<Container>(
          find.ancestor(
            of: find.text('作家Lv.5'),
            matching: find.byType(Container),
          ),
        )
        .firstWhere(
          (container) =>
              (container.decoration as BoxDecoration?)?.borderRadius ==
              BorderRadius.circular(4),
        );
    final decoration = chip.decoration! as BoxDecoration;
    expect(decoration.color, Colors.white);
    expect((decoration.border! as Border).top.color, Colors.black);
  });
}

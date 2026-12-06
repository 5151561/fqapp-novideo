import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fqapp/widgets/detail/detail_description.dart';

void main() {
  testWidgets('description measurement merges the ambient text style', (
    tester,
  ) async {
    const width = 300.0;
    const base = TextStyle(fontSize: 13.5, height: 1.85);
    const ambient = TextStyle(letterSpacing: 6);
    String? longText;
    for (var length = 1; length <= 400; length++) {
      final candidate = List.filled(length, 'a').join();
      final plain = TextPainter(
        text: TextSpan(text: candidate, style: base),
        textDirection: TextDirection.ltr,
        maxLines: 3,
      )..layout(maxWidth: width);
      final plainFits = !plain.didExceedMaxLines;
      plain.dispose();

      final styled = TextPainter(
        text: TextSpan(text: candidate, style: ambient.merge(base)),
        textDirection: TextDirection.ltr,
        maxLines: 3,
      )..layout(maxWidth: width);
      final styledExceeds = styled.didExceedMaxLines;
      styled.dispose();

      if (plainFits && styledExceeds) {
        longText = candidate;
        break;
      }
    }
    expect(longText, isNotNull);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DefaultTextStyle(
            style: ambient,
            child: Center(
              child: SizedBox(
                width: width,
                child: DetailDescription(text: longText!),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('detail_description_toggle')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

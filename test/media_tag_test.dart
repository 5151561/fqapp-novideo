import 'package:flutter_test/flutter_test.dart';

import 'package:fqapp/models/media_item.dart';

void main() {
  group('MediaTag parsing', () {
    test('colorsFor prefers the theme set and falls back to the other', () {
      const both = MediaTag(
        text: 'x',
        lightColors: ['#111111'],
        darkColors: ['#222222'],
      );
      expect(both.colorsFor(dark: false), ['#111111']);
      expect(both.colorsFor(dark: true), ['#222222']);

      const lightOnly = MediaTag(text: 'x', lightColors: ['#111111']);
      expect(lightOnly.colorsFor(dark: true), ['#111111']);

      const darkOnly = MediaTag(text: 'x', darkColors: ['#222222']);
      expect(darkOnly.colorsFor(dark: false), ['#222222']);

      expect(const MediaTag(text: 'x').colorsFor(dark: true), isEmpty);
    });

    test('hasColors separates badges from plain labels', () {
      // Search results carry the kind label in the same field with no colours.
      expect(const MediaTag(text: '漫剧').hasColors, isFalse);
      expect(
        const MediaTag(text: '上新', lightColors: ['#00B876']).hasColors,
        isTrue,
      );
      // Either variant alone is enough.
      expect(
        const MediaTag(text: '上新', darkColors: ['#009962']).hasColors,
        isTrue,
      );
    });
  });
}

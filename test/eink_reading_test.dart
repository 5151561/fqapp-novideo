import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/widgets/reader/eink_image_provider.dart';
import 'package:fqapp/widgets/reader/eink_reading.dart';
import 'package:fqapp/services/reader_preferences.dart';

void main() {
  group('einkEffectiveTurnStyle', () {
    test('墨水屏强制 none，不管原翻页方式', () {
      for (final style in ReaderPageTurnStyle.values) {
        expect(
          einkEffectiveTurnStyle(
            eink: true,
            instantSwipeTurn: false,
            pageTurnStyle: style,
          ),
          ReaderPageTurnStyle.none,
        );
      }
    });

    test('非墨水屏时滑动直翻也强制 none', () {
      expect(
        einkEffectiveTurnStyle(
          eink: false,
          instantSwipeTurn: true,
          pageTurnStyle: ReaderPageTurnStyle.curl,
        ),
        ReaderPageTurnStyle.none,
      );
    });

    test('非墨水屏且未开直翻时透传原方式', () {
      expect(
        einkEffectiveTurnStyle(
          eink: false,
          instantSwipeTurn: false,
          pageTurnStyle: ReaderPageTurnStyle.curl,
        ),
        ReaderPageTurnStyle.curl,
      );
    });
  });

  group('einkEffectiveInstantSwipe', () {
    test('墨水屏强制直翻', () {
      expect(
        einkEffectiveInstantSwipe(eink: true, instantSwipeTurn: false),
        isTrue,
      );
    });

    test('非墨水屏透传用户开关', () {
      expect(
        einkEffectiveInstantSwipe(eink: false, instantSwipeTurn: false),
        isFalse,
      );
      expect(
        einkEffectiveInstantSwipe(eink: false, instantSwipeTurn: true),
        isTrue,
      );
    });
  });

  group('einkEffectiveFontWeight', () {
    test('墨水屏最低 500', () {
      expect(einkEffectiveFontWeight(eink: true, fontWeight: 300), 500);
      expect(einkEffectiveFontWeight(eink: true, fontWeight: 400), 500);
    });

    test('墨水屏保留用户更高的字重', () {
      expect(einkEffectiveFontWeight(eink: true, fontWeight: 600), 600);
    });

    test('非墨水屏透传', () {
      expect(einkEffectiveFontWeight(eink: false, fontWeight: 300), 300);
    });
  });

  group('einkDitherPixels', () {
    test('红蓝两像素：黑白场拉伸 + 灰度 + 误差扩散到 16 档', () {
      // 红：0.299*255=76.245 → 拉伸 (76.245-12)*255/228=71.853 → 量化 68，误差 3.853；
      // 蓝：0.114*255=29.07 → 拉伸 19.091 + 3.853*7/16=20.777 → 量化 17。
      final out = einkDitherPixels(
        Uint8List.fromList([255, 0, 0, 255, 0, 0, 255, 255]),
        2,
        1,
      );
      expect(out, [68, 68, 68, 255, 17, 17, 17, 255]);
    });

    test('扫图泛灰纸底白场裁剪：>= 240 输出纯白 255 且无灰点噪点', () {
      // 4×4 整块近似白纸底（RGB=245,245,245）。
      const width = 4;
      const height = 4;
      final paper = Uint8List(width * height * 4);
      for (var i = 0; i < paper.length; i += 4) {
        paper[i] = 245;
        paper[i + 1] = 245;
        paper[i + 2] = 245;
        paper[i + 3] = 255;
      }
      final out = einkDitherPixels(paper, width, height);
      for (var i = 0; i < out.length; i += 4) {
        expect(out[i], 255);
        expect(out[i + 1], 255);
        expect(out[i + 2], 255);
        expect(out[i + 3], 255);
      }
    });

    test('暗部黑场裁剪：纯黑与 <= 12 暗灰输出纯黑 0', () {
      final input = Uint8List.fromList([
        0, 0, 0, 255,
        10, 10, 10, 255,
        12, 12, 12, 255,
      ]);
      final out = einkDitherPixels(input, 3, 1);
      expect(out, [
        0, 0, 0, 255,
        0, 0, 0, 255,
        0, 0, 0, 255,
      ]);
    });

    test('中间灰阶保留渐变抖动层次', () {
      // 8×4 均匀中灰（128）：拉伸后约 129.74（位于 119 与 136 之间），
      // 误差扩散后应同时出现 119 与 136 两档，均值逼近目标灰度。
      const width = 8;
      const height = 4;
      final midtone = Uint8List(width * height * 4);
      for (var i = 0; i < midtone.length; i += 4) {
        midtone[i] = 128;
        midtone[i + 1] = 128;
        midtone[i + 2] = 128;
        midtone[i + 3] = 255;
      }
      final out = einkDitherPixels(midtone, width, height);
      final distinctLevels = <int>{};
      var sum = 0;
      for (var i = 0; i < out.length; i += 4) {
        expect(out[i], out[i + 1]);
        expect(out[i], out[i + 2]);
        expect(out[i] % 17, 0);
        distinctLevels.add(out[i]);
        sum += out[i];
      }
      expect(distinctLevels, containsAll(<int>[119, 136]));
      final mean = sum / (width * height);
      expect(mean, closeTo(129.74, 4.0));
    });

    test('EinkImageProvider 抖动像素上限对齐漫画 2048×8192', () {
      expect(EinkImageProvider.maxDitherPixels, 2048 * 8192);
    });

    test('输出只有 16 档灰阶，Alpha 原样保留', () {
      final input = Uint8List.fromList([
        200,
        100,
        50,
        128,
        10,
        20,
        30,
        0,
        255,
        255,
        255,
        255,
        0,
        0,
        0,
        64,
      ]);
      final out = einkDitherPixels(input, 2, 2);
      for (var i = 0; i < out.length; i += 4) {
        // R/G/B 相同且是 17 的倍数（16 档：0,17,...,255）。
        expect(out[i], out[i + 1]);
        expect(out[i], out[i + 2]);
        expect(out[i] % 17, 0);
        expect(out[i + 3], input[i + 3]);
      }
    });
  });
}

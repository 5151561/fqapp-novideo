import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/ui/features/novel_reader/view_models/reader_auto_turn_controller.dart';
import 'package:fqapp/ui/features/novel_reader/view_models/reader_chapter_text_cache.dart';
import 'package:fqapp/ui/features/novel_reader/view_models/reader_location_highlight.dart';
import 'package:fqapp/ui/features/novel_reader/view_models/reader_notice_controller.dart';
import 'package:fqapp/ui/features/novel_reader/view_models/reader_session_clock.dart';

void main() {
  group('ReaderNoticeController', () {
    test('a notice hides itself after its duration', () {
      fakeAsync((async) {
        final notice = ReaderNoticeController();
        var notified = 0;
        notice.addListener(() => notified++);

        notice.show('已加入书架');
        expect(notice.message, '已加入书架');
        expect(notice.immediateDismiss, isFalse);
        expect(notified, 1);

        async.elapse(const Duration(milliseconds: 1999));
        expect(notice.message, '已加入书架');
        async.elapse(const Duration(milliseconds: 1));
        expect(notice.message, isNull);
        expect(notified, 2);
        notice.dispose();
      });
    });

    test('a newer notice replaces the old one and restarts the timer', () {
      fakeAsync((async) {
        final notice = ReaderNoticeController();
        notice.show('第一条');
        async.elapse(const Duration(milliseconds: 1500));
        notice.show('第二条');
        async.elapse(const Duration(milliseconds: 1500));
        // 第一条的定时器已取消，不会把第二条提前收掉。
        expect(notice.message, '第二条');
        async.elapse(const Duration(milliseconds: 500));
        expect(notice.message, isNull);
        notice.dispose();
      });
    });

    test('dismiss drops the notice at once and notifies only once', () {
      fakeAsync((async) {
        final notice = ReaderNoticeController();
        var notified = 0;
        notice.show('设置保存失败，请重试');
        notice.addListener(() => notified++);

        notice.dismiss();
        expect(notice.message, isNull);
        expect(notice.immediateDismiss, isTrue);
        expect(notified, 1);

        // 每次窗口尺寸变化都会调用 dismiss；没有新通知时不再打扰监听者。
        notice.dismiss();
        notice.dismiss();
        expect(notified, 1);

        // 自动隐藏的定时器已取消。
        async.elapse(const Duration(seconds: 5));
        expect(notified, 1);

        notice.show('再来一条');
        expect(notice.immediateDismiss, isFalse);
        notice.dispose();
      });
    });

    test('nothing fires after dispose', () {
      fakeAsync((async) {
        final notice = ReaderNoticeController();
        notice.show('即将关闭');
        notice.dispose();
        async.elapse(const Duration(seconds: 5));
        // 页面关闭后迟到的调用不抛错。
        notice.show('迟到的提示');
        notice.dismiss();
        expect(notice.message, '即将关闭');
      });
    });
  });

  group('ReaderAutoTurnController', () {
    test('ticks on the interval until stopped', () {
      fakeAsync((async) {
        final autoTurn = ReaderAutoTurnController();
        var ticks = 0;
        expect(autoTurn.active, isFalse);

        autoTurn.start(
          interval: const Duration(seconds: 10),
          onTick: () => ticks++,
        );
        expect(autoTurn.active, isTrue);
        expect(autoTurn.keepsControls, isFalse);
        async.elapse(const Duration(seconds: 35));
        expect(ticks, 3);

        autoTurn.stop();
        expect(autoTurn.active, isFalse);
        async.elapse(const Duration(seconds: 60));
        expect(ticks, 3);
      });
    });

    test('remembers that the controls were left up, and forgets on stop', () {
      fakeAsync((async) {
        final autoTurn = ReaderAutoTurnController();
        autoTurn.start(
          interval: const Duration(seconds: 5),
          onTick: () {},
          keepControls: true,
        );
        expect(autoTurn.keepsControls, isTrue);
        autoTurn.stop();
        expect(autoTurn.keepsControls, isFalse);
        autoTurn.dispose();
      });
    });

    test('starting again replaces the running timer', () {
      fakeAsync((async) {
        final autoTurn = ReaderAutoTurnController();
        var slow = 0;
        var fast = 0;
        autoTurn.start(
          interval: const Duration(seconds: 30),
          onTick: () => slow++,
        );
        autoTurn.start(
          interval: const Duration(seconds: 5),
          onTick: () => fast++,
        );
        async.elapse(const Duration(seconds: 30));
        expect(slow, 0);
        expect(fast, 6);
        autoTurn.dispose();
      });
    });
  });

  group('ReaderSessionClock', () {
    test('lap returns the time since the previous event', () {
      var now = DateTime(2026, 12, 7, 20);
      final clock = ReaderSessionClock(now: () => now);
      expect(clock.running, isFalse);
      expect(clock.lap(), isNull);

      clock.start();
      now = now.add(const Duration(seconds: 42));
      expect(clock.lap(), const Duration(seconds: 42));
      now = now.add(const Duration(seconds: 8));
      expect(clock.lap(), const Duration(seconds: 8));
    });

    test('time while stopped is not counted', () {
      var now = DateTime(2026, 12, 7, 20);
      final clock = ReaderSessionClock(now: () => now);
      clock.start();
      now = now.add(const Duration(seconds: 10));
      expect(clock.lap(), const Duration(seconds: 10));

      // 切到后台 5 分钟。
      clock.stop();
      now = now.add(const Duration(minutes: 5));
      expect(clock.lap(), isNull);

      clock.start();
      now = now.add(const Duration(seconds: 3));
      expect(clock.lap(), const Duration(seconds: 3));
    });

    test('startIfStopped does not reset a running lap', () {
      var now = DateTime(2026, 12, 7, 20);
      final clock = ReaderSessionClock(now: () => now);
      expect(clock.startIfStopped(), isTrue);
      now = now.add(const Duration(seconds: 20));
      expect(clock.startIfStopped(), isFalse);
      now = now.add(const Duration(seconds: 5));
      expect(clock.lap(), const Duration(seconds: 25));
    });
  });

  group('ReaderChapterTextCache', () {
    test('keeps the most recent chapters and never evicts the one on screen', () {
      final cache = ReaderChapterTextCache(capacity: 3);
      cache.remember('c1', '一', pinnedId: 'c1');
      cache.remember('c2', '二', pinnedId: 'c1');
      cache.remember('c3', '三', pinnedId: 'c1');
      cache.remember('c4', '四', pinnedId: 'c1');

      // c1 最旧，但它是正在读的章节：被淘汰的是 c2。
      expect(cache.contains('c1'), isTrue);
      expect(cache.contains('c2'), isFalse);
      expect(cache['c3'], '三');
      expect(cache['c4'], '四');
    });

    test('touch marks a chapter as recently used', () {
      final cache = ReaderChapterTextCache(capacity: 2);
      cache.remember('c1', '一', pinnedId: 'current');
      cache.remember('c2', '二', pinnedId: 'current');
      expect(cache.touch('c1'), '一');
      cache.remember('c3', '三', pinnedId: 'current');

      expect(cache.contains('c1'), isTrue);
      expect(cache.contains('c2'), isFalse);
      expect(cache.touch('missing'), isNull);
    });

    test('reading with [] does not change the eviction order', () {
      final cache = ReaderChapterTextCache(capacity: 2);
      cache.remember('c1', '一', pinnedId: 'current');
      cache.remember('c2', '二', pinnedId: 'current');
      expect(cache['c1'], '一');
      cache.remember('c3', '三', pinnedId: 'current');
      expect(cache.contains('c1'), isFalse);
    });

    test('revisions start at zero and count replacements per chapter', () {
      final cache = ReaderChapterTextCache();
      expect(cache.revisionOf('c1'), 0);
      expect(cache.bumpRevision('c1'), 1);
      expect(cache.bumpRevision('c1'), 2);
      expect(cache.revisionOf('c1'), 2);
      expect(cache.revisionOf('c2'), 0);
    });
  });

  group('InFlightRequests', () {
    test('a second caller joins the request already in flight', () async {
      final requests = InFlightRequests<String>();
      final gate = Completer<String>();
      var started = 0;
      Future<String> start() {
        started++;
        return gate.future;
      }

      final first = requests.run('c1', start);
      final second = requests.run('c1', start);
      expect(started, 1);
      expect(requests.contains('c1'), isTrue);

      gate.complete('正文');
      expect(await first, '正文');
      expect(await second, '正文');
      expect(requests.contains('c1'), isFalse);

      // 完成后再请求会重新开始。
      await requests.run('c1', () async {
        started++;
        return '新正文';
      });
      expect(started, 2);
    });

    test('a failed request is forgotten so the next call retries', () async {
      final requests = InFlightRequests<String>();
      await expectLater(
        requests.run('c1', () async => throw StateError('offline')),
        throwsStateError,
      );
      expect(requests.contains('c1'), isFalse);
      expect(await requests.run('c1', () async => '正文'), '正文');
    });

    test('different chapters do not share a request', () async {
      final requests = InFlightRequests<String>();
      final results = await Future.wait([
        requests.run('c1', () async => '一'),
        requests.run('c2', () async => '二'),
      ]);
      expect(results, ['一', '二']);
    });
  });

  group('ReaderLocationHighlight', () {
    test('the mark clears itself and reports it', () {
      fakeAsync((async) {
        var expired = 0;
        final mark = ReaderLocationHighlight<String>(
          onExpired: () => expired++,
        );
        mark.show('第 12–18 字');
        expect(mark.range, '第 12–18 字');

        async.elapse(const Duration(seconds: 3));
        expect(mark.range, isNull);
        expect(expired, 1);
      });
    });

    test('clear removes the mark without reporting an expiry', () {
      fakeAsync((async) {
        var expired = 0;
        final mark = ReaderLocationHighlight<String>(
          onExpired: () => expired++,
        );
        mark.show('命中');
        expect(mark.clear(), isTrue);
        expect(mark.clear(), isFalse);
        async.elapse(const Duration(seconds: 10));
        expect(expired, 0);
      });
    });

    test('a jump with nothing to mark still cancels the previous mark', () {
      fakeAsync((async) {
        var expired = 0;
        final mark = ReaderLocationHighlight<String>(
          onExpired: () => expired++,
        );
        mark.show('旧命中');
        async.elapse(const Duration(seconds: 2));
        mark.show(null);
        expect(mark.range, isNull);
        async.elapse(const Duration(seconds: 10));
        expect(expired, 0);
        mark.dispose();
      });
    });
  });
}

import 'dart:convert';

import 'package:PiliPlus/utils/cognitive_filter/ai/calibration/calibration_pool.dart';
import 'package:PiliPlus/utils/cognitive_filter/ai/judge_cache.dart';
import 'package:flutter_test/flutter_test.dart';

CalibrationPool _build(
  JudgeCacheStore store, {
  int capacity = 400,
  double minScore = 0.5,
  bool Function(String text)? blocked,
}) {
  return CalibrationPool(
    store: store,
    isBlockedForUpload: blocked ?? ((text) => false),
    capacity: capacity,
    minScore: minScore,
    now: () => DateTime.fromMillisecondsSinceEpoch(1700000000000),
  );
}

class _CountingStore implements JudgeCacheStore {
  _CountingStore();

  String? value;
  int writes = 0;

  @override
  Future<String?> read() => Future<String?>.value(value);

  @override
  Future<void> write(String json) {
    writes++;
    value = json;
    return Future<void>.value();
  }
}

void main() {
  test('同一来源最多占容量的十分之一', () {
    final pool = _build(MemoryJudgeCacheStore());
    var added = 0;
    for (var i = 0; i < 100; i++) {
      if (pool.add(
        text: '内容$i',
        surface: '弹幕',
        score: 0.8,
        source: '同一个视频',
      )) {
        added++;
      }
    }
    expect(added, pool.maxPerSource);
    expect(pool.maxPerSource, 40);
    // 别的来源与没有来源的内容不受影响
    expect(
      pool.add(text: '别的', surface: '弹幕', score: 0.8, source: '另一个视频'),
      isTrue,
    );
    expect(pool.add(text: '无来源', surface: '动态', score: 0.8), isTrue);
  });

  group('收集与去重', () {
    test('规范化空白、按规范化文字去重并只升不降', () {
      final pool = _build(MemoryJudgeCacheStore());

      expect(
        pool.add(text: '  hello   world  ', surface: '动态', score: 0.6),
        isTrue,
      );
      expect(pool.length, 1);
      expect(pool.items.single.text, 'hello world');
      expect(pool.items.single.id, '1');

      expect(
        pool.add(text: 'hello world', surface: '动态', score: 0.5),
        isFalse,
      );
      expect(pool.length, 1);
      expect(pool.items.single.score, 0.6);

      expect(
        pool.add(text: 'hello\tworld', surface: '动态', score: 0.9),
        isFalse,
      );
      expect(pool.length, 1);
      expect(pool.items.single.score, 0.9);
      expect(pool.items.single.time, 1700000000000);
    });

    test('空文本、低分、不外传内容与满池都不收', () {
      final pool = _build(
        MemoryJudgeCacheStore(),
        capacity: 2,
        blocked: (text) => text.contains('blocked'),
      );

      expect(pool.add(text: '   ', surface: '动态', score: 0.9), isFalse);
      expect(pool.add(text: 'low', surface: '动态', score: 0.49), isFalse);
      expect(
        pool.add(text: 'blocked thing', surface: '动态', score: 0.9),
        isFalse,
      );
      expect(pool.add(text: 'first', surface: '动态', score: 0.5), isTrue);
      expect(pool.add(text: 'second', surface: '评论', score: 0.6), isTrue);

      expect(pool.isFull, isTrue);
      expect(pool.add(text: 'third', surface: '动态', score: 0.9), isFalse);
      expect(pool.length, 2);
      expect(
        pool.items.map((item) => item.text),
        <String>['first', 'second'],
      );
    });
  });

  group('持久化', () {
    test('落盘带版本号，加载后编号接着往后', () async {
      final store = MemoryJudgeCacheStore();
      final pool = _build(store);
      pool.add(text: 'one', surface: '动态', score: 0.6);
      pool.add(text: 'two', surface: '评论', score: 0.7);
      await pool.flush();

      final raw = jsonDecode(store.value!) as Map<String, dynamic>;
      expect(raw['v'], 1);
      expect(raw['next'], 3);
      expect((raw['items'] as List<dynamic>).length, 2);

      final restored = _build(store);
      await restored.load();
      expect(restored.length, 2);
      expect(restored.items.map((item) => item.id), <String>['1', '2']);

      expect(
        restored.add(text: 'three', surface: '动态', score: 0.8),
        isTrue,
      );
      expect(restored.items.last.id, '3');
    });

    test('没有改动时 flush 不写盘', () async {
      final store = _CountingStore();
      final pool = _build(store);

      await pool.load();
      await pool.flush();
      expect(store.writes, 0);

      pool.add(text: 'one', surface: '动态', score: 0.6);
      await pool.flush();
      expect(store.writes, 1);

      await pool.flush();
      expect(store.writes, 1);
    });

    test('损坏内容与未知版本按空池处理', () async {
      final broken = _build(MemoryJudgeCacheStore('{not json'));
      await broken.load();
      expect(broken.length, 0);

      final unknown = _build(
        MemoryJudgeCacheStore(
          jsonEncode(<String, dynamic>{'v': 2, 'next': 5, 'items': []}),
        ),
      );
      await unknown.load();
      expect(unknown.length, 0);
      expect(unknown.add(text: 'fresh', surface: '动态', score: 0.6), isTrue);
      expect(unknown.items.single.id, '1');
    });

    test('跳过损坏条目并校正下一编号', () async {
      final store = MemoryJudgeCacheStore(
        jsonEncode(<String, dynamic>{
          'v': 1,
          'next': 2,
          'items': <dynamic>[
            <String, dynamic>{
              'id': '9',
              'text': 'kept',
              'surface': '动态',
              'score': 0.6,
              'time': 1,
            },
            <String, dynamic>{'id': 'broken'},
          ],
        }),
      );
      final pool = _build(store);
      await pool.load();
      expect(pool.length, 1);
      expect(pool.add(text: 'next', surface: '动态', score: 0.7), isTrue);
      expect(pool.items.last.id, '10');
    });
  });

  group('运行时调整容量', () {
    test('容量调高后重新开始收新内容', () {
      final pool = _build(MemoryJudgeCacheStore(), capacity: 2);
      expect(pool.add(text: 'a', surface: '动态', score: 0.6), isTrue);
      expect(
        pool.add(text: 'b', surface: '动态', score: 0.6, source: '甲'),
        isTrue,
      );
      expect(pool.isFull, isTrue);
      expect(
        pool.add(text: 'c', surface: '动态', score: 0.6, source: '乙'),
        isFalse,
      );

      pool.capacity = 3;
      expect(pool.capacity, 3);
      expect(pool.isFull, isFalse);
      expect(
        pool.add(text: 'c', surface: '动态', score: 0.6, source: '乙'),
        isTrue,
      );
      expect(pool.length, 3);
    });

    test('容量调低到现有条数之下时保留已有内容，只停止新增', () {
      final pool = _build(MemoryJudgeCacheStore(), capacity: 5);
      for (var i = 0; i < 5; i++) {
        expect(
          pool.add(text: '内容$i', surface: '动态', score: 0.6, source: '来源$i'),
          isTrue,
        );
      }
      expect(pool.length, 5);

      pool.capacity = 2;
      expect(pool.capacity, 2);
      expect(pool.isFull, isTrue);
      expect(pool.length, 5);
      expect(
        pool.add(text: '新的', surface: '动态', score: 0.6, source: '新来源'),
        isFalse,
      );

      // 已有条目仍然能更新分数，即使池已经超出容量
      expect(pool.add(text: '内容0', surface: '动态', score: 0.9), isFalse);
      expect(pool.items.first.score, 0.9);
      expect(pool.length, 5);
    });

    test('容量不会低于 1', () {
      final pool = _build(MemoryJudgeCacheStore(), capacity: 5);
      pool.capacity = 0;
      expect(pool.capacity, 1);
      pool.capacity = -3;
      expect(pool.capacity, 1);
      expect(pool.add(text: 'a', surface: '动态', score: 0.6), isTrue);
      expect(pool.isFull, isTrue);
    });

    test('同一来源的上限跟着当前容量走', () {
      final pool = _build(MemoryJudgeCacheStore(), capacity: 400);
      expect(pool.maxPerSource, 40);
      for (var i = 0; i < 20; i++) {
        expect(
          pool.add(text: '同源$i', surface: '弹幕', score: 0.6, source: '视频'),
          isTrue,
        );
      }

      pool.capacity = 200;
      expect(pool.maxPerSource, 20);
      expect(
        pool.add(text: '同源20', surface: '弹幕', score: 0.6, source: '视频'),
        isFalse,
      );

      pool.capacity = 100;
      expect(pool.maxPerSource, 10);
      pool.capacity = 50;
      expect(pool.maxPerSource, 10);

      // 容量调回去后同一个来源又能继续收
      pool.capacity = 400;
      expect(pool.maxPerSource, 40);
      expect(
        pool.add(text: '同源20', surface: '弹幕', score: 0.6, source: '视频'),
        isTrue,
      );
    });
  });

  test('removeIds 与 clear', () {
    final pool = _build(MemoryJudgeCacheStore());
    pool.add(text: 'a', surface: '动态', score: 0.6);
    pool.add(text: 'b', surface: '动态', score: 0.6);
    pool.add(text: 'c', surface: '动态', score: 0.6);

    pool.removeIds(<String>['1', '3', 'missing']);
    expect(pool.items.map((item) => item.text), <String>['b']);

    pool.clear();
    expect(pool.length, 0);
    expect(pool.isFull, isFalse);
  });
}

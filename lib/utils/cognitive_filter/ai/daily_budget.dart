import 'package:PiliPlus/utils/cognitive_filter/ai/judge_service.dart';
import 'package:PiliPlus/utils/cognitive_filter/block_stats_core.dart';

/// 一天的本机用量
class DailyUsage {
  const DailyUsage({this.day = '', this.inputTokens = 0});

  /// 用量所属的本地日期，格式 yyyy-MM-dd
  final String day;

  final int inputTokens;

  DailyUsage copyWith({String? day, int? inputTokens}) {
    return DailyUsage(
      day: day ?? this.day,
      inputTokens: inputTokens ?? this.inputTokens,
    );
  }
}

/// 按本地日期与输入 token 费用限制每日用量
///
/// 只依赖注入的读写函数，便于脱离 Flutter/Hive 单独测试。
class DailyUsageBudget implements JudgeBudget, ReservingJudgeBudget {
  DailyUsageBudget({
    required this.capUsd,
    required this.now,
    required this.load,
    required this.save,
    this.pricePerMillion = 0.042,
  });

  final double pricePerMillion;
  final Set<_Reservation> _active = <_Reservation>{};

  /// In the currency of [pricePerMillion]. Zero disables the local cap.
  final double Function() capUsd;

  /// 当前时间，用于判断是否跨天
  final DateTime Function() now;

  /// 读取本机存储的用量
  final DailyUsage Function() load;

  /// 保存本机用量
  final void Function(DailyUsage usage) save;

  @override
  bool canSpend() {
    final day = dayKeyOf(now());
    var usage = load();
    if (usage.day != day) {
      usage = DailyUsage(day: day);
      save(usage);
    }
    final cap = capUsd();
    if (!cap.isFinite || cap <= 0) {
      return true;
    }
    return _costOf(usage.inputTokens) < cap;
  }

  @override
  void record({required int inputTokens, required int outputTokens}) {
    final day = dayKeyOf(now());
    final stored = load();
    final base = stored.day == day ? stored : DailyUsage(day: day);
    save(
      DailyUsage(
        day: day,
        inputTokens: base.inputTokens + _nonNegative(inputTokens),
      ),
    );
  }

  @override
  Object? reserve(int inputTokens) {
    final day = dayKeyOf(now());
    if (_active.any((reservation) => reservation.day != day)) return null;
    final stored = load();
    final base = stored.day == day ? stored : DailyUsage(day: day);
    final amount = _nonNegative(inputTokens);
    final cap = capUsd();
    if (cap.isFinite && cap > 0 && _costOf(base.inputTokens + amount) > cap) {
      return null;
    }
    save(base.copyWith(inputTokens: base.inputTokens + amount));
    final reservation = _Reservation(day, amount);
    _active.add(reservation);
    return reservation;
  }

  @override
  void settle(Object reservation, int inputTokens) {
    final held = reservation as _Reservation;
    if (!_active.remove(held)) return;
    final day = dayKeyOf(now());
    final stored = load();
    final base = stored.day == day ? stored : DailyUsage(day: day);
    final previous = held.day == day ? held.tokens : 0;
    save(
      base.copyWith(
        inputTokens:
            _nonNegative(base.inputTokens - previous) +
            _nonNegative(inputTokens),
      ),
    );
  }

  /// 今天的用量，跨天时返回清零后的值
  DailyUsage get today {
    final day = dayKeyOf(now());
    final usage = load();
    return usage.day == day ? usage : DailyUsage(day: day);
  }

  double get usdToday => costToday;

  double get costToday => _costOf(today.inputTokens);

  double _costOf(int inputTokens) =>
      inputTokens.toDouble() * pricePerMillion / 1e6;

  static int _nonNegative(int value) => value < 0 ? 0 : value;
}

class _Reservation {
  _Reservation(this.day, this.tokens);
  final String day;
  final int tokens;
}

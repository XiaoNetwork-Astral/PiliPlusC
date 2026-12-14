import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/models/model_owner.dart';
import 'package:PiliPlus/models/user/danmaku_rule_adapter.dart';
import 'package:PiliPlus/models/user/info.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account_adapter.dart';
import 'package:PiliPlus/utils/accounts/account_type_adapter.dart';
import 'package:PiliPlus/utils/accounts/cookie_jar_adapter.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/set_int_adapter.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:hive_ce/hive.dart';
import 'package:path/path.dart' as path;

abstract final class GStorage {
  /// 不允许写入备份的密码类设置
  static const Set<String> _secretSettingKeys = {
    SettingBoxKey.webdavPassword,
    SettingBoxKey.archivePassword,
    SettingBoxKey.webdavArchivePassword,
    SettingBoxKey.cfApiKey,
    SettingBoxKey.cfLlmApiKey,
  };

  /// 只属于本机的用量计数，不写入备份，导入时保留本机原值
  static const Set<String> _deviceLocalSettingKeys = {
    SettingBoxKey.cfBailianUsageDay,
    SettingBoxKey.cfBailianUsageInputTokens,
    SettingBoxKey.cfAiUsageDay,
    SettingBoxKey.cfAiUsageInputTokens,
    SettingBoxKey.cfLlmUsageDay,
    SettingBoxKey.cfLlmUsageInputTokens,
    SettingBoxKey.cfLlmUsageOutputTokens,
    SettingBoxKey.cfStatsBlocked,
    SettingBoxKey.cfStatsSince,
  };

  // Neither backups nor a settings reset can grant permission to spend.
  static const _consentKeys = {
    SettingBoxKey.cfAiFilterEnabled,
    SettingBoxKey.cfCalibAuto,
    'cfAiFilterEnabled',
    'cfCalibAuto',
  };

  static late final Box<UserInfoData> userInfo;
  static late final Box<dynamic> historyWord;
  static late final Box<dynamic> localCache;
  static late final Box<dynamic> setting;
  static late final Box<dynamic> video;
  static late final Box<int> watchProgress;
  static late final Box<Uint8List>? reply;

  static Future<void> init() async {
    Hive.init(path.join(appSupportDirPath, 'hive'));
    regAdapter();

    await Future.wait([
      // 登录用户信息
      Hive.openBox<UserInfoData>(
        'userInfo',
        compactionStrategy: (int entries, int deletedEntries) {
          return deletedEntries > 2;
        },
      ).then((res) => userInfo = res),
      // 本地缓存
      Hive.openBox(
        'localCache',
        compactionStrategy: (int entries, int deletedEntries) {
          return deletedEntries > 4;
        },
      ).then((res) => localCache = res),
      // 设置
      Hive.openBox('setting').then((res) => setting = res),
      // 搜索历史
      Hive.openBox(
        'historyWord',
        compactionStrategy: (int entries, int deletedEntries) {
          return deletedEntries > 10;
        },
      ).then((res) => historyWord = res),
      // 视频设置
      Hive.openBox('video').then((res) => video = res),
      Accounts.init(),
      Hive.openBox<int>(
        'watchProgress',
        keyComparator: _intStrDescKeyComparator,
        compactionStrategy: (entries, deletedEntries) {
          return deletedEntries > 4;
        },
      ).then((res) => watchProgress = res),
    ]);

    if (Pref.saveReply) {
      reply = await Hive.openBox<Uint8List>(
        'reply',
        keyComparator: _intStrDescKeyComparator,
        compactionStrategy: (entries, deletedEntries) {
          return deletedEntries > 10;
        },
      );
    } else {
      reply = null;
    }
  }

  static String exportAllSettings() {
    // 密码不进备份，换设备后需要重新输入；用量计数只属于本机
    final settings = Map<String, dynamic>.from(setting.toMap())
      ..removeWhere((key, _) => _consentKeys.contains(key));
    for (final key in _secretSettingKeys) {
      settings.remove(key);
    }
    for (final key in _deviceLocalSettingKeys) {
      settings.remove(key);
    }
    return Utils.jsonEncoder.convert({
      setting.name: settings,
      video.name: video.toMap(),
    });
  }

  static Future<void> importAllSettings(String data) =>
      importAllJsonSettings(jsonDecode(data));

  static Future<List<void>> importAllJsonSettings(
    Map<String, dynamic> map,
  ) {
    final videoData = map[video.name];
    if (videoData is! Map) {
      throw ArgumentError('设置数据格式不正确');
    }
    return Future.wait([
      _importSettingBox(map[setting.name]),
      video.clear().then((_) => video.putAll(videoData)),
    ]);
  }

  /// 恢复默认时保留的规则类数据，它们是用户积累的内容而不是设置
  static const Set<String> _ruleDataSettingKeys = {
    SettingBoxKey.cfRuleList,
    SettingBoxKey.cfRuleUserExtras,
    SettingBoxKey.cfAiWhitelistRules,
    SettingBoxKey.cfGuardRules,
  };

  /// 把所有设置恢复默认；账号登录在别的存储里不受影响，
  /// 密码与密钥、本机用量计数、规则列表保留
  static Future<void> resetSettings() async {
    final kept = <String, dynamic>{};
    for (final key in [
      ..._secretSettingKeys,
      ..._deviceLocalSettingKeys,
      ..._ruleDataSettingKeys,
    ]) {
      final value = setting.get(key);
      if (value != null) kept[key] = value;
    }
    await setting.clear();
    await video.clear();
    if (kept.isNotEmpty) await setting.putAll(kept);
  }

  /// 导入设置时保留本机已有的密码与用量，避免被旧备份里的值覆盖
  static Future<void> _importSettingBox(Object? value) async {
    if (value is! Map) {
      throw ArgumentError('设置数据格式不正确');
    }
    final data = <String, dynamic>{};
    value.forEach((key, val) {
      if (key is String && !_consentKeys.contains(key)) data[key] = val;
    });

    final secrets = <String, dynamic>{};
    for (final key in _secretSettingKeys) {
      final local = setting.get(key);
      data.remove(key);
      if (local != null) {
        secrets[key] = local;
      }
    }

    final deviceLocal = <String, dynamic>{};
    for (final key in _deviceLocalSettingKeys) {
      final local = setting.get(key);
      data.remove(key);
      if (local != null) {
        deviceLocal[key] = local;
      }
    }

    await setting.clear();
    await setting.putAll(data);
    if (secrets.isNotEmpty) {
      await setting.putAll(secrets);
    }
    if (deviceLocal.isNotEmpty) {
      await setting.putAll(deviceLocal);
    }
  }

  static void regAdapter() {
    Hive
      ..registerAdapter(OwnerAdapter())
      ..registerAdapter(UserInfoDataAdapter())
      ..registerAdapter(LevelInfoAdapter())
      ..registerAdapter(BiliCookieJarAdapter())
      ..registerAdapter(LoginAccountAdapter())
      ..registerAdapter(AccountTypeAdapter())
      ..registerAdapter(SetIntAdapter())
      ..registerAdapter(RuleFilterAdapter());
  }

  static Future<List<void>> compact() {
    return Future.wait([
      userInfo.compact(),
      historyWord.compact(),
      localCache.compact(),
      setting.compact(),
      video.compact(),
      Accounts.account.compact(),
      watchProgress.compact(),
      ?reply?.compact(),
    ]);
  }

  static Future<List<void>> close() {
    return Future.wait([
      userInfo.close(),
      historyWord.close(),
      localCache.close(),
      setting.close(),
      video.close(),
      Accounts.account.close(),
      watchProgress.close(),
      ?reply?.close(),
    ]);
  }

  static Future<List<void>> clear() {
    return Future.wait([
      userInfo.clear(),
      historyWord.clear(),
      localCache.clear(),
      setting.clear(),
      video.clear(),
      Accounts.clear(),
      watchProgress.clear(),
      ?reply?.clear(),
    ]);
  }

  static int _intStrDescKeyComparator(dynamic k1, dynamic k2) {
    if (k1 is int) {
      if (k2 is int) {
        return k2.compareTo(k1);
      } else {
        return -1;
      }
    } else if (k2 is String) {
      final lenCompare = k2.length.compareTo((k1 as String).length);
      if (lenCompare == 0) {
        return k2.compareTo(k1);
      } else {
        return lenCompare;
      }
    } else {
      return 1;
    }
  }
}

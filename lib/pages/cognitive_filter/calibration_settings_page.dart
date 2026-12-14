import 'dart:async';

import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/dialog/text_input_dialog.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/pages/cognitive_filter/widgets.dart';
import 'package:PiliPlus/utils/cognitive_filter/ai/calibration/calibration_service.dart';
import 'package:PiliPlus/utils/cognitive_filter/ai/llm_provider.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 校准向导自己的设置：后台自动整理、收集与题库上限，以及清空已收集数据
///
/// 整理的重试与费用上限用 AI 提供商页里整理接口的设置
class CalibrationSettingsPage extends StatefulWidget {
  const CalibrationSettingsPage({super.key});

  @override
  State<CalibrationSettingsPage> createState() =>
      _CalibrationSettingsPageState();
}

class _CalibrationSettingsPageState extends State<CalibrationSettingsPage> {
  late bool _auto = Pref.cfCalibAuto;
  late int _poolCap = Pref.cfCalibPoolCap;
  late int _cap = Pref.cfCalibBankCap;
  late final StreamSubscription<dynamic> _autoSubscription;

  @override
  void initState() {
    super.initState();
    _autoSubscription = GStorage.setting
        .watch(key: SettingBoxKey.cfCalibAuto)
        .listen((_) {
          if (mounted) setState(() => _auto = Pref.cfCalibAuto);
        });
  }

  @override
  void dispose() {
    _autoSubscription.cancel();
    super.dispose();
  }

  Future<void> _setAuto(bool value) async {
    if (value) {
      if (!isValidApiBaseUrl(Pref.cfLlmBaseUrl) ||
          Pref.cfLlmApiKey.trim().isEmpty ||
          Pref.cfLlmModel.trim().isEmpty) {
        await showConfirmDialog(
          context: context,
          title: const Text('请先配置整理接口'),
          content: const Text('请在 AI 提供商中填写整理接口地址、模型和 API Key'),
        );
        return;
      }
      final confirmed = await showConfirmDialog(
        context: context,
        title: const Text('开启后台自动整理'),
        content: SingleChildScrollView(
          child: Text(
            '后台会向整理服务发送收集的内容\n服务：${Uri.tryParse(Pref.cfLlmBaseUrl.trim())?.host ?? '未配置'}\n模型：${Pref.cfLlmModel}\n调用可能产生费用，账单以服务商为准',
          ),
        ),
      );
      if (!mounted || !confirmed) return;
    }
    Pref.cfCalibAuto = value;
    setState(() => _auto = value);
    CalibrationService.instance.onSettingsChanged();
  }

  Future<void> _editPoolCap() async {
    final result = await showTextInputDialog(
      context: context,
      title: '自动收集条数上限',
      initialValue: _poolCap.toString(),
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      suffixText: '条',
      validator: (value) {
        final count = int.tryParse(value);
        if (count == null || count < 100 || count > 2000) {
          return '请输入 100 到 2000 之间的数';
        }
        return null;
      },
    );
    if (result == null) return;
    final count = int.parse(result);
    Pref.cfCalibPoolCap = count;
    setState(() => _poolCap = count);
    CalibrationService.instance
      ..syncPoolCapacity()
      ..onSettingsChanged();
  }

  Future<void> _editCap() async {
    final result = await showTextInputDialog(
      context: context,
      title: '整理到多少道题后暂停',
      initialValue: _cap.toString(),
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      suffixText: '道',
      validator: (value) {
        final count = int.tryParse(value);
        if (count == null || count < 10 || count > 500) {
          return '请输入 10 到 500 之间的数';
        }
        return null;
      },
    );
    if (result == null) return;
    final count = int.parse(result);
    Pref.cfCalibBankCap = count;
    setState(() => _cap = count);
    CalibrationService.instance.onSettingsChanged();
  }

  Future<void> _resetCollected() async {
    final confirmed = await showConfirmDialog(
      context: context,
      title: const Text('确定重新收集？'),
      content: const Text('将删除已收集的内容和整理好的题目，各类别门槛不变，之后按现在的内容重新收集'),
    );
    if (!confirmed) return;
    await CalibrationService.instance.clearCollected();
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.viewPaddingOf(context).bottom + 100;
    return SimpleScaffold(
      appBar: AppBar(title: const Text('校准向导设置')),
      body: ViewSafeArea(
        child: ListView(
          padding: EdgeInsets.only(bottom: bottomPadding),
          children: [
            CfSwitchTile(
              icon: Icons.auto_mode_outlined,
              title: '后台自动整理',
              value: _auto,
              onChanged: _setAuto,
            ),
            CfTile(
              icon: Icons.inventory_2_outlined,
              title: '自动收集条数上限',
              trailing: Text(
                '$_poolCap',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              onTap: _editPoolCap,
            ),
            CfTile(
              icon: Icons.quiz_outlined,
              title: '整理到多少道题后暂停',
              trailing: Text(
                '$_cap',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              onTap: _editCap,
            ),
            CfTile(
              icon: Icons.restart_alt,
              title: '重新收集',
              subtitle: '清空已收集的内容和题目，门槛不变',
              onTap: _resetCollected,
            ),
          ],
        ),
      ),
    );
  }
}

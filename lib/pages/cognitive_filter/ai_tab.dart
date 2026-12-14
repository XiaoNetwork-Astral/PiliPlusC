import 'dart:async';

import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/pages/cognitive_filter/ai_surface_page.dart';
import 'package:PiliPlus/pages/cognitive_filter/category_list_page.dart';
import 'package:PiliPlus/pages/cognitive_filter/provider_page.dart';
import 'package:PiliPlus/pages/cognitive_filter/rule_list_page.dart';
import 'package:PiliPlus/pages/cognitive_filter/widgets.dart';
import 'package:PiliPlus/utils/cognitive_filter/ai/ai_runtime.dart';
import 'package:PiliPlus/utils/cognitive_filter/ai/ai_whitelist.dart';
import 'package:PiliPlus/utils/cognitive_filter/ai/ai_whitelist_core.dart';
import 'package:PiliPlus/utils/cognitive_filter/ai/calibration/calibration_service.dart';
import 'package:PiliPlus/utils/cognitive_filter/ai/llm_provider.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// AI 屏蔽页
///
/// 对规则屏蔽后的内容再交给 AI 判定
class AiFilterTab extends StatefulWidget {
  const AiFilterTab({super.key});

  @override
  State<AiFilterTab> createState() => _AiFilterTabState();
}

class _AiFilterTabState extends State<AiFilterTab> {
  late bool _enabled;
  late final StreamSubscription<dynamic> _enabledSubscription;

  @override
  void initState() {
    super.initState();
    _enabled = Pref.cfAiFilterEnabled;
    _enabledSubscription = GStorage.setting
        .watch(key: SettingBoxKey.cfAiFilterEnabled)
        .listen((_) {
          if (mounted) setState(() => _enabled = Pref.cfAiFilterEnabled);
        });
  }

  @override
  void dispose() {
    _enabledSubscription.cancel();
    super.dispose();
  }

  bool get _hasProvider =>
      Pref.cfApiKey.trim().isNotEmpty &&
      isValidApiBaseUrl(Pref.cfApiBaseUrl) &&
      Pref.cfApiModel.trim().isNotEmpty &&
      !isRetiredBailianModel(Pref.cfApiBaseUrl, Pref.cfApiModel);

  String get _providerProblem =>
      isRetiredBailianModel(Pref.cfApiBaseUrl, Pref.cfApiModel)
      ? '百炼预览版已下线，请在 AI 提供商中重新选择百炼'
      : '请先在 AI 提供商中配置判定接口、模型和 API Key';

  String _host(String url) {
    final host = Uri.tryParse(url.trim())?.host;
    return host == null || host.isEmpty ? '未配置' : host;
  }

  String get _dailyLimit {
    final bailian = usesBailianPricing(Pref.cfApiBaseUrl);
    final cap = bailian ? Pref.cfBailianDailyCapCny : Pref.cfAiDailyCapUsd;
    if (cap <= 0) return '不限制';
    return '$cap ${bailian ? '元' : '美元'}';
  }

  Future<void> _toggle(bool value) async {
    if (!value) {
      Pref.cfAiFilterEnabled = false;
      CalibrationService.instance.onSettingsChanged();
      setState(() => _enabled = false);
      return;
    }

    if (!_hasProvider) {
      SmartDialog.showToast(_providerProblem);
      return;
    }

    // Require a fresh confirmation for each activation.
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('开启 AI 屏蔽'),
            content: SingleChildScrollView(
              child: Text(
                '开启后，弹幕、评论、动态、视频标题等文字会发送到你配置的外部 AI 服务来判断是否屏蔽\n\n'
                '判定服务：${_host(Pref.cfApiBaseUrl)}\n模型：${Pref.cfApiModel}\n'
                '本机每日估算上限：$_dailyLimit\n'
                '调用可能产生费用，额度和账单以服务商为准\n\n'
                '后台自动整理：${Pref.cfCalibAuto ? '已开启，会发送部分内容并可能产生费用' : '已关闭'}\n'
                '整理服务：${_host(Pref.cfLlmBaseUrl)}\n整理模型：${Pref.cfLlmModel.trim().isEmpty ? '未配置' : Pref.cfLlmModel}',
              ),
            ),
            actions: [
              TextButton(
                onPressed: Get.back,
                child: Text(
                  '取消',
                  style: TextStyle(
                    color: ColorScheme.of(dialogContext).outline,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => Get.back(result: true),
                child: const Text('我已了解并开启'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed || !mounted) return;

    if (!_hasProvider) return;
    AiFilterRuntime.instance.resetBreaker();
    Pref.cfAiFilterEnabled = true;
    CalibrationService.instance.onSettingsChanged();
    setState(() => _enabled = true);
  }

  Future<void> _openProvider() async {
    await Get.to(() => const FilterProviderPage());
    if (!mounted) return;
    setState(() => _enabled = Pref.cfAiFilterEnabled);
  }

  Future<void> _clearCache() async {
    final confirmed = await showConfirmDialog(
      context: context,
      title: const Text('确定清除 AI 判定缓存？'),
    );
    if (!confirmed) return;
    await AiFilterRuntime.instance.clearCache();
  }

  Future<void> _openCategories() async {
    await Get.to(() => const CategoryRulesPage());
    if (!mounted) return;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.viewPaddingOf(context).bottom + 100;
    return ListView(
      primary: true,
      key: const PageStorageKey<String>('cfAiList'),
      padding: EdgeInsets.only(bottom: bottomPadding),
      children: [
        CfSwitchTile(
          icon: Icons.auto_awesome_outlined,
          title: '启用 AI 屏蔽',
          value: _enabled,
          onChanged: _toggle,
          enabled: _enabled || _hasProvider,
          onDisabledTap: () => SmartDialog.showToast(_providerProblem),
        ),
        CfTile(icon: Icons.dns_outlined, title: 'AI 提供商', onTap: _openProvider),
        CfTile(
          icon: Icons.category_outlined,
          title: '类别规则',
          onTap: _openCategories,
        ),
        CfTile(
          icon: Icons.apps,
          title: '生效范围',
          onTap: () => Get.to(() => const AiSurfacePage()),
        ),
        CfTile(
          icon: Icons.verified_user_outlined,
          title: '白名单',
          onTap: () => Get.to(
            () => RuleListPage(
              source: AiWhitelist.instance,
              title: '白名单',
              allowedScopes: aiWhitelistScopes,
            ),
          ),
        ),
        CfTile(
          icon: Icons.cleaning_services_outlined,
          title: '清除缓存',
          onTap: _clearCache,
        ),
      ],
    );
  }
}

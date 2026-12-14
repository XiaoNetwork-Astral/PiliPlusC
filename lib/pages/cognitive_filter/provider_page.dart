import 'package:PiliPlus/common/widgets/dialog/text_input_dialog.dart';
import 'package:PiliPlus/common/widgets/dialog/dialog.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/pages/cognitive_filter/widgets.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/utils/cognitive_filter/ai/ai_runtime.dart';
import 'package:PiliPlus/utils/cognitive_filter/ai/calibration/calibration_service.dart';
import 'package:PiliPlus/utils/cognitive_filter/ai/calibration/llm_client.dart';
import 'package:PiliPlus/utils/cognitive_filter/ai/llm_provider.dart';
import 'package:PiliPlus/utils/cognitive_filter/jev_client.dart';
import 'package:PiliPlus/utils/cognitive_filter/jev_proxy.dart';
import 'package:PiliPlus/utils/cognitive_filter/raw_error.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// 一个接口（判定或整理）的可编辑设置，读写都直接落到存储
class _EndpointStore {
  const _EndpointStore({
    required this.judge,
    required this.getBaseUrl,
    required this.setBaseUrl,
    required this.getApiKey,
    required this.setApiKey,
    required this.getModel,
    required this.setModel,
    required this.getProvider,
    required this.setProvider,
    this.getApiFormat,
    this.setApiFormat,
    required this.getProxyType,
    required this.setProxyType,
    required this.getProxyAddress,
    required this.setProxyAddress,
  });

  /// 判定接口还是整理接口，两者可选的提供商不同
  final bool judge;

  final String Function() getBaseUrl;
  final void Function(String) setBaseUrl;
  final String Function() getApiKey;
  final void Function(String) setApiKey;
  final String Function() getModel;
  final void Function(String) setModel;

  /// 提供商的枚举名，见 [JudgeProvider] 与 [OrganizeProvider]
  final String Function() getProvider;
  final void Function(String) setProvider;

  /// 整理接口的 API 格式；判定接口没有格式选项，为 null
  final LlmApiFormat Function()? getApiFormat;
  final void Function(LlmApiFormat)? setApiFormat;
  final int Function() getProxyType;
  final void Function(int) setProxyType;
  final String Function() getProxyAddress;
  final void Function(String) setProxyAddress;

  JevProxy? get proxy => JevProxy.parse(
    JevProxyType.values[getProxyType().clamp(0, JevProxyType.values.length - 1)],
    getProxyAddress(),
  );
}

final _EndpointStore _judgeStore = _EndpointStore(
  judge: true,
  getBaseUrl: () => Pref.cfApiBaseUrl,
  setBaseUrl: (value) => Pref.cfApiBaseUrl = value,
  getApiKey: () => Pref.cfApiKey,
  setApiKey: (value) => Pref.cfApiKey = value,
  getModel: () => Pref.cfApiModel,
  setModel: (value) => Pref.cfApiModel = value,
  getProvider: () => Pref.cfApiProvider.name,
  setProvider: (value) =>
      Pref.cfApiProvider = JudgeProvider.values.byName(value),
  getProxyType: () => Pref.cfApiProxyType,
  setProxyType: (value) => Pref.cfApiProxyType = value,
  getProxyAddress: () => Pref.cfApiProxyAddress,
  setProxyAddress: (value) => Pref.cfApiProxyAddress = value,
);

final _EndpointStore _llmStore = _EndpointStore(
  judge: false,
  getBaseUrl: () => Pref.cfLlmBaseUrl,
  setBaseUrl: (value) => Pref.cfLlmBaseUrl = value,
  getApiKey: () => Pref.cfLlmApiKey,
  setApiKey: (value) => Pref.cfLlmApiKey = value,
  getModel: () => Pref.cfLlmModel,
  setModel: (value) => Pref.cfLlmModel = value,
  getProvider: () => Pref.cfLlmProvider.name,
  setProvider: (value) =>
      Pref.cfLlmProvider = OrganizeProvider.values.byName(value),
  getApiFormat: () => Pref.cfLlmApiFormat,
  setApiFormat: (value) => Pref.cfLlmApiFormat = value,
  getProxyType: () => Pref.cfLlmProxyType,
  setProxyType: (value) => Pref.cfLlmProxyType = value,
  getProxyAddress: () => Pref.cfLlmProxyAddress,
  setProxyAddress: (value) => Pref.cfLlmProxyAddress = value,
);

/// AI 提供商设置：判定接口、整理接口与通用项
///
/// 修改后立即写入，测试连接用的就是当前保存的内容。
/// API Key 只读写存储，不出现在界面与日志里。
class FilterProviderPage extends StatefulWidget {
  const FilterProviderPage({super.key});

  @override
  State<FilterProviderPage> createState() => _FilterProviderPageState();
}

class _FilterProviderPageState extends State<FilterProviderPage> {
  int _timeout = Pref.cfApiTimeout;
  int _llmTimeout = Pref.cfLlmTimeout;

  Future<void> _editTimeout() async {
    final result = await showTextInputDialog(
      context: context,
      title: '等待超时',
      initialValue: _timeout.toString(),
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      suffixText: '秒',
      validator: (value) {
        final seconds = int.tryParse(value);
        if (seconds == null || seconds < 2 || seconds > 30) {
          return '请输入 2 到 30 之间的秒数';
        }
        return null;
      },
    );
    if (result == null) return;
    final seconds = int.parse(result);
    Pref.cfApiTimeout = seconds;
    setState(() => _timeout = seconds);
  }

  Future<void> _editDailyCap() async {
    final bailian = usesBailianPricing(Pref.cfApiBaseUrl);
    final cap = bailian ? Pref.cfBailianDailyCapCny : Pref.cfAiDailyCapUsd;
    final result = await showTextInputDialog(
      context: context,
      title: '每日用量上限',
      initialValue: _formatCap(cap),
      hintText: '0 表示不限制',
      suffixText: bailian ? '元' : '美元',
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      validator: (value) {
        final number = double.tryParse(value);
        if (number == null || !number.isFinite || number < 0) {
          return '请输入不小于 0 的数字';
        }
        return null;
      },
    );
    if (result == null) return;
    if (bailian) {
      Pref.cfBailianDailyCapCny = double.parse(result);
    } else {
      Pref.cfAiDailyCapUsd = double.parse(result);
    }
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _editLlmCap() async {
    final cap = Pref.cfLlmDailyCapCny;
    final result = await showTextInputDialog(
      context: context,
      title: '每日用量上限',
      initialValue: _formatCap(cap),
      hintText: '0 表示不限制',
      suffixText: '元',
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      validator: (value) {
        final number = double.tryParse(value);
        if (number == null || !number.isFinite || number < 0) {
          return '请输入不小于 0 的数字';
        }
        return null;
      },
    );
    if (result == null) return;
    Pref.cfLlmDailyCapCny = double.parse(result);
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _editLlmTimeout() async {
    final result = await showTextInputDialog(
      context: context,
      title: '等待超时',
      initialValue: _llmTimeout.toString(),
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      suffixText: '秒',
      validator: (value) {
        final seconds = int.tryParse(value);
        if (seconds == null || seconds < 10 || seconds > 900) {
          return '请输入 10 到 900 之间的秒数';
        }
        return null;
      },
    );
    if (result == null) return;
    final seconds = int.parse(result);
    Pref.cfLlmTimeout = seconds;
    setState(() => _llmTimeout = seconds);
  }

  Future<void> _editRetries({
    required String title,
    required int current,
    required void Function(int) save,
  }) async {
    final result = await showTextInputDialog(
      context: context,
      title: title,
      initialValue: current.toString(),
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      suffixText: '次',
      validator: (value) {
        final count = int.tryParse(value);
        if (count == null || count < 0 || count > 5) {
          return '请输入 0 到 5 之间的次数';
        }
        return null;
      },
    );
    if (result == null) return;
    save(int.parse(result));
    if (!mounted) return;
    setState(() {});
  }

  String _formatMoney(double value) {
    final text = value.toStringAsFixed(2);
    return text.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  // Never round a positive limit to zero: zero disables the cap.
  String _formatCap(double value) =>
      value.toString().replaceFirst(RegExp(r'\.0$'), '');

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.viewPaddingOf(context).bottom + 100;
    return SimpleScaffold(
      appBar: AppBar(title: const Text('AI 提供商')),
      body: ViewSafeArea(
        child: ListView(
          padding: EdgeInsets.only(bottom: bottomPadding),
          children: [
            const CfGroupHeader('判定接口'),
            _EndpointSection(
              store: _judgeStore,
              test: _testJudge,
              onChanged: () => setState(() {}),
              extra: [
                CfTile(
                  icon: Icons.timer_outlined,
                  title: '等待超时',
                  subtitle: '$_timeout 秒',
                  onTap: _editTimeout,
                ),
                CfTile(
                  icon: Icons.savings_outlined,
                  title: '每日用量上限',
                  subtitle: usesBailianPricing(Pref.cfApiBaseUrl)
                      ? '今日本机估算 ¥${AiFilterRuntime.instance.bailianCnyToday.toStringAsFixed(3)}，账单以服务商为准'
                      : '今日本机估算 \$${AiFilterRuntime.instance.usdToday.toStringAsFixed(3)}，账单以服务商为准',
                  trailing: Text(
                    usesBailianPricing(Pref.cfApiBaseUrl)
                        ? (Pref.cfBailianDailyCapCny > 0
                              ? '¥${_formatCap(Pref.cfBailianDailyCapCny)}'
                              : '不限制')
                        : (Pref.cfAiDailyCapUsd > 0
                              ? '\$${_formatCap(Pref.cfAiDailyCapUsd)}'
                              : '不限制'),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  onTap: _editDailyCap,
                ),
              ],
            ),
            const CfGroupHeader('整理接口'),
            _EndpointSection(
              store: _llmStore,
              test: _testLlm,
              extra: [
                CfTile(
                  icon: Icons.timer_outlined,
                  title: '等待超时',
                  subtitle: '$_llmTimeout 秒',
                  onTap: _editLlmTimeout,
                ),
                CfTile(
                  icon: Icons.replay,
                  title: '输出异常重试',
                  subtitle: '${Pref.cfLlmOutputRetries} 次',
                  onTap: () => _editRetries(
                    title: '输出异常重试',
                    current: Pref.cfLlmOutputRetries,
                    save: (value) => Pref.cfLlmOutputRetries = value,
                  ),
                ),
                CfTile(
                  icon: Icons.sync_problem_outlined,
                  title: '网络异常重试',
                  subtitle: '${Pref.cfLlmOtherRetries} 次',
                  onTap: () => _editRetries(
                    title: '网络异常重试',
                    current: Pref.cfLlmOtherRetries,
                    save: (value) => Pref.cfLlmOtherRetries = value,
                  ),
                ),
                CfTile(
                  icon: Icons.savings_outlined,
                  title: '每日用量上限',
                  subtitle:
                      '今日本机估算 ¥${_formatMoney(CalibrationService.instance.llmCostCnyToday)}，账单以服务商为准',
                  trailing: Text(
                    Pref.cfLlmDailyCapCny > 0
                        ? '¥${_formatCap(Pref.cfLlmDailyCapCny)}'
                        : '不限制',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  onTap: _editLlmCap,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<String> _testJudge() async {
    final store = _judgeStore;
    final apiKey = store.getApiKey();
    try {
      final result = await JevClient.testConnection(
        endpoint: store.getBaseUrl(),
        apiKey: apiKey,
        model: store.getModel(),
        timeout: Duration(seconds: _timeout),
        proxy: store.proxy,
      );
      if (result.isBillingFailure && store.getApiKey() == apiKey) {
        Pref.cfAiFilterEnabled = false;
        CalibrationService.instance.onSettingsChanged();
        return '余额不足或额度已用完，AI 屏蔽已暂停';
      }
      final message = result.message.isEmpty
          ? (result.ok ? '连接成功' : '连接失败')
          : result.message;
      return message.replaceAll(apiKey, '***');
    } catch (error) {
      return truncateError(redactSecrets(error.toString(), secrets: [apiKey]));
    }
  }

  Future<String> _testLlm() async {
    final store = _llmStore;
    try {
      final elapsed = await LlmClient(
        baseUrl: store.getBaseUrl(),
        apiKey: store.getApiKey(),
        model: store.getModel(),
        format: store.getApiFormat?.call() ?? LlmApiFormat.openai,
        timeout: Duration(seconds: _llmTimeout),
        proxy: store.proxy,
      ).test();
      return '连接成功，用时 ${elapsed.inMilliseconds} 毫秒';
    } on LlmException catch (error) {
      if (error.isBillingFailure) {
        Pref.cfCalibAuto = false;
        CalibrationService.instance.onSettingsChanged();
        return '余额不足或额度已用完，后台自动整理已暂停';
      }
      return error.message;
    } catch (error) {
      return truncateError(
        redactSecrets(error.toString(), secrets: [store.getApiKey()]),
      );
    }
  }
}

/// 一个接口的五项设置加测试按钮
class _EndpointSection extends StatefulWidget {
  const _EndpointSection({
    required this.store,
    required this.test,
    this.extra = const <Widget>[],
    this.onChanged,
  });

  final _EndpointStore store;

  /// 用当前保存的设置测试连接，返回要提示给用户的一句话
  final Future<String> Function() test;

  /// 接口设置下面追加的行，比如超时与用量上限
  final List<Widget> extra;
  final VoidCallback? onChanged;

  @override
  State<_EndpointSection> createState() => _EndpointSectionState();
}

class _EndpointSectionState extends State<_EndpointSection> {
  static const List<(int, String)> _proxyTypes = [
    (0, '不使用'),
    (1, 'HTTP'),
    (2, 'SOCKS5'),
  ];

  bool _testing = false;

  _EndpointStore get _store => widget.store;

  void _save(VoidCallback save) {
    final wasEnabled = _store.judge ? Pref.cfAiFilterEnabled : Pref.cfCalibAuto;
    save();
    final isEnabled = _store.judge ? Pref.cfAiFilterEnabled : Pref.cfCalibAuto;
    if (wasEnabled && !isEnabled) {
      CalibrationService.instance.onSettingsChanged();
      SmartDialog.showToast(
        _store.judge ? '判定配置已更改，AI 屏蔽已暂停，请重新开启' : '整理配置已更改，后台自动整理已暂停，请重新开启',
      );
    }
    setState(() {});
    widget.onChanged?.call();
  }

  String? _validateUrl(String value) {
    if (value.isEmpty) return '地址不能为空';
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      return '地址需以 http:// 或 https:// 开头';
    }
    return null;
  }

  String get _providerSubtitle {
    if (_store.judge) {
      final provider = JudgeProvider.values.byName(_store.getProvider());
      return provider == JudgeProvider.custom
          ? (Uri.tryParse(_store.getBaseUrl().trim())?.host ?? '')
          : provider.label;
    }
    final provider = OrganizeProvider.values.byName(_store.getProvider());
    return provider == OrganizeProvider.custom
        ? (Uri.tryParse(_store.getBaseUrl().trim())?.host ?? '')
        : provider.label;
  }

  Future<void> _editProvider() async {
    if (_store.judge) {
      final result = await showDialog<JudgeProvider>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('提供商'),
          children: [
            for (final provider in JudgeProvider.values)
              SimpleDialogOption(
                onPressed: () => Navigator.of(context).pop(provider),
                child: Text(provider.label),
              ),
          ],
        ),
      );
      if (result == null) return;
      if (!mounted) return;
      switch (result) {
        case JudgeProvider.typesafe:
          _save(() {
            _store.setProvider(result.name);
            _store.setBaseUrl(result.baseUrl!);
            _store.setModel(result.model!);
          });
        case JudgeProvider.bailian:
          await _editBailian();
        case JudgeProvider.custom:
          await _editCustomJudge();
      }
      return;
    }

    final organizeResult = await showDialog<OrganizeProvider>(
      context: context,
      builder: (context) => SelectDialog<OrganizeProvider>(
        title: '提供商',
        value: OrganizeProvider.values.byName(_store.getProvider()),
        values: <(OrganizeProvider, String)>[
          for (final provider in OrganizeProvider.values)
            (provider, provider.label),
        ],
      ),
    );
    if (organizeResult == null) return;
    if (!mounted) return;
    switch (organizeResult) {
      case OrganizeProvider.custom:
        await _editCustomOrganize();
      case OrganizeProvider.deepseek:
      case OrganizeProvider.openai:
      case OrganizeProvider.anthropic:
        _applyOrganizePreset(organizeResult);
    }
  }

  void _applyOrganizePreset(OrganizeProvider provider) {
    _save(() {
      _store.setProvider(provider.name);
      _store.setBaseUrl(provider.baseUrl!);
      _store.setModel(provider.model!);
      _store.setApiFormat?.call(provider.format!);
    });
  }

  Future<void> _editBailian() async {
    final result = await showTextInputDialog(
      context: context,
      title: '业务空间 ID',
      initialValue:
          JudgeProvider.bailianWorkspaceId(_store.getBaseUrl()) ?? '',
      validator: (value) => value.isEmpty ? '业务空间 ID 不能为空' : null,
    );
    if (!mounted || result == null) return;
    final confirmed = await showConfirmDialog(
      context: context,
      title: const Text('确认百炼正式版费用'),
      content: const Text(
        '北京 decision-model 每百万输入 token 0.3 元，调用可能产生费用，额度和账单以百炼云端为准',
      ),
    );
    if (!mounted || !confirmed) return;
    _save(() {
      _store.setProvider(JudgeProvider.bailian.name);
      _store.setBaseUrl(JudgeProvider.bailianBaseUrl(result));
      _store.setModel(JudgeProvider.bailian.model!);
    });
  }

  Future<void> _editCustomJudge() async {
    final result = await showTextInputDialog(
      context: context,
      title: '接口地址',
      initialValue: _store.getBaseUrl(),
      keyboardType: TextInputType.url,
      validator: _validateUrl,
    );
    if (!mounted || result == null) return;
    _save(() {
      _store.setProvider(JudgeProvider.custom.name);
      _store.setBaseUrl(result);
    });
  }

  Future<void> _editCustomOrganize() async {
    final result = await showDialog<_CustomEndpointResult>(
      context: context,
      builder: (context) => _CustomEndpointDialog(
        initialUrl: _store.getBaseUrl(),
        initialFormat: _store.getApiFormat?.call() ?? LlmApiFormat.openai,
        validateUrl: _validateUrl,
      ),
    );
    if (!mounted || result == null) return;
    _save(() {
      _store.setProvider(OrganizeProvider.custom.name);
      _store.setBaseUrl(result.url);
      _store.setApiFormat?.call(result.format);
    });
  }

  Future<void> _editApiKey() async {
    final result = await showTextInputDialog(
      context: context,
      title: 'API Key',
      initialValue: _store.getApiKey(),
      obscureText: true,
    );
    if (result == null) return;
    _save(() => _store.setApiKey(result));
  }

  Future<void> _editModel() async {
    final result = await showTextInputDialog(
      context: context,
      title: '模型名',
      initialValue: _store.getModel(),
      validator: (value) => value.isEmpty ? '模型名不能为空' : null,
    );
    if (result == null) return;
    _save(() => _store.setModel(result));
  }

  Future<void> _editProxyType() async {
    final current = _store.getProxyType();
    final result = await showDialog<int>(
      context: context,
      builder: (context) => SelectDialog<int>(
        title: '代理类型',
        value: current,
        values: _proxyTypes,
      ),
    );
    if (result == null || result == current) return;
    _store.setProxyType(result);
    setState(() {});
  }

  Future<void> _editProxyAddress() async {
    final result = await showTextInputDialog(
      context: context,
      title: '代理地址',
      hintText: '127.0.0.1:7890',
      initialValue: _store.getProxyAddress(),
      validator: (value) {
        if (value.isEmpty) return null;
        return JevProxy.parse(JevProxyType.http, value) == null
            ? '请填写 地址:端口'
            : null;
      },
    );
    if (result == null) return;
    _store.setProxyAddress(result);
    setState(() {});
  }

  Future<void> _testConnection() async {
    if (_testing) return;
    final error = _validateUrl(_store.getBaseUrl());
    if (error != null) {
      SmartDialog.showToast(error);
      return;
    }
    if (_store.getApiKey().isEmpty) {
      SmartDialog.showToast('请先填写 API Key');
      return;
    }
    if (_store.judge &&
        isRetiredBailianModel(_store.getBaseUrl(), _store.getModel())) {
      SmartDialog.showToast('百炼预览版已下线，请重新选择百炼');
      return;
    }
    if (_store.getModel().trim().isEmpty) {
      SmartDialog.showToast('请先填写模型名');
      return;
    }
    final confirmed = await showConfirmDialog(
      context: context,
      title: const Text('测试连接可能产生费用'),
      content: SingleChildScrollView(
        child: Text(
          '服务：${Uri.tryParse(_store.getBaseUrl().trim())?.host ?? '未配置'}\n模型：${_store.getModel()}\n测试单独发送一次请求，不计入本机用量，费用以服务商账单为准',
        ),
      ),
    );
    if (!mounted || !confirmed) return;
    setState(() => _testing = true);
    String message;
    try {
      message = await widget.test();
    } finally {
      if (mounted) setState(() => _testing = false);
    }
    SmartDialog.showToast(message);
  }

  @override
  Widget build(BuildContext context) {
    final proxyType = _store.getProxyType();
    final proxyAddress = _store.getProxyAddress();
    return Column(
      children: [
        CfTile(
          icon: Icons.cloud_outlined,
          title: '提供商',
          subtitle: _providerSubtitle,
          onTap: _editProvider,
        ),
        CfTile(
          icon: Icons.key,
          title: 'API Key',
          subtitle: _store.getApiKey().isEmpty ? null : '••••••••',
          onTap: _editApiKey,
        ),
        CfTile(
          icon: Icons.memory,
          title: '模型名',
          subtitle: _store.getModel(),
          onTap: _editModel,
        ),
        CfTile(
          icon: Icons.vpn_lock_outlined,
          title: '代理类型',
          subtitle: _proxyTypes.firstWhere((item) => item.$1 == proxyType).$2,
          onTap: _editProxyType,
        ),
        if (proxyType != 0)
          CfTile(
            icon: Icons.dns_outlined,
            title: '代理地址',
            subtitle: proxyAddress.isEmpty ? '未填写' : proxyAddress,
            onTap: _editProxyAddress,
          ),
        ...widget.extra,
        CfTestButton(testing: _testing, onPressed: _testConnection),
      ],
    );
  }
}

/// 自定义整理接口弹窗的返回值
class _CustomEndpointResult {
  const _CustomEndpointResult(this.url, this.format);

  final String url;
  final LlmApiFormat format;
}

/// 填写自定义地址并选择 API 格式的弹窗
class _CustomEndpointDialog extends StatefulWidget {
  const _CustomEndpointDialog({
    required this.initialUrl,
    required this.initialFormat,
    required this.validateUrl,
  });

  final String initialUrl;
  final LlmApiFormat initialFormat;
  final String? Function(String value) validateUrl;

  @override
  State<_CustomEndpointDialog> createState() => _CustomEndpointDialogState();
}

class _CustomEndpointDialogState extends State<_CustomEndpointDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialUrl,
  );
  late LlmApiFormat _format = widget.initialFormat;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    final error = widget.validateUrl(value);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(_CustomEndpointResult(value, _format));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('自定义接口'),
      constraints: const BoxConstraints.tightFor(width: 320),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.done,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: '接口地址',
                hintText: 'https://api.example.com/v1',
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'API 格式',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            RadioGroup<LlmApiFormat>(
              groupValue: _format,
              onChanged: (value) {
                if (value != null) setState(() => _format = value);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final format in LlmApiFormat.values)
                    RadioListTile<LlmApiFormat>(
                      value: format,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(format.label),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            '取消',
            style: TextStyle(color: ColorScheme.of(context).outline),
          ),
        ),
        TextButton(onPressed: _submit, child: const Text('确定')),
      ],
    );
  }
}

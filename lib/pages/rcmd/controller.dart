import 'dart:async' show Completer;

import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/pages/common/common_controller.dart'
    show RefreshImplMixin;
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:PiliPlus/utils/storage_pref.dart';

class RcmdController extends CommonListController with RefreshImplMixin {
  late bool enableSaveLastData = Pref.enableSaveLastData;

  RcmdSource _rcmdSource = Pref.rcmdSource;
  bool _queryInProgress = false;
  Completer<void>? _pendingSourceReload;

  int? lastRefreshAt;
  late bool savedRcmdTip = Pref.savedRcmdTip;

  @override
  bool get isEnd => false;

  @override
  void onInit() {
    super.onInit();
    page = 0;
    queryData();
  }

  @override
  Future<LoadingState> customGetData() {
    return switch (_rcmdSource) {
      RcmdSource.app => VideoHttp.rcmdVideoListApp(freshIdx: page),
      // 桌面端：与官方 Windows 客户端一致，每次请求 30 条
      RcmdSource.desktop => VideoHttp.rcmdVideoList(
        freshIdx: page,
        ps: 30,
        desktop: true,
      ),
      RcmdSource.web => VideoHttp.rcmdVideoList(freshIdx: page, ps: 20),
    };
  }

  @override
  Future<void> queryData([bool isRefresh = true]) async {
    if (_queryInProgress) return;
    _queryInProgress = true;
    try {
      await super.queryData(isRefresh);
    } finally {
      _queryInProgress = false;
      isLoading = false;
      final pending = _pendingSourceReload;
      _pendingSourceReload = null;
      pending?.complete(isClosed ? null : onRefresh());
    }
  }

  @override
  bool customHandleResponse(bool isRefresh, Success response) =>
      _pendingSourceReload != null;

  @override
  bool handleError(String? errMsg) {
    return _pendingSourceReload != null ||
        (enableSaveLastData && loadingState.value.isSuccess);
  }

  @override
  void handleListResponse(List dataList) {
    if (enableSaveLastData && page == 0) {
      if (loadingState.value case Success(:final response)) {
        if (response != null && response.isNotEmpty) {
          if (savedRcmdTip) {
            lastRefreshAt = dataList.length;
          }
          if (response.length > 200) {
            dataList.addAll(response.take(50));
          } else {
            dataList.addAll(response);
          }
        }
      }
    }
  }

  @override
  Future<void> onRefresh() async {
    if (_queryInProgress) return;
    page = 0;
    isEnd = false;
    await queryData();
  }

  Future<void> switchSource(RcmdSource value) async {
    if (value == _rcmdSource) {
      await _pendingSourceReload?.future;
      return;
    }
    _rcmdSource = value;
    lastRefreshAt = null;
    final pending = _queryInProgress
        ? _pendingSourceReload ??= Completer<void>()
        : null;
    await onReload();
    await pending?.future;
  }

  void toTopAndRefresh() {
    scrollController.jumpToTop();
    showRefresh();
  }
}

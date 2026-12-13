import 'dart:convert';

import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart';
import 'package:PiliPlus/grpc/bilibili/pagination.pb.dart';
import 'package:PiliPlus/grpc/grpc_req.dart';
import 'package:PiliPlus/grpc/url.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/cognitive_filter/filter_rule.dart';
import 'package:PiliPlus/models/cognitive_filter/filter_surface.dart';
import 'package:PiliPlus/models/cognitive_filter/rule_scope.dart';
import 'package:PiliPlus/models/cognitive_filter/rule_type.dart';
import 'package:PiliPlus/utils/cognitive_filter/ai_filter_helper.dart';
import 'package:PiliPlus/utils/cognitive_filter/rule_engine.dart';
import 'package:PiliPlus/utils/cognitive_filter/rule_store.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:fixnum/fixnum.dart';

abstract final class ReplyGrpc {
  static bool antiGoodsReply = Pref.antiGoodsReply;
  static var blockAtOnlyReply = Pref.blockAtOnlyReply;
  static var blockReplyAtCount = Pref.blockReplyAtCount;

  // static Future replyInfo({required int rpid}) {
  //   return _request(
  //     GrpcUrl.replyInfo,
  //     ReplyInfoReq(rpid: Int64(rpid)),
  //     ReplyInfoReply.fromBuffer,
  //     onSuccess: (response) => response.reply,
  //   );
  // }

  static bool _hasGoods(Url url) =>
      url.hasExtra() &&
      (url.extra.goodsCmControl == Int64.ONE ||
          url.extra.hasGoodsItemId() ||
          url.extra.hasGoodsPrefetchedCache());

  // ref BiliRoamingX
  @pragma('vm:prefer-inline')
  static bool _needRemoveGoodGrpc(ReplyInfo reply) {
    return (reply.content.urls.isNotEmpty &&
            reply.content.urls.values.any(_hasGoods)) ||
        reply.content.message.contains(Constants.goodsUrlPrefix);
  }

  static bool _blockAtOnlyReply(ReplyInfo reply) {
    if (!blockAtOnlyReply) return false;

    final content = reply.content;
    final atNameToMid = content.atNameToMid;
    if (atNameToMid.isEmpty) return false;
    if (content.emotes.isNotEmpty || content.pictures.isNotEmpty) return false;

    final message = content.message;
    final length = message.length;

    int i = 0;

    if (reply.root != reply.parent) {
      i = message.indexOf(':') + 1;
      if (i <= 0) return false;
    }

    var hasAt = false;
    while (i < length) {
      var c = message.codeUnitAt(i);

      if (c case 0x20 /* ` ` */ || 0x0A /* `\n` */ ) {
        i++;
        continue;
      }

      if (c != 0x40 /* `@` */ ) return false;

      i++;
      final nameStart = i;

      while (i < length) {
        c = message.codeUnitAt(i);
        if (c case 0x20 || 0x40 || 0x0A) {
          break;
        }
        i++;
      }

      if (i == nameStart) return false;
      final name = message.substring(nameStart, i);
      if (!atNameToMid.containsKey(name)) return false;

      hasAt = true;
    }

    return hasAt;
  }

  static bool _blockReplyAtCount(ReplyInfo reply) {
    return blockReplyAtCount != null &&
        reply.content.atNameToMid.length >= blockReplyAtCount!;
  }

  /// 评论的简单快照，键与值都是简单类型
  static Map<String, dynamic> _replyMeta(ReplyInfo item) {
    final uname = item.member.name;
    return <String, dynamic>{
      'type': 'reply',
      'oid': item.oid.toInt(),
      'rpid': item.id.toInt(),
      'replyType': item.type.toInt(),
      if (uname.isNotEmpty) 'uname': uname,
      'mid': item.mid.toInt(),
      'text': item.content.message,
    };
  }

  /// 评论的原始 protobuf 快照，只有被屏蔽写入历史时才调用
  static Map<String, dynamic> _replySnapshot(ReplyInfo item) {
    return <String, dynamic>{'reply': base64Encode(item.writeToBuffer())};
  }

  /// 判断单条评论是否剔除；快照与总开关由调用方按页只取一次
  static bool needRemoveGrpc(
    ReplyInfo reply,
    RuleSnapshot snap,
    bool enabled,
  ) {
    if (!enabled) return false;
    return snap.userBlocked(
          reply.mid.toInt(),
          text: reply.content.message,
          detail: () => (
            meta: _replyMeta(reply),
            snapshot: _replySnapshot(reply),
          ),
        ) ||
        _blockReplyAtCount(reply) ||
        _blockAtOnlyReply(reply) ||
        (antiGoodsReply && _needRemoveGoodGrpc(reply)) ||
        snap.matchText(
          reply.content.message,
          detail: () => (
            meta: _replyMeta(reply),
            snapshot: _replySnapshot(reply),
          ),
        );
  }

  /// 把选中文本添加为 reply 范围的关键词规则
  static bool addKeywordReplyRule(String text) {
    if (text.trim().isEmpty) return false;
    RuleStore.instance.add(
      FilterRule(
        id: FilterRule.nextId(),
        type: RuleType.keyword,
        content: text,
        scopes: const {RuleScope.reply},
      ),
    );
    return true;
  }

  static Future<List<ReplyInfo>> _filterAi(List<ReplyInfo> replies) =>
      aiFilterList<ReplyInfo>(
        surface: FilterSurface.reply,
        items: replies,
        textOf: (reply) => reply.content.message,
        midOf: (reply) => reply.mid.toInt(),
        metaOf: _replyMeta,
        snapshotOf: _replySnapshot,
      );

  static Future<void> _filterReplies(
    List<ReplyInfo> replies, {
    Map<Int64, ReplyInfo>? removed,
  }) async {
    if (replies.isEmpty) return;
    final enabled = Pref.cfRuleFilterEnabled;
    final snap = RuleEngine.instance.snapshot(RuleScope.reply);
    replies.removeWhere((reply) {
      if (!needRemoveGrpc(reply, snap, enabled)) return false;
      removed?[reply.id] = reply;
      return true;
    });
    final kept = await _filterAi(replies);
    if (kept.length == replies.length) return;
    if (removed != null) {
      final keptSet = Set<ReplyInfo>.identity()..addAll(kept);
      for (final reply in replies) {
        if (!keptSet.contains(reply)) removed[reply.id] = reply;
      }
    }
    replies
      ..clear()
      ..addAll(kept);
  }

  static Future<void> _filterMainReplies(MainListReply response) async {
    final enabled = Pref.cfRuleFilterEnabled;
    final snap = RuleEngine.instance.snapshot(RuleScope.reply);

    bool remove(ReplyInfo reply) => needRemoveGrpc(reply, snap, enabled);

    if (response.hasUpTop()) {
      final top = response.upTop;
      if (remove(top)) {
        response.clearUpTop();
      } else {
        top.replies.removeWhere(remove);
      }
    }
    response.replies.removeWhere((reply) {
      if (remove(reply)) return true;
      reply.replies.removeWhere(remove);
      return false;
    });

    // Keep the pinned section out of AI judgement and batch the regular rows
    // with their reply previews.
    final candidates = [
      ...response.replies,
      for (final reply in response.replies) ...reply.replies,
    ];
    final kept = await _filterAi(candidates);
    if (kept.length == candidates.length) return;
    final keptSet = Set<ReplyInfo>.identity()..addAll(kept);
    response.replies.removeWhere((reply) => !keptSet.contains(reply));
    for (final reply in response.replies) {
      reply.replies.removeWhere((reply) => !keptSet.contains(reply));
    }
  }

  static Future<LoadingState<MainListReply>> mainList({
    required int type,
    required int oid,
    Int64? rpid,
    required Mode mode,
    required String? offset,
  }) async {
    final seenOffsets = <String>{if (offset != null) offset};
    var requestOffset = offset;
    while (true) {
      final res = await GrpcReq.request(
        GrpcUrl.mainList,
        MainListReq(
          oid: Int64(oid),
          type: Int64(type),
          rpid: rpid,
          mode: mode,
          pagination: requestOffset == null
              ? null
              : FeedPagination(offset: requestOffset),
        ),
        MainListReply.fromBuffer,
      );
      if (res is! Success<MainListReply>) return res;
      final response = res.response;
      await _filterMainReplies(response);

      final nextOffset = response.paginationReply.nextOffset;
      if (response.cursor.isEnd ||
          response.hasUpTop() ||
          response.replies.isNotEmpty ||
          response.mixedCards.any((card) => card.type == .FOLD) ||
          nextOffset.isEmpty) {
        return res;
      }
      if (!seenOffsets.add(nextOffset)) {
        response.ensureCursor().isEnd = true;
        return res;
      }
      requestOffset = nextOffset;
    }
  }

  static Future<LoadingState<DetailListReply>> detailList({
    required int type,
    required int oid,
    required int root,
    required int rpid,
    required Mode mode,
    required String? offset,
    Map<Int64, ReplyInfo>? removed,
  }) async {
    final res = await GrpcReq.request(
      GrpcUrl.detailList,
      DetailListReq(
        oid: Int64(oid),
        type: Int64(type),
        root: Int64(root),
        rpid: Int64(rpid),
        scene: DetailListScene.REPLY,
        mode: mode,
        pagination: offset == null ? null : FeedPagination(offset: offset),
      ),
      DetailListReply.fromBuffer,
    );
    if (res.dataOrNull?.root.replies case final replies?) {
      await _filterReplies(replies, removed: removed);
    }
    return res;
  }

  static Future<LoadingState<FoldListResp>> foldList({
    required int type,
    required int oid,
    required FeedPagination pagination,
    Map<Int64, ReplyInfo>? removed,
  }) async {
    final res = await GrpcReq.request(
      GrpcUrl.foldList,
      FoldListReq(
        oid: Int64(oid),
        type: Int64(type),
        pagination: pagination,
      ),
      FoldListResp.fromBuffer,
    );
    if (res.dataOrNull?.replies case final replies?) {
      await _filterReplies(replies, removed: removed);
    }
    return res;
  }

  static Future<LoadingState<DialogListReply>> dialogList({
    required int type,
    required int oid,
    required int root,
    required int dialog,
    required String? offset,
  }) async {
    final res = await GrpcReq.request(
      GrpcUrl.dialogList,
      DialogListReq(
        oid: Int64(oid),
        type: Int64(type),
        root: Int64(root),
        dialog: Int64(dialog),
        pagination: offset == null ? null : FeedPagination(offset: offset),
      ),
      DialogListReply.fromBuffer,
    );
    if (res.dataOrNull?.replies case final replies?) {
      await _filterReplies(replies);
    }
    return res;
  }

  static Future<LoadingState<SearchItemReply>> searchItem({
    required int page,
    required SearchItemType itemType,
    required int oid,
    required int type,
    String? keyword,
  }) {
    return GrpcReq.request(
      GrpcUrl.searchItem,
      SearchItemReq(
        cursor: SearchItemCursorReq(
          next: Int64(page),
          itemType: itemType,
        ),
        oid: Int64(oid),
        type: Int64(type),
        keyword: keyword,
      ),
      SearchItemReply.fromBuffer,
    );
  }

  static Future<LoadingState<TranslateReplyResp>> translateReply({
    required Int64 type,
    required Int64 oid,
    required Int64 rpid,
  }) {
    return GrpcReq.request(
      GrpcUrl.translateReply,
      TranslateReplyReq(
        type: type,
        oid: oid,
        rpids: [rpid],
      ),
      TranslateReplyResp.fromBuffer,
    );
  }
}

import 'dart:collection';

import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart';
import 'package:PiliPlus/pages/video/reply_reply/tree.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final rootId = Int64(100);

  test('a reply without a dialog ID does not add a placeholder', () {
    final reply = ReplyInfo(id: Int64(101), parent: rootId, root: rootId);
    final tree = ReplyTree.build(
      data: [reply],
      seen: HashSet.of([reply.id]),
      rootId: rootId,
      removed: {},
    );

    expect(tree.single.reply, same(reply));
    expect(tree.single.reason, isNull);
  });

  test('a filtered parent preserves its visible descendants', () {
    final parentId = Int64(101);
    final parent = ReplyInfo(
      id: parentId,
      parent: rootId,
      root: rootId,
      dialog: parentId,
    );
    final child = ReplyInfo(
      id: Int64(102),
      parent: parentId,
      root: rootId,
      dialog: parentId,
    );
    final tree = ReplyTree.build(
      data: [child],
      seen: HashSet.of([child.id]),
      rootId: rootId,
      removed: {parentId: parent},
    );

    expect(tree, hasLength(2));
    expect(tree[0].reason, ReasonType.blocked);
    expect(tree[1].reply, same(child));
    expect(tree[1].parent, same(tree[0]));
  });
}

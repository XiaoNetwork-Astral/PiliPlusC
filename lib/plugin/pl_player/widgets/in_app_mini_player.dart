import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/widgets/mini_player_window.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

final miniPlayerRouteObserver = MiniPlayerOverlay<MiniPlayerSession>(
  session: PlPlayerController.miniPlayer,
  builder: (session) {
    final controller = session.player.videoController;
    if (!session.isActive || controller == null) return const SizedBox.shrink();
    return MiniPlayerWindow(
      key: ObjectKey(session),
      onRestore: session.restore,
      onClose: session.close,
      child: SimpleVideo(controller: controller),
    );
  },
);

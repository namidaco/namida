// party page and all its parts by claude
import 'dart:async';

import 'package:flutter/material.dart';

import 'package:namico_subscription_manager/core/enum.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:namida/class/route.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/party/party_connection.dart';
import 'package:namida/controller/party/party_controller.dart';
import 'package:namida/controller/party/party_protocol.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/sync_manager/sync_manager.dart';
import 'package:namida/controller/time_ago_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/dimensions.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/packages/three_arched_circle.dart';
import 'package:namida/ui/dialogs/edit_tags_dialog.dart';
import 'package:namida/ui/widgets/artwork.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/settings_card.dart';
import 'package:namida/youtube/class/youtube_id.dart';
import 'package:namida/youtube/controller/youtube_account_controller.dart';
import 'package:namida/youtube/pages/user/membership_card.dart';
import 'package:namida/youtube/pages/user/youtube_account_manage_page.dart';
import 'package:namida/youtube/widgets/yt_thumbnail.dart';

part 'party/party_browse.dart';
part 'party/party_chat_section.dart';
part 'party/party_create.dart';
part 'party/party_info_sections.dart';
part 'party/party_join.dart';
part 'party/party_lobby.dart';
part 'party/party_privacy.dart';
part 'party/party_queue_section.dart';
part 'party/party_sheets.dart';

class NamidaPartyPage extends StatelessWidget with NamidaRouteWidget {
  @override
  RouteType get route => RouteType.PAGE_party;

  const NamidaPartyPage({super.key});

  static void openInvite(String inviteText) {
    const NamidaPartyPage().navigate();
    _PartyJoiner.joinInvite(inviteText);
  }

  @override
  Widget build(BuildContext context) {
    return BackgroundWrapper(
      child: ObxO(
        rx: PartyController.inst.isActive,
        builder: (context, isActive) => isActive ? const _PartyActiveView() : const _PartyLobby(),
      ),
    );
  }
}

class _PartyActiveView extends StatefulWidget {
  const _PartyActiveView();

  @override
  State<_PartyActiveView> createState() => _PartyActiveViewState();
}

class _PartyActiveViewState extends State<_PartyActiveView> {
  final _chatController = TextEditingController();
  int _tabIndex = 0;

  @override
  void dispose() {
    _chatController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const queueWidget = _BottomPlayerPadding(
      child: _PartyQueueSection(),
    );
    final chatWidget = _BottomPlayerPadding(
      child: _PartyChatSection(
        textController: _chatController,
      ),
    );
    if (Dimensions.inst.showSubpageInfoAtSideContext(context)) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Expanded(
            flex: 6,
            child: Column(
              children: [
                _RoomCard(),
                _JoinRequestTile(),
                Expanded(
                  child: queueWidget,
                ),
              ],
            ),
          ),
          Expanded(
            flex: 5,
            child: _ReactionOverlay(
              child: chatWidget,
            ),
          ),
        ],
      );
    }
    return Column(
      children: [
        const _RoomCard(),
        const _JoinRequestTile(),
        Expanded(
          child: _ReactionOverlay(
            child: NamidaTabView(
              initialIndex: _tabIndex,
              reportIndexChangedOnInit: false,
              tabs: [lang.partyChat, lang.queue],
              onIndexChanged: (index) => _tabIndex = index,
              children: [
                chatWidget,
                queueWidget,
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _BottomPlayerPadding extends StatelessWidget {
  final Widget child;

  const _BottomPlayerPadding({required this.child});

  @override
  Widget build(BuildContext context) {
    return Obx(
      (context) {
        final playerPadding = Dimensions.inst.globalBottomPaddingEffectiveR;
        final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
        return Padding(
          padding: EdgeInsets.only(bottom: keyboardInset > playerPadding ? keyboardInset : playerPadding),
          child: child,
        );
      },
    );
  }
}

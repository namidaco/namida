part of '../party_page.dart';

class _RoomCard extends StatelessWidget {
  const _RoomCard();

  @override
  Widget build(BuildContext context) {
    return NContainer(
      margin: const EdgeInsets.fromLTRB(12.0, 8.0, 12.0, 4.0),
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      decoration: (colors) => BoxDecoration(
        color: colors.card.withOpacityExt(0.6),
        borderRadius: BorderRadius.circular(20.0.multipliedRadius),
      ),
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _RoomHeader(),
          _HiddenWhileTyping(
            child: Column(
              children: [
                _MembersRow(),
                SizedBox(height: 4.0),
                _InviteRow(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// leaves the space to the chat while the keyboard is open.
class _HiddenWhileTyping extends StatelessWidget {
  final Widget child;

  const _HiddenWhileTyping({required this.child});

  @override
  Widget build(BuildContext context) {
    final isKeyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0.0;
    return AnimatedShow(
      show: !isKeyboardOpen,
      child: child,
    );
  }
}

class _RoomHeader extends StatelessWidget {
  const _RoomHeader();

  @override
  Widget build(BuildContext context) {
    final controller = PartyController.inst;
    return ObxO(
      rx: controller.infoTick,
      builder: (context, _) {
        final roomName = controller.state.roomName;
        return _PartyInfoRow(
          icon: Broken.people,
          title: roomName.isEmpty ? lang.partyListeningParty : roomName,
          subtitle: _PartyStatus(
            isHostOnline: controller.hostOnline,
          ),
          actions: [
            ObxO(
              rx: controller.isListening,
              builder: (context, isListening) => _ListeningAction(
                isListening: isListening,
                onChanged: controller.setListening,
              ),
            ),
            if (controller.isHost)
              _PartyAction(
                icon: Broken.setting_4,
                tooltip: () => lang.partyHostSettings,
                onTap: _HostSettingsSheet.show,
              ),
            _PartyAction(
              icon: Broken.logout,
              color: Colors.red,
              tooltip: () => lang.partyLeave,
              onTap: _onPartyLeaveTap,
            ),
          ],
        );
      },
    );
  }
}

/// a tile with several actions at its end.
class _PartyInfoRow extends StatelessWidget {
  final IconData? icon;
  final String title;
  final TextStyle? titleStyle;
  final Widget? subtitle;
  final VoidCallback? onTap;
  final List<Widget> actions;

  const _PartyInfoRow({
    this.icon,
    required this.title,
    this.titleStyle,
    this.subtitle,
    this.onTap,
    required this.actions,
  });

  static const _kMinHeight = 48.0;

  @override
  Widget build(BuildContext context) {
    return NamidaInkWell(
      borderRadius: 14.0,
      margin: const EdgeInsets.symmetric(horizontal: 4.0),
      padding: const EdgeInsets.only(left: 12.0, right: 4.0),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _kMinHeight),
        child: Row(
          children: [
            if (icon != null) ...[
              NIcon(
                icon,
                color: NColors.defaultIcon(),
              ),
              const SizedBox(width: 12.0),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: titleStyle ?? NText.large.of(context),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  ?subtitle,
                ],
              ),
            ),
            ...actions,
          ],
        ),
      ),
    );
  }
}

class _PartyAction extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final String Function() tooltip;
  final VoidCallback onTap;

  const _PartyAction({
    required this.icon,
    this.color,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return NamidaTooltip(
      message: tooltip,
      child: NamidaInkWell(
        borderRadius: 12.0,
        padding: const EdgeInsets.all(8.0),
        onTap: onTap,
        child: NIcon(
          icon,
          size: 22.0,
          color: NColors.defaultIcon(mainColor: color),
        ),
      ),
    );
  }
}

class _ListeningAction extends StatelessWidget {
  final bool isListening;
  final void Function(bool isListening) onChanged;

  const _ListeningAction({
    required this.isListening,
    required this.onChanged,
  });

  static IconData _getIcon(bool isListening) => isListening ? Broken.volume_high : Broken.volume_slash;

  void _onTap() {
    final isListening = !this.isListening;
    onChanged(isListening);
    NamidaToggleCard.showStateSnackbar(
      icon: _getIcon(isListening),
      title: lang.partyListenOnThisDevice,
      value: isListening,
    );
  }

  @override
  Widget build(BuildContext context) {
    return _PartyAction(
      icon: _getIcon(isListening),
      tooltip: () => lang.partyListenOnThisDevice,
      onTap: _onTap,
    );
  }
}

class _MembersRow extends StatelessWidget {
  const _MembersRow();

  static const _kChipHeight = 30.0;

  @override
  Widget build(BuildContext context) {
    final controller = PartyController.inst;
    final chipHeight = MediaQuery.textScalerOf(context).scale(_kChipHeight);
    return Padding(
      padding: const EdgeInsets.only(top: 8.0),
      child: SizedBox(
        height: chipHeight,
        child: ObxO(
          rx: controller.membersTick,
          builder: (context, _) {
            final members = controller.state.members.values.toFixedList();
            return SuperSmoothListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12.0),
              itemCount: members.length,
              itemBuilder: (context, index) => _MemberChip(
                member: members[index],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// a code alone only works for rooms on the default server, the link works for all.
class _InviteRow extends StatelessWidget {
  const _InviteRow();

  @override
  Widget build(BuildContext context) {
    final controller = PartyController.inst;
    return ObxO(
      rx: controller.infoTick,
      builder: (context, _) {
        final code = controller.code;
        final link = controller.inviteLink;
        if (code == null || link == null) return const SizedBox();
        void copyCode() => NamidaUtils.copyToClipboard(content: code, title: lang.partyCode);
        return _PartyInfoRow(
          title: PartyController.formatRoomCode(code),
          titleStyle: NText.large.of(context).copyWith(letterSpacing: 1.5),
          subtitle: NamidaText(
            lang.partyCode,
            style: NText.small,
          ),
          onTap: copyCode,
          actions: [
            _PartyAction(
              icon: Broken.copy,
              tooltip: () => lang.copy,
              onTap: copyCode,
            ),
            _PartyAction(
              icon: Broken.link_1,
              tooltip: () => lang.partyInviteLink,
              onTap: () => NamidaUtils.copyToClipboard(content: link, title: lang.partyInviteLink),
            ),
            _PartyAction(
              icon: Broken.share,
              tooltip: () => lang.share,
              onTap: () => NamidaUtils.shareText(controller.inviteText ?? link),
            ),
            _PartyAction(
              icon: Broken.scan_barcode,
              tooltip: () => lang.partyShowQrCode,
              onTap: () => _showQrCode(link),
            ),
          ],
        );
      },
    );
  }
}

class _MemberChip extends StatelessWidget {
  final PartyMember member;

  const _MemberChip({required this.member});

  @override
  Widget build(BuildContext context) {
    final (icon, iconColor) = switch (member.role) {
      PartyRole.host => (Broken.crown_1, NColors.fixed(Colors.orange)),
      PartyRole.admin => (Broken.shield_tick, NColors.primary),
      PartyRole.contributor => (Broken.add_circle, NColors.secondary),
      PartyRole.guest => (member.listening ? Broken.headphone : Broken.mobile, NColors.defaultIcon()),
    };
    return NamidaInkWell(
      borderRadius: 10.0,
      margin: const EdgeInsetsDirectional.only(end: 6.0),
      padding: const EdgeInsets.symmetric(horizontal: 10.0),
      bgColor: const NColors(.card, opacity: 0.6),
      onTap: _MembersSheet.show,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          NIcon(
            icon,
            size: 14.0,
            color: iconColor,
          ),
          const SizedBox(width: 6.0),
          NamidaText(
            member.name,
            style: NText.small,
            maxLines: 1,
          ),
        ],
      ),
    );
  }
}

class _MembersCount extends StatelessWidget {
  const _MembersCount();

  @override
  Widget build(BuildContext context) {
    final controller = PartyController.inst;
    return ObxO(
      rx: controller.membersTick,
      builder: (context, _) {
        final membersCount = controller.state.members.length;
        final maxMembers = controller.maxMembers;
        final countText = maxMembers > 0 ? '$membersCount/$maxMembers' : '$membersCount';
        return NamidaText(
          '${lang.partyMembers}: $countText',
          style: NText.small,
        );
      },
    );
  }
}

/// the members count, replaced by what's wrong while something is.
class _PartyStatus extends StatelessWidget {
  final bool isHostOnline;

  const _PartyStatus({required this.isHostOnline});

  @override
  Widget build(BuildContext context) {
    final controller = PartyController.inst;
    return Obx(
      (context) {
        final (String, IconData, Color, VoidCallback?)? notice = switch (controller.status.valueR) {
          PartyConnectionStatus.connecting || PartyConnectionStatus.closed => (lang.partyStatusConnecting, Broken.refresh_2, NColorsData.of(context).primary, null),
          PartyConnectionStatus.pendingApproval => (lang.partyStatusPendingApproval, Broken.timer_1, Colors.orange, null),
          PartyConnectionStatus.reconnecting => (lang.partyStatusReconnecting, Broken.refresh_2, Colors.orange, null),
          PartyConnectionStatus.connected when !isHostOnline => (lang.partyHostOffline, Broken.warning_2, Colors.orange, null),
          PartyConnectionStatus.connected => switch (controller.syncState.valueR) {
            PartySyncState.catchingUp => (lang.partySyncCatchingUp, Broken.refresh_2, Colors.orange, null),
            PartySyncState.pausedLocally => (lang.partySyncPausedLocally, Broken.play, Colors.orange, Player.inst.play),
            PartySyncState.unavailable => (lang.partySyncUnavailable, Broken.forbidden_2, Colors.orange, null),
            PartySyncState.idle || PartySyncState.inSync => null,
          },
        };
        if (notice == null) return const _MembersCount();
        final (text, icon, color, onTap) = notice;
        return NamidaInkWell(
          onTap: onTap,
          borderRadius: 6.0,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 13.0,
                color: color,
              ),
              const SizedBox(width: 4.0),
              Flexible(
                child: NamidaText(
                  text,
                  style: NText.small,
                  color: NColors.fixed(color),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _JoinRequestTile extends StatelessWidget {
  const _JoinRequestTile();

  @override
  Widget build(BuildContext context) {
    final controller = PartyController.inst;
    return ObxO(
      rx: controller.requestsTick,
      builder: (context, _) {
        final requests = controller.joinRequests;
        final request = requests.firstOrNull;
        if (request == null) return const SizedBox();
        final requestsCount = requests.length;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 4.0),
          child: CustomListTile(
            icon: Broken.user_add,
            passedColor: Colors.orange,
            bgColor: Colors.orange.withOpacityExt(0.1),
            title: request.name,
            subtitle: requestsCount == 1 ? lang.partyJoinRequests : '${lang.partyJoinRequests} ($requestsCount)',
            onTap: requestsCount == 1 ? null : _JoinRequestsSheet.show,
            trailingRaw: _JoinRequestActions(
              requestId: request.id,
              spotKey: request.id,
            ),
          ),
        );
      },
    );
  }
}

/// ignores taps right after another request took this spot, they were meant for the previous one.
class _JoinRequestActions extends StatefulWidget {
  final String requestId;

  /// changes whenever another request could have been in this spot.
  final Object spotKey;

  const _JoinRequestActions({
    required this.requestId,
    required this.spotKey,
  });

  @override
  State<_JoinRequestActions> createState() => _JoinRequestActionsState();
}

class _JoinRequestActionsState extends State<_JoinRequestActions> {
  static const _kTapBlockDuration = Duration(milliseconds: 400);

  final _sinceSpotChange = Stopwatch()..start();

  @override
  void didUpdateWidget(_JoinRequestActions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.spotKey != oldWidget.spotKey) _sinceSpotChange.reset();
  }

  void _answer(bool accept) {
    if (_sinceSpotChange.elapsed < _kTapBlockDuration) return;
    PartyController.inst.answerJoinRequest(widget.requestId, accept);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        NamidaIconButton(
          icon: Broken.close_circle,
          iconSize: 22.0,
          tooltip: () => lang.reject,
          onPressed: () => _answer(false),
        ),
        NamidaButton(
          text: lang.accept,
          onTap: () => _answer(true),
        ),
      ],
    );
  }
}

void _onPartyLeaveTap() {
  final controller = PartyController.inst;
  if (!controller.isHost) {
    controller.leave();
    return;
  }
  // -- the relay runs on this device, the party cant continue without it
  final canContinueWithoutMe = !controller.isLanParty;
  NamidaNavigator.inst.navigateDialog(
    dialog: CustomBlurryDialog(
      icon: Broken.logout,
      title: lang.partyLeave,
      normalTitleStyle: true,
      actions: const [
        CancelButton(),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (canContinueWithoutMe)
            CustomListTile(
              icon: Broken.logout,
              title: lang.partyLeave,
              subtitle: lang.partyLeaveSubtitle,
              onTap: () {
                NamidaNavigator.inst.closeDialog();
                controller.leave();
              },
            ),
          CustomListTile(
            icon: Broken.close_circle,
            title: lang.partyCloseForEveryone,
            onTap: () {
              NamidaNavigator.inst.closeDialog();
              controller.leave(closeRoom: true);
            },
          ),
        ],
      ),
    ),
  );
}

class _Chip extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;

  const _Chip({
    required this.text,
    required this.color,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final icon = this.icon;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6.0.multipliedRadius),
        color: color.withOpacityExt(0.12),
        border: Border.all(color: color.withOpacityExt(0.3)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 2.0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 12.0,
                color: color,
              ),
              const SizedBox(width: 4.0),
            ],
            NamidaText(
              text,
              style: const NText(.small, size: .s11),
            ),
          ],
        ),
      ),
    );
  }
}

void _editReactions() {
  final controller = TextEditingController(text: settings.party.reactions.value);
  NamidaNavigator.inst.navigateDialog(
    onDisposing: controller.dispose,
    dialog: CustomBlurryDialog(
      icon: Broken.emoji_happy,
      title: lang.partyReactions,
      normalTitleStyle: true,
      trailingWidgets: [
        NamidaIconButton(
          icon: Broken.refresh_left_square,
          iconSize: 20.0,
          tooltip: () => lang.restoreDefaults,
          onPressed: () {
            settings.party.reactions.reset();
            NamidaNavigator.inst.closeDialog();
          },
        ),
      ],
      actions: [
        const CancelButton(),
        NamidaButton(
          text: lang.save,
          onTap: () {
            settings.party.reactions.save(controller.text.trim().nullifyEmpty());
            NamidaNavigator.inst.closeDialog();
          },
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 8.0),
        child: CustomTagTextField(
          controller: controller,
          hintText: '${settings.party.defaultReactions} (｡♥‿♥｡)',
          labelText: lang.partyReactions,
          maxLines: 1,
        ),
      ),
    ),
  );
}

class _ReactionOverlay extends StatefulWidget {
  final Widget child;

  const _ReactionOverlay({required this.child});

  @override
  State<_ReactionOverlay> createState() => _ReactionOverlayState();
}

class _ReactionOverlayState extends State<_ReactionOverlay> with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  late final _opacity = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 1.0),
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 6.0),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 3.0),
  ]).animate(_animation);
  late final _slide = Tween(begin: Offset.zero, end: const Offset(0.0, -1.4)).animate(_animation);

  String? _emoji;
  String? _name;

  @override
  void initState() {
    super.initState();
    _animation.addStatusListener(_onAnimationStatus);
    PartyController.inst.reactionTick.addListener(_onReaction);
  }

  @override
  void dispose() {
    PartyController.inst.reactionTick.removeListener(_onReaction);
    _animation.dispose();
    super.dispose();
  }

  // -- dropping the emoji keeps the ticker idle while nothing is floating
  void _onAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) setState(() => _emoji = null);
  }

  void _onReaction() {
    final reaction = PartyController.inst.lastReaction;
    if (reaction == null) return;
    setState(() {
      _emoji = reaction.$2;
      _name = PartyController.inst.state.members[reaction.$1]?.name;
    });
    _animation.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final emoji = _emoji;
    return Stack(
      children: [
        widget.child,
        if (emoji != null)
          Positioned.fill(
            child: _FloatingReaction(
              emoji: emoji,
              name: _name,
              opacity: _opacity,
              slide: _slide,
            ),
          ),
      ],
    );
  }
}

class _FloatingReaction extends StatelessWidget {
  final String emoji;
  final String? name;
  final Animation<double> opacity;
  final Animation<Offset> slide;

  const _FloatingReaction({
    required this.emoji,
    required this.name,
    required this.opacity,
    required this.slide,
  });

  @override
  Widget build(BuildContext context) {
    final name = this.name;
    return IgnorePointer(
      child: _BottomPlayerPadding(
        child: Align(
          alignment: AlignmentDirectional.bottomEnd,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12.0, 0.0, 12.0, _kChatInputHeight + 12.0),
            child: RepaintBoundary(
              child: FadeTransition(
                opacity: opacity,
                child: SlideTransition(
                  position: slide,
                  child: NDecoratedBox(
                    decoration: (colors) => BoxDecoration(
                      color: colors.card.withOpacityExt(0.9),
                      borderRadius: BorderRadius.circular(16.0.multipliedRadius),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                emoji,
                                style: const TextStyle(fontSize: 26.0),
                              ),
                            ),
                          ),
                          if (name != null) ...[
                            const SizedBox(width: 8.0),
                            NamidaText(
                              name,
                              style: NText.small,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// the qr code takes the place of the messages while there is no one to chat with.
class _EmptyChat extends StatelessWidget {
  const _EmptyChat();

  static const _kQrSize = 140.0;

  @override
  Widget build(BuildContext context) {
    final controller = PartyController.inst;
    return ObxO(
      rx: controller.membersTick,
      builder: (context, _) {
        final link = controller.inviteLink;
        final isAlone = controller.me != null && controller.state.members.length == 1;
        if (link == null || !isAlone) return const SizedBox();
        return Center(
          child: SmoothSingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 12.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _QrBox(
                  data: link,
                  size: _kQrSize,
                ),
                const SizedBox(height: 10.0),
                NamidaText(
                  lang.partyScanToJoin,
                  style: NText.medium,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _MemberMenu {
  final PartyMember member;

  const _MemberMenu(this.member);

  /// for someone who left, only their tracks can still be removed.
  static List<NamidaPopupItem> itemsOf(int memberN) {
    final controller = PartyController.inst;
    final state = controller.state;
    final me = controller.me;
    if (me == null || me.n == memberN) return const [];
    final member = state.members[memberN];
    return [
      if (member != null) ..._MemberMenu(member).roleItems(),
      if (state.canEditAll(me)) ..._removeAddedByItems(memberN),
    ];
  }

  void _confirmTransferHost() {
    NamidaNavigator.inst.navigateDialog(
      dialog: CustomBlurryDialog(
        isWarning: true,
        normalTitleStyle: true,
        bodyText: lang.partyTransferHostConfirm(name: member.name),
        actions: [
          const CancelButton(),
          NamidaButton(
            text: lang.confirm.toUpperCase(),
            onTap: () {
              NamidaNavigator.inst.closeDialog();
              PartyController.inst.transferHost(member.n);
            },
          ),
        ],
      ),
    );
  }

  void _confirmBan() {
    NamidaNavigator.inst.navigateDialog(
      dialog: CustomBlurryDialog(
        isWarning: true,
        normalTitleStyle: true,
        bodyText: '${lang.partyBan}: ${member.name.addDQuotation()}?',
        actions: [
          const CancelButton(),
          NamidaButton(
            text: lang.partyBan.toUpperCase(),
            onTap: () {
              NamidaNavigator.inst.closeDialog();
              PartyController.inst.kick(member.n, ban: true);
            },
          ),
        ],
      ),
    );
  }

  List<NamidaPopupItem> _moderationItems() {
    final controller = PartyController.inst;
    return [
      NamidaPopupItem(
        icon: Broken.user_remove,
        title: lang.partyKick,
        onTap: () => controller.kick(member.n),
      ),
      NamidaPopupItem(
        icon: Broken.forbidden_2,
        title: lang.partyBan,
        onTap: _confirmBan,
      ),
    ];
  }

  NamidaPopupItem _contributorItem() {
    final isContributor = member.role == PartyRole.contributor;
    return NamidaPopupItem(
      icon: Broken.add_circle,
      title: lang.partyPermAdd,
      subtitle: lang.partyGuestPermissions,
      selected: isContributor,
      trailing: isContributor
          ? const Icon(
              Broken.tick_circle,
              size: 16.0,
            )
          : null,
      onTap: () => PartyController.inst.setRole(member.n, isContributor ? .guest : .contributor),
    );
  }

  List<NamidaPopupItem> roleItems() {
    final controller = PartyController.inst;
    final me = controller.me;
    if (me == null || me.n == member.n) return const [];
    if (controller.isHost) {
      return [
        member.role == PartyRole.admin
            ? NamidaPopupItem(
                icon: Broken.shield_slash,
                title: lang.partyRemoveAdmin,
                onTap: () => controller.setRole(member.n, PartyRole.guest),
              )
            : NamidaPopupItem(
                icon: Broken.shield_tick,
                title: lang.partyMakeAdmin,
                onTap: () => controller.setRole(member.n, PartyRole.admin),
              ),
        if (member.role != PartyRole.admin) _contributorItem(),
        NamidaPopupItem(
          icon: Broken.crown_1,
          title: lang.partyTransferHost,
          onTap: _confirmTransferHost,
        ),
        ..._moderationItems(),
      ];
    }
    if (me.role == PartyRole.admin && !member.role.isPrivileged) {
      return [
        _contributorItem(),
        ..._moderationItems(),
      ];
    }
    return const [];
  }
}

class _MemberTile extends StatelessWidget {
  final PartyMember member;
  final PartyMember? me;

  const _MemberTile({
    required this.member,
    required this.me,
  });

  @override
  Widget build(BuildContext context) {
    final me = this.me;
    final isMe = me?.n == member.n;
    final state = PartyController.inst.state;
    final canRemoveTracks = !isMe && me != null && state.canEditAll(me);
    final hasMenu = _MemberMenu(member).roleItems().isNotEmpty || (canRemoveTracks && state.countAddedBy(member.n) > 0);
    List<NamidaPopupItem> getMenuItems() => _MemberMenu.itemsOf(member.n);
    final tile = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 10.0),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Tooltip(
                  message: member.listening ? lang.partyListenOnThisDevice : lang.partyRemoteControl,
                  child: NIcon(
                    member.listening ? Broken.headphone : Broken.mobile,
                    size: 20.0,
                    color: NColors.defaultIcon(),
                  ),
                ),
                const SizedBox(width: 12.0),
                Flexible(
                  child: NamidaText(
                    member.name,
                    style: NText.medium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (isMe) ...[
                  const SizedBox(width: 6.0),
                  NBuilder(
                    builder: (context, colors) => _Chip(
                      text: lang.partyYou,
                      color: colors.secondary,
                    ),
                  ),
                ],
                const SizedBox(width: 6.0),
                NBuilder(
                  builder: (context, colors) {
                    final (roleText, roleColor, roleIcon) = switch (member.role) {
                      PartyRole.host => (lang.host, Colors.orange, Broken.crown_1),
                      PartyRole.admin => (lang.partyRoleAdmin, colors.primary, Broken.shield_tick),
                      PartyRole.contributor => (lang.partyPermAdd, colors.secondary, Broken.add_circle),
                      PartyRole.guest => (lang.partyRoleGuest, colors.onSurface.withOpacityExt(0.5), null),
                    };
                    return _Chip(
                      text: roleText,
                      color: roleColor,
                      icon: roleIcon,
                    );
                  },
                ),
              ],
            ),
          ),
          if (hasMenu)
            NamidaPopupWrapper(
              childrenDefault: getMenuItems,
              child: NIcon(
                Broken.more,
                size: 18.0,
                color: NColors.defaultIcon(),
              ),
            ),
        ],
      ),
    );
    if (!hasMenu) return tile;
    return NamidaPopupWrapper(
      childrenDefault: getMenuItems,
      child: tile,
    );
  }
}

void _showQrCode(String inviteLink) {
  NamidaNavigator.inst.navigateDialog(
    dialog: CustomBlurryDialog(
      title: lang.partyScanToJoin,
      normalTitleStyle: true,
      actions: [
        NamidaButton(
          text: lang.done,
          onTap: NamidaNavigator.inst.closeDialog,
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Center(
          child: _QrBox(
            data: inviteLink,
            size: 220.0,
          ),
        ),
      ),
    ),
  );
}

class _QrBox extends StatelessWidget {
  final String data;
  final double size;

  const _QrBox({
    required this.data,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12.0.multipliedRadius),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: RepaintBoundary(
          child: _CrispQr(
            data: data,
            maxSize: size,
          ),
        ),
      ),
    );
  }
}

class _CrispQr extends StatefulWidget {
  final String data;
  final double maxSize;

  const _CrispQr({
    required this.data,
    required this.maxSize,
  });

  @override
  State<_CrispQr> createState() => _CrispQrState();
}

class _CrispQrState extends State<_CrispQr> {
  late int _modules;
  late QrPainter _painter;

  @override
  void initState() {
    super.initState();
    _encode();
  }

  @override
  void didUpdateWidget(covariant _CrispQr oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data) _encode();
  }

  void _encode() {
    final qr = QrCode.fromData(data: widget.data, errorCorrectLevel: QrErrorCorrectLevel.L);
    _modules = qr.moduleCount;
    _painter = QrPainter.withQr(qr: qr, gapless: true);
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final modulePhysicalPx = (widget.maxSize * dpr / _modules).floorToDouble();
    return SizedBox.square(
      dimension: _modules * modulePhysicalPx / dpr,
      child: FittedBox(
        child: ColoredBox(
          color: Colors.white,
          child: CustomPaint(
            size: Size.square(_modules.toDouble()),
            painter: _painter,
          ),
        ),
      ),
    );
  }
}

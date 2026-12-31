part of '../party_page.dart';

/// closes itself once the party it was opened for (or outside of) changes.
class _PartySheet extends StatefulWidget {
  final IconData icon;
  final String title;
  final Widget? trailing;
  final Widget? bottomWidget;

  /// checked on each [closeTick] change.
  final bool Function()? shouldClose;
  final Rx<int>? closeTick;
  final Widget child;

  const _PartySheet({
    required this.icon,
    required this.title,
    this.trailing,
    this.bottomWidget,
    this.shouldClose,
    this.closeTick,
    required this.child,
  });

  static const kContentPadding = EdgeInsets.symmetric(horizontal: 8.0, vertical: 8.0);

  static void show(Widget sheet) {
    NamidaNavigator.inst.showSheet(
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context, bottomPadding, maxWidth, maxHeight) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight * 0.85),
        child: sheet,
      ),
    );
  }

  @override
  State<_PartySheet> createState() => _PartySheetState();
}

class _PartySheetState extends State<_PartySheet> {
  final _wasActive = PartyController.inst.isActive.value;

  @override
  void initState() {
    super.initState();
    PartyController.inst.isActive.addListener(_closeIfOutdated);
    widget.closeTick?.addListener(_closeIfOutdated);
  }

  @override
  void dispose() {
    _removeListeners();
    super.dispose();
  }

  void _removeListeners() {
    PartyController.inst.isActive.removeListener(_closeIfOutdated);
    widget.closeTick?.removeListener(_closeIfOutdated);
  }

  void _closeIfOutdated() {
    final isSameParty = PartyController.inst.isActive.value == _wasActive;
    final shouldClose = widget.shouldClose?.call() ?? false;
    if (isSameParty && !shouldClose) return;
    _removeListeners();
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    // -- a dialog can be above the sheet
    route.isCurrent ? context.safePop() : Navigator.of(context).removeRoute(route);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: Row(
            children: [
              Icon(widget.icon),
              const SizedBox(width: 12.0),
              Expanded(
                child: NamidaText(
                  widget.title,
                  style: NText.large,
                ),
              ),
              ?widget.trailing,
            ],
          ),
        ),
        const SizedBox(height: 8.0),
        Flexible(
          child: widget.child,
        ),
        ?widget.bottomWidget,
        const SizedBox(height: 8.0),
      ],
    );
  }
}

class _ToggleCardsRow extends StatelessWidget {
  final List<NamidaToggleCard> cards;

  const _ToggleCardsRow({required this.cards});

  @override
  Widget build(BuildContext context) {
    return _FieldPadding(
      child: Row(
        spacing: 8.0,
        children: cards.map((card) => Expanded(child: card)).toFixedList(),
      ),
    );
  }
}

class _SheetTextField extends StatelessWidget {
  final TextEditingController controller;
  final String labelText;
  final String hintText;
  final bool obscureText;
  final TextInputType? keyboardType;

  const _SheetTextField({
    required this.controller,
    required this.labelText,
    this.hintText = '',
    this.obscureText = false,
    this.keyboardType,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12.0, 10.0, 12.0, 4.0),
      child: CustomTagTextField(
        controller: controller,
        labelText: labelText,
        hintText: hintText,
        showChangedMark: false,
        obscureText: obscureText,
        keyboardType: keyboardType,
        maxLines: 1,
      ),
    );
  }
}

class _MembersSheet extends StatelessWidget {
  const _MembersSheet();

  static void show() => _PartySheet.show(const _MembersSheet());

  @override
  Widget build(BuildContext context) {
    final controller = PartyController.inst;
    return ObxO(
      rx: controller.infoTick,
      builder: (context, _) => ObxO(
        rx: controller.membersTick,
        builder: (context, _) {
          final members = controller.state.members.values.toFixedList();
          final maxMembers = controller.maxMembers;
          final me = controller.me;
          return _PartySheet(
            icon: Broken.profile_2user,
            title: lang.partyMembers,
            trailing: NamidaText(
              maxMembers > 0 ? '${members.length}/$maxMembers' : '${members.length}',
              style: NText.small,
            ),
            child: SuperSmoothListView.builder(
              shrinkWrap: true,
              padding: _PartySheet.kContentPadding,
              itemCount: members.length,
              itemBuilder: (context, index) => _MemberTile(
                member: members[index],
                me: me,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _JoinRequestsSheet extends StatelessWidget {
  const _JoinRequestsSheet();

  static void show() => _PartySheet.show(const _JoinRequestsSheet());

  @override
  Widget build(BuildContext context) {
    final controller = PartyController.inst;
    return ObxO(
      rx: controller.requestsTick,
      builder: (context, requestsTick) {
        final requests = controller.joinRequests.toFixedList();
        final requestsCount = requests.length;
        return _PartySheet(
          icon: Broken.user_add,
          title: lang.partyJoinRequests,
          shouldClose: () => controller.joinRequests.isEmpty,
          closeTick: controller.requestsTick,
          bottomWidget: _FieldPadding(
            child: Row(
              spacing: 8.0,
              children: [
                Expanded(
                  child: NamidaButton(
                    colors: NamidaButtonColors.dimmed,
                    text: '${lang.reject} ($requestsCount)',
                    onTap: () => controller.answerAllJoinRequests(false),
                  ),
                ),
                Expanded(
                  child: NamidaButton(
                    colors: NamidaButtonColors.saturated,
                    text: '${lang.accept} ($requestsCount)',
                    onTap: () => controller.answerAllJoinRequests(true),
                  ),
                ),
              ],
            ),
          ),
          child: SuperSmoothListView.builder(
            shrinkWrap: true,
            padding: _PartySheet.kContentPadding,
            itemCount: requestsCount,
            itemBuilder: (context, index) {
              final request = requests[index];
              return CustomListTile(
                icon: Broken.user,
                title: request.name,
                trailingRaw: _JoinRequestActions(
                  requestId: request.id,
                  spotKey: requestsTick,
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _HostSettingsSheet extends StatelessWidget {
  const _HostSettingsSheet();

  static void show() => _PartySheet.show(const _HostSettingsSheet());

  void _promptSetPassword() {
    final textController = TextEditingController();
    NamidaNavigator.inst.navigateDialog(
      onDisposing: textController.dispose,
      dialog: CustomBlurryDialog(
        title: lang.partySetPassword,
        actions: [
          const CancelButton(),
          NamidaButton(
            text: lang.save,
            onTap: () {
              final password = textController.text;
              if (password.isEmpty) return;
              PartyController.inst.setRoomOpts(password: password);
              NamidaNavigator.inst.closeDialog();
            },
          ),
        ],
        child: CustomTagTextField(
          controller: textController,
          hintText: lang.partyRoomPassword,
          labelText: '',
          obscureText: true,
          maxLines: 1,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = PartyController.inst;
    return ObxO(
      rx: controller.infoTick,
      builder: (context, _) {
        final perms = controller.state.perms;
        final opts = controller.opts;
        final bans = controller.bans;
        return _PartySheet(
          icon: Broken.setting_4,
          title: lang.partyHostSettings,
          shouldClose: () => !controller.isHost,
          closeTick: controller.infoTick,
          child: SmoothSingleChildScrollView(
            padding: _PartySheet.kContentPadding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: NamidaText(
                      lang.partyGuestPermissions,
                      style: NText.medium,
                    ),
                  ),
                ),
                _ToggleCardsRow(
                  cards: [
                    NamidaToggleCard(
                      icon: Broken.play,
                      title: lang.partyPermControl,
                      showTitle: true,
                      titleIconSize: 24.0,
                      titleSize: .s13,
                      active: perms.control,
                      onTap: () => controller.setPermissions(perms.copyWith(control: !perms.control)),
                    ),
                    NamidaToggleCard(
                      icon: Broken.add_circle,
                      title: lang.partyPermAdd,
                      showTitle: true,
                      titleIconSize: 24.0,
                      titleSize: .s13,
                      active: perms.add,
                      onTap: () => controller.setPermissions(perms.copyWith(add: !perms.add)),
                    ),
                  ],
                ),
                _ToggleCardsRow(
                  cards: [
                    NamidaToggleCard(
                      icon: Broken.edit_2,
                      title: lang.partyPermEdit,
                      showTitle: true,
                      titleIconSize: 24.0,
                      titleSize: .s13,
                      active: perms.edit,
                      onTap: () => controller.setPermissions(perms.copyWith(edit: !perms.edit)),
                    ),
                    NamidaToggleCard(
                      icon: Broken.message,
                      title: lang.partyPermChat,
                      showTitle: true,
                      titleIconSize: 24.0,
                      titleSize: .s13,
                      active: perms.chat,
                      onTap: () => controller.setPermissions(perms.copyWith(chat: !perms.chat)),
                    ),
                  ],
                ),
                if (opts != null) ...[
                  const SizedBox(height: 4.0),
                  CustomSwitchListTile(
                    icon: Broken.shield_tick,
                    title: lang.partyRequireApproval,
                    value: opts.approval,
                    onChanged: (isTrue) => controller.setRoomOpts(approval: !isTrue),
                  ),
                  _PublicRoomTile(
                    value: opts.isPublic,
                    canBePublic: opts.canBePublic,
                    isLan: controller.isLanParty,
                    onChanged: (isTrue) => controller.setRoomOpts(isPublic: !isTrue),
                  ),
                  if (opts.isPublic)
                    ObxO(
                      rx: settings.party.sharePlaying,
                      builder: (context, sharePlaying) => CustomSwitchListTile(
                        icon: Broken.musicnote,
                        title: lang.partySharePlaying,
                        subtitle: lang.partySharePlayingSubtitle,
                        value: sharePlaying,
                        onChanged: (isTrue) => controller.setSharePlaying(!isTrue),
                      ),
                    ),
                  CustomSwitchListTile(
                    icon: Broken.lock_1,
                    title: lang.partyLockRoom,
                    subtitle: lang.partyLockRoomSubtitle,
                    value: opts.locked,
                    onChanged: (isTrue) => controller.setRoomOpts(locked: !isTrue),
                  ),
                  CustomListTile(
                    icon: Broken.key,
                    title: lang.partySetPassword,
                    onTap: _promptSetPassword,
                    trailing: opts.hasPassword
                        ? NamidaIconButton(
                            icon: Broken.trash,
                            iconSize: 20.0,
                            tooltip: () => lang.partyRemovePassword,
                            onPressed: () => controller.setRoomOpts(clearPassword: true),
                          )
                        : null,
                  ),
                ],
                if (bans.isNotEmpty)
                  NamidaExpansionTile(
                    icon: Broken.profile_delete,
                    titleText: '${lang.partyBannedMembers} (${bans.length})',
                    bottomGap: NamidaExpansionTile.kNestedBottomGap,
                    children: bans
                        .map(
                          (ban) => CustomListTile(
                            icon: Broken.forbidden_2,
                            title: ban.name,
                            trailing: NamidaButton(
                              text: lang.partyUnban,
                              onTap: () => controller.unban(ban.id),
                            ),
                          ),
                        )
                        .toFixedList(),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

part of '../party_page.dart';

enum _PartyServerType {
  namida,
  thisDevice,
  custom,
  ;

  IconData toIcon() => switch (this) {
    namida => Broken.global,
    thisDevice => Broken.wifi,
    custom => Broken.driver_2,
  };

  String toText() => switch (this) {
    namida => 'Namida',
    thisDevice => lang.partyThisDevice,
    custom => lang.partyCustomServer,
  };
}

class _CreateSheet extends StatefulWidget {
  final String password;
  final String serverPassword;

  const _CreateSheet({
    this.password = '',
    this.serverPassword = '',
  });

  static void show() => _PartySheet.show(const _CreateSheet());

  @override
  State<_CreateSheet> createState() => _CreateSheetState();
}

class _CreateSheetState extends State<_CreateSheet> {
  late final _nameController = TextEditingController(text: settings.party.createName.value);
  late final _passwordController = TextEditingController(text: widget.password);
  late final _serverController = TextEditingController(text: settings.party.serverUrl.value);
  late final _serverPasswordController = TextEditingController(text: widget.serverPassword);

  late _PartyServerType _serverType = settings.party.hostOnThisDevice.value
      ? .thisDevice
      : settings.party.serverUrl.value == null
      ? .namida
      : .custom;
  bool _approval = settings.party.createApproval.value;
  bool _seedQueue = settings.party.createWithQueue.value;
  bool _isPublic = settings.party.createPublic.value;
  bool _sharePlaying = settings.party.sharePlaying.value;
  bool _isLoading = false;

  /// what the room is called when no name is typed.
  final _fallbackRoomName = SyncUtils.currentDeviceName;

  late final _namidaAccess = PartyController.createAccess(PartyController.defaultServer);

  @override
  void dispose() {
    _nameController.dispose();
    _passwordController.dispose();
    _serverController.dispose();
    _serverPasswordController.dispose();
    super.dispose();
  }

  void _onServerTypeTap(_PartyServerType type) {
    settings.party.hostOnThisDevice.save(type == .thisDevice);
    setState(() => _serverType = type);
  }

  void _onPublicChanged(bool isTrue) {
    settings.party.createPublic.save(!isTrue);
    setState(() => _isPublic = !isTrue);
  }

  void _onSharePlayingChanged(bool isTrue) {
    settings.party.sharePlaying.save(!isTrue);
    setState(() => _sharePlaying = !isTrue);
  }

  void _saveName() {
    final roomName = _nameController.text.trim().nullifyEmpty();
    settings.party.createName.save(roomName);
  }

  /// the sheet covers pages, so it closes and comes back with the typed values.
  Future<void> _openMembership() async {
    _saveName();
    final sheet = _CreateSheet(
      password: _passwordController.text,
      serverPassword: _serverPasswordController.text,
    );
    if (mounted) context.safePop();
    await const YoutubeManageSubscriptionPage().navigate();
    final isInLobby = NamidaNavigator.inst.currentRoute?.route == RouteType.PAGE_party && !PartyController.inst.isActive.value;
    if (isInLobby) _PartySheet.show(sheet);
  }

  void _onCreateError(String error) {
    if (error == PartyController.kRoomsLimitError) {
      _showOpenRoomsDialog(onRetry: _create);
      return;
    }
    final message = PartyController.fatalMessage(error);
    _showPartyError(message, errorCode: error, onManageTap: _openMembership);
  }

  Uri? _getServer() {
    if (_serverType == .namida) return PartyController.defaultServer;
    final server = Uri.tryParse(_serverController.text.trim());
    if (server == null || !server.hasScheme || server.host.isEmpty) return null;
    return server;
  }

  Future<String?> _createOnThisDevice() {
    return PartyController.inst.createLanRoom(
      roomName: _nameController.text,
      listening: settings.party.listenOnThisDevice.value,
      approval: _approval,
      isPublic: _isPublic,
      password: _passwordController.text.nullifyEmpty(),
      seedWithPlayerQueue: _seedQueue,
    );
  }

  Future<String?> _createOnServer(Uri server) {
    final serverPassword = _serverType == .custom ? _serverPasswordController.text.nullifyEmpty() : null;
    return PartyController.inst.createRoom(
      server: server,
      roomName: _nameController.text,
      listening: settings.party.listenOnThisDevice.value,
      approval: _approval,
      isPublic: _isPublic,
      password: _passwordController.text.nullifyEmpty(),
      serverPassword: serverPassword,
      seedWithPlayerQueue: _seedQueue,
    );
  }

  Future<void> _create() async {
    _saveName();
    final Future<String?> creating;
    if (_serverType == .thisDevice) {
      creating = _createOnThisDevice();
    } else {
      final server = _getServer();
      if (server == null) {
        _showPartyError(lang.partyInvalidServerUrl);
        return;
      }
      creating = _createOnServer(server);
    }
    setState(() => _isLoading = true);
    final error = await creating;
    if (error != null) _onCreateError(error);
    if (mounted) setState(() => _isLoading = false);
  }

  @override
  Widget build(BuildContext context) {
    final isPasswordShown = _approval || widget.password.isNotEmpty;
    return _PartySheet(
      icon: Broken.people,
      title: lang.partyCreate,
      bottomWidget: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8.0),
        child: _SubmitButton(
          icon: Broken.add_circle,
          text: lang.create,
          isLoading: _isLoading,
          onTap: _create,
        ),
      ),
      child: SmoothSingleChildScrollView(
        padding: _PartySheet.kContentPadding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FutureBuilder(
              future: _fallbackRoomName,
              builder: (context, snapshot) => _SheetTextField(
                controller: _nameController,
                labelText: lang.partyRoomName,
                hintText: snapshot.data ?? '',
              ),
            ),
            _ToggleCardsRow(
              cards: _PartyServerType.values
                  .map(
                    (type) => NamidaToggleCard(
                      icon: type.toIcon(),
                      title: type.toText(),
                      showTitle: true,
                      titleIconSize: 24.0,
                      titleSize: .s13,
                      active: type == _serverType,
                      onTap: () => _onServerTypeTap(type),
                    ),
                  )
                  .toFixedList(),
            ),
            switch (_serverType) {
              .namida => _MembershipTile(
                access: _namidaAccess,
                onTap: _openMembership,
              ),
              .thisDevice => _FieldPadding(
                child: NamidaText(
                  lang.partyHostOnThisDeviceSubtitle,
                  style: NText.small,
                ),
              ),
              .custom => _CustomServerFields(
                serverController: _serverController,
                passwordController: _serverPasswordController,
              ),
            },
            const SizedBox(height: 4.0),
            CustomSwitchListTile(
              icon: Broken.music_playlist,
              title: lang.partyStartWithCurrentQueue,
              value: _seedQueue,
              onChanged: (isTrue) {
                settings.party.createWithQueue.save(!isTrue);
                setState(() => _seedQueue = !isTrue);
              },
            ),
            if (_serverType == .namida)
              _NamidaAccessBuilder(
                access: _namidaAccess,
                builder: (context, access, hasMembership) => _PublicRoomOptions(
                  isPublic: _isPublic,
                  canBePublic: access == null || !access.needsMembership || hasMembership,
                  isLan: false,
                  sharePlaying: _sharePlaying,
                  onPublicChanged: _onPublicChanged,
                  onSharePlayingChanged: _onSharePlayingChanged,
                ),
              )
            else
              _PublicRoomOptions(
                isPublic: _isPublic,
                canBePublic: true,
                isLan: _serverType == .thisDevice,
                sharePlaying: _sharePlaying,
                onPublicChanged: _onPublicChanged,
                onSharePlayingChanged: _onSharePlayingChanged,
              ),
            NamidaExpansionTile(
              icon: Broken.lock_1,
              titleText: lang.partyPasswordAndApproval,
              showRail: false,
              bottomGap: NamidaExpansionTile.kNestedBottomGap,
              initiallyExpanded: isPasswordShown,
              children: [
                _SheetTextField(
                  controller: _passwordController,
                  labelText: lang.partyRoomPassword,
                  obscureText: true,
                ),
                CustomSwitchListTile(
                  icon: Broken.shield_tick,
                  title: lang.partyRequireApproval,
                  value: _approval,
                  onChanged: (isTrue) {
                    settings.party.createApproval.save(!isTrue);
                    setState(() => _approval = !isTrue);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CustomServerFields extends StatelessWidget {
  final TextEditingController serverController;
  final TextEditingController passwordController;

  const _CustomServerFields({
    required this.serverController,
    required this.passwordController,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _SheetTextField(
          controller: serverController,
          labelText: lang.partyServerUrl,
          keyboardType: TextInputType.url,
        ),
        _SheetTextField(
          controller: passwordController,
          labelText: lang.partyServerPassword,
          obscureText: true,
        ),
      ],
    );
  }
}

class _NamidaAccessBuilder extends StatelessWidget {
  final Future<PartyCreateAccess?> access;
  final Widget Function(BuildContext context, PartyCreateAccess? access, bool hasMembership) builder;

  const _NamidaAccessBuilder({
    required this.access,
    required this.builder,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: access,
      builder: (context, snapshot) => ObxO(
        rx: YoutubeAccountController.membership.userMembershipTypeGlobal,
        builder: (context, userMembershipType) {
          final hasMembership = userMembershipType != null && userMembershipType.index >= MembershipType.cutie.index;
          return builder(context, snapshot.data, hasMembership);
        },
      ),
    );
  }
}

/// only shown for servers that gate room creation, tapping it manages the membership.
class _MembershipTile extends StatelessWidget {
  final Future<PartyCreateAccess?> access;
  final VoidCallback onTap;

  const _MembershipTile({
    required this.access,
    required this.onTap,
  });

  static String _limitsText(PartyFreeRoomLimits limits) {
    final limitsText = '${lang.partyMembers}: ${limits.maxMembers}, ${lang.hours}: ${limits.lifetimeHours}';
    final upgradeText = lang.membershipFreeLimited(name: MembershipType.cutie.name);
    return '$limitsText\n$upgradeText';
  }

  @override
  Widget build(BuildContext context) {
    return _NamidaAccessBuilder(
      access: access,
      builder: (context, access, hasMembership) {
        if (access == null || !access.needsMembership) return const SizedBox();
        final freeRoomLimits = access.freeRoomLimits;
        return ObxO(
          rx: YoutubeAccountController.membership.userPatreonTier,
          builder: (context, userPatreonTier) {
            final String title;
            final String? subtitle;
            if (hasMembership) {
              title = lang.membershipManage;
              subtitle = null;
            } else if (freeRoomLimits == null) {
              title = lang.partyMembershipRequired(name: MembershipType.cutie.name);
              subtitle = lang.signingInAllowsBasicUsageSubtitle;
            } else {
              title = userPatreonTier == null ? lang.membershipSignInToPatreonAccount : lang.membershipManage;
              subtitle = _limitsText(freeRoomLimits);
            }
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 4.0),
              child: NBuilder(
                builder: (context, colors) {
                  final bgColor = Color.alphaBlend(
                    colors.cardTheme.withOpacityExt(0.3),
                    colors.secondaryContainer,
                  ).withOpacityExt(0.35);
                  return CustomListTile(
                    borderR: 12.0,
                    dense: true,
                    titleStyle: NText.small.of(context),
                    onTap: onTap,
                    title: title,
                    subtitle: subtitle,
                    icon: Broken.money_3,
                    bgColor: bgColor,
                    trailingRaw: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6.0),
                      child: MembershipCard(displayName: false),
                    ),
                  );
                },
              ),
            );
          },
        );
      },
    );
  }
}

class _PublicRoomOptions extends StatelessWidget {
  final bool isPublic;
  final bool canBePublic;
  final bool isLan;
  final bool sharePlaying;
  final void Function(bool isTrue) onPublicChanged;
  final void Function(bool isTrue) onSharePlayingChanged;

  const _PublicRoomOptions({
    required this.isPublic,
    required this.canBePublic,
    required this.isLan,
    required this.sharePlaying,
    required this.onPublicChanged,
    required this.onSharePlayingChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _PublicRoomTile(
          value: isPublic,
          canBePublic: canBePublic,
          isLan: isLan,
          onChanged: onPublicChanged,
        ),
        if (isPublic && canBePublic)
          CustomSwitchListTile(
            icon: Broken.musicnote,
            title: lang.partySharePlaying,
            subtitle: lang.partySharePlayingSubtitle,
            value: sharePlaying,
            onChanged: onSharePlayingChanged,
          ),
      ],
    );
  }
}

class _PublicRoomTile extends StatelessWidget {
  final bool value;
  final bool canBePublic;
  final bool isLan;
  final void Function(bool isTrue) onChanged;

  const _PublicRoomTile({
    required this.value,
    required this.canBePublic,
    required this.isLan,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final String subtitle;
    if (!canBePublic) {
      subtitle = lang.membershipFreeLimited(name: MembershipType.cutie.name);
    } else if (isLan) {
      subtitle = '${lang.partyPublicRoomSubtitle}\n${lang.performanceNote}';
    } else {
      subtitle = lang.partyPublicRoomSubtitle;
    }
    final warningWidget = isLan
        ? NIcon(
            Broken.danger,
            size: 18.0,
            color: NColors.defaultIcon(),
          )
        : null;
    return CustomSwitchListTile(
      icon: Broken.global,
      title: lang.partyPublicRoom,
      subtitle: subtitle,
      enabled: canBePublic,
      value: value && canBePublic,
      onChanged: onChanged,
      trailingBeforeSwitch: warningWidget,
    );
  }
}

void _showOpenRoomsDialog({required void Function() onRetry}) {
  NamidaNavigator.inst.navigateDialog(
    dialog: CustomBlurryDialog(
      icon: Broken.people,
      title: lang.partyYourOpenRooms,
      normalTitleStyle: true,
      actions: [
        NamidaButton(
          text: lang.done,
          onTap: NamidaNavigator.inst.closeDialog,
        ),
      ],
      child: _OpenRoomsList(
        onRetry: onRetry,
      ),
    ),
  );
}

class _OpenRoomsList extends StatefulWidget {
  final void Function() onRetry;

  const _OpenRoomsList({required this.onRetry});

  @override
  State<_OpenRoomsList> createState() => _OpenRoomsListState();
}

class _OpenRoomsListState extends State<_OpenRoomsList> {
  late final List<PartyRoomMemory> _rooms = PartyController.recentRooms().where((e) => e.hosted).toList();
  final _closing = <String>{};
  bool _closedAny = false;

  Future<void> _close(PartyRoomMemory room) async {
    if (_closing.contains(room.code)) return;
    setState(() => _closing.add(room.code));
    final closed = await PartyController.closeRemoteRoom(room);
    if (!closed) _showPartyError(lang.partyCloseRoomFailed);
    if (!mounted) return;
    setState(() {
      _closing.remove(room.code);
      if (closed) {
        _rooms.remove(room);
        _closedAny = true;
      }
    });
  }

  void _retry() {
    NamidaNavigator.inst.closeDialog();
    widget.onRetry();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
          child: NamidaText(
            '${lang.partyRoomsLimit}\n${lang.partyOpenRoomsOtherDevices}',
            style: NText.small,
          ),
        ),
        for (final room in _rooms)
          CustomListTile(
            icon: Broken.people,
            title: room.name.isEmpty ? PartyController.formatRoomCode(room.code) : room.name,
            subtitle: PartyController.formatRoomCode(room.code),
            trailingRaw: NamidaButton(
              text: lang.partyCloseRoom,
              isLoading: _closing.contains(room.code),
              enabled: !_closing.contains(room.code),
              onTap: () => _close(room),
            ),
          ),
        if (_closedAny)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 8.0),
            child: Row(
              children: [
                Expanded(
                  child: NamidaButton(
                    icon: Broken.refresh,
                    text: lang.partyTryAgain,
                    onTap: _retry,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

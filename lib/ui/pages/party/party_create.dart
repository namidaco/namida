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

  late final Future<bool?> _requiresMembership = PartyController.requiresMembership(PartyController.defaultServer);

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
                requiresMembership: _requiresMembership,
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
            _PublicRoomTile(
              value: _isPublic,
              isLan: _serverType == .thisDevice,
              onChanged: (isTrue) {
                settings.party.createPublic.save(!isTrue);
                setState(() => _isPublic = !isTrue);
              },
            ),
            if (_isPublic)
              CustomSwitchListTile(
                icon: Broken.musicnote,
                title: lang.partySharePlaying,
                subtitle: lang.partySharePlayingSubtitle,
                value: _sharePlaying,
                onChanged: (isTrue) {
                  settings.party.sharePlaying.save(!isTrue);
                  setState(() => _sharePlaying = !isTrue);
                },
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

/// only shown for servers that gate room creation, tapping it manages the membership.
class _MembershipTile extends StatelessWidget {
  final Future<bool?> requiresMembership;
  final VoidCallback onTap;

  const _MembershipTile({
    required this.requiresMembership,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: requiresMembership,
      builder: (context, snapshot) {
        if (snapshot.data != true) return const SizedBox();
        return ObxO(
          rx: YoutubeAccountController.membership.userMembershipTypeGlobal,
          builder: (context, userMembershipType) {
            final hasMembership = userMembershipType != null && userMembershipType.index >= MembershipType.cutie.index;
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
                    title: hasMembership ? lang.membershipManage : lang.partyMembershipRequired(name: MembershipType.cutie.name),
                    subtitle: hasMembership ? null : lang.signingInAllowsBasicUsageSubtitle,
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

class _PublicRoomTile extends StatelessWidget {
  final bool value;
  final bool isLan;
  final void Function(bool isTrue) onChanged;

  const _PublicRoomTile({
    required this.value,
    required this.isLan,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final subtitle = isLan ? '${lang.partyPublicRoomSubtitle}\n${lang.performanceNote}' : lang.partyPublicRoomSubtitle;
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
      value: value,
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

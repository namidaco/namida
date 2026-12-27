part of '../party_page.dart';

enum _BrowseState {
  loading,
  unsupported,
  unreachable,
  loaded,
  ;

  IconData toIcon() => switch (this) {
    loading || loaded => Broken.moon,
    unsupported => Broken.global_refresh,
    unreachable => Broken.danger,
  };

  String toText() => switch (this) {
    loading => lang.fetching,
    unsupported => lang.partyBrowseUnsupported,
    unreachable => lang.partyUnreachable,
    loaded => lang.partyNoPublicRooms,
  };
}

class _PartyLobby extends StatefulWidget {
  const _PartyLobby();

  @override
  State<_PartyLobby> createState() => _PartyLobbyState();
}

class _PartyLobbyState extends State<_PartyLobby> {
  static const _kMaxRecentRooms = 3;

  late List<PartyRoomMemory> _recentRooms = _getRecentRooms();
  List<PartyPublicRoom> _lanRooms = const [];
  List<PartyPublicRoom> _serverRooms = const [];
  String? _nextPageCursor;

  _BrowseState _serverState = _BrowseState.loading;
  bool _isScanningLan = true;
  bool _isLoadingMore = false;

  bool get _isLoading => _serverState == _BrowseState.loading || _isScanningLan;

  @override
  void initState() {
    super.initState();
    _refreshServer();
    _refreshLan();
  }

  static List<PartyRoomMemory> _getRecentRooms() => PartyController.recentRooms().take(_kMaxRecentRooms).toFixedList();

  void _refresh() {
    setState(() {
      _serverState = _BrowseState.loading;
      _isScanningLan = true;
      _nextPageCursor = null;
    });
    _refreshServer();
    _refreshLan();
  }

  Future<void> _refreshServer() async {
    final server = PartyController.preferredServer;
    final supported = await PartyController.supportsDirectory(server);
    final page = supported == true ? await PartyController.listRooms(server: server) : null;
    if (!mounted) return;
    final _BrowseState state;
    if (supported == false) {
      state = _BrowseState.unsupported;
    } else if (page == null) {
      state = _BrowseState.unreachable;
    } else {
      state = _BrowseState.loaded;
    }
    setState(() {
      _serverRooms = page?.rooms ?? const [];
      _nextPageCursor = page?.next;
      _serverState = state;
    });
  }

  Future<void> _refreshLan() async {
    final rooms = await PartyController.discoverLanRooms();
    if (!mounted) return;
    setState(() {
      _lanRooms = rooms;
      _isScanningLan = false;
    });
  }

  Future<void> _loadMoreRooms() async {
    final cursor = _nextPageCursor;
    setState(() => _isLoadingMore = true);
    final page = await PartyController.listRooms(server: PartyController.preferredServer, after: cursor);
    if (!mounted) return;
    setState(() {
      _isLoadingMore = false;
      final isRefreshedMeanwhile = _nextPageCursor != cursor;
      if (page == null || isRefreshedMeanwhile) return;
      // -- rooms move between pages while their members change
      final newRooms = page.rooms.where((room) => !_serverRooms.any((e) => e.code == room.code));
      _serverRooms = [..._serverRooms, ...newRooms];
      _nextPageCursor = page.next;
    });
  }

  void _hideOwner(PartyPublicRoom room) {
    if (room.ownerId.isEmpty) return;
    settings.party.toggleHiddenOwner(room.ownerId);
    final remainingServerRooms = _serverRooms.where((e) => e.ownerId != room.ownerId).toFixedList();
    final remainingLanRooms = _lanRooms.where((e) => e.ownerId != room.ownerId).toFixedList();
    setState(() {
      _serverRooms = remainingServerRooms;
      _lanRooms = remainingLanRooms;
    });
  }

  void _forget(PartyRoomMemory room) {
    PartyController.forgetRoom(room);
    setState(() => _recentRooms = _getRecentRooms());
  }

  bool _isNotRecent(PartyPublicRoom room) => !_recentRooms.any((e) => e.code == room.code);

  @override
  Widget build(BuildContext context) {
    final double horizontalMargin = Dimensions.inst.getSettingsHorizontalMargin(context);
    return SuperSmoothListView(
      padding: kBottomPaddingInsets.add(EdgeInsets.symmetric(horizontal: horizontalMargin)).add(EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom)),
      children: [
        const _StartCard(),
        SettingsCard(
          icon: Broken.global,
          title: lang.partyRooms,
          subtitle: null,
          trailing: NamidaIconButton(
            icon: Broken.refresh,
            tooltip: () => lang.refresh,
            onPressed: _isLoading ? null : _refresh,
          ),
          child: _RoomsList(
            recentRooms: _recentRooms,
            publicRooms: _lanRooms.followedBy(_serverRooms).where(_isNotRecent).toFixedList(),
            state: _isLoading ? _BrowseState.loading : _serverState,
            onHideOwner: _hideOwner,
            onForget: _forget,
            onShowMore: _nextPageCursor == null ? null : _loadMoreRooms,
            isLoadingMore: _isLoadingMore,
          ),
        ),
      ],
    );
  }
}

class _StartCard extends StatelessWidget {
  const _StartCard();

  Future<void> _onNameTap() async {
    final fallbackName = await SyncUtils.fallbackDeviceName;
    final name = await _promptPartyText(
      title: lang.partyDisplayName,
      hintText: fallbackName,
      icon: Broken.user,
      initialText: settings.sync.customDeviceName.value,
    );
    if (name == null) return;
    final customName = name.trim().nullifyEmpty();
    settings.sync.customDeviceName.save(customName);
  }

  @override
  Widget build(BuildContext context) {
    return SettingsCard(
      icon: Broken.people,
      title: lang.partyListeningParty,
      subtitle: lang.partyListeningPartySubtitle,
      trailing: NamidaIconButton(
        icon: Broken.shield_tick,
        tooltip: () => lang.partyPrivacy,
        onPressed: _showPartyPrivacyNote,
      ),
      child: Column(
        children: [
          const SizedBox(height: 4.0),
          ObxO(
            rx: settings.sync.customDeviceName,
            builder: (context, _) => FutureBuilder(
              future: SyncUtils.currentDeviceName,
              builder: (context, snapshot) => _PartyInfoRow(
                icon: Broken.user,
                title: snapshot.data ?? '',
                titleStyle: NText.medium.of(context),
                onTap: _onNameTap,
                actions: [
                  _PartyAction(
                    icon: Broken.edit_2,
                    tooltip: () => lang.partyDisplayName,
                    onTap: _onNameTap,
                  ),
                  ObxO(
                    rx: settings.party.listenOnThisDevice,
                    builder: (context, isListening) => _ListeningAction(
                      isListening: isListening,
                      onChanged: settings.party.listenOnThisDevice.save,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4.0),
          const _JoinRow(),
          const SizedBox(height: 4.0),
          _SubmitButton(
            icon: Broken.add_circle,
            text: lang.partyCreate,
            isLoading: false,
            onTap: _CreateSheet.show,
          ),
          const _PartyHistoryTile(),
        ],
      ),
    );
  }
}

class _JoinRow extends StatefulWidget {
  const _JoinRow();

  @override
  State<_JoinRow> createState() => _JoinRowState();
}

class _JoinRowState extends State<_JoinRow> {
  final _inviteController = TextEditingController();

  @override
  void dispose() {
    _inviteController.dispose();
    super.dispose();
  }

  void _join() => _PartyJoiner.joinInvite(_inviteController.text);

  @override
  Widget build(BuildContext context) {
    return _FieldPadding(
      child: Row(
        spacing: 8.0,
        children: [
          Expanded(
            child: CustomTagTextField(
              controller: _inviteController,
              hintText: lang.partyInviteLinkOrCode,
              labelText: '',
              maxLines: 1,
              onFieldSubmitted: (_) => _join(),
            ),
          ),
          NamidaButton(
            minHeight: _SubmitButton.kMinHeight,
            borderRadius: 16.0,
            icon: Broken.login_1,
            text: lang.join,
            onTap: _join,
          ),
        ],
      ),
    );
  }
}

class _FieldPadding extends StatelessWidget {
  final Widget child;

  const _FieldPadding({required this.child});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 4.0),
      child: child,
    );
  }
}

class _SubmitButton extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool isLoading;
  final void Function() onTap;

  const _SubmitButton({
    required this.icon,
    required this.text,
    required this.isLoading,
    required this.onTap,
  });

  /// same as the text fields next to it.
  static const kMinHeight = 48.0;

  @override
  Widget build(BuildContext context) {
    return _FieldPadding(
      child: SizedBox(
        width: double.infinity,
        child: NamidaButton(
          icon: icon,
          minHeight: kMinHeight,
          borderRadius: 16.0,
          text: text,
          enabled: !isLoading,
          isLoading: isLoading,
          onTap: onTap,
        ),
      ),
    );
  }
}

/// what played in the party we just left.
class _PartyHistoryTile extends StatelessWidget {
  const _PartyHistoryTile();

  static String _getDefaultPlaylistName() {
    final roomName = PartyController.inst.playedRoomName;
    final base = roomName.isEmpty ? lang.partyListeningParty : roomName;
    return '$base - ${DateTime.now().millisecondsSinceEpoch.dateFormattedOriginal}';
  }

  Future<void> _save(String name) async {
    final count = await PartyController.inst.saveHistoryAsPlaylist(name);
    snackyy(
      icon: Broken.music_playlist,
      title: lang.partySaveAsPlaylist,
      message: lang.partySavedToPlaylist(count: count, name: name),
    );
  }

  void _promptSave() {
    final textController = TextEditingController(text: _getDefaultPlaylistName());
    NamidaNavigator.inst.navigateDialog(
      onDisposing: textController.dispose,
      dialog: CustomBlurryDialog(
        title: lang.partySaveAsPlaylist,
        actions: [
          const CancelButton(),
          NamidaButton(
            text: lang.save,
            onTap: () {
              final name = textController.text.trim();
              if (name.isEmpty) return;
              NamidaNavigator.inst.closeDialog();
              _save(name);
            },
          ),
        ],
        child: CustomTagTextField(
          controller: textController,
          hintText: lang.name,
          labelText: '',
          icon: Broken.music_playlist,
          maxLines: 1,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entriesCount = PartyController.inst.playedHistory.length;
    if (entriesCount == 0) return const SizedBox();
    final roomName = PartyController.inst.playedRoomName;
    final countText = entriesCount.displayTrackKeyword;
    return CustomListTile(
      icon: Broken.clock,
      title: lang.partyHistory,
      subtitle: roomName.isEmpty ? countText : '$roomName  •  $countText',
      onTap: _promptSave,
      trailing: NamidaButton(
        icon: Broken.music_playlist,
        text: lang.save,
        onTap: _promptSave,
      ),
    );
  }
}

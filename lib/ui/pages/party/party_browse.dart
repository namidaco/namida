part of '../party_page.dart';

class _RoomsList extends StatelessWidget {
  final List<PartyRoomMemory> recentRooms;
  final List<PartyPublicRoom> publicRooms;
  final _BrowseState state;
  final void Function(PartyPublicRoom room) onHideOwner;
  final void Function(PartyRoomMemory room) onForget;

  /// null when there are no more rooms.
  final VoidCallback? onShowMore;
  final bool isLoadingMore;

  const _RoomsList({
    required this.recentRooms,
    required this.publicRooms,
    required this.state,
    required this.onHideOwner,
    required this.onForget,
    required this.onShowMore,
    required this.isLoadingMore,
  });

  @override
  Widget build(BuildContext context) {
    final onShowMore = this.onShowMore;
    return Column(
      children: [
        ...recentRooms.map(
          (room) => _RejoinTile(
            room: room,
            onForget: () => onForget(room),
          ),
        ),
        ...publicRooms.map(
          (room) => _RoomTile(
            room: room,
            onHideOwner: () => onHideOwner(room),
          ),
        ),
        if (publicRooms.isEmpty) _BrowseInfo(state: state),
        if (onShowMore != null)
          _SubmitButton(
            icon: Broken.arrow_down_2,
            text: lang.showMore,
            isLoading: isLoadingMore,
            onTap: onShowMore,
          ),
      ],
    );
  }
}

class _BrowseInfo extends StatelessWidget {
  final _BrowseState state;

  const _BrowseInfo({required this.state});

  static const _kIconSize = 28.0;

  @override
  Widget build(BuildContext context) {
    const color = NColors(.onSurface, opacity: 0.5);
    final iconWidget = state == _BrowseState.loading
        ? NBuilder(
            builder: (context, colors) => ThreeArchedCircle(
              color: colors.primary.withOpacityExt(0.5),
              size: _kIconSize,
            ),
          )
        : NIcon(
            state.toIcon(),
            size: _kIconSize,
            color: color,
          );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 24.0),
      child: Column(
        children: [
          iconWidget,
          const SizedBox(height: 8.0),
          NamidaText(
            state.toText(),
            style: NText.small,
            color: color,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _RoomTile extends StatelessWidget {
  final PartyPublicRoom room;
  final void Function() onHideOwner;

  const _RoomTile({
    required this.room,
    required this.onHideOwner,
  });

  @override
  Widget build(BuildContext context) {
    final title = room.title;
    final artist = room.artist;
    final nowPlaying = title == null || title.isEmpty ? null : (artist == null || artist.isEmpty ? title : '$title • $artist');
    final isSameVersion = room.isSameVersion;
    final icon = room.hasPassword
        ? Broken.lock_1
        : room.isLocal
        ? Broken.wifi
        : Broken.people;
    return CustomListTile(
      icon: icon,
      title: room.name,
      subtitle: isSameVersion ? nowPlaying : lang.versionMismatchMakeSureBothAppsAreOnTheSameVersion,
      enabled: isSameVersion,
      onTap: room.isFull ? null : () => _PartyJoiner.joinPublicRoom(room),
      trailingRaw: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          NamidaText(
            room.maxMembers > 0 ? '${room.members}/${room.maxMembers}' : '${room.members}',
            style: NText.small,
          ),
          NamidaIconButton(
            icon: Broken.eye_slash,
            iconSize: 18.0,
            tooltip: () => lang.partyHideOwner,
            onPressed: onHideOwner,
          ),
        ],
      ),
    );
  }
}

class _RejoinTile extends StatelessWidget {
  final PartyRoomMemory room;
  final void Function() onForget;

  const _RejoinTile({
    required this.room,
    required this.onForget,
  });

  @override
  Widget build(BuildContext context) {
    final hasName = room.name.isNotEmpty;
    final codeText = PartyController.formatRoomCode(room.code);
    return CustomListTile(
      icon: room.hosted ? Broken.crown_1 : Broken.refresh_left_square,
      passedColor: room.hosted ? Colors.orange : null,
      title: hasName ? room.name : codeText,
      subtitle: hasName ? codeText : null,
      onTap: () => _PartyJoiner.rejoin(room),
      trailingRaw: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          NamidaText(
            TimeAgoController.dateMSSEFromNow(room.atMS, long: false),
            style: NText.small,
          ),
          NamidaIconButton(
            icon: Broken.close_circle,
            iconSize: 18.0,
            tooltip: () => lang.remove,
            onPressed: onForget,
          ),
        ],
      ),
    );
  }
}

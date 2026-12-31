part of '../party_page.dart';

class _PartyQueueSection extends StatefulWidget {
  const _PartyQueueSection();

  @override
  State<_PartyQueueSection> createState() => _PartyQueueSectionState();
}

class _PartyQueueSectionState extends State<_PartyQueueSection> {
  final _currentId = 0.obs;
  double _itemExtent = 0.0;
  ScrollController? _scrollController;

  @override
  void initState() {
    super.initState();
    _onAnchorChanged();
    PartyController.inst.anchorTick.addListener(_onAnchorChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _itemExtent = _QueueEntryTile.getExtent(context);
    final currentIndex = PartyController.inst.state.currentIndex.withMinimum(0);
    _scrollController ??= ScrollController(initialScrollOffset: currentIndex * _itemExtent);
  }

  @override
  void dispose() {
    PartyController.inst.anchorTick.removeListener(_onAnchorChanged);
    _currentId.close();
    _scrollController?.dispose();
    super.dispose();
  }

  void _onAnchorChanged() => _currentId.value = PartyController.inst.state.anchor.entryId;

  @override
  Widget build(BuildContext context) {
    final controller = PartyController.inst;
    return _MyPermissionsBuilder(
      builder: (context, me) => ObxO(
        rx: controller.queueTick,
        builder: (context, _) {
          final state = controller.state;
          final entries = state.entries;
          if (entries.isEmpty) {
            return Center(
              child: NamidaText(
                lang.partyQueueEmpty,
                style: NText.medium,
              ),
            );
          }
          final canControl = me != null && state.canControl(me);
          final binder = controller.binder;
          return NamidaScrollbar(
            controller: _scrollController,
            child: SuperSmoothListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.symmetric(vertical: 8.0),
              itemExtent: _itemExtent,
              itemCount: entries.length,
              itemBuilder: (context, index) {
                final entry = entries[index];
                return _QueueEntryTile(
                  key: ValueKey(entry.id),
                  entry: entry,
                  currentId: _currentId,
                  addedBy: state.memberNames[entry.by],
                  playable: binder?.playableOf(entry),
                  isResolved: binder?.isBound == true,
                  canControl: canControl,
                  canRemove: me != null && state.canEditEntry(me, entry),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _MyPermissionsBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, PartyMember? me) builder;

  const _MyPermissionsBuilder({required this.builder});

  @override
  Widget build(BuildContext context) {
    final controller = PartyController.inst;
    return ObxO(
      rx: controller.infoTick,
      builder: (context, _) => ObxO(
        rx: controller.membersTick,
        builder: (context, _) => builder(context, controller.me),
      ),
    );
  }
}

/// empty when nothing in the queue is from them.
List<NamidaPopupItem> _removeAddedByItems(int memberN) {
  final controller = PartyController.inst;
  final state = controller.state;
  final count = state.countAddedBy(memberN);
  if (count == 0) return const [];
  final name = state.memberNames[memberN];
  final countText = count.displayTrackKeyword;
  final description = name == null ? countText : '${lang.partyAddedBy(name: name)} ($countText)';
  return [
    NamidaPopupItem(
      icon: Broken.trash,
      title: lang.remove,
      subtitle: description,
      onTap: () => NamidaNavigator.inst.navigateDialog(
        dialog: CustomBlurryDialog(
          isWarning: true,
          normalTitleStyle: true,
          bodyText: '${lang.remove}: $description?',
          actions: [
            const CancelButton(),
            NamidaButton(
              text: lang.remove.toUpperCase(),
              onTap: () {
                NamidaNavigator.inst.closeDialog();
                controller.binder?.removeAddedBy(memberN);
              },
            ),
          ],
        ),
      ),
    ),
  ];
}

class _QueueEntryTile extends StatelessWidget {
  final PartyEntry entry;
  final RxBase<int> currentId;
  final String? addedBy;

  /// what plays here for this entry, null when this device has nothing for it.
  final Playable? playable;
  final bool isResolved;
  final bool canControl;
  final bool canRemove;

  const _QueueEntryTile({
    super.key,
    required this.entry,
    required this.currentId,
    required this.addedBy,
    required this.playable,
    required this.isResolved,
    required this.canControl,
    required this.canRemove,
  });

  static const _kTextLinesHeight = 52.0;
  static const _kVerticalInsets = 20.0;

  static double getExtent(BuildContext context) => MediaQuery.textScalerOf(context).scale(_kTextLinesHeight) + _kVerticalInsets;

  @override
  Widget build(BuildContext context) {
    final artist = entry.artist;
    final isUnavailable = isResolved && playable == null;
    final isApproximate = entry.fallbackApproximate;
    final thumbnailSize = getExtent(context) - _kVerticalInsets;
    final content = Row(
      children: [
        _EntryThumbnail(
          playable: playable,
          size: thumbnailSize,
        ),
        const SizedBox(width: 12.0),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NamidaText(
                entry.title,
                style: NText.medium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (artist.isNotEmpty)
                NamidaText(
                  artist,
                  style: NText.small,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              if (addedBy != null || isUnavailable || isApproximate)
                _EntryInfoLine(
                  addedBy: addedBy,
                  isUnavailable: isUnavailable,
                  isApproximate: isApproximate,
                ),
            ],
          ),
        ),
        const SizedBox(width: 8.0),
        if (isUnavailable && canControl)
          ObxO(
            rx: currentId,
            builder: (context, currentId) => currentId == entry.id ? const _UnavailableEntryPlayButton() : const SizedBox(),
          ),
        NamidaText(
          entry.durationMS.milliSecondsLabel,
          style: NText.small,
        ),
        if (canRemove)
          NamidaIconButton(
            icon: Broken.close_circle,
            iconSize: 20.0,
            tooltip: () => lang.remove,
            onPressed: () => PartyController.inst.sendCommand(PartyMsg.remove([entry.id])),
          )
        else
          const SizedBox(width: 12.0),
      ],
    );
    final tile = ObxO(
      rx: currentId,
      builder: (context, currentId) => NamidaInkWell(
        animationDurationMS: 200,
        borderRadius: 14.0,
        margin: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 3.0),
        padding: const EdgeInsets.only(left: 7.0),
        bgColor: currentId == entry.id ? NColors.secondaryContainer : const NColors(.card, opacity: 0.4),
        onTap: canControl ? () => PartyController.inst.sendCommand(PartyMsg.skip(entry.id)) : null,
        child: content,
      ),
    );
    if (!canRemove) return tile;
    return NamidaPopupWrapper(
      openOnTap: false,
      childrenDefault: () => _removeAddedByItems(entry.by),
      child: tile,
    );
  }
}

class _EntryThumbnail extends StatelessWidget {
  final Playable? playable;
  final double size;

  const _EntryThumbnail({
    required this.playable,
    required this.size,
  });

  static const _kBorderRadius = 9.0;

  @override
  Widget build(BuildContext context) {
    final playable = this.playable;
    if (playable is YoutubeID) {
      return YoutubeThumbnail(
        key: ValueKey(playable.id),
        videoId: playable.id,
        width: size,
        height: size,
        borderRadius: _kBorderRadius,
        isImportantInCache: false,
        type: ThumbnailType.video,
      );
    }
    final track = playable is Selectable ? playable.track : null;
    return ArtworkWidget(
      key: ValueKey(track),
      track: track,
      path: track?.pathToImage,
      thumbnailSize: size,
      forceSquared: true,
      borderRadius: _kBorderRadius,
      forceDummyArtwork: track == null,
    );
  }
}

class _EntryInfoLine extends StatelessWidget {
  final String? addedBy;
  final bool isUnavailable;
  final bool isApproximate;

  const _EntryInfoLine({
    required this.addedBy,
    required this.isUnavailable,
    required this.isApproximate,
  });

  @override
  Widget build(BuildContext context) {
    final addedBy = this.addedBy;
    return Text.rich(
      TextSpan(
        children: [
          if (isApproximate)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: NamidaTooltip(
                message: () => lang.partyApproximateMatch,
                child: const Padding(
                  padding: EdgeInsets.only(right: 4.0),
                  child: Icon(
                    Broken.info_circle,
                    size: 12.0,
                    color: Colors.orange,
                  ),
                ),
              ),
            ),
          if (addedBy != null) TextSpan(text: lang.partyAddedBy(name: addedBy)),
          if (isUnavailable)
            TextSpan(
              text: addedBy == null ? lang.partyUnavailableHere : '  •  ${lang.partyUnavailableHere}',
              style: const TextStyle(color: Colors.orange),
            ),
        ],
      ),
      style: NText.small.of(context).copyWith(fontSize: 11.0),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// the miniplayer can't show a track this device doesn't have, so the party is controlled from here meanwhile.
class _UnavailableEntryPlayButton extends StatelessWidget {
  const _UnavailableEntryPlayButton();

  @override
  Widget build(BuildContext context) {
    final controller = PartyController.inst;
    return ObxO(
      rx: controller.anchorTick,
      builder: (context, _) {
        final isPlaying = controller.state.anchor.playing;
        final command = isPlaying ? const PartyMsg.pause() : const PartyMsg.play();
        return NamidaIconButton(
          icon: isPlaying ? Broken.pause : Broken.play,
          iconSize: 22.0,
          tooltip: () => isPlaying ? lang.pause : lang.play,
          onPressed: () => controller.sendCommand(command),
        );
      },
    );
  }
}

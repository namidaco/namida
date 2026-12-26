part of 'memory_map_page.dart';

class _GroupsView extends StatefulWidget {
  final _MemoryData data;
  final MemoryGroups groups;
  final ValueNotifier<_MemorySelection?> selection;

  const _GroupsView({
    super.key,
    required this.data,
    required this.groups,
    required this.selection,
  });

  @override
  State<_GroupsView> createState() => _GroupsViewState();
}

class _GroupsViewState extends State<_GroupsView> with SingleTickerProviderStateMixin {
  static const kHeaderHeight = 52.0;
  static const _kSongsEnterScale = 0.32;
  static const _kSongsExitScale = 0.28;
  static const _kTitlesEnterScale = 0.65;
  static const _kTitlesExitScale = 0.55;
  static const _kMaxSongs = 550;
  static const _kMaxSongsExit = 700;
  static const _kSongFocusScale = 0.9;
  static const _kMaxScale = 2.2;
  static const _kFittedTolerance = 1.1;
  static const _kSettleDelay = Duration(milliseconds: 100);

  /// covers are zoomed in a little before they turn into songs.
  static const _kCoversSharpness = 1.5;
  static const _kSongsSharpness = 1.15;
  static const _kPreloadedExtent = 64;

  late final _songOfItem = {for (int i = 0; i < widget.groups.items.length; i++) widget.groups.items[i]: i};
  late final _selectedSong = ValueNotifier<int>(_findSelectedSong());

  late final _flyController = AnimationController(vsync: this, duration: const Duration(milliseconds: 550))..addListener(_onFlyTick);
  Offset _flyFromCenter = Offset.zero;
  Offset _flyToCenter = Offset.zero;
  double _flyFromScale = 1.0;
  double _flyToScale = 1.0;

  TransformationController? _controller;
  Size _viewport = Size.zero;
  double _fitScale = 1.0;
  late final _paintedScale = ValueNotifier<double>(1.0);

  final _showsSongs = ValueNotifier<bool>(false);

  /// the ones that show their songs, all groups show their cover when empty.
  final _songsGroups = ValueNotifier<List<int>>(const []);
  final _titlesGroups = ValueNotifier<List<int>>(const []);

  late final _images = _SongsImages(source: widget.data.source, itemOf: _itemOf);
  Timer? _settleTimer;

  late final _world = _GroupsWorld(
    data: widget.data,
    groups: widget.groups,
    images: _images,
    songsGroups: _songsGroups,
    titlesGroups: _titlesGroups,
    selectedSong: _selectedSong,
    scale: _paintedScale,
  );

  final _menuAnchorKey = GlobalKey();
  Offset _menuPosition = Offset.zero;
  Color? _menuColor;

  @override
  void initState() {
    super.initState();
    widget.selection.addListener(_onSelectionChanged);
    final isSelectionInGroups = _selectedSong.value != -1;
    if (isSelectionInGroups || widget.selection.value == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.selection.value = null;
    });
  }

  @override
  void dispose() {
    widget.selection.removeListener(_onSelectionChanged);
    _settleTimer?.cancel();
    _flyController.dispose();
    _controller?.dispose();
    _paintedScale.dispose();
    _showsSongs.dispose();
    _songsGroups.dispose();
    _titlesGroups.dispose();
    _images.dispose();
    _selectedSong.dispose();
    super.dispose();
  }

  int _findSelectedSong() {
    final selectedItem = widget.selection.value?.item;
    return selectedItem == null ? -1 : _songOfItem[selectedItem.index] ?? -1;
  }

  MemoryItem _itemOf(int song) => widget.data.itemOf(widget.groups.items[song]);

  void _onSelectionChanged() => _selectedSong.value = _findSelectedSong();

  void _selectSong(int song) => widget.selection.value = (item: _itemOf(song), month: null);

  void _selectAndFlyTo(int song) {
    _selectSong(song);
    _flyTo(_centerOf(song), math.max(_scaleOf(_controller!.value), _kSongFocusScale));
  }

  void _playFrom(int song) {
    final groups = widget.groups;
    final linkedSongs = groups.links.songsOf(song).toSet();
    final groupSongs = groups.groups[groups.groupOf[song]].songs;
    final otherSongs = groupSongs.where((e) => e != song && !linkedSongs.contains(e));
    final songs = [song, ...linkedSongs, ...otherSongs];
    widget.data.source.play(0, songs.map((e) => groups.items[e]));
  }

  /// false when everything is already shown.
  bool zoomOut() {
    final controller = _controller;
    if (controller == null || _scaleOf(controller.value) <= _fitScale * _kFittedTolerance) return false;
    fitAll();
    return true;
  }

  Offset _centerOf(int song) => Offset(widget.groups.xs[song], widget.groups.ys[song]);

  static double _scaleOf(Matrix4 matrix) => matrix.getMaxScaleOnAxis();

  Matrix4 _matrixCentering(Offset world, double scale) {
    final viewportCenter = _freeAreaCenter;
    return Matrix4.identity()
      ..translateByDouble(viewportCenter.dx - world.dx * scale, viewportCenter.dy - world.dy * scale, 0.0, 1.0)
      ..scaleByDouble(scale, scale, scale, 1.0);
  }

  Offset _toWorld(Offset local) => _controller!.toScene(local);

  TransformationController _createController() {
    final selectedSong = _selectedSong.value;
    final matrix = selectedSong == -1 ? _matrixCentering(_worldCenter, _fitScale) : _matrixCentering(_centerOf(selectedSong), _kSongFocusScale);
    _paintedScale.value = _scaleOf(matrix);
    final controller = _controller = TransformationController(matrix);
    _updateShownGroups();
    _preloadImages();
    _settleTimer = Timer(_kSettleDelay, _onSettled);
    return controller..addListener(_onTransform);
  }

  void _preloadImages() {
    final groups = widget.groups;
    final coversExtentPerRadius = _fitScale * 2 * context.pixelRatio * _kCoversSharpness;
    final coversExtents = <int, int>{};
    groups.visitShownSongs(const [], (song, _, _, radius) {
      final extent = (radius * coversExtentPerRadius).ceil();
      coversExtents[song] = math.max(extent, _kPreloadedExtent);
    });
    _images.preload(coversExtents, canFetchMissing: true);
    final otherExtents = {
      for (int song = 0; song < groups.items.length; song++)
        if (!coversExtents.containsKey(song)) song: _kPreloadedExtent,
    };
    _images.preload(otherExtents, canFetchMissing: false);
  }

  /// between the years and the panel.
  Offset get _freeAreaCenter => _viewport.center(const Offset(0.0, (kHeaderHeight - _SelectionPanel.kHeight) / 2));

  Offset get _worldCenter => Offset(widget.groups.width / 2, widget.groups.height / 2);

  /// lines keep their width on screen, repainting them only once the zoom changed visibly.
  void _onTransform() {
    final scale = _scaleOf(_controller!.value);
    if ((scale / _paintedScale.value - 1.0).abs() > 0.06) _paintedScale.value = scale;
    _updateShownGroups();
    _settleTimer?.cancel();
    _settleTimer = Timer(_kSettleDelay, _onSettled);
  }

  /// building texts while zooming drops frames.
  void _onSettled() {
    final scale = _scaleOf(_controller!.value);
    if (scale >= _kTitlesEnterScale) _titlesGroups.value = _songsGroups.value;
    _loadImagesIn(_computeShownRect(), scale, _songsGroups.value);
  }

  void _loadImagesIn(Rect shownRect, double scale, List<int> songsGroups) {
    final extentPerRadius = scale * 2 * context.pixelRatio * _kSongsSharpness;
    final loadedRect = shownRect.inflate(shownRect.shortestSide * 0.2);
    final extents = <int, int>{};
    widget.groups.visitShownSongs(songsGroups, (song, x, y, radius) {
      final songRect = Rect.fromCircle(center: Offset(x, y), radius: radius);
      if (songRect.overlaps(loadedRect)) extents[song] = (radius * extentPerRadius).ceil();
    });
    _images.show(extents);
  }

  Rect _computeShownRect() => Rect.fromPoints(_toWorld(Offset.zero), _toWorld(_viewport.bottomRight(Offset.zero)));

  void _flyTo(Offset world, double scale) {
    final reachedRect = Rect.fromCenter(center: world, width: _viewport.width / scale, height: _viewport.height / scale);
    _loadImagesIn(reachedRect, scale, _findSongsGroups(reachedRect, scale));
    _flyFromCenter = _toWorld(_freeAreaCenter);
    _flyFromScale = _scaleOf(_controller!.value);
    _flyToCenter = world;
    _flyToScale = scale;
    _flyController.forward(from: 0.0);
  }

  void _onFlyTick() {
    final t = Curves.easeInOutCubic.transform(_flyController.value);
    final center = Offset.lerp(_flyFromCenter, _flyToCenter, t)!;
    final scale = _flyFromScale * math.pow(_flyToScale / _flyFromScale, t);
    _controller?.value = _matrixCentering(center, scale);
  }

  void fitAll() => _flyTo(_worldCenter, _fitScale);

  int _groupAt(Offset localPosition) {
    final world = _toWorld(localPosition);
    return widget.groups.groups.indexWhere((e) => (Offset(e.x, e.y) - world).distance <= e.radius);
  }

  /// -1 when no song is there.
  int _songAt(Offset localPosition) {
    if (!_showsSongs.value) return -1;
    final groupIndex = _groupAt(localPosition);
    if (groupIndex == -1) return -1;
    final world = _toWorld(localPosition);
    final songs = widget.groups.groups[groupIndex].songs;
    return songs.firstWhere((song) => (_centerOf(song) - world).distance <= widget.groups.radii[song], orElse: () => -1);
  }

  void _onTapUp(TapUpDetails details) {
    final song = _songAt(details.localPosition);
    if (song != -1) {
      _selectSong(song);
      return;
    }
    final tappedGroup = _groupAt(details.localPosition);
    if (_showsSongs.value || tappedGroup == -1) {
      widget.selection.value = null;
      return;
    }
    _openGroup(tappedGroup);
  }

  void _openGroup(int index) {
    final group = widget.groups.groups[index];
    final fittingScale = _viewport.shortestSide / (group.radius * 2.2);
    _flyTo(Offset(group.x, group.y), fittingScale.clamp(_kSongsEnterScale * 1.1, _kMaxScale));
  }

  void _onLongPressStart(LongPressStartDetails details) {
    if (_groupAt(details.localPosition) == -1) return;
    Feedback.forLongPress(context);
    _openMenuAt(details.localPosition);
  }

  void _openMenuAt(Offset localPosition) {
    final song = _songAt(localPosition);
    if (song != -1) {
      _afterMenuMoved(localPosition, (position) => widget.data.source.openMenu(position, _itemOf(song)));
      return;
    }
    final group = _groupAt(localPosition);
    if (group != -1) _openGroupMenu(group, localPosition);
  }

  void _openGroupMenu(int index, Offset localPosition) {
    final groups = widget.groups;
    final items = groups.groups[index].songs.map((e) => groups.items[e]);
    _afterMenuMoved(localPosition, (position) => widget.data.source.openGroupMenu(position, items), color: _GroupLabel.colorOf(index));
  }

  void _afterMenuMoved(Offset localPosition, void Function(BuildContext position) openMenu, {Color? color}) {
    setState(() {
      _menuPosition = localPosition;
      _menuColor = color;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final anchorContext = _menuAnchorKey.currentContext;
      if (mounted && anchorContext != null) openMenu(anchorContext);
    });
  }

  void _onLabelTap(int index) {
    final group = widget.groups.groups[index];
    final labelPosition = MatrixUtils.transformPoint(_controller!.value, Offset(group.x, group.y - group.radius));
    final shownRect = Offset.zero & _viewport;
    final shownPosition = Offset(labelPosition.dx.clamp(shownRect.left, shownRect.right), labelPosition.dy.clamp(shownRect.top, shownRect.bottom));
    _openGroupMenu(index, shownPosition);
  }

  void _updateShownGroups() {
    final scale = _scaleOf(_controller!.value);
    final songsGroups = _findSongsGroups(_computeShownRect(), scale);
    if (songsGroups.isEmpty || scale < _kTitlesExitScale) _titlesGroups.value = const [];
    if (listEquals(songsGroups, _songsGroups.value)) return;
    _songsGroups.value = songsGroups;
    _showsSongs.value = songsGroups.isNotEmpty;
  }

  List<int> _findSongsGroups(Rect shownRect, double scale) {
    final showedSongs = _showsSongs.value;
    if (scale < (showedSongs ? _kSongsExitScale : _kSongsEnterScale)) return const [];
    final groups = widget.groups.groups;
    final songsGroups = <int>[];
    int songsCount = 0;
    for (int i = 0; i < groups.length; i++) {
      final group = groups[i];
      final groupRect = Rect.fromCircle(center: Offset(group.x, group.y), radius: group.radius);
      if (!groupRect.overlaps(shownRect)) continue;
      songsGroups.add(i);
      songsCount += group.songs.length;
    }
    return songsCount > (showedSongs ? _kMaxSongsExit : _kMaxSongs) ? const [] : songsGroups;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final viewport = _viewport = constraints.biggest;
              _fitScale = math.min(viewport.width / widget.groups.width, (viewport.height - kHeaderHeight - _SelectionPanel.kHeight) / widget.groups.height);
              final controller = _controller ??= _createController();
              final minScale = _fitScale * 0.8;
              return GestureDetector(
                onTapUp: _onTapUp,
                onLongPressStart: _onLongPressStart,
                onSecondaryTapUp: (details) => _openMenuAt(details.localPosition),
                child: InteractiveViewer.builder(
                  transformationController: controller,
                  minScale: minScale,
                  maxScale: _kMaxScale,
                  boundaryMargin: EdgeInsets.all(viewport.longestSide / minScale),
                  onInteractionStart: (_) => _flyController.stop(),
                  builder: (context, _) => _world,
                ),
              );
            },
          ),
        ),
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, constraints) => ValueListenableBuilder(
              valueListenable: _showsSongs,
              builder: (context, showsSongs, labelsWidget) => IgnorePointer(
                ignoring: !showsSongs,
                child: labelsWidget,
              ),
              child: _GroupsLabels(
                data: widget.data,
                groups: widget.groups,
                controller: _controller!,
                selectedSong: _selectedSong,
                areLabelsExpanded: _showsSongs,
                onTap: _onLabelTap,
              ),
            ),
          ),
        ),
        Positioned(
          left: _menuPosition.dx,
          top: _menuPosition.dy,
          child: _MenuAnchor(
            anchorKey: _menuAnchorKey,
            color: _menuColor,
          ),
        ),
        Obx(
          (context) => Positioned(
            left: 0.0,
            right: 0.0,
            bottom: 0.0,
            child: _SelectionPanel(
              data: widget.data,
              selection: widget.selection,
              bottomPadding: Dimensions.inst.globalBottomPaddingEffectiveR - 6.0,
              fabPadding: Dimensions.inst.globalBottomPaddingFABR,
              toListensText: (selection) {
                final song = _songOfItem[selection.item.index];
                return song == null ? '' : lang.countListens(count: widget.groups.listens[song]);
              },
              onPlay: (selection) {
                final song = _songOfItem[selection.item.index];
                if (song != null) _playFrom(song);
              },
              contentBuilder: (selection, rightPadding) {
                final song = _songOfItem[selection.item.index];
                return song == null
                    ? const SizedBox()
                    : _LinkedSongs(
                        key: ValueKey(song),
                        data: widget.data,
                        groups: widget.groups,
                        song: song,
                        rightPadding: rightPadding,
                        onSongTap: _selectAndFlyTo,
                      );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _MenuAnchor extends StatelessWidget {
  final GlobalKey anchorKey;

  /// menus opened from here follow the app color when null.
  final Color? color;

  const _MenuAnchor({required this.anchorKey, required this.color});

  @override
  Widget build(BuildContext context) {
    final anchorWidget = SizedBox.square(
      key: anchorKey,
      dimension: 1.0,
    );
    final color = this.color;
    if (color == null) return anchorWidget;
    return NamidaColorScope(
      key: ValueKey(color),
      color: color,
      child: NTheme(
        data: AppThemes.inst.getAppTheme(color, !context.isDarkMode),
        child: anchorWidget,
      ),
    );
  }
}

class _GroupsWorld extends StatelessWidget {
  final _MemoryData data;
  final MemoryGroups groups;
  final _SongsImages images;
  final ValueListenable<List<int>> songsGroups;
  final ValueListenable<List<int>> titlesGroups;
  final ValueListenable<int> selectedSong;
  final ValueListenable<double> scale;

  const _GroupsWorld({
    required this.data,
    required this.groups,
    required this.images,
    required this.songsGroups,
    required this.titlesGroups,
    required this.selectedSong,
    required this.scale,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: groups.width,
      height: groups.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: NBuilder(
              builder: (context, colors) => CustomPaint(
                painter: _GroupsBackgroundPainter(
                  groups: groups,
                  scale: scale,
                  backgroundColor: colors.scaffold,
                  lineColor: colors.onSurface,
                  groupsColors: List.generate(groups.groups.length, (i) => Color.alphaBlend(colorOf(i, saturation: 0.35, opacity: 0.16), colors.scaffold), growable: false),
                ),
              ),
            ),
          ),
          RepaintBoundary(
            child: NBuilder(
              builder: (context, colors) => CustomPaint(
                painter: _GroupsSongsPainter(
                  groups: groups,
                  images: images,
                  songsGroups: songsGroups,
                  missingIcon: data.source.missingArtworkIcon,
                  color: colors.onSurface,
                ),
              ),
            ),
          ),
          ValueListenableBuilder(
            valueListenable: titlesGroups,
            builder: (context, titlesGroups, _) => Stack(
              children: titlesGroups.map(
                (i) {
                  final group = groups.groups[i];
                  return Positioned.fromRect(
                    key: ValueKey(i),
                    rect: Rect.fromCircle(center: Offset(group.x, group.y), radius: group.radius),
                    child: _GroupTitles(
                      data: data,
                      groups: groups,
                      group: group,
                    ),
                  );
                },
              ).toFixedList(),
            ),
          ),
          RepaintBoundary(
            child: NBuilder(
              builder: (context, colors) => CustomPaint(
                painter: _GroupsFocusPainter(
                  groups: groups,
                  songsGroups: songsGroups,
                  selectedSong: selectedSong,
                  scale: scale,
                  backgroundColor: colors.scaffold,
                  color: colors.secondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Color colorOf(int group, {required double saturation, double opacity = 1.0}) {
    final hue = (group * 137.508 + 20.0) % 360.0;
    return HSLColor.fromAHSL(opacity, hue, saturation, 0.55).toColor();
  }
}

class _GroupTitles extends StatelessWidget {
  final _MemoryData data;
  final MemoryGroups groups;
  final MemoryGroup group;

  const _GroupTitles({required this.data, required this.groups, required this.group});

  static const _kExtraWidth = 8.0;

  @override
  Widget build(BuildContext context) {
    final left = group.x - group.radius;
    final top = group.y - group.radius;
    return RepaintBoundary(
      child: MediaQuery.withNoTextScaling(
        child: Stack(
          children: group.songs.map(
            (song) {
              final radius = groups.radii[song];
              return Positioned(
                left: groups.xs[song] - left - radius - _kExtraWidth / 2,
                top: groups.ys[song] - top + radius + 1.0,
                width: radius * 2 + _kExtraWidth,
                child: data.source.withInfo(
                  data.itemOf(groups.items[song]),
                  (title, _) => NamidaText(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const NText(.small, size: .s10),
                  ),
                  canFetchMissing: false,
                ),
              );
            },
          ).toFixedList(),
        ),
      ),
    );
  }
}

/// names of the groups, they stay the same size while zooming.
class _GroupsLabels extends StatelessWidget {
  final _MemoryData data;
  final MemoryGroups groups;
  final TransformationController controller;
  final ValueListenable<int> selectedSong;
  final ValueListenable<bool> areLabelsExpanded;
  final void Function(int group) onTap;

  const _GroupsLabels({
    required this.data,
    required this.groups,
    required this.controller,
    required this.selectedSong,
    required this.areLabelsExpanded,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Flow(
      delegate: _GroupsLabelsDelegate(
        groups: groups,
        controller: controller,
        selectedSong: selectedSong,
      ),
      children: List.generate(
        groups.groups.length,
        (i) => _GroupLabel(
          data: data,
          groups: groups,
          index: i,
          isExpanded: areLabelsExpanded,
          onTap: () => onTap(i),
        ),
        growable: false,
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  final _MemoryData data;
  final MemoryGroups groups;
  final int index;

  /// shows only the name and the number of songs when false.
  final ValueListenable<bool> isExpanded;
  final void Function() onTap;

  const _GroupLabel({
    required this.data,
    required this.groups,
    required this.index,
    required this.isExpanded,
    required this.onTap,
  });

  static const _kMaxWidth = 190.0;

  static Color colorOf(int group) => _GroupsWorld.colorOf(group, saturation: 0.2);

  @override
  Widget build(BuildContext context) {
    final songs = groups.groups[index].songs;
    final titleWidget = data.source.withInfo(
      data.itemOf(groups.items[songs[0]]),
      (title, _) => NamidaText(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const NText(.small, size: .s12, weight: FontWeight.w600),
      ),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _kMaxWidth),
      child: NDecoratedBox(
        decoration: (colors) => BoxDecoration(
          color: Color.alphaBlend(colorOf(index).withOpacityExt(0.3), colors.scaffold),
          borderRadius: BorderRadius.circular(8.0.multipliedRadius),
        ),
        child: NamidaInkWell(
          onTap: onTap,
          borderRadius: 8.0,
          child: ValueListenableBuilder(
            valueListenable: isExpanded,
            builder: (context, isExpanded, titleWidget) => isExpanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(10.0, 5.0, 6.0, 5.0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              titleWidget!,
                              NamidaText(
                                data.source.countToText(songs.length),
                                style: const NText(.small, size: .s10),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6.0),
                        const MoreIcon(
                          iconSize: 18.0,
                          padding: 0.0,
                        ),
                      ],
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 7.0, vertical: 2.0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(child: titleWidget!),
                        const SizedBox(width: 5.0),
                        NamidaText(
                          '${songs.length}',
                          style: const NText(.small, size: .s10),
                        ),
                      ],
                    ),
                  ),
            child: titleWidget,
          ),
        ),
      ),
    );
  }
}

class _GroupsYearsChips extends StatelessWidget {
  final List<int> years;
  final int? selectedYear;
  final void Function(int? year) onChanged;

  const _GroupsYearsChips({
    required this.years,
    required this.selectedYear,
    required this.onChanged,
  });

  /// as tall as the box of the buttons next to it.
  static const _kMinHeight = 32.0;

  @override
  Widget build(BuildContext context) {
    final scaledHeight = MediaQuery.textScalerOf(context).scale(_kMinHeight);
    return MapOverlayBox(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(MapOverlayBox.kRadius.multipliedRadius),
        child: SizedBox(
          height: math.max(_kMinHeight, scaledHeight),
          child: SmoothSingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <int?>[null, ...years.reversed]
                  .map(
                    (year) => _YearChip(
                      text: year == null ? lang.all : '$year',
                      isSelected: year == selectedYear,
                      onTap: () => onChanged(year),
                    ),
                  )
                  .toFixedList(),
            ),
          ),
        ),
      ),
    );
  }
}

class _YearChip extends StatelessWidget {
  final String text;
  final bool isSelected;
  final void Function() onTap;

  const _YearChip({
    required this.text,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return TapDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(3.0),
        child: AnimatedDecoration(
          duration: const Duration(milliseconds: 250),
          decoration: BoxDecoration(
            color: isSelected ? CurrentColor.inst.currentColorScheme.withOpacityExt(0.63) : null,
            borderRadius: BorderRadius.circular(9.0.multipliedRadius),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12.0),
            child: Center(
              widthFactor: 1.0,
              child: NamidaText(
                text,
                style: const NText(.small, weight: FontWeight.w600),
                color: NColors.fixed(isSelected ? Colors.white.withOpacityExt(0.94) : null),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GroupsLabelsDelegate extends FlowDelegate {
  final MemoryGroups groups;
  final TransformationController controller;
  final ValueListenable<int> selectedSong;

  _GroupsLabelsDelegate({
    required this.groups,
    required this.controller,
    required this.selectedSong,
  }) : super(repaint: Listenable.merge([controller, selectedSong]));

  static const _kMinGroupRadius = 23.0;
  static const _kEdgeSpacing = 4.0;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) => const BoxConstraints();

  @override
  void paintChildren(FlowPaintingContext context) {
    if (selectedSong.value != -1) return;
    final matrix = controller.value.storage;
    final scale = matrix[0];
    final viewport = Offset.zero & context.size;
    final takenRects = <Rect>[];
    for (int i = 0; i < context.childCount; i++) {
      final group = groups.groups[i];
      final radius = group.radius * scale;
      if (radius < _kMinGroupRadius) continue;
      final size = context.getChildSize(i)!;
      final centerX = group.x * scale + matrix[12];
      if (centerX + radius < 0.0 || centerX - radius > viewport.width) continue;
      final maxLeft = math.max(_kEdgeSpacing, viewport.width - size.width - _kEdgeSpacing);
      final left = (centerX - size.width / 2).clamp(_kEdgeSpacing, maxLeft);
      final top = group.y * scale + matrix[13] - radius - size.height * 0.7;
      final labelRect = Rect.fromLTWH(left, top, size.width, size.height);
      if (!labelRect.overlaps(viewport) || takenRects.any(labelRect.overlaps)) continue;
      takenRects.add(labelRect);
      context.paintChild(i, transform: Matrix4.translationValues(labelRect.left, labelRect.top, 0.0));
    }
  }

  @override
  bool shouldRepaint(covariant _GroupsLabelsDelegate oldDelegate) => oldDelegate.groups != groups || oldDelegate.controller != controller;
}

class _GroupsBackgroundPainter extends CustomPainter {
  final MemoryGroups groups;
  final ValueListenable<double> scale;
  final Color backgroundColor;
  final Color lineColor;
  final List<Color> groupsColors;

  const _GroupsBackgroundPainter({
    required this.groups,
    required this.scale,
    required this.backgroundColor,
    required this.lineColor,
    required this.groupsColors,
  }) : super(repaint: scale);

  static const _kDotsSpacing = 8.0;

  @override
  void paint(Canvas canvas, Size size) {
    final pixel = 1.0 / scale.value;
    final linePaint = Paint()..strokeCap = StrokeCap.round;
    for (final link in groups.groupsLinks) {
      final from = groups.groups[link.a];
      final to = groups.groups[link.b];
      final start = Offset(from.x, from.y);
      final line = Offset(to.x, to.y) - start;
      final distance = line.distance;
      final step = line / distance * _kDotsSpacing * pixel;
      final dotsCount = (distance / (_kDotsSpacing * pixel)).floor();
      linePaint
        ..strokeWidth = (1.5 + 1.5 * link.weight) * pixel
        ..color = lineColor.withOpacityExt(0.12 + 0.2 * link.weight);
      canvas.drawPoints(ui.PointMode.points, List.generate(dotsCount, (i) => start + step * i.toDouble(), growable: false), linePaint);
    }

    final groupPaint = Paint();
    for (int i = 0; i < groups.groups.length; i++) {
      final group = groups.groups[i];
      final center = Offset(group.x, group.y);
      groupPaint.color = backgroundColor;
      canvas.drawCircle(center, group.radius + 4.0 * pixel, groupPaint);
      groupPaint.color = groupsColors[i];
      canvas.drawCircle(center, group.radius, groupPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _GroupsBackgroundPainter oldDelegate) {
    return oldDelegate.groups != groups || oldDelegate.backgroundColor != backgroundColor || oldDelegate.lineColor != lineColor;
  }
}

/// widgets for that many artworks took too long to build while zooming.
class _GroupsSongsPainter extends CustomPainter {
  final MemoryGroups groups;
  final _SongsImages images;
  final ValueListenable<List<int>> songsGroups;
  final IconData missingIcon;
  final Color color;

  _GroupsSongsPainter({
    required this.groups,
    required this.images,
    required this.songsGroups,
    required this.missingIcon,
    required this.color,
  }) : super(repaint: Listenable.merge([images, songsGroups]));

  static const _kIconSize = 24.0;
  static const _kIconRadiusRatio = 0.8;

  @override
  void paint(Canvas canvas, Size size) {
    final emptyPaint = Paint()..color = color.withOpacityExt(0.08);
    TextPainter? iconPainter;
    groups.visitShownSongs(songsGroups.value, (song, x, y, radius) {
      canvas.save();
      canvas.translate(x, y);
      canvas.scale(radius);
      canvas.drawCircle(Offset.zero, 1.0, images.paintOf(song) ?? emptyPaint);
      if (images.isMissing(song)) {
        final painter = iconPainter ??= _createIconPainter();
        canvas.scale(_kIconRadiusRatio / _kIconSize);
        painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
      }
      canvas.restore();
    });
    iconPainter?.dispose();
  }

  TextPainter _createIconPainter() {
    final style = TextStyle(
      fontFamily: missingIcon.fontFamily,
      package: missingIcon.fontPackage,
      fontSize: _kIconSize,
      color: color.withOpacityExt(0.5),
    );
    return TextPainter(
      text: TextSpan(text: String.fromCharCode(missingIcon.codePoint), style: style),
      textDirection: ui.TextDirection.ltr,
    )..layout();
  }

  @override
  bool shouldRepaint(covariant _GroupsSongsPainter oldDelegate) => oldDelegate.groups != groups || oldDelegate.images != images || oldDelegate.color != color;
}

/// dims everything the selected song is not linked to, and draws lines to the ones it is.
class _GroupsFocusPainter extends CustomPainter {
  final MemoryGroups groups;
  final ValueListenable<List<int>> songsGroups;
  final ValueListenable<int> selectedSong;
  final ValueListenable<double> scale;
  final Color backgroundColor;
  final Color color;

  _GroupsFocusPainter({
    required this.groups,
    required this.songsGroups,
    required this.selectedSong,
    required this.scale,
    required this.backgroundColor,
    required this.color,
  }) : super(repaint: Listenable.merge([songsGroups, selectedSong, scale]));

  static const _kMinSongRadius = 4.0;

  Offset _centerOf(int song) => Offset(groups.xs[song], groups.ys[song]);

  @override
  void paint(Canvas canvas, Size size) {
    final selectedSong = this.selectedSong.value;
    if (selectedSong == -1) return;
    final showsSongs = songsGroups.value.isNotEmpty;
    final pixel = 1.0 / scale.value;
    final links = groups.links;
    double shownRadiusOf(int song) => showsSongs ? groups.radii[song] : math.max(groups.radii[song], _kMinSongRadius * pixel);

    final dimPath = Path()..fillType = PathFillType.evenOdd;
    for (final group in groups.groups) {
      dimPath.addOval(Rect.fromCircle(center: Offset(group.x, group.y), radius: group.radius));
    }
    if (showsSongs) {
      for (final song in links.songsOf(selectedSong).followedBy([selectedSong])) {
        dimPath.addOval(Rect.fromCircle(center: _centerOf(song), radius: groups.radii[song]));
      }
    }
    canvas.drawPath(dimPath, Paint()..color = backgroundColor.withOpacityExt(0.68));

    final selectedCenter = _centerOf(selectedSong);
    final selectedRadius = shownRadiusOf(selectedSong);
    final linePaint = Paint()..strokeCap = StrokeCap.round;
    final songPaint = Paint()..color = color;
    for (int i = links.offsets[selectedSong]; i < links.offsets[selectedSong + 1]; i++) {
      final song = links.songs[i];
      final weight = links.weights[i];
      final center = _centerOf(song);
      final radius = shownRadiusOf(song);
      final line = center - selectedCenter;
      final direction = line / line.distance;
      linePaint
        ..strokeWidth = (1.2 + 2.3 * weight) * pixel
        ..color = color.withOpacityExt(0.3 + 0.5 * weight);
      canvas.drawLine(selectedCenter + direction * selectedRadius, center - direction * radius, linePaint);
      if (!showsSongs) canvas.drawCircle(center, radius, songPaint);
    }

    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0 * pixel
      ..color = color;
    if (!showsSongs) canvas.drawCircle(selectedCenter, selectedRadius, songPaint);
    canvas.drawCircle(selectedCenter, selectedRadius + 2.0 * pixel, ringPaint);
  }

  @override
  bool shouldRepaint(covariant _GroupsFocusPainter oldDelegate) {
    return oldDelegate.groups != groups || oldDelegate.color != color || oldDelegate.backgroundColor != backgroundColor;
  }
}

class _LinkedSongs extends StatelessWidget {
  final _MemoryData data;
  final MemoryGroups groups;
  final int song;
  final double rightPadding;
  final void Function(int song) onSongTap;

  const _LinkedSongs({
    super.key,
    required this.data,
    required this.groups,
    required this.song,
    required this.rightPadding,
    required this.onSongTap,
  });

  static const _kArtworkExtent = 40.0;
  static const _kSpacing = 8.0;

  @override
  Widget build(BuildContext context) {
    final start = groups.links.offsets[song];
    final linkedCount = groups.links.offsets[song + 1] - start;
    return SizedBox(
      height: _kArtworkExtent + 4.0,
      child: SuperSmoothListView.builder(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.only(left: 12.0, right: rightPadding),
        itemExtent: _kArtworkExtent + _kSpacing,
        itemCount: linkedCount,
        itemBuilder: (context, i) {
          final linkedSong = groups.links.songs[start + i];
          final item = data.itemOf(groups.items[linkedSong]);
          return Align(
            alignment: Alignment.centerLeft,
            child: _LinkedSongTile(
              source: data.source,
              item: item,
              extent: _kArtworkExtent,
              onTap: () => onSongTap(linkedSong),
            ),
          );
        },
      ),
    );
  }
}

/// the menu opens next to its context, the one of a list item is the whole list.
class _LinkedSongTile extends StatelessWidget {
  final _MemorySource source;
  final MemoryItem item;
  final double extent;
  final void Function() onTap;

  const _LinkedSongTile({
    required this.source,
    required this.item,
    required this.extent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: extent,
      child: NamidaInkWell(
        onTap: onTap,
        onLongPress: () => source.openMenu(context, item),
        enableSecondaryTap: true,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(extent / 2)),
        child: source.toArtwork(item, extent),
      ),
    );
  }
}

extension _GroupsSongsLayout on MemoryGroups {
  static const _kMinCoverSongsAroundTop = 5;
  static const _kMaxCoverSongs = 7;

  /// songs of [songsGroups], or the covers of all groups when empty.
  void visitShownSongs(List<int> songsGroups, void Function(int song, double x, double y, double radius) visit) {
    for (final i in songsGroups) {
      for (final song in groups[i].songs) {
        visit(song, xs[song], ys[song], radii[song]);
      }
    }
    if (songsGroups.isNotEmpty) return;
    for (final group in groups) {
      _visitCoverSongs(group, visit);
    }
  }

  /// a few of its songs like a folder, a single artwork looked like one song.
  void _visitCoverSongs(MemoryGroup group, void Function(int song, double x, double y, double radius) visit) {
    final songs = group.songs;
    final songsCount = math.min(songs.length, _kMaxCoverSongs);
    final hasTopInMiddle = songsCount >= _kMinCoverSongsAroundTop;
    final ringStart = hasTopInMiddle ? 1 : 0;
    final ringCount = songsCount - ringStart;
    final ringRadius = group.radius * (hasTopInMiddle ? 0.67 : 0.52);
    final ringSongRadius = group.radius * (hasTopInMiddle ? 0.27 : 0.38);
    if (hasTopInMiddle) visit(songs[0], group.x, group.y, group.radius * 0.38);
    for (int i = 0; i < ringCount; i++) {
      final angle = i * 2 * math.pi / ringCount - math.pi / 2;
      visit(songs[ringStart + i], group.x + math.cos(angle) * ringRadius, group.y + math.sin(angle) * ringRadius, ringSongRadius);
    }
  }
}

/// small images of all songs stay loaded, bigger ones only while their songs are shown.
class _SongsImages extends ChangeNotifier {
  final _MemorySource source;
  final MemoryItem Function(int song) itemOf;

  _SongsImages({required this.source, required this.itemOf});

  static const _kReaders = 4;
  static const _kFetchers = 4;
  static const _kNotifyDelay = Duration(milliseconds: 60);

  /// a bit smaller than needed isn't worth decoding again.
  static const _kMinSharpness = 0.85;

  final _smallImages = <int, _SongImage>{};
  final _bigImages = <int, _SongImage>{};
  final _missingSongs = <int>{};

  /// includes the ones still loading.
  final _smallExtents = <int, int>{};
  final _fetchableSongs = <int>{};
  final _shownExtents = <int, int>{};

  final _pendingSmall = <int, int>{};
  final _pendingBig = <int, int>{};

  /// separate, a slow download would hold back the saved ones.
  final _pendingFetch = <int, ({int extent, bool isBig})>{};

  final _removeFileListeners = <int, VoidCallback>{};

  int _readersCount = 0;
  int _fetchersCount = 0;
  bool _isDisposed = false;
  Timer? _notifyTimer;

  Paint? paintOf(int song) => (_bigImages[song] ?? _smallImages[song])?.paint;

  bool isMissing(int song) => _missingSongs.contains(song);

  void preload(Map<int, int> extents, {required bool canFetchMissing}) {
    _smallExtents.addAll(extents);
    _pendingSmall.addAll(extents);
    if (canFetchMissing) _fetchableSongs.addAll(extents.keys);
    _startReaders();
  }

  void show(Map<int, int> extents) {
    _shownExtents
      ..clear()
      ..addAll(extents);
    _bigImages.removeWhere((song, image) {
      final isShown = extents.containsKey(song);
      if (!isShown) image.dispose();
      return !isShown;
    });
    _pendingFetch.removeWhere((song, request) => request.isBig && !extents.containsKey(song));
    _pendingBig.clear();
    for (final e in extents.entries) {
      if (!_hasEnough(e.key, e.value)) _pendingBig[e.key] = e.value;
    }
    _startReaders();
    _notifySoon();
  }

  bool _hasEnough(int song, int extent) {
    final minExtent = extent * _kMinSharpness;
    final smallExtent = _smallExtents[song] ?? 0;
    final bigExtent = _bigImages[song]?.extent ?? 0;
    return smallExtent >= minExtent || bigExtent >= minExtent || _missingSongs.contains(song);
  }

  void _startReaders() {
    while (_readersCount < _kReaders && _readersCount < _pendingBig.length + _pendingSmall.length) {
      _readersCount++;
      _readPending();
    }
  }

  Future<void> _readPending() async {
    while (!_isDisposed) {
      final isBig = _pendingBig.isNotEmpty;
      final pending = isBig ? _pendingBig : _pendingSmall;
      if (pending.isEmpty) break;
      final song = pending.keys.first;
      final extent = pending.remove(song)!;
      final image = await _load(song, extent, canFetchMissing: false);
      if (image != null) {
        _keepImage(song, image, isBig: isBig);
      } else {
        _onNotSaved(song, extent, isBig: isBig);
      }
    }
    _readersCount--;
  }

  void _onNotSaved(int song, int extent, {required bool isBig}) {
    if (_isDisposed) return;
    final shownExtent = _shownExtents[song];
    if (isBig || _fetchableSongs.contains(song)) {
      _pendingFetch[song] = (extent: extent, isBig: isBig);
    } else {
      _smallExtents.remove(song);
      if (shownExtent != null) _pendingFetch[song] = (extent: shownExtent, isBig: true);
    }
    while (_fetchersCount < _kFetchers && _fetchersCount < _pendingFetch.length) {
      _fetchersCount++;
      _fetchPending();
    }
  }

  Future<void> _fetchPending() async {
    while (!_isDisposed && _pendingFetch.isNotEmpty) {
      final song = _pendingFetch.keys.first;
      final request = _pendingFetch.remove(song)!;
      final image = await _load(song, request.extent, canFetchMissing: true);
      if (image != null) {
        _keepImage(song, image, isBig: request.isBig);
      } else if (!_isDisposed) {
        _missingSongs.add(song);
        ConnectivityController.inst.registerOnConnectionRestored(_onConnectionRestored);
        _notifySoon();
      }
    }
    _fetchersCount--;
  }

  void _keepImage(int song, _SongImage image, {required bool isBig}) {
    if (_isDisposed || (isBig && !_shownExtents.containsKey(song))) {
      image.dispose();
      return;
    }
    final images = isBig ? _bigImages : _smallImages;
    images[song]?.dispose();
    images[song] = image;
    _missingSongs.remove(song);
    _listenToFile(song);
    _notifySoon();
  }

  Future<_SongImage?> _load(int song, int extent, {required bool canFetchMissing}) async {
    try {
      final buffer = await source.loadArtwork(itemOf(song), canFetchMissing: canFetchMissing);
      if (buffer == null) return null;
      final codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (width, height) {
          final shortestSide = math.min(width, height);
          if (shortestSide <= extent) return const ui.TargetImageSize();
          return width < height ? ui.TargetImageSize(width: extent) : ui.TargetImageSize(height: extent);
        },
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      return _SongImage(frame.image, extent);
    } catch (_) {
      return null;
    }
  }

  void _listenToFile(int song) {
    if (_removeFileListeners.containsKey(song)) return;
    final path = source.artworkPathOf(itemOf(song));
    if (path == null) return;
    void onChanged() {
      _bigImages.remove(song)?.dispose();
      _reload([song]);
    }

    ArtworkWidget.addImageFileListener(path, onChanged);
    _removeFileListeners[song] = () => ArtworkWidget.removeImageFileListener(path, onChanged);
  }

  void _onConnectionRestored() {
    _reload(_missingSongs);
    _missingSongs.clear();
  }

  void _reload(Iterable<int> songs) {
    final extents = <int, int>{};
    for (final song in songs) {
      final extent = _smallExtents[song] ?? _shownExtents[song];
      if (extent != null) extents[song] = extent;
    }
    preload(extents, canFetchMissing: true);
  }

  /// many images finish in the same frame.
  void _notifySoon() => _notifyTimer ??= Timer(_kNotifyDelay, () {
    _notifyTimer = null;
    notifyListeners();
  });

  @override
  void dispose() {
    _isDisposed = true;
    ConnectivityController.inst.removeOnConnectionRestored(_onConnectionRestored);
    _notifyTimer?.cancel();
    for (final removeListener in _removeFileListeners.values) {
      removeListener();
    }
    for (final image in _smallImages.values.followedBy(_bigImages.values)) {
      image.dispose();
    }
    super.dispose();
  }
}

class _SongImage {
  final ui.Image _image;
  final ui.ImageShader _shader;

  /// the requested one, the image can be smaller.
  final int extent;

  /// fills a circle at zero with a radius of 1.
  final Paint paint;

  _SongImage._(this._image, this._shader, this.extent) : paint = Paint()..shader = _shader;

  factory _SongImage(ui.Image image, int extent) {
    final scale = 2.0 / math.min(image.width, image.height);
    final matrix = Matrix4.identity()
      ..translateByDouble(-image.width * scale / 2, -image.height * scale / 2, 0.0, 1.0)
      ..scaleByDouble(scale, scale, 1.0, 1.0);
    final shader = ui.ImageShader(image, TileMode.clamp, TileMode.clamp, matrix.storage, filterQuality: FilterQuality.medium);
    return _SongImage._(image, shader, extent);
  }

  void dispose() {
    _shader.dispose();
    _image.dispose();
  }
}

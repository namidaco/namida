// by claude
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:history_manager/history_manager.dart';
import 'package:intl/intl.dart';

import 'package:namida/class/memory_groups.dart';
import 'package:namida/class/memory_map.dart';
import 'package:namida/class/route.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/connectivity.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/history_controller.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/pip_controller.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/thumbnail_manager.dart';
import 'package:namida/core/dimensions.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/functions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/themes.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/packages/three_arched_circle.dart';
import 'package:namida/ui/dialogs/common_dialogs.dart';
import 'package:namida/ui/dialogs/general_popup_dialog.dart';
import 'package:namida/ui/widgets/animated_widgets.dart';
import 'package:namida/ui/widgets/artwork.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/listens_timeline.dart';
import 'package:namida/youtube/class/video_card_info_fetcher_wrapper.dart';
import 'package:namida/youtube/class/youtube_id.dart';
import 'package:namida/youtube/controller/youtube_history_controller.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';
import 'package:namida/youtube/widgets/yt_thumbnail.dart';
import 'package:namida/youtube/yt_utils.dart';

part 'memory_map_page.groups.dart';

class MemoryMapPage extends StatefulWidget with NamidaRouteWidget {
  @override
  RouteType get route => RouteType.PAGE_memoryMap;

  @override
  String? get name => isYoutube ? 'yt' : _tracksTitle;

  @override
  Object? get routeData => _focusItem ?? _tracks;

  final bool isYoutube;

  /// the newest month when null.
  final DateTime? focusDate;

  /// track or video id.
  final Object? _focusItem;

  /// the whole history when null.
  final Set<Track>? _tracks;
  final String? _tracksTitle;

  const MemoryMapPage({super.key, required this.isYoutube, this.focusDate}) : _focusItem = null, _tracks = null, _tracksTitle = null;

  const MemoryMapPage.ofTrack(Track this._focusItem, {super.key}) : isYoutube = false, focusDate = null, _tracks = null, _tracksTitle = null;

  const MemoryMapPage.ofVideo(String this._focusItem, {super.key}) : isYoutube = true, focusDate = null, _tracks = null, _tracksTitle = null;

  const MemoryMapPage.ofTracks(Set<Track> this._tracks, String this._tracksTitle, {super.key}) : isYoutube = false, focusDate = null, _focusItem = null;

  static final _openedViews = <_MemoryMapViewState>[];

  /// false when all months are already shown.
  static bool zoomOut() => _openedViews.lastOrNull?._zoomOut() ?? false;

  @override
  State<MemoryMapPage> createState() => _MemoryMapPageState();
}

class _MemoryMapPageState extends State<MemoryMapPage> {
  _MemoryData? _data;
  int? _focusItemIndex;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final itemsListens = <List<int>>[];
    final focusItem = widget._focusItem;
    final onlyTracks = widget._tracks;
    final _MemorySource source;
    if (widget.isYoutube) {
      await YoutubeHistoryController.inst.waitForHistoryAndMostPlayedLoad;
      final videoIds = <String>[];
      for (final e in YoutubeHistoryController.inst.topTracksMapListens.value.entriesSortedByValue) {
        if (e.key.isDummyVideoId) continue;
        if (e.key == focusItem) _focusItemIndex = videoIds.length;
        videoIds.add(e.key);
        itemsListens.add(e.value);
      }
      source = _VideosMemorySource(videoIds);
    } else {
      await HistoryController.inst.waitForHistoryAndMostPlayedLoad;
      final tracks = <Track>[];
      for (final e in HistoryController.inst.topTracksMapListens.value.entriesSortedByValue) {
        if (onlyTracks != null && !onlyTracks.contains(e.key)) continue;
        if (e.key == focusItem) _focusItemIndex = tracks.length;
        tracks.add(e.key);
        itemsListens.add(e.value);
      }
      source = _TracksMemorySource(tracks);
    }
    final packedListens = MemoryMap.packListens(itemsListens);
    final MemoryMapParams params = (
      packedListens: packedListens,
      focusItemIndex: _focusItemIndex,
      minListens: onlyTracks == null ? MemoryMap.kMinListens : 1,
    );
    final map = await MemoryMap.of.thready(params);
    if (mounted) setState(() => _data = _MemoryData.of(map, packedListens, source));
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return BackgroundWrapper(
      child: data == null
          ? const Center(
              child: _MapLoading(),
            )
          : data.sections.isEmpty
          ? Center(
              child: NamidaText(
                lang.noTracksInHistory,
                style: NText.medium,
              ),
            )
          : _MemoryMapView(
              data: data,
              focusDate: widget.focusDate,
              focusItemIndex: _focusItemIndex,
              opensInMonths: widget.routeData != null,
            ),
    );
  }
}

class _MemoryMapView extends StatefulWidget {
  final _MemoryData data;
  final DateTime? focusDate;
  final int? focusItemIndex;

  /// instead of the groups, they can be missing the opened songs.
  final bool opensInMonths;

  const _MemoryMapView({
    required this.data,
    required this.focusDate,
    required this.focusItemIndex,
    required this.opensInMonths,
  });

  @override
  State<_MemoryMapView> createState() => _MemoryMapViewState();
}

class _MemoryMapViewState extends State<_MemoryMapView> with SingleTickerProviderStateMixin {
  static const _kWideMinWidth = 720.0;
  static const _kMaxOverviewWidth = 520.0;
  static const _kMaxSectionWidth = 560.0;
  static const _kSectionWidthStep = 20.0;

  final _selection = ValueNotifier<_MemorySelection?>(null);
  late final _shownMonth = ValueNotifier<int>(widget.data.nearestMonthWithSpots(widget.focusDate));
  final _scrollController = NamidaScrollController.create();
  final _overviewScrollController = NamidaScrollController.create();

  late final _zoomController = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));
  late final _overviewOpacity = _zoomController.drive(Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: const Interval(0.1, 0.7))));
  late final _overviewScale = _zoomController.drive(Tween(begin: 1.0, end: 4.0).chain(CurveTween(curve: Curves.easeInOutCubic)));
  late final _sectionsOpacity = _zoomController.drive(CurveTween(curve: const Interval(0.3, 0.9)));
  late final _sectionsScale = _zoomController.drive(Tween(begin: 0.4, end: 1.0).chain(CurveTween(curve: Curves.easeInOutCubic)));

  bool _isWide = false;
  bool _isZoomedIn = false;
  Alignment _zoomAlignment = Alignment.center;

  MemoryMapView _view = settings.extra.memoryMapView.value;
  var _groupsViewKey = GlobalKey<_GroupsViewState>();
  final _groupsOfYears = <int?, MemoryGroups>{};
  MemoryGroups? _groups;

  /// all years when null.
  int? _groupsYear;
  double? _groupsAspectRatio;
  List<MemoryWeek>? _weeks;
  _OverviewLayout? _overviewLayout;

  _SectionsLayout? _sectionsLayout;
  double _requestedSectionWidth = 0.0;
  double _requestedLabelHeight = 0.0;

  @override
  void initState() {
    super.initState();
    MemoryMapPage._openedViews.add(this);
    if (widget.opensInMonths && _view == MemoryMapView.groups) _view = MemoryMapView.months;
    final focusItemIndex = widget.focusItemIndex;
    if (focusItemIndex != null) {
      _selection.value = (item: widget.data.itemOf(focusItemIndex), month: null);
      _keepSelectionInMonths();
    }
    _loadForView();
    _revealShownMonthAfterBuild();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    MemoryMapPage._openedViews.remove(this);
    _zoomController.dispose();
    _scrollController.dispose();
    _overviewScrollController.dispose();
    _selection.dispose();
    _shownMonth.dispose();
    super.dispose();
  }

  void _switchView(MemoryMapView view) {
    if (view == _view) return;
    if (_overviewScrollController.hasClients) _overviewScrollController.jumpTo(0.0);
    if (view != MemoryMapView.groups) _keepSelectionInMonths();
    setState(() {
      _view = view;
      _overviewLayout = null;
    });
    _loadForView();
    _keepShownMonthAfterBuild();
    _revealShownMonthAfterBuild();
    settings.extra.memoryMapView.save(view);
  }

  void _loadForView() {
    switch (_view) {
      case MemoryMapView.months || MemoryMapView.groups:
        break;
      case MemoryMapView.weeks:
        _ensureWeeksLoaded();
    }
  }

  /// a song selected in the groups opens in the month it was played the most.
  void _keepSelectionInMonths() {
    final selection = _selection.value;
    if (selection == null || selection.month != null) return;
    final item = selection.item;
    if (item.visits.isEmpty) {
      _selection.value = null;
      return;
    }
    MemoryVisit topVisit = item.visits[0];
    for (final visit in item.visits) {
      if (visit.listens > topVisit.listens) topVisit = visit;
    }
    _selection.value = (item: item, month: topVisit.month);
    _shownMonth.value = topVisit.month;
    if (_isWide) return;
    _updateZoomAlignment(topVisit.month);
    _isZoomedIn = true;
    _zoomController.value = 1.0;
  }

  Future<void> _loadGroups(double aspectRatio) async {
    final year = _groupsYear;
    final MemoryGroupsParams params = (
      packedListens: widget.data.packedListens,
      aspectRatio: aspectRatio,
      year: year,
    );
    final groups = _groupsOfYears[year] ??= await MemoryGroups.of.thready(params);
    if (!mounted || year != _groupsYear) return;
    setState(() {
      _groups = groups;
      _groupsViewKey = GlobalKey<_GroupsViewState>();
    });
  }

  void _onGroupsYearChanged(int? year) {
    if (year == _groupsYear) return;
    setState(() => _groupsYear = year);
    _loadGroups(_groupsAspectRatio!);
  }

  void _revealShownMonthAfterBuild() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _revealInOverview(_shownMonth.value);
    });
  }

  void _revealInOverview(int month) {
    final layout = _overviewLayout;
    if (layout == null || !_overviewScrollController.hasClients) return;
    final position = _overviewScrollController.position;
    final centerInViewport = layout.centerOf(month).dy - position.pixels;
    final isVisible = centerInViewport > 0.0 && centerInViewport < layout.viewportHeight - Dimensions.globalBottomPaddingTotal;
    if (isVisible) return;
    final centeredOffset = position.pixels + centerInViewport - layout.viewportHeight / 2;
    position.jumpTo(centeredOffset.clamp(0.0, position.maxScrollExtent));
  }

  Future<void> _ensureWeeksLoaded() async {
    if (_weeks != null) return;
    final data = widget.data;
    final weeks = await MemoryWeek.computeAll.thready((packedListens: data.packedListens, start: data.map.months[0].date));
    if (!mounted) return;
    setState(() => _weeks = weeks);
    _revealShownMonthAfterBuild();
  }

  void _onScroll() {
    final sectionsLayout = _sectionsLayout;
    if (sectionsLayout == null || !_scrollController.hasClients) return;
    final section = sectionsLayout.sectionAt(_scrollController.offset + 80.0);
    _shownMonth.value = widget.data.sections[section];
  }

  Future<void> _updateSectionsLayout(double sectionWidth, double labelHeight, double headerHeight) async {
    if (sectionWidth == _requestedSectionWidth && labelHeight == _requestedLabelHeight) return;
    _requestedSectionWidth = sectionWidth;
    _requestedLabelHeight = labelHeight;
    final MemoryLayoutParams params = (
      monthsListens: widget.data.computeSectionsListens(),
      width: sectionWidth,
      labelHeight: labelHeight,
    );
    final months = await MemoryMonthLayout.packAll.thready(params);
    if (!mounted || sectionWidth != _requestedSectionWidth || labelHeight != _requestedLabelHeight) return;
    setState(() => _sectionsLayout = _SectionsLayout(months, sectionWidth, headerHeight, labelHeight));
    _keepShownMonthAfterBuild();
  }

  void _keepShownMonthAfterBuild() {
    final month = _shownMonth.value;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToMonth(month, animated: false);
    });
  }

  void _scrollToMonth(int month, {required bool animated}) {
    _shownMonth.value = month;
    final sectionsLayout = _sectionsLayout;
    if (sectionsLayout == null || !_scrollController.hasClients) return;
    final position = _scrollController.position;
    final section = widget.data.sectionOfMonth[month];
    final target = sectionsLayout.offsets[section];
    if (!animated) {
      position.jumpTo(target);
      return;
    }
    // -- far months would build everything in between
    final maxDistance = position.viewportDimension * 1.5;
    final distance = target - position.pixels;
    if (distance.abs() > maxDistance) position.jumpTo(target - maxDistance * distance.sign);
    position.animateTo(target, duration: const Duration(milliseconds: 500), curve: Curves.easeOutCubic);
  }

  void _onMonthTap(int month) {
    final selectedItem = _selection.value?.item;
    if (selectedItem != null && selectedItem.visits.any((e) => e.month == month)) _selection.value = (item: selectedItem, month: month);
    if (_isWide) {
      _scrollToMonth(month, animated: true);
    } else {
      _scrollToMonth(month, animated: false);
      _zoomIn(month);
    }
  }

  void _onVisitTap(MemoryItem item, int month) {
    _selection.value = (item: item, month: month);
    _scrollToMonth(month, animated: true);
  }

  void _zoomIn(int month) {
    _updateZoomAlignment(month);
    setState(() => _isZoomedIn = true);
    _zoomController.forward();
  }

  bool _zoomOut() {
    if (_view == MemoryMapView.groups) return !_isWide && _groupsViewKey.currentState?.zoomOut() == true;
    if (_isWide || !_isZoomedIn) return false;
    _revealInOverview(_shownMonth.value);
    _updateZoomAlignment(_shownMonth.value);
    setState(() => _isZoomedIn = false);
    _zoomController.reverse();
    return true;
  }

  void _updateZoomAlignment(int month) {
    final layout = _overviewLayout;
    if (layout == null) return;
    final center = layout.centerOf(month);
    final scrollOffset = _overviewScrollController.hasClients ? _overviewScrollController.offset : 0.0;
    _zoomAlignment = Alignment(
      center.dx / layout.width * 2 - 1,
      (center.dy - scrollOffset) / layout.viewportHeight * 2 - 1,
    );
  }

  void _onPinch(double ratio, Offset focalPoint) {
    if (_isWide) return;
    if (_isZoomedIn) {
      if (ratio < 1.0) _zoomOut();
      return;
    }
    if (ratio < 1.0) return;
    final focalInContent = focalPoint + Offset(0.0, _overviewScrollController.offset);
    final month = _overviewLayout?.nearestMonthTo(focalInContent, maxDistance: double.infinity);
    if (month != null) _onMonthTap(month);
  }

  @override
  Widget build(BuildContext context) {
    final textScaler = MediaQuery.textScalerOf(context);
    final labelHeight = textScaler.scale(_SongTile.kLabelBaseHeight);
    final headerHeight = textScaler.scale(_MonthSection.kHeaderBaseHeight);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final isWide = width >= _kWideMinWidth;
        if (isWide != _isWide) {
          _isWide = isWide;
          _keepShownMonthAfterBuild();
        }
        final viewSwitch = _ViewSwitch(
          view: _view,
          onChanged: _switchView,
        );
        if (_view == MemoryMapView.groups) {
          if (_groupsAspectRatio == null) {
            final aspectRatio = width / (height - _GroupsViewState.kHeaderHeight - _SelectionPanel.kHeight);
            _loadGroups(_groupsAspectRatio = aspectRatio.clamp(0.6, 1.6));
          }
          final groups = _groups;
          return Stack(
            children: [
              Positioned.fill(
                child: groups == null
                    ? const Center(
                        child: _MapLoading(),
                      )
                    : groups.groups.isEmpty
                    ? Center(
                        child: NamidaText(
                          lang.noTracksInHistory,
                          style: NText.medium,
                        ),
                      )
                    : _GroupsView(
                        key: _groupsViewKey,
                        data: widget.data,
                        groups: groups,
                        selection: _selection,
                      ),
              ),
              Positioned(
                top: 8.0,
                left: 8.0,
                right: 8.0,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8.0,
                  children: [
                    Flexible(
                      child: _GroupsYearsChips(
                        years: widget.data.map.years,
                        selectedYear: _groupsYear,
                        onChanged: _onGroupsYearChanged,
                      ),
                    ),
                    MapOverlayBox(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _MapButton(
                            icon: Broken.maximize_3,
                            onPressed: () => _groupsViewKey.currentState?.fitAll(),
                          ),
                          viewSwitch,
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        }
        final overviewWidth = isWide ? math.min(width * 0.42, _kMaxOverviewWidth) : width;
        final sectionsWidth = isWide ? width - overviewWidth : width;
        final availableSectionWidth = math.min(sectionsWidth - 16.0, _kMaxSectionWidth);
        final sectionWidth = (availableSectionWidth / _kSectionWidthStep).floorToDouble() * _kSectionWidthStep;
        _updateSectionsLayout(sectionWidth, labelHeight, headerHeight);

        _OverviewLayout? overviewLayout = _overviewLayout;
        if (overviewLayout == null || overviewLayout.width != overviewWidth || overviewLayout.viewportHeight != height) {
          final weeks = _weeks;
          if (_view == MemoryMapView.months) {
            overviewLayout = _OverviewLayout.ofMonths(widget.data, overviewWidth, height);
          } else if (weeks != null) {
            overviewLayout = _OverviewLayout.ofWeeks(widget.data, weeks, overviewWidth, height);
          }
          _overviewLayout = overviewLayout;
        }

        final overviewWidget = _MemoryOverview(
          data: widget.data,
          layout: overviewLayout,
          selection: _selection,
          shownMonth: _shownMonth,
          scrollController: _overviewScrollController,
          onMonthTap: _onMonthTap,
          viewSwitch: MapOverlayBox(child: viewSwitch),
        );
        final sectionsLayout = _sectionsLayout;
        final sectionsWidget = sectionsLayout == null
            ? const SizedBox()
            : _MonthsSections(
                data: widget.data,
                layout: sectionsLayout,
                selection: _selection,
                scrollController: _scrollController,
                viewportHeight: height,
                onVisitTap: _onVisitTap,
                onZoomOut: isWide ? null : _zoomOut,
              );

        if (isWide) {
          return Row(
            children: [
              SizedBox(
                width: overviewWidth,
                child: overviewWidget,
              ),
              Expanded(child: sectionsWidget),
            ],
          );
        }
        return _PinchDetector(
          onPinch: _onPinch,
          child: Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(
                ignoring: _isZoomedIn,
                child: FadeTransition(
                  opacity: _overviewOpacity,
                  child: ScaleTransition(
                    scale: _overviewScale,
                    alignment: _zoomAlignment,
                    child: RepaintBoundary(child: overviewWidget),
                  ),
                ),
              ),
              IgnorePointer(
                ignoring: !_isZoomedIn,
                child: FadeTransition(
                  opacity: _sectionsOpacity,
                  child: ScaleTransition(
                    scale: _sectionsScale,
                    alignment: _zoomAlignment,
                    child: RepaintBoundary(child: sectionsWidget),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MemoryOverview extends StatelessWidget {
  final _MemoryData data;

  /// null while the weeks are loading.
  final _OverviewLayout? layout;
  final ValueListenable<_MemorySelection?> selection;
  final ValueListenable<int> shownMonth;
  final ScrollController scrollController;
  final void Function(int month) onMonthTap;
  final Widget viewSwitch;

  const _MemoryOverview({
    required this.data,
    required this.layout,
    required this.selection,
    required this.shownMonth,
    required this.scrollController,
    required this.onMonthTap,
    required this.viewSwitch,
  });

  @override
  Widget build(BuildContext context) {
    final layout = this.layout;
    return Stack(
      children: [
        if (layout != null)
          Positioned.fill(
            child: _OverviewCanvas(
              data: data,
              layout: layout,
              selection: selection,
              shownMonth: shownMonth,
              scrollController: scrollController,
              onMonthTap: onMonthTap,
            ),
          ),
        Positioned(
          top: 8.0,
          right: 8.0,
          child: viewSwitch,
        ),
      ],
    );
  }
}

class _MapLoading extends StatelessWidget {
  const _MapLoading();

  @override
  Widget build(BuildContext context) {
    return NBuilder(
      builder: (context, colors) => ThreeArchedCircle(
        color: colors.secondary.withOpacityExt(0.5),
        size: 48.0,
      ),
    );
  }
}

class _MapButton extends StatelessWidget {
  final IconData icon;
  final String Function()? tooltip;
  final void Function() onPressed;

  const _MapButton({
    required this.icon,
    this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return NamidaIconButton(
      icon: icon,
      iconSize: 20.0,
      tooltip: tooltip,
      onPressed: onPressed,
    );
  }
}

class _ViewSwitch extends StatelessWidget {
  final MemoryMapView view;
  final void Function(MemoryMapView view) onChanged;

  const _ViewSwitch({required this.view, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return NamidaPopupWrapper(
      childrenDefault: () => MemoryMapView.values.map(
        (e) => NamidaPopupItem(
          icon: e.toIcon(),
          title: e.toText(),
          selected: e == view,
          onTap: () => onChanged(e),
        ),
      ),
      childBuilder: (openMenu) => _MapButton(
        icon: view.toIcon(),
        tooltip: view.toText,
        onPressed: openMenu,
      ),
    );
  }
}

class _OverviewCanvas extends StatelessWidget {
  final _MemoryData data;
  final _OverviewLayout layout;
  final ValueListenable<_MemorySelection?> selection;
  final ValueListenable<int> shownMonth;
  final ScrollController scrollController;
  final void Function(int month) onMonthTap;

  const _OverviewCanvas({
    required this.data,
    required this.layout,
    required this.selection,
    required this.shownMonth,
    required this.scrollController,
    required this.onMonthTap,
  });

  @override
  Widget build(BuildContext context) {
    final artworksWidget = _OverviewArtworks(
      source: data.source,
      layout: layout,
      scrollController: scrollController,
    );
    return SmoothSingleChildScrollView(
      controller: scrollController,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) {
          final month = layout.nearestMonthTo(details.localPosition, maxDistance: 32.0);
          if (month != null) onMonthTap(month);
        },
        child: NBuilder(
          builder: (context, colors) => CustomPaint(
            painter: _OverviewPathPainter(
              layout: layout,
              lineColor: colors.onSurface.withOpacityExt(0.16),
              quietMonthColor: Color.alphaBlend(colors.onSurface.withOpacityExt(0.16), colors.scaffold),
              backgroundColor: colors.scaffold,
            ),
            child: CustomPaint(
              painter: _OverviewLinksPainter(
                layout: layout,
                selection: selection,
                color: colors.computeMemoryHighlight(),
              ),
              foregroundPainter: _OverviewFocusPainter(
                layout: layout,
                selection: selection,
                shownMonth: shownMonth,
                selectionColor: colors.computeMemoryHighlight(),
                shownMonthColor: colors.onSurface,
              ),
              child: artworksWidget,
            ),
          ),
        ),
      ),
    );
  }
}

/// weeks are hundreds of artworks, only the ones near the screen are built.
class _OverviewArtworks extends StatefulWidget {
  final _MemorySource source;
  final _OverviewLayout layout;
  final ScrollController scrollController;

  const _OverviewArtworks({required this.source, required this.layout, required this.scrollController});

  @override
  State<_OverviewArtworks> createState() => _OverviewArtworksState();
}

class _OverviewArtworksState extends State<_OverviewArtworks> {
  late _CellsRange _shownCells = _computeShownCells();

  _CellsRange _computeShownCells() {
    final scrollController = widget.scrollController;
    final scrollOffset = scrollController.hasClients ? scrollController.offset : 0.0;
    return widget.layout.cellsBetween(scrollOffset, scrollOffset + widget.layout.viewportHeight);
  }

  void _onScroll() {
    final shownCells = _computeShownCells();
    if (shownCells != _shownCells) setState(() => _shownCells = shownCells);
  }

  @override
  void initState() {
    super.initState();
    widget.scrollController.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant _OverviewArtworks oldWidget) {
    super.didUpdateWidget(oldWidget);
    _shownCells = _computeShownCells();
  }

  @override
  void dispose() {
    widget.scrollController.removeListener(_onScroll);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final layout = widget.layout;
    final items = layout.items;
    return RepaintBoundary(
      child: SizedBox(
        width: layout.width,
        height: layout.contentHeight,
        child: Stack(
          children: [
            ...layout.yearLabels.map(
              (e) => Positioned(
                left: e.left,
                top: e.top,
                child: NamidaText(
                  '${e.year}',
                  style: const NText(.small, size: .s11, weight: FontWeight.w600),
                ),
              ),
            ),
            for (int i = _shownCells.first; i < _shownCells.end; i++)
              if (items[i] case final item?)
                Positioned.fromRect(
                  key: ValueKey(i),
                  rect: layout.rectOf(i),
                  child: widget.source.toArtwork(item, layout.radii[i] * 2),
                ),
          ],
        ),
      ),
    );
  }
}

class _MonthsSections extends StatelessWidget {
  final _MemoryData data;
  final _SectionsLayout layout;
  final ValueNotifier<_MemorySelection?> selection;
  final ScrollController scrollController;
  final double viewportHeight;
  final void Function(MemoryItem item, int month) onVisitTap;
  final void Function()? onZoomOut;

  const _MonthsSections({
    required this.data,
    required this.layout,
    required this.selection,
    required this.scrollController,
    required this.viewportHeight,
    required this.onVisitTap,
    required this.onZoomOut,
  });

  String _toListensText(_MemorySelection selection) {
    final month = selection.month;
    if (month == null) return '';
    final visit = selection.item.visits.firstWhere((e) => e.month == month);
    return '${DateFormat.yMMM().format(data.map.months[month].date)} • ${lang.countListens(count: visit.listens)}';
  }

  void _playMonthOf(_MemorySelection selection) {
    final month = selection.month;
    if (month == null) return;
    final spots = data.map.months[month].spots;
    final index = spots.indexWhere((e) => identical(e.item, selection.item));
    data.source.play(index, spots.map((e) => e.item.index));
  }

  @override
  Widget build(BuildContext context) {
    final sectionsCount = data.sections.length;
    // -- enough for the last month to reach the top
    final bottomPadding = math.max(Dimensions.globalBottomPaddingTotal + _SelectionPanel.kHeight, viewportHeight - layout.extentOf(sectionsCount - 1));
    return Stack(
      children: [
        Positioned.fill(
          child: SmoothCustomScrollView(
            controller: scrollController,
            slivers: [
              SliverVariedExtentList(
                itemExtentBuilder: (i, _) => i < sectionsCount ? layout.extentOf(i) : null,
                delegate: _SectionsDelegate(
                  (context, i) => Center(
                    child: _MonthSection(
                      data: data,
                      layout: layout,
                      section: i,
                      selection: selection,
                    ),
                  ),
                  childCount: sectionsCount,
                  totalExtent: layout.offsets[sectionsCount],
                ),
              ),
              SliverPadding(padding: EdgeInsets.only(bottom: bottomPadding)),
            ],
          ),
        ),
        if (onZoomOut case final onZoomOut?)
          Positioned(
            top: 8.0,
            right: 8.0,
            child: MapOverlayBox(
              child: _MapButton(
                icon: Broken.maximize_3,
                onPressed: onZoomOut,
              ),
            ),
          ),
        Obx(
          (context) => Positioned(
            left: 0.0,
            right: 0.0,
            bottom: 0.0,
            child: _SelectionPanel(
              data: data,
              selection: selection,
              bottomPadding: Dimensions.inst.globalBottomPaddingEffectiveR - 6.0,
              fabPadding: Dimensions.inst.globalBottomPaddingFABR,
              toListensText: _toListensText,
              onPlay: _playMonthOf,
              contentBuilder: (selection, rightPadding) => _VisitsTimeline(
                data: data,
                selection: selection,
                rightPadding: rightPadding,
                onVisitTap: onVisitTap,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// the default one guesses from the built months, jumping far would stop too early.
class _SectionsDelegate extends SliverChildBuilderDelegate {
  final double totalExtent;

  const _SectionsDelegate(super.builder, {required super.childCount, required this.totalExtent});

  @override
  double? estimateMaxScrollOffset(int firstIndex, int lastIndex, double leadingScrollOffset, double trailingScrollOffset) => totalExtent;
}

class _MonthSection extends StatelessWidget {
  final _MemoryData data;
  final _SectionsLayout layout;
  final int section;
  final ValueNotifier<_MemorySelection?> selection;

  const _MonthSection({
    required this.data,
    required this.layout,
    required this.section,
    required this.selection,
  });

  static const kHeaderBaseHeight = 56.0;

  void _openMostPlayedOf(DateTime date) {
    final monthRange = DateRange.wholeDays(
      oldest: date,
      newest: DateTime(date.year, date.month + 1, 0),
    );
    data.source.openMostPlayed(monthRange);
  }

  @override
  Widget build(BuildContext context) {
    final monthPosition = data.sections[section];
    final month = data.map.months[monthPosition];
    final spots = month.spots;
    final circles = layout.months[section].circles;
    final headerHeight = layout.headerHeight;
    final songsWidget = Stack(
      children: [
        Positioned(
          left: 0.0,
          top: 0.0,
          height: headerHeight,
          child: NamidaInkWell(
            onTap: () => _openMostPlayedOf(month.date),
            borderRadius: 10.0,
            padding: const EdgeInsets.symmetric(horizontal: 10.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    NamidaText(
                      DateFormat('MMMM yyyy').format(month.date),
                      style: NText.large,
                    ),
                    const SizedBox(width: 4.0),
                    const NIcon(
                      Broken.arrow_right_3,
                      size: 16.0,
                    ),
                  ],
                ),
                NamidaText(
                  '${lang.countListens(count: month.listens)} • ${data.source.countToText(month.uniqueItems)}',
                  style: NText.small,
                ),
              ],
            ),
          ),
        ),
        for (int i = 0; i < spots.length; i++)
          _SongTile(
            source: data.source,
            item: spots[i].item,
            centerX: circles[i * 3],
            centerY: circles[i * 3 + 1] + headerHeight,
            radius: circles[i * 3 + 2],
            labelHeight: i < MemoryMonthLayout.kLabeledCount ? layout.labelHeight : 0.0,
            onTap: () => selection.value = (item: spots[i].item, month: monthPosition),
          ),
      ],
    );
    return RepaintBoundary(
      child: SizedBox(
        width: layout.width,
        height: layout.extentOf(section),
        child: NBuilder(
          builder: (context, colors) => CustomPaint(
            painter: _SectionPathPainter(
              layout: layout,
              section: section,
              color: colors.onSurface.withOpacityExt(0.18),
            ),
            child: CustomPaint(
              painter: _SelectedSongPainter(
                spots: spots,
                circles: circles,
                headerHeight: headerHeight,
                selection: selection,
                color: colors.computeMemoryHighlight(),
              ),
              child: songsWidget,
            ),
          ),
        ),
      ),
    );
  }
}

class _SongTile extends StatelessWidget {
  final _MemorySource source;
  final MemoryItem item;
  final double centerX;
  final double centerY;
  final double radius;
  final double labelHeight;
  final void Function() onTap;

  const _SongTile({
    required this.source,
    required this.item,
    required this.centerX,
    required this.centerY,
    required this.radius,
    required this.labelHeight,
    required this.onTap,
  });

  static const kLabelBaseHeight = 30.0;

  @override
  Widget build(BuildContext context) {
    final extent = radius * 2;
    final hasLabel = labelHeight > 0.0;
    final width = hasLabel ? math.max(extent, MemoryMonthLayout.kLabelWidth) : extent;
    final artworkWidget = SizedBox.square(
      dimension: extent,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          NamidaInkWell(
            onTap: onTap,
            onLongPress: () => source.openMenu(context, item),
            enableSecondaryTap: true,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(radius)),
            child: source.toArtwork(item, extent),
          ),
          if (item.cameBack)
            Positioned(
              left: radius * 1.72 - _MonthsCountBadge.kExtent / 2,
              top: radius * 0.28 - _MonthsCountBadge.kExtent / 2,
              child: IgnorePointer(child: _MonthsCountBadge(count: item.visits.length)),
            ),
        ],
      ),
    );
    return Positioned(
      left: centerX - width / 2,
      top: centerY - radius,
      width: width,
      height: extent + labelHeight,
      child: hasLabel
          ? Column(
              children: [
                artworkWidget,
                const SizedBox(height: 3.0),
                Expanded(
                  child: source.withInfo(
                    item,
                    (title, _) => NamidaText(
                      title,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const NText(.small, size: .s10),
                    ),
                  ),
                ),
              ],
            )
          : artworkWidget,
    );
  }
}

class _MonthsCountBadge extends StatelessWidget {
  final int count;

  const _MonthsCountBadge({required this.count});

  static const kExtent = 16.0;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: kExtent,
      child: NDecoratedBox(
        decoration: (colors) => BoxDecoration(
          color: colors.scaffold,
          shape: BoxShape.circle,
        ),
        child: Padding(
          padding: const EdgeInsets.all(1.5),
          child: NDecoratedBox(
            decoration: (colors) => BoxDecoration(
              color: colors.secondary,
              shape: BoxShape.circle,
            ),
            child: Padding(
              padding: const EdgeInsets.all(1.0),
              child: FittedBox(
                child: NamidaText(
                  '$count',
                  style: const NText(.small, size: .s10, weight: FontWeight.w700),
                  color: NColors.onSecondary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PanelBackground extends StatelessWidget {
  final BorderRadius borderRadius;
  final Widget child;

  const _PanelBackground({required this.borderRadius, required this.child});

  @override
  Widget build(BuildContext context) {
    return NDecoratedBox(
      decoration: (colors) => BoxDecoration(
        color: Color.alphaBlend(colors.scaffold.withOpacityExt(0.4), colors.cardTheme),
        borderRadius: borderRadius,
      ),
      child: child,
    );
  }
}

class _SelectionPanel extends StatefulWidget {
  final _MemoryData data;
  final ValueNotifier<_MemorySelection?> selection;
  final double bottomPadding;
  final double fabPadding;
  final String Function(_MemorySelection selection) toListensText;
  final void Function(_MemorySelection selection) onPlay;
  final Widget Function(_MemorySelection selection, double rightPadding) contentBuilder;

  const _SelectionPanel({
    required this.data,
    required this.selection,
    required this.bottomPadding,
    required this.fabPadding,
    required this.toListensText,
    required this.onPlay,
    required this.contentBuilder,
  });

  static const kHeight = 116.0;

  @override
  State<_SelectionPanel> createState() => _SelectionPanelState();
}

class _SelectionPanelState extends State<_SelectionPanel> {
  static const _kButtonIconSize = 22.0;

  _MemorySelection? _lastSelection; // -- kept to animate hiding

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: widget.selection,
      builder: (context, selection, _) {
        if (selection != null) _lastSelection = selection;
        final shownSelection = _lastSelection;
        if (shownSelection == null) return const SizedBox();
        final item = shownSelection.item;
        final source = widget.data.source;
        final fabPadding = widget.fabPadding;
        final contentRightPadding = fabPadding > 0.0 ? fabPadding + 24.0 : 12.0;
        final listensText = widget.toListensText(shownSelection);
        return AnimatedShow(
          show: selection != null,
          alignment: Alignment.topCenter,
          child: _PanelBackground(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(12.0.multipliedRadius),
            ),
            child: Padding(
              padding: EdgeInsets.only(top: 6.0, bottom: widget.bottomPadding),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const SizedBox(width: 6.0),
                      Expanded(
                        child: NamidaInkWell(
                          onTap: () => source.openMenu(context, item),
                          borderRadius: 12.0,
                          padding: const EdgeInsets.all(6.0),
                          child: Row(
                            children: [
                              source.toArtwork(item, 46.0),
                              const SizedBox(width: 12.0),
                              Expanded(
                                child: source.withInfo(
                                  item,
                                  (title, subtitle) => Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      NamidaText(
                                        title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: NText.medium,
                                      ),
                                      _PanelSubtitle(
                                        artist: subtitle,
                                        listens: listensText,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      NamidaIconButton(
                        horizontalPadding: 6.0,
                        verticalPadding: 8.0,
                        icon: Broken.play_circle,
                        iconSize: _kButtonIconSize,
                        tooltip: () => lang.playAll,
                        onPressed: () => widget.onPlay(shownSelection),
                      ),
                      NamidaIconButton(
                        horizontalPadding: 6.0,
                        verticalPadding: 8.0,
                        icon: Broken.close_circle,
                        iconSize: _kButtonIconSize,
                        onPressed: () => widget.selection.value = null,
                      ),
                      const SizedBox(width: 10.0),
                    ],
                  ),
                  const SizedBox(height: 4.0),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6.0),
                    child: widget.contentBuilder(shownSelection, contentRightPadding),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _VisitsTimeline extends StatelessWidget {
  final _MemoryData data;
  final _MemorySelection selection;
  final double rightPadding;
  final void Function(MemoryItem item, int month) onVisitTap;

  const _VisitsTimeline({
    required this.data,
    required this.selection,
    required this.rightPadding,
    required this.onVisitTap,
  });

  @override
  Widget build(BuildContext context) {
    final month = selection.month;
    if (month == null) return const SizedBox();
    final item = selection.item;
    final months = data.map.months;
    final axis = data.timelineAxis;
    final highlightedMonths = item.visits.map((e) => axis.indexOf(months[e.month].date)).toFixedList();
    return Padding(
      padding: EdgeInsets.only(left: 12.0, right: rightPadding),
      child: ListensTimeline(
        axis: axis,
        listens: data.source.listensOf(item),
        selectedMonth: axis.indexOf(months[month].date),
        highlightedMonths: highlightedMonths,
        onMonthTap: (axisMonth) {
          final visit = item.visits[highlightedMonths.indexOf(axisMonth)];
          onVisitTap(item, visit.month);
        },
      ),
    );
  }
}

class _PanelSubtitle extends StatelessWidget {
  final String artist;
  final String listens;

  const _PanelSubtitle({required this.artist, required this.listens});

  @override
  Widget build(BuildContext context) {
    final artistText = artist.trim();
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          if (artistText.isNotEmpty)
            Flexible(
              child: NamidaText(
                artistText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NText.small,
              ),
            ),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth),
            child: NamidaText(
              artistText.isEmpty ? listens : ' • $listens',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NText.small,
            ),
          ),
        ],
      ),
    );
  }
}

/// reports a two fingers zoom once, a scrollable below would win a normal scale gesture.
class _PinchDetector extends StatefulWidget {
  final void Function(double ratio, Offset focalPoint) onPinch;
  final Widget child;

  const _PinchDetector({required this.onPinch, required this.child});

  @override
  State<_PinchDetector> createState() => _PinchDetectorState();
}

class _PinchDetectorState extends State<_PinchDetector> {
  static const _kZoomInRatio = 1.35;
  static const _kZoomOutRatio = 0.75;

  final _pointers = <int, Offset>{};
  double? _startDistance;

  double _computeDistance() => (_pointers.values.first - _pointers.values.last).distance;

  void _onPointerDown(PointerDownEvent event) {
    _pointers[event.pointer] = event.localPosition;
    _startDistance = _pointers.length == 2 ? _computeDistance() : null;
  }

  void _onPointerMove(PointerMoveEvent event) {
    _pointers[event.pointer] = event.localPosition;
    final startDistance = _startDistance;
    if (startDistance == null || startDistance == 0.0) return;
    final ratio = _computeDistance() / startDistance;
    if (ratio > _kZoomOutRatio && ratio < _kZoomInRatio) return;
    _startDistance = null;
    widget.onPinch(ratio, (_pointers.values.first + _pointers.values.last) / 2);
  }

  void _onPointerEnd(PointerEvent event) {
    _pointers.remove(event.pointer);
    _startDistance = null;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerEnd,
      onPointerCancel: _onPointerEnd,
      child: widget.child,
    );
  }
}

class _OverviewPathPainter extends CustomPainter {
  final _OverviewLayout layout;
  final Color lineColor;
  final Color quietMonthColor;
  final Color backgroundColor;

  const _OverviewPathPainter({
    required this.layout,
    required this.lineColor,
    required this.quietMonthColor,
    required this.backgroundColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..color = lineColor;
    canvas.drawPath(layout.path, linePaint);

    final backgroundPaint = Paint()..color = backgroundColor;
    final quietMonthPaint = Paint()..color = quietMonthColor;
    final radii = layout.radii;
    for (int i = 0; i < radii.length; i++) {
      final center = layout.cellCenterOf(i);
      canvas.drawCircle(center, radii[i] + math.min(2.0, radii[i] * 0.2), backgroundPaint);
      canvas.drawCircle(center, radii[i], quietMonthPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _OverviewPathPainter oldDelegate) {
    return oldDelegate.layout != layout || oldDelegate.lineColor != lineColor || oldDelegate.quietMonthColor != quietMonthColor || oldDelegate.backgroundColor != backgroundColor;
  }
}

class _OverviewLinksPainter extends CustomPainter {
  final _OverviewLayout layout;
  final ValueListenable<_MemorySelection?> selection;
  final Color color;

  const _OverviewLinksPainter({required this.layout, required this.selection, required this.color}) : super(repaint: selection);

  @override
  void paint(Canvas canvas, Size size) {
    final visits = selection.value?.item.visits;
    if (visits == null) return;
    final path = Path();
    Offset previousCenter = layout.centerOf(visits[0].month);
    path.moveTo(previousCenter.dx, previousCenter.dy);
    for (int i = 1; i < visits.length; i++) {
      final center = layout.centerOf(visits[i].month);
      final line = center - previousCenter;
      final distance = line.distance;
      final side = i.isOdd ? 1.0 : -1.0;
      final bend = Offset(line.dy, -line.dx) / distance * math.min(distance * 0.3, 70.0) * side;
      final middle = (center + previousCenter) / 2 + bend;
      path.quadraticBezierTo(middle.dx, middle.dy, center.dx, center.dy);
      previousCenter = center;
    }
    final linkPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    canvas.drawPath(path, linkPaint);
  }

  @override
  bool shouldRepaint(covariant _OverviewLinksPainter oldDelegate) {
    return oldDelegate.layout != layout || oldDelegate.color != color;
  }
}

class _OverviewFocusPainter extends CustomPainter {
  final _OverviewLayout layout;
  final ValueListenable<_MemorySelection?> selection;
  final ValueListenable<int> shownMonth;
  final Color selectionColor;
  final Color shownMonthColor;

  _OverviewFocusPainter({
    required this.layout,
    required this.selection,
    required this.shownMonth,
    required this.selectionColor,
    required this.shownMonthColor,
  }) : super(repaint: Listenable.merge([selection, shownMonth]));

  @override
  void paint(Canvas canvas, Size size) {
    final shownMonth = this.shownMonth.value;
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    double shownMonthRingOffset = 1.0;
    final visits = selection.value?.item.visits;
    if (visits != null) {
      ringPaint.color = selectionColor;
      for (final visit in visits) {
        if (visit.month == shownMonth) shownMonthRingOffset = 3.0;
        canvas.drawCircle(layout.centerOf(visit.month), layout.radiusOf(visit.month) + 1.0, ringPaint);
      }
    }

    ringPaint.color = shownMonthColor;
    canvas.drawCircle(layout.centerOf(shownMonth), layout.radiusOf(shownMonth) + shownMonthRingOffset, ringPaint);
  }

  @override
  bool shouldRepaint(covariant _OverviewFocusPainter oldDelegate) {
    return oldDelegate.layout != layout || oldDelegate.selectionColor != selectionColor || oldDelegate.shownMonthColor != shownMonthColor;
  }
}

class _SectionPathPainter extends CustomPainter {
  final _SectionsLayout layout;
  final int section;
  final Color color;

  const _SectionPathPainter({required this.layout, required this.section, required this.color});

  static const _kDotsSpacing = 9.0;

  @override
  void paint(Canvas canvas, Size size) {
    final center = layout.centerOf(section);
    final dots = <Offset>[];

    void addDotsTo(int otherSection) {
      if (otherSection < 0 || otherSection >= layout.months.length) return;
      final sectionsDistance = layout.offsets[otherSection] - layout.offsets[section];
      final otherCenter = layout.centerOf(otherSection) + Offset(0.0, sectionsDistance);
      final line = otherCenter - center;
      final step = line / line.distance * _kDotsSpacing;
      Offset dot = center;
      while (dot.dy >= 0.0 && dot.dy <= size.height) {
        dots.add(dot);
        dot += step;
      }
    }

    addDotsTo(section - 1);
    addDotsTo(section + 1);
    final dotsPaint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.0
      ..color = color;
    canvas.drawPoints(ui.PointMode.points, dots, dotsPaint);
  }

  @override
  bool shouldRepaint(covariant _SectionPathPainter oldDelegate) {
    return oldDelegate.layout != layout || oldDelegate.section != section || oldDelegate.color != color;
  }
}

class _SelectedSongPainter extends CustomPainter {
  final List<MemorySpot> spots;
  final Float64List circles;
  final double headerHeight;
  final ValueListenable<_MemorySelection?> selection;
  final Color color;

  const _SelectedSongPainter({
    required this.spots,
    required this.circles,
    required this.headerHeight,
    required this.selection,
    required this.color,
  }) : super(repaint: selection);

  @override
  void paint(Canvas canvas, Size size) {
    final selectedItem = selection.value?.item;
    if (selectedItem == null) return;
    final index = spots.indexWhere((e) => identical(e.item, selectedItem));
    if (index == -1) return;
    final center = Offset(circles[index * 3], circles[index * 3 + 1] + headerHeight);
    final radius = circles[index * 3 + 2];
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..color = color;
    canvas.drawCircle(center, radius + 1.0, ringPaint);
  }

  @override
  bool shouldRepaint(covariant _SelectedSongPainter oldDelegate) {
    return oldDelegate.circles != circles || oldDelegate.color != color;
  }
}

class _VideoInfoBuilder extends StatefulWidget {
  final String videoId;
  final bool canFetchMissing;
  final Widget Function(String title, String subtitle) builder;

  const _VideoInfoBuilder({
    super.key,
    required this.videoId,
    required this.canFetchMissing,
    required this.builder,
  });

  @override
  State<_VideoInfoBuilder> createState() => _VideoInfoBuilderState();
}

class _VideoInfoBuilderState extends State<_VideoInfoBuilder> {
  late final _infoFetcher = VideoCardInfoFetcherWrapper(
    this,
    fetchExtraDetails: false,
    networkFetchDelay: const Duration(milliseconds: 500),
  );

  @override
  void initState() {
    super.initState();
    _infoFetcher.reset(widget.videoId);
    _infoFetcher.fetchMissing(preferFetchNewInfo: widget.canFetchMissing);
  }

  @override
  Widget build(BuildContext context) {
    final title = _infoFetcher.videoTitle ?? widget.videoId;
    final channelName = _infoFetcher.videoChannel ?? '';
    return widget.builder(title, channelName);
  }
}

sealed class _MemorySource {
  const _MemorySource();

  String countToText(int count);
  List<int> listensOf(MemoryItem item);
  Widget toArtwork(MemoryItem item, double extent);
  IconData get missingArtworkIcon;

  /// only what is already saved is loaded without [canFetchMissing].
  Future<ui.ImmutableBuffer?> loadArtwork(MemoryItem item, {required bool canFetchMissing});

  /// null when it never gets edited.
  String? artworkPathOf(MemoryItem item);
  Widget withInfo(MemoryItem item, Widget Function(String title, String subtitle) builder, {bool canFetchMissing = true});
  void openMenu(BuildContext context, MemoryItem item);
  void openMostPlayed(DateRange dateRange);
  void play(int index, Iterable<int> items);

  /// [position] is an empty widget where the menu should open.
  void openGroupMenu(BuildContext position, Iterable<int> items);
}

class _TracksMemorySource extends _MemorySource {
  final List<Track> _tracks;

  const _TracksMemorySource(this._tracks);

  @override
  String countToText(int count) => count.displayTrackKeyword;

  @override
  List<int> listensOf(MemoryItem item) => HistoryController.inst.topTracksMapListens.value[_tracks[item.index]] ?? const [];

  @override
  Widget toArtwork(MemoryItem item, double extent) {
    final track = _tracks[item.index];
    final pathToImage = track.pathToImage;
    return ArtworkWidget(
      key: Key(pathToImage),
      track: track,
      path: pathToImage,
      thumbnailSize: extent,
      forceSquared: true,
      isCircle: true,
      borderRadius: 0.0,
      blur: 0.0,
      iconSize: extent * 0.4,
    );
  }

  @override
  IconData get missingArtworkIcon => Broken.musicnote;

  @override
  Future<ui.ImmutableBuffer?> loadArtwork(MemoryItem item, {required bool canFetchMissing}) async {
    final track = _tracks[item.index];
    final pathToImage = track.pathToImage;
    if (!canFetchMissing) {
      final bytes = Indexer.inst.artworksBytesMap[pathToImage];
      return bytes == null ? await ui.ImmutableBuffer.fromFilePath(pathToImage) : await ui.ImmutableBuffer.fromUint8List(bytes);
    }
    final buffer = await PipController.getArtworkBuffer(track);
    if (buffer != null) return buffer;
    final thumbnail = await ThumbnailManager.inst.getYoutubeThumbnailFromCache(id: track.youtubeID, type: ThumbnailType.video);
    final fallbackPath = thumbnail?.path ?? Indexer.inst.getFallbackFolderArtworkPath(folder: track.folder);
    return fallbackPath == null ? null : await ui.ImmutableBuffer.fromFilePath(fallbackPath);
  }

  @override
  String? artworkPathOf(MemoryItem item) => _tracks[item.index].pathToImage;

  @override
  Widget withInfo(MemoryItem item, Widget Function(String title, String subtitle) builder, {bool canFetchMissing = true}) {
    final trExt = _tracks[item.index].toTrackExt();
    return builder(trExt.title, trExt.displayArtist());
  }

  @override
  void openMenu(BuildContext context, MemoryItem item) => NamidaDialogs.inst.showTrackDialog(_tracks[item.index], source: QueueSource.mostPlayed);

  @override
  void openMostPlayed(DateRange dateRange) => NamidaOnTaps.inst.onMostPlayedPlaylistTap(mptr: MostPlayedTimeRange.custom, dateCustom: dateRange);

  @override
  void play(int index, Iterable<int> items) {
    final tracks = items.map((e) => _tracks[e]).toFixedList();
    Player.inst.playOrPause(index, tracks, QueueSource.mostPlayed);
  }

  @override
  void openGroupMenu(BuildContext position, Iterable<int> items) {
    final tracks = items.map((e) => _tracks[e]).toFixedList();
    showGeneralPopupDialog(
      tracks,
      lang.playedTogether,
      tracks.displayTrackKeyword,
      QueueSource.mostPlayed,
      thirdLineText: tracks[0].title,
    );
  }
}

class _VideosMemorySource extends _MemorySource {
  final List<String> _videoIds;

  const _VideosMemorySource(this._videoIds);

  @override
  String countToText(int count) => count.displayVideoKeyword;

  @override
  List<int> listensOf(MemoryItem item) => YoutubeHistoryController.inst.topTracksMapListens.value[_videoIds[item.index]] ?? const [];

  @override
  Widget toArtwork(MemoryItem item, double extent) {
    final videoId = _videoIds[item.index];
    return YoutubeThumbnail(
      key: Key(videoId),
      videoId: videoId,
      type: ThumbnailType.video,
      width: extent,
      height: extent,
      isCircle: true,
      blur: 0.0,
      iconSize: extent * 0.4,
      isImportantInCache: false,
    );
  }

  @override
  IconData get missingArtworkIcon => Broken.video;

  @override
  Future<ui.ImmutableBuffer?> loadArtwork(MemoryItem item, {required bool canFetchMissing}) async {
    final videoId = _videoIds[item.index];
    final buffer = await PipController.getArtworkBuffer(YoutubeID(id: videoId, playlistID: null), allowVideoFrame: false);
    if (buffer != null || !canFetchMissing) return buffer;
    var file = await ThumbnailManager.inst.getLowResYoutubeVideoThumbnail(videoId);
    file ??= await ThumbnailManager.inst.getCachedVideoFrame(videoId);
    return file == null ? null : await ui.ImmutableBuffer.fromFilePath(file.path);
  }

  @override
  String? artworkPathOf(MemoryItem item) => null;

  @override
  Widget withInfo(MemoryItem item, Widget Function(String title, String subtitle) builder, {bool canFetchMissing = true}) {
    final videoId = _videoIds[item.index];
    return _VideoInfoBuilder(
      key: ValueKey(videoId),
      videoId: videoId,
      canFetchMissing: canFetchMissing,
      builder: builder,
    );
  }

  @override
  void openMenu(BuildContext context, MemoryItem item) {
    final videoId = _videoIds[item.index];
    final videoMenu = NamidaPopupWrapper(
      childrenDefault: () async {
        final infoUtils = YoutubeInfoController.utils;
        final (channelId, videoTitle) = await (infoUtils.getVideoChannelID(videoId), infoUtils.getVideoName(videoId)).wait;
        return YTUtils.getVideoCardMenuItems(
          queueSource: QueueSourceYoutubeID.ytMostPlayed,
          downloadIndex: null,
          totalLength: null,
          streamInfoItem: null,
          videoId: videoId,
          channelID: channelId,
          playlistID: null,
          idsNamesLookup: {videoId: videoTitle},
        );
      },
    );
    videoMenu.showPopupMenu(context);
  }

  @override
  void openMostPlayed(DateRange dateRange) => YTUtils.onYoutubeMostPlayedPlaylistTap(mptr: MostPlayedTimeRange.custom, dateCustom: dateRange);

  @override
  void play(int index, Iterable<int> items) {
    final videos = items.map((e) => YoutubeID(id: _videoIds[e], playlistID: null)).toFixedList();
    YTUtils.expandMiniplayer();
    Player.inst.playOrPause(index, videos, QueueSourceYoutubeID.ytMostPlayed);
  }

  @override
  void openGroupMenu(BuildContext position, Iterable<int> items) {
    final videos = items.map((e) => YoutubeID(id: _videoIds[e], playlistID: null)).toFixedList();
    final videosMenu = NamidaPopupWrapper(
      childrenDefault: () => YTUtils.getVideosMenuItems(
        queueSource: QueueSourceYoutubeID.ytMostPlayed,
        context: position,
        videos: videos,
        playlistName: '',
      ),
    );
    videosMenu.showPopupMenu(position);
  }
}

extension _MemoryColors on NColorsData {
  /// opaque, lines and rings of it overlap.
  Color computeMemoryHighlight() => Color.alphaBlend(secondary.withOpacityExt(0.6), scaffold);
}

class _MemoryData {
  final MemoryMap map;
  final MemoryListens packedListens;
  final _MemorySource source;

  /// positions of the months that have songs to show.
  final List<int> sections;

  /// -1 for months without songs to show.
  final Int32List sectionOfMonth;

  _MemoryData._(this.map, this.packedListens, this.source, this.sections, this.sectionOfMonth);

  late final timelineAxis = ListensTimelineAxis.between(map.months.first.date, map.months.last.date);

  factory _MemoryData.of(MemoryMap map, MemoryListens packedListens, _MemorySource source) {
    final months = map.months;
    final sections = <int>[];
    final sectionOfMonth = Int32List(months.length);
    for (int i = 0; i < months.length; i++) {
      if (months[i].spots.isEmpty) {
        sectionOfMonth[i] = -1;
        continue;
      }
      sectionOfMonth[i] = sections.length;
      sections.add(i);
    }
    return _MemoryData._(map, packedListens, source, sections, sectionOfMonth);
  }

  late final _placedItems = {
    for (final month in map.months)
      for (final spot in month.spots) spot.item.index: spot.item,
  };

  MemoryItem itemOf(int index) => _placedItems[index] ??= MemoryItem.unplaced(index);

  List<List<int>> computeSectionsListens() => sections.map((e) => map.months[e].spots.map((spot) => spot.listens).toFixedList()).toFixedList();

  /// the newest one when [date] is null.
  int nearestMonthWithSpots(DateTime? date) {
    if (date == null) return sections.last;
    int nearestMonth = sections[0];
    Duration? nearestDistance;
    for (final month in sections) {
      final distance = map.months[month].date.difference(date).abs();
      if (nearestDistance != null && distance >= nearestDistance) continue;
      nearestDistance = distance;
      nearestMonth = month;
    }
    return nearestMonth;
  }
}

class _OverviewLayout {
  final double width;
  final double viewportHeight;
  final double contentHeight;
  final Path path;
  final List<_YearLabel> yearLabels;

  /// x, y of each circle.
  final Float64List _centers;
  final Float64List radii;

  /// null for quiet ones.
  final List<MemoryItem?> items;

  /// month opened by each circle, -1 for quiet ones.
  final Int32List _cellsMonths;
  final Int32List _cellOfMonth;

  const _OverviewLayout._({
    required this.width,
    required this.viewportHeight,
    required this.contentHeight,
    required this.path,
    required this.yearLabels,
    required this._centers,
    required this.radii,
    required this.items,
    required this._cellsMonths,
    required this._cellOfMonth,
  });

  static const _kLeftPadding = 40.0;
  static const _kRightPadding = 36.0;
  static const _kTopPadding = 28.0;
  static const _kBottomPadding = Dimensions.globalBottomPaddingTotal;
  static const _kMinRowExtent = 54.0;
  static const _kMaxRowExtent = 92.0;
  static const _kWeekMinExtent = 31.0;
  static const _kWeeksRowExtent = 36.0;

  factory _OverviewLayout.ofMonths(_MemoryData data, double width, double viewportHeight) {
    final map = data.map;
    final months = map.months;
    final years = map.years;
    final rowExtent = _yearRowExtentOf(years.length, viewportHeight);
    final monthExtent = (width - _kLeftPadding - _kRightPadding) / 11;
    final maxRadius = math.min(monthExtent * 0.48, rowExtent * 0.3);

    final centers = Float64List(months.length * 2);
    final radii = Float64List(months.length);
    final items = List<MemoryItem?>.filled(months.length, null);
    final cellsMonths = Int32List(months.length);
    final cellOfMonth = Int32List(months.length);
    int row = 0;
    for (int i = 0; i < months.length; i++) {
      final month = months[i];
      final date = month.date;
      if (years[row] != date.year) row++;
      final column = row.isOdd ? 12 - date.month : date.month - 1;
      final item = month.spots.firstOrNull?.item;
      centers[i * 2] = _kLeftPadding + column * monthExtent;
      centers[i * 2 + 1] = _yearRowCenterOf(row, rowExtent);
      radii[i] = _radiusOf(maxRadius, item, month.listens / map.maxMonthListens);
      items[i] = item;
      cellsMonths[i] = item == null ? -1 : i;
      cellOfMonth[i] = i;
    }
    return _OverviewLayout._(
      width: width,
      viewportHeight: viewportHeight,
      contentHeight: math.max(viewportHeight, _kTopPadding + rowExtent * years.length + _kBottomPadding),
      path: _buildPath(years.length, (row) => _yearRowCenterOf(row, rowExtent), width, 34.0),
      yearLabels: List.generate(
        years.length,
        (row) => (year: years[row], left: 14.0, top: _yearRowCenterOf(row, rowExtent) - rowExtent * 0.5),
        growable: false,
      ),
      centers: centers,
      radii: radii,
      items: items,
      cellsMonths: cellsMonths,
      cellOfMonth: cellOfMonth,
    );
  }

  factory _OverviewLayout.ofWeeks(_MemoryData data, List<MemoryWeek> weeks, double width, double viewportHeight) {
    final rowWidth = width - _kLeftPadding - _kRightPadding;
    final columns = rowWidth ~/ _kWeekMinExtent + 1;
    final weekExtent = rowWidth / (columns - 1);
    final rowsCount = (weeks.length / columns).ceil();
    double rowCenterOf(int row) => _kTopPadding + _kWeeksRowExtent * (row + 0.6);

    int maxWeekListens = 1;
    for (final week in weeks) {
      if (week.listens > maxWeekListens) maxWeekListens = week.listens;
    }
    final centers = Float64List(weeks.length * 2);
    final radii = Float64List(weeks.length);
    final items = List<MemoryItem?>.filled(weeks.length, null);
    final cellsMonths = Int32List(weeks.length);
    final yearLabels = <_YearLabel>[];
    for (int i = 0; i < weeks.length; i++) {
      final week = weeks[i];
      final date = week.date;
      final item = week.topItem;
      final row = i ~/ columns;
      final column = row.isOdd ? columns - 1 - i % columns : i % columns;
      final rowCenter = rowCenterOf(row);
      centers[i * 2] = _kLeftPadding + column * weekExtent;
      centers[i * 2 + 1] = rowCenter;
      radii[i] = _radiusOf(weekExtent * 0.46, item, week.listens / maxWeekListens);
      items[i] = item;
      cellsMonths[i] = item == null ? -1 : data.nearestMonthWithSpots(DateTime(date.year, date.month));
      if (yearLabels.lastOrNull?.year != date.year) {
        yearLabels.add((year: date.year, left: 4.0, top: rowCenter - _kWeeksRowExtent * 0.5));
      }
    }

    final months = data.map.months;
    final cellOfMonth = Int32List(months.length);
    for (int i = 0; i < months.length; i++) {
      final daysFromStart = months[i].date.difference(weeks[0].date).inDays + 14;
      cellOfMonth[i] = math.min(daysFromStart ~/ 7, weeks.length - 1);
    }
    return _OverviewLayout._(
      width: width,
      viewportHeight: viewportHeight,
      contentHeight: math.max(viewportHeight, _kTopPadding + _kWeeksRowExtent * rowsCount + _kBottomPadding),
      path: _buildPath(rowsCount, rowCenterOf, width, _kWeeksRowExtent * 0.5),
      yearLabels: yearLabels,
      centers: centers,
      radii: radii,
      items: items,
      cellsMonths: cellsMonths,
      cellOfMonth: cellOfMonth,
    );
  }

  static double _radiusOf(double maxRadius, MemoryItem? item, double listensShare) {
    return item == null ? maxRadius * 0.3 : maxRadius * (0.75 + 0.25 * math.sqrt(listensShare));
  }

  static double _yearRowExtentOf(int rowsCount, double viewportHeight) {
    final fittingRowExtent = (viewportHeight - _kTopPadding - _kBottomPadding) / rowsCount;
    return fittingRowExtent.clamp(_kMinRowExtent, _kMaxRowExtent);
  }

  static double _yearRowCenterOf(int row, double rowExtent) => _kTopPadding + rowExtent * (row + 0.6);

  static Path _buildPath(int rowsCount, double Function(int row) rowCenterOf, double width, double turnExtent) {
    const startX = _kLeftPadding;
    final endX = width - _kRightPadding;
    final path = Path();
    path.moveTo(startX, rowCenterOf(0));
    for (int row = 0; row < rowsCount; row++) {
      final rowCenter = rowCenterOf(row);
      final rowEndX = row.isOdd ? startX : endX;
      path.lineTo(rowEndX, rowCenter);
      if (row == rowsCount - 1) break;
      final nextRowCenter = rowCenterOf(row + 1);
      final bend = row.isOdd ? -turnExtent : turnExtent;
      path.cubicTo(rowEndX + bend, rowCenter, rowEndX + bend, nextRowCenter, rowEndX, nextRowCenter);
    }
    return path;
  }

  Offset cellCenterOf(int cell) => Offset(_centers[cell * 2], _centers[cell * 2 + 1]);

  Rect rectOf(int cell) => Rect.fromCircle(center: cellCenterOf(cell), radius: radii[cell]);

  Offset centerOf(int month) => cellCenterOf(_cellOfMonth[month]);

  double radiusOf(int month) => radii[_cellOfMonth[month]];

  /// a bit more on both sides.
  _CellsRange cellsBetween(double top, double bottom) {
    const margin = _kMaxRowExtent;
    int first = 0;
    while (first < items.length && _centers[first * 2 + 1] < top - margin) {
      first++;
    }
    int end = first;
    while (end < items.length && _centers[end * 2 + 1] <= bottom + margin) {
      end++;
    }
    return (first: first, end: end);
  }

  int? nearestMonthTo(Offset position, {required double maxDistance}) {
    int? nearestMonth;
    double nearestDistance = maxDistance;
    for (int i = 0; i < _cellsMonths.length; i++) {
      final month = _cellsMonths[i];
      if (month == -1) continue;
      final distance = (cellCenterOf(i) - position).distance;
      if (distance >= nearestDistance) continue;
      nearestDistance = distance;
      nearestMonth = month;
    }
    return nearestMonth;
  }
}

class _SectionsLayout {
  final List<MemoryMonthLayout> months;
  final double width;
  final double headerHeight;
  final double labelHeight;

  /// top of each section, and the end of the last one.
  final Float64List offsets;

  _SectionsLayout(this.months, this.width, this.headerHeight, this.labelHeight) : offsets = Float64List(months.length + 1) {
    double offset = 0.0;
    for (int i = 0; i < months.length; i++) {
      offsets[i] = offset;
      offset += headerHeight + months[i].height + _kBottomPadding;
    }
    offsets[months.length] = offset;
  }

  static const _kBottomPadding = 36.0;

  double extentOf(int section) => offsets[section + 1] - offsets[section];

  /// middle of the circles, relative to the top left of the section.
  Offset centerOf(int section) => Offset(
    MemoryMonthLayout.centerOf(section, width),
    headerHeight + months[section].height / 2,
  );

  int sectionAt(double offset) {
    int low = 0;
    int high = months.length - 1;
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      if (offsets[middle] <= offset) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return low;
  }
}

typedef _YearLabel = ({int year, double left, double top});
typedef _CellsRange = ({int first, int end});

/// month is null for a song selected in the groups.
typedef _MemorySelection = ({MemoryItem item, int? month});

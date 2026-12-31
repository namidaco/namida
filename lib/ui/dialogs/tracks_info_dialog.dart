// by claude
import 'dart:async';

import 'package:flutter/material.dart';

import 'package:intl/intl.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

import 'package:namida/base/tracks_search_wrapper.dart';
import 'package:namida/class/route.dart';
import 'package:namida/class/track.dart';
import 'package:namida/class/tracks_info.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/indexer_controller.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/controller/time_ago_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/functions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/namida_converter_ext.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/packages/three_arched_circle.dart';
import 'package:namida/ui/dialogs/common_dialogs.dart';
import 'package:namida/ui/dialogs/edit_tags_dialog.dart';
import 'package:namida/ui/dialogs/general_popup_dialog.dart';
import 'package:namida/ui/dialogs/track_listens_dialog.dart';
import 'package:namida/ui/pages/memory_map_page.dart';
import 'package:namida/ui/widgets/artwork.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/library/multi_artwork_container.dart';
import 'package:namida/ui/widgets/stats_charts.dart';
import 'package:namida/ui/widgets/stats_widgets.dart';

const kTracksInfoArtworkSize = 100.0;

/// [hasOwnOrder] when the order of the tracks means something (a playlist, a queue, an album).
/// [withListens] is off for the whole library, the stats page is about its listens.
void showTracksInfoDialog({
  required List<Track> tracks,
  required String title,
  required String? playlistName,
  required bool hasOwnOrder,
  bool withListens = true,
  required Widget artwork,
  required Color colorScheme,
}) {
  final contentKey = GlobalKey<_TracksInfoContentState>();
  NamidaNavigator.inst.navigateDialog(
    colorScheme: colorScheme,
    dialogBuilder: (theme) => CustomBlurryDialog(
      theme: theme,
      horizontalInset: 32.0,
      verticalInset: 86.0,
      contentPadding: const EdgeInsets.symmetric(vertical: 14.0),
      normalTitleStyle: true,
      title: lang.tracksInfo,
      icon: Broken.info_circle,
      trailingWidgets: [
        NBuilder(
          builder: (context, colors) => NamidaIconButton(
            icon: Broken.share,
            iconSize: 22.0,
            iconColor: NColors.fixed(colors.primary),
            tooltip: () => lang.share,
            onPressed: () => contentKey.currentState?._shareAll(),
          ),
        ),
      ],
      child: SizedBox(
        height: namida.height * 0.7,
        child: _TracksInfoContent(
          key: contentKey,
          tracks: tracks,
          title: title,
          playlistName: playlistName,
          hasOwnOrder: hasOwnOrder,
          withListens: withListens,
          artwork: artwork,
        ),
      ),
    ),
  );
}

void showLibraryTracksInfoDialog() {
  final tracks = Indexer.inst.tracksInfoList.value;
  if (tracks.isEmpty) return;
  showTracksInfoDialog(
    tracks: tracks,
    title: lang.library,
    playlistName: null,
    hasOwnOrder: false,
    withListens: false,
    artwork: MultiArtworkContainer(
      heroTag: 'library_tracks_info',
      size: kTracksInfoArtworkSize,
      tracks: tracks.toImageTracks(),
      margin: EdgeInsets.zero,
    ),
    colorScheme: CurrentColor.inst.color,
  );
}

/// a popup for only the tracks behind a value of a chart or a tag.
void showTracksOfValueDialog(String value, String label, List<Track> tracks) {
  final source = QueueSource.others(value);
  if (tracks.length == 1) {
    NamidaDialogs.inst.showTrackDialog(tracks[0], source: source);
    return;
  }
  showGeneralPopupDialog(
    tracks,
    value,
    [tracks.displayTrackKeyword, tracks.totalDurationFormatted].join(' - '),
    source,
    thirdLineText: label,
    extractColor: false,
    forceSquared: true,
  );
}

/// [toTrailingText] is shown at the end of a row.
void showTracksValuesDialog<K>({
  required String title,
  required IconData icon,
  required TracksInfoGroup<K> group,
  required String Function(K key) toText,
  bool isNameFirst = false,
  String Function(K key)? toTrailingText,
}) {
  NamidaNavigator.inst.navigateDialog(
    dialog: _ValuesDialog(
      title: title,
      icon: icon,
      group: group,
      toText: toText,
      isNameFirst: isNameFirst,
      toTrailingText: toTrailingText,
    ),
  );
}

class _TracksInfoContent extends StatefulWidget {
  final List<Track> tracks;
  final String title;
  final String? playlistName;
  final bool hasOwnOrder;
  final bool withListens;
  final Widget artwork;

  const _TracksInfoContent({
    super.key,
    required this.tracks,
    required this.title,
    required this.playlistName,
    required this.hasOwnOrder,
    required this.withListens,
    required this.artwork,
  });

  @override
  State<_TracksInfoContent> createState() => _TracksInfoContentState();
}

class _TracksInfoContentState extends State<_TracksInfoContent> {
  TracksInfo? _info;

  // -- kept between rebuilds, charts replay their animation for new data
  List<Widget> _sections = const [];

  int _lastComputeId = 0;
  Timer? _recomputeTimer;
  late int _userStatsHash;
  bool _isSharingAll = false;

  @override
  void initState() {
    super.initState();
    _userStatsHash = TracksInfo.computeUserStatsHash(widget.tracks);
    _compute();
    Indexer.inst.tracksInfoList.addListener(_scheduleRecompute);
    Indexer.inst.trackStatsMap.addListener(_onTrackStatsChanged);
  }

  @override
  void dispose() {
    Indexer.inst.tracksInfoList.removeListener(_scheduleRecompute);
    Indexer.inst.trackStatsMap.removeListener(_onTrackStatsChanged);
    _recomputeTimer?.cancel();
    super.dispose();
  }

  void _scheduleRecompute() {
    _recomputeTimer?.cancel();
    _recomputeTimer = Timer(const Duration(milliseconds: 300), _compute);
  }

  void _onTrackStatsChanged() {
    final newHash = TracksInfo.computeUserStatsHash(widget.tracks);
    if (newHash == _userStatsHash) return;
    _userStatsHash = newHash;
    _scheduleRecompute();
  }

  Future<void> _compute() async {
    final computeId = ++_lastComputeId;
    final info = await TracksInfo.compute(
      widget.tracks,
      playlistName: widget.playlistName,
      hasOwnOrder: widget.hasOwnOrder,
      withListens: widget.withListens,
    );
    if (!mounted || computeId != _lastComputeId) return;
    final sections = _createSections(info);
    refreshState(() {
      _info = info;
      _sections = sections;
    });
  }

  Future<void> _shareAll() async {
    final info = _info;
    if (info == null || _isSharingAll) return;
    _isSharingAll = true;
    final width = context.size!.width;
    final boundaries = <GlobalKey>[];
    final cards = StatsExportOffstage(
      width: width,
      child: StatsExportScope(
        boundaries: boundaries,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            StatsChartCard(
              title: lang.tracksInfo,
              icon: Broken.info_circle,
              childPadding: const EdgeInsets.symmetric(vertical: 8.0),
              child: _TopSection(
                title: widget.title,
                artwork: widget.artwork,
                info: info,
              ),
            ),
            ..._sections,
          ],
        ),
      ),
    );
    final themedCards = NamidaNavigator.inst.captureDialogTheme(context, cards);
    final entry = OverlayEntry(builder: (context) => themedCards);
    Overlay.of(context).insert(entry);
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final paths = await StatsExport.capture(boundaries, (i) => 'namida_tracks_info_${timestamp}_${i + 1}.png');
    entry.remove();
    entry.dispose();
    _isSharingAll = false;
    await StatsExport.share(paths);
  }

  List<Widget> _createSections(TracksInfo info) {
    final listens = info.listens;
    final hasLosslessShare = info.losslessTracks.isNotEmpty && info.lossyTracks.isNotEmpty;
    return [
      if (listens.totalListens > 0) _ListensSection(title: widget.title, info: info),
      if (listens.listensPerDay.length > 1) _ListensTimelineSection(listens: listens),
      if (listens.totalListens > 1) _ListeningClockSection(listens: listens),
      _StandoutsSection(info: info),
      if (listens.forgottenTracks.isNotEmpty) ForgottenTracksCard(forgottenTracks: listens.forgottenTracks),
      if (info.tempoFlow.isNotEmpty) _TempoFlowSection(info: info),
      if (info.sharingPlaylists.isNotEmpty) _SharingPlaylistsSection(playlists: info.sharingPlaylists),
      if (info.decades.hasMultipleValues)
        _ColumnsSection(
          title: lang.year,
          subtitle: _rangeTextOf(info.years),
          icon: Broken.cake,
          group: info.decades,
          toColumnText: _decadeText,
          toText: _decadeText,
        ),
      if (info.genres.hasMultipleValues)
        _RankSection(
          title: lang.genres,
          icon: MediaType.genre.toIcon(),
          group: info.genres,
          toText: _sameText,
          isNameFirst: true,
        ),
      if (info.artists.hasMultipleValues)
        _RankSection(
          title: lang.artists,
          icon: MediaType.artist.toIcon(),
          group: info.artists,
          toText: _artistText,
          isNameFirst: true,
        ),
      if (info.albums.hasMultipleValues)
        _RankSection(
          title: lang.albums,
          icon: MediaType.album.toIcon(),
          group: info.albums,
          toText: _albumText,
          isNameFirst: true,
        ),
      if (info.tempoRanges.hasMultipleValues)
        _ColumnsSection(
          title: TagField.bpm.toText(),
          subtitle: _rangeTextOf(info.bpms),
          icon: TagField.bpm.toIcon(),
          group: info.tempoRanges,
          toColumnText: _numberText,
          toText: _tempoRangeText,
        ),
      if (info.musicalKeys.hasMultipleValues)
        _RankSection(
          title: TagField.musicalKey.toText(),
          icon: TagField.musicalKey.toIcon(),
          group: info.musicalKeys,
          toText: _sameText,
        ),
      if (info.formats.hasMultipleValues || info.audioQualities.hasMultipleValues || hasLosslessShare) _AudioSection(info: info),
      if (_MissingSection.hasMissing(info)) _MissingSection(info: info),
      ..._kLongTextFields
          .where((field) => _isLongText(info.tags[field]!))
          .map(
            (field) => _LongTextSection(
              field: field,
              group: info.tags[field]!,
              tracksCount: info.libraryTracksCount,
            ),
          ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    return SmoothCustomScrollView(
      slivers: [
        SuperSliverList.list(
          children: [
            const SizedBox(height: 12.0),
            _TopSection(
              title: widget.title,
              artwork: widget.artwork,
              info: info,
            ),
            if (info == null)
              Center(
                child: NBuilder(
                  builder: (context, colors) => ThreeArchedCircle(
                    color: colors.secondary.withOpacityExt(0.5),
                    size: 48.0,
                  ),
                ),
              )
            else
              ..._sections,
            const SizedBox(height: 12.0),
          ],
        ),
      ],
    );
  }
}

const _kLongTextFields = [TagField.comment, TagField.description, TagField.synopsis];

/// a single text that doesn't fit in a chip, or has links to open.
bool _isLongText(TracksInfoGroup<String> group) {
  if (group.values.length != 1) return false;
  final text = group.values[0].key;
  return text.length > 40 || text.contains('\n') || text.contains('://');
}

String _sameText(String text) => text;
String _artistText(ArtistIdentifier artist) => artist.name;
String _albumText(AlbumIdentifierWrapper album) => album.displayAlbumName;
String _numberText(int number) => '$number';
String _releaseDateText(int date) => date > 9999 ? date.yearFormatted : '$date';
String _decadeText(int decade) => '${decade}s';
String _tempoRangeText(int rangeStart) => '$rangeStart - ${rangeStart + TracksInfo.tempoRangeSize - 1}';
String _ratingText(int rating) => '$rating%';
String _explicitText(String tagValue) => ExplicitStatus.fromTagValue(tagValue)?.toText() ?? tagValue;

String _audioQualityText(TracksAudioQuality quality) => quality.toText();

String _missingTracksText(AlbumMissingTracks missingTracks) => missingTracks.numbersByDisc.entries
    .map(
      (e) {
        final numbersText = e.value.map((number) => '#$number').join(', ');
        return e.key == 1 ? numbersText : '${lang.discNumber} ${e.key}: $numbersText';
      },
    )
    .join(' • ');

String _incompleteAlbumText(AlbumMissingTracks missingTracks) => '${_albumText(missingTracks.album)} • ${_missingTracksText(missingTracks)}';

List<String> _sharedQualityTextsOf(TracksInfo info) {
  final qualities = info.audioQualities;
  final hasSharedQuality = qualities.values.length == 1 && qualities.isSharedByAll(info.libraryTracksCount);
  return [
    if (hasSharedQuality) _audioQualityText(qualities.values[0].key),
    if (info.hiResTracks.length == info.libraryTracksCount) 'Hi-Res' else if (info.losslessTracks.length == info.libraryTracksCount) lang.lossless,
  ];
}

/// for groups sorted by key.
String _rangeTextOf(TracksInfoGroup<int> group) => '${group.values.first.key} - ${group.values.last.key}';

List<ChartData> _chartDataOf<K>(Iterable<TracksInfoValue<K>> values, String Function(K key) toText) => values.map((e) => ChartData(toText(e.key), e.tracks.length)).toFixedList();

String _copyTextOf<K>(TracksInfoGroup<K> group, String Function(K key) toText) => group.values.map((e) => '${toText(e.key)} • ${e.tracks.length}').join('\n');

class _TopSection extends StatelessWidget {
  final String title;
  final Widget artwork;

  /// null while computing.
  final TracksInfo? info;

  const _TopSection({
    required this.title,
    required this.artwork,
    required this.info,
  });

  static const _kHorizontalPadding = 16.0;
  static const _kArtworkGap = 12.0;
  static const _kColumnsGap = 10.0;

  static List<Widget> _factLinesOf(TracksInfo info) {
    final years = info.years;
    final releaseDates = info.releaseDates;
    final yearIcon = TagField.year.toIcon();
    final hasSharedDate = releaseDates.values.length == 1 && releaseDates.isSharedByAll(info.libraryTracksCount);
    return [
      if (years.hasMultipleValues)
        _HeaderLine(
          icon: yearIcon,
          label: lang.years,
          text: _rangeTextOf(years),
          onTap: () => showTracksValuesDialog(
            title: lang.years,
            icon: yearIcon,
            group: years,
            toText: _numberText,
          ),
        )
      else if (hasSharedDate)
        _HeaderLine(
          icon: yearIcon,
          label: lang.year,
          text: _releaseDateText(releaseDates.values[0].key),
        ),
      if (info.averageDurationMS > 0)
        _HeaderLine(
          icon: Broken.clock,
          label: '${lang.duration} (${lang.average})',
          text: '≈ ${info.averageDurationMS.milliSecondsLabel}',
        ),
      if (info.averageBitrate > 0)
        _HeaderLine(
          icon: Broken.voice_cricle,
          label: '${lang.bitrate} (${lang.average})',
          text: '≈ ${info.averageBitrate} kb/s',
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final info = this.info;
    final factLines = info == null ? const <Widget>[] : _factLinesOf(info);
    final columnTextsWidth = MediaQuery.textScalerOf(context).scale(126.0);
    final minColumnsWidth = columnTextsWidth + _HeaderLine.kIconSpace * 2 + _kColumnsGap;
    return LayoutWidthProvider(
      builder: (context, maxWidth) {
        final columnsWidth = maxWidth - _kHorizontalPadding * 2 - kTracksInfoArtworkSize - _kArtworkGap;
        final showFactsColumn = columnsWidth >= minColumnsWidth;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: _kHorizontalPadding),
              child: Row(
                children: [
                  artwork,
                  const SizedBox(width: _kArtworkGap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        NamidaText(
                          title,
                          style: const NText(.medium, weight: FontWeight.w600),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4.0),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: showFactsColumn ? columnsWidth * 0.55 : columnsWidth),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _HeaderLine(
                                    icon: Broken.music_circle,
                                    label: lang.tracks,
                                    text: info?.tracksCount.displayTrackKeyword,
                                  ),
                                  _HeaderLine(
                                    icon: Broken.timer_1,
                                    label: lang.duration,
                                    text: info == null ? null : StatsFormat.durationMS(info.totalDurationMS),
                                  ),
                                  _HeaderLine(
                                    icon: SortType.size.toIcon(),
                                    label: lang.size,
                                    text: info?.totalSize.fileSizeFormatted,
                                  ),
                                ],
                              ),
                            ),
                            if (showFactsColumn) ...[
                              const SizedBox(width: _kColumnsGap),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: factLines,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (!showFactsColumn)
              Padding(
                padding: const EdgeInsets.only(left: _kHorizontalPadding, right: _kHorizontalPadding, top: 6.0),
                child: Wrap(
                  spacing: _kColumnsGap,
                  children: factLines,
                ),
              ),
            const SizedBox(height: 10.0),
            if (info != null)
              Padding(
                padding: const EdgeInsets.only(left: 14.0, right: 8.0, bottom: 6.0),
                child: Wrap(
                  children: _chipsOf(info),
                ),
              ),
          ],
        );
      },
    );
  }

  List<Widget> _chipsOf(TracksInfo info) {
    final tracksCount = info.libraryTracksCount;
    final chips = <Widget>[];

    void addChip<K>(String label, IconData icon, TracksInfoGroup<K> group, String Function(K key) toText, {bool isNameFirst = false}) {
      final values = group.values;
      if (values.isEmpty) return;
      // -- the title already says it (ex: the album of an album)
      if (values.length == 1 && toText(values[0].key) == title) return;
      chips.add(
        _TagChip<K>(
          label: label,
          icon: icon,
          group: group,
          toText: toText,
          tracksCount: tracksCount,
          isNameFirst: isNameFirst,
        ),
      );
    }

    void addTagChip<K>(TagField field, TracksInfoGroup<K> group, String Function(K key) toText) => addChip(field.toText(), field.toIcon(), group, toText);

    void addTextTagChip(TagField field) => addTagChip(field, info.tags[field]!, _sameText);

    final artists = info.artists;
    final albumArtists = info.tags[TagField.albumArtist]!;
    final hasSameAlbumArtist = artists.values.length == 1 && albumArtists.values.length == 1 && artists.values[0].key.name == albumArtists.values[0].key;
    final discNumbers = info.tags[TagField.discNumber]!;

    addChip(artists.hasMultipleValues ? lang.artists : lang.artist, MediaType.artist.toIcon(), artists, _artistText, isNameFirst: true);
    addChip(info.albums.hasMultipleValues ? lang.albums : lang.album, MediaType.album.toIcon(), info.albums, _albumText, isNameFirst: true);
    addChip(info.genres.hasMultipleValues ? lang.genres : lang.genre, MediaType.genre.toIcon(), info.genres, _sameText, isNameFirst: true);
    if (title != lang.favourites) {
      chips.add(
        _TracksCountTile(
          label: lang.favourites,
          icon: Broken.heart,
          tracks: info.favourites,
        ),
      );
    }
    if (info.ratings.hasMultipleValues) {
      chips.add(
        _ValuesCountTile(
          label: lang.rating,
          icon: MediaType.rating.toIcon(),
          group: info.ratings,
          toText: _ratingText,
          valueText: '≈ ${_ratingText(info.averageRating)}',
        ),
      );
    } else {
      addTagChip(TagField.rating, info.ratings, _ratingText);
    }
    // -- several values of these have a card
    if (!info.formats.hasMultipleValues) {
      final sharedQualityTexts = _sharedQualityTextsOf(info);
      addChip(lang.format, Broken.voice_cricle, info.formats, (format) => [format, ...sharedQualityTexts].join(' • '));
    }
    if (!info.tempoRanges.hasMultipleValues) addTagChip(TagField.bpm, info.bpms, _numberText);
    if (!info.musicalKeys.hasMultipleValues) addTagChip(TagField.musicalKey, info.musicalKeys, _sameText);
    addTextTagChip(TagField.style);
    addTextTagChip(TagField.mood);
    addTextTagChip(TagField.tags);
    addTextTagChip(TagField.language);
    addTextTagChip(TagField.releaseType);
    addTextTagChip(TagField.recordLabel);
    if (!hasSameAlbumArtist) addTextTagChip(TagField.albumArtist);
    addTextTagChip(TagField.composer);
    for (final value in info.tags[TagField.explicit]!.values) {
      chips.add(
        _TracksCountTile(
          label: _explicitText(value.key),
          icon: TagField.explicit.toIcon(),
          tracks: value.tracks,
        ),
      );
    }
    if (discNumbers.hasMultipleValues) addTextTagChip(TagField.discNumber);
    addTextTagChip(TagField.discSubtitle);
    for (final field in _kLongTextFields) {
      if (!_isLongText(info.tags[field]!)) addTextTagChip(field);
    }
    chips.add(
      _TracksCountTile(
        label: lang.duplicatedTracks,
        icon: Broken.copy,
        tracks: info.duplicatedTracks,
      ),
    );
    return chips;
  }
}

class _HeaderLine extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? text;
  final VoidCallback? onTap;

  const _HeaderLine({
    required this.icon,
    required this.label,
    required this.text,
    this.onTap,
  });

  static const _kIconSize = 18.0;
  static const _kIconGap = 6.0;
  static const kIconSpace = _kIconSize + _kIconGap;

  @override
  Widget build(BuildContext context) {
    return NamidaTooltip(
      message: () => label,
      child: NamidaInkWell(
        borderRadius: 6.0,
        padding: const EdgeInsets.symmetric(vertical: 3.0),
        onTap: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: _kIconSize,
            ),
            const SizedBox(width: _kIconGap),
            Flexible(
              child: NamidaText(
                text ?? '',
                style: NText.small,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// the value itself when there is one, their count otherwise.
class _TagChip<K> extends StatelessWidget {
  final String label;
  final IconData icon;
  final TracksInfoGroup<K> group;
  final String Function(K key) toText;
  final bool isNameFirst;
  final int tracksCount;

  const _TagChip({
    required this.label,
    required this.icon,
    required this.group,
    required this.toText,
    required this.isNameFirst,
    required this.tracksCount,
  });

  @override
  Widget build(BuildContext context) {
    final values = group.values;
    if (group.hasMultipleValues) {
      return _ValuesCountTile(
        label: label,
        icon: icon,
        group: group,
        toText: toText,
        isNameFirst: isNameFirst,
      );
    }
    final value = values[0];
    final valueText = toText(value.key);
    final valueTracksCount = value.tracks.length;
    if (valueTracksCount < tracksCount) {
      return _ValuesCountTile(
        label: '$label • $valueTracksCount / $tracksCount',
        icon: icon,
        group: group,
        toText: toText,
        isNameFirst: isNameFirst,
        valueText: valueText,
        dialogTitle: label,
      );
    }
    return StatsMiniTile(
      icon: icon,
      label: label,
      value: valueText,
      onTap: () => NamidaUtils.copyToClipboard(title: label, content: valueText),
    );
  }
}

class _ValuesCountTile<K> extends StatelessWidget {
  final String label;
  final IconData icon;
  final TracksInfoGroup<K> group;
  final String Function(K key) toText;
  final bool isNameFirst;

  /// the values count when null.
  final String? valueText;

  /// [label] when null.
  final String? dialogTitle;

  const _ValuesCountTile({
    required this.label,
    required this.icon,
    required this.group,
    required this.toText,
    this.isNameFirst = false,
    this.valueText,
    this.dialogTitle,
  });

  @override
  Widget build(BuildContext context) {
    return StatsMiniTile(
      icon: icon,
      label: label,
      value: valueText ?? group.values.length.formatDecimal(),
      onTap: () => showTracksValuesDialog(
        title: dialogTitle ?? label,
        icon: icon,
        group: group,
        toText: toText,
        isNameFirst: isNameFirst,
      ),
    );
  }
}

/// hidden without tracks.
class _TracksCountTile extends StatelessWidget {
  final String label;
  final IconData icon;
  final List<Track> tracks;
  final String popupLabel;

  const _TracksCountTile({
    required this.label,
    required this.icon,
    required this.tracks,
    this.popupLabel = '',
  });

  @override
  Widget build(BuildContext context) {
    if (tracks.isEmpty) return const SizedBox();
    return StatsMiniTile(
      icon: icon,
      label: label,
      value: tracks.length.formatDecimal(),
      onTap: () => showTracksOfValueDialog(label, popupLabel, tracks),
    );
  }
}

class _RankSection<K> extends StatelessWidget {
  final String title;
  final IconData icon;
  final TracksInfoGroup<K> group;
  final String Function(K key) toText;
  final bool isNameFirst;

  const _RankSection({
    required this.title,
    required this.icon,
    required this.group,
    required this.toText,
    this.isNameFirst = false,
  });

  @override
  Widget build(BuildContext context) {
    final hasMoreValues = group.values.length > _RankBars.maxShownValues;
    return StatsChartCard(
      title: title,
      icon: icon,
      onViewAll: hasMoreValues
          ? () => showTracksValuesDialog(
              title: title,
              icon: icon,
              group: group,
              toText: toText,
              isNameFirst: isNameFirst,
            )
          : null,
      copyText: () => _copyTextOf(group, toText),
      child: _RankBars(
        title: title,
        group: group,
        toText: toText,
      ),
    );
  }
}

class _RankBars<K> extends StatelessWidget {
  final String title;
  final TracksInfoGroup<K> group;
  final String Function(K key) toText;

  const _RankBars({
    required this.title,
    required this.group,
    required this.toText,
  });

  static const maxShownValues = 8;

  @override
  Widget build(BuildContext context) {
    final values = group.values;
    return RankBarsChart(
      data: _chartDataOf(values.take(maxShownValues), toText),
      onTap: (i) => showTracksOfValueDialog(toText(values[i].key), title, values[i].tracks),
    );
  }
}

class _ColumnsSection extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final TracksInfoGroup<int> group;
  final String Function(int key) toColumnText;
  final String Function(int key) toText;

  const _ColumnsSection({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.group,
    required this.toColumnText,
    required this.toText,
  });

  @override
  Widget build(BuildContext context) {
    final values = group.values;
    return StatsChartCard(
      title: title,
      subtitle: subtitle,
      icon: icon,
      copyText: () => _copyTextOf(group, toText),
      child: VerticalBarsChart(
        data: _chartDataOf(values, toColumnText),
        height: 110.0,
        onTap: (i) => showTracksOfValueDialog(toText(values[i].key), title, values[i].tracks),
      ),
    );
  }
}

class _AudioSection extends StatelessWidget {
  final TracksInfo info;

  const _AudioSection({required this.info});

  @override
  Widget build(BuildContext context) {
    final formats = info.formats;
    final formatValues = formats.values;
    final qualities = info.audioQualities;
    final title = lang.audio;
    const icon = Broken.audio_square;
    final sharedQualityText = _sharedQualityTextsOf(info).join(' • ');
    final hasLossless = info.losslessTracks.isNotEmpty;
    final hasMoreQualities = qualities.values.length > _RankBars.maxShownValues;
    return StatsChartCard(
      title: title,
      subtitle: sharedQualityText.isEmpty ? null : sharedQualityText,
      icon: icon,
      onViewAll: hasMoreQualities
          ? () => showTracksValuesDialog(
              title: title,
              icon: icon,
              group: qualities,
              toText: _audioQualityText,
            )
          : null,
      copyText: () => [
        _copyTextOf(formats, _sameText),
        _copyTextOf(qualities, _audioQualityText),
        if (hasLossless) '${lang.lossless}: ${info.losslessTracks.length} / ${info.libraryTracksCount}',
      ].join('\n'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (formats.hasMultipleValues) ...[
            DonutChart(
              data: _chartDataOf(formatValues, _sameText),
              size: 120.0,
              centerLabel: lang.tracks,
              onLabelTap: (i) => showTracksOfValueDialog(formatValues[i].key, title, formatValues[i].tracks),
            ),
            const SizedBox(height: 8.0),
          ],
          if (hasLossless)
            Wrap(
              children: [
                _TracksCountTile(
                  label: 'Hi-Res',
                  icon: Broken.flash,
                  tracks: info.hiResTracks,
                ),
                _TracksCountTile(
                  label: lang.lossless,
                  icon: Broken.musicnote,
                  tracks: info.losslessTracks,
                ),
                _TracksCountTile(
                  label: lang.others,
                  icon: Broken.music,
                  tracks: info.lossyTracks,
                ),
              ],
            ),
          if (qualities.hasMultipleValues)
            _RankBars(
              title: title,
              group: qualities,
              toText: _audioQualityText,
            ),
        ],
      ),
    );
  }
}

class _ListensSection extends StatelessWidget {
  final String title;
  final TracksInfo info;

  const _ListensSection({
    required this.title,
    required this.info,
  });

  static const _maxTopTracks = 5;

  @override
  Widget build(BuildContext context) {
    final listens = info.listens;
    final playedTracks = listens.playedTracks;
    final topTracks = playedTracks.take(_maxTopTracks).toFixedList();
    final queue = topTracks.map((e) => e.key).toFixedList();
    final listenTimeText = '≈ ${listens.totalSeconds.secondsFormatted}';
    final firstListenText = listens.firstListenMS.dateFormattedOriginal;
    final lastListenText = listens.lastListenMS.dateFormattedOriginal;
    return StatsChartCard(
      title: lang.stats,
      icon: Broken.chart_2,
      trailing: NamidaIconButton(
        icon: Broken.map,
        iconSize: 18.0,
        horizontalPadding: 8.0,
        verticalPadding: 4.0,
        tooltip: () => lang.memoryMap,
        onPressed: () {
          final tracks = playedTracks.map((e) => e.key).toSet();
          MemoryMapPage.ofTracks(tracks, title).navigate();
        },
      ),
      copyText: () => [
        title,
        '${lang.totalListens}: ${listens.totalListens}',
        '${lang.totalListenTime}: $listenTimeText',
        '${lang.firstListen}: $firstListenText',
        '${lang.lastListen}: $lastListenText',
        ...topTracks.map((e) => '${e.key.toTrackExt().title} • ${e.count}'),
      ].join('\n'),
      childPadding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            children: [
              StatsMiniTile(
                icon: Broken.music_playlist,
                label: lang.totalListens,
                value: listens.totalListens.formatDecimal(),
                onTap: () => showTracksListensDialog(listens.collectListens(), title),
              ),
              StatsMiniTile(
                icon: Broken.timer_1,
                label: lang.totalListenTime,
                value: listenTimeText,
              ),
              StatsMiniTile(
                icon: Broken.music_circle,
                label: lang.tracks,
                value: '${playedTracks.length} / ${info.tracksCount}',
                onTap: () => showTracksOfValueDialog(lang.mostPlayed, '', playedTracks.map((e) => e.key).toFixedList()),
              ),
              _TracksCountTile(
                label: lang.neverPlayed,
                icon: Broken.music_square_remove,
                tracks: listens.neverPlayedTracks,
              ),
              StatsMiniTile(
                icon: Broken.calendar_1,
                label: lang.firstListen,
                value: firstListenText,
              ),
              StatsMiniTile(
                icon: Broken.calendar,
                label: lang.lastListen,
                value: lastListenText,
              ),
            ],
          ),
          ...List.generate(
            topTracks.length,
            (i) => StatsTopTrackTile(
              track: topTracks[i].key,
              index: i,
              count: topTracks[i].count,
              queue: queue,
            ),
            growable: false,
          ),
        ],
      ),
    );
  }
}

class _ListensTimelineSection extends StatelessWidget {
  final TracksListensInfo listens;

  const _ListensTimelineSection({required this.listens});

  @override
  Widget build(BuildContext context) {
    final totalListensText = '${lang.totalListens}: ${listens.totalListens.formatDecimal()}';
    final peakMonth = listens.peakMonth;
    final peakMonthText = peakMonth == null ? null : '${DateFormat.yMMM().format(peakMonth.month)} • ${peakMonth.listens.formatDecimal()}';
    return StatsChartCard(
      title: '${lang.totalListens} • ${lang.daily}',
      subtitle: '${listens.firstListenMS.dateFormattedOriginal} → ${listens.lastListenMS.dateFormattedOriginal}',
      icon: Broken.activity,
      copyText: () => [
        totalListensText,
        if (peakMonthText != null) '${lang.peakMonth}: $peakMonthText',
      ].join('\n'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (peakMonth != null && peakMonthText != null)
            StatsMiniTile(
              icon: Broken.crown_1,
              label: lang.peakMonth,
              value: peakMonthText,
              onTap: () {
                final monthListens = listens.collectListensOfMonth(peakMonth.month);
                NamidaOnTaps.inst.onHistoryPlaylistTap(initialListen: monthListens.firstOrNull, listensToNavigate: monthListens);
              },
            ),
          ListensLineChart(
            series: [
              ChartSeries(label: lang.totalListens, perDay: listens.listensPerDay),
            ],
            firstDay: listens.firstDay,
            isCumulative: false,
            height: 140.0,
          ),
        ],
      ),
    );
  }
}

class _ListeningClockSection extends StatelessWidget {
  final TracksListensInfo listens;

  const _ListeningClockSection({required this.listens});

  @override
  Widget build(BuildContext context) {
    return StatsChartCard(
      title: lang.listeningClock,
      icon: Broken.clock,
      copyText: () => List.generate(24, (h) => '${h.toString().padLeft(2, '0')}:00 • ${listens.hours[h]}', growable: false).join('\n'),
      child: Center(
        child: ListeningClockChart(
          hours: listens.hours,
          size: 180.0,
        ),
      ),
    );
  }
}

class ForgottenTracksCard extends StatelessWidget {
  final List<ForgottenTrack> forgottenTracks;

  const ForgottenTracksCard({super.key, required this.forgottenTracks});

  static const _maxShownTracks = 5;

  @override
  Widget build(BuildContext context) {
    final queue = forgottenTracks.map((e) => e.track).toFixedList();
    final shownCount = queue.length.withMaximum(_maxShownTracks);
    return StatsChartCard(
      title: lang.forgotten,
      subtitle: queue.displayTrackKeyword,
      icon: Broken.link_21,
      onViewAll: () => showTracksOfValueDialog(lang.forgotten, '', queue),
      copyText: () => forgottenTracks.map((e) => '${e.track.toTrackExt().title} • ${e.listens} • ${e.lastListenMS.dateFormattedOriginal}').join('\n'),
      childPadding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 8.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(
          shownCount,
          (i) {
            final forgotten = forgottenTracks[i];
            return StatsTopTrackTile(
              track: forgotten.track,
              index: i,
              count: forgotten.listens,
              queue: queue,
              trailingText: TimeAgoController.dateMSSEFromNow(forgotten.lastListenMS),
            );
          },
          growable: false,
        ),
      ),
    );
  }
}

class _TempoFlowSection extends StatelessWidget {
  final TracksInfo info;

  const _TempoFlowSection({required this.info});

  @override
  Widget build(BuildContext context) {
    final tempoFlow = info.tempoFlow;
    final title = lang.tempoFlow;
    final bpmText = TagField.bpm.toText();
    int lowest = tempoFlow[0].key;
    int highest = lowest;
    for (final value in tempoFlow) {
      final tempo = value.key;
      if (tempo < lowest) lowest = tempo;
      if (tempo > highest) highest = tempo;
    }
    final baseTempo = (lowest - (highest - lowest) ~/ 2).withMinimum(0);

    String tracksTextOf(TracksInfoValue<int> value) => value.tracks.length == 1 ? value.tracks[0].toTrackExt().title : value.tracks.displayTrackKeyword;

    return StatsChartCard(
      title: title,
      subtitle: '$lowest - $highest $bpmText',
      icon: Broken.sound,
      copyText: () => tempoFlow.map((e) => '${e.key} • ${tracksTextOf(e)}').join('\n'),
      child: VerticalBarsChart(
        data: tempoFlow.map((e) => ChartData('', e.key)).toFixedList(),
        height: 100.0,
        baseValue: baseTempo,
        tipBuilder: (i) => '${tempoFlow[i].key} $bpmText\n${tracksTextOf(tempoFlow[i])}',
        onTap: (i) => showTracksOfValueDialog('${tempoFlow[i].key} $bpmText', title, tempoFlow[i].tracks),
      ),
    );
  }
}

class _SharingPlaylistsSection extends StatelessWidget {
  final List<TracksInfoValue<String>> playlists;

  const _SharingPlaylistsSection({required this.playlists});

  static const _maxShownPlaylists = 8;

  static String _playlistText(String playlistName) => playlistName.translatePlaylistName();

  /// its top opens the playlist at the first of these tracks.
  static void _onPlaylistTap(TracksInfoValue<String> playlist) {
    final playlistName = playlist.key;
    final playlistText = _playlistText(playlistName);
    final tracks = playlist.tracks;
    showGeneralPopupDialog(
      tracks,
      playlistText,
      [tracks.displayTrackKeyword, tracks.totalDurationFormatted].join(' - '),
      QueueSource.others(playlistText),
      thirdLineText: lang.alsoIn,
      playlistName: playlistName,
      openPlaylistFocusing: tracks,
      extractColor: false,
      forceSquared: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return StatsChartCard(
      title: lang.alsoIn,
      icon: Broken.music_library_2,
      copyText: () => playlists.map((e) => '${_playlistText(e.key)} • ${e.tracks.length}').join('\n'),
      child: RankBarsChart(
        data: _chartDataOf(playlists.take(_maxShownPlaylists), _playlistText),
        onTap: (i) => _onPlaylistTap(playlists[i]),
      ),
    );
  }
}

class _LongTextSection extends StatelessWidget {
  final TagField field;
  final TracksInfoGroup<String> group;
  final int tracksCount;

  const _LongTextSection({
    required this.field,
    required this.group,
    required this.tracksCount,
  });

  @override
  Widget build(BuildContext context) {
    final title = field.toText();
    final icon = field.toIcon();
    final value = group.values[0];
    final text = value.key;
    final valueTracksCount = value.tracks.length;
    final isShared = valueTracksCount == tracksCount;
    return StatsChartCard(
      title: title,
      subtitle: isShared ? null : '$valueTracksCount / $tracksCount',
      icon: icon,
      onViewAll: isShared
          ? null
          : () => showTracksValuesDialog(
              title: title,
              icon: icon,
              group: group,
              toText: _sameText,
            ),
      copyText: () => text,
      child: SizedBox(
        width: double.infinity,
        child: NamidaSelectableAutoLinkText(text: text),
      ),
    );
  }
}

class _MissingSection extends StatelessWidget {
  final TracksInfo info;

  const _MissingSection({required this.info});

  static bool hasMissing(TracksInfo info) =>
      info.tracksNotInLibrary.isNotEmpty || //
      info.incompleteAlbums.isNotEmpty ||
      info.tracksWithoutEmbeddedArtwork.isNotEmpty ||
      info.artists.tracksWithout.isNotEmpty ||
      info.albums.tracksWithout.isNotEmpty ||
      info.genres.tracksWithout.isNotEmpty ||
      info.releaseDates.tracksWithout.isNotEmpty ||
      info.tracksWithoutEmbeddedLyrics.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    return StatsChartCard(
      title: lang.missing,
      icon: Broken.info_circle,
      child: Wrap(
        children: [
          _TracksCountTile(
            label: lang.missingTracks,
            icon: Broken.music_square_remove,
            tracks: info.tracksNotInLibrary,
            popupLabel: lang.missing,
          ),
          if (info.incompleteAlbums.isNotEmpty) _IncompleteAlbumsTile(incompleteAlbums: info.incompleteAlbums),
          _TracksCountTile(
            label: lang.embeddedArtwork,
            icon: Broken.gallery_slash,
            tracks: info.tracksWithoutEmbeddedArtwork,
            popupLabel: lang.missing,
          ),
          _TracksCountTile(
            label: lang.artist,
            icon: MediaType.artist.toIcon(),
            tracks: info.artists.tracksWithout,
            popupLabel: lang.missing,
          ),
          _TracksCountTile(
            label: lang.album,
            icon: MediaType.album.toIcon(),
            tracks: info.albums.tracksWithout,
            popupLabel: lang.missing,
          ),
          _TracksCountTile(
            label: lang.genre,
            icon: MediaType.genre.toIcon(),
            tracks: info.genres.tracksWithout,
            popupLabel: lang.missing,
          ),
          _TracksCountTile(
            label: lang.year,
            icon: TagField.year.toIcon(),
            tracks: info.releaseDates.tracksWithout,
            popupLabel: lang.missing,
          ),
          _TracksCountTile(
            label: lang.embeddedLyrics,
            icon: Broken.note_remove,
            tracks: info.tracksWithoutEmbeddedLyrics,
            popupLabel: lang.missing,
          ),
        ],
      ),
    );
  }
}

class _IncompleteAlbumsTile extends StatelessWidget {
  final List<TracksInfoValue<AlbumMissingTracks>> incompleteAlbums;

  const _IncompleteAlbumsTile({required this.incompleteAlbums});

  @override
  Widget build(BuildContext context) {
    if (incompleteAlbums.length == 1) {
      final album = incompleteAlbums[0];
      return StatsMiniTile(
        icon: TagField.trackNumber.toIcon(),
        label: lang.trackNumber,
        value: _missingTracksText(album.key),
        onTap: () => showTracksOfValueDialog(_albumText(album.key.album), lang.incompleteAlbums, album.tracks),
      );
    }
    final icon = MediaType.album.toIcon();
    return StatsMiniTile(
      icon: icon,
      label: lang.incompleteAlbums,
      value: incompleteAlbums.length.formatDecimal(),
      onTap: () => showTracksValuesDialog(
        title: lang.incompleteAlbums,
        icon: icon,
        group: TracksInfoGroup(incompleteAlbums, const []),
        toText: _incompleteAlbumText,
        isNameFirst: true,
      ),
    );
  }
}

class _StandoutsSection extends StatelessWidget {
  final TracksInfo info;

  const _StandoutsSection({required this.info});

  @override
  Widget build(BuildContext context) {
    final longestTrack = info.longestTrack;
    final shortestTrack = info.shortestTrack;
    final lastAddedTrack = info.lastAddedTrack;
    final mostPlayed = info.listens.playedTracks.firstOrNull;
    final hasDifferentDurations = longestTrack != shortestTrack;
    final tiles = [
      if (longestTrack != null && hasDifferentDurations)
        _StandoutTile(
          label: lang.longest,
          track: longestTrack,
          value: longestTrack.durationMS.milliSecondsLabel,
        ),
      if (shortestTrack != null && hasDifferentDurations)
        _StandoutTile(
          label: lang.shortest,
          track: shortestTrack,
          value: shortestTrack.durationMS.milliSecondsLabel,
        ),
      if (mostPlayed != null)
        _StandoutTile(
          label: lang.mostPlayed,
          track: mostPlayed.key,
          value: mostPlayed.count.formatDecimal(),
        ),
      if (lastAddedTrack != null)
        _StandoutTile(
          label: lang.recentlyAdded,
          track: lastAddedTrack,
          value: lastAddedTrack.dateAdded.dateFormattedOriginal,
        ),
    ];
    if (tiles.isEmpty) return const SizedBox();
    return StatsChartCard(
      title: lang.standouts,
      icon: Broken.star_1,
      copyText: () => tiles.map((e) => '${e.label}: ${e.track.toTrackExt().title} • ${e.value}').join('\n'),
      childPadding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 8.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: tiles,
      ),
    );
  }
}

class _StandoutTile extends StatelessWidget {
  final String label;
  final Track track;
  final String value;

  const _StandoutTile({
    required this.label,
    required this.track,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return _CoverTile(
      track: track,
      onTap: () => NamidaDialogs.inst.showTrackDialog(track, source: QueueSource.others(label)),
      lines: [
        _CoverTileText(label),
        _CoverTileTitle(track.toTrackExt().title),
      ],
      trailing: _CoverTileTrailing(value),
    );
  }
}

class _CoverTile extends StatelessWidget {
  final Track track;
  final List<Widget> lines;
  final Widget? trailing;
  final VoidCallback onTap;

  const _CoverTile({
    required this.track,
    required this.lines,
    this.trailing,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final trailing = this.trailing;
    return NamidaInkWell(
      borderRadius: 10.0,
      padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 4.0),
      onTap: onTap,
      child: Row(
        children: [
          ArtworkWidget(
            key: Key(track.path),
            track: track,
            path: track.pathToImage,
            thumbnailSize: 42.0,
            forceSquared: true,
            borderRadius: 8.0,
            blur: 0.0,
          ),
          const SizedBox(width: 10.0),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: lines,
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8.0),
            trailing,
          ],
        ],
      ),
    );
  }
}

class _CoverTileTitle extends StatelessWidget {
  final String text;

  const _CoverTileTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return NamidaText(
      text,
      style: const NText(.medium, size: .s13, weight: FontWeight.w600),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _CoverTileText extends StatelessWidget {
  final String text;
  final int maxLines;

  const _CoverTileText(this.text, {this.maxLines = 1});

  @override
  Widget build(BuildContext context) {
    return NamidaText(
      text,
      style: const NText(.small, size: .s11p5),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _CoverTileTrailing extends StatelessWidget {
  final String text;

  const _CoverTileTrailing(this.text);

  @override
  Widget build(BuildContext context) {
    return NamidaText(
      text,
      style: const NText(.small, size: .s11, weight: FontWeight.w600),
    );
  }
}

class _ValuesDialog<K> extends StatefulWidget {
  final String title;
  final IconData icon;
  final TracksInfoGroup<K> group;
  final String Function(K key) toText;

  /// for lists of names (artists): a name on one track shows above the title of that track, instead of below it.
  final bool isNameFirst;
  final String Function(K key)? toTrailingText;

  const _ValuesDialog({
    required this.title,
    required this.icon,
    required this.group,
    required this.toText,
    required this.isNameFirst,
    required this.toTrailingText,
  });

  @override
  State<_ValuesDialog<K>> createState() => _ValuesDialogState<K>();
}

class _ValuesDialogState<K> extends State<_ValuesDialog<K>> {
  /// preparing many long texts for [KeysSearchWrapper] takes too long, they are searched as they are.
  static const _kMinLongTextLength = 100;

  /// taller than any screen.
  static const _kMinRowsToFillHeight = 40;

  /// the same with and without the search field, so nothing moves when it opens.
  static const _kTitleHeight = 42.0;

  final _searchController = TextEditingController();
  late final _searchWrapper = KeysSearchWrapper.init(
    widget.group.values,
    title: (value) {
      final text = widget.toText(value.key);
      return text.length < _kMinLongTextLength ? text : null;
    },
    subtitle: (value) => _trackTitleOf(value.tracks),
    cleanup: settings.enableSearchCleanup.value,
  );

  bool _isSearching = false;

  /// null without a search text.
  ({List<TracksInfoValue<K>> values, RegExp pattern})? _results;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    _searchController.clear();
    refreshState(() {
      _isSearching = !_isSearching;
      _results = null;
    });
  }

  void _onSearchChanged(String text) {
    final query = text.trim();
    if (query.isEmpty) {
      refreshState(() => _results = null);
      return;
    }
    final pattern = RegExp(RegExp.escape(query), caseSensitive: false);
    final foundValues = _searchWrapper.filterRelevantFirst(query).results.toSet();
    for (final value in widget.group.values) {
      final text = widget.toText(value.key);
      if (text.length >= _kMinLongTextLength && pattern.hasMatch(text)) foundValues.add(value);
    }
    refreshState(() => _results = (values: foundValues.toFixedList(), pattern: pattern));
  }

  @override
  Widget build(BuildContext context) {
    final allValues = widget.group.values;
    final results = _results;
    final values = results?.values ?? allValues;
    final tracksWithout = results == null ? widget.group.tracksWithout : const <Track>[];

    final list = values.isEmpty
        ? const Center(
            heightFactor: 1.0,
            child: NoResultsWidget(),
          )
        : SuperSmoothListView.builder(
            shrinkWrap: allValues.length < _kMinRowsToFillHeight,
            itemCount: values.length + (tracksWithout.isEmpty ? 0 : 1),
            itemBuilder: (context, index) {
              if (index == values.length) {
                return _ValueTile(
                  text: '<${lang.emptyValue}>',
                  label: widget.title,
                  tracks: tracksWithout,
                  isNameFirst: widget.isNameFirst,
                );
              }
              final value = values[index];
              return _ValueTile(
                text: widget.toText(value.key),
                label: widget.title,
                tracks: value.tracks,
                isNameFirst: widget.isNameFirst,
                searchPattern: results?.pattern,
                trailingText: widget.toTrailingText?.call(value.key),
              );
            },
          );

    final titleWidget = _isSearching
        ? CustomTagTextField(
            controller: _searchController,
            hintText: '${lang.search}: ${widget.title}',
            labelText: '',
            maxLines: 1,
            height: _kTitleHeight,
            borderRadius: 12.0,
            showChangedMark: false,
            autofocus: true,
            onChanged: _onSearchChanged,
          )
        : NamidaText(
            '${widget.title} (${allValues.length.formatDecimal()})',
            style: NText.large,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );

    return CustomBlurryDialog(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 12.0),
      titleWidgetInPadding: SizedBox(
        height: _kTitleHeight,
        child: Row(
          children: [
            Icon(widget.icon),
            const SizedBox(width: 10.0),
            Expanded(
              child: titleWidget,
            ),
            NBuilder(
              builder: (context, colors) => NamidaIconButton(
                icon: _isSearching ? Broken.close_circle : Broken.search_normal,
                iconSize: 22.0,
                iconColor: NColors.fixed(colors.primary),
                tooltip: () => lang.search,
                onPressed: _toggleSearch,
              ),
            ),
          ],
        ),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: namida.height * 0.6),
        child: NonShrinkingHeight(
          child: list,
        ),
      ),
    );
  }
}

/// null for several tracks.
String? _trackTitleOf(List<Track> tracks) => tracks.length == 1 ? tracks[0].toTrackExt().title : null;

class _ValueTile extends StatelessWidget {
  final String text;
  final String label;
  final List<Track> tracks;
  final bool isNameFirst;

  /// the row shows the part of [text] around its match.
  final RegExp? searchPattern;
  final String? trailingText;

  const _ValueTile({
    required this.text,
    required this.label,
    required this.tracks,
    required this.isNameFirst,
    this.searchPattern,
    this.trailingText,
  });

  static const _kCharactersPerLine = 40;
  static const _kCharactersBeforeMatch = 16;
  static const _kMaxShownCharacters = 200;

  String _visibleTextOf({required int maxLines}) {
    final match = searchPattern?.firstMatch(text);
    if (match == null || match.start <= _kCharactersBeforeMatch) return text;
    final isInFirstLines = match.end <= _kCharactersPerLine * maxLines && !text.substring(0, match.start).contains('\n');
    if (isInFirstLines) return text;

    final earliestStart = match.start - _kCharactersBeforeMatch;
    final wordStart = text.indexOf(' ', earliestStart) + 1;
    final hasWordStart = wordStart > 0 && wordStart <= match.start;
    final start = hasWordStart ? wordStart : earliestStart;
    final end = (start + _kMaxShownCharacters).withMaximum(text.length);
    final shownText = text.substring(start, end).replaceAll('\n', ' ');
    return '…$shownText';
  }

  @override
  Widget build(BuildContext context) {
    final trackTitle = _trackTitleOf(tracks);
    final trailingText = this.trailingText;
    return _CoverTile(
      track: tracks[0],
      onTap: () => showTracksOfValueDialog(text, label, tracks),
      trailing: trailingText == null ? null : _CoverTileTrailing(trailingText),
      lines: trackTitle == null || isNameFirst
          ? [
              _CoverTileTitle(_visibleTextOf(maxLines: 1)),
              _CoverTileText(trackTitle ?? tracks.displayTrackKeyword),
            ]
          : [
              _CoverTileTitle(trackTitle),
              _CoverTileText(_visibleTextOf(maxLines: 2), maxLines: 2),
            ],
    );
  }
}

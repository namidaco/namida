// ignore_for_file: non_constant_identifier_names
import 'dart:collection';
import 'dart:io';

import 'package:flutter/widgets.dart';

import 'package:history_manager/history_manager.dart';

import 'package:namida/class/video.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/dimensions.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/youtube/class/youtube_id.dart';
import 'package:namida/youtube/controller/youtube_playlist_controller.dart';

class YoutubeHistoryController with HistoryManager<YoutubeID, String> {
  static YoutubeHistoryController get inst => _instance;
  static final YoutubeHistoryController _instance = YoutubeHistoryController._internal();
  YoutubeHistoryController._internal();

  @override
  ScrollController createScrollController() => NamidaScrollController.create();

  @override
  Rx<HistoryItemsGrouping> get itemsGrouping => settings.historyListensGrouping;

  @override
  double daysToSectionExtent(List<int> days) {
    const trackTileExtent = Dimensions.youtubeCardItemExtent;
    const dayHeaderExtent = kHistoryDayHeaderHeightWithPadding;
    double total = 0;
    for (var day in days) {
      total += dayToSectionExtent(day, trackTileExtent, dayHeaderExtent);
    }
    return total;
  }

  Future<void> replaceAllVideosInsideHistory(YoutubeID oldVideo, YoutubeID newVideo) async {
    await replaceTheseTracksInHistory(
      (e) => e.id == oldVideo.id,
      (old) => YoutubeID(
        id: old.id,
        source: old.source,
        watchNull: old.watch,
        playlistID: old.playlistID,
      ),
    );
  }

  @override
  String get HISTORY_DIRECTORY => AppDirs.YT_HISTORY_PLAYLIST;

  @override
  Map<String, dynamic> itemToJson(YoutubeID item) => item.toJson();

  @override
  String mainItemToSubItem(YoutubeID item) => item.id;

  @override
  Future<void> prepareHistoryFile() async {
    await super.prepareHistoryFile();
    if (settings.ytPlaylistSort.value.requiresHistory) YoutubePlaylistController.inst.sortPlaylists();
  }

  @override
  Future<HistoryPrepareInfo<YoutubeID, String>> prepareAllHistoryFilesFunction(String directoryPath, {bool repairDays = false}) async {
    return await _readHistoryFilesCompute.thready((path: directoryPath, repairDays: repairDays));
  }

  static HistoryPrepareInfo<YoutubeID, String> _readHistoryFilesCompute(({String path, bool repairDays}) params) {
    final path = params.path;
    final map = SplayTreeMap<int, List<YoutubeID>>((date1, date2) => date2.compareTo(date1));
    final tempMapTopItems = <String, List<int>>{};
    final daysRepair = params.repairDays ? HistoryDaysRepair<YoutubeID>() : null;
    int totalCount = 0;
    final files = Directory(path).listSyncSafe();
    for (final f in files) {
      if (f is File) {
        try {
          final dayOfVideo = int.parse(f.path.getFilenameWOExt);
          final response = f.readAsJsonSync(ensureExists: false) as List?;
          final canRepairDates = dayOfVideo > 0;

          final listVideos = <YoutubeID>[];
          bool didRepairDates = false;
          YoutubeID? previous;
          bool isNewestFirst = true;
          if (response != null) {
            for (final item in response) {
              var vid = YoutubeID.fromJson(item);
              if (canRepairDates && vid.dateAddedMS < _kUnknownDateMaxMS) {
                vid = _withDayDate(vid, dayOfVideo);
                didRepairDates = true;
              }
              final dateMS = vid.dateAddedMS;
              if (previous != null && dateMS > previous.dateAddedMS) isNewestFirst = false;
              previous = vid;
              listVideos.add(vid);
              tempMapTopItems.addForce(vid.id, dateMS);
            }
          }
          if (!isNewestFirst) listVideos.sortByReverse((e) => e.dateAddedMS);
          if (didRepairDates) {
            final listVideosJson = listVideos.map((e) => e.toJson()).toFixedList();
            f.writeAsJsonAtomicSync(listVideosJson);
          }
          daysRepair?.checkDay(dayOfVideo, listVideos);

          map[dayOfVideo] = listVideos;
          totalCount += listVideos.length;
        } catch (_) {}
      }
    }

    if (daysRepair != null) {
      final droppedDuplicates = daysRepair.repair(map, path, (vid) => vid.toJson());
      for (final vid in droppedDuplicates) {
        tempMapTopItems[vid.id]?.remove(vid.dateAddedMS);
      }
      totalCount -= droppedDuplicates.length;
    }

    final topItems = ListensSortedMap<String>();
    topItems.assignAll(tempMapTopItems);

    return HistoryPrepareInfo(
      historyMap: map,
      topItems: topItems,
      totalItemsCount: totalCount,
    );
  }

  /// watches saved without a date load as 0 or local 1970.
  static const _kUnknownDateMaxMS = Duration.millisecondsPerDay;

  static YoutubeID _withDayDate(YoutubeID vid, int day) {
    final dayStartMS = HistoryManager.daysSince1970ToMilliseconds(day);
    return YoutubeID(
      id: vid.id,
      source: vid.sourceNull,
      watchNull: YTWatch(dateMSNull: dayStartMS, isYTMusic: vid.watch.isYTMusic),
      queueSource: vid.queueSource,
      playlistID: vid.playlistID,
    );
  }

  @override
  Rx<MostPlayedTimeRange> get currentMostPlayedTimeRange => settings.ytMostPlayedTimeRange;

  @override
  Rx<DateRange> get mostPlayedCustomDateRange => settings.ytMostPlayedCustomDateRange;

  @override
  Rx<bool> get mostPlayedCustomIsStartOfDay => settings.ytMostPlayedCustomisStartOfDay;

  @override
  bool get didRepairHistoryDays => settings.ytDidRepairHistoryDays.value;

  @override
  void onHistoryDaysRepaired() => settings.ytDidRepairHistoryDays.save(true);
}

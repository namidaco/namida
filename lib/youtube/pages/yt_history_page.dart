import 'package:flutter/material.dart';

import 'package:history_manager/history_manager.dart';
import 'package:playlist_manager/module/playlist_id.dart';
import 'package:youtipie/class/youtipie_feed/playlist_basic_info.dart';

import 'package:namida/base/history_days_rebuilder.dart';
import 'package:namida/class/route.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/dimensions.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/history_days_sliver.dart';
import 'package:namida/youtube/class/youtube_id.dart';
import 'package:namida/youtube/controller/youtube_history_controller.dart';
import 'package:namida/youtube/widgets/yt_history_video_card.dart';
import 'package:namida/youtube/yt_utils.dart';

class YoutubeHistoryPage extends StatefulWidget with NamidaRouteWidget {
  @override
  RouteType get route => RouteType.YOUTUBE_HISTORY_SUBPAGE;

  const YoutubeHistoryPage({super.key});

  @override
  State<YoutubeHistoryPage> createState() => _YoutubeHistoryPageState();
}

class _YoutubeHistoryPageState extends State<YoutubeHistoryPage> with HistoryDaysRebuilderMixin<YoutubeHistoryPage, YoutubeID, String> {
  @override
  HistoryManager<YoutubeID, String> get historyManager => YoutubeHistoryController.inst;

  void _onYearTap(int year) => onYearTap(year, Dimensions.youtubeCardItemExtent, kYoutubeHistoryDayHeaderHeightWithPadding, addJumpPadding: false);

  @override
  void dispose() {
    final isReplacedByHistoryPage = NamidaNavigator.inst.currentRoute?.route == RouteType.YOUTUBE_HISTORY_SUBPAGE;
    if (!isReplacedByHistoryPage) YTUtils.historyListensNavigation.value = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const cardExtent = Dimensions.youtubeCardItemExtent;

    const dayHeaderHeight = kYoutubeHistoryDayHeaderHeight;

    final daysLength = historyDays.length;

    final smallTextStyle = NText.small.of(context).copyWith(fontSize: 12.0);

    final yearsRow = getYearsRowWidget(context, _onYearTap, isYoutube: true);

    return BackgroundWrapper(
      child: Column(
        children: [
          yearsRow,
          Expanded(
            child: VideoTilePropertiesProvider(
              configs: VideoTilePropertiesConfigs(
                queueSource: QueueSourceYoutubeID.ytHistory,
                playlistName: k_PLAYLIST_NAME_HISTORY,
                playlistID: const PlaylistID(id: k_PLAYLIST_NAME_HISTORY),
                playlistInfo: () => PlaylistBasicInfo(
                  id: '',
                  title: lang.history,
                  videosCountText: YoutubeHistoryController.inst.totalHistoryItemsCount.value.displayVideoKeyword,
                  videosCount: YoutubeHistoryController.inst.totalHistoryItemsCount.value,
                  thumbnails: [],
                ),
              ),
              builder: (properties) => SmoothCustomScrollView(
                controller: YoutubeHistoryController.inst.scrollController,
                slivers: [
                  ObxO(
                    rx: YoutubeHistoryController.inst.historyMap,
                    builder: (context, history) {
                      final dayRows = YoutubeHistoryController.inst.dayRows;
                      return ObxO(
                        rx: YoutubeHistoryController.inst.highlightedItem,
                        builder: (context, highlightedItem) => HistoryDaysSliver(
                          controller: daysSliverController,
                          daysCount: daysLength,
                          dayItemsCount: (dayIndex) {
                            final day = historyDays[dayIndex];
                            final videos = history[day];
                            return videos == null ? 0 : dayRows.countOf(day, videos);
                          },
                          itemExtent: cardExtent,
                          headerExtent: dayHeaderHeight,
                          itemsTopPadding: kYoutubeHistoryDayListTopPadding,
                          itemsBottomPadding: kYoutubeHistoryDayListBottomPadding,
                          headerBuilder: (context, dayIndex) {
                            final day = historyDays[dayIndex];
                            final dayInMs = super.dayToMillis(day);
                            final videos = history[day] ?? [];
                            final dayTitle = [
                              dayInMs.dateFormattedOriginal,
                              videos.length.displayVideoKeyword,
                            ].join('  •  ');
                            final dayMenu = NamidaPopupWrapper(
                              openOnLongPress: false,
                              childrenDefault: () => YTUtils.getVideosMenuItems(
                                queueSource: QueueSourceYoutubeID.ytHistory,
                                context: context,
                                playlistName: k_PLAYLIST_NAME_HISTORY,
                                videos: videos,
                              ),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 8.0),
                                child: Icon(
                                  Broken.more,
                                  size: 22.0,
                                ),
                              ),
                            );

                            return NBuilder(
                              builder: (context, colors) {
                                final dayHeaderBgColor = Color.alphaBlend(colors.card.withOpacityExt(0.39), colors.scaffold);
                                final dayHeaderShadowColor = Color.alphaBlend(colors.shadow.withOpacityExt(0.63), colors.scaffold).withOpacityExt(0.4);
                                return NamidaHistoryDayHeaderBox(
                                  height: dayHeaderHeight,
                                  title: dayTitle,
                                  sideColor: CurrentColor.inst.color,
                                  bgColor: dayHeaderBgColor,
                                  shadowColor: dayHeaderShadowColor,
                                  menu: dayMenu,
                                );
                              },
                            );
                          },
                          itemBuilder: (context, dayIndex, itemIndex) {
                            final day = historyDays[dayIndex];
                            final videos = history[day]!;
                            final videoIndex = dayRows.itemIndexOf(day, videos, itemIndex);
                            final thumbnailCornerText = groupedListensText(dayRows, day, videos, itemIndex);
                            final watch = videos[videoIndex];
                            final topRightWidget = listenOrderWidget(watch, watch.id, smallTextStyle, topRightRadius: YTHistoryVideoCardBase.kDefaultBorderRadius);
                            final isHighlighted = highlightedItem != null && day == highlightedItem.dayToHighLight && itemIndex == highlightedItem.indexOfSmallList;
                            return YTHistoryVideoCard(
                              properties: properties,
                              videos: videos,
                              index: videoIndex,
                              day: day,
                              isJumpHighlighted: isHighlighted,
                              thumbnailCornerText: thumbnailCornerText,
                              isImportantInCache: false, // long old history is lowkey useless
                              topRightWidget: topRightWidget,
                            );
                          },
                        ),
                      );
                    },
                  ),
                  kBottomPaddingWidgetSliver,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

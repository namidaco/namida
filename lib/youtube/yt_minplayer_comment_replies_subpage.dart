import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:super_sliver_list/super_sliver_list.dart';
import 'package:youtipie/class/comments/comment_info_item.dart';
import 'package:youtipie/class/comments/comment_info_item_base.dart';
import 'package:youtipie/class/execute_details.dart';
import 'package:youtipie/class/result_wrapper/comment_reply_result.dart';
import 'package:youtipie/class/result_wrapper/comment_result.dart';
import 'package:youtipie/youtipie.dart';

import 'package:namida/base/pull_to_refresh.dart';
import 'package:namida/class/route.dart';
import 'package:namida/controller/connectivity.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/core/dimensions.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/packages/scroll_physics_modified.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/settings/extra_settings.dart';
import 'package:namida/youtube/class/youtube_id.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';
import 'package:namida/youtube/widgets/yt_comment_card.dart';
import 'package:namida/youtube/yt_utils.dart';

class YTMiniplayerCommentRepliesSubpage extends StatefulWidget with NamidaRouteWidget {
  @override
  RouteType get route => RouteType.YOUTUBE_COMMENT_REPLIES_SUBPAGE;
  @override
  String? get name => initialComment.commentId;

  final String? videoId;
  final CommentInfoItem initialComment;
  final YoutiPieCommentResult Function() mainList;
  final int? repliesCount;

  /// used when [initialComment] has no reply continuation, ex. a highlighted reply from a notification.
  final YoutiPieCommentReplyResult? initialReplies;
  final bool displayBackButton;
  final bool useGlobalPadding;

  const YTMiniplayerCommentRepliesSubpage({
    super.key,
    this.videoId,
    required this.initialComment,
    required this.mainList,
    required this.repliesCount,
    this.initialReplies,
    this.displayBackButton = true,
    this.useGlobalPadding = false,
  });

  @override
  State<YTMiniplayerCommentRepliesSubpage> createState() => _YTMiniplayerCommentRepliesSubpageState();
}

class _YTMiniplayerCommentRepliesSubpageState extends State<YTMiniplayerCommentRepliesSubpage> {
  static const _kNestedIndent = 24.0;
  static const _kMaxNestedIndentSteps = 2;

  late final ScrollController sc;
  late final _lastFetchWasCached = Rxn<bool>();
  late final _isLoadingCurrentReplies = Rxn<bool>();
  late final _isLoadingMoreReplies = Rxn<bool>();
  late final _currentReplies = Rxn<YoutiPieCommentReplyResult>();
  late final _currentMainComment = Rx<CommentInfoItem>(widget.initialComment);
  final _loadedNestedRepliesIds = <String>{};

  @override
  void initState() {
    super.initState();
    sc = NamidaScrollController.create();

    _isLoadingCurrentReplies.value = true;
    _initValues().whenComplete(
      () => _isLoadingCurrentReplies.value = false,
    );
  }

  @override
  void dispose() {
    sc.dispose();
    _lastFetchWasCached.close();
    _isLoadingCurrentReplies.close();
    _isLoadingMoreReplies.close();
    _currentReplies.close();
    _currentMainComment.close();
    super.dispose();
  }

  Future<void> _initValues() async {
    if (_currentMainComment.value.replyContinuation == null) {
      final initialReplies = widget.initialReplies;
      if (initialReplies != null) {
        _currentReplies.value = initialReplies;
        return;
      }
    }
    final cachedReplies = await YoutiPie.cacheBuilder.forCommentReplies(commentId: _currentMainComment.value.commentId).read();
    if (cachedReplies != null) {
      _currentReplies.value = cachedReplies;
      _lastFetchWasCached.value = true;
    } else {
      return _fetchReplies();
    }
  }

  bool get _hasConnection => ConnectivityController.inst.hasConnection;
  void _showNetworkError() {
    Timer(Duration.zero, () {
      snackyy(
        title: "${lang.error} (${lang.comments})",
        message: lang.noNetworkAvailableToFetchData,
        isError: true,
        top: false,
      );
    });
  }

  Future<void> _fetchReplies() async {
    if (!_hasConnection) return _showNetworkError();

    _lastFetchWasCached.value = false;
    final val = await YoutubeInfoController.comment.fetchCommentReplies(
      mainComment: _currentMainComment.value,
      details: ExecuteDetails.kForceRequest,
    );
    if (val != null) {
      _currentReplies.value?.transferLocalItemsTo(val);
      _loadedNestedRepliesIds.clear();
      _currentReplies.value = val;
    } else {
      _lastFetchWasCached.value = true;
    }
  }

  Future<void> _fetchNestedReplies(CommentInfoItemBase reply) async {
    if (!_hasConnection) return _showNetworkError();

    final nested = await YoutubeInfoController.comment.fetchCommentReplies(
      mainComment: reply,
      details: ExecuteDetails.kForceRequest,
    );
    if (nested == null) return;
    while (nested.canFetchNext) {
      final countBefore = nested.length;
      final didFetch = await nested.fetchNext();
      if (!didFetch || nested.length == countBefore) break;
    }

    final didInsert = _currentReplies.value?.insertNestedReplies(parent: reply, nestedReplies: nested.items) ?? false;
    if (!didInsert) return;
    _loadedNestedRepliesIds.add(reply.commentId);
    _currentReplies.refresh();
  }

  Future<bool> _fetchRepliesNext() async {
    bool fetched = false;
    final replies = _currentReplies;
    if (replies.value?.canFetchNext != true) return fetched;

    _isLoadingMoreReplies.value = true;
    fetched = await replies.value?.fetchNext() ?? false;
    if (fetched == true) replies.refresh();
    _isLoadingMoreReplies.value = false;
    return fetched;
  }

  @override
  Widget build(BuildContext context) {
    final videoId = widget.videoId;
    return BackgroundWrapper(
      child: videoId != null
          ? _buildBody(context, videoId)
          : ObxO(
              rx: Player.inst.currentItem,
              builder: (context, currentItem) => currentItem is YoutubeID ? _buildBody(context, currentItem.id) : const SizedBox(),
            ),
    );
  }

  Widget _buildBody(BuildContext context, String currentId) {
    final repliesCount = widget.repliesCount;
    return Column(
      children: [
        NDecoratedBox(
          decoration: (colors) => BoxDecoration(
            boxShadow: [
              BoxShadow(
                blurRadius: 12.0,
                color: colors.secondaryHeader.withOpacityExt(0.5),
              ),
            ],
          ),
          child: Column(
            children: [
              const SizedBox(height: 6.0),
              Row(
                mainAxisAlignment: MainAxisAlignment.start,
                children: [
                  if (widget.displayBackButton)
                    NamidaIconButton(
                      verticalPadding: 6.0,
                      horizontalPadding: 12.0,
                      icon: Broken.arrow_left_2,
                      onPressed: NamidaNavigator.inst.popPage,
                    )
                  else
                    const SizedBox(width: 12.0),
                  ObxO(
                    rx: _lastFetchWasCached,
                    builder: (context, isRepliesFromCache) => (isRepliesFromCache ?? false)
                        ? NBuilder(
                            builder: (context, colors) => StackedIcon(
                              baseIcon: Broken.note_2,
                              secondaryIcon: Broken.global,
                              iconSize: 22.0,
                              secondaryIconSize: 12.0,
                              baseIconColor: NColors.fixed(colors.icon),
                              secondaryIconColor: NColors.fixed(colors.icon),
                            ),
                          )
                        : const Icon(
                            Broken.note_2,
                            size: 22.0,
                          ),
                  ),
                  const SizedBox(width: 8.0),
                  Expanded(
                    child: ObxO(
                      rx: _currentReplies,
                      builder: (context, _) {
                        final currentRepliesCount = _currentMainComment.value.repliesCount;
                        return NamidaText(
                          [
                            lang.replies,
                            if (currentRepliesCount != null) currentRepliesCount.formatDecimalShort(),
                          ].join(' • '),
                          style: NText.medium,
                          textAlign: TextAlign.start,
                        );
                      },
                    ),
                  ),
                  NamidaInkWellButton(
                    icon: Broken.message_add_1,
                    text: '',
                    onTap: () {
                      YTUtils.comments.createReply(
                        videoId: currentId,
                        mainList: _currentReplies,
                        mainComment: _currentMainComment.value,
                        replyingTo: _currentMainComment.value,
                      );
                    },
                  ),
                  const SizedBox(width: 8.0),
                ],
              ),
              const SizedBox(height: 6.0),
            ],
          ),
        ),
        Expanded(
          child: NamidaScrollbar(
            controller: sc,
            child: PullToRefresh(
              maxDistance: 64.0,
              controller: sc,
              onRefresh: () async {
                if (!ConnectivityController.inst.hasConnection) return;
                try {
                  sc.jumpTo(0);
                } catch (_) {}
                return _fetchReplies();
              },
              child: LazyLoadListView(
                onReachingEnd: _fetchRepliesNext,
                scrollController: sc,
                listview: (controller) => SmoothCustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysicsModified()),
                  controller: controller,
                  slivers: [
                    SliverToBoxAdapter(
                      child: ObxO(
                        rx: _currentMainComment,
                        builder: (context, mainComment) => YTCommentCard(
                          key: Key(mainComment.commentId),
                          bgOpacity: 0.78,
                          showRepliesBox: false,
                          margin: const EdgeInsets.symmetric(vertical: 4.0, horizontal: 8.0),
                          comment: mainComment,
                          mainList: widget.mainList,
                          videoId: currentId,
                          mainCommentForReplies: () => mainComment,
                          mainRepliesList: _currentReplies,
                          onCommentEdited: () =>
                              (c) => _currentMainComment.value = c,
                          onCommentDeleted: () => NamidaNavigator.inst.popPage,
                        ),
                      ),
                    ),
                    const SliverToBoxAdapter(
                      child: NamidaContainerDivider(
                        margin: EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
                      ),
                    ),
                    ObxO(
                      rx: _isLoadingCurrentReplies,
                      builder: (context, loadingInitial) {
                        if (loadingInitial == true) {
                          return SliverToBoxAdapter(
                            child: ShimmerWrapper(
                              transparent: false,
                              shimmerEnabled: true,
                              child: SuperSmoothListView.builder(
                                padding: EdgeInsets.zero,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: repliesCount?.withMaximum(20) ?? 10,
                                shrinkWrap: true,
                                itemBuilder: (context, index) {
                                  return const YTCommentCard(
                                    margin: EdgeInsets.symmetric(vertical: 4.0, horizontal: 8.0),
                                    comment: null,
                                    mainList: null,
                                    videoId: null,
                                  );
                                },
                              ),
                            ),
                          );
                        }
                        return ObxO(
                          rx: _currentReplies,
                          builder: (context, replies) {
                            if (replies == null) return const SliverToBoxAdapter();
                            return SuperSliverList.builder(
                              itemCount: replies.length,
                              itemBuilder: (context, i) {
                                final reply = replies.items[i];
                                final nestedIndentSteps = ((reply.replyLevel ?? 1) - 1).withMinimum(0).withMaximum(_kMaxNestedIndentSteps);
                                final margin = EdgeInsets.only(
                                  left: 8.0 + nestedIndentSteps * _kNestedIndent,
                                  right: 8.0,
                                  top: 4.0,
                                  bottom: 4.0,
                                );
                                return YTCommentCard(
                                  key: Key(reply.commentId),
                                  margin: margin,
                                  comment: reply,
                                  mainList: () => replies,
                                  videoId: currentId,
                                  mainCommentForReplies: () => _currentMainComment.value,
                                  mainRepliesList: _currentReplies,
                                  onNestedRepliesTap: _loadedNestedRepliesIds.contains(reply.commentId) ? null : _fetchNestedReplies,
                                );
                              },
                            );
                          },
                        );
                      },
                    ),
                    ObxO(
                      rx: _isLoadingMoreReplies,
                      builder: (context, isLoadingMore) => isLoadingMore == true
                          ? const SliverPadding(
                              padding: EdgeInsets.all(12.0),
                              sliver: SliverToBoxAdapter(
                                child: Center(
                                  child: LoadingIndicator(),
                                ),
                              ),
                            )
                          : const SliverToBoxAdapter(),
                    ),
                    widget.useGlobalPadding
                        ? const SliverPadding(padding: EdgeInsets.only(bottom: Dimensions.globalBottomPaddingTotal))
                        : const SliverPadding(padding: EdgeInsets.only(bottom: kYTQueueSheetMinHeight + 12.0)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

import 'dart:io';

import 'package:flutter/material.dart';

import 'package:youtipie/class/comments/comment_image_attachment.dart';
import 'package:youtipie/class/comments/comment_info_item.dart';
import 'package:youtipie/class/comments/comment_info_item_base.dart';
import 'package:youtipie/class/result_wrapper/comment_reply_result.dart';
import 'package:youtipie/class/result_wrapper/comment_result.dart';
import 'package:youtipie/class/result_wrapper/list_wrapper_base.dart';
import 'package:youtipie/core/enum.dart';
import 'package:youtipie/youtipie.dart';

import 'package:namida/class/faudiomodel.dart';
import 'package:namida/class/route.dart';
import 'package:namida/controller/edit_delete_controller.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/thumbnail_manager.dart';
import 'package:namida/controller/time_ago_controller.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/icon_fonts/broken_icons.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/youtube/controller/youtube_account_controller.dart';
import 'package:namida/youtube/controller/youtube_info_controller.dart';
import 'package:namida/youtube/pages/yt_channel_subpage.dart';
import 'package:namida/youtube/widgets/namida_read_more.dart';
import 'package:namida/youtube/widgets/yt_description_widget.dart';
import 'package:namida/youtube/widgets/yt_shimmer.dart';
import 'package:namida/youtube/widgets/yt_thumbnail.dart';
import 'package:namida/youtube/yt_minplayer_comment_replies_subpage.dart';
import 'package:namida/youtube/yt_utils.dart';

class YTCommentCard<W extends YoutiPieListWrapper<CommentInfoItemBase>> extends StatefulWidget {
  final EdgeInsetsGeometry? margin;
  final double bgOpacity;
  final bool showRepliesBox;
  final String? videoId;
  final CommentInfoItemBase? comment;
  final W Function()? mainList;

  final CommentInfoItem Function()? mainCommentForReplies;
  final Rxn<YoutiPieCommentReplyResult>? mainRepliesList;
  final void Function(CommentInfoItem editedComment) Function()? onCommentEdited;
  final void Function() Function()? onCommentDeleted;

  final RxBaseCore<YoutiPieCommentResult?>? commentsListForEdit;
  final void Function(CommentInfoItem comment)? onRepliesTap;
  final Future<void> Function(CommentInfoItemBase reply)? onNestedRepliesTap;

  const YTCommentCard({
    super.key,
    required this.margin,
    this.bgOpacity = 0.39,
    this.showRepliesBox = true,
    required this.videoId,
    required this.comment,
    required this.mainList,
    this.mainCommentForReplies,
    this.mainRepliesList,
    this.onCommentEdited,
    this.onCommentDeleted,
    this.commentsListForEdit,
    this.onRepliesTap,
    this.onNestedRepliesTap,
  });

  @override
  State<YTCommentCard> createState() => _YTCommentCardState();
}

class _YTCommentCardState extends State<YTCommentCard> {
  late final _currentLikeStatus = Rxn<LikeStatus>(widget.comment?.likeStatus);

  RxBaseCore<YoutiPieCommentResult?> get _commentsListForEdit => widget.commentsListForEdit ?? YoutubeInfoController.current.currentComments;

  @override
  void dispose() {
    _currentLikeStatus.close();
    super.dispose();
  }

  Future<bool> _onChangeLikeStatus(bool isLiked, LikeAction action, void Function() onStart, void Function() onEnd) async {
    final comment = this.widget.comment;
    final mainList = this.widget.mainList;
    if (comment == null || mainList == null) return isLiked;

    onStart();
    final res = await YoutubeInfoController.commentAction.changeLikeStatus(
      comment: comment,
      mainList: mainList(),
      action: action,
    );
    onEnd();
    if (res == true) {
      _currentLikeStatus.value = _currentLikeStatus.value = action.toExpectedStatus();
      return !isLiked;
    }

    return isLiked;
  }

  void _onRepliesTap({required CommentInfoItem comment, required int? repliesCount}) {
    final onRepliesTap = widget.onRepliesTap;
    if (onRepliesTap != null) return onRepliesTap(comment);

    final mainList = widget.mainList;
    if (mainList == null) return;
    if (mainList is! YoutiPieCommentResult Function()) return;
    NamidaNavigator.inst.isInYTCommentRepliesSubpage = true;
    NamidaNavigator.inst.ytMiniplayerCommentsPageKey.currentState?.pushPage(
      YTMiniplayerCommentRepliesSubpage(
        initialComment: comment,
        mainList: mainList,
        repliesCount: repliesCount,
        videoId: widget.videoId,
      ),
      params: const NamPackPushPageParams(
        maintainState: false,
      ),
    );
  }

  void _openChannelPage() {
    final channelId = widget.comment?.author?.channelId;
    if (channelId != null) {
      YTChannelSubpage(channelID: channelId).navigate();
    }
  }

  List<NamidaPopupItem> _getCommentPopupItems() {
    final comment = widget.comment;
    final activeChannel = YoutubeAccountController.current.activeAccountChannel.value;
    final isUserOwnedComment = comment?.author?.isCurrentUser == true || (activeChannel != null && activeChannel.id == comment?.author?.channelId);

    NamidaPopupItem? editCommentOrReply;
    NamidaPopupItem? deleteCommentOrReply;
    if (isUserOwnedComment) {
      if (comment is CommentInfoItem) {
        // -- is comment
        editCommentOrReply = NamidaPopupItem(
          icon: Broken.sms_edit,
          title: lang.edit,
          subtitle: lang.comment,
          onTap: () {
            YTUtils.comments.editComment(
              videoId: widget.videoId ?? '',
              comment: comment,
              mainList: _commentsListForEdit,
              mainRepliesList: widget.mainRepliesList,
              onEdited: widget.onCommentEdited?.call(),
            );
          },
        );
        deleteCommentOrReply = NamidaPopupItem(
          icon: Broken.pen_remove,
          title: lang.delete,
          subtitle: lang.comment,
          onTap: () {
            YTUtils.comments.deleteComment(
              videoId: widget.videoId ?? '',
              comment: comment,
              mainList: _commentsListForEdit,
              mainRepliesList: widget.mainRepliesList,
              onDeleted: widget.onCommentDeleted?.call(),
            );
          },
        );
      } else if (comment is CommentInfoItemBase) {
        // -- is reply
        editCommentOrReply = NamidaPopupItem(
          icon: Broken.message_edit,
          title: lang.edit,
          subtitle: lang.reply,
          onTap: () {
            if (widget.mainCommentForReplies != null) {
              YTUtils.comments.editReply(
                videoId: widget.videoId ?? '',
                mainComment: widget.mainCommentForReplies!(),
                reply: comment,
                mainList: widget.mainRepliesList,
              );
            }
          },
        );
        deleteCommentOrReply = NamidaPopupItem(
          icon: Broken.message_minus,
          title: lang.delete,
          subtitle: lang.reply,
          onTap: () {
            YTUtils.comments.deleteReply(
              videoId: widget.videoId ?? '',
              mainComment: widget.mainCommentForReplies!(),
              reply: comment,
              mainList: widget.mainRepliesList,
            );
          },
        );
      }
    }
    return [
      NamidaPopupItem(
        icon: Broken.copy,
        title: lang.copy,
        onTap: () {
          final rawText = comment?.content.rawText;
          if (rawText != null) {
            NamidaUtils.copyToClipboard(
              content: rawText,
              maxLinesMessage: 2,
            );
          }
        },
      ),
      NamidaPopupItem(
        icon: Broken.user,
        title: lang.goToChannel,
        onTap: _openChannelPage,
      ),
      ?editCommentOrReply,
      ?deleteCommentOrReply,
      NamidaPopupItem(
        icon: Broken.message_add_1,
        title: lang.reply,
        onTap: () {
          if (comment == null) return;
          YTUtils.comments.createReply(
            videoId: widget.videoId ?? '',
            mainComment: widget.mainCommentForReplies?.call() ?? comment,
            replyingTo: comment,
            mainList: widget.mainRepliesList,
          );
        },
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final comment = this.widget.comment;
    final uploaderAvatar = comment?.authorAvatarUrl ?? comment?.author?.avatarThumbnailUrl;
    final author = comment?.author?.displayName;
    final isArtist = comment?.author?.isArtist ?? false;
    final isMember = comment?.author?.memberBadgeText != null;

    final uploadedFromDate = comment?.publishedAt.date;
    String? uploadedFromText = uploadedFromDate == null ? null : TimeAgoController.dateFromNow(uploadedFromDate);
    uploadedFromText ??= comment?.publishedTimeText;

    final commentContent = comment?.content;
    // -- a voice reply carries no content, youtube only serves its transcript.
    final voiceReplyTranscript = (commentContent?.rawText?.isEmpty ?? true) ? comment?.voiceReplyTranscript : null;
    final imageAttachment = comment?.imageAttachment;
    final onNestedRepliesTap = comment?.replyContinuation == null ? null : widget.onNestedRepliesTap;
    final isHearted = comment?.isHearted ?? false;

    const readmoreColor = NColors(.primary, opacity: 0.63);

    const authorTextColor = NColors(.onSurface, opacity: 0.71);
    const authorTextStyle = NText(.small, weight: FontWeight.w400);

    return LayoutWidthProvider(
      builder: (context, maxWidth) {
        final thumbSize = 38.0.withMaximum(maxWidth * 0.15);
        return Stack(
          children: [
            Padding(
              padding: widget.margin ?? EdgeInsets.zero,
              child: NDecoratedBox(
                decoration: (colors) => BoxDecoration(
                  color: colors.card.withOpacityExt(widget.bgOpacity),
                  borderRadius: BorderRadius.circular(12.0.multipliedRadius),
                  boxShadow: [
                    BoxShadow(
                      color: colors.secondaryHeader.withOpacityExt(0.24),
                      blurRadius: 4.0,
                      spreadRadius: 1.5,
                      offset: const Offset(0.0, 1.0),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.all(10.0),
                  child: SizedBox(
                    width: maxWidth,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TapDetector(
                          onTap: _openChannelPage,
                          child: NamidaDummyContainer(
                            width: thumbSize,
                            height: thumbSize,
                            isCircle: true,
                            shimmerEnabled: uploaderAvatar == null,
                            child: YoutubeThumbnail(
                              type: ThumbnailType.channel,
                              key: Key(uploaderAvatar ?? ''),
                              isImportantInCache: false,
                              customUrl: uploaderAvatar,
                              width: thumbSize,
                              isCircle: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10.0),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 2.0),
                              if (comment is CommentInfoItem && comment.isPinned) ...[
                                Row(
                                  children: [
                                    const Icon(
                                      Broken.paperclip_2,
                                      size: 13.0,
                                    ),
                                    const SizedBox(width: 4.0),
                                    NamidaText(
                                      lang.pinned,
                                      style: const NText(.small, size: .s11p5),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2.0),
                              ],
                              NamidaDummyContainer(
                                width: maxWidth * 0.5,
                                height: 12.0,
                                borderRadius: 6.0,
                                shimmerEnabled: author == null,
                                child: FittedBox(
                                  alignment: Alignment.centerLeft,
                                  fit: BoxFit.scaleDown,
                                  child: Row(
                                    children: [
                                      if (author != null)
                                        NamidaText(
                                          author,
                                          style: authorTextStyle,
                                          color: authorTextColor,
                                        ),
                                      if (uploadedFromText != null)
                                        NamidaText(
                                          " • $uploadedFromText",
                                          style: authorTextStyle,
                                          color: authorTextColor,
                                        ),
                                      if (comment?.isEdited == true) ...[
                                        const SizedBox(width: 4.0),
                                        const NIcon(
                                          Broken.edit_2,
                                          size: 12.0,
                                          color: authorTextColor,
                                        ),
                                      ],
                                      if (isArtist) ...[
                                        const SizedBox(width: 4.0),
                                        const NIcon(
                                          Broken.musicnote,
                                          size: 12.0,
                                          color: authorTextColor,
                                        ),
                                      ],
                                      if (isMember) ...[
                                        const SizedBox(width: 4.0),
                                        const _MemberBadge(),
                                      ],
                                      if (isHearted) ...[
                                        const SizedBox(width: 4.0),
                                        const Icon(
                                          Broken.heart_filled,
                                          size: 12.0,
                                          color: Color.fromARGB(190, 233, 80, 112),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4.0),
                              CustomAnimatedSwitcher(
                                duration: const Duration(milliseconds: 200),
                                child: commentContent == null
                                    ? Column(
                                        children: [
                                          ...List.filled(
                                            (4 - 1).getRandomNumberBelow(1),
                                            const Padding(
                                              padding: EdgeInsets.only(top: 2.0),
                                              child: NamidaDummyContainer(
                                                width: null,
                                                height: 12.0,
                                                borderRadius: 4.0,
                                                shimmerEnabled: true,
                                                child: null,
                                              ),
                                            ),
                                          ),
                                        ],
                                      )
                                    : voiceReplyTranscript != null
                                    ? _VoiceReplyText(
                                        transcript: voiceReplyTranscript,
                                        color: authorTextColor,
                                      )
                                    : (commentContent.rawText?.isEmpty ?? true)
                                    ? const SizedBox()
                                    : YoutubeDescriptionWidget(
                                        videoId: widget.videoId,
                                        content: commentContent,
                                        childBuilder: (span) {
                                          return NamidaReadMoreText(
                                            span: span,
                                            lines: 5,
                                            builder: (span, lines, isExpanded, exceededMaxLines, toggle) {
                                              return Column(
                                                mainAxisSize: MainAxisSize.min,
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text.rich(
                                                    span,
                                                    maxLines: lines,
                                                  ),
                                                  if (exceededMaxLines)
                                                    Padding(
                                                      padding: const EdgeInsets.all(8.0),
                                                      child: TapDetector(
                                                        onTap: toggle,
                                                        child: Row(
                                                          mainAxisAlignment: MainAxisAlignment.end,
                                                          children: [
                                                            NamidaText(
                                                              isExpanded ? '' : lang.showMore,
                                                              style: NText.small,
                                                              color: readmoreColor,
                                                            ),
                                                            const SizedBox(width: 8),
                                                            NIcon(
                                                              isExpanded ? Broken.arrow_up_3 : Broken.arrow_down_2,
                                                              size: 18.0,
                                                              color: readmoreColor,
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                ],
                                              );
                                            },
                                          );
                                        },
                                      ),
                              ),
                              if (imageAttachment != null) ...[
                                const SizedBox(height: 6.0),
                                _ImageAttachment(attachment: imageAttachment),
                              ],
                              const SizedBox(height: 8.0),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: ObxO(
                                  rx: _currentLikeStatus,
                                  builder: (context, currentLikeStatus) {
                                    int? likeCount = comment?.likesCount;
                                    if (likeCount != null && currentLikeStatus == LikeStatus.liked) likeCount++;
                                    return Row(
                                      children: [
                                        if (comment != null)
                                          NamidaLoadingSwitcher(
                                            builder: (loadingController) => NamidaRawLikeButton(
                                              isLiked: currentLikeStatus == LikeStatus.liked,
                                              likedIcon: Broken.like_filled,
                                              normalIcon: Broken.like_1,
                                              size: 16.0,
                                              removeConfirmationAction: null, // manually managed
                                              onTap: (isLiked) async {
                                                return _onChangeLikeStatus(
                                                  isLiked,
                                                  isLiked ? LikeAction.removeLike : LikeAction.addLike,
                                                  loadingController.startLoading,
                                                  loadingController.stopLoading,
                                                );
                                              },
                                            ),
                                          ),
                                        if (likeCount == null || likeCount > 0) ...[
                                          const SizedBox(width: 4.0),
                                          NamidaDummyContainer(
                                            width: 18.0,
                                            height: 8.0,
                                            borderRadius: 4.0,
                                            shimmerEnabled: likeCount == null,
                                            child: NamidaText(
                                              likeCount?.formatDecimalShort() ?? '?',
                                              style: const NText(.small, weight: FontWeight.w400),
                                            ),
                                          ),
                                        ],
                                        const SizedBox(width: 12.0),
                                        if (comment != null)
                                          NamidaLoadingSwitcher(
                                            builder: (loadingController) => NamidaRawLikeButton(
                                              isLiked: currentLikeStatus == LikeStatus.disliked,
                                              likedIcon: Broken.dislike_filled,
                                              normalIcon: Broken.dislike,
                                              size: 16.0,
                                              removeConfirmationAction: null,
                                              onTap: (isDisLiked) async {
                                                return _onChangeLikeStatus(
                                                  isDisLiked,
                                                  isDisLiked ? LikeAction.removeDislike : LikeAction.addDislike,
                                                  loadingController.startLoading,
                                                  loadingController.stopLoading,
                                                );
                                              },
                                            ),
                                          ),
                                        if (widget.showRepliesBox && comment is CommentInfoItem) ...[
                                          const SizedBox(width: 8.0),
                                          _RepliesButton(
                                            text: [
                                              lang.replies,
                                              if (comment.repliesCount != null) comment.repliesCount!,
                                            ].join(' • '),
                                            onTap: () => _onRepliesTap(comment: comment, repliesCount: comment.repliesCount),
                                          ),
                                        ] else if (onNestedRepliesTap != null && comment != null) ...[
                                          const SizedBox(width: 8.0),
                                          NamidaLoadingSwitcher(
                                            builder: (loadingController) => _RepliesButton(
                                              text: lang.replies,
                                              onTap: () async {
                                                loadingController.startLoading();
                                                await onNestedRepliesTap(comment);
                                                loadingController.stopLoading();
                                              },
                                            ),
                                          ),
                                        ],
                                      ],
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6.0 + 12.0), // right + iconWidth
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              right: 0,
              child: NamidaPopupWrapper(
                childrenDefault: _getCommentPopupItems,
                child: const MoreIcon(
                  padding: 12.0 + 4.0,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MemberBadge extends StatelessWidget {
  const _MemberBadge();

  @override
  Widget build(BuildContext context) {
    return const Icon(
      Broken.crown_1,
      size: 12.0,
      color: Color.fromARGB(220, 62, 142, 245),
    );
  }
}

class _VoiceReplyText extends StatelessWidget {
  final String transcript;
  final NColors color;

  const _VoiceReplyText({required this.transcript, required this.color});

  @override
  Widget build(BuildContext context) {
    final colors = NColorsData.of(context);
    final resolvedColor = color.resolve(colors);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2.0),
          child: Icon(
            Broken.microphone,
            size: 14.0,
            color: resolvedColor,
          ),
        ),
        const SizedBox(width: 6.0),
        Expanded(
          child: Text(
            transcript,
            style: NText.small
                .of(context)
                .copyWith(
                  fontStyle: FontStyle.italic,
                  color: resolvedColor,
                ),
          ),
        ),
      ],
    );
  }
}

class _RepliesButton extends StatelessWidget {
  final String text;
  final void Function() onTap;

  const _RepliesButton({required this.text, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return NBuilder(
      selfAnimated: true,
      builder: (context, colors) => NamidaInkWellButton(
        sizeMultiplier: 0.8,
        borderRadius: 6.0,
        onTap: onTap,
        bgColor: colors.secondaryContainer.withOpacityExt(0.2),
        icon: Broken.document,
        text: text,
      ),
    );
  }
}

class _ImageAttachment extends StatelessWidget {
  final CommentImageAttachment attachment;

  const _ImageAttachment({required this.attachment});

  static const _kMaxHeight = 180.0;

  Future<FArtwork> _fetchImage() async {
    final file = await ThumbnailManager.inst.getYoutubeThumbnailAndCache(
      customUrl: attachment.url,
      isImportantInCache: false,
      type: ThumbnailType.other,
    );
    return FArtwork(file: file);
  }

  Future<String?> _saveImage(File? imageFile) async {
    if (imageFile == null) return null;
    final urlFilename = attachment.url.splitFirst('?').splitLast('/');
    return EditDeleteController.inst.saveImageToStorage(imageFile, filename: urlFilename);
  }

  @override
  Widget build(BuildContext context) {
    final url = attachment.url;
    final naturalWidth = attachment.width?.toDouble() ?? _kMaxHeight;
    final naturalHeight = attachment.height?.toDouble() ?? _kMaxHeight;
    return LayoutWidthProvider(
      builder: (context, maxWidth) {
        final scale = (maxWidth / naturalWidth).withMaximum(_kMaxHeight / naturalHeight).withMaximum(1.0);
        final width = naturalWidth * scale;
        final height = naturalHeight * scale;
        final thumbnail = YoutubeThumbnail(
          key: Key(url),
          type: ThumbnailType.other,
          customUrl: url,
          width: width,
          height: height,
          isImportantInCache: false,
          forceSquared: false,
          displayFallbackIcon: false,
          blur: 0.0,
          borderRadius: 10.0,
        );
        return NamidaArtworkExpandableToFullscreen(
          artwork: thumbnail,
          heroTag: null,
          imageFile: () => ThumbnailManager.inst.getYoutubeThumbnailFromCache(customUrl: url, type: ThumbnailType.other, isTemp: null),
          fetchImage: _fetchImage,
          onSave: (imgFile, _) => _saveImage(imgFile),
          themeColor: null,
          isAnimated: true,
        );
      },
    );
  }
}

class YTCommentCardCompact extends StatelessWidget {
  final CommentInfoItem? comment;
  const YTCommentCardCompact({super.key, required this.comment});

  @override
  Widget build(BuildContext context) {
    final uploaderAvatar = comment?.authorAvatarUrl ?? comment?.author?.avatarThumbnailUrl;
    final author = comment?.author?.displayName;

    final uploadedFromDate = comment?.publishedAt.date;
    String? uploadedFromText = uploadedFromDate == null ? null : TimeAgoController.dateFromNow(uploadedFromDate);
    uploadedFromText ??= comment?.publishedTimeText;

    final rawText = comment?.content.rawText;
    final commentTextParsed = rawText == null || rawText.isEmpty ? comment?.voiceReplyTranscript ?? rawText : rawText;
    final likeCount = comment?.likesCount;
    final repliesCount = comment?.repliesCount;
    final isHearted = comment?.isHearted ?? false;
    final isPinned = comment?.isPinned ?? false;
    final isArtist = comment?.author?.isArtist ?? false;
    final isMember = comment?.author?.memberBadgeText != null;

    const authorTextColor = NColors(.onSurface, opacity: 0.71);
    const authorTextStyle = NText(.small, size: .s11p5, weight: FontWeight.w400);

    return LayoutWidthProvider(
      builder: (context, maxWidth) {
        final thumbSize = 28.0.withMaximum(maxWidth * 0.1);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NamidaDummyContainer(
              width: thumbSize,
              height: thumbSize,
              isCircle: true,
              shimmerEnabled: uploaderAvatar == null,
              child: YoutubeThumbnail(
                type: ThumbnailType.channel,
                key: Key(uploaderAvatar ?? ''),
                isImportantInCache: false,
                customUrl: uploaderAvatar,
                width: thumbSize,
                isCircle: true,
              ),
            ),
            const SizedBox(width: 10.0),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 2.0),
                  NamidaDummyContainer(
                    width: maxWidth * 0.35,
                    height: 8.0,
                    borderRadius: 4.0,
                    shimmerEnabled: author == null,
                    child: FittedBox(
                      alignment: Alignment.centerLeft,
                      fit: BoxFit.scaleDown,
                      child: Row(
                        children: [
                          if (author != null)
                            NamidaText(
                              author,
                              style: authorTextStyle,
                              color: authorTextColor,
                            ),
                          if (uploadedFromText != null)
                            NamidaText(
                              " • $uploadedFromText",
                              style: authorTextStyle,
                              color: authorTextColor,
                            ),
                          if (comment?.isEdited == true) ...[
                            const SizedBox(width: 4.0),
                            const NIcon(
                              Broken.edit_2,
                              size: 12.0,
                              color: authorTextColor,
                            ),
                          ],
                          if (isArtist) ...[
                            const SizedBox(width: 4.0),
                            const NIcon(
                              Broken.musicnote,
                              size: 12.0,
                              color: authorTextColor,
                            ),
                          ],
                          if (isMember) ...[
                            const SizedBox(width: 4.0),
                            const _MemberBadge(),
                          ],
                          if (isHearted) ...[
                            const SizedBox(width: 4.0),
                            const Icon(
                              Broken.heart_filled,
                              size: 12.0,
                              color: Color.fromARGB(190, 233, 80, 112),
                            ),
                          ],
                          if (isPinned) ...[
                            const SizedBox(width: 4.0),
                            const Icon(
                              Broken.paperclip_2,
                              size: 13.0,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 2.0),
                  CustomAnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: commentTextParsed == null
                        ? Column(
                            children: [
                              ...List.filled(
                                2,
                                const Padding(
                                  padding: EdgeInsets.only(top: 2.0),
                                  child: NamidaDummyContainer(
                                    width: null,
                                    height: 8.0,
                                    borderRadius: 3.0,
                                    shimmerEnabled: true,
                                    child: null,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : NamidaText(
                            commentTextParsed,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const NText(.small, size: .s12p5, weight: FontWeight.w500),
                            color: const NColors(.onSurface, opacity: 0.86),
                          ),
                  ),
                  const SizedBox(height: 4.0),
                  FittedBox(
                    alignment: Alignment.centerLeft,
                    fit: BoxFit.scaleDown,
                    child: Row(
                      children: [
                        const SizedBox(width: 4.0),
                        if (comment != null)
                          Icon(
                            comment!.likeStatus == LikeStatus.liked ? Broken.like_filled : Broken.like_1,
                            size: 12.0,
                          ),
                        if (likeCount == null || likeCount > 0) ...[
                          const SizedBox(width: 4.0),
                          NamidaDummyContainer(
                            width: 18.0,
                            height: 6.0,
                            borderRadius: 4.0,
                            shimmerEnabled: likeCount == null,
                            child: NamidaText(
                              likeCount?.formatDecimalShort() ?? '?',
                              style: const NText(.small, size: .s11p5, weight: FontWeight.w400),
                            ),
                          ),
                        ],
                        if (repliesCount != null && repliesCount > 0) ...[
                          const NamidaText(
                            ' | ',
                            style: NText(.medium, weight: FontWeight.w300),
                          ),
                          NamidaText(
                            [
                              lang.replies,
                              repliesCount,
                            ].join(' • '),
                            style: const NText(.small, size: .s11p5, weight: FontWeight.w400),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

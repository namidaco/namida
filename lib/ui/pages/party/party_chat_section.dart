part of '../party_page.dart';

const _kChatInputHeight = 66.0;

class _PartyChatSection extends StatefulWidget {
  final TextEditingController textController;

  const _PartyChatSection({required this.textController});

  @override
  State<_PartyChatSection> createState() => _PartyChatSectionState();
}

class _PartyChatSectionState extends State<_PartyChatSection> {
  final _focusNode = FocusNode();
  bool _showReactions = false;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _send() {
    var text = widget.textController.text.trim();
    if (text.isEmpty) return;
    if (text.length > PartyLimits.maxChatLength) text = text.substring(0, PartyLimits.maxChatLength);
    PartyController.inst.sendChat(text);
    widget.textController.clear();
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final controller = PartyController.inst;
    return Column(
      children: [
        Expanded(
          child: ObxO(
            rx: controller.chatTick,
            builder: (context, _) {
              if (controller.state.latestChatMessage == null) return const _EmptyChat();
              final messages = controller.state.chat;
              final myN = controller.myN;
              final lastIndex = messages.length - 1;
              // -- reversed, so it sticks to the newest message while at the bottom
              return NamidaScrollbarWithController(
                child: (sc) => SuperSmoothListView.builder(
                  controller: sc,
                  reverse: true,
                  padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final messageIndex = lastIndex - index;
                    final message = messages.elementAt(messageIndex);
                    if (message.isSong) return _SongLine(song: message);
                    final previousN = messageIndex == 0 ? null : messages.elementAt(messageIndex - 1).n;
                    final nextN = messageIndex == lastIndex ? null : messages.elementAt(messageIndex + 1).n;
                    return _ChatBubble(
                      message: message,
                      isMine: message.n == myN,
                      isFirstInGroup: previousN != message.n,
                      isLastInGroup: nextN != message.n,
                    );
                  },
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
          child: ObxO(
            rx: controller.infoTick,
            builder: (context, _) => ObxO(
              rx: controller.membersTick,
              builder: (context, _) {
                final me = controller.me;
                if (me == null) return const SizedBox();
                if (!controller.state.canChat(me)) {
                  return NamidaText(
                    lang.partyChatDisabled,
                    style: NText.small,
                    textAlign: TextAlign.center,
                  );
                }
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedShow(
                      show: _showReactions,
                      duration: const Duration(milliseconds: 250),
                      child: const _ReactionsRow(),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: CustomTagTextField(
                            controller: widget.textController,
                            focusNode: _focusNode,
                            hintText: lang.partyChatHint,
                            labelText: '',
                            maxLines: 1,
                            onFieldSubmitted: (_) => _send(),
                          ),
                        ),
                        const SizedBox(width: 8.0),
                        NamidaButton(
                          minHeight: _SubmitButton.kMinHeight,
                          minWidth: _SubmitButton.kMinHeight,
                          borderRadius: 16.0,
                          colors: _showReactions ? NamidaButtonColors.saturated : NamidaButtonColors.normal,
                          icon: Broken.like,
                          tooltip: () => lang.partyReactions,
                          onTap: () => setState(() => _showReactions = !_showReactions),
                        ),
                        const SizedBox(width: 8.0),
                        NamidaButton(
                          minHeight: _SubmitButton.kMinHeight,
                          minWidth: 64.0,
                          borderRadius: 16.0,
                          icon: Broken.send_2,
                          tooltip: () => lang.send,
                          onTap: _send,
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _SongLine extends StatelessWidget {
  final PartyChatMessage song;

  const _SongLine({required this.song});

  @override
  Widget build(BuildContext context) {
    const color = NColors(.onSurface, opacity: 0.5);
    const style = NText(.small, size: .s11);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16.0, 12.0, 16.0, 2.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const NIcon(
            Broken.musicnote,
            size: 13.0,
            color: color,
          ),
          const SizedBox(width: 4.0),
          Flexible(
            child: NamidaText(
              song.text,
              style: style,
              color: color,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          NamidaText(
            ' • ${song.atMS.clockFormatted}',
            style: style,
            color: color,
          ),
        ],
      ),
    );
  }
}

class _ChatBubble extends StatelessWidget {
  final PartyChatMessage message;
  final bool isMine;
  final bool isFirstInGroup;
  final bool isLastInGroup;

  const _ChatBubble({
    required this.message,
    required this.isMine,
    required this.isFirstInGroup,
    required this.isLastInGroup,
  });

  List<Widget> _getSongHeader() {
    final songPositionMS = message.songPositionMS;
    if (songPositionMS == null) return const [];
    final songText = PartyController.inst.state.songTextOf(message);
    if (songText == null) return const [];
    return [
      NamidaPopupHeader(
        icon: Broken.musicnote,
        title: songText,
        trailing: NamidaText(
          songPositionMS.milliSecondsLabel,
          style: NText.small,
        ),
      ),
      const NamidaContainerDivider(),
    ];
  }

  Color _getNameColor(BuildContext context) {
    final isDark = context.isDarkMode;
    final hue = (message.n * 137.508) % 360.0;
    return HSLColor.fromAHSL(1.0, hue, isDark ? 0.6 : 0.65, isDark ? 0.72 : 0.38).toColor();
  }

  @override
  Widget build(BuildContext context) {
    final radius = Radius.circular(11.0.multipliedRadius);
    final joinedRadius = Radius.circular(4.0.multipliedRadius);
    final topRadius = isFirstInGroup ? radius : joinedRadius;
    final bottomRadius = isLastInGroup ? radius : joinedRadius;
    void copyText() => NamidaUtils.copyToClipboard(content: message.text);
    return Align(
      alignment: isMine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: NamidaPopupWrapper(
        openOnLongPress: false,
        childrenAfterChildrenDefault: false,
        children: _getSongHeader,
        childrenDefault: () => [
          NamidaPopupItem(
            icon: Broken.copy,
            title: lang.copy,
            onTap: copyText,
          ),
          ..._MemberMenu.itemsOf(message.n),
        ],
        child: LongPressDetector(
          enableSecondaryTap: true,
          onLongPress: copyText,
          child: NContainer(
            constraints: BoxConstraints(maxWidth: context.width * 0.7),
            margin: EdgeInsets.only(top: isFirstInGroup ? 8.0 : 2.0),
            padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
            decoration: (colors) => BoxDecoration(
              borderRadius: BorderRadiusDirectional.only(
                topStart: isMine ? radius : topRadius,
                topEnd: isMine ? topRadius : radius,
                bottomStart: isMine ? radius : bottomRadius,
                bottomEnd: isMine ? bottomRadius : radius,
              ),
              color: isMine ? colors.primary.withOpacityExt(0.2) : colors.card.withOpacityExt(0.6),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!isMine && isFirstInGroup)
                  NamidaText(
                    message.name,
                    style: const NText(.small, size: .s11),
                    color: NColors.fixed(_getNameColor(context)),
                  ),
                Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 8.0,
                  children: [
                    NamidaText(
                      message.text,
                      style: NText.medium,
                    ),
                    NamidaText(
                      message.atMS.clockFormatted,
                      style: const NText(.small, size: .s10),
                      color: const NColors(.onSurface, opacity: 0.45),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReactionsRow extends StatelessWidget {
  const _ReactionsRow();

  @override
  Widget build(BuildContext context) {
    return NContainer(
      margin: const EdgeInsets.only(bottom: 8.0),
      decoration: (colors) => BoxDecoration(
        color: colors.card.withOpacityExt(0.6),
        borderRadius: BorderRadius.circular(16.0.multipliedRadius),
      ),
      child: Row(
        children: [
          Expanded(
            child: ObxO(
              rx: settings.party.reactions,
              builder: (context, _) => SmoothSingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 4.0),
                child: Row(
                  children: settings.party
                      .reactionsList()
                      .map(
                        (emoji) => NamidaInkWell(
                          onTap: () => PartyController.inst.sendReaction(emoji),
                          borderRadius: 14.0,
                          padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 6.0),
                          child: Text(
                            emoji,
                            style: const TextStyle(fontSize: 22.0),
                          ),
                        ),
                      )
                      .toFixedList(),
                ),
              ),
            ),
          ),
          NamidaIconButton(
            icon: Broken.edit_2,
            iconSize: 18.0,
            tooltip: () => lang.edit,
            onPressed: _editReactions,
          ),
        ],
      ),
    );
  }
}

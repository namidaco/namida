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
              final messages = controller.state.chat;
              if (messages.isEmpty) return const _EmptyChat();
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
                    final message = messages.elementAt(lastIndex - index);
                    return _ChatBubble(
                      message: message,
                      isMine: message.n == myN,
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

class _ChatBubble extends StatelessWidget {
  final PartyChatMessage message;
  final bool isMine;

  const _ChatBubble({
    required this.message,
    required this.isMine,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: isMine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: NContainer(
        constraints: BoxConstraints(maxWidth: context.width * 0.7),
        margin: const EdgeInsets.symmetric(vertical: 3.0),
        padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 6.0),
        decoration: (colors) => BoxDecoration(
          borderRadius: BorderRadius.circular(12.0.multipliedRadius),
          color: isMine ? colors.primary.withOpacityExt(0.2) : colors.card.withOpacityExt(0.6),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!isMine)
              NamidaText(
                message.name,
                style: const NText(.small, size: .s11),
                color: NColors.primary,
              ),
            NamidaText(
              message.text,
              style: NText.medium,
            ),
          ],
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

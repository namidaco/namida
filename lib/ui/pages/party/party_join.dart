part of '../party_page.dart';

void _showPartyError(String message, {String? errorCode, VoidCallback? onManageTap}) {
  final isMembership = errorCode != null && PartyController.isMembershipError(errorCode);
  snackyy(
    icon: isMembership ? Broken.money_3 : Broken.warning_2,
    title: lang.partyListeningParty,
    message: message,
    isError: true,
    displayDuration: SnackDisplayDuration.long,
    button: isMembership
        ? SnackbarButton(
            text: lang.manage,
            function: onManageTap ?? const YoutubeManageSubscriptionPage().navigate,
          )
        : null,
  );
}

/// null when cancelled.
Future<String?> _promptPartyText({
  required String title,
  required String hintText,
  required IconData icon,
  String? initialText,
  bool obscureText = false,
}) {
  final controller = TextEditingController(text: initialText);
  final completer = Completer<String?>();
  NamidaNavigator.inst.navigateDialog(
    onDisposing: () {
      controller.dispose();
      completer.completeIfWasnt();
    },
    dialog: CustomBlurryDialog(
      title: title,
      actions: [
        const CancelButton(),
        NamidaButton(
          text: lang.confirm,
          onTap: () {
            completer.complete(controller.text);
            NamidaNavigator.inst.closeDialog();
          },
        ),
      ],
      child: CustomTagTextField(
        controller: controller,
        hintText: hintText,
        labelText: '',
        icon: icon,
        obscureText: obscureText,
        maxLines: 1,
      ),
    ),
  );
  return completer.future;
}

/// every way of joining a room, asks for what's missing and shows what went wrong.
abstract final class _PartyJoiner {
  static Future<void> joinInvite(String inviteText) async {
    final invite = PartyController.parseInvite(inviteText) ?? await _inviteOfServerAddress(inviteText);
    if (invite == null) return;
    await _join(invite);
  }

  static Future<void> joinPublicRoom(PartyPublicRoom room) async {
    String? password;
    if (room.hasPassword) {
      password = await _promptPassword(title: room.name);
      if (password == null) return;
    }
    final invite = PartyInvite(room.server, room.code);
    await _join(invite, password: password);
  }

  static Future<void> rejoin(PartyRoomMemory room) async {
    final error = await PartyController.inst.rejoin(room, listening: settings.party.listenOnThisDevice.value);
    if (error == null) return;
    final invite = PartyInvite(room.server, room.code);
    await _onJoinError(error, invite, hadPassword: false);
  }

  static Future<void> _join(PartyInvite invite, {String? password}) async {
    final controller = PartyController.inst;
    if (controller.isActive.value) {
      if (controller.code == invite.code) return;
      final shouldLeave = await _confirmLeavingCurrent();
      if (!shouldLeave) return;
      await controller.leave();
    }
    final error = await controller.joinRoom(
      server: invite.server,
      code: invite.code,
      password: password,
      listening: settings.party.listenOnThisDevice.value,
    );
    if (error != null) await _onJoinError(error, invite, hadPassword: password != null);
  }

  static Future<void> _onJoinError(String error, PartyInvite invite, {required bool hadPassword}) async {
    if (error == PartyController.kAlreadyInPartyError) return;
    final isPasswordNeeded = error == PartyController.kBadPasswordError;
    if (hadPassword || !isPasswordNeeded) {
      final message = PartyController.fatalMessage(error);
      _showPartyError(message, errorCode: error);
    }
    if (!isPasswordNeeded) return;
    final password = await _promptPassword();
    if (password != null) await _join(invite, password: password);
  }

  static Future<String?> _promptPassword({String? title}) async {
    final password = await _promptPartyText(
      title: title ?? lang.partyJoin,
      hintText: lang.partyRoomPassword,
      icon: Broken.key,
      obscureText: true,
    );
    return password?.nullifyEmpty();
  }

  /// a typed ip carries no code, so it gets asked.
  static Future<PartyInvite?> _inviteOfServerAddress(String text) async {
    final server = PartyController.parseServerAddress(text);
    if (server == null) {
      _showPartyError(lang.partyInvalidInvite);
      return null;
    }
    final codeText = await _promptPartyText(title: server.host, hintText: lang.partyCode, icon: Broken.hashtag);
    if (codeText == null || codeText.isEmpty) return null;
    final code = PartyController.parseRoomCode(codeText);
    if (code == null) {
      _showPartyError(lang.partyInvalidInvite);
      return null;
    }
    return PartyInvite(server, code);
  }

  static Future<bool> _confirmLeavingCurrent() {
    final completer = Completer<bool>();
    NamidaNavigator.inst.navigateDialog(
      onDisposing: () => completer.completeIfWasnt(false),
      dialog: CustomBlurryDialog(
        isWarning: true,
        normalTitleStyle: true,
        bodyText: lang.partyLeaveAndJoinConfirm,
        actions: [
          const CancelButton(),
          NamidaButton(
            text: lang.confirm.toUpperCase(),
            onTap: () {
              completer.complete(true);
              NamidaNavigator.inst.closeDialog();
            },
          ),
        ],
      ),
    );
    return completer.future;
  }
}

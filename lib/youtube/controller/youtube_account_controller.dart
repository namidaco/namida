// ignore_for_file: constant_identifier_names

import 'dart:async';

import 'package:namico_login_manager/namico_login_manager.dart';
import 'package:namico_subscription_manager/class/supabase_sub.dart';
import 'package:namico_subscription_manager/class/support_tier.dart';
import 'package:namico_subscription_manager/core/enum.dart';
import 'package:namico_subscription_manager/namico_subscription_manager.dart';
import 'package:youtipie/class/youtipie_feed/user_channel_info.dart';
import 'package:youtipie/core/enum.dart';
import 'package:youtipie/managers/account_manager.dart';
import 'package:youtipie/youtipie.dart' hide logger;

import 'package:namida/class/route.dart';
import 'package:namida/controller/connectivity.dart';
import 'package:namida/controller/logs_controller.dart';
import 'package:namida/controller/navigator_controller.dart';
import 'package:namida/controller/sensitive_data_key.dart';
import 'package:namida/core/constants.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/youtube/pages/user/youtube_account_manage_page.dart';

class YoutubeAccountController {
  const YoutubeAccountController._();

  static final current = YoutiPie.cookies;
  static final membership = _CurrentMembership._();

  static RxBaseCore<YoutiLoginProgress?> get signInProgress => _signInProgress;
  static final _signInProgress = Rxn<YoutiLoginProgress>();

  /// functions to be called after stable connection is obtained.
  static final _pendingRequests = <String, Future<void> Function()>{};

  /// By default, all account operations need membership, these are exceptions.
  static const _operationNeedsMembership = <YoutiPieOperation, bool>{
    YoutiPieOperation.changeVideoLikeStatus: false,
    YoutiPieOperation.addVideoToHistory: false,
    YoutiPieOperation.fetchUserPlaylists: false,
    YoutiPieOperation.fetchUserPlaylistsNext: false,
    YoutiPieOperation.fetchUserPlaylistsSort: false,
    YoutiPieOperation.fetchUserChannels: false,
    YoutiPieOperation.fetchUserChannelsNext: false,
    YoutiPieOperation.fetchUserChannelsSort: false,
    YoutiPieOperation.fetchUserChannelsAllVideos: false,
    YoutiPieOperation.fetchUserChannelsAllVideosNext: false,
    YoutiPieOperation.getPlaylistsForVideo: false,
    YoutiPieOperation.getPlaylistEditInfo: false,
    YoutiPieOperation.addRemoveVideosPlaylist: false,
    YoutiPieOperation.createPlaylist: false,
    YoutiPieOperation.sendVoteReturnYoutubeDislike: false,
    YoutiPieOperation.fetchNotifications: false,
    YoutiPieOperation.fetchNotificationsNext: false,
    YoutiPieOperation.markNotificationRead: false,
    YoutiPieOperation.fetchNotificationComments: false,
    YoutiPieOperation.fetchNotificationCommentsNext: false,
    YoutiPieOperation.sendFeedback: false,
    YoutiPieOperation.undoFeedback: false,
  };

  static const _operationHasErrorPage = <YoutiPieOperation, bool>{
    YoutiPieOperation.fetchFeed: true,
    YoutiPieOperation.fetchNotifications: true,
    YoutiPieOperation.fetchHistory: true,
    YoutiPieOperation.fetchUserPlaylists: true,
    YoutiPieOperation.fetchUserChannels: true,
    YoutiPieOperation.fetchUserChannelsNext: true,
    YoutiPieOperation.fetchUserChannelsAllVideos: true,
    YoutiPieOperation.fetchUserChannelsAllVideosNext: true,
  };

  static String formatMembershipErrorMessage(YoutiPieOperation? operation, MembershipType? ms) {
    final currentMSMessage = lang.yourCurrentMembershipIs(name: "`${ms?.name ?? MembershipType.unknown.name}`");
    if (operation == null) return currentMSMessage;

    final operationMessage = lang.operationRequiresMembership(name: '`${MembershipType.cutie.name}`', operation: '`${operation.name}`');
    return '$operationMessage. $currentMSMessage';
  }

  static bool operationBlockedByMembership(YoutiPieOperation operation, MembershipType? ms) {
    final needsMembership = _operationNeedsMembership[operation] ?? true;
    if (needsMembership) {
      if (ms == null || ms.index < MembershipType.cutie.index) {
        return true;
      }
    }
    return false;
  }

  static bool _canShowOperationError(YoutiPieOperation operation) {
    if (_operationHasErrorPage[operation] == true) return false;
    return true;
  }

  static Future<void> initialize() async {
    current.canAddMultiAccounts = false;

    NamicoSubscriptionManager.onError = (message, e, st) {
      _showError(message, exception: e, manageSubscriptionButton: true, messageAsTitle: true);
      logger.error(message, e: e, st: st);
    };

    YoutiPie.canExecuteOperation = (operation) {
      if (operation.requiresAccount) {
        if (current.activeAccountChannel.value == null) {
          // -- no account
          if (_canShowOperationError(operation)) {
            _showError(lang.operationRequiresAccount(name: '`${operation.name}`'), manageAccountButton: true);
          }
          return false;
        } else {
          final ms = membership.userMembershipTypeGlobal.value;
          if (operationBlockedByMembership(operation, ms)) {
            // -- has account but no membership
            if (_canShowOperationError(operation)) {
              _showError(
                formatMembershipErrorMessage(operation, ms),
                manageSubscriptionButton: true,
              );
            }
            return false;
          }
        }
      }
      return true;
    };

    YoutiPie.onOperationFailNoAccount = (operation) {
      if (current.activeAccountChannel.value == null) {
        if (_canShowOperationError(operation)) {
          _showError(lang.operationRequiresAccount(name: '`${operation.name}`'), manageAccountButton: true);
        }
        return true;
      }
      return false;
    };

    final sensitiveKey = await SensitiveDataKey.obtain();
    await NamicoSubscriptionManager.initialize(
      dataDirectory: AppDirs.YOUTIPIE_DATA,
      encryptionKey: sensitiveKey.key,
      isNewKey: sensitiveKey.isNew,
    );
    if (sensitiveKey.isNew) SensitiveDataKey.markMigrated(SensitiveDb.memberships);

    await fetchAccSupportDetails();
  }

  static Future<void> fetchAccSupportDetails() async {
    await Future.wait([
      () async {
        final patreonSupportTier = await NamicoSubscriptionManager.patreon.getUserSupportTierInCacheValid();
        if (patreonSupportTier != null) {
          membership._assignPatreonTier(patreonSupportTier);
        } else {
          _pendingRequests['patreon'] = () async => await membership.checkPatreon(showError: false);
        }
      }(),
      () async {
        final supasub = await NamicoSubscriptionManager.supabase.getUserSubValidCache();
        if (supasub != null) {
          membership._assignSupabaseSub(supasub);
        } else {
          final info = await NamicoSubscriptionManager.supabase.getUserSubInCache();
          if (info != null) {
            final uuid = info.uuid;
            final email = info.email;
            if (uuid != null && email != null) {
              _pendingRequests['supabase'] = () async => await membership.checkSupabase(uuid, email);
            }
          }
        }
      }(),
    ]);

    _executePendingRequests();
  }

  static Future<void> _executePendingRequests() async {
    if (_pendingRequests.isEmpty) return;
    if (ConnectivityController.inst.hasConnection) {
      _executePendingRequestsImmediate();
    } else {
      ConnectivityController.inst.registerOnConnectionRestored(_executePendingRequestsImmediate);
    }
  }

  static Future<void> _executePendingRequestsImmediate() async {
    final keys = _pendingRequests.keys.toFixedList();
    await Future.wait(keys.map(_executePendingRequest));
    if (_pendingRequests.isEmpty) return;
    ConnectivityController.inst.registerOnConnectionRestored(_executePendingRequestsImmediate);
  }

  static Future<void> _executePendingRequest(String key) async {
    try {
      await _pendingRequests[key]?.call();
    } catch (e) {
      final shouldRetry = e is! SubscriptionRefusedException;
      if (shouldRetry) return;
    }
    _pendingRequests.remove(key);
  }

  static bool _checkCanSignIn({UserChannelInfo? signInAgainAccount}) {
    final userMembershipType = membership.userMembershipTypeGlobal.value ?? MembershipType.unknown;

    if (userMembershipType == MembershipType.owner) {
      if (current.canAddMultiAccounts != true) {
        _showInfo('‧₊˚❀༉‧₊˚ welcome boss ‧₊˚❀༉‧₊˚');
        current.canAddMultiAccounts = true;
      }
      return true;
    }

    bool canSignIn = false;
    final accounts = current.signedInAccounts.value;
    final hasOtherAccounts = accounts.any((e) => e != signInAgainAccount);
    if (hasOtherAccounts) {
      if (userMembershipType == MembershipType.pookie || userMembershipType == MembershipType.patootie) {
        canSignIn = true;
        current.canAddMultiAccounts = true;
      } else {
        _showError(
          '${lang.membershipYouNeedMembershipOfToAddMultipleAccounts(name1: '`${MembershipType.pookie.name}`', name2: '`${MembershipType.patootie.name}`')}. ${lang.yourCurrentMembershipIs(name: "`${userMembershipType.name}`")}',
          manageSubscriptionButton: true,
        );
      }
    } else {
      canSignIn = true;
      current.canAddMultiAccounts = userMembershipType == MembershipType.pookie || userMembershipType == MembershipType.patootie;

      // -- this was if we didnt allow sign in before membership
      // if (userMembershipType == MembershipType.cutie) {
      //   canSignIn = true;
      //   current.canAddMultiAccounts = false;
      // } else {
      // _showError(
      //   "${lang.yourCurrentMembershipIs("`${userMembershipType.name}`")}",
      //   manageSubscriptionButton: true,
      // );
      // }
    }
    return canSignIn;
  }

  static Future<UserChannelInfo?> _youtubeSignInButton({
    required LoginPageConfiguration pageConfig,
    required bool forceSignIn,
    required YoutiLoginProgressCallback onProgress,
    required SessionIdentityPicker pickIdentity,
  }) async {
    if (_checkCanSignIn()) {
      final signedInChannel = await YoutiAccountManager.signIn(
        pageConfig: pageConfig,
        onProgress: onProgress,
        forceSignIn: forceSignIn,
        pickIdentity: pickIdentity,
      );
      return signedInChannel;
    } else {
      return null;
    }
  }

  static void _showError(String msg, {Object? exception, bool manageSubscriptionButton = false, bool manageAccountButton = false, bool messageAsTitle = false}) {
    String title = lang.error;
    if (exception != null) title += ': $exception';

    if (messageAsTitle) {
      final tempTitle = title;
      title = msg;
      msg = tempTitle;
    }

    snackyy(
      message: msg,
      title: title,
      isError: true,
      displayDuration: SnackDisplayDuration.long,
      button: manageSubscriptionButton
          ? SnackbarButton(
              text: lang.manage,
              function: const YoutubeManageSubscriptionPage().navigate,
            )
          : manageAccountButton && !_isInsideAccountsPage()
          ? SnackbarButton(
              text: lang.manage,
              function: const YoutubeAccountManagePage().navigate,
            )
          : null,
    );
  }

  static bool _isInsideAccountsPage() {
    final currentRoute = NamidaNavigator.inst.currentRoute;
    return currentRoute != null && const YoutubeAccountManagePage().isSameRouteAs(currentRoute);
  }

  static void _showInfo(String msg, {String? title}) {
    snackyy(message: msg, title: title ?? '', displayDuration: SnackDisplayDuration.long);
  }

  static void _onSignInProgress(YoutiLoginProgress p, [AccountCookiesValidity? cookiesValidity]) {
    _signInProgress.value = p;
    if (p == YoutiLoginProgress.canceled) {
      _showInfo(lang.signInCanceled);
    } else if (p == YoutiLoginProgress.failed) {
      _showError("${lang.signInFailed}\nCookies validity: ${cookiesValidity?.name ?? "?"}", manageAccountButton: true);
    }
  }

  static Future<UserChannelInfo?> signIn({
    required LoginPageConfiguration pageConfig,
    required bool forceSignIn,
    required SessionIdentityPicker pickIdentity,
  }) async {
    try {
      return await _youtubeSignInButton(
        pageConfig: pageConfig,
        forceSignIn: forceSignIn,
        onProgress: _onSignInProgress,
        pickIdentity: pickIdentity,
      );
    } finally {
      _signInProgress.value = null;
    }
  }

  static Future<bool> signInAgain({required UserChannelInfo userChannel, required LoginPageConfiguration pageConfig}) async {
    final canSignIn = _checkCanSignIn(signInAgainAccount: userChannel);
    if (!canSignIn) return false;

    void onProgress(YoutiLoginProgress p, [AccountCookiesValidity? cookiesValidity]) {
      _onSignInProgress(p, cookiesValidity);
      if (p == YoutiLoginProgress.differentAccount) {
        final accountName = userChannel.title?.addDQuotation() ?? '';
        _showError('${lang.signInFailed}\n${lang.signInToYourAccount}: $accountName');
      }
    }

    try {
      return await YoutiAccountManager.signInAgain(userChannel, pageConfig: pageConfig, onProgress: onProgress);
    } finally {
      _signInProgress.value = null;
    }
  }

  static void signOut({required UserChannelInfo userChannel}) {
    YoutiPie.cookies.signOut(userChannel);
  }

  static void setAccountActive({required UserChannelInfo userChannel}) {
    YoutiPie.cookies.setAccount(userChannel);
  }

  static void setAccountAnonymous() {
    YoutiPie.cookies.setAnonymous();
  }
}

class _CurrentMembership {
  _CurrentMembership._();

  String? get getUsernameGlobal {
    String? name = userSupabaseSub.value?.name;
    if (name == null || name.isEmpty) name = userPatreonTier.value?.userName;
    return name;
  }

  final userSupabaseSub = Rxn<SupabaseSub>();
  final userPatreonTier = Rxn<SupportTier>();

  final userMembershipTypeGlobal = Rxn<MembershipType>();
  final userMembershipTypeSupabase = Rxn<MembershipType>();
  final userMembershipTypePatreon = Rxn<MembershipType>();

  Completer<String?>? redirectUrlCompleter;

  /// the higher of both sources, a sign out or a lower tier lowers it.
  void _updateGlobal() {
    final patreon = userMembershipTypePatreon.value;
    final supabase = userMembershipTypeSupabase.value;
    final isSupabaseHigher = patreon == null || (supabase != null && supabase.index > patreon.index);
    userMembershipTypeGlobal.value = isSupabaseHigher ? supabase : patreon;
  }

  bool _didCancelPatreonSignIn = false;

  void cancelPatreonSignIn() {
    _didCancelPatreonSignIn = true;
    redirectUrlCompleter?.completeIfWasnt();
  }

  /// Returns whether account info was obtained.
  Future<bool> claimPatreon({required LoginPageConfiguration pageConfig, required SignInDecision signIn}) async {
    redirectUrlCompleter?.completeIfWasnt();
    final completer = redirectUrlCompleter = Completer<String?>();
    _didCancelPatreonSignIn = false;
    final SupportTier? tier;
    try {
      tier = await NamicoSubscriptionManager.patreon.getUserSupportTier(
        redirectUrlCompleter: completer,
        pageConfig: pageConfig,
        signIn: signIn,
      );
    } finally {
      if (redirectUrlCompleter == completer) redirectUrlCompleter = null;
    }

    if (tier == null) {
      if (_didCancelPatreonSignIn) {
        YoutubeAccountController._showInfo(lang.signInCanceled);
      } else {
        YoutubeAccountController._showError(lang.signInFailed);
      }
      return false;
    }

    if (tier.ammountUSD == null) {
      YoutubeAccountController._showError(lang.membershipNoSubscriptionsFoundForUser);
      // -- do not return, assign info
    }

    _assignPatreonTier(tier);
    return true;
  }

  Future<void> checkPatreon({bool showError = true}) async {
    final tier = await NamicoSubscriptionManager.patreon.refreshUserSupportTier();
    if (tier == null) return;
    if (showError && tier.ammountUSD == null) YoutubeAccountController._showError(lang.membershipNoSubscriptionsFoundForUser);
    _assignPatreonTier(tier);
  }

  void _assignPatreonTier(SupportTier tier) {
    userPatreonTier.value = tier;
    final ms = tier.toMembershipType();
    userMembershipTypePatreon.value = ms;
    _updateGlobal();
  }

  void signOutPatreon() {
    NamicoSubscriptionManager.cacheManager.deletePatreonCache();
    const ms = MembershipType.unknown;
    userPatreonTier.value = null;
    userMembershipTypePatreon.value = ms;
    _updateGlobal();
  }

  Timer? _supabaseEndTimer;

  void _assignSupabaseSub(SupabaseSub sub) {
    userSupabaseSub.value = sub;
    final ms = sub.toMembershipType();
    userMembershipTypeSupabase.value = ms;
    _updateGlobal();
    _scheduleSupabaseEnd(sub);
  }

  void _scheduleSupabaseEnd(SupabaseSub sub) {
    _supabaseEndTimer?.cancel();
    final availableTill = sub.availableTill;
    if (availableTill == null || sub.isPermanent) return;
    final remaining = availableTill.difference(DateTime.now());
    if (remaining.isNegative) return; // -- device clock is wrong
    _supabaseEndTimer = Timer(remaining, _clearSupabaseSub);
  }

  void _clearSupabaseSub() {
    _supabaseEndTimer?.cancel();
    const ms = MembershipType.unknown;
    userSupabaseSub.value = null;
    userMembershipTypeSupabase.value = ms;
    _updateGlobal();
  }

  Future<void> checkSupabase(String code, String email) async {
    final deviceId = await NamidaDeviceInfo.fetchDeviceId();
    final SupabaseSub sub;
    try {
      sub = await NamicoSubscriptionManager.supabase.fetchUserValid(
        uuid: code,
        email: email,
        deviceId: deviceId,
      );
    } on SubscriptionRefusedException catch (_) {
      if (userSupabaseSub.value?.uuid == code) _clearSupabaseSub();
      rethrow;
    }
    _assignSupabaseSub(sub);
  }

  void signOutSupabase() {
    NamicoSubscriptionManager.cacheManager.deleteSupabaseCache();
    _clearSupabaseSub();
  }

  Future<void> claimSupabase(String code, String email) async {
    final deviceId = await NamidaDeviceInfo.fetchDeviceId();
    final sub = await NamicoSubscriptionManager.supabase.claimSubscription(
      uuid: code,
      email: email,
      deviceId: deviceId,
    );
    _assignSupabaseSub(sub);
  }

  Future<void> requestSupabaseMove(String code, String email) async {
    final deviceId = await NamidaDeviceInfo.fetchDeviceId();
    await NamicoSubscriptionManager.supabase.requestMove(
      uuid: code,
      email: email,
      deviceId: deviceId,
    );
  }

  Future<void> confirmSupabaseMove(String code, String email, String moveCode) async {
    final deviceId = await NamidaDeviceInfo.fetchDeviceId();
    final sub = await NamicoSubscriptionManager.supabase.confirmMove(
      uuid: code,
      email: email,
      deviceId: deviceId,
      moveCode: moveCode,
    );
    _assignSupabaseSub(sub);
  }
}

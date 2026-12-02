// by claude
part of 'music_web_server_base.dart';

/// the user approves in the browser, the account's token is only used to get the one of the server at the typed address.
class PlexSignIn {
  static const _kAccountsUrl = 'https://plex.tv';
  static const _kPollInterval = Duration(seconds: 1);
  static const _kFallbackLifetime = Duration(minutes: 15);

  bool _isCanceled = false;
  void cancel() => _isCanceled = true;

  /// null when canceled or failed, failures are sent to [onError] first.
  Future<PlexSignInResult?> signIn(String serverUrl, {required void Function(MusicWebServerError error) onError}) async {
    final serverApi = _PlexApi(serverUrl);
    final accountApi = _PlexApi(_kAccountsUrl);
    try {
      final machineId = await _PlexServer._fetchMachineId(serverApi);
      if (machineId == null) throw const _PlexSignInException('No Plex server at this address');
      final accountToken = await _requestAccountToken(accountApi);
      if (accountToken == null) return null;
      final access = await _resolveServerAccess(accountToken, machineId);
      return _isCanceled ? null : access;
    } on DioException catch (e) {
      final error = _PlexServer._toServerError(e);
      if (!_isCanceled) onError(error);
    } on _PlexSignInException catch (e) {
      final error = MusicWebServerError(code: 0, message: e.message);
      if (!_isCanceled) onError(error);
    } finally {
      serverApi.dispose();
      accountApi.dispose();
    }
    return null;
  }

  Future<String?> _requestAccountToken(_PlexApi accountApi) async {
    final pin = await accountApi.post<Map<String, dynamic>>('/api/v2/pins', queryParameters: {'strong': true});
    final pinId = pin?['id'];
    final code = pin?['code'] as String?;
    if (pinId == null || code == null) throw _PlexSignInException(lang.signInFailed);

    final clientId = await _PlexApi.getClientId();
    final authQuery = Uri(
      queryParameters: {
        'clientID': clientId,
        'code': code,
        'context[device][product]': _PlexApi._kProduct,
      },
    ).query;
    final authUrl = 'https://app.plex.tv/auth#?$authQuery';
    if (_isCanceled) return null;
    final didOpen = await NamidaLinkUtils.openLink(authUrl, preferredMode: LaunchMode.externalApplication);
    if (!didOpen) throw _PlexSignInException('Could not open $authUrl');

    final lifetimeSeconds = _PlexItem._intOf(pin?['expiresIn']);
    final lifetime = lifetimeSeconds == null ? _kFallbackLifetime : Duration(seconds: lifetimeSeconds);
    final expiresAt = DateTime.now().add(lifetime);
    while (!_isCanceled && DateTime.now().isBefore(expiresAt)) {
      await Future.delayed(_kPollInterval);
      if (_isCanceled) return null;
      final token = await _pollToken(accountApi, '/api/v2/pins/$pinId');
      if (token != null) return token;
    }
    if (_isCanceled) return null;
    throw _PlexSignInException(lang.signInFailed);
  }

  Future<String?> _pollToken(_PlexApi accountApi, String pinPath) async {
    try {
      final pin = await accountApi.get<Map<String, dynamic>>(pinPath);
      final token = pin?['authToken'] as String?;
      return token?.nullifyEmpty();
    } on DioException catch (e) {
      // -- no response is the system holding the connection while the browser is in front
      if (e.response != null) rethrow;
      return null;
    }
  }

  Future<PlexSignInResult?> _resolveServerAccess(String accountToken, String machineId) async {
    final accountApi = _PlexApi(_kAccountsUrl, token: accountToken);
    try {
      final resourcesFuture = accountApi.get<List<dynamic>>(
        '/api/v2/resources',
        queryParameters: {'includeHttps': 1},
      );
      final userFuture = accountApi.get<Map<String, dynamic>>('/api/v2/user');
      final (resources, user) = await (resourcesFuture, userFuture).wait;
      final server = resources?.cast<Map<String, dynamic>>().firstWhereEff((e) => e['clientIdentifier'] == machineId);
      final serverToken = server?['accessToken'] as String?;
      if (serverToken == null) throw const _PlexSignInException('This account has no access to the server');
      final username = user?['username'] as String? ?? '';
      return PlexSignInResult._(username: username, token: serverToken);
    } on ParallelWaitError catch (e) {
      final (resourcesError, userError) = e.errors as (AsyncError?, AsyncError?);
      final error = (resourcesError ?? userError)?.error;
      if (error is DioException) throw error;
      throw _PlexSignInException(lang.signInFailed);
    } finally {
      accountApi.dispose();
    }
  }
}

class PlexSignInResult {
  final String username;
  final String token;

  const PlexSignInResult._({
    required this.username,
    required this.token,
  });
}

class _PlexSignInException implements Exception {
  final String message;
  const _PlexSignInException(this.message);
}

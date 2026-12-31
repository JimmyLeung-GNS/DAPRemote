import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'account_backup.dart';

/// Public deployment values only. Empty values keep ordinary offline builds
/// independent of both the sign-in provider and the backup service.
class RecoveryConfig {
  const RecoveryConfig({
    this.issuer = const String.fromEnvironment('DAP_ISSUER'),
    this.client = const String.fromEnvironment('DAP_CLIENT'),
    this.audience = const String.fromEnvironment('DAP_AUDIENCE'),
    this.accountIssuer = const String.fromEnvironment('DAP_ACCOUNT_ISSUER'),
  });
  final String issuer, client, audience, accountIssuer;

  static const callback = 'org.dx340.remote.account://signin/complete';

  bool get supportsFiles => isAccountIssuer(accountIssuer);

  static bool _origin(String value, {required bool trailingSlash}) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        uri.isScheme('https') &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasPort &&
        value == (trailingSlash ? '${uri.origin}/' : uri.origin);
  }

  bool get available =>
      supportsFiles &&
      _origin(issuer, trailingSlash: true) &&
      _origin(audience, trailingSlash: false) &&
      RegExp(r'^[a-zA-Z0-9_-]{8,160}$').hasMatch(client);
}

typedef RecoveryCall =
    Future<dynamic> Function(String method, Map<String, dynamic> args);
typedef RecoveryReply = ({int status, Map<String, dynamic> data});
typedef RecoveryTransport =
    Future<RecoveryReply> Function(
      String method,
      Uri uri, {
      String? bearer,
      Map<String, String>? body,
    });

/// Only the configured token and backup endpoints receive a request. No
/// redirects, cookies, tracking, general-purpose URL input or background work.
Future<RecoveryReply> _send(
  String method,
  Uri uri, {
  String? bearer,
  Map<String, String>? body,
}) async {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    Future<RecoveryReply> exchange() async {
      final request = await http.openUrl(method, uri);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      if (bearer != null) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearer');
      }
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.add(utf8.encode(jsonEncode(body)));
      }
      final reply = await request.close();
      final max = bearer == null ? 32768 : AccountBackup.maxBytes;
      if (reply.headers.contentType?.mimeType != 'application/json' ||
          reply.contentLength > max) {
        throw RecoveryIssue.unavailable;
      }
      final bytes = <int>[];
      await for (final chunk in reply) {
        if (bytes.length + chunk.length > max) throw RecoveryIssue.unavailable;
        bytes.addAll(chunk);
      }
      final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      return (status: reply.statusCode, data: data);
    }

    return await exchange().timeout(const Duration(seconds: 18));
  } catch (_) {
    throw RecoveryIssue.unavailable;
  } finally {
    http.close(force: true);
  }
}

String _urlText(List<int> bytes) => base64UrlEncode(bytes).replaceAll('=', '');

/// Login is initiated explicitly. Each attempt has one verifier and one state.
/// The app never accepts an email, provider name or ID token as proof.
class RecoveryClient {
  RecoveryClient(
    this.config,
    this._native, {
    RecoveryTransport send = _send,
    DateTime Function() clock = DateTime.now,
  }) : _sendRequest = send,
       _now = clock;

  final RecoveryConfig config;
  final RecoveryCall _native;
  final RecoveryTransport _sendRequest;
  final DateTime Function() _now;
  Object? _attempt;
  bool _closed = false;

  void close() {
    _closed = true;
    if (_attempt != null) {
      _attempt = null;
      unawaited(
        _native('cancelAccountSignIn', {}).then<void>((_) {}, onError: (_) {}),
      );
    }
  }

  Future<SignInResult> signIn() async {
    if (!config.available) throw RecoveryIssue.configuration;
    if (_closed || _attempt != null) throw RecoveryIssue.cancelled;
    final attempt = _attempt = Object();
    void checkLive() {
      if (_closed || _attempt != attempt) throw RecoveryIssue.cancelled;
    }

    try {
      final state = _urlText(randomBytes(32));
      final verifier = _urlText(randomBytes(48));
      final authorize = Uri.parse('${config.issuer}authorize').replace(
        queryParameters: {
          'response_type': 'code',
          'client_id': config.client,
          'audience': config.audience,
          'redirect_uri': RecoveryConfig.callback,
          'scope': 'openid manage:recovery',
          'state': state,
          'code_challenge_method': 'S256',
          'code_challenge': _urlText(
            sha256.convert(ascii.encode(verifier)).bytes,
          ),
          'prompt': 'login',
        },
      );
      final result =
          await _native('openAccountSignIn', {
            'url': authorize.toString(),
          }).timeout(
            const Duration(minutes: 5),
            onTimeout: () async {
              await _native('cancelAccountSignIn', {});
              throw RecoveryIssue.cancelled;
            },
          );
      checkLive();
      if (result == null) throw RecoveryIssue.cancelled;
      if (result is! String ||
          result.length > 4096 ||
          !result.startsWith('${RecoveryConfig.callback}?')) {
        throw RecoveryIssue.signIn;
      }
      final returned = Uri.parse(result);
      final args = returned.queryParametersAll;
      if (returned.hasFragment ||
          args.values.any((v) => v.length != 1) ||
          args['state']?.single != state ||
          args.containsKey('error') ||
          (args.containsKey('iss') && args['iss']?.single != config.issuer)) {
        throw RecoveryIssue.signIn;
      }
      final code = args['code']?.single;
      if (code == null || code.isEmpty || code.length > 2048) {
        throw RecoveryIssue.signIn;
      }
      final response = await _sendRequest(
        'POST',
        Uri.parse('${config.issuer}oauth/token'),
        body: {
          'grant_type': 'authorization_code',
          'client_id': config.client,
          'redirect_uri': RecoveryConfig.callback,
          'code_verifier': verifier,
          'code': code,
        },
      );
      checkLive();
      final token = response.data['access_token'];
      if (response.status != 200 ||
          token is! String ||
          token.length >= 8192 ||
          !RegExp(
            r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$',
          ).hasMatch(token) ||
          response.data['token_type']?.toString().toLowerCase() != 'bearer') {
        throw RecoveryIssue.signIn;
      }
      final login = SignInResult._(
        this,
        token,
        _now().add(const Duration(minutes: 5)),
      );
      try {
        final reply = await login._request('GET');
        checkLive();
        if (reply.status == 200) {
          login._existing = await _parse(reply.data);
        } else if (reply.status != 404 || reply.data['error'] != 'no_backup') {
          throw RecoveryIssue.unavailable;
        }
        checkLive();
        return login;
      } catch (_) {
        login.close();
        rethrow;
      }
    } on RecoveryIssue {
      rethrow;
    } catch (_) {
      throw RecoveryIssue.signIn;
    } finally {
      if (_attempt == attempt) _attempt = null;
    }
  }

  Future<AccountBackup> _parse(Map<String, dynamic> data) =>
      AccountBackup.read(jsonEncode(data), config.accountIssuer, clock: _now);

  Future<AccountBackup> openFile() async {
    if (!config.supportsFiles) throw RecoveryIssue.configuration;
    if (_closed) throw RecoveryIssue.cancelled;
    final text = await _native('openAccountBackup', {});
    if (text == null || _closed) throw RecoveryIssue.cancelled;
    if (text is! String) throw RecoveryIssue.file;
    return AccountBackup.read(text, config.accountIssuer, clock: _now);
  }

  Future<void> saveFile(OwnerSession owner) async {
    if (!config.supportsFiles) throw RecoveryIssue.configuration;
    if (_closed) throw RecoveryIssue.cancelled;
    final result = await _native('saveAccountBackup', {'backup': owner.file});
    if (result == null || _closed) throw RecoveryIssue.cancelled;
    if (result != true) throw RecoveryIssue.file;
  }
}

/// In memory only. No refresh tokens or cached provider sessions in Remote.
class SignInResult {
  SignInResult._(this._client, this._token, this._expires);
  final RecoveryClient _client;
  final DateTime _expires;
  String? _token;
  AccountBackup? _existing;
  AccountBackup? get existing => _existing;

  String get _current {
    if (_client._closed || _token == null) throw RecoveryIssue.cancelled;
    if (!_client._now().isBefore(_expires)) {
      close();
      throw RecoveryIssue.signIn;
    }
    return _token!;
  }

  Future<RecoveryReply> _request(
    String method, {
    Map<String, String>? body,
  }) async {
    final token = _current;
    final response = await _client._sendRequest(
      method,
      Uri.parse('${_client.config.audience}/v1/owner'),
      bearer: token,
      body: body,
    );
    if (_current != token) throw RecoveryIssue.cancelled;
    if (response.status == 401) throw RecoveryIssue.signIn;
    if (response.status == 409) throw RecoveryIssue.conflict;
    return response;
  }

  /// Called only after an explicit user choice. A new sign-in can also import
  /// an existing file, allowing a second provider without merging by email.
  Future<void> save(OwnerSession owner) async {
    if (_existing != null) throw RecoveryIssue.conflict;
    final reply = await _request('POST', body: await owner.upload(_current));
    if (reply.status != 200) throw RecoveryIssue.unavailable;
    final stored = await _client._parse(reply.data);
    owner.accept(stored);
    _existing = stored;
  }

  Future<void> remove(OwnerSession owner) async {
    if (_existing == null) throw RecoveryIssue.conflict;
    final reply = await _request(
      'DELETE',
      body: await owner.upload(_current, delete: true),
    );
    if (reply.status != 200 || reply.data['removed'] != true) {
      throw RecoveryIssue.unavailable;
    }
    _existing = null;
    close();
  }

  void close() => _token = null;
}

import 'dart:convert';

import 'package:dx340_phone/account_recovery.dart';
import 'package:dx340_phone/main.dart';
import 'package:dx340_phone/remote.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'connection_setup_test.dart' show ConnectionBridge, setupSnapshot;

final _config = RecoveryConfig(
  issuer: 'https://login.example.invalid/',
  audience: 'https://recovery.example.invalid',
  client: 'test-mobile',
  accountIssuer: base64Encode(List.filled(32, 7)),
);

class _Browser extends ConnectionBridge {
  bool cancel = false;
  Json? connectArgs;
  @override
  Future<dynamic> call(String method, [Json args = const {}]) async {
    if (method == 'connectPlayer') connectArgs = Map.of(args);
    if (method == 'openAccountSignIn') {
      calls.add(method);
      if (cancel) return null;
      final state = Uri.parse(args['url'] as String).queryParameters['state'];
      return '${RecoveryConfig.callback}?state=$state&code=demo';
    }
    if (method == 'openAccountBackup') {
      calls.add(method);
      return 'not a backup';
    }
    return super.call(method, args);
  }
}

Future<RecoveryReply> _request(
  String method,
  Uri uri, {
  String? bearer,
  Map<String, String>? body,
}) async {
  if (uri.path == '/oauth/token') {
    return (
      status: 200,
      data: <String, dynamic>{
        'access_token': 'test.demo.user',
        'token_type': 'Bearer',
      },
    );
  }
  expect(uri.path, '/v1/owner');
  expect(method, 'GET');
  return (status: 404, data: <String, dynamic>{'error': 'no_backup'});
}

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      '$platform first use, cancel, invalid file and existing offline choices',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        await tester.binding.setSurfaceSize(const Size(320, 568));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final bridge = _Browser();
        final remote = Remote(
          bridge,
          recoveryConfig: _config,
          recoveryTransport: _request,
        );
        await tester.pumpWidget(DapRemoteApp(remote: remote));
        await tester.pumpAndSettle();
        expect(find.text('Connect'), findsOneWidget);
        expect(find.text('Sign in'), findsNothing);
        expect(find.text('Restore from backup'), findsNothing);
        expect(find.textContaining('tap Add phone'), findsOneWidget);
        expect(bridge.calls, isNot(contains('openAccountSignIn')));
        Future<void> press(String label) async {
          final action = find.text(label);
          if (action.evaluate().isEmpty) {
            await tester.scrollUntilVisible(action, 75, maxScrolls: 12);
          }
          await tester.ensureVisible(action);
          await tester.pumpAndSettle();
          await tester.tap(action);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        await press('More options');
        await press('Sign in');
        expect(find.text('Protect your backup'), findsOneWidget);
        expect(
          bridge.calls.where((m) => m == 'openAccountSignIn'),
          hasLength(1),
        );
        await tester.enterText(find.byType(TextField).first, 'short');
        await press('Save encrypted backup');
        expect(find.textContaining('at least 16'), findsOneWidget);
        expect(find.byTooltip('Close').hitTestable(), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Protect your backup'), findsNothing);
        await press('Restore from backup');
        expect(find.textContaining('intact .dapbackup'), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        await press('Use a computer certificate');
        expect(
          find.textContaining('choose Use a computer certificate'),
          findsOneWidget,
        );
        await press('Hide options');
        expect(find.text('Sign in'), findsNothing);
        expect(find.text('Connect'), findsOneWidget);
        await press('More options');
        bridge.cancel = true;
        await press('Sign in');
        expect(find.textContaining('Cancelled.'), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(bridge.calls, isNot(contains('connectPlayer')));
        expect(bridge.calls, isNot(contains('authorizeAccount')));
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform Add phone compares grouped digits and finishes on Player',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final bridge = _Browser();
        final remote = Remote(
          bridge,
          recoveryConfig: _config,
          recoveryTransport: (_, _, {bearer, body}) async =>
              fail('Add phone is offline'),
        );
        await tester.pumpWidget(DapRemoteApp(remote: remote));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Setup').last);
        await tester.pumpAndSettle();
        expect(find.text('Connect').hitTestable(), findsOneWidget);
        expect(find.text('Sign in'), findsNothing);
        expect(
          find.textContaining('Android app verification'),
          platform == TargetPlatform.android ? findsOneWidget : findsNothing,
        );
        bridge.calls.clear();
        await tester.tap(find.text('Connect'));
        await tester.pump();
        expect(bridge.calls, ['permissions', 'connectPlayer']);
        expect(
          bridge.connectArgs,
          platform == TargetPlatform.android ? {'addPhone': true} : isEmpty,
        );
        void approval({String? digits, bool checking = false}) {
          remote.accept(
            setupSnapshot('approval')
              ..['connectionSetup']['compareCode'] = true
              ..['connectionSetup']['checkingAccount'] = checking
              ..['connectionSetup']['verificationCode'] = digits,
          );
        }

        approval(digits: '01239876', checking: true);
        await tester.pump();
        expect(find.text('0123 9876'), findsNothing);
        approval(digits: '0123987');
        await tester.pump();
        expect(find.textContaining('Codes match'), findsNothing);
        approval(digits: '01239876');
        await tester.pump();
        expect(find.text('0123 9876').hitTestable(), findsOneWidget);
        expect(find.text('Compare the codes'), findsOneWidget);
        expect(find.textContaining('tap Codes match'), findsOneWidget);
        expect(
          find.text('Codes match'),
          findsNothing,
          reason: 'Only the player can approve.',
        );
        expect(find.textContaining('certificate'), findsNothing);
        remote.accept(
          setupSnapshot('connected')..['state']['title'] = 'Offline recording',
        );
        await tester.pumpAndSettle();
        expect(find.text('Offline recording'), findsOneWidget);
        expect(find.text('Open Player'), findsNothing);
        expect(find.text('0123 9876'), findsNothing);
        expect(bridge.calls, isNot(contains('openAccountSignIn')));
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform a file-only build restores locally without a sign-in endpoint',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final bridge = _Browser();
        final remote = Remote(
          bridge,
          recoveryConfig: RecoveryConfig(
            issuer: '',
            client: '',
            audience: '',
            accountIssuer: _config.accountIssuer,
          ),
          recoveryTransport: (_, _, {bearer, body}) async =>
              fail('Offline setup must never ask for internet'),
        );
        await tester.pumpWidget(DapRemoteApp(remote: remote));
        await tester.pumpAndSettle();
        expect(find.text('Sign in'), findsNothing);
        expect(find.text('Connect'), findsOneWidget);
        expect(find.text('Restore from backup'), findsNothing);
        await tester.tap(find.text('More options'));
        await tester.pumpAndSettle();
        final restore = find.text('Restore from backup');
        await tester.ensureVisible(restore);
        await tester.pumpAndSettle();
        await tester.tap(restore);
        await tester.pumpAndSettle();
        expect(find.textContaining('intact .dapbackup'), findsOneWidget);
        expect(
          bridge.calls.where((m) => m == 'openAccountBackup'),
          hasLength(1),
        );
        expect(bridge.calls, isNot(contains('openAccountSignIn')));
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        remote.accept(setupSnapshot('idle'));
        await tester.pumpAndSettle();
        expect(find.text('Restore from backup'), findsNothing);
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform upgrade, approval code and returning player never trigger automatic sign-in',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final bridge = _Browser();
        final remote = Remote(
          bridge,
          recoveryConfig: _config,
          recoveryTransport: _request,
        );
        await tester.pumpWidget(DapRemoteApp(remote: remote));
        await tester.pumpAndSettle();
        bridge.calls.clear();
        remote.accept(
          setupSnapshot('idle')..['connectionSetup']['needsAppSetup'] = true,
        );
        await tester.pumpAndSettle();
        expect(find.text('Sign in'), findsNothing);
        expect(find.text('Connect'), findsOneWidget);
        expect(find.textContaining('trust your computer'), findsNothing);
        remote.accept(
          setupSnapshot('approval')
            ..['connectionSetup']['verificationCode'] = '01234567',
        );
        // Approval intentionally animates until the owner responds.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('0123 4567'), findsOneWidget);
        remote.accept(setupSnapshot('connected'));
        await tester.pumpAndSettle();
        expect(find.text('0123 4567'), findsNothing);
        expect(find.text('Sign in'), findsNothing);
        remote.accept(setupSnapshot('idle'));
        await tester.pumpAndSettle();
        expect(find.text('Connect to DX340'), findsOneWidget);
        expect(bridge.calls, isNot(contains('openAccountSignIn')));
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }
}

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dx340_phone/main.dart';
import 'package:dx340_phone/remote.dart';
import 'remote_test.dart' show snapshot;

class ConnectionBridge implements RemoteBridge {
  final stream = StreamController<dynamic>.broadcast(sync: true);
  final calls = <String>[];
  Completer<bool>? permission;
  bool allowed = true;
  @override
  Stream<dynamic> get events => stream.stream;
  @override
  Future<dynamic> call(String method, [Json args = const {}]) async {
    calls.add(method);
    if (method == 'snapshot') return snapshot(authorized: false);
    if (method == 'permissions') return permission?.future ?? allowed;
    return null;
  }
}

Json setupSnapshot(String phase) => snapshot(authorized: phase == 'connected')
  ..['connectionSetup'] = {
    'phase': phase,
    'hasSavedPlayer': true,
    'savedName': 'DX340',
  };

void main() {
  testWidgets(
    'Android rehearsal is opt-in, clears its code on reconnect and never disconnects the saved phone',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(360, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final bridge = ConnectionBridge();
      final remote = Remote(bridge);
      await tester.pumpWidget(DX340App(remote: remote));
      await tester.pumpAndSettle();
      Json state({
        String? step,
        bool eligible = true,
        String phase = 'connected',
        String code = '00112233',
      }) => setupSnapshot(phase)
        ..['connectionSetup']['canCheckDirect'] = true
        ..['connectionSetup']['canTestApproval'] = eligible
        ..['connectionSetup']['securityBusy'] = step != null
        ..['connectionSetup']['testStep'] = step ?? ''
        ..['connectionSetup']['testCode'] = code;
      remote.accept(state(eligible: false));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Setup').last);
      await tester.pumpAndSettle();
      Future<void> press(String label) async {
        final control = find.text(label);
        if (control.evaluate().isEmpty) {
          await tester.scrollUntilVisible(control, 100, maxScrolls: 20);
        }
        await tester.ensureVisible(control);
        await tester.pumpAndSettle();
        await tester.tap(control);
        await tester.pumpAndSettle();
      }

      await press('Privacy');
      expect(find.text('Test phone approval'), findsNothing);
      remote.accept(state());
      await tester.pumpAndSettle();
      expect(find.text('0011 2233'), findsNothing);
      bridge.calls.clear();
      await press('Test phone approval');
      expect(bridge.calls, ['startApprovalTest']);
      remote.accept(state(step: 'checking'));
      await tester.pumpAndSettle();
      expect(find.text('0011 2233'), findsNothing);
      for (final invalid in ['0011223', '001122334', '0011223a']) {
        remote.accept(state(step: 'code', code: invalid));
        await tester.pump();
        expect(find.textContaining('0011'), findsNothing);
      }
      remote.accept(state(step: 'code'));
      await tester.pumpAndSettle();
      expect(find.text('0011 2233'), findsOneWidget);
      expect(find.text('Disconnect'), findsNothing);
      remote.accept(
        state(step: 'reconnecting', phase: 'connecting', eligible: false),
      );
      await tester.pumpAndSettle();
      expect(find.text('0011 2233'), findsNothing);
      expect(find.textContaining('Reconnecting to verify'), findsOneWidget);
      remote.accept(
        state()..['connectionSetup']['testFeedback'] = 'Test passed.',
      );
      await tester.pumpAndSettle();
      expect(find.text('Test passed.'), findsOneWidget);
      expect(find.text('0011 2233'), findsNothing);
      remote.accept(state(step: 'code'));
      await tester.pumpAndSettle();
      await press('Cancel approval test');
      expect(bridge.calls, ['startApprovalTest', 'cancelApprovalTest']);
      remote.accept(state(step: 'code', phase: 'idle'));
      await tester.pumpAndSettle();
      expect(find.text('0011 2233'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets(
    'direct setup keeps the code hidden until Android verification succeeds',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final bridge = ConnectionBridge();
      final remote = Remote(bridge);
      await tester.pumpWidget(DX340App(remote: remote));
      await tester.pumpAndSettle();
      bridge.calls.clear();
      Json direct(String stage) => setupSnapshot('approval')
        ..['connectionSetup']['verificationCode'] = '00234567'
        ..['connectionSetup']['directStep'] = stage;
      remote.accept(direct('confirm'));
      await tester.pumpAndSettle();
      expect(find.text('Verify this app offline'), findsOneWidget);
      expect(find.text('0023 4567'), findsNothing);
      expect(bridge.calls, isEmpty);
      await tester.tap(find.text('Verify this app'));
      await tester.pump();
      expect(bridge.calls, ['verifyDirect']);
      for (final stage in ['checking', 'unknown']) {
        remote.accept(direct(stage));
        await tester.pump();
        expect(find.text('0023 4567'), findsNothing);
        expect(find.text('Verify this app'), findsNothing);
        expect(find.text('Checking this phone…'), findsOneWidget);
      }
      remote.accept(direct(''));
      await tester.pump();
      expect(find.text('0023 4567'), findsOneWidget);
      remote.accept(setupSnapshot('failed'));
      await tester.pumpAndSettle();
      expect(find.text('0023 4567'), findsNothing);
      expect(find.text('Allow PIN setup'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets(
    'only a live certified Android session may confirm first PIN setup',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final bridge = ConnectionBridge();
      final remote = Remote(bridge);
      await tester.pumpWidget(DX340App(remote: remote));
      await tester.pumpAndSettle();
      Json connected({bool certified = true}) => setupSnapshot('connected')
        ..['connectionSetup']['canCheckDirect'] = true
        ..['connectionSetup']['canConfirmOwner'] = certified;
      remote.accept(connected(certified: false));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Setup').last);
      await tester.pumpAndSettle();
      Future<void> press(String label) async {
        if (find.text(label).evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            find.text(label),
            100,
            maxScrolls: 12,
          );
        }
        await tester.ensureVisible(find.text(label));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await press('Privacy');
      expect(find.text('Allow PIN setup'), findsNothing);
      bridge.calls.clear();
      await press('Check this phone');
      expect(bridge.calls, ['checkDirect']);
      remote.accept(connected());
      await tester.pumpAndSettle();
      await press('Allow PIN setup');
      expect(find.text('Allow PIN setup?'), findsOneWidget);
      await press('Cancel');
      expect(bridge.calls, ['checkDirect']);
      await press('Allow PIN setup');
      await press('Allow on this player');
      expect(bridge.calls, ['checkDirect', 'confirmOwner']);
      await press('Allow PIN setup');
      remote.accept(setupSnapshot('idle'));
      remote.accept(connected());
      await tester.pumpAndSettle();
      await press('Allow on this player');
      expect(bridge.calls.where((call) => call == 'confirmOwner').length, 1);
      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    },
  );

  for (final brightness in Brightness.values) {
    for (final highContrast in [false, true]) {
      testWidgets(
        'iPhone actions have readable contrast on Player and Setup $brightness highContrast=$highContrast',
        (tester) async {
          debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
          addTearDown(() => debugDefaultTargetPlatformOverride = null);
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.platformBrightnessTestValue = brightness;
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              FakeAccessibilityFeatures(highContrast: highContrast);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
          final remote = Remote(ConnectionBridge());
          await tester.pumpWidget(DX340App(remote: remote));
          await tester.pumpAndSettle();
          final original = CupertinoTheme.of(
            tester.element(find.text('Connect')),
          ).primaryColor;
          await tester.tap(find.text('Setup').last);
          await tester.pumpAndSettle();
          final theme = CupertinoTheme.of(tester.element(find.text('Connect')));
          double contrast(Color a, Color b) {
            final x = a.computeLuminance(), y = b.computeLuminance();
            return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
          }

          expect(
            contrast(theme.primaryColor, theme.primaryContrastingColor),
            greaterThanOrEqualTo(4.5),
          );
          expect(
            contrast(theme.primaryColor, theme.scaffoldBackgroundColor),
            greaterThanOrEqualTo(4.5),
          );
          expect(
            contrast(original, theme.scaffoldBackgroundColor),
            greaterThanOrEqualTo(4.5),
          );
          final tabs = tester.widget<CupertinoTabBar>(
            find.byType(CupertinoTabBar),
          );
          for (final color in [tabs.activeColor!, tabs.inactiveColor]) {
            expect(
              contrast(color, tabs.backgroundColor!),
              greaterThanOrEqualTo(4.5),
            );
          }
          await tester.tap(find.text('Player').last);
          await tester.pumpAndSettle();
          expect(
            CupertinoTheme.of(
              tester.element(find.text('Connect')),
            ).primaryColor,
            original,
          );
          await tester.tap(find.text('Setup').last);
          await tester.pumpAndSettle();
          remote.accept(setupSnapshot('connected'));
          await tester.pumpAndSettle();
          final disconnect = tester.widget<CupertinoButton>(
            find.ancestor(
              of: find.text('Disconnect'),
              matching: find.byType(CupertinoButton),
            ),
          );
          expect(
            contrast(
              disconnect.foregroundColor!,
              theme.scaffoldBackgroundColor,
            ),
            greaterThanOrEqualTo(highContrast ? 7 : 4.5),
          );
          await tester.pumpWidget(const SizedBox.shrink());
          debugDefaultTargetPlatformOverride = null;
        },
      );
    }
  }

  test(
    'one Connect requests permission and connects once; never sends playback',
    () async {
      final bridge = ConnectionBridge()..permission = Completer<bool>();
      final remote = Remote(bridge);
      final first = remote.connectPlayer(apple: false);
      await remote.connectPlayer(apple: false);
      expect(bridge.calls, ['permissions']);
      bridge.permission!.complete(true);
      await first;
      expect(bridge.calls, ['permissions', 'connectPlayer']);
      remote.accept(setupSnapshot('approval'));
      await remote.connectPlayer(apple: false);
      expect(bridge.calls, hasLength(2));
      remote.dispose();
    },
  );

  test('denial does not connect or treat permission as a grant', () async {
    final bridge = ConnectionBridge()..allowed = false;
    final remote = Remote(bridge);
    await remote.connectPlayer(apple: false);
    expect(bridge.calls, ['permissions']);
    expect(remote.connectionPhase, 'permission');
    expect(remote.authorized, isFalse);
    remote.dispose();
  });

  for (final failedBridge in [false, true]) {
    test(
      'late permission result cannot connect after ${failedBridge ? 'bridge failure' : 'Cancel'}',
      () async {
        final bridge = ConnectionBridge()..permission = Completer<bool>();
        final remote = Remote(bridge);
        final first = remote.connectPlayer(apple: false);
        if (failedBridge) {
          remote.accept({'bridgeVersion': 99});
        } else {
          await remote.cancelConnection();
        }
        bridge.permission!.complete(true);
        await first;
        expect(bridge.calls.contains('connectPlayer'), isFalse);
        expect(remote.connectionInProgress, isFalse);
        expect(remote.authorized, isFalse);
        remote.dispose();
      },
    );
  }

  test(
    'choosing another player is explicit and does not start playback',
    () async {
      final bridge = ConnectionBridge();
      final remote = Remote(bridge)..accept(setupSnapshot('connected'));
      await remote.connectPlayer(apple: false);
      expect(bridge.calls, isEmpty);
      // An old or incomplete bridge cannot drop the live link to search.
      await remote.connectPlayer(apple: false, choose: true);
      expect(bridge.calls, isEmpty);
      remote.accept(setupSnapshot('idle'));
      await remote.connectPlayer(apple: false, choose: true);
      expect(bridge.calls, ['permissions', 'searchPlayers']);
      remote.dispose();
    },
  );

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      '$platform a saved older player can be changed without opening setup options or scrolling',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        tester.view.physicalSize = const Size(360, 720);
        tester.view.devicePixelRatio = 1;
        tester.view.padding = const FakeViewPadding(top: 40, bottom: 24);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPadding);
        final bridge = ConnectionBridge();
        final remote = Remote(bridge);
        await tester.pumpWidget(DX340App(remote: remote));
        await tester.pumpAndSettle();
        remote.accept(
          setupSnapshot('idle')..['connectionSetup']['needsAppSetup'] = true,
        );
        await tester.pumpAndSettle();
        bridge.calls.clear();
        final choose = find.text('Choose another player');
        expect(choose.hitTestable(), findsOneWidget);
        final y = tester.getCenter(choose).dy;
        expect(y, lessThan(tester.getCenter(find.text('Setup').last).dy - 70));
        expect(y, greaterThan(tester.getCenter(find.text('Connect')).dy));
        expect(y, lessThan(tester.getCenter(find.text('More options')).dy));
        await tester.tap(choose);
        await tester.pump(const Duration(milliseconds: 350));
        expect(bridge.calls.last, 'searchPlayers');
        expect(bridge.calls, isNot(contains('connectPlayer')));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform an unavailable player needs discovery before approval',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        tester.view.physicalSize = const Size(360, 680);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final bridge = ConnectionBridge();
        final remote = Remote(bridge);
        await tester.pumpWidget(DX340App(remote: remote));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Setup').last);
        await tester.pumpAndSettle();
        bridge.calls.clear();
        for (final issue in ['service', 'empty']) {
          for (final saved in [false, true]) {
            remote.accept(
              setupSnapshot('failed')
                ..['status'] = 'Native diagnostic'
                ..['connectionSetup']['discoveryIssue'] = issue
                ..['connectionSetup']['needsAppSetup'] = !saved,
            );
            await tester.pumpAndSettle();
            expect(
              find.text(
                issue == 'service'
                    ? 'Companion unavailable'
                    : 'No players found',
              ),
              findsOneWidget,
            );
            expect(find.textContaining('Open DAP Companion'), findsOneWidget);
            expect(find.textContaining('owner PIN'), findsNothing);
            expect(
              find.textContaining('sends Android app verification'),
              findsNothing,
            );
            expect(
              find.text('Connect to DX340'),
              saved ? findsOneWidget : findsNothing,
            );
            expect(find.text('Choose another player'), findsNothing);
            expect(find.text('More options'), findsNothing);
            expect(find.text('Search again'), findsOneWidget);
            expect(bridge.calls, isEmpty);
          }
        }
        remote.accept(
          snapshot(authorized: false)
            ..['connectionSetup'] = {
              'phase': 'failed',
              'discoveryIssue': 'service',
            },
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Search again'));
        await tester.pumpAndSettle();
        expect(bridge.calls, ['permissions', 'searchPlayers']);
        remote.accept(
          snapshot(authorized: false)
            ..['connectionSetup'] = {
              'phase': 'idle',
              'discoveryIssue': 'service',
            },
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('tap Add phone'), findsOneWidget);
        expect(find.text('Search again'), findsNothing);
        remote.accept(
          setupSnapshot('failed')
            ..['connectionSetup']['needsAppSetup'] = true
            ..['status'] = 'Approval interrupted',
        );
        await tester.pumpAndSettle();
        expect(find.text('Approval interrupted'), findsOneWidget);
        expect(find.textContaining('tap Add phone'), findsOneWidget);
        expect(find.text('Connect'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets('$platform installation ID fits narrow screens at large text', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(320, 650);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final bridge = ConnectionBridge();
      final remote = Remote(bridge);
      await tester.pumpWidget(DX340App(remote: remote));
      await tester.pumpAndSettle();
      bridge.calls.clear();
      remote.accept(
        setupSnapshot('certificate')
          ..['connectionSetup']['installationID'] =
              '0123456789ABCDEF0000FFFFAAAABBBB',
      );
      await tester.pumpAndSettle();
      for (final value in [
        '0123 4567 89AB CDEF',
        '0000 FFFF AAAA BBBB',
        'Reconnect for approval',
      ]) {
        await tester.scrollUntilVisible(
          find.text(value),
          140,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text(value), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      await tester.ensureVisible(find.text('Reconnect for approval'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reconnect for approval'));
      await tester.pumpAndSettle();
      expect(bridge.calls, contains('connectPlayer'));
      expect(bridge.calls, isNot(contains('send')));
      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('$platform certificate and approval are separate steps', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final bridge = ConnectionBridge();
      final remote = Remote(bridge);
      await tester.pumpWidget(DX340App(remote: remote));
      await tester.pumpAndSettle();
      bridge.calls.clear();
      const id = '0123456789ABCDEF0000FFFFAAAABBBB';
      for (final invalid in ['invalid', id.toLowerCase(), '${id}0', 12345678]) {
        remote.accept(
          setupSnapshot('certificate')
            ..['connectionSetup']['installationID'] = invalid,
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('full installation ID'), findsOneWidget);
        expect(find.text('Installation ID'), findsNothing);
      }
      remote.accept(
        setupSnapshot('certificate')
          ..['connectionSetup']['installationID'] = id
          ..['connectionSetup']['verificationCode'] = '01234567',
      );
      await tester.pumpAndSettle();
      expect(find.text('0123 4567 89AB CDEF'), findsOneWidget);
      expect(find.text('0000 FFFF AAAA BBBB'), findsOneWidget);
      expect(find.text('0123 4567'), findsNothing);
      expect(find.text('Connect to DX340'), findsNothing);
      expect(find.text('Reconnect for approval'), findsOneWidget);
      expect(find.text('Cancel connection'), findsOneWidget);
      expect(bridge.calls, isEmpty);
      await tester.tap(find.text('Setup').last);
      await tester.pumpAndSettle();
      expect(find.text('Installation ID'), findsOneWidget);
      remote.accept(
        setupSnapshot('approval')
          ..['connectionSetup']['installationID'] = id
          ..['connectionSetup']['verificationCode'] = '01234567',
      );
      await tester.pump();
      expect(find.text('0123 4567 89AB CDEF'), findsNothing);
      expect(find.text('0123 4567'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('$platform upgrade guidance and code apply to one live setup', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final bridge = ConnectionBridge();
      final remote = Remote(bridge);
      await tester.pumpWidget(DX340App(remote: remote));
      await tester.pumpAndSettle();
      bridge.calls.clear();
      remote.accept(
        setupSnapshot('idle')..['connectionSetup']['needsAppSetup'] = true,
      );
      await tester.pumpAndSettle();
      expect(find.text('Ready to reconnect'), findsNothing);
      expect(find.text('Connect your player'), findsOneWidget);
      expect(find.textContaining('tap Add phone'), findsOneWidget);
      expect(find.textContaining('need a certificate'), findsNothing);
      expect(find.text('Connect'), findsOneWidget);
      expect(bridge.calls, isEmpty);
      await tester.tap(find.text('Setup').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('tap Add phone'), findsOneWidget);
      expect(find.text('Connect your player'), findsOneWidget);
      for (final invalid in ['1234567', '0012345x', '001234567', 12345678]) {
        remote.accept(
          setupSnapshot('approval')
            ..['connectionSetup']['verificationCode'] = invalid,
        );
        await tester.pump();
        expect(
          find.textContaining('Waiting for a verification'),
          findsOneWidget,
        );
      }
      remote.accept(
        setupSnapshot('approval')
          ..['connectionSetup']['compareCode'] = true
          ..['connectionSetup']['verificationCode'] = '00123456',
      );
      await tester.pump();
      expect(find.text('0012 3456'), findsOneWidget);
      expect(find.text('Compare the codes'), findsOneWidget);
      expect(find.textContaining('tap Codes match'), findsOneWidget);
      expect(find.textContaining('Enter these 8 digits'), findsNothing);
      remote.accept(
        setupSnapshot('failed')
          ..['connectionSetup']['verificationCode'] = '00123456',
      );
      await tester.pumpAndSettle();
      expect(find.text('0012 3456'), findsNothing);
      expect(bridge.calls, isEmpty);
      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets(
      '$platform first connection can finish on Player with no extra setup tap',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final bridge = ConnectionBridge();
        final remote = Remote(bridge);
        await tester.pumpWidget(DX340App(remote: remote));
        await tester.pumpAndSettle();
        bridge.calls.clear();
        if (platform == TargetPlatform.android) {
          remote.accept(
            snapshot(authorized: false)
              ..['connectionSetup'] = {'phase': 'permission'},
          );
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Connect'));
        await tester.pump();
        expect(bridge.calls, ['permissions', 'connectPlayer']);
        remote.accept(
          snapshot(authorized: false)
            ..['connectionSetup'] = {'phase': 'choosing'}
            ..['devices'] = [
              {'id': 'abc123', 'name': 'Test'},
            ],
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Connect to Test · abc123'));
        await tester.pump();
        expect(bridge.calls, ['permissions', 'connectPlayer', 'connect']);
        remote.accept(
          snapshot(authorized: false)
            ..['connectionSetup'] = {'phase': 'connecting'},
        );
        await tester.pump();
        expect(
          find.textContaining(
            platform == TargetPlatform.iOS
                ? 'Swipe down on the player'
                : 'Swipe down on both devices',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('only matching codes'), findsOneWidget);
        remote.accept(
          snapshot(authorized: false)
            ..['connectionSetup'] = {
              'phase': 'approval',
              'verificationCode': '00234567',
            },
        );
        await tester.pump();
        expect(find.text('Approve this phone on your player'), findsOneWidget);
        expect(find.text('0023 4567'), findsOneWidget);
        expect(find.text('Cancel connection'), findsOneWidget);
        remote.accept(
          setupSnapshot('connected')..['state']['title'] = 'First album track',
        );
        await tester.pumpAndSettle();
        expect(find.text('First album track'), findsOneWidget);
        expect(find.text('0023 4567'), findsNothing);
        expect(find.text('Open Player'), findsNothing);
        expect(bridge.calls, ['permissions', 'connectPlayer', 'connect']);
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets('$platform offline preview requires a real track', (t) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final r = Remote(ConnectionBridge());
      await t.pumpWidget(DX340App(remote: r));
      await t.pumpAndSettle();
      for (final title in ['No active track', '  ', 'Saved song']) {
        r.accept(setupSnapshot('idle')..['state']['title'] = title);
        await t.pumpAndSettle();
        expect(
          find.text('Last track · offline'),
          title == 'Saved song' ? findsOneWidget : findsNothing,
        );
        expect(find.text('No active track'), findsNothing);
      }
      await t.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('$platform Setup shows only the relevant connection step', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = platform == TargetPlatform.iOS
          ? const Size(420, 912)
          : const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue =
          platform == TargetPlatform.iOS ? 3.2 : 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final remote = Remote(ConnectionBridge());
      await tester.pumpWidget(DX340App(remote: remote));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Setup').last);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Connect'), 150);
      expect(find.text('Connect'), findsOneWidget);
      expect(find.text('Find DX340'), findsNothing);
      expect(find.text('Retry authorization after approval'), findsNothing);
      remote.accept(setupSnapshot('approval'));
      await tester.pump();
      await tester.scrollUntilVisible(find.text('Cancel connection'), 150);
      expect(find.text('Connect to DX340'), findsNothing);
      expect(find.text('Cancel connection'), findsOneWidget);
      expect(find.text('Disconnect'), findsNothing);
      remote.accept(setupSnapshot('connected'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Disconnect'), 150);
      expect(find.text('Open Player'), findsOneWidget);
      expect(find.text('Disconnect'), findsOneWidget);
      expect(find.text('Cancel connection'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = null;
    });
  }
}

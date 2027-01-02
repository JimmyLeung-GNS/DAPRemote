import 'dart:async';
import 'package:dx340_phone/main.dart';
import 'package:dx340_phone/remote.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'remote_test.dart' show FakeBridge, snapshot;

const active = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const second = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const playerOne = {'name': 'Studio', 'id': 'AB:CD:EF:12:34:01', 'known': true};
const playerTwo = {'name': 'Studio', 'id': 'AB:CD:EF:12:34:02'};
const waitOne = 'da900f32-1956-414e-93ad-eb1934ad8308';
const waitTwo = 'B838AA97-C9C8-4CB9-BB01-B943241AF612';
const spare = {'name': 'DX180', 'id': 'AA:BB:CC:11:22:33', 'known': true};

Json waiting({
  String wait = waitOne,
  String phase = '',
  String ticket = 'scan-wait',
  List<Json> choices = const [],
}) => snapshot(authorized: false)
  ..['connectionSetup'] = {
    'phase': 'waiting',
    'hasSavedPlayer': true,
    'resumeOnOpen': true,
    'savedName': 'DX340',
    'waitTicket': wait,
    if (phase.isNotEmpty) 'nearbyPhase': phase,
    if (phase.isNotEmpty) 'nearbyTicket': ticket,
  }
  ..['devices'] = choices;

Json connected({
  String player = active,
  String phase = '',
  String ticket = 'scan-1',
  bool pending = false,
  List<Json> choices = const [],
}) => snapshot(source: 'com.apple.android.music', mutation: pending)
  ..['connectionSetup'] = {
    'phase': 'connected',
    'hasSavedPlayer': true,
    'resumeOnOpen': true,
    'savedName': player == active ? 'Pocket' : 'Studio',
    'coverScope': player,
    if (phase.isNotEmpty) 'nearbyPhase': phase,
    if (phase.isNotEmpty) 'nearbyTicket': ticket,
  }
  ..['devices'] = choices;

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    Future<Remote> setup(WidgetTester tester, FakeBridge bridge) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final remote = Remote(bridge);
      await tester.pumpWidget(DapRemoteApp(remote: remote));
      await tester.pumpAndSettle();
      expect(find.text('DAP Remote'), findsOneWidget);
      expect(find.textContaining('DX340'), findsNothing);
      await tester.tap(find.text('Setup').last);
      await tester.pumpAndSettle();
      remote.accept(connected());
      await tester.pumpAndSettle();
      bridge.calls.clear();
      return remote;
    }

    testWidgets(
      '$platform leaving the app open does not relaunch, scan, or connect to a different player',
      (tester) async {
        final bridge = FakeBridge();
        final remote = await setup(tester, bridge);
        final status = platform == TargetPlatform.android
            ? 'Remote will reconnect in the background when your player is nearby. Keep Bluetooth and phone control on.'
            : 'Keep Remote open. It will reconnect when your player is nearby with Bluetooth and phone control on.';
        final progress = waiting(wait: waitTwo)..['status'] = status;
        remote.accept(progress);
        await tester.pump();
        final cancel = find.text('Cancel connection');
        final choose = find.text('Choose another player');
        expect(find.text('Waiting for DX340'), findsOneWidget);
        expect(find.textContaining(status), findsOneWidget);
        final y = tester.getCenter(cancel).dy;
        await tester.pump(const Duration(minutes: 8));
        expect(bridge.calls, isEmpty);
        expect(remote.waitTicket, waitTwo);
        expect(tester.getCenter(cancel).dy, y);
        expect(choose.hitTestable(), findsOneWidget);
        expect(remote.can('canPlay'), isFalse);
        await tester.tap(cancel);
        await tester.pump(const Duration(milliseconds: 350));
        expect(bridge.calls.map((call) => call.$1), ['disconnect']);
        expect(remote.waitTicket, isEmpty);
        expect(remote.resumeOnOpen, isFalse);
        expect(find.text('Waiting for DX340'), findsNothing);
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform choose a different player during a saved wait without disconnecting',
      (tester) async {
        final bridge = FakeBridge();
        final remote = await setup(tester, bridge);
        remote.accept(waiting());
        await tester.pump();
        final choose = find.text('Choose another player');
        expect(choose, findsOneWidget);
        final cancel = find.text('Cancel connection');
        final before = tester.getCenter(cancel);
        expect(bridge.calls, isEmpty);
        await tester.tap(choose);
        await tester.pump(const Duration(milliseconds: 350));
        expect(bridge.calls.single.$1, 'searchNearby');
        expect(bridge.calls.single.$2, {'wait': waitOne});
        remote.accept(waiting(phase: 'searching'));
        await tester.pump();
        expect(tester.getCenter(cancel), before);
        expect(find.textContaining('still connected'), findsNothing);
        expect(find.text('Keep waiting for DX340'), findsOneWidget);
        remote.accept(waiting(phase: 'ready', choices: [spare]));
        await tester.pump();
        expect(bridge.calls, hasLength(1));
        expect(remote.can('canPlay'), isFalse);
        expect(remote.savedPlayerName, 'DX340');
        expect(remote.resumeOnOpen, isTrue);
        final target = find.text('Switch to DX180 · 112233 · Used before');
        await tester.ensureVisible(target);
        await tester.pump();
        await tester.tap(target);
        await tester.pump(const Duration(milliseconds: 350));
        expect(bridge.calls.map((call) => call.$1), [
          'searchNearby',
          'switchPlayer',
        ]);
        expect(bridge.calls.last.$2, {
          'ticket': 'scan-wait',
          'id': spare['id'],
        });
        expect(remote.authorized, isFalse);
        expect(remote.savedPlayerName, 'DX340');
        remote.accept(
          connected(player: second)..['connectionSetup']['savedName'] = 'DX180',
        );
        await tester.pumpAndSettle();
        expect(remote.savedPlayerName, 'DX180');
        expect(find.text('Nearby players'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform compact reconnect keeps the first player and both exits visible',
      (tester) async {
        final bridge = FakeBridge();
        final remote = await setup(tester, bridge);
        tester.view.physicalSize = const Size(360, 720);
        tester.view.padding = const FakeViewPadding(top: 40, bottom: 24);
        addTearDown(tester.view.resetPadding);
        final cancel = find.text('Cancel connection');
        final stay = find.text('Keep waiting for DX340 · AABBCC');
        final target = find.text('Switch to DX180 · 112233 · Used before');

        Future<void> update(
          String phase, [
          List<Json> choices = const [],
        ]) async {
          remote.accept(
            waiting(phase: phase, choices: choices)
              ..['connectionSetup']['activeSuffix'] = 'AABBCC',
          );
          await tester.pump(const Duration(milliseconds: 80));
        }

        void visible(Finder item) {
          final tabs = tester
              .getTopLeft(find.byKey(const ValueKey('tab-3')))
              .dy;
          expect(item.hitTestable(), findsOneWidget);
          expect(tester.getBottomLeft(item).dy + 16, lessThan(tabs));
        }

        await update('');
        visible(cancel);
        final origin = tester.getCenter(cancel);
        final choose = find.text('Choose another player');
        visible(choose);
        await tester.tap(choose);
        await tester.pump(const Duration(milliseconds: 350));
        expect(bridge.calls.single.$1, 'searchNearby');
        await update('searching');
        visible(stay);
        final stayAt = tester.getCenter(stay);
        await update('searching', [spare]);
        visible(target);
        final choiceAt = tester.getCenter(target);
        await update('ready', [spare]);
        expect(tester.getCenter(cancel), origin);
        expect(tester.getCenter(stay), stayAt);
        expect(tester.getCenter(target), choiceAt);
        visible(target);
        await tester.tap(stay);
        await tester.pump(const Duration(milliseconds: 350));
        expect(bridge.calls.last.$1, 'cancelNearby');
        expect(bridge.calls.last.$2, {'ticket': 'scan-wait'});
        expect(remote.waitTicket, waitOne);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform short reconnect keeps the current player reachable at large text',
      (tester) async {
        final bridge = FakeBridge();
        final remote = await setup(tester, bridge);
        tester.view.physicalSize = const Size(320, 568);
        tester.view.padding = const FakeViewPadding(top: 40, bottom: 24);
        tester.platformDispatcher.textScaleFactorTestValue = 1.35;
        addTearDown(tester.view.resetPadding);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final stay = find.text('Keep waiting for DX340 · AABBCC');
        Offset? anchor;
        for (final phase in [
          'searching',
          'ready',
          'empty',
          'failed',
          'expired',
        ]) {
          remote.accept(
            waiting(phase: phase, choices: phase == 'ready' ? [spare] : [])
              ..['connectionSetup']['activeSuffix'] = 'AABBCC',
          );
          await tester.pump();
          expect(stay.hitTestable(), findsOneWidget, reason: phase);
          anchor ??= tester.getCenter(stay);
          expect(tester.getCenter(stay), anchor);
          final tabs = tester
              .getTopLeft(find.byKey(const ValueKey('tab-3')))
              .dy;
          expect(tester.getBottomLeft(stay).dy + 14, lessThan(tabs));
          expect(find.text('Cancel connection').hitTestable(), findsOneWidget);
        }
        expect(bridge.calls, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform expired alternatives keep waiting and ignore late taps and snapshots',
      (tester) async {
        final bridge = FakeBridge();
        final remote = await setup(tester, bridge);
        remote.accept(waiting(phase: 'ready', choices: [spare]));
        await tester.pump();
        final target = find.textContaining('Switch to DX180');
        await tester.ensureVisible(target);
        await tester.pump();
        final gesture = await tester.startGesture(tester.getCenter(target));
        remote.accept(waiting(phase: 'expired', choices: [spare]));
        await tester.pump();
        await gesture.up();
        remote.accept(waiting(phase: 'ready', choices: [spare]));
        await tester.pump();
        expect(target, findsNothing);
        expect(remote.nearbyPhase, 'expired');
        expect(remote.devices, isEmpty);
        expect(remote.waitTicket, waitOne);
        expect(find.textContaining('still nearby'), findsOneWidget);
        await remote.switchPlayer('scan-wait', spare['id'] as String);
        expect(bridge.calls, isEmpty);
        final refresh = find.text('Search again');
        await tester.ensureVisible(refresh);
        await tester.pump();
        await tester.tap(refresh);
        await tester.pump(const Duration(milliseconds: 350));
        expect(bridge.calls.single.$1, 'searchNearby');
        expect(bridge.calls.single.$2, {'wait': waitOne});
        remote.accept(waiting(phase: 'searching', ticket: 'next'));
        remote.accept(
          waiting(phase: 'ready', ticket: 'next', choices: [spare]),
        );
        remote.accept(waiting(phase: 'expired'));
        await tester.pump();
        expect(target, findsOneWidget);
        expect(remote.nearbyTicket, 'next');
        expect(remote.waitTicket, waitOne);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform an empty reconnect search can retry without scrolling',
      (tester) async {
        final bridge = FakeBridge();
        final remote = await setup(tester, bridge);
        tester.view.physicalSize = const Size(360, 720);
        tester.view.padding = const FakeViewPadding(top: 40, bottom: 24);
        addTearDown(tester.view.resetPadding);
        remote.accept(
          waiting(phase: 'empty')
            ..['connectionSetup']['activeSuffix'] = 'AABBCC',
        );
        await tester.pump();
        expect(find.textContaining('No other players found'), findsOneWidget);
        final stay = find.text('Keep waiting for DX340 · AABBCC');
        expect(stay.hitTestable(), findsOneWidget);
        final retry = find.text('Search again');
        expect(retry.hitTestable(), findsOneWidget);
        final tabs = tester.getTopLeft(find.byKey(const ValueKey('tab-3'))).dy;
        expect(tester.getBottomLeft(retry).dy + 16, lessThan(tabs));
        await tester.tap(retry);
        await tester.pump(const Duration(milliseconds: 350));
        expect(bridge.calls.single.$1, 'searchNearby');
        expect(bridge.calls.single.$2, {'wait': waitOne});
        expect(remote.waitTicket, waitOne);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform Player can search during a saved wait on a short screen',
      (tester) async {
        final bridge = FakeBridge();
        final remote = await setup(tester, bridge);
        tester.view.physicalSize = const Size(320, 568);
        tester.platformDispatcher.textScaleFactorTestValue = 1.35;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        remote.accept(waiting());
        await tester.pump();
        await tester.tap(find.text('Player').last);
        await tester.pump(const Duration(milliseconds: 350));
        final choose = find.text('Choose another player');
        await tester.scrollUntilVisible(choose.hitTestable(), 95);
        await tester.pump();
        bridge.calls.clear();
        await tester.tap(choose);
        await tester.pump(const Duration(milliseconds: 350));
        expect(bridge.calls.single.$1, 'searchNearby');
        expect(bridge.calls.single.$2, {'wait': waitOne});
        remote.accept(waiting(phase: 'searching', choices: [spare]));
        await tester.pump();
        final target = find.text('Switch to DX180 · 112233 · Used before');
        await tester.scrollUntilVisible(target.hitTestable(), 105);
        await tester.pump();
        final y = tester.getCenter(target).dy;
        remote.accept(waiting(phase: 'ready', choices: [spare]));
        await tester.pump();
        expect(tester.getCenter(target).dy, y);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Queue').last);
        await tester.pump(const Duration(milliseconds: 350));
        expect(bridge.calls.map((call) => call.$1), [
          'searchNearby',
          'cancelNearby',
        ]);
        expect(remote.resumeOnOpen, isTrue);
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform empty scan keeps the original wait and an old tap cannot restart it',
      (tester) async {
        final bridge = FakeBridge();
        final remote = await setup(tester, bridge);
        remote.accept(waiting(phase: 'empty'));
        await tester.pump();
        final keep = find.text('Keep waiting for DX340');
        await tester.ensureVisible(keep);
        await tester.pump();
        await tester.tap(keep);
        await tester.pump(const Duration(milliseconds: 350));
        expect(bridge.calls.single.$1, 'cancelNearby');
        expect(remote.resumeOnOpen, isTrue);
        expect(remote.connectionPhase, 'waiting');
        final action = find.text('Choose another player');
        await tester.ensureVisible(action);
        await tester.pump();
        final press = await tester.startGesture(tester.getCenter(action));
        remote.accept(waiting(wait: waitTwo));
        await press.up();
        await tester.pump(const Duration(milliseconds: 350));
        expect(bridge.calls, hasLength(1));
        remote.accept(
          waiting(
            wait: waitTwo,
            phase: 'ready',
            ticket: 'new-wait',
            choices: [spare],
          ),
        );
        await tester.pump();
        final row = find.text('Switch to DX180 · 112233 · Used before');
        await tester.ensureVisible(row);
        await tester.pump();
        final touch = await tester.startGesture(tester.getCenter(row));
        remote.accept(connected());
        await touch.up();
        await tester.pumpAndSettle();
        expect(bridge.calls, hasLength(1));
        expect(remote.authorized, isTrue);
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform distinguishes three same-name players without full IDs',
      (tester) async {
        final bridge = FakeBridge();
        final remote = await setup(tester, bridge);
        final data = connected(
          player: second,
          phase: 'ready',
          choices: [
            playerOne,
            {'name': 'Studio', 'id': 'AB:CD:FF:12:34:01'},
          ],
        );
        data['connectionSetup']['activeSuffix'] = '123404';
        remote.accept(data);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Switch to Studio · 123401 · #2').hitTestable(),
          100,
        );
        await tester.pumpAndSettle();
        expect(find.text('Stay with Studio · 123404'), findsOneWidget);
        expect(
          find.text('Switch to Studio · 123401 · #1 · Used before'),
          findsOneWidget,
        );
        expect(find.textContaining('ABCD'), findsNothing);
        await tester.tap(find.text('Switch to Studio · 123401 · #2'));
        await tester.pump();
        expect(bridge.calls.single.$2, {
          'ticket': 'scan-1',
          'id': 'AB:CD:FF:12:34:01',
        });
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform search retains the link until an exact player is chosen',
      (tester) async {
        final bridge = FakeBridge();
        final remote = await setup(tester, bridge);
        final button = find.text('Choose another player');
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pump();
        expect(bridge.calls.single.$1, 'searchNearby');
        expect(bridge.calls.single.$2, {'player': active});
        remote.accept(connected(phase: 'searching'));
        await tester.pump();
        expect(remote.authorized, isTrue);
        expect(remote.resumeOnOpen, isTrue);
        expect(find.text('Disconnect'), findsOneWidget);
        expect(find.text('Cancel connection'), findsNothing);
        remote.accept(
          connected(phase: 'ready', choices: [playerOne, playerTwo]),
        );
        await tester.pumpAndSettle();
        final target = find.text('Switch to Studio · 123401 · Used before');
        await tester.scrollUntilVisible(
          find.text('Switch to Studio · 123402').hitTestable(),
          110,
        );
        await tester.pumpAndSettle();
        expect(target.hitTestable(), findsOneWidget);
        expect(
          find.text('Switch to Studio · 123402').hitTestable(),
          findsOneWidget,
        );
        expect(bridge.calls, hasLength(1));
        await tester.tap(target);
        await tester.pump();
        expect(bridge.calls.map((call) => call.$1), [
          'searchNearby',
          'switchPlayer',
        ]);
        expect(bridge.calls.last.$2, {
          'ticket': 'scan-1',
          'id': playerOne['id'],
        });
        remote.accept(connected(player: second));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('Connected to Studio'), -125);
        expect(find.text('Nearby players'), findsNothing);
        expect(remote.savedPlayerName, 'Studio');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform missing player and failed scans keep the old controls',
      (tester) async {
        final bridge = FakeBridge();
        final remote = await setup(tester, bridge);
        for (final phase in ['empty', 'failed']) {
          remote.accept(connected(phase: phase, ticket: phase));
          await tester.pumpAndSettle();
          final stay = find.text('Stay with Pocket');
          await tester.scrollUntilVisible(stay.hitTestable(), 100);
          await tester.pumpAndSettle();
          expect(
            find.textContaining(
              phase == 'empty'
                  ? 'No other players found'
                  : 'Search interrupted',
            ),
            findsOneWidget,
          );
          await tester.tap(stay);
          await tester.pumpAndSettle();
          expect(bridge.calls.last.$1, 'cancelNearby');
          expect(bridge.calls.last.$2, {'ticket': phase});
          expect(remote.authorized, isTrue);
          expect(remote.can('canPlay'), isTrue);
          expect(remote.resumeOnOpen, isTrue);
          expect(find.text('Choose another player'), findsOneWidget);
        }
        expect(bridge.calls, hasLength(2));
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform finishing an ordinary search keeps the first player and Cancel in place',
      (tester) async {
        final bridge = FakeBridge();
        final remote = await setup(tester, bridge);
        tester.view.physicalSize = const Size(340, 650);
        tester.platformDispatcher.textScaleFactorTestValue = 1.35;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        void search(String phase) {
          remote.accept(
            snapshot(authorized: false)
              ..['connectionSetup'] = {'phase': phase}
              ..['devices'] = [playerOne, playerTwo],
          );
        }

        search('searching');
        await tester.pump();
        final row = find.text('Connect to Studio · 123401 · Used before');
        final cancel = find.text('Cancel connection');
        await tester.scrollUntilVisible(cancel.hitTestable(), 90);
        await tester.pump();
        expect(row.hitTestable(), findsOneWidget);
        final before = tester.getCenter(row);
        final press = await tester.startGesture(before);
        final cancelPoint = tester.getCenter(cancel);
        search('choosing');
        await tester.pump();
        expect(tester.getCenter(row), before);
        expect(tester.getCenter(cancel), cancelPoint);
        await press.up();
        await tester.pump(const Duration(milliseconds: 400));
        expect(bridge.calls.single.$1, 'connect');
        expect(bridge.calls.single.$2, {'id': playerOne['id']});
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform a namesake arriving mid-search cannot move the first choice',
      (tester) async {
        final bridge = FakeBridge();
        final remote = await setup(tester, bridge);
        tester.view.physicalSize = const Size(320, 568);
        tester.platformDispatcher.textScaleFactorTestValue = 1.50;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        const namesake = {'name': 'DX340', 'id': 'AA:BB:CC:55:66:77'};
        void show(List<Json> choices, {String phase = 'searching'}) {
          remote.accept(
            waiting(phase: phase, choices: choices)
              ..['connectionSetup']['activeSuffix'] = 'AABBCC',
          );
        }

        show([spare]);
        await tester.pump();
        final current = find.text('Keep waiting for DX340 · AABBCC');
        await tester.scrollUntilVisible(current.hitTestable(), 90);
        await tester.pump();
        expect(current, findsOneWidget);
        final row = find.text('Switch to DX180 · 112233 · Used before');
        await tester.scrollUntilVisible(row.hitTestable(), 90);
        await tester.pump();
        final point = tester.getCenter(row);
        final press = await tester.startGesture(point);
        show([spare, namesake]);
        await tester.pump();
        expect(tester.getCenter(row), point);
        show([spare, namesake], phase: 'ready');
        await tester.pump();
        expect(tester.getCenter(row), point);
        await press.up();
        await tester.pump(const Duration(milliseconds: 400));
        expect(bridge.calls.single.$2, {
          'ticket': 'scan-wait',
          'id': spare['id'],
        });
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform an old finger release cannot accept a replacement result',
      (tester) async {
        final bridge = FakeBridge();
        final remote = await setup(tester, bridge);
        remote.accept(connected(phase: 'ready', choices: [playerTwo]));
        await tester.pumpAndSettle();
        final target = find.text('Switch to Studio · 123402');
        await tester.scrollUntilVisible(target.hitTestable(), 110);
        await tester.pumpAndSettle();
        expect(target.hitTestable(), findsOneWidget);
        final tap = await tester.startGesture(tester.getCenter(target));
        remote.accept(
          connected(phase: 'ready', ticket: 'scan-2', choices: [playerTwo]),
        );
        await tap.up();
        await tester.pumpAndSettle();
        expect(bridge.calls, isEmpty);
        remote.accept(connected(player: second));
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }

  test(
    'a wait search is manual and bound to native readiness and Setup',
    () async {
      final bridge = FakeBridge();
      final remote = Remote(bridge);
      await remote.enterTab(3);
      final grant = remote.connectionGesture;
      bridge.calls.clear();
      for (final invalid in [
        waiting(wait: ''),
        waiting(wait: 'not a wait'),
        waiting()..['connectionSetup']['hasSavedPlayer'] = false,
        waiting()..['connectionSetup']['needsAppSetup'] = true,
        waiting()..['connectionSetup']['resumeOnOpen'] = false,
        waiting()..['controlRequestAvailable'] = true,
        waiting()..['mutationPending'] = true,
        for (final phase in [
          'retrying',
          'connecting',
          'approval',
          'permission',
          'switching',
          'failed',
        ])
          waiting()..['connectionSetup']['phase'] = phase,
      ]) {
        remote.accept(invalid);
        expect(remote.canSearchNearby, isFalse);
        await remote.searchNearby(grant, wait: waitOne);
      }
      remote.accept(waiting());
      expect(remote.canSearchNearby, isTrue);
      await remote.searchNearby(grant);
      await remote.searchNearby(grant, wait: waitTwo);
      remote.setForeground(false);
      await remote.searchNearby(grant, wait: waitOne);
      expect(bridge.calls, isEmpty);
      remote.dispose();
    },
  );

  test(
    'Home closes only the chooser while Android waits and accepts a saved player return',
    () async {
      final bridge = FakeBridge();
      final remote = Remote(bridge);
      await remote.enterTab(3);
      remote.accept(waiting(phase: 'searching', choices: [spare]));
      bridge.calls.clear();
      remote.setForeground(false);
      expect(remote.waitTicket, waitOne);
      expect(remote.resumeOnOpen, isTrue);
      expect(remote.canSearchNearby, isFalse);
      expect(remote.nearbyTicket, isEmpty);
      remote.accept(waiting());
      remote.accept(connected());
      await remote.switchPlayer('scan-wait', spare['id'] as String);
      expect(remote.authorized, isTrue);
      expect(remote.waitTicket, isEmpty);
      expect(remote.nearbyTicket, isEmpty);
      expect(bridge.calls.map((call) => call.$1), ['cancelNearby']);
      remote.dispose();
    },
  );

  test('a scan never chooses by label or survives a grant change', () async {
    final bridge = FakeBridge();
    final remote = Remote(bridge)..accept(connected());
    await remote.enterTab(3);
    bridge.calls.clear();
    final old = remote.connectionGesture;
    remote.accept(connected(phase: 'searching', choices: [playerTwo]));
    await remote.switchPlayer('scan-1', 'Studio');
    await remote.switchPlayer('scan-1', playerOne['id'] as String);
    await remote.switchPlayer('old', playerTwo['id']!);
    await remote.searchNearby(old);
    remote.accept(
      connected(phase: 'ready', pending: true, choices: [playerTwo]),
    );
    await remote.switchPlayer('scan-1', playerTwo['id']!);
    remote.accept(connected(player: second));
    await remote.searchNearby(old);
    await remote.switchPlayer('scan-1', playerTwo['id']!);
    expect(bridge.calls, isEmpty);
    remote.dispose();
  });

  test(
    'late scan updates cannot reopen cancelled results or replace a new search',
    () async {
      for (final saved in [true, false]) {
        final bridge = FakeBridge();
        final remote = Remote(bridge);
        await remote.enterTab(3);
        Json scan(String ticket, {String phase = 'ready'}) => saved
            ? waiting(ticket: ticket, phase: phase, choices: [spare])
            : connected(ticket: ticket, phase: phase, choices: [spare]);
        remote.accept(scan('first', phase: 'searching'));
        bridge.calls.clear();
        bridge.pending = Completer();
        final cancel = remote.cancelNearby('first');
        remote.accept(scan('first'));
        expect(remote.nearbyTicket, isEmpty);
        expect(remote.devices, isEmpty);
        bridge.pending!.complete();
        await cancel;
        await remote.switchPlayer('first', spare['id']! as String);
        remote.accept(scan('second'));
        remote.accept(scan('first'));
        expect(remote.nearbyTicket, 'second');
        remote.accept(scan('third'));
        remote.accept(scan('second'));
        expect(remote.nearbyTicket, 'third');
        await remote.switchPlayer('second', spare['id']! as String);
        expect(bridge.calls.map((c) => c.$1), ['cancelNearby']);
        expect(remote.authorized, !saved);
        expect(remote.resumeOnOpen, isTrue);
        remote.dispose();
      }
    },
  );

  test(
    'double-tapping Search and leaving Setup cannot queue a switch',
    () async {
      final bridge = FakeBridge();
      final remote = Remote(bridge)..accept(connected());
      await remote.enterTab(3);
      bridge.calls.clear();
      bridge.pending = Completer();
      final grant = remote.connectionGesture;
      final first = remote.searchNearby(grant);
      await remote.searchNearby(grant);
      expect(bridge.calls, hasLength(1));
      await remote.enterTab(0);
      bridge.pending!.complete();
      await first;
      remote.accept(connected(phase: 'searching', choices: [playerTwo]));
      await remote.switchPlayer('scan-1', playerTwo['id']!);
      expect(bridge.calls.map((call) => call.$1), [
        'searchNearby',
        'cancelNearby',
      ]);
      expect(remote.can('canPlay'), isTrue);
      expect(remote.nearbyTicket, isEmpty);
      remote.dispose();
    },
  );
}

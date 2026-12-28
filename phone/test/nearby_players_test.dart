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

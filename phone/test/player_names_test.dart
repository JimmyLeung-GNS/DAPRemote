import 'dart:async';
import 'dart:io';
import 'package:dx340_phone/main.dart';
import 'package:dx340_phone/player_names.dart';
import 'package:dx340_phone/remote.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'nearby_players_test.dart'
    show active, second, playerOne, playerTwo, connected, waiting;
import 'remote_test.dart' show FakeBridge;

Json _ready({String player = active}) =>
    connected(player: player)..['connectionSetup']['savedNameScope'] = player;

class _FakeNames extends PlayerNames {
  _FakeNames() : super(() async => null);
  final entries = <String, String>{};
  bool fail = false;

  @override
  bool get ready => true;
  @override
  String? operator [](String scope) => entries[scope];
  @override
  Future<bool> save(String scope, String name, bool Function() current) async {
    if (fail || !current()) return false;
    if (name.isEmpty) {
      entries.remove(scope);
    } else {
      entries[scope] = name;
    }
    return true;
  }
}

void main() {
  group('Phone-only player names', () {
    late Directory folder;
    late File file;
    PlayerNames reopen() => PlayerNames(() async => folder.path);
    setUp(() async {
      folder = await Directory.systemTemp.createTemp('player-names-');
      file = File.fromUri(folder.uri.resolve('player-names-v1.json'));
    });
    tearDown(() => folder.delete(recursive: true));

    test(
      'Bluetooth labels strip embedded line breaks and hidden direction changes',
      () {
        expect(PlayerNames.display(' \u202eDX180\u2066\n'), 'DX180');
        expect(PlayerNames.display('\u200b\u2029'), 'Player');
        expect(PlayerNames.display('🎧' * 80), '🎧' * 60);
        final remote = Remote(FakeBridge(), playerNames: _FakeNames())
          ..restoreTab(3)
          ..accept(
            _ready()..['connectionSetup']['savedName'] = 'DX\u200b180\n',
          );
        addTearDown(remote.dispose);
        expect(remote.savedPlayerName, 'DX180');
        remote.accept(_ready()..['connectionSetup']['phase'] = 'bluetoothOff');
        expect(remote.nameTarget, isNull);
      },
    );

    test(
      'names survive restart separately and clearing one preserves the other',
      () async {
        final privacy = await Directory.fromUri(
          folder.uri.resolve('block-online-lyrics'),
        ).create();
        final bridge = FakeBridge();
        final names = reopen();
        await names.load();
        final remote = Remote(bridge, playerNames: names)
          ..restoreTab(3)
          ..accept(_ready());
        addTearDown(remote.dispose);
        expect(await remote.namePlayer(remote.nameTarget!, '外出 🎧'), isTrue);
        remote.accept(_ready(player: second));
        expect(await remote.namePlayer(remote.nameTarget!, 'Desk'), isTrue);
        expect(bridge.calls, isEmpty);
        final restored = reopen();
        await restored.load();
        expect(restored[active], '外出 🎧');
        expect(restored[second], 'Desk');
        expect(await restored.save(active, '', () => true), isTrue);
        final third = reopen();
        await third.load();
        expect(third[active], isNull);
        expect(third[second], 'Desk');
        expect(await privacy.exists(), isTrue);
        expect(await file.readAsString(), '{"$second":"Desk"}');
      },
    );

    test(
      'rejects invisible, unsafe and overlong labels, including long combining sequences',
      () async {
        final names = reopen();
        await names.load();
        for (final invalid in [
          ' ',
          ' user',
          'foo\nbar',
          'X\u202eY',
          '\u200d',
          'x' * 33,
          'e${'\u0301' * 128}',
        ]) {
          expect(await names.save(active, invalid, () => true), isFalse);
        }
        for (final invalid in [
          '',
          'ABC',
          'AB:CD:EF:12:34:01',
          '../$active',
          '$active\n',
        ]) {
          expect(await names.save(invalid, 'Safe', () => true), isFalse);
        }
        expect(await file.exists(), isFalse);
        expect(await names.save(active, '🎧' * 32, () => true), isTrue);
      },
    );

    test(
      'protected storage retries safely, damaged or oversized entries are preserved',
      () async {
        var unlocked = false;
        final names = PlayerNames(() async => unlocked ? folder.path : null);
        await names.load();
        expect(names.ready, isFalse);
        unlocked = true;
        await names.load();
        expect(await names.save(active, 'Here', () => true), isTrue);
        unlocked = false;
        expect(await names.save(active, 'Later', () => true), isFalse);
        expect(names[active], 'Here');
        unlocked = true;
        for (final corrupt in [
          '{',
          '[]',
          '{"bad":"Desk"}',
          '{"$second":3}',
          ' ' * 65536 + '{}',
        ]) {
          await file.writeAsString(corrupt);
          final restart = reopen();
          await restart.load();
          expect(restart.ready, isFalse);
          expect(await names.save(active, 'Replacement', () => true), isFalse);
          expect(await file.readAsString(), corrupt);
        }
      },
    );

    test(
      'a stale or interrupted edit never replaces an existing file',
      () async {
        final names = reopen();
        await names.load();
        final stale = reopen();
        await stale.load();
        expect(await names.save(active, 'Desk', () => true), isTrue);
        expect(await stale.save(active, 'Lost', () => true), isFalse);
        var checkpoints = 0;
        expect(
          await names.save(active, 'Lost', () => ++checkpoints < 3),
          isFalse,
        );
        expect(checkpoints, 3);
        expect(names[active], 'Desk');
        expect(await file.readAsString(), '{"$active":"Desk"}');
        expect(await folder.list().length, 1);
      },
    );

    test(
      'a slow save cannot outlive Setup, unlock or switching back',
      () async {
        Completer<String>? pending;
        final names = PlayerNames(
          () async => pending?.future ?? Future.value(folder.path),
        );
        await names.load();
        final bridge = FakeBridge();
        final remote = Remote(bridge, playerNames: names)
          ..restoreTab(3)
          ..accept(_ready());
        addTearDown(remote.dispose);
        for (final interrupt in [
          () {
            remote.restoreTab(0);
            remote.restoreTab(3);
          },
          () {
            remote.setForeground(false);
            remote.setForeground(true);
          },
          () {
            remote.accept(waiting());
            remote.accept(_ready());
          },
          () {
            remote.accept(_ready(player: second));
            remote.accept(_ready());
          },
        ]) {
          final original = remote.nameTarget!;
          pending = Completer<String>();
          final saving = remote.namePlayer(original, 'Stale');
          expect(await remote.namePlayer(original, 'Double'), isFalse);
          interrupt();
          pending.complete(folder.path);
          expect(await saving, isFalse);
          expect(remote.nameTarget, isNot(original));
          expect(await remote.namePlayer(original, 'Stale'), isFalse);
        }
        expect(await file.exists(), isFalse);
        expect(bridge.calls, isEmpty);
      },
    );

    test('unknown, legacy and mismatched players do not borrow a name', () {
      final names = _FakeNames()..entries[active] = 'Here';
      final remote = Remote(FakeBridge(), playerNames: names)..restoreTab(3);
      addTearDown(remote.dispose);
      for (final state in [
        connected(),
        _ready()..['connectionSetup']['coverScope'] = second,
        _ready()..['connectionSetup']['needsAppSetup'] = true,
        _ready()..['connectionSetup']['hasSavedPlayer'] = false,
      ]) {
        remote.accept(state);
        expect(remote.nameTarget, isNull);
        expect(remote.savedPlayerName, 'Pocket');
      }
      expect(
        remote.nearbyNickname({...playerTwo, 'nameScope': active}),
        isNull,
      );
      remote.accept(waiting()..['connectionSetup']['savedNameScope'] = active);
      expect(remote.savedPlayerName, 'Here');
      expect(remote.nameTarget, isNull);
    });
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    Future<Remote> setup(
      WidgetTester tester,
      FakeBridge bridge,
      _FakeNames names,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final remote = Remote(bridge, playerNames: names);
      await tester.pumpWidget(DapRemoteApp(remote: remote));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Setup').last);
      await tester.pumpAndSettle();
      remote.accept(_ready());
      await tester.pumpAndSettle();
      bridge.calls.clear();
      return remote;
    }

    Future<void> press(WidgetTester tester, String text) async {
      if (find.text(text).evaluate().isEmpty) {
        await tester.scrollUntilVisible(find.text(text), 100);
      }
      final button = find.text(text).last;
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    testWidgets(
      '$platform compact Setup exposes both player actions without scrolling',
      (tester) async {
        final bridge = FakeBridge();
        final names = _FakeNames();
        final remote = await setup(tester, bridge, names);
        tester.view.physicalSize = const Size(360, 720);
        tester.view.padding = const FakeViewPadding(top: 40, bottom: 24);
        addTearDown(tester.view.resetPadding);
        remote.accept(
          _ready()..['connectionSetup']['savedName'] = 'Twin model',
        );
        await tester.pumpAndSettle();
        final bottom = tester
            .getTopLeft(find.byKey(const ValueKey('tab-3')))
            .dy;
        for (final title in [
          'Open Player',
          'Disconnect',
          'Choose another player',
          'Name this player',
        ]) {
          final button = find.text(title);
          expect(button.hitTestable(), findsOneWidget, reason: title);
          expect(
            tester.getBottomLeft(button).dy + 22,
            lessThan(bottom),
            reason: title,
          );
        }
        final choose = find.text('Choose another player');
        final disconnect = find.text('Disconnect');
        final oldDisconnect = tester.getCenter(disconnect);
        final oldOpen = tester.getCenter(find.text('Open Player'));
        await tester.tap(choose);
        await tester.pump();
        expect(bridge.calls.single.$1, 'searchNearby');
        void show(String phase) {
          remote.accept(
            connected(phase: phase, choices: [playerTwo])
              ..['connectionSetup']['savedName'] = 'Twin model'
              ..['connectionSetup']['savedNameScope'] = active,
          );
        }

        show('searching');
        await tester.pump();
        expect(tester.getCenter(disconnect), oldDisconnect);
        expect(tester.getCenter(find.text('Open Player')), oldOpen);
        final first = find.text('Switch to Studio · 123402');
        await tester.scrollUntilVisible(first.hitTestable(), 90);
        await tester.pump();
        final position = tester.getCenter(first);
        final press = await tester.startGesture(position);
        show('ready');
        await tester.pump();
        expect(tester.getCenter(first), position);
        await press.up();
        await tester.pumpAndSettle();
        expect(bridge.calls.last.$1, 'switchPlayer');
        expect(bridge.calls.last.$2, {
          'ticket': 'scan-1',
          'id': playerTwo['id'],
        });
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform large text keeps the player choices above the bottom bar',
      (tester) async {
        final bridge = FakeBridge();
        final names = _FakeNames()..entries[active] = 'Pocket';
        final remote = await setup(tester, bridge, names);
        tester.view.physicalSize = const Size(320, 568);
        tester.platformDispatcher.textScaleFactorTestValue = 1.35;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpAndSettle();
        for (final action in ['Choose another player', 'Edit player name']) {
          expect(
            find.text(action).hitTestable(),
            findsOneWidget,
            reason: action,
          );
        }
        await tester.tap(find.text('Edit player name'));
        await tester.pumpAndSettle();
        expect(find.byType(EditableText), findsOneWidget);
        expect(remote.savedPlayerName, 'Pocket');
        expect(bridge.calls, isEmpty);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(names.entries, {active: 'Pocket'});
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform rename, reconnect and restore the Bluetooth name locally',
      (tester) async {
        final bridge = FakeBridge();
        final names = _FakeNames();
        final remote = await setup(tester, bridge, names);
        await press(tester, 'Name this player');
        expect(find.textContaining('Only on this phone.'), findsOneWidget);
        await tester.enterText(find.byType(EditableText).last, '  出街 🎧  ');
        await tester.pumpAndSettle();
        await press(tester, 'Save');
        expect(remote.savedPlayerName, '出街 🎧');
        expect(remote.bluetoothName, 'Pocket');
        await tester.scrollUntilVisible(find.text('Connected to 出街 🎧'), -100);
        expect(find.text('Connected to 出街 🎧'), findsOneWidget);
        remote.accept(
          waiting()..['connectionSetup']['savedNameScope'] = active,
        );
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('Waiting for 出街 🎧'), findsOneWidget);
        expect(find.text('Edit player name'), findsNothing);
        remote.accept(_ready());
        await tester.pumpAndSettle();
        await press(tester, 'Edit player name');
        await press(tester, 'Use Bluetooth name');
        expect(names.entries, isEmpty);
        expect(remote.savedPlayerName, 'Pocket');
        expect(bridge.calls, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform stale editor closes after changing player or leaving the app',
      (tester) async {
        final bridge = FakeBridge();
        final names = _FakeNames();
        final remote = await setup(tester, bridge, names);
        for (final interrupt in [
          () {
            remote.accept(_ready(player: second));
          },
          () {
            remote.setForeground(false);
            remote.setForeground(true);
          },
          () {
            remote.accept(waiting());
          },
        ]) {
          await press(tester, 'Name this player');
          await tester.enterText(
            find.byType(EditableText).last,
            'Do not apply',
          );
          await tester.pumpAndSettle();
          interrupt();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(find.text('Save'), findsNothing);
          expect(names.entries, isEmpty);
          expect(bridge.calls, isEmpty);
        }
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform equal names keep the exact nearby selection and short codes',
      (tester) async {
        final bridge = FakeBridge();
        final names = _FakeNames()..entries[second] = 'Studio';
        final remote = await setup(tester, bridge, names);
        remote.accept(
          connected(
            phase: 'ready',
            choices: [
              {...playerOne, 'name': 'DX180', 'nameScope': second},
              {...playerTwo, 'nameScope': second},
            ],
          )..['connectionSetup']['savedNameScope'] = active,
        );
        await tester.pumpAndSettle();
        expect(find.text('Name this player'), findsNothing);
        await tester.scrollUntilVisible(
          find.text('Switch to Studio · 123402').hitTestable(),
          100,
        );
        expect(find.text('Switch to Studio · 123402'), findsOneWidget);
        await press(tester, 'Switch to Studio · 123401 · Used before');
        expect(bridge.calls.single.$1, 'switchPlayer');
        expect(bridge.calls.single.$2, {
          'ticket': 'scan-1',
          'id': playerOne['id'],
        });
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform keyboard leaves Save, Cancel and the edited name within reach',
      (tester) async {
        final bridge = FakeBridge();
        final names = _FakeNames()..entries[active] = 'Old name';
        final remote = await setup(tester, bridge, names);
        tester.view.physicalSize = const Size(320, 568);
        tester.platformDispatcher.textScaleFactorTestValue = 1.35;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(find.text('Privacy').hitTestable(), 90);
        await tester.pumpAndSettle();
        expect(
          tester.getCenter(find.text('Privacy')).dy,
          greaterThan(tester.getCenter(find.text('Connection help')).dy),
        );
        // The name action precedes the connection notes and may have
        // scrolled out of the widget cache while checking Privacy.
        await tester.scrollUntilVisible(
          find.text('Edit player name').hitTestable(),
          -90,
        );
        await press(tester, 'Edit player name');
        tester.view.viewInsets = const FakeViewPadding(bottom: 285);
        await tester.enterText(find.byType(EditableText).last, 'Train');
        await tester.pumpAndSettle();
        for (final action in ['Save', 'Cancel']) {
          expect(find.text(action).hitTestable(), findsOneWidget);
          expect(
            tester.getBottomLeft(find.text(action)).dy,
            lessThan(568 - 285),
          );
        }
        expect(find.byType(EditableText).hitTestable(), findsOneWidget);
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(remote.savedPlayerName, 'Train');
        expect(bridge.calls, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      '$platform saving can be retried on a small screen with larger text',
      (tester) async {
        final bridge = FakeBridge();
        final names = _FakeNames()..fail = true;
        final remote = await setup(tester, bridge, names);
        tester.view.physicalSize = const Size(320, 568);
        tester.platformDispatcher.textScaleFactorTestValue = 1.35;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpAndSettle();
        await press(tester, 'Name this player');
        await tester.enterText(find.byType(EditableText).last, 'Desk');
        await tester.pumpAndSettle();
        await press(tester, 'Save');
        expect(find.textContaining('Couldn’t save'), findsOneWidget);
        expect(remote.savedPlayerName, 'Pocket');
        names.fail = false;
        await press(tester, 'Save');
        expect(remote.savedPlayerName, 'Desk');
        expect(bridge.calls, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }
}

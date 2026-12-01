import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:platform_app/app_controller.dart';
import 'package:platform_app/config.dart';
import 'package:platform_app/data/departures.dart';
import 'package:platform_app/domain/position.dart';
import 'package:platform_app/follow/follow_logic.dart';
import 'package:platform_app/follow/follow_tracker.dart';
import 'package:platform_app/follow/follower.dart';
import 'package:platform_app/main.dart';
import 'package:platform_app/ui/departure_row.dart';
import 'package:platform_app/ui/home_screen.dart';
import 'package:platform_app/ui/your_train.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;

import 'support.dart';

/// The platform shown for a train, in a row or in the next-train card.
Finder plat(String p) => find.byWidgetPredicate((w) => w is PlatformBadge && w.platform == p);

void main() {
  late Directory dir;
  late FakeServer server;
  late FakeLocation location;
  late TimerLog timers;
  late DateTime clockNow;
  late List<Uri> opened;

  setUpAll(tzdata.initializeTimeZones);
  setUp(() {
    dir = Directory.systemTemp.createTempSync('home');
    clockNow = DateTime.utc(2026, 7, 1, 9, 14); // BST: London is UTC+1
    server = FakeServer(() => clockNow);
    location = FakeLocation()..immediate = nearKingsCross;
    timers = TimerLog();
    opened = [];
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<AppController> pumpHome(WidgetTester tester,
      {Follower? follower, StopsFetcher? fetchStops, FollowTracker Function(AppController c)? tracker}) async {
    late AppController c;
    await tester.runAsync(() async {
      c = AppController(server.client, dir, DeparturesClient(server.client), location,
          await SharedPreferences.getInstance(), clock: () => clockNow, periodic: timers.create);
      await c.start();
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    await tester.pumpWidget(MaterialApp(
        home: HomeScreen(
            controller: c,
            openUrl: (u) async => opened.add(u),
            follower: follower,
            tracker: tracker?.call(c),
            fetchStops: fetchStops)));
    await tester.pump();
    return c;
  }

  testWidgets('header, rows, attribution and privacy link', (tester) async {
    await pumpHome(tester);
    expect(find.text('London Kings Cross'), findsOneWidget); // from stations.json, not the API name
    expect(plat('9'), findsOneWidget);
    expect(find.text('Exp 10:22'), findsOneWidget);
    expect(find.text('Data: National Rail'), findsOneWidget);
    await tester.tap(find.text('Privacy'));
    expect(opened, [Uri.parse(privacyUrl)]);
  });

  testWidgets('no distance next to the station; "Change" opens the station search', (tester) async {
    await pumpHome(tester);
    expect(find.textContaining(RegExp(r'^\d+ m$|^\d+(\.\d)? km$')), findsNothing);
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    expect(find.text('Use my location'), findsOneWidget);
  });

  testWidgets('the About button shows version, data source and privacy without scrolling', (tester) async {
    PackageInfo.setMockInitialValues(
        appName: 'What Platform', packageName: 'com.jfcaba.platform', version: '1.5.0', buildNumber: '13', buildSignature: '');
    await pumpHome(tester);
    await tester.tap(find.byTooltip('About'));
    await tester.pumpAndSettle();
    expect(find.text('Version 1.5.0 (13)'), findsOneWidget);
    expect(find.text('Data: National Rail'), findsWidgets);
    await tester.tap(find.text('Privacy policy'));
    await tester.pumpAndSettle();
    expect(opened, [Uri.parse(privacyUrl)]);
    expect(find.text('Version 1.5.0 (13)'), findsNothing);
  });

  testWidgets('first train that runs is the large card; cancelled ones stay rows', (tester) async {
    server.boards['KGX'] = boardJson('KGX', clockNow, services: [
      service('10:15', etd: 'Cancelled', cancelled: true, platform: '9'),
      service('10:20', etd: '10:22', destination: 'Leeds', platform: '4'),
      service('10:40', destination: 'York', platform: '1'),
    ]);
    await pumpHome(tester);
    final card = find.byType(NextTrainCard);
    expect(find.descendant(of: card, matching: find.text('Leeds')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('8 min')), findsOneWidget); // 10:14 now, expected 10:22
    expect(find.descendant(of: card, matching: find.text('4')), findsOneWidget);
    expect(find.byType(DepartureRow), findsNWidgets(2));
    expect(find.text('Live · 10:14:00'), findsOneWidget);
  });

  testWidgets('recent stations appear under the name and switch station', (tester) async {
    SharedPreferences.setMockInitialValues({'recent_stations': '["BHM","KGX","EDB"]'});
    final c = await pumpHome(tester);
    expect(find.widgetWithText(ActionChip, 'Birmingham New Street'), findsOneWidget);
    expect(find.byType(ActionChip), findsNWidgets(2)); // not King's Cross, on screen
    await tester.tap(find.widgetWithText(ActionChip, 'Birmingham New Street'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(c.station!.crs, 'BHM');
  });

  testWidgets('empty board says so', (tester) async {
    server.boards['KGX'] = boardJson('KGX', clockNow, services: []);
    await pumpHome(tester);
    expect(find.text('No departures in the next 2 hours'), findsOneWidget);
  });

  testWidgets('Show more fetches later trains; then says how far it reached', (tester) async {
    // 09:14 UTC = 10:14 London (BST).
    server.boards['KGX'] = boardJson('KGX', clockNow, timeOffset: 0, complete: true,
        services: [service('10:15', serviceId: 'a', platform: '9')]);
    server.boards['KGX/119'] = boardJson('KGX', clockNow, timeOffset: 119, complete: true,
        services: [service('12:30', serviceId: 'z', destination: 'York')]);
    await pumpHome(tester);
    expect(find.textContaining('York'), findsNothing);
    await tester.runAsync(() async {
      await tester.tap(find.text('Show more'));
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    await tester.pump();
    expect(find.textContaining('York'), findsWidgets);
    expect(find.text('Show more'), findsNothing);
    expect(find.text('No more departures in the next 4 hours'), findsOneWidget);
  });

  testWidgets('a train only on a later page cannot be followed yet', (tester) async {
    server.boards['KGX'] = boardJson('KGX', clockNow, timeOffset: 0, complete: true,
        services: [service('10:15', serviceId: 'a')]);
    server.boards['KGX/119'] = boardJson('KGX', clockNow, timeOffset: 119, complete: true,
        services: [service('12:30', serviceId: 'z', destination: 'York')]);
    final f = FakeFollower();
    await pumpHome(tester, follower: f);
    await tester.runAsync(() async {
      await tester.tap(find.text('Show more'));
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    await tester.pump();
    await tester.longPress(find.text('12:30'));
    await tester.pump();
    expect(f.current, isNull);
    await tester.longPress(find.text('10:15'));
    await tester.pump();
    expect(f.current?.std, '10:15');
  });

  testWidgets('scrolling to the end fetches later trains', (tester) async {
    server.boards['KGX'] = boardJson('KGX', clockNow, timeOffset: 0, complete: false, services: [
      for (var i = 0; i < 40; i++) service('10:${(15 + i).toString().padLeft(2, '0')}', serviceId: 's$i'),
    ]);
    server.boards['KGX/30'] = boardJson('KGX', clockNow, timeOffset: 30, complete: false, services: []);
    await pumpHome(tester);
    expect(server.requested.contains('KGX/30'), isFalse);
    await tester.runAsync(() async {
      await tester.drag(find.byType(ListView), const Offset(0, -10000));
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    await tester.pump();
    expect(server.requested.contains('KGX/30'), isTrue); // last train 10:54 is 40 min ahead
  });

  testWidgets('keeps API order', (tester) async {
    server.boards['KGX'] = boardJson('KGX', clockNow, services: [
      service('23:58', etd: '00:03', destination: 'Peterborough'),
      service('00:10', destination: 'Cambridge'),
    ]);
    await pumpHome(tester);
    final late = tester.getTopLeft(find.text('23:58')).dy;
    final early = tester.getTopLeft(find.text('00:10')).dy;
    expect(late, lessThan(early));
    expect(find.text('Exp 00:03'), findsOneWidget);
  });

  testWidgets('NRCC messages collapsed into one line, expanded on tap', (tester) async {
    server.boards['KGX'] = boardJson('KGX', clockNow, nrcc: ['Disruption between Hitchin and Cambridge.', 'Lifts out of order.']);
    await pumpHome(tester);
    expect(find.text('2 service alerts'), findsOneWidget);
    expect(find.text('Disruption between Hitchin and Cambridge.'), findsNothing);
    expect(plat('9'), findsOneWidget); // trains stay on the first screen
    await tester.tap(find.text('2 service alerts'));
    await tester.pump();
    expect(find.text('Disruption between Hitchin and Cambridge.'), findsOneWidget);
    expect(find.text('Lifts out of order.'), findsOneWidget);
  });

  testWidgets('alerts start open when there are no trains (e.g. replacement buses)', (tester) async {
    server.boards['KGX'] = boardJson('KGX', clockNow, services: [], nrcc: ['Replacement buses are running from this station.']);
    await pumpHome(tester);
    expect(find.text('Replacement buses are running from this station.'), findsOneWidget);
    expect(find.text('No departures in the next 2 hours'), findsOneWidget);
  });

  testWidgets('alerts open when a refresh leaves no trains', (tester) async {
    server.boards['KGX'] = boardJson('KGX', clockNow, nrcc: ['Signal failure.']);
    await pumpHome(tester);
    expect(find.text('Signal failure.'), findsNothing);
    server.boards['KGX'] = boardJson('KGX', clockNow, services: [], nrcc: ['Signal failure.']);
    await tester.runAsync(() async {
      timers.fireActive();
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    await tester.pump();
    expect(find.text('Signal failure.'), findsOneWidget);
  });

  testWidgets('a single NRCC message reads "1 service alert"', (tester) async {
    server.boards['KGX'] = boardJson('KGX', clockNow, nrcc: ['Lifts out of order.']);
    await pumpHome(tester);
    expect(find.text('1 service alert'), findsOneWidget);
  });

  testWidgets('stale banner in London time, then expired hides services', (tester) async {
    final c = await pumpHome(tester);
    server.apiFails = true;
    clockNow = clockNow.add(const Duration(seconds: 30));
    await tester.runAsync(() async {
      timers.fireActive();
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    await tester.pump();
    expect(find.text('Last updated 10:14'), findsOneWidget); // 09:14 UTC = 10:14 BST
    expect(plat('9'), findsOneWidget);
    clockNow = clockNow.add(const Duration(minutes: 10));
    await tester.runAsync(() async {
      timers.fireActive();
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    await tester.pump();
    expect(c.expired, isTrue);
    expect(plat('9'), findsNothing);
    expect(find.text('Last updated 10:14'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('rate limited banner', (tester) async {
    await pumpHome(tester);
    server.status['KGX'] = 429;
    await tester.runAsync(() async {
      timers.fireActive();
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    await tester.pump();
    expect(find.textContaining('Busy right now'), findsOneWidget);
  });

  testWidgets('switching station while rate limited shows the banner, not a spinner', (tester) async {
    final c = await pumpHome(tester);
    server.status['KGX'] = 429;
    await tester.runAsync(() async {
      timers.fireActive();
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    c.chooseStation('BHM');
    await tester.pump();
    expect(c.board, isNull);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('Busy right now'), findsOneWidget);
  });

  testWidgets('filter chips', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.widgetWithText(FilterChip, 'Leeds'));
    await tester.pump();
    expect(plat('9'), findsNothing); // Cambridge row hidden
    expect(plat('4'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilterChip, 'All'));
    await tester.pump();
    expect(plat('9'), findsOneWidget);
  });

  testWidgets('picker search finds Birmingham and switches station', (tester) async {
    final c = await pumpHome(tester);
    await tester.tap(find.text('London Kings Cross'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'birm');
    await tester.pump();
    expect(find.text('Birmingham New Street'), findsOneWidget);
    await tester.tap(find.text('Birmingham New Street'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(c.station!.crs, 'BHM');
  });

  testWidgets('no location and no saved station', (tester) async {
    location.immediate = null;
    late AppController c;
    await tester.runAsync(() async {
      c = AppController(server.client, dir, DeparturesClient(server.client), location,
          await SharedPreferences.getInstance(), clock: () => clockNow, periodic: timers.create);
      final s = c.start();
      await location.waitForRequest();
      location.answer(null);
      await s;
    });
    await tester.pumpWidget(MaterialApp(home: HomeScreen(controller: c)));
    await tester.pump();
    expect(find.text("We don't know where you are."), findsOneWidget);
    expect(find.text('Choose station'), findsOneWidget);
  });

  testWidgets('app title', (tester) async {
    late AppController c;
    await tester.runAsync(() async {
      c = AppController(server.client, dir, DeparturesClient(server.client), FakeLocation(),
          await SharedPreferences.getInstance(), clock: () => clockNow, periodic: timers.create);
    });
    await tester.pumpWidget(PlatformApp(controller: c));
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).title, 'What Platform');
  });
  group('stops and following', () {
    const cambridge = FollowedTrain(crs: 'KGX', std: '09:30', destination: 'Cambridge', serviceId: 'S30');
    final bell = find.byIcon(Icons.notifications_active);
    late List<String> asked;
    late Object stopsResult; // portions (List<List<Stop>>) or an exception
    setUp(() {
      asked = [];
      stopsResult = const [
        [
          Stop(name: 'Finsbury Park', st: '09:35', et: 'On time', cancelled: false),
          Stop(name: 'Hitchin', st: '10:05', et: '10:09', cancelled: false),
          Stop(name: 'Royston', st: '10:20', et: 'Cancelled', cancelled: true),
        ],
      ];
      server.boards['KGX'] = boardJson('KGX', clockNow, services: [
        service('09:20', destination: 'Leeds', serviceId: 'S20'),
        service('09:30', destination: 'Cambridge', platform: '10', serviceId: 'S30'),
        service('09:40', destination: 'York'),
      ]);
    });
    Future<List<List<Stop>>> stops(String id) async {
      asked.add(id);
      final r = stopsResult;
      if (r is List<List<Stop>>) return r;
      throw r;
    }

    Future<AppController> pump(WidgetTester tester, {Follower? follower}) =>
        pumpHome(tester, follower: follower, fetchStops: stops);

    Future<void> openRow(WidgetTester tester, String std) async {
      await tester.tap(find.text(std));
      await tester.pumpAndSettle();
    }

    testWidgets('tapping a row shows its stops, tapping again hides them', (tester) async {
      await pump(tester);
      await openRow(tester, '09:30');
      expect(asked, ['S30']);
      expect(find.text('Finsbury Park'), findsOneWidget);
      expect(find.text('09:35'), findsOneWidget);
      expect(find.text('Exp 10:09'), findsOneWidget);
      expect(find.text('Royston'), findsOneWidget);
      expect(find.text('Cancelled'), findsOneWidget);
      await openRow(tester, '09:30');
      expect(find.text('Finsbury Park'), findsNothing);
    });

    testWidgets('a train that splits shows each portion under its destination', (tester) async {
      stopsResult = const [
        [
          Stop(name: 'Horsham', st: '10:00', cancelled: false),
          Stop(name: 'Portsmouth Harbour', st: '11:00', cancelled: false),
        ],
        [Stop(name: 'Bognor Regis', st: '10:50', cancelled: false)],
      ];
      await pump(tester);
      await openRow(tester, '09:30');
      expect(find.text('To Portsmouth Harbour'), findsOneWidget);
      expect(find.text('To Bognor Regis'), findsOneWidget);
      expect(tester.getTopLeft(find.text('To Bognor Regis')).dy,
          greaterThan(tester.getTopLeft(find.text('Portsmouth Harbour')).dy));
    });

    testWidgets('a single portion has no heading', (tester) async {
      await pump(tester);
      await openRow(tester, '09:30');
      expect(find.textContaining('To '), findsNothing);
    });

    testWidgets('one train open at a time', (tester) async {
      await pump(tester);
      await openRow(tester, '09:30');
      await openRow(tester, '09:20');
      expect(asked, ['S30', 'S20']);
      expect(find.text('Finsbury Park'), findsOneWidget); // same fake stops, shown once: only one panel
    });

    testWidgets('stops unavailable on error or without an id', (tester) async {
      stopsResult = const DeparturesUnavailable('x');
      await pump(tester);
      await openRow(tester, '09:30');
      expect(find.text('Stops unavailable'), findsOneWidget);
      await openRow(tester, '09:40');
      expect(find.text('Stops unavailable'), findsOneWidget);
      expect(asked, ['S30']);
    });

    testWidgets('follow and stop from the open row', (tester) async {
      final f = FakeFollower();
      await pump(tester, follower: f);
      await openRow(tester, '09:30');
      await tester.tap(find.text('Follow this train'));
      await tester.pump();
      expect(f.current, cambridge);
      expect(find.text('Following 09:30 to Cambridge'), findsOneWidget);
      expect(bell, findsOneWidget);
      await tester.tap(find.text('Stop following'));
      await tester.pump();
      expect(f.current, isNull);
      expect(find.text('Stopped following'), findsOneWidget);
    });

    testWidgets('the followed train takes the large card, back to the first train when unfollowed', (tester) async {
      final f = FakeFollower()..current = cambridge;
      await pump(tester, follower: f);
      final card = find.byType(NextTrainCard);
      expect(find.descendant(of: card, matching: find.text('Cambridge')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('Following')), findsOneWidget);
      expect(find.widgetWithText(DepartureRow, 'Leeds'), findsOneWidget); // the earlier train is a row
      await tester.runAsync(f.stop);
      await tester.pump();
      expect(find.descendant(of: card, matching: find.text('Leeds')), findsOneWidget);
      expect(find.text('Following'), findsNothing);
    });

    testWidgets('a followed train that is cancelled still takes the card', (tester) async {
      server.boards['KGX'] = boardJson('KGX', clockNow, services: [
        service('09:20', destination: 'Leeds', serviceId: 'S20'),
        service('09:30', destination: 'Cambridge', etd: 'Cancelled', cancelled: true, serviceId: 'S30'),
      ]);
      await pump(tester, follower: FakeFollower()..current = cambridge);
      final card = find.byType(NextTrainCard);
      expect(find.descendant(of: card, matching: find.text('Cambridge')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('Cancelled')), findsOneWidget); // the headline, once
      expect(find.descendant(of: card, matching: find.textContaining('min')), findsNothing);
      expect(find.descendant(of: card, matching: find.text('Due')), findsNothing);
    });

    testWidgets('a train followed at another station, or hidden by a filter, does not take the card', (tester) async {
      final f = FakeFollower()..current = const FollowedTrain(crs: 'BHM', std: '09:30', destination: 'Cambridge');
      await pump(tester, follower: f);
      final card = find.byType(NextTrainCard);
      expect(find.descendant(of: card, matching: find.text('Leeds')), findsOneWidget);
      f.current = cambridge;
      f.notifyListeners();
      await tester.pump();
      expect(find.descendant(of: card, matching: find.text('Cambridge')), findsOneWidget);
      final york = find.widgetWithText(FilterChip, 'York');
      await tester.ensureVisible(york);
      await tester.tap(york);
      await tester.pump();
      expect(find.descendant(of: card, matching: find.text('York')), findsOneWidget);
    });

    testWidgets('long press follows and unfollows', (tester) async {
      final f = FakeFollower();
      await pump(tester, follower: f);
      await tester.longPress(find.text('09:30'));
      await tester.pump();
      expect(f.current, cambridge);
      expect(bell, findsOneWidget);
      // the followed train moves up into the large card, bell and all
      expect(find.descendant(of: find.byType(NextTrainCard), matching: bell), findsOneWidget);
      expect(find.descendant(of: find.byType(NextTrainCard), matching: plat('10')), findsOneWidget);
      await tester.longPress(find.text('09:30'));
      await tester.pump();
      expect(f.current, isNull);
    });

    testWidgets('Undo stops following', (tester) async {
      final f = FakeFollower();
      await pump(tester, follower: f);
      await tester.longPress(find.text('09:30'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1)); // snackbar slid in
      await tester.tap(find.text('Undo'));
      await tester.pump();
      expect(f.current, isNull);
      expect(bell, findsNothing);
    });

    testWidgets('permission denied', (tester) async {
      final f = FakeFollower(granted: false);
      await pump(tester, follower: f);
      await tester.longPress(find.text('09:30'));
      await tester.pump();
      expect(f.current, isNull);
      expect(find.text('Allow notifications to follow a train'), findsOneWidget);
      expect(bell, findsNothing);
    });

    testWidgets('permission denied offers Settings', (tester) async {
      final f = FakeFollower(granted: false);
      await pump(tester, follower: f);
      await tester.longPress(find.text('09:30'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1)); // snackbar slid in
      await tester.tap(find.text('Settings'));
      await tester.pump();
      expect(f.settingsOpened, 1);
    });

    testWidgets('FollowFailure.notifications also offers Settings', (tester) async {
      final f = FakeFollower()..failure = const FollowFailed(FollowFailure.notifications);
      await pump(tester, follower: f);
      await tester.longPress(find.text('09:30'));
      await tester.pump();
      expect(find.text('Allow notifications to follow a train'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
    });

    testWidgets('network failure has no Settings action', (tester) async {
      final f = FakeFollower()..failure = const FollowFailed(FollowFailure.network);
      await pump(tester, follower: f);
      await tester.longPress(find.text('09:30'));
      await tester.pump();
      expect(find.text('Settings'), findsNothing);
    });

    testWidgets('gone shows "That train has left"', (tester) async {
      final f = FakeFollower()..failure = const FollowFailed(FollowFailure.gone);
      await pump(tester, follower: f);
      await tester.longPress(find.text('09:30'));
      await tester.pump();
      expect(f.current, isNull);
      expect(find.text('That train has left'), findsOneWidget);
      expect(bell, findsNothing);
    });

    testWidgets('network failure says so', (tester) async {
      final f = FakeFollower()..failure = const FollowFailed(FollowFailure.network);
      await pump(tester, follower: f);
      await tester.longPress(find.text('09:30'));
      await tester.pump();
      expect(find.text("Couldn't follow: check your connection"), findsOneWidget);
    });

    testWidgets('a follow replaced meanwhile shows no "Following" snackbar', (tester) async {
      final f = FakeFollower()..adopt = false; // follow() succeeds, but another train is current by then
      await pump(tester, follower: f);
      await tester.longPress(find.text('09:30'));
      await tester.pump();
      expect(find.textContaining('Following'), findsNothing);
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('Undo that fails to re-follow shows the reason', (tester) async {
      const york = FollowedTrain(crs: 'KGX', std: '09:40', destination: 'York');
      final f = FakeFollower()..current = york;
      await pump(tester, follower: f);
      await tester.longPress(find.text('09:30'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      f.failure = const FollowFailed(FollowFailure.gone);
      await tester.tap(find.text('Undo'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1)); // the Undo snackbar slid out, the reason in
      expect(tester.takeException(), isNull);
      expect(find.text('That train has left'), findsOneWidget);
    });

    testWidgets('bell only on the followed station', (tester) async {
      final f = FakeFollower()..current = const FollowedTrain(crs: 'CBG', std: '09:30', destination: 'Cambridge');
      await pump(tester, follower: f);
      expect(bell, findsNothing);
    });

    testWidgets('no follower: stops, but no follow button and long press does nothing', (tester) async {
      await pump(tester);
      await openRow(tester, '09:30');
      expect(find.text('Finsbury Park'), findsOneWidget);
      expect(find.text('Follow this train'), findsNothing);
      await tester.longPress(find.text('09:30'));
      await tester.pump();
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('your train, live', () {
    const peterborough = FollowedTrain(crs: 'BHM', std: '10:42', destination: 'Peterborough', serviceId: 'P42');
    const where = PassedStop('Hitchin', '09:31', 2);

    FollowTracker Function(AppController) trackerFor(FakeFollower f) => (c) => FollowTracker(
          follower: f,
          screen: c,
          screenBoard: () => c.board,
          fetchBoard: (crs) async => Board.fromJson(jsonDecode(boardJson(crs, clockNow,
              services: [service('10:42', destination: 'Peterborough', platform: '2', serviceId: 'P42')])) as Map<String, dynamic>),
          fetchService: (id) async => const ServiceDetails(portions: [], position: where),
          clock: () => clockNow,
          periodic: timers.create,
        );

    testWidgets('nothing followed: no strip', (tester) async {
      final f = FakeFollower();
      await pumpHome(tester, follower: f, tracker: trackerFor(f));
      expect(find.byType(YourTrainStrip), findsNothing);
    });

    testWidgets('a train at another station shows on top, tap opens its station', (tester) async {
      final f = FakeFollower()..current = peterborough;
      final c = await pumpHome(tester, follower: f, tracker: trackerFor(f));
      await tester.pump();
      final strip = find.byType(YourTrainStrip);
      expect(strip, findsOneWidget);
      // it leaves from another station: say which
      expect(find.descendant(of: strip, matching: find.text('Your train · at Birmingham New Street')), findsOneWidget);
      expect(find.descendant(of: strip, matching: find.text('10:42 to Peterborough')), findsOneWidget);
      expect(find.descendant(of: strip, matching: find.text('28 min')), findsOneWidget); // 10:14 London now
      expect(find.descendant(of: strip, matching: find.text('Plat 2')), findsOneWidget);
      expect(find.descendant(of: strip, matching: find.text('2 stops away · left Hitchin 09:31')), findsOneWidget);
      await tester.tap(strip);
      await tester.pump();
      expect(c.station?.crs, 'BHM');
    });

    testWidgets('at its own station the big card says where it is', (tester) async {
      server.boards['KGX'] = boardJson('KGX', clockNow, services: [
        service('10:20', destination: 'Leeds', serviceId: 'S20'),
        service('10:30', destination: 'Cambridge', platform: '10', serviceId: 'S30'),
      ]);
      final f = FakeFollower()..current = const FollowedTrain(crs: 'KGX', std: '10:30', destination: 'Cambridge', serviceId: 'S30');
      await pumpHome(tester, follower: f, tracker: trackerFor(f));
      await tester.pump();
      expect(find.byType(YourTrainStrip), findsNothing);
      final card = find.byType(NextTrainCard);
      expect(find.descendant(of: card, matching: find.text('Cambridge')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('2 stops away · left Hitchin 09:31')), findsOneWidget);
    });
  });
}

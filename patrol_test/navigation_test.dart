import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';
import 'package:proverbial/main.dart';

void main() {
  patrolTest('Browser screen loads an entered URL', ($) async {
    await $.pumpWidgetAndSettle(const ProverbialApp());

    await $(#webview).tap();
    expect($('No page loaded'), findsOneWidget);

    await $(#url).enterText('https://www.lambdatest.com');
    await $(#find).tap();
    expect($(#browserStatus).$('Loaded: https://www.lambdatest.com'),
        findsOneWidget);
  });

  patrolTest('Speed Test screen produces a result', ($) async {
    await $.pumpWidgetAndSettle(const ProverbialApp());

    await $(#speedTest).tap();
    await $(#startSpeedTest).tap();
    await $(#speedResult).waitUntilVisible(timeout: const Duration(seconds: 10));
    expect($('Download: 94.2 Mbps'), findsOneWidget);
  });

  patrolTest('Geolocation screen shows locale info', ($) async {
    await $.pumpWidgetAndSettle(const ProverbialApp());

    await $(#geoLocation).tap();
    expect($(#locale), findsOneWidget);
    expect($(#timezone), findsOneWidget);
  });
}

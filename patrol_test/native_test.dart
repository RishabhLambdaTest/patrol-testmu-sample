import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';
import 'package:proverbial/main.dart';

/// Exercises Patrol's native automation (UIAutomator on Android, XCUITest on
/// iOS) — the part plain `integration_test` can't do.
void main() {
  patrolTest('app keeps state after going to home screen and back', ($) async {
    await $.pumpWidgetAndSettle(const ProverbialApp());

    await $(#Text).tap();
    expect($(#textbox).$(HomePage.proverbialText), findsOneWidget);

    await $.platform.mobile.pressHome();
    await $.platform.mobile.openApp();
    await $.pumpAndSettle();

    expect($(#textbox).$(HomePage.proverbialText), findsOneWidget);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';
import 'package:proverbial/main.dart';

void main() {
  patrolTest('Toast button shows a toast message', ($) async {
    await $.pumpWidgetAndSettle(const ProverbialApp());

    await $(#toast).tap();
    await $(#toastMessage).waitUntilVisible();
    expect($('Toast should be visible'), findsOneWidget);
  });

  patrolTest('Notification button shows and dismisses a banner', ($) async {
    await $.pumpWidgetAndSettle(const ProverbialApp());

    await $(#notification).tap();
    await $(#notificationBanner).waitUntilVisible();
    expect($('Test Notification #1'), findsOneWidget);

    await $(#dismissNotification).tap();
    await $.pumpAndSettle();
    expect($(#notificationBanner), findsNothing);
  });
}

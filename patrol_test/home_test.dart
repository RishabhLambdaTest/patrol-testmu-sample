import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';
import 'package:proverbial/main.dart';

void main() {
  patrolTest('home screen shows welcome text and all actions', ($) async {
    await $.pumpWidgetAndSettle(const ProverbialApp());

    expect($('Proverbial'), findsOneWidget);
    expect($(#textbox).$(HomePage.welcomeText), findsOneWidget);
    for (final label in [
      'Text',
      'Notification',
      'Toast',
      'Geolocation',
      'Speed Test',
      'Browser',
    ]) {
      expect($(label), findsOneWidget, reason: '$label button missing');
    }
  });

  patrolTest('Text button toggles the proverbial text', ($) async {
    await $.pumpWidgetAndSettle(const ProverbialApp());

    await $(#Text).tap();
    expect($(#textbox).$(HomePage.proverbialText), findsOneWidget);

    await $(#Text).tap();
    expect($(#textbox).$(HomePage.welcomeText), findsOneWidget);
  });
}

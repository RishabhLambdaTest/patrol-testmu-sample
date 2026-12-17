import 'dart:io' show Platform;

import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';
import 'package:proverbial/main.dart';

/// File upload (Android): the `uploadMedia` capability pushes an image into the
/// device gallery before the test starts; the app opens the Android Photo
/// Picker and Patrol selects that image with native automation.
/// Run it with LT_UPLOAD_MEDIA set (see README). Skipped on iOS.
void main() {
  patrolTest('upload a photo from the gallery via the native picker', ($) async {
    await $.pumpWidgetAndSettle(const ProverbialApp());

    await $(#upload).scrollTo().tap();
    expect($('No file selected'), findsOneWidget);

    await $(#pickImage).tap();

    // Android Photo Picker (com.google/android.providers.media.module):
    // thumbnails are described as "Photo taken on <date>".
    await $.platform.android.tap(
      const AndroidSelector(contentDescriptionStartsWith: 'Photo'),
      timeout: const Duration(seconds: 20),
    );

    await $(#pickedFile).waitUntilVisible();
    await $(RegExp(r'^Picked: ')).waitUntilVisible(
      timeout: const Duration(seconds: 20),
    );
    final status = $(#pickedFile).text!;
    expect(status, startsWith('Picked: '));
    expect(status, isNot(contains('(0 bytes)')));
  }, skip: !Platform.isAndroid);
}

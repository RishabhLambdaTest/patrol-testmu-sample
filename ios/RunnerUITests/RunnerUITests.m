@import XCTest;
@import patrol;
@import ObjectiveC.runtime;

// Build-time test discovery (pubspec: patrol.emit_test_manifest: true).
// `patrol build ios` generates PatrolGeneratedTests.inc with one XCTest class
// per Dart test file, so LambdaTest runs each Dart test as its own session
// and `only-testing` can target them precisely.
//
// To go back to runtime discovery, replace the two lines below with:
//   PATROL_INTEGRATION_TEST_IOS_RUNNER(RunnerUITests)
PATROL_INTEGRATION_TEST_IOS_RUNNER_STATIC_BASE(RunnerUITests)
#include "PatrolGeneratedTests.inc"

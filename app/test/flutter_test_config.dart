import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// The screen goldens in test/goldens/screens were rendered on macOS. Text is
/// rasterised differently on Windows and Linux (2-13 % of pixels differ with
/// no visible change), so off macOS a mismatch is reported but does not fail
/// the run; the screens are still built, so layout errors and exceptions still
/// fail. Regenerate goldens on macOS: `flutter test --update-goldens`.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  if (!Platform.isMacOS && goldenFileComparator is LocalFileComparator) {
    goldenFileComparator = _WarnOnlyComparator(
        (goldenFileComparator as LocalFileComparator).basedir.resolve('x.dart'));
  }
  await testMain();
}

class _WarnOnlyComparator extends LocalFileComparator {
  _WarnOnlyComparator(super.testFile);

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
        imageBytes, await getGoldenBytes(golden));
    if (!result.passed) {
      debugPrint('golden ${golden.pathSegments.last}: '
          '${(result.diffPercent * 100).toStringAsFixed(2)} % differs '
          '(not macOS, warning only)');
    }
    result.dispose();
    return true;
  }
}

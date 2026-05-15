import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() async {
  await integrationDriver(
    responseDataCallback: (data) async {
      if (data == null) return;

      final goldensDir = Directory('integration_test/goldens');
      if (!goldensDir.existsSync()) goldensDir.createSync(recursive: true);

      final updateMode =
          Platform.environment['UPDATE_GOLDENS']?.toLowerCase() == 'true';

      for (final entry in data.entries) {
        if (!entry.key.startsWith('golden:')) continue;

        final name = entry.key.substring('golden:'.length);
        final dataUrl = entry.value as String;
        final bytes = base64Decode(dataUrl.split(',')[1]);
        final goldenFile = File('${goldensDir.path}/$name');

        if (updateMode || !goldenFile.existsSync()) {
          goldenFile.writeAsBytesSync(bytes);
          stdout.writeln('  ✓ Golden saved: ${goldenFile.path}');
          continue;
        }

        // Compare against existing golden
        final goldenBytes = goldenFile.readAsBytesSync();
        if (_bytesEqual(bytes, goldenBytes)) {
          stdout.writeln('  ✓ Golden matches: $name');
        } else {
          final actualFile = File('${goldensDir.path}/actual_$name');
          actualFile.writeAsBytesSync(bytes);
          throw Exception(
            'Golden mismatch: $name\n'
            '  Actual saved to: ${actualFile.path}\n'
            '  To update: UPDATE_GOLDENS=true flutter drive ...',
          );
        }
      }
    },
  );
}

bool _bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

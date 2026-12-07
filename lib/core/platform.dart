import 'dart:io';

/// The phone app (Android). `VESPER_PHONE=1` runs the phone app on a computer, for tests.
final bool isPhone = Platform.isAndroid || Platform.environment['VESPER_PHONE'] == '1';

/// The PC app, with its own window (Windows, or Linux for tests).
final bool isDesktop = !isPhone && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

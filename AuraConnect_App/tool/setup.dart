// Creates the Android project files and adds what this app needs.
// Run once from the project folder:  dart tool/setup.dart
import 'dart:io';

Future<void> main(List<String> args) async {
  if (!File('pubspec.yaml').existsSync()) {
    stderr.writeln('Run this from the project folder.');
    exit(1);
  }
  if (!args.contains('--patch-only')) {
    final hadTest = File('test/widget_test.dart').existsSync();
    final result = await Process.start(
      'flutter',
      ['create', '.', '--platforms=android', '--org', 'com.handwritingpad'],
      runInShell: true,
      mode: ProcessStartMode.inheritStdio,
    );
    if (await result.exitCode != 0) exit(1);
    // The template test refers to a counter app that does not exist here.
    final added = File('test/widget_test.dart');
    if (!hadTest && added.existsSync()) added.deleteSync();
  }

  final manifest = File('android/app/src/main/AndroidManifest.xml');
  var xml = manifest.readAsStringSync();
  for (final name in ['INTERNET', 'ACCESS_NETWORK_STATE']) {
    if (!xml.contains('android.permission.$name"')) {
      xml = xml.replaceFirst(
        '<application',
        '<uses-permission android:name="android.permission.$name"/>\n    <application',
      );
    }
  }
  xml = xml.replaceFirst(
    RegExp('android:label="[^"]*"'),
    'android:label="Handwriting Pad"',
  );
  manifest.writeAsStringSync(xml);

  // Without these, release builds can crash at launch (R8 removes classes
  // that ML Kit creates by reflection).
  File('android/app/proguard-rules.pro').writeAsStringSync('''
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.work.impl.WorkDatabase_Impl { <init>(); }
-keep class com.google.android.gms.internal.mlkit_vision_digital_ink.** { *; }
-keep class com.google.mlkit.** { *; }
''');
  stdout.writeln('Android project ready.');
}

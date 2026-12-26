Aura Connect Android app source
==============================

This ZIP contains only the Flutter Android app project. It includes the Aura Connect app name and supplied purple logo. The ESP32 firmware project is not included.

Open the AuraConnect_App folder as a Flutter project. Build prerequisites: Flutter 3.50.4, a compatible JDK, and Android SDK. From the project folder run:

  flutter pub get
  python tool/align_android_plugins.py
  flutter build apk --release --no-pub

The expected APK output path is build/app/outputs/flutter-apk/app-release.apk. The source has not been verified by a completed Android build or a physical device test, so build success and device behavior are not guaranteed.

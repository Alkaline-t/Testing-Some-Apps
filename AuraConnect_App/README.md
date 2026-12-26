# Aura Connect

Aura Connect is the Android companion app for the ESP32-S3 handwriting pad.
It pairs with the matching firmware, captures pen strokes, stores profiles and
notes, and exports notes to PDF.

## Build on Windows

Use Flutter 3.50.4, a compatible JDK, and the Android SDK. From this folder:

    flutter pub get
    python tool/align_android_plugins.py
    flutter build apk --release --no-pub

The APK is written to build/app/outputs/flutter-apk/app-release.apk. This
project uses a debug signing key for personal testing. For public distribution,
configure a release signing key. The Android app label and launcher icon use
the supplied Aura Connect logo.

## Firmware pairing

The matching ESP-IDF project is in the sibling handwriting_device folder.
Build and flash it using ESP-IDF 5.5.7. In the app, create or select a profile,
open a note, and use the connection chip to set up the pad. The phone and pad
must be on a local network that allows them to communicate. Use a trusted
2.4 GHz Wi-Fi network. If setup details are wrong, the updated firmware returns
to phone setup after 45 seconds.

The source package has not been compiled or tested on a physical phone or pad.

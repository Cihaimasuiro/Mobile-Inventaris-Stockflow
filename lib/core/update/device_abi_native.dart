import 'dart:ffi' show Abi;

/// Mendeteksi perangkat Android 32-bit ARM (`armeabi-v7a`) melalui `dart:ffi` bawaan Dart.
bool detectIsAndroidArm32() => Abi.current() == Abi.androidArm;

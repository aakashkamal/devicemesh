# TFLite (tflite_flutter loads these via JNI / reflection)
-keep class org.tensorflow.lite.** { *; }
-keep interface org.tensorflow.lite.** { *; }
-dontwarn org.tensorflow.lite.**
# camera / record / nsd / app_links / mobile_scanner plugins
-keep class io.flutter.plugins.camera.** { *; }
-keep class com.llfbandit.record.** { *; }
-keep class com.haberey.flutter.nsd_android.** { *; }
-keep class com.llfbandit.app_links.** { *; }
-keep class dev.steenbakker.mobile_scanner.** { *; }
-keep class com.google.mlkit.** { *; }
-dontwarn com.google.mlkit.**
-dontwarn org.tensorflow.lite.gpu.**

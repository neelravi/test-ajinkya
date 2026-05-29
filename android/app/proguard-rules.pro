# TensorFlow Lite (tflite_flutter): R8 strips the optional GPU delegate
# classes, which are referenced reflectively. Keep them and silence warnings.
-keep class org.tensorflow.** { *; }
-keep interface org.tensorflow.** { *; }
-dontwarn org.tensorflow.**

# Google ML Kit
-keep class com.google.mlkit.** { *; }
-dontwarn com.google.mlkit.**

# Readable stack traces.
-keepattributes LineNumberTable,SourceFile

# Looked up by name from native code.
-keep class ai.onnxruntime.** { *; }

# Annotations that Tink, behind flutter_secure_storage, only needs at compile time.
-dontwarn com.google.errorprone.annotations.**
-dontwarn javax.annotation.**

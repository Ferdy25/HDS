# ML Kit discovers these factories by class name from merged Android metadata.
-keep,allowshrinking interface com.google.firebase.components.ComponentRegistrar
-keep class com.google.mlkit.** implements com.google.firebase.components.ComponentRegistrar { public <init>(); }
-keep class com.google.android.gms.internal.mlkit_** implements com.google.firebase.components.ComponentRegistrar { public <init>(); }
# Keep the Digital Ink bridge stable across R8 full-mode release builds.
-keep class com.google.mlkit.vision.digitalink.** { *; }
-keep class com.google.mlkit.common.internal.CommonComponentRegistrar { *; }
-keepclasseswithmembernames,includedescriptorclasses class com.google.android.gms.internal.mlkit_** { native <methods>; }

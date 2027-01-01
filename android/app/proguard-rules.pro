# Keep Kotlinx Serialization models
-keepattributes *Annotation*, InnerClasses
-dontnote kotlinx.serialization.AnnotationsKt
-keepclassmembers class kotlinx.serialization.json.** {
    *** Companion;
}
-keepclasseswithmembers class kotlinx.serialization.json.** {
    kotlinx.serialization.KSerializer serializer(...);
}
-keep,includedescriptorclasses class com.lenomusic.android.model.**$$serializer { *; }
-keepclassmembers class com.lenomusic.android.model.** {
    *** Companion;
}
-keepclasseswithmembers class com.lenomusic.android.model.** {
    kotlinx.serialization.KSerializer serializer(...);
}
# Source plugin ABI is called across a dynamically loaded DEX boundary: names must stay stable.
-keep class com.lenomusic.plugin.api.** { *; }
-keep interface com.lenomusic.plugin.api.MusicSourcePlugin { *; }
-keep class com.lenomusic.plugin.bundle.** { *; }

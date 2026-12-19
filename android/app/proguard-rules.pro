# Keep the Flutter background service entry points and our own receiver.
-keep class id.flutter.flutter_background_service.** { *; }
-keep class com.geoalarm.app.** { *; }
-keep class io.flutter.** { *; }
-dontwarn io.flutter.embedding.**
-keep class com.geoalarm.nativeplugin.** { *; }

# flutter_local_notifications serialises its notification models with Gson
# (reflection). Its README requires these rules for release (R8) builds.
-keep class com.dexterous.** { *; }
-keepattributes Signature
-keepattributes *Annotation*
-keepattributes EnclosingMethod, InnerClasses
-dontwarn sun.misc.**
-keep class * extends com.google.gson.TypeAdapter
-keep class * implements com.google.gson.TypeAdapterFactory
-keep class * implements com.google.gson.JsonSerializer
-keep class * implements com.google.gson.JsonDeserializer
-keepclassmembers,allowobfuscation class * {
  @com.google.gson.annotations.SerializedName <fields>;
}
-keep,allowobfuscation,allowshrinking class com.google.gson.reflect.TypeToken
-keep,allowobfuscation,allowshrinking class * extends com.google.gson.reflect.TypeToken

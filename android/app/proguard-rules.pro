# =====================================================================
# ArinaCave Release ProGuard / R8 Configuration
# =====================================================================

# ---------------------------------------------------------------------
# 1. Debugging & Crashlytics Symbol Attributes
# ---------------------------------------------------------------------
-keepattributes SourceFile,LineNumberTable,Signature,*Annotation*,InnerClasses,EnclosingMethod
-renamesourcefileattribute SourceFile

# ---------------------------------------------------------------------
# 2. Flutter Engine, Deferred Components & Plugins
# ---------------------------------------------------------------------
-keep class io.flutter.** { *; }
-dontwarn io.flutter.**
-keep class io.flutter.embedding.engine.deferredcomponents.** { *; }
-keep class io.flutter.embedding.android.FlutterPlayStoreSplitApplication { *; }

# ---------------------------------------------------------------------
# 3. Google Play Core (In-App Updates, In-App Reviews & Deferred Split)
# ---------------------------------------------------------------------
-keep class com.google.android.play.core.** { *; }
-dontwarn com.google.android.play.core.**

# ---------------------------------------------------------------------
# 4. Google Play Billing 8.0.0
# ---------------------------------------------------------------------
-keep class com.android.billingclient.** { *; }
-dontwarn com.android.billingclient.**

# ---------------------------------------------------------------------
# 5. Google Mobile Ads (AdMob)
# ---------------------------------------------------------------------
-keep class com.google.android.gms.ads.** { *; }
-dontwarn com.google.android.gms.ads.**
-keep class com.google.ads.** { *; }
-dontwarn com.google.ads.**

# ---------------------------------------------------------------------
# 6. Firebase (Core, Auth, Firestore, Storage, Messaging, Crashlytics)
# ---------------------------------------------------------------------
-keep class com.google.firebase.** { *; }
-dontwarn com.google.firebase.**
-keep class com.google.firestore.** { *; }
-dontwarn com.google.firestore.**

# ---------------------------------------------------------------------
# 7. Google Play Services (Maps, Location, Auth & Common)
# ---------------------------------------------------------------------
-keep class com.google.android.gms.common.** { *; }
-keep class com.google.android.gms.auth.** { *; }
-keep class com.google.android.gms.maps.** { *; }
-keep class com.google.android.gms.location.** { *; }
-dontwarn com.google.android.gms.**

# ---------------------------------------------------------------------
# 8. Background Audio & Media Streaming (just_audio / audio_service / Media3)
# ---------------------------------------------------------------------
-keep class com.ryanheise.audioservice.** { *; }
-keep class com.ryanheise.just_audio.** { *; }
-dontwarn com.ryanheise.**

-keep class androidx.media.** { *; }
-keep class androidx.media3.** { *; }
-dontwarn androidx.media3.**

# Legacy ExoPlayer safeguard if pulled transitively by any audio plugin
-keep class com.google.android.exoplayer2.** { *; }
-dontwarn com.google.android.exoplayer2.**

# ---------------------------------------------------------------------
# 9. WebView JavaScript Bridges (BrowserScreen & AIScreen)
# ---------------------------------------------------------------------
-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
-keep class androidx.webkit.** { *; }
-dontwarn androidx.webkit.**

# ---------------------------------------------------------------------
# 10. Image Cropper (uCrop)
# ---------------------------------------------------------------------
-keep class com.yalantis.ucrop.** { *; }
-dontwarn com.yalantis.ucrop.**

# ---------------------------------------------------------------------
# 11. AndroidX Core, Lifecycle, WorkManager & Local Notifications
# ---------------------------------------------------------------------
-keep class androidx.core.** { *; }
-keep class androidx.lifecycle.** { *; }
-keep class androidx.work.** { *; }
-keep class androidx.browser.** { *; }
-keep class androidx.window.** { *; }
-keep class com.dexterous.flutterlocalnotifications.** { *; }
-dontwarn androidx.**

# ---------------------------------------------------------------------
# 12. Kotlin Standard Library & Kotlinx Serialization
# ---------------------------------------------------------------------
-dontwarn kotlin.uuid.ExperimentalUuidApi
-dontwarn kotlin.uuid.Uuid$Companion
-dontwarn kotlin.uuid.Uuid
-dontwarn kotlin.Metadata

-keep,includedescriptorclasses class kotlinx.serialization.** { *; }
-keepclassmembers class kotlinx.serialization.json.** { *; }
-keepclassmembers class **$Companion {
    kotlinx.serialization.KSerializer serializer(...);
}
-dontwarn kotlinx.serialization.**

# ---------------------------------------------------------------------
# 13. Native Databases & FFI (SQLite, Drift, DuckDB)
# ---------------------------------------------------------------------
-keep class org.sqlite.** { *; }
-dontwarn org.sqlite.**
-dontwarn com.sun.jna.**
-dontwarn java.lang.invoke.**
-dontwarn javax.annotation.**
-dontwarn org.codehaus.mojo.animal_sniffer.**

# ---------------------------------------------------------------------
# 14. JSON / Gson, Native JNI, Views, Resources & Parcelables
# ---------------------------------------------------------------------
-keep class sun.misc.Unsafe { *; }
-keep class com.google.gson.** { *; }
-dontwarn com.google.gson.**

-keepclassmembers class **.R$* {
    public static <fields>;
}

-keepclasseswithmembernames class * {
    native <methods>;
}

-keepclassmembers public class * extends android.view.View {
    public <init>(android.content.Context);
    public <init>(android.content.Context, android.util.AttributeSet);
    public <init>(android.content.Context, android.util.AttributeSet, int);
}

-keep class * implements android.os.Parcelable {
    public static final android.os.Parcelable$Creator *;
}
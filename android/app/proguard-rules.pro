# JNI: the native library binds to these names.
-keep class com.blainemiller.blip.core.Native { native <methods>; }
# The public speed test's page calls this through addJavascriptInterface.
-keepclassmembers class com.blainemiller.blip.speed.PublicSpeedBridge {
    @android.webkit.JavascriptInterface <methods>;
}
# AGP 9's R8 treats keep rules strictly: Room creates its generated database classes (WorkManager's
# WorkDatabase_Impl, used by the Glance widgets) through their no-argument constructors, which a
# bare `-keep class` no longer holds on to.
-keep class * extends androidx.room.RoomDatabase { <init>(); }

package com.blainemiller.blip.stats

/**
 * Debug builds only (store screenshots): an emulator calls itself "sdk_gphone64_arm64", so
 * `adb shell setprop debug.blip.device_name "Android phone"` replaces the name Blip shows.
 * Release builds compile the other DemoName, which does nothing.
 */
object DemoName {
    fun get(): String? = runCatching {
        ProcessBuilder("getprop", "debug.blip.device_name").start().inputStream.bufferedReader().use { it.readText() }.trim()
    }.getOrNull()?.takeIf { it.isNotEmpty() }
}

package com.blainemiller.blip

import android.content.SharedPreferences
import com.blainemiller.blip.pro.Licensing
import com.blainemiller.blip.pro.createLicensing
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Proxy

/** The Google Play build has no unlock, purchase or key path of any kind. Runs only with -PblipStore=play. */
class PlayBuildTest {
    @Test
    fun theLicensingClientIsCompiledOut() {
        val prefs = Proxy.newProxyInstance(javaClass.classLoader, arrayOf(SharedPreferences::class.java)) { _, _, _ -> null } as SharedPreferences
        assertNull(createLicensing(prefs))
        assertTrue(BuildConfig.FREE_ONLY)
        // None of the direct build's classes exist in this build.
        for (name in listOf("License", "Endpoints", "DirectLicensing", "Revocations", "UrlNet")) {
            assertFalse(name, runCatching { Class.forName("com.blainemiller.blip.pro.$name") }.isSuccess)
        }
        assertTrue(Licensing::class.java.isInterface)
    }
}

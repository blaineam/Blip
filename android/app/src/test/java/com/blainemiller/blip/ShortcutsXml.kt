package com.blainemiller.blip

import android.content.Context
import org.xmlpull.v1.XmlPullParser

/** The launcher shortcuts this edition declares (res/xml/shortcuts.xml). */
object ShortcutsXml {
    private const val ANDROID = "http://schemas.android.com/apk/res/android"

    fun ids(context: Context): List<String> {
        val ids = mutableListOf<String>()
        val xml = context.resources.getXml(R.xml.shortcuts)
        while (xml.next() != XmlPullParser.END_DOCUMENT) {
            if (xml.eventType == XmlPullParser.START_TAG && xml.name == "shortcut") {
                ids += xml.getAttributeValue(ANDROID, "shortcutId")
            }
        }
        return ids
    }
}

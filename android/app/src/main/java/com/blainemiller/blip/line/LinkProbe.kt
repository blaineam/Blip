package com.blainemiller.blip.line

import android.content.Context
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import java.io.File
import java.net.InetAddress

enum class LinkKind { ETHERNET, WIFI, OTHER, NONE }

/**
 * What Android lets this app learn about the link that will carry the test. Unknown stays null:
 * Android hides the negotiated speed and duplex from apps on most devices, and a guess would
 * condemn or clear a cable for no reason.
 */
data class LinkFacts(
    val kind: LinkKind,
    val interfaceName: String = "",
    /** Negotiated speed from sysfs, when this device allows reading it. */
    val speedMbps: Long? = null,
    val fullDuplex: Boolean? = null,
    /** A USB 2.0 adapter or port tops out near 480 Mbit/s: a host limit, never the cable's. */
    val usbLimitMbps: Long? = null,
    /** The Network to bind the test's sockets to (null = the default route). */
    val network: Network? = null,
)

/** A network as the picker sees it: kept apart from the framework types so it's testable. */
data class NetCandidate(
    val id: Long,
    val kind: LinkKind,
    val interfaceName: String,
    /** Each local address with its prefix length. */
    val addresses: List<Pair<ByteArray, Int>>,
)

object LinkProbe {
    /**
     * The test must travel the wired interface even when Wi-Fi is the default route, so the
     * network is chosen by where the server is: the one whose subnet holds it, else an Ethernet
     * network, else the one Android is using.
     */
    fun pick(candidates: List<NetCandidate>, server: ByteArray?, activeId: Long?): NetCandidate? {
        if (server != null) {
            candidates.firstOrNull { c -> c.addresses.any { (a, len) -> sameSubnet(a, server, len) } }?.let { return it }
        }
        candidates.firstOrNull { it.kind == LinkKind.ETHERNET }?.let { return it }
        return candidates.firstOrNull { it.id == activeId } ?: candidates.firstOrNull()
    }

    fun sameSubnet(a: ByteArray, b: ByteArray, prefix: Int): Boolean {
        if (a.size != b.size || prefix <= 0 || prefix > a.size * 8) return false
        var bits = prefix
        for (i in a.indices) {
            val take = minOf(8, bits)
            if (take <= 0) break
            val mask = (0xFF shl (8 - take)) and 0xFF
            if (a[i].toInt() and mask != b[i].toInt() and mask) return false
            bits -= take
        }
        return true
    }

    /** `/sys/class/net/<if>/speed`: Mbit/s, or -1 / garbage when the link is down or unreadable. */
    fun parseSpeed(raw: String?): Long? = raw?.trim()?.toLongOrNull()?.takeIf { it > 0 }

    fun parseDuplex(raw: String?): Boolean? = when (raw?.trim()) {
        "full" -> true
        "half" -> false
        else -> null
    }

    /** A USB device reports the bus version it enumerated at ("2.00"); below 3 means 480 Mbit/s. */
    fun usbLimit(version: String?): Long? {
        val major = version?.trim()?.substringBefore('.')?.toIntOrNull() ?: return null
        return if (major < 3) 480 else null
    }

    private fun read(path: String): String? = runCatching { File(path).readText() }.getOrNull()

    /** Blocking (resolves the server name): call off the main thread. */
    @Suppress("DEPRECATION") // allNetworks: the only way to see a wired network behind Wi-Fi
    fun probe(context: Context, host: String): LinkFacts {
        val cm = context.getSystemService(ConnectivityManager::class.java) ?: return LinkFacts(LinkKind.NONE)
        val server = runCatching { InetAddress.getByName(host).address }.getOrNull()
        val byId = HashMap<Long, Network>()
        val candidates = cm.allNetworks.mapNotNull { n ->
            val caps = cm.getNetworkCapabilities(n) ?: return@mapNotNull null
            if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                !caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
            ) return@mapNotNull null
            val lp = cm.getLinkProperties(n)
            val kind = when {
                caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> LinkKind.ETHERNET
                caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> LinkKind.WIFI
                else -> LinkKind.OTHER
            }
            val id = n.networkHandle
            byId[id] = n
            NetCandidate(
                id, kind, lp?.interfaceName.orEmpty(),
                lp?.linkAddresses?.map { it.address.address to it.prefixLength }.orEmpty(),
            )
        }
        val active = cm.activeNetwork?.networkHandle
        val chosen = pick(candidates, server, active) ?: return LinkFacts(LinkKind.NONE)
        val name = chosen.interfaceName
        var speed: Long? = null
        var duplex: Boolean? = null
        var usb: Long? = null
        if (chosen.kind == LinkKind.ETHERNET && name.isNotEmpty()) {
            speed = parseSpeed(read("/sys/class/net/$name/speed"))
            duplex = parseDuplex(read("/sys/class/net/$name/duplex"))
            usb = usbLimit(read("/sys/class/net/$name/device/../version"))
                ?: usbLimit(usbAdapterVersion(context))
        }
        return LinkFacts(chosen.kind, name, speed, duplex, usb, byId[chosen.id])
    }

    /** The bus version of an attached USB network adapter (CDC comm / vendor class), if any. */
    private fun usbAdapterVersion(context: Context): String? {
        val usb = context.getSystemService(UsbManager::class.java) ?: return null
        return runCatching {
            usb.deviceList.values
                .filter { d ->
                    (0 until d.interfaceCount).any {
                        val c = d.getInterface(it).interfaceClass
                        c == UsbConstants.USB_CLASS_COMM || c == UsbConstants.USB_CLASS_VENDOR_SPEC
                    }
                }
                .mapNotNull { it.version }
                .minWithOrNull(compareBy { it.substringBefore('.').toIntOrNull() ?: 9 })
        }.getOrNull()
    }
}

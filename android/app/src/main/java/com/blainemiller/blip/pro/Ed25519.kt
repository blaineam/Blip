package com.blainemiller.blip.pro

import java.math.BigInteger
import java.security.KeyFactory
import java.security.MessageDigest
import java.security.Signature
import java.security.spec.X509EncodedKeySpec

/**
 * Ed25519 signature verification (RFC 8032, pure mode), offline.
 *
 * The platform provider does it on Android 13+ (API 33) and on a desktop JVM. Below that, and when
 * the platform refuses, [verifyPure] does it in plain Kotlin on BigInteger: no dependency, because
 * the core's JNI has no verify bridge and minSdk is 29. It only ever verifies public data, so it
 * need not be constant-time, and a licence check runs once per start.
 */
object Ed25519 {
    private val usePlatform: Boolean = android.os.Build.VERSION.SDK_INT >= 33

    fun verify(publicKey: ByteArray, message: ByteArray, signature: ByteArray): Boolean {
        if (publicKey.size != 32 || signature.size != 64) return false
        if (usePlatform) {
            val platform = verifyPlatform(publicKey, message, signature)
            if (platform != null) return platform
        }
        return verifyPure(publicKey, message, signature)
    }

    /** The JCA answer, or null when this device has no Ed25519 there (the caller falls back). */
    fun verifyPlatform(publicKey: ByteArray, message: ByteArray, signature: ByteArray): Boolean? = try {
        // SubjectPublicKeyInfo for an Ed25519 key: this fixed header, then the 32 raw bytes.
        val header = byteArrayOf(0x30, 0x2a, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x03, 0x21, 0x00)
        val key = KeyFactory.getInstance("Ed25519").generatePublic(X509EncodedKeySpec(header + publicKey))
        Signature.getInstance("Ed25519").run {
            initVerify(key)
            update(message)
            verify(signature)
        }
    } catch (_: java.security.GeneralSecurityException) {
        null
    }

    // --- pure Kotlin (RFC 8032 section 6, reference algorithm) ----------------------------------

    private val TWO = BigInteger.valueOf(2)
    private val P = TWO.pow(255) - BigInteger.valueOf(19)
    private val L = TWO.pow(252) + BigInteger("27742317777372353535851937790883648493")
    private val D = (BigInteger.valueOf(-121665) * inv(BigInteger.valueOf(121666))).mod(P)
    private val SQRT_M1 = TWO.modPow((P - BigInteger.ONE).shiftRight(2), P)

    /** A point in extended coordinates (X, Y, Z, T). */
    private class Point(val x: BigInteger, val y: BigInteger, val z: BigInteger, val t: BigInteger)

    private val IDENTITY = Point(BigInteger.ZERO, BigInteger.ONE, BigInteger.ONE, BigInteger.ZERO)
    private val BASE: Point = run {
        val y = (BigInteger.valueOf(4) * inv(BigInteger.valueOf(5))).mod(P)
        val x = recoverX(y, 0)!!
        Point(x, y, BigInteger.ONE, (x * y).mod(P))
    }

    private fun inv(a: BigInteger): BigInteger = a.modPow(P - TWO, P)

    private fun recoverX(y: BigInteger, sign: Int): BigInteger? {
        if (y >= P) return null
        val x2 = ((y * y - BigInteger.ONE) * inv(D * y * y + BigInteger.ONE)).mod(P)
        if (x2.signum() == 0) return if (sign != 0) null else BigInteger.ZERO
        var x = x2.modPow((P + BigInteger.valueOf(3)).shiftRight(3), P)
        if ((x * x - x2).mod(P).signum() != 0) x = (x * SQRT_M1).mod(P)
        if ((x * x - x2).mod(P).signum() != 0) return null
        if (x.testBit(0) != (sign == 1)) x = P - x
        return x
    }

    private fun add(a: Point, b: Point): Point {
        val aa = ((a.y - a.x) * (b.y - b.x)).mod(P)
        val bb = ((a.y + a.x) * (b.y + b.x)).mod(P)
        val cc = (a.t * TWO * D * b.t).mod(P)
        val dd = (a.z * TWO * b.z).mod(P)
        val e = bb - aa
        val f = dd - cc
        val g = dd + cc
        val h = bb + aa
        return Point((e * f).mod(P), (g * h).mod(P), (f * g).mod(P), (e * h).mod(P))
    }

    private fun multiply(scalar: BigInteger, point: Point): Point {
        var result = IDENTITY
        var addend = point
        var s = scalar
        while (s.signum() > 0) {
            if (s.testBit(0)) result = add(result, addend)
            addend = add(addend, addend)
            s = s.shiftRight(1)
        }
        return result
    }

    private fun equal(a: Point, b: Point): Boolean =
        (a.x * b.z - b.x * a.z).mod(P).signum() == 0 && (a.y * b.z - b.y * a.z).mod(P).signum() == 0

    private fun decompress(bytes: ByteArray): Point? {
        val sign = (bytes[31].toInt() shr 7) and 1
        val y = littleEndian(bytes.copyOf().also { it[31] = (it[31].toInt() and 0x7f).toByte() })
        val x = recoverX(y, sign) ?: return null
        return Point(x, y, BigInteger.ONE, (x * y).mod(P))
    }

    private fun littleEndian(bytes: ByteArray): BigInteger = BigInteger(1, bytes.reversedArray())

    fun verifyPure(publicKey: ByteArray, message: ByteArray, signature: ByteArray): Boolean {
        if (publicKey.size != 32 || signature.size != 64) return false
        val a = decompress(publicKey) ?: return false
        val rBytes = signature.copyOfRange(0, 32)
        val r = decompress(rBytes) ?: return false
        val s = littleEndian(signature.copyOfRange(32, 64))
        if (s >= L) return false
        val digest = MessageDigest.getInstance("SHA-512").run {
            update(rBytes)
            update(publicKey)
            update(message)
            digest()
        }
        val h = littleEndian(digest).mod(L)
        return equal(multiply(s, BASE), add(r, multiply(h, a)))
    }
}

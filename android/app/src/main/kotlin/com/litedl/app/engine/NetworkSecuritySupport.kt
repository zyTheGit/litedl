package com.litedl.app.engine

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import kotlinx.coroutines.CompletableDeferred
import okhttp3.Interceptor
import okhttp3.Request
import okhttp3.Response
import org.json.JSONObject
import java.io.IOException
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.ProxySelector
import java.net.SocketAddress
import java.net.URI
import java.util.ArrayDeque
import java.util.Locale
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.atomic.AtomicReference

/**
 * Dynamic concurrency permit pool that supports changing max permits at runtime
 * without polling or cancelling active callers.
 */
class DynamicPermitPool(initialLimit: Int) {
    private val lock = Any()
    private var maxPermits = initialLimit.coerceIn(1, 32)
    private var inFlight = 0
    private val waiters = ArrayDeque<CompletableDeferred<Unit>>()

    fun updateLimit(limit: Int) {
        val next = limit.coerceIn(1, 32)
        val toWake = mutableListOf<CompletableDeferred<Unit>>()
        synchronized(lock) {
            maxPermits = next
            while (inFlight < maxPermits && waiters.isNotEmpty()) {
                val waiter = waiters.removeFirst()
                if (waiter.isActive) {
                    inFlight++
                    toWake.add(waiter)
                }
            }
        }
        toWake.forEach { it.complete(Unit) }
    }

    suspend fun <T> withPermit(block: suspend () -> T): T {
        val waiter: CompletableDeferred<Unit>? = synchronized(lock) {
            if (inFlight < maxPermits) {
                inFlight++
                null
            } else {
                CompletableDeferred<Unit>().also { waiters.addLast(it) }
            }
        }
        if (waiter != null) {
            try {
                waiter.await()
            } catch (t: Throwable) {
                val needRelease = synchronized(lock) {
                    waiters.remove(waiter)
                    waiter.isCompleted && !waiter.isCancelled
                }
                if (needRelease) release()
                throw t
            }
        }
        try {
            return block()
        } finally {
            release()
        }
    }

    private fun release() {
        var nextWaiter: CompletableDeferred<Unit>? = null
        synchronized(lock) {
            while (waiters.isNotEmpty() && inFlight - 1 < maxPermits) {
                val candidate = waiters.removeFirst()
                if (candidate.isActive) {
                    nextWaiter = candidate
                    break
                }
            }
            if (nextWaiter == null) {
                inFlight = (inFlight - 1).coerceAtLeast(0)
            }
        }
        nextWaiter?.complete(Unit)
    }
}

data class ForegroundSummary(
    val title: String,
    val activeCount: Int,
    val progressPercent: Int,
    val totalSpeedBytesPerSec: Long,
    val isMerging: Boolean
)

enum class ProxyMode {
    NONE,
    HTTP,
    SOCKS5;

    companion object {
        fun fromWire(raw: String?): ProxyMode = when (raw?.uppercase(Locale.US)) {
            "HTTP" -> HTTP
            "SOCKS5" -> SOCKS5
            else -> NONE
        }
    }
}

data class ProxySettings(
    val mode: ProxyMode = ProxyMode.NONE,
    val host: String = "",
    val port: Int = 0
) {
    val isActive: Boolean
        get() = mode != ProxyMode.NONE && host.isNotBlank() && port in 1..65535
}

/**
 * 全局动态代理选择器：同时覆盖 OkHttp 下载/探测与 Media3/HttpURLConnection 在线预览。
 */
class DynamicProxySelector(
    private val fallback: ProxySelector? = ProxySelector.getDefault()
) : ProxySelector() {

    private val current = AtomicReference(ProxySettings())

    fun update(settings: ProxySettings) {
        current.set(settings.copy(host = settings.host.trim()))
    }

    fun snapshot(): ProxySettings = current.get()

    override fun select(uri: URI?): List<Proxy> {
        val cfg = current.get()
        val scheme = uri?.scheme?.lowercase(Locale.US)
        if (cfg.isActive && (scheme == "http" || scheme == "https")) {
            val type = when (cfg.mode) {
                ProxyMode.HTTP -> Proxy.Type.HTTP
                ProxyMode.SOCKS5 -> Proxy.Type.SOCKS
                ProxyMode.NONE -> Proxy.Type.DIRECT
            }
            return listOf(Proxy(type, InetSocketAddress.createUnresolved(cfg.host, cfg.port)))
        }
        return fallback?.select(uri) ?: listOf(Proxy.NO_PROXY)
    }

    override fun connectFailed(uri: URI?, sa: SocketAddress?, ioe: IOException?) {
        fallback?.connectFailed(uri, sa, ioe)
    }
}

/**
 * 安全重定向拦截器：
 * - 同站同协议保留 Cookie / Referer；
 * - 跨主域跳转剥离 Cookie 与 Authorization；
 * - HTTPS → HTTP 降级剥离 Cookie、Authorization 与 Referer。
 */
class SafeRedirectInterceptor(
    private val maxRedirects: Int = 20,
    private val hasProxy: () -> Boolean = { false },
    private val allowPrivateTargets: Boolean = false
) : Interceptor {

    companion object {
        private val MULTI_PART_SUFFIXES = setOf(
            "com.cn", "net.cn", "org.cn", "gov.cn", "edu.cn",
            "co.uk", "org.uk", "ac.uk", "co.jp", "ne.jp", "or.jp",
            "com.hk", "com.tw", "com.au", "com.sg", "co.kr", "com.br"
        )
        private val IPV4_REGEX = Regex("""^\d{1,3}(\.\d{1,3}){3}$""")

        fun siteKey(host: String): String {
            val clean = host.trim().lowercase(Locale.US).trimEnd('.')
            if (clean.isEmpty() || IPV4_REGEX.matches(clean) || clean.contains(':')) {
                return clean
            }
            val labels = clean.split('.').filter { it.isNotEmpty() }
            if (labels.size <= 2) return labels.joinToString(".")
            val tail2 = "${labels[labels.size - 2]}.${labels.last()}"
            return if (tail2 in MULTI_PART_SUFFIXES && labels.size >= 3) {
                "${labels[labels.size - 3]}.$tail2"
            } else {
                tail2
            }
        }

        fun shouldStripCookieOnRedirect(
            fromScheme: String,
            fromHost: String,
            toScheme: String,
            toHost: String
        ): Boolean {
            if (fromScheme.equals("https", true) && !toScheme.equals("https", true)) {
                return true
            }
            return siteKey(fromHost) != siteKey(toHost)
        }

        fun shouldStripRefererOnRedirect(fromScheme: String, toScheme: String): Boolean =
            fromScheme.equals("https", true) && !toScheme.equals("https", true)

        fun stripCookieFromHeadersJson(headersJson: String): String {
            if (headersJson.isBlank()) return "{}"
            val src = runCatching { JSONObject(headersJson) }.getOrNull() ?: return headersJson
            val out = JSONObject()
            val keys = src.keys()
            while (keys.hasNext()) {
                val k = keys.next()
                if (!k.equals("Cookie", ignoreCase = true)) {
                    out.put(k, src.opt(k))
                }
            }
            return out.toString()
        }
    }

    override fun intercept(chain: Interceptor.Chain): Response {
        var request = chain.request()
        if (!allowPrivateTargets) {
            NetworkSecurityGuard.ensureSafeTarget(request.url, hasProxy())
        }
        var response = chain.proceed(request)
        var redirectCount = 0

        while (isRedirectCode(response.code)) {
            val location = response.header("Location") ?: return response
            val nextUrl = request.url.resolve(location) ?: return response
            if (!allowPrivateTargets) {
                runCatching { NetworkSecurityGuard.ensureSafeTarget(nextUrl, hasProxy()) }
                    .onFailure { response.close() }
                    .getOrThrow()
            }
            if (++redirectCount > maxRedirects) {
                response.close()
                throw IOException("重定向次数过多 ($maxRedirects)")
            }

            val stripCookie = shouldStripCookieOnRedirect(
                request.url.scheme,
                request.url.host,
                nextUrl.scheme,
                nextUrl.host
            )
            val stripReferer = shouldStripRefererOnRedirect(
                request.url.scheme,
                nextUrl.scheme
            )
            val nextReq = buildRedirectRequest(request, response.code, nextUrl, stripCookie, stripReferer)
            response.close()
            request = nextReq
            response = chain.proceed(request)
        }
        return response
    }

    private fun isRedirectCode(code: Int): Boolean =
        code == 301 || code == 302 || code == 303 || code == 307 || code == 308

    private fun buildRedirectRequest(
        previous: Request,
        code: Int,
        nextUrl: okhttp3.HttpUrl,
        stripCookie: Boolean,
        stripReferer: Boolean
    ): Request {
        val builder = previous.newBuilder().url(nextUrl)
        if (code == 303 || ((code == 301 || code == 302) && previous.method != "GET" && previous.method != "HEAD")) {
            builder.method("GET", null)
            builder.removeHeader("Transfer-Encoding")
            builder.removeHeader("Content-Length")
            builder.removeHeader("Content-Type")
        }
        if (stripCookie) {
            for (name in previous.headers.names()) {
                if (name.equals("Cookie", true) || name.equals("Authorization", true)) {
                    builder.removeHeader(name)
                }
            }
        }
        if (stripReferer) {
            for (name in previous.headers.names()) {
                if (name.equals("Referer", true)) {
                    builder.removeHeader(name)
                }
            }
        }
        return builder.build()
    }
}

/**
 * 监听默认网络与 VPN 切换，及时清空 OkHttp 连接池，避免继续复用切网前的直连 Socket。
 */
class NetworkChangeWatcher(
    context: Context,
    private val onNetworkChanged: () -> Unit
) {
    private val lastEvictMs = AtomicLong(0L)
    private var lastSignature: String? = null

    init {
        runCatching {
            val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            cm?.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) = trigger()
                override fun onLost(network: Network) = trigger()
                override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
                    val sig = "${caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)}:" +
                        "${caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)}:" +
                        "${caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)}"
                    if (lastSignature != null && lastSignature != sig) {
                        trigger()
                    }
                    lastSignature = sig
                }
            })
        }
    }

    private fun trigger() {
        val now = System.currentTimeMillis()
        val prev = lastEvictMs.get()
        if (now - prev >= 300L && lastEvictMs.compareAndSet(prev, now)) {
            onNetworkChanged()
        }
    }
}

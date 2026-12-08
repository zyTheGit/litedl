package com.litedl.app.engine

import java.io.IOException
import java.net.Inet4Address
import java.net.Inet6Address
import java.net.InetAddress
import okhttp3.HttpUrl
import org.json.JSONObject

/**
 * 网络安全守卫：拦截指向回环/内网/链路本地 IP 的 SSRF 访问，并清理敏感请求头。
 */
object NetworkSecurityGuard {

    /** 校验目标 URL 是否安全（非代理直连时拒绝解析为内网或保留地址）。 */
    fun ensureSafeTarget(
        url: HttpUrl,
        hasProxy: Boolean,
        resolver: (String) -> Array<InetAddress> = { InetAddress.getAllByName(it) }
    ) {
        if (hasProxy) return
        val host = url.host.trim()
        if (host.isEmpty()) throw IOException("目标地址无效")
        if (host.equals("localhost", ignoreCase = true)) {
            throw IOException("已拦截指向本机回环地址的请求")
        }
        val addresses = runCatching { resolver(host) }.getOrNull() ?: return
        for (addr in addresses) {
            if (isBlockedAddress(addr)) {
                throw IOException("已拦截指向内网或保留地址的请求: $host")
            }
        }
    }

    fun isBlockedAddress(addr: InetAddress): Boolean {
        if (addr.isLoopbackAddress ||
            addr.isSiteLocalAddress ||
            addr.isLinkLocalAddress ||
            addr.isAnyLocalAddress ||
            addr.isMulticastAddress
        ) {
            return true
        }
        if (addr is Inet4Address) {
            val b = addr.address
            val b0 = b[0].toInt() and 0xFF
            val b1 = b[1].toInt() and 0xFF
            // 100.64.0.0/10 (CGNAT) & 0.0.0.0/8
            if (b0 == 0 || (b0 == 100 && b1 in 64..127)) return true
        } else if (addr is Inet6Address) {
            val firstByte = addr.address[0].toInt() and 0xFF
            // fc00::/7 (Unique Local Address)
            if ((firstByte and 0xFE) == 0xFC) return true
        }
        return false
    }

    /** 任务完成后剥离 Cookie 与 Authorization，防止鉴权凭据长期明文落库。 */
    fun stripSensitiveHeadersJson(headersJson: String): String {
        if (headersJson.isBlank()) return "{}"
        val src = runCatching { JSONObject(headersJson) }.getOrNull() ?: return headersJson
        val out = JSONObject()
        val keys = src.keys()
        while (keys.hasNext()) {
            val k = keys.next()
            if (!k.equals("Cookie", ignoreCase = true) &&
                !k.equals("Authorization", ignoreCase = true)
            ) {
                out.put(k, src.opt(k))
            }
        }
        return out.toString()
    }
}

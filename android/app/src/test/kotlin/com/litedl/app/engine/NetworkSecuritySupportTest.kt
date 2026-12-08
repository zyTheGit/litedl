package com.litedl.app.engine

import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.URI

class NetworkSecuritySupportTest {

    @Test
    fun `safeRedirectInterceptor preserves Cookie and Referer on same-host redirect`() {
        val server = MockWebServer()
        server.start()
        try {
            server.dispatcher = object : Dispatcher() {
                override fun dispatch(request: RecordedRequest): MockResponse {
                    return when (request.path) {
                        "/start" -> MockResponse()
                            .setResponseCode(302)
                            .setHeader("Location", "/final")
                        "/final" -> {
                            assertEquals("sid=abc", request.getHeader("Cookie"))
                            assertEquals("https://origin.example.org/", request.getHeader("Referer"))
                            MockResponse().setResponseCode(200).setBody("ok")
                        }
                        else -> MockResponse().setResponseCode(404)
                    }
                }
            }

            val client = OkHttpClient.Builder()
                .followRedirects(false)
                .followSslRedirects(false)
                .addInterceptor(SafeRedirectInterceptor(allowPrivateTargets = true))
                .build()

            val req = Request.Builder()
                .url(server.url("/start"))
                .header("Cookie", "sid=abc")
                .header("Referer", "https://origin.example.org/")
                .build()

            client.newCall(req).execute().use { resp ->
                assertEquals(200, resp.code)
                assertEquals("ok", resp.body?.string())
            }
        } finally {
            server.shutdown()
        }
    }

    @Test
    fun `safeRedirectInterceptor strips Cookie and Authorization on cross-host redirect`() {
        val origin = MockWebServer()
        val thirdParty = MockWebServer()
        origin.start()
        thirdParty.start()
        try {
            // 127.0.0.1 vs localhost → distinct site keys
            val originUrl = origin.url("/jump").newBuilder().host("127.0.0.1").build()
            val refererUrl = origin.url("/page").newBuilder().host("127.0.0.1").build().toString()
            val targetUrl = thirdParty.url("/video.mp4").newBuilder().host("localhost").build().toString()

            origin.enqueue(
                MockResponse()
                    .setResponseCode(302)
                    .setHeader("Location", targetUrl)
            )
            thirdParty.enqueue(MockResponse().setResponseCode(200).setBody("video"))

            val client = OkHttpClient.Builder()
                .followRedirects(false)
                .followSslRedirects(false)
                .addInterceptor(SafeRedirectInterceptor(allowPrivateTargets = true))
                .build()

            val req = Request.Builder()
                .url(originUrl)
                .header("Cookie", "session=secret")
                .header("Authorization", "Bearer token123")
                .header("Referer", refererUrl)
                .build()

            client.newCall(req).execute().use { resp ->
                assertEquals(200, resp.code)
            }

            val second = thirdParty.takeRequest()
            assertNull(second.getHeader("Cookie"))
            assertNull(second.getHeader("Authorization"))
            assertEquals(refererUrl, second.getHeader("Referer"))
        } finally {
            origin.shutdown()
            thirdParty.shutdown()
        }
    }

    @Test
    fun `redirect policy flags cross-site and https-to-http downgrade correctly`() {
        assertEquals("example.com", SafeRedirectInterceptor.siteKey("cdn.video.example.com"))
        assertEquals("sina.com.cn", SafeRedirectInterceptor.siteKey("news.sina.com.cn"))
        assertEquals("192.168.1.5", SafeRedirectInterceptor.siteKey("192.168.1.5"))

        // Same site, both https → keep
        assertFalse(
            SafeRedirectInterceptor.shouldStripCookieOnRedirect(
                "https", "www.example.com", "https", "cdn.example.com"
            )
        )
        // Cross site → strip
        assertTrue(
            SafeRedirectInterceptor.shouldStripCookieOnRedirect(
                "https", "a.example.com", "https", "tracker.other.net"
            )
        )
        // HTTPS → HTTP downgrade on same site → strip Cookie & Referer
        assertTrue(
            SafeRedirectInterceptor.shouldStripCookieOnRedirect(
                "https", "cdn.example.com", "http", "cdn.example.com"
            )
        )
        assertTrue(SafeRedirectInterceptor.shouldStripRefererOnRedirect("https", "http"))
        assertFalse(SafeRedirectInterceptor.shouldStripRefererOnRedirect("https", "https"))
    }

    @Test
    fun `stripCookieFromHeadersJson removes Cookie case-insensitively and preserves others`() {
        val raw = """{"Referer":"https://example.org/","cookie":"sid=123","User-Agent":"LiteDL"}"""
        val cleaned = JSONObject(SafeRedirectInterceptor.stripCookieFromHeadersJson(raw))
        assertFalse(cleaned.has("cookie"))
        assertFalse(cleaned.has("Cookie"))
        assertEquals("https://example.org/", cleaned.getString("Referer"))
        assertEquals("LiteDL", cleaned.getString("User-Agent"))
    }

    @Test
    fun `dynamicProxySelector switches between direct, HTTP, and SOCKS5`() {
        val selector = DynamicProxySelector(fallback = null)
        val uri = URI.create("https://example.org/stream.m3u8")

        assertEquals(listOf(Proxy.NO_PROXY), selector.select(uri))

        selector.update(ProxySettings(ProxyMode.HTTP, "127.0.0.1", 7890))
        val httpProxies = selector.select(uri)
        assertEquals(1, httpProxies.size)
        assertEquals(Proxy.Type.HTTP, httpProxies[0].type())
        assertEquals(InetSocketAddress.createUnresolved("127.0.0.1", 7890), httpProxies[0].address())

        selector.update(ProxySettings(ProxyMode.SOCKS5, "10.0.0.2", 1080))
        val socksProxies = selector.select(uri)
        assertEquals(Proxy.Type.SOCKS, socksProxies[0].type())
        assertEquals(InetSocketAddress.createUnresolved("10.0.0.2", 1080), socksProxies[0].address())

        // Invalid port falls back to NO_PROXY
        selector.update(ProxySettings(ProxyMode.HTTP, "127.0.0.1", 0))
        assertEquals(listOf(Proxy.NO_PROXY), selector.select(uri))
    }
}

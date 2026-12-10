package com.litedl.app.engine

import android.content.Intent
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [33])
class DownloadServiceContractTest {

    @Test
    fun `calls startForeground even when no active tasks remain on foreground start`() {
        val controller = Robolectric.buildService(DownloadService::class.java)
        val service = controller.create().get()
        val intent = Intent().putExtra(DownloadService.EXTRA_STARTED_AS_FOREGROUND, true)

        service.onStartCommand(intent, 0, 1)

        val shadow = Shadows.shadowOf(service)
        assertEquals("必须在停止自身前完成 startForeground 契约", 1, service.foregroundPromotedCount)
        assertTrue("无活跃任务时应随即请求停止服务", shadow.isStoppedBySelf)
        assertTrue("停止自身前应同步移除前台通知", shadow.isForegroundStopped)
    }
}

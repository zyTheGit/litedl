package com.litedl.app.engine

import android.app.Notification
import android.app.NotificationManager
import android.content.Context
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows
import com.litedl.app.MainActivity
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [33])
class DownloadCompletionNotifierTest {

    @Test
    fun `completion notification sets contentIntent targeting MainActivity`() {
        val context: Context = RuntimeEnvironment.getApplication()
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val shadowManager = Shadows.shadowOf(manager)

        DownloadCompletionNotifier.notify(context, "sample.mp4", EngineConfig())

        val posted = shadowManager.allNotifications
        assertEquals(1, posted.size)
        val notification = posted.first()
        assertNotNull("下载完成通知必须配置 contentIntent 才能点击进入应用", notification.contentIntent)
        assertTrue(
            "点击通知后应自动消除",
            (notification.flags and Notification.FLAG_AUTO_CANCEL) != 0
        )

        val shadowPending = Shadows.shadowOf(notification.contentIntent)
        assertEquals(MainActivity::class.java.name, shadowPending.savedIntent.component?.className)
        assertEquals("sample.mp4", notification.extras.getString(Notification.EXTRA_TEXT))
    }
}

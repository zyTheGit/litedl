package com.litedl.app

import android.app.KeyguardManager
import android.os.Build
import android.view.WindowManager
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.MethodChannel

/**
 * 应用锁系统验证桥接：封装生物识别/锁屏凭据能力探测与 BiometricPrompt 回调生命周期。
 */
internal class AppLockHelper(private val activity: FragmentActivity) {
    private var pendingAuthResult: MethodChannel.Result? = null

    /** 应用锁能力：优先指纹/面容，其次系统锁屏凭据；设备未设锁返回 NONE。 */
    fun capability(): String {
        val keyguard = activity.getSystemService(KeyguardManager::class.java)
        if (keyguard?.isDeviceSecure != true) return "NONE"
        return try {
            val strong = BiometricManager.from(activity)
                .canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG)
            if (strong == BiometricManager.BIOMETRIC_SUCCESS) "BIOMETRIC" else "CREDENTIAL"
        } catch (_: Throwable) {
            "CREDENTIAL"
        }
    }

    fun authenticate(result: MethodChannel.Result) {
        settle(false)
        pendingAuthResult = result
        launchPrompt()
    }

    fun settle(success: Boolean) {
        val pending = pendingAuthResult ?: return
        pendingAuthResult = null
        runCatching { pending.success(success) }
    }

    /** 开启应用锁时同步设置 FLAG_SECURE，防止系统多任务缩略图与截屏泄漏。 */
    fun setSecureScreen(enabled: Boolean) {
        if (enabled) {
            activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        } else {
            activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    private fun launchPrompt() {
        if (capability() == "NONE") {
            settle(false)
            return
        }
        val prompt = BiometricPrompt(
            activity,
            ContextCompat.getMainExecutor(activity),
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(
                    result: BiometricPrompt.AuthenticationResult
                ) {
                    settle(true)
                }

                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    settle(false)
                }

                override fun onAuthenticationFailed() {
                    // 指纹不匹配：系统弹层允许继续重试，不提前结束回调。
                }
            }
        )
        val builder = BiometricPrompt.PromptInfo.Builder()
            .setTitle("解锁 LiteDL")
            .setSubtitle("验证指纹或锁屏密码后继续")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            builder.setAllowedAuthenticators(
                BiometricManager.Authenticators.BIOMETRIC_STRONG or
                    BiometricManager.Authenticators.DEVICE_CREDENTIAL
            )
        } else {
            @Suppress("DEPRECATION")
            builder.setDeviceCredentialAllowed(true)
        }
        runCatching { prompt.authenticate(builder.build()) }
            .onFailure { settle(false) }
    }
}

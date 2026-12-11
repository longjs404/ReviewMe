package com.longjs.reviewme

import android.content.Intent
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 主界面。提供给 Dart 的原生功能（通道 reviewme/native）：
 *  - reviewme:// 链接：启动时带的链接由 Dart 取一次，运行中收到的新链接推给 Dart；
 *  - 应用锁打开时防截屏、最近任务里遮住内容。
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var initialLink: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        initialLink = linkOf(intent)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "reviewme/native")
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialLink" -> {
                    result.success(initialLink)
                    initialLink = null
                }
                "setSecure" -> {
                    if (call.arguments as? Boolean == true) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        channel = ch
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = linkOf(intent) ?: return
        channel?.invokeMethod("onLink", link)
    }

    private fun linkOf(i: Intent?): String? {
        if (i?.action != Intent.ACTION_VIEW) return null
        val d = i.dataString ?: return null
        return if (d.startsWith("reviewme:", ignoreCase = true)) d else null
    }
}

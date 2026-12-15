package com.cxlab.study_app

import android.Manifest
import android.content.pm.PackageManager
import android.webkit.CookieManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 原生侧的 cookie / 权限通道。
 *
 * 为什么需要它：WebView 的登录态在 `android.webkit.CookieManager` 里，
 * HttpOnly 的 cookie（_uid/vc3/uf/p_auth_token…）JS 读不到，但 CookieManager 能读全。
 * H5 登录完成后，把 cookie 捞出来存成文件，其它 WebView 实例/后续冷启动都能复用。
 *
 * 相机权限：清单里声明了 `CAMERA`，拍照走系统相机 Intent 前必须先拿到运行时授权
 * （否则 SecurityException）。只为一个权限不值得引 permission_handler，直接走本通道。
 *
 * 通道：`cx/native`
 *   cookieGet(url)              -> String  (可能为空)
 *   cookieSet(url, v)           -> Boolean
 *   cookieFlush()               -> Boolean
 *   filesDir()                  -> String  (App 私有目录，用来放 session.json)
 *   requestCameraPermission()   -> Boolean (是否已授权；未授权时弹系统对话框)
 */
class MainActivity : FlutterActivity() {
    private val channelName = "cx/native"
    private val reqCamera = 0x0C1
    private var pendingCameraResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "cookieGet" -> {
                            val url = call.argument<String>("url") ?: ""
                            result.success(CookieManager.getInstance().getCookie(url) ?: "")
                        }
                        "cookieSet" -> {
                            val url = call.argument<String>("url") ?: ""
                            val value = call.argument<String>("value") ?: ""
                            val cm = CookieManager.getInstance()
                            cm.setAcceptCookie(true)
                            for (part in value.split(";")) {
                                val p = part.trim()
                                if (p.isEmpty() || !p.contains("=")) continue
                                cm.setCookie(url, p)
                            }
                            cm.flush()
                            result.success(true)
                        }
                        "cookieFlush" -> {
                            CookieManager.getInstance().flush()
                            result.success(true)
                        }
                        "filesDir" -> result.success(filesDir.absolutePath)
                        "requestCameraPermission" -> requestCameraPermission(result)
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("cx_native", e.message ?: "error", null)
                }
            }
    }

    /** 已授权直接回 true；否则弹系统对话框，结果在 onRequestPermissionsResult 里回。 */
    private fun requestCameraPermission(result: MethodChannel.Result) {
        val granted = checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
        if (granted) {
            result.success(true)
            return
        }
        if (pendingCameraResult != null) {
            // 上一次请求还没回包（用户把对话框切到后台等），先回 false，避免调用方一直挂着
            result.success(false)
            return
        }
        pendingCameraResult = result
        requestPermissions(arrayOf(Manifest.permission.CAMERA), reqCamera)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (requestCode == reqCamera) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingCameraResult?.success(granted)
            pendingCameraResult = null
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }
}

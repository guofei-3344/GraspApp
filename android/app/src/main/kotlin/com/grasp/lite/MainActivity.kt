package com.grasp.lite

import android.content.ContentValues
import android.content.ClipData
import android.os.Build
import android.provider.MediaStore
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.GeneratedPluginRegistrant
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import android.os.Handler
import android.os.Looper

class MainActivity : FlutterActivity() {
    private var updateChannel: MethodChannel? = null

    private val channelName = "com.grasp.lite/share"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        try {
            GeneratedPluginRegistrant.registerWith(flutterEngine)
        } catch (t: Throwable) {
            Log.e("GraspLite", "plugin register failed", t)
        }

        updateChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.grasp.lite/update")
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "sendToWechat" -> {
                        val text = call.argument<String>("text") ?: ""
                        val ok = sendTextToWechat(text)
                        result.success(ok)
                    }
                    "copyOnly" -> {
                        val text = call.argument<String>("text") ?: ""
                        copyText(text)
                        result.success(true)
                    }
                    "sendFileToWechat" -> {
                        val path = call.argument<String>("path") ?: ""
                        val title = call.argument<String>("title") ?: "单据"
                        val ok = sendFileToWechat(path, title)
                        result.success(ok)
                    }
                    "saveImageToGallery" -> {
                        val path = call.argument<String>("path") ?: ""
                        val name = call.argument<String>("name") ?: "image.png"
                        val saved = saveImageToGallery(path, name)
                        result.success(saved)
                    }
                    "appVersion" -> {
                        result.success(getVersionName())
                    }
                    "downloadAndInstall" -> {
                        val url = call.argument<String>("url") ?: ""
                        if (url.isEmpty()) {
                            result.error("EMPTY_URL", "下载地址为空", null)
                        } else {
                            downloadAndInstall(url, flutterEngine.dartExecutor.binaryMessenger)
                            result.success(true)
                        }
                    }
                    "canInstall" -> {
                        result.success(canInstallPackages())
                    }
                    "requestInstallPermission" -> {
                        requestInstallPermission()
                        result.success(true)
                    }
                    "installDownloaded" -> {
                        val f = File(File(cacheDir, "apk"), "grasp_update.apk")
                        if (!f.exists() || f.length() < 1024L * 1024L) {
                            result.success("安装包还没下载好")
                        } else {
                            result.success(installApk(f))
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun copyText(text: String) {
        try {
            val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            cm.setPrimaryClip(ClipData.newPlainText("bill", text))
        } catch (t: Throwable) {
            Log.e("GraspLite", "copy failed", t)
        }
    }

    /**
     * 把纯文字直接交给微信「发送给朋友」界面。
     * 先放剪贴板兜底，再尝试微信分享 SEND 入口。
     */
    private fun sendTextToWechat(text: String): Boolean {
        copyText(text)
        if (text.isEmpty()) return false

        // 1) 标准 SEND + text/plain，chooser 里只会出现能接收文本的应用
        try {
            val send = Intent(Intent.ACTION_SEND)
            send.type = "text/plain"
            send.putExtra(Intent.EXTRA_TEXT, text)
            send.putExtra(Intent.EXTRA_SUBJECT, "销售单")
            send.component = ComponentName("com.tencent.mm", "com.tencent.mm.ui.tools.ShareImgUI")
            send.flags = Intent.FLAG_ACTIVITY_NEW_TASK
            startActivity(send)
            return true
        } catch (t: Throwable) {
            Log.e("GraspLite", "wechat direct failed", t)
        }

        // 2) 微信新版分享到聊天界面
        try {
            val send = Intent(Intent.ACTION_SEND)
            send.type = "text/plain"
            send.putExtra(Intent.EXTRA_TEXT, text)
            send.component = ComponentName("com.tencent.mm", "com.tencent.mm.ui.tools.ShareToTimeLineUI")
            send.flags = Intent.FLAG_ACTIVITY_NEW_TASK
            startActivity(send)
            return true
        } catch (t: Throwable) {
            Log.e("GraspLite", "wechat timeline failed", t)
        }

        // 3) 兜底：只拉起微信主界面（文字已在剪贴板可粘贴）
        try {
            val open = Intent()
            open.component = ComponentName("com.tencent.mm", "com.tencent.mm.ui.LauncherUI")
            open.flags = Intent.FLAG_ACTIVITY_NEW_TASK
            startActivity(open)
            return true
        } catch (t: Throwable) {
            Log.e("GraspLite", "wechat open failed", t)
        }
        return false
    }

    /**
     * 把单据 PDF 文件直接交给微信「发送给朋友」界面（微信内显示为问件卡片）。
     * 不是图片，也不是一段聊天文字。
     */
    private fun sendFileToWechat(path: String, title: String): Boolean {
        if (path.isEmpty()) return false
        val f = java.io.File(path)
        if (!f.exists()) return false
        var uri: android.net.Uri? = null
        try {
            uri = androidx.core.content.FileProvider.getUriForFile(
                this, packageName + ".fileprovider", f)
        } catch (t: Throwable) {
            Log.e("GraspLite", "fileprovider failed", t)
            uri = null
        }
        if (uri == null) return false

        // 按文件后缀决定 MIME：图片用 image/* 让微信当图片接收（客户能直接预览、保存），
        // PDF 等其他文件仍用 */*（靠后缀识别，用 application/pdf 时微信不出现在分享列表）。
        val lowerPath = f.absolutePath.lowercase()
        val mimeType = when {
            lowerPath.endsWith(".png") -> "image/png"
            lowerPath.endsWith(".jpg") || lowerPath.endsWith(".jpeg") -> "image/jpeg"
            else -> "*/*"
        }
        try {
            val send = Intent(Intent.ACTION_SEND)
            send.type = mimeType
            send.putExtra(Intent.EXTRA_STREAM, uri)
            send.putExtra(Intent.EXTRA_SUBJECT, title)
            send.putExtra(Intent.EXTRA_TEXT, title)
            send.putExtra(Intent.EXTRA_TITLE, title)
            send.clipData = ClipData.newRawUri(title, uri)
            send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            send.addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)

            val chooser = Intent.createChooser(send, "发送单据给客户")
            chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            chooser.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            startActivity(chooser)
            Log.i("GraspLite", "file chooser opened for " + f.absolutePath)
            return true
        } catch (t: Throwable) {
            Log.e("GraspLite", "chooser failed", t)
        }

        // 最后兜底：直接拉起微信分享界面
        try {
            val direct = Intent(Intent.ACTION_SEND)
            direct.type = mimeType
            direct.putExtra(Intent.EXTRA_STREAM, uri)
            direct.putExtra(Intent.EXTRA_TEXT, title)
            direct.clipData = ClipData.newRawUri(title, uri)
            direct.component = ComponentName("com.tencent.mm", "com.tencent.mm.ui.tools.ShareImgUI")
            direct.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            direct.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(direct)
            return true
        } catch (t: Throwable) {
            Log.e("GraspLite", "wechat file direct failed", t)
        }
        return false
    }

    private fun getVersionName(): String {
        return try {
            packageManager.getPackageInfo(packageName, 0).versionName ?: "1.0.0"
        } catch (t: Throwable) {
            "1.0.0"
        }
    }

    /** 下载 APK 到外部缓存目录并拉起系统安装界面，进度通过 update/progress 回调 Dart */
    private fun downloadAndInstall(urlStr: String, messenger: Any?) {
        Thread {
            val dir = File(cacheDir, "apk")
            if (!dir.exists()) dir.mkdirs()
            // 只保留续传用的 .part，清掉旧成品
            val out = File(dir, "grasp_update.apk")
            if (out.exists()) out.delete()
            val part = File(dir, "grasp_update.apk.part")
            var totalSize = 0L
            var conn: HttpURLConnection? = null
            val maxTry = 5
            var tryNo = 0
            var ok = false
            while (tryNo < maxTry && !ok) {
                tryNo++
                try {
                    var have = if (part.exists()) part.length() else 0L
                    conn = (URL(urlStr).openConnection() as HttpURLConnection)
                    conn.connectTimeout = 20000
                    conn.readTimeout = 60000
                    conn.instanceFollowRedirects = true
                    if (have > 0) conn.setRequestProperty("Range", "bytes=" + have + "-")
                    conn.connect()
                    val code = conn.responseCode
                    if (code !in 200..299) {
                        notifyProgress(messenger, -1, "HTTP " + code)
                        return@Thread
                    }
                    val len = conn.contentLength
                    if (code == 206 && len > 0) {
                        // 续传：总大小 = 已下 + 本次剩余
                        totalSize = have + len.toLong()
                    } else if (code == 200 && len > 0) {
                        // 服务器不支持续传，从头来
                        totalSize = len.toLong()
                        have = 0L
                    }
                    val input = conn.inputStream
                    val fos = FileOutputStream(part, code == 206 && have > 0)
                    val buf = ByteArray(128 * 1024)
                    var done = have
                    var lastPct = -1
                    while (true) {
                        val n = input.read(buf)
                        if (n <= 0) break
                        fos.write(buf, 0, n)
                        done += n
                        if (totalSize > 0) {
                            val pct = (done * 100 / totalSize).toInt()
                            if (pct != lastPct) {
                                lastPct = pct
                                notifyProgress(messenger, pct, "下载中 " + pct + "%")
                            }
                        }
                    }
                    fos.flush()
                    fos.close()
                    input.close()
                    // 校验大小
                    if (totalSize > 0 && done == totalSize) {
                        ok = true
                    } else if (totalSize <= 0) {
                        ok = true
                    } else {
                        notifyProgress(messenger, -1, "网络中断，正在重试 " + tryNo + "/" + maxTry)
                    }
                } catch (t: Throwable) {
                    Log.e("GraspLite", "download failed try=" + tryNo, t)
                    notifyProgress(messenger, -1, "网络中断，正在重试 " + tryNo + "/" + maxTry)
                } finally {
                    conn?.disconnect()
                    conn = null
                }
            }
            if (!ok) {
                notifyProgress(messenger, -1, "下载失败：网络不稳定，请稍后再试")
                return@Thread
            }
            if (part.length() < 1024 * 1024) {
                notifyProgress(messenger, -1, "文件太小，不是安装包")
                return@Thread
            }
            if (out.exists()) out.delete()
            part.renameTo(out)
            notifyProgress(messenger, 100, "下载完成，正在安装")
            val err = installApk(out)
            if (err != null) {
                notifyProgress(messenger, -1, "安装没弹出：" + err)
            }
        }.start()
    }
    private fun notifyProgress(messenger: Any?, pct: Int, msg: String) {
        try {
            val h = Handler(Looper.getMainLooper())
            h.post {
                try {
                    val mc = MethodChannel(
                        messenger as io.flutter.plugin.common.BinaryMessenger,
                        "com.grasp.lite/update"
                    )
                    mc.invokeMethod("progress", mapOf("pct" to pct, "msg" to msg))
                } catch (t: Throwable) {
                    Log.e("GraspLite", "notify failed", t)
                }
            }
        } catch (t: Throwable) {
            Log.e("GraspLite", "notify outer failed", t)
        }
    }

    private fun canInstallPackages(): Boolean {
        return try {
            if (android.os.Build.VERSION.SDK_INT >= 26) packageManager.canRequestPackageInstalls() else true
        } catch (t: Throwable) {
            true
        }
    }

    private fun requestInstallPermission() {
        try {
            if (android.os.Build.VERSION.SDK_INT >= 26) {
                val it = Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES)
                it.setData(android.net.Uri.parse("package:" + packageName))
                it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(it)
            }
        } catch (t: Throwable) {
            Log.e("GraspLite", "open perms failed", t)
        }
    }

    private fun installApk(f: File): String {
        return try {
            if (!canInstallPackages()) {
                notifyProgressMsg("还没开启「安装未知应用」权限，已帮您跳转授权页，开启后回来再点一次「检查更新」即可" )
                requestInstallPermission()
                return "未开启安装权限"
            }
            val uri = androidx.core.content.FileProvider.getUriForFile(this, packageName + ".fileprovider", f)
            val it = Intent(Intent.ACTION_VIEW)
            it.setDataAndType(uri, "application/vnd.android.package-archive")
            it.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(it)
            ""
        } catch (t: Throwable) {
            Log.e("GraspLite", "install failed", t)
            "安装界面打不开：" + t.message
        }
    }

    private fun notifyProgressMsg(msg: String) {
        try {
            Handler(Looper.getMainLooper()).post {
                try {
                    updateChannel?.invokeMethod("progress", mapOf("pct" to -1, "msg" to msg))
                } catch (t: Throwable) {
                    Log.e("GraspLite", "npm failed", t)
                }
            }
        } catch (t: Throwable) {
        }
    }

    private fun saveImageToGallery(srcPath: String, displayName: String): String? {
        try {
            val src = File(srcPath)
            if (!src.exists()) {
                Log.e("GraspLite", "saveImageToGallery: src not exist $srcPath")
                return null
            }
            val name = displayName.ifEmpty { "image.png" }
            val mime = if (name.lowercase().endsWith(".png")) "image/png" else "image/jpeg"
            val values = ContentValues()
            values.put(MediaStore.Images.Media.DISPLAY_NAME, name)
            values.put(MediaStore.Images.Media.MIME_TYPE, mime)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                values.put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/雅邦芭宝丽")
                values.put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            val resolver = contentResolver
            val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                ?: return null
            resolver.openOutputStream(uri)?.use { out ->
                src.inputStream().use { input -> input.copyTo(out) }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val done = ContentValues()
                done.put(MediaStore.Images.Media.IS_PENDING, 0)
                resolver.update(uri, done, null, null)
            }
            Log.i("GraspLite", "saved to gallery: $uri")
            return uri.toString()
        } catch (t: Throwable) {
            Log.e("GraspLite", "saveImageToGallery failed", t)
            return null
        }
    }
}

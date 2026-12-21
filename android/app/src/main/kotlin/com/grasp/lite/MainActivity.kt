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
import java.security.MessageDigest
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import android.os.Handler
import android.app.Activity
import android.net.Uri
import android.os.Looper

class MainActivity : FlutterActivity() {
    private var updateChannel: MethodChannel? = null

    private val channelName = "com.grasp.lite/share"
    /** 地图选点：等待结果的 Flutter 回调（同一时间只允许一个） */
    private var pendingPickResult: MethodChannel.Result? = null
    private val REQ_PICK_LOCATION = 8801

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
                    "downloadParts" -> {
                        val base = call.argument<String>("baseUrl") ?: ""
                        val cnt = call.argument<Int>("count") ?: 0
                        val tot = call.argument<Number>("totalSize")?.toLong() ?: 0L
                        val ai = call.argument<Boolean>("autoInstall") ?: true
                        val md5 = call.argument<String>("md5") ?: ""
                        if (base.isEmpty() || cnt <= 0) {
                            result.error("EMPTY", "参数为空", null)
                        } else {
                            downloadPartsAndInstall(base, cnt, tot, flutterEngine.dartExecutor.binaryMessenger, ai, md5)
                            result.success(true)
                        }
                    }
                    "downloadAndInstall" -> {
                        val url = call.argument<String>("url") ?: ""
                        if (url.isEmpty()) {
                            result.error("EMPTY_URL", "下载地址为空", null)
                        } else {
                            downloadAndInstall(url, flutterEngine.dartExecutor.binaryMessenger, call.argument<Boolean>("autoInstall") ?: true)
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
                    "pickLocation" -> {
                        val lat = call.argument<String>("lat") ?: ""
                        val lng = call.argument<String>("lng") ?: ""
                        val addr = call.argument<String>("addr") ?: ""
                        try {
                            pendingPickResult?.success(null)
                        } catch (_: Throwable) {
                        }
                        pendingPickResult = result
                        if (!startPickLocation(lat, lng, addr)) {
                            pendingPickResult = null
                            result.success(null)
                        }
                    }
                    "openSelfMap" -> {
                        result.success(startSelfMap())
                    }
                    "openGeo" -> {
                        val lat = call.argument<String>("lat") ?: ""
                        val lng = call.argument<String>("lng") ?: ""
                        val mode = call.argument<String>("mode") ?: "view"
                        result.success(openGeo(lat, lng, mode))
                    }
                    "inputTips" -> {
                        val kw = call.argument<String>("keywords") ?: ""
                        val city = call.argument<String>("city") ?: ""
                        Thread {
                            val tips = inputTips(kw, city)
                            runOnUiThread { result.success(tips) }
                        }.start()
                    }
                    "reverseGeocode" -> {
                        val lat = call.argument<String>("lat") ?: ""
                        val lng = call.argument<String>("lng") ?: ""
                        Thread {
                            val addr = reverseGeocode(lat, lng)
                            runOnUiThread { result.success(addr) }
                        }.start()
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
    private fun downloadAndInstall(urlStr: String, messenger: Any?, autoInstall: Boolean = true) {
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
            notifyProgress(messenger, 100, if (autoInstall) "下载完成，正在安装" else "下载完成")
            if (autoInstall) {
                val err = installApk(out)
                if (err != null) {
                    notifyProgress(messenger, -1, "安装没弹出：" + err)
                }
            }
        }.start()
    }
    /** fenpi xiazai: la part_gs_aaa.. part_gs_abk, pin jie cheng APK dao cacheDir/apk/grasp_update.apk */
    companion object {
        private const val PART_SIZE = 2097152L
    }
    private fun md5Of(f: File): String {
        try {
            val md = MessageDigest.getInstance("MD5")
            f.inputStream().use { inp ->
                val buf = ByteArray(128 * 1024)
                while (true) {
                    val n = inp.read(buf)
                    if (n <= 0) break
                    md.update(buf, 0, n)
                }
            }
            val sb = StringBuilder()
            for (b in md.digest()) {
                val v = b.toInt() and 0xFF
                if (v < 16) sb.append('0')
                sb.append(Integer.toHexString(v))
            }
            return sb.toString()
        } catch (t: Throwable) {
            Log.e("GraspLite", "md5 failed", t)
            return ""
        }
    }
    private fun downloadPartsAndInstall(baseUrl: String, count: Int, totalSize: Long, messenger: Any?, autoInstall: Boolean = true, expectMd5: String = "") {
        Thread {
            try {
                val dir = File(cacheDir, "apk")
                if (!dir.exists()) dir.mkdirs()
                val out = File(dir, "grasp_update.apk")
                if (out.exists()) out.delete()
                val tmp = File(dir, "grasp_parts.tmp")
                if (tmp.exists()) tmp.delete()
                val fos = FileOutputStream(tmp)
                var written = 0L
                val maxTry = 6
                for (i in 0 until count) {
                    val partUrl = baseUrl + partNameOf(i)
                    var ok = false
                    var attempt = 0
                    while (attempt < maxTry && !ok) {
                        attempt++
                        var conn: HttpURLConnection? = null
                        try {
                            conn = (URL(partUrl).openConnection() as HttpURLConnection)
                            conn.connectTimeout = 20000
                            conn.readTimeout = 60000
                            conn.instanceFollowRedirects = true
                            val code = conn.responseCode
                            if (code in 200..299) {
                                val input = conn.inputStream
                                val buf = ByteArray(128 * 1024)
                                var n: Int
                                var partBytes = 0L
                                while (true) {
                                    n = input.read(buf)
                                    if (n <= 0) break
                                    fos.write(buf, 0, n)
                                    written += n
                                    partBytes += n
                                }
                                input.close()
                                if (partBytes <= 0 || (i < count - 1 && partBytes != PART_SIZE)) {
                                    throw java.io.IOException("part " + i + " bad size " + partBytes)
                                }
                                ok = true
                            }
                        } catch (t: Throwable) {
                            Log.e("GraspLite", "part download failed " + i + " try=" + attempt, t)
                        } finally {
                            conn?.disconnect()
                        }
                    }
                    if (!ok) {
                        fos.close()
                        notifyProgress(messenger, -1, "下载失败：网络不稳定，请稍后再试")
                        return@Thread
                    }
                    if (totalSize > 0) {
                        val pct = (written * 100 / totalSize).toInt()
                        if (pct in 0..100) notifyProgress(messenger, pct, "下载中 " + pct + "%")
                    }
                }
                fos.flush()
                fos.close()
                if (written < 1024 * 1024) {
                    notifyProgress(messenger, -1, "文件太小，不是安装包")
                    return@Thread
                }
                if (totalSize > 0 && written != totalSize) {
                    notifyProgress(messenger, -1, "下载不完整，请重试")
                    return@Thread
                }
                if (expectMd5.isNotEmpty()) {
                    val got = md5Of(tmp)
                    if (!got.equals(expectMd5, ignoreCase = true)) {
                        Log.e("GraspLite", "md5 mismatch got=" + got + " expect=" + expectMd5)
                        notifyProgress(messenger, -1, "安装包校验没通过，请重试")
                        return@Thread
                    }
                }
                if (out.exists()) out.delete()
                if (!tmp.renameTo(out)) {
                    notifyProgress(messenger, -1, "安装包保存失败，请重试")
                    return@Thread
                }
                notifyProgress(messenger, 100, if (autoInstall) "下载完成，正在安装" else "下载完成")
                if (autoInstall) {
                    val err = installApk(out)
                    if (err.isNotEmpty()) notifyProgress(messenger, -1, "安装没弹出：" + err)
                }
            } catch (t: Throwable) {
                Log.e("GraspLite", "parts download fatal", t)
                notifyProgress(messenger, -1, "下载失败：网络不稳定，请稍后再试")
            }
        }.start()
    }
    private fun partNameOf(i: Int): String {
        var x = i
        val sb = StringBuilder()
        for (k in 0 until 3) {
            sb.append((97 + (x % 26)).toChar())
            x /= 26
        }
        return "part_gs_" + sb.reverse().toString()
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
            Log.e("GraspLite", "canRequestPackageInstalls failed", t)
            false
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

    // ================= 地图定位相关 =================

    /** 打开内置地图选点页（高德 SDK）：拖动地图把图钉对准位置后点确认 */
    private fun startPickLocation(lat: String, lng: String, addr: String = ""): Boolean {
        try {
            val intent = Intent(this, MapPickActivity::class.java)
            if (lat.isNotEmpty() && lng.isNotEmpty()) {
                val la = lat.toDoubleOrNull()
                val ln = lng.toDoubleOrNull()
                if (la != null && ln != null) {
                    intent.putExtra(MapPickActivity.EXTRA_LAT, la)
                    intent.putExtra(MapPickActivity.EXTRA_LNG, ln)
                }
            }
            if (addr.isNotEmpty()) {
                intent.putExtra(MapPickActivity.EXTRA_ADDR, addr)
            }
            startActivityForResult(intent, REQ_PICK_LOCATION)
            return true
        } catch (t: Throwable) {
            Log.e("GraspLite", "pickLocation failed", t)
            return false
        }
    }

    /** 打开地图看自己的实时位置（不选点） */
    private fun startSelfMap(): Boolean {
        return try {
            val intent = Intent(this, MapPickActivity::class.java)
            intent.putExtra(MapPickActivity.EXTRA_SELF, true)
            startActivity(intent)
            true
        } catch (t: Throwable) {
            Log.e("GraspLite", "startSelfMap failed", t)
            false
        }
    }
    /** 打开地图查看位置 / 导航 */
    private fun openGeo(lat: String, lng: String, mode: String): Boolean {
        if (lat.isEmpty() || lng.isEmpty()) return false
        try {
            val uriStr = if (mode == "nav")
                "amapuri://route/plan/?dlat=$lat&dlon=$lng&t=0"
            else
                "amapuri://route/plan/?dlat=$lat&dlon=$lng"
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(uriStr))
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            return true
        } catch (t: Throwable) {
            // 退一步：用网页地图
            try {
                val web = Intent(Intent.ACTION_VIEW,
                    Uri.parse("https://uri.amap.com/marker?position=$lng,$lat"))
                web.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(web)
                return true
            } catch (t2: Throwable) {
                Log.e("GraspLite", "openGeo failed", t2)
                return false
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_PICK_LOCATION) return
        val res = pendingPickResult
        pendingPickResult = null
        if (res == null) return
        if (resultCode != Activity.RESULT_OK || data == null) {
            res.success(null)
            return
        }
        var lat = 0.0
        var lng = 0.0
        var ok = false
        // 优先读内置选点页回传的坐标
        if (data.hasExtra(MapPickActivity.EXTRA_RESULT_LAT) &&
            data.hasExtra(MapPickActivity.EXTRA_RESULT_LNG)) {
            val rla = data.getDoubleExtra(MapPickActivity.EXTRA_RESULT_LAT, Double.NaN)
            val rln = data.getDoubleExtra(MapPickActivity.EXTRA_RESULT_LNG, Double.NaN)
            if (!rla.isNaN() && !rln.isNaN()) {
                lat = rla
                lng = rln
                ok = true
            }
        }
        val d = if (ok) null else data.data
        if (d != null) {
            try {
                val sch = d.scheme ?: ""
                if (sch.startsWith("geo")) {
                    val ss = d.schemeSpecificPart ?: ""
                    val qIdx = ss.indexOf('?')
                    val body = if (qIdx >= 0) ss.substring(0, qIdx) else ss
                    val parts = body.split(",")
                    if (parts.size >= 2) {
                        lat = parts[0].toDouble()
                        lng = parts[1].toDouble()
                        ok = true
                    }
                } else if (sch == "http" || sch == "https") {
                    val q = d.getQueryParameter("q") ?: d.getQueryParameter("position") ?: ""
                    val parts = q.split(",")
                    if (parts.size >= 2) {
                        val a = parts[0].toDoubleOrNull()
                        val b = parts[1].toDoubleOrNull()
                        if (a != null && b != null) {
                            // 高德 position=lng,lat；google q=lat,lng
                            if ((d.getQueryParameter("position") ?: "").isNotEmpty()) {
                                lng = a; lat = b
                            } else {
                                lat = a; lng = b
                            }
                            ok = true
                        }
                    }
                }
            } catch (_: Throwable) {
            }
        }
        if (!ok) {
            res.success(null)
            return
        }
        val out = HashMap<String, Any>()
        out["lat"] = lat
        out["lng"] = lng
        res.success(out)
    }

    private val AMAP_WEB_KEY = "b7cd8080e8fc9925e96404308c33cfd1"

    /** 高德 Web 服务 输入提示（地址联想），返回 [{"name":..,"addr":..,"lat":..,"lng":..}] */
    private fun inputTips(keywords: String, city: String): List<Map<String, String>> {
        val out = ArrayList<Map<String, String>>()
        val kw = keywords.trim()
        if (kw.isEmpty()) return out
        try {
            val enc = java.net.URLEncoder.encode(kw, "UTF-8")
            val cty = if (city.trim().isEmpty()) "" else java.net.URLEncoder.encode(city.trim(), "UTF-8")
            val url = URL("https://restapi.amap.com/v3/assistant/inputtips?key=$AMAP_WEB_KEY&keywords=$enc&city=$cty&datatype=all&output=json")
            val conn = url.openConnection() as HttpURLConnection
            conn.requestMethod = "GET"
            conn.connectTimeout = 6000
            conn.readTimeout = 6000
            conn.setRequestProperty("User-Agent", "GraspLite/1.0")
            val code = conn.responseCode
            if (code != 200) {
                Log.e("GraspLite", "inputTips http $code")
                conn.disconnect()
                return out
            }
            val body = conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
            conn.disconnect()
            if (body.contains("\"status\":\"0\"")) {
                Log.e("GraspLite", "inputTips error: " + jsonStr(body, "info"))
                return out
            }
            // 逐个 tip 解析（tips 数组内每个对象）
            var i = body.indexOf("\"tips\"")
            if (i < 0) return out
            var j = body.indexOf('[', i)
            if (j < 0) return out
            var depth = 0
            var start = -1
            var k = j
            while (k < body.length) {
                val ch = body[k]
                if (ch == '{') {
                    if (depth == 0) start = k
                    depth++
                } else if (ch == '}') {
                    depth--
                    if (depth == 0 && start >= 0) {
                        val obj = body.substring(start, k + 1)
                        val name = jsonStr(obj, "name")
                        val addr = jsonStr(obj, "address")
                        val loc = jsonStr(obj, "location")
                        if (name.isNotEmpty()) {
                            val m = HashMap<String, String>()
                            m["name"] = name
                            m["addr"] = addr
                            var la = ""
                            var ln = ""
                            if (loc.contains(",")) {
                                val p = loc.split(",")
                                ln = p[0].trim()
                                la = p[1].trim()
                            }
                            m["lat"] = la
                            m["lng"] = ln
                            out.add(m)
                        }
                        if (out.size >= 12) break
                        start = -1
                    }
                }
                k++
            }
            return out
        } catch (t: Throwable) {
            Log.e("GraspLite", "inputTips failed", t)
            return out
        }
    }

    /** 用经纬度反查中文地址（免注册免费接口，失败返回空串） */
    private fun reverseGeocode(lat: String, lng: String): String {
        if (lat.isEmpty() || lng.isEmpty()) return ""
        try {
            val url = URL("https://api.bigdatacloud.net/data/reverse-geocode-client" +
                    "?latitude=$lat&longitude=$lng&localityLanguage=zh")
            val conn = url.openConnection() as HttpURLConnection
            conn.requestMethod = "GET"
            conn.connectTimeout = 6000
            conn.readTimeout = 6000
            conn.setRequestProperty("User-Agent", "GraspLite/1.0")
            val code = conn.responseCode
            if (code != 200) {
                conn.disconnect()
                return ""
            }
            val body = conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
            conn.disconnect()
            // 极简 JSON 取值（不引第三方库）
            val sub = jsonStr(body, "principalSubdivision")
            val city = jsonStr(body, "city")
            val loc = jsonStr(body, "locality")
            val parts = ArrayList<String>()
            if (sub.isNotEmpty()) parts.add(sub)
            if (city.isNotEmpty() && city != sub) parts.add(city)
            if (loc.isNotEmpty() && loc != city) parts.add(loc)
            return parts.joinToString("")
        } catch (t: Throwable) {
            Log.e("GraspLite", "reverseGeocode failed", t)
            return ""
        }
    }

    private fun jsonStr(body: String, key: String): String {
        val k = "\"$key\""
        val i = body.indexOf(k)
        if (i < 0) return ""
        val c = body.indexOf(':', i + k.length)
        if (c < 0) return ""
        // value must be a string starting with a quote; array/number/null -> empty
        var p = c + 1
        while (p < body.length && (body[p] == ' ' || body[p] == '\t' || body[p] == '\n' || body[p] == '\r')) p++
        if (p >= body.length || body[p] != '"') return ""
        val q1 = p
        val q2 = body.indexOf('"', q1 + 1)
        if (q2 < 0) return ""
        return body.substring(q1 + 1, q2)
    }

}

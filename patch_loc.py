# -*- coding: utf-8 -*-
import io

P = "android/app/src/main/kotlin/com/grasp/lite/MapPickActivity.kt"
src = io.open(P, encoding="utf-8").read()

# ---------- 4) moveMap：加精度圈 + 精度文字 ----------
old = """    private fun moveMap(lat: Double, lng: Double) {
        try {
            val pos = CameraPosition.Builder()
                .target(LatLng(lat, lng))
                .zoom(16f)
                .build()
            aMap?.moveCamera(CameraUpdateFactory.newCameraPosition(pos))
        } catch (t: Throwable) {
            Log.e("GraspLite", "moveMap failed", t)
        }
    }
"""
new = """    private fun moveMap(lat: Double, lng: Double) {
        try {
            val pos = CameraPosition.Builder()
                .target(LatLng(lat, lng))
                .zoom(16f)
                .build()
            aMap?.moveCamera(CameraUpdateFactory.newCameraPosition(pos))
        } catch (t: Throwable) {
            Log.e("GraspLite", "moveMap failed", t)
        }
    }
    /** 画定位精度圈 + 更新「精度 ±XX 米」文字（acc<=0 表示未知） */
    private fun drawAccuracy(lat: Double, lng: Double, acc: Float) {
        try {
            val amap = aMap ?: return
            accuracyCircle?.remove()
            if (acc > 0f && acc < 5000f) {
                val opts = com.amap.api.maps.model.CircleOptions()
                    .center(LatLng(lat, lng))
                    .radius(acc.toDouble())
                    .strokeWidth(2f)
                    .strokeColor(Color.parseColor("#662563EB"))
                    .fillColor(Color.parseColor("#332563EB"))
                accuracyCircle = amap.addCircle(opts)
            }
        } catch (t: Throwable) {
            Log.e("GraspLite", "drawAccuracy failed", t)
        }
        try {
            val tv = accTextView ?: return
            if (acc > 0f && acc < 5000f) {
                tv.text = "\\u5b9a\\u4f4d\\u7cbe\\u5ea6 \\u00b1" + Math.round(acc) + " \\u7c73"
            } else {
                tv.text = ""
            }
        } catch (_: Throwable) {}
    }
"""
assert src.count(old) == 1, "moveMap block not found"
src = src.replace(old, new)

# ---------- 5) 持续定位：替换 startRealtimeLocation 整体 ----------
start_marker = "    /** 实时定位：改用高德 AMapLocationClient（综合 WiFi/基站/GPS 并纠偏） */"
end_marker = "    override fun onRequestPermissionsResult("
i = src.find(start_marker)
j = src.find(end_marker)
assert i > 0 and j > i, "locate block not found"
old_block = src[i:j]

new_block = '''    /**
     * 实时定位（v152）：持续 8 秒，边听边挑「精度最好的一次」。
     * - 不再 isOnceLocation（一次就停），每次回调都参与比较；
     * - 精度优于 25 米就提前结束，不必等满 8 秒；
     * - 8 秒到点用当前最好的一次落点，并画精度圈 + 显示 ±XX 米。
     */
    private fun startRealtimeLocation() {
        if (locating) return
        val fine = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        val coarse = checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        if (!fine && !coarse) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                requestPermissions(arrayOf(
                    Manifest.permission.ACCESS_FINE_LOCATION,
                    Manifest.permission.ACCESS_COARSE_LOCATION), REQ_LOC_PERM)
            }
            return
        }
        locating = true
        locTries = 0
        bestLat = Double.NaN
        bestLng = Double.NaN
        bestAcc = Float.MAX_VALUE
        try {
            if (locClient == null) {
                AMapLocationClient.updatePrivacyShow(this, true, true)
                AMapLocationClient.updatePrivacyAgree(this, true)
                locClient = AMapLocationClient(getApplicationContext())
            }
            val client = locClient!!
            client.setLocationListener { loc ->
                if (loc == null) {
                    Log.e("GraspLite", "amap loc null")
                    return@setLocationListener
                }
                if (loc.errorCode == 0 && loc.latitude != 0.0 && loc.longitude != 0.0) {
                    locTries++
                    val acc = if (loc.accuracy > 0f) loc.accuracy else 100f
                    Log.e("GraspLite", "amap loc ok " + loc.latitude + "," + loc.longitude +
                        " acc=" + acc + " type=" + loc.locationType + " try=" + locTries)
                    if (acc < bestAcc) {
                        bestAcc = acc
                        bestLat = loc.latitude
                        bestLng = loc.longitude
                        hasInitCoord = true
                        moveMap(loc.latitude, loc.longitude)
                        drawAccuracy(loc.latitude, loc.longitude, acc)
                    }
                    // 精度已经很好（25 米内），不必再等
                    if (bestAcc <= 25f) {
                        stopAmapLocation()
                    }
                } else {
                    Log.e("GraspLite", "amap loc err " + loc.errorCode + " " + loc.locationDetail)
                }
            }
            val opt = AMapLocationClientOption()
            opt.locationMode = AMapLocationClientOption.AMapLocationMode.Hight_Accuracy
            opt.isOnceLocation = false
            opt.isOnceLocationLatest = false
            opt.interval = 1000L
            opt.isNeedAddress = false
            opt.setHttpTimeOut(8000L)
            client.setLocationOption(opt)
            client.startLocation()
            // 8 \\u79d2\\u5151\\u5e95\\uff1a\\u5230\\u70b9\\u7528\\u5f53\\u524d\\u6700\\u597d\\u7684\\u4e00\\u6b21\\uff08\\u5df2\\u7ecf\\u753b\\u8fc7\\u4e86\\uff09\\u5c31\\u505c
            window.decorView.postDelayed({
                if (locating) {
                    stopAmapLocation()
                    if (!hasInitCoord && selfMode) {
                        Log.e("GraspLite", "selfMap locate timeout")
                        Toast.makeText(this, "\\u5b9a\\u4f4d\\u5931\\u8d25\\uff0c\\u8bf7\\u68c0\\u67e5\\u5b9a\\u4f4d\\u5f00\\u5173\\u540e\\u518d\\u8bd5", Toast.LENGTH_LONG).show()
                    }
                }
            }, 8000L)
        } catch (t: Throwable) {
            Log.e("GraspLite", "startRealtimeLocation(amap) failed", t)
            locating = false
        }
    }
    private fun stopAmapLocation() {
        try { locClient?.stopLocation() } catch (_: Throwable) {}
        locating = false
    }
'''

src = src[:i] + new_block + src[j:]
io.open(P, "w", encoding="utf-8").write(src)
print("patch part 2 ok")
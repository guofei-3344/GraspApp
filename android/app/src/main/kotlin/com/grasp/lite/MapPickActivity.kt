package com.grasp.lite

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Bundle
import android.os.Build
import android.os.Looper
import android.util.Log
import android.view.Gravity
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.Button
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import com.amap.api.location.AMapLocationClient
import com.amap.api.location.AMapLocationClientOption
import com.amap.api.maps.AMap
import com.amap.api.maps.CameraUpdateFactory
import com.amap.api.maps.MapView
import com.amap.api.maps.MapsInitializer
import com.amap.api.maps.model.CameraPosition
import com.amap.api.maps.model.LatLng
import com.amap.api.services.core.AMapException
import com.amap.api.services.geocoder.GeocodeAddress
import com.amap.api.services.geocoder.GeocodeQuery
import com.amap.api.services.geocoder.GeocodeResult
import com.amap.api.services.geocoder.GeocodeSearch
import com.amap.api.services.geocoder.RegeocodeResult
import com.amap.api.services.poisearch.PoiResult
import com.amap.api.services.poisearch.PoiSearch

/** 内置地图选点页：拖动地图，中心图钉指向的位置就是选中位置 */
class MapPickActivity : Activity() {
    companion object {
        const val EXTRA_LAT = "lat"
        const val EXTRA_LNG = "lng"
        const val EXTRA_RESULT_LAT = "lat"
        const val EXTRA_RESULT_LNG = "lng"
        const val EXTRA_ADDR = "addr"
        const val EXTRA_SELF = "self"
        // 默认坐标：阜阳市
        private const val DEFAULT_LAT = 32.8900
        private const val DEFAULT_LNG = 115.8199
        private const val REQ_LOC_PERM = 3001
    }

    private var mapView: MapView? = null
    private var aMap: AMap? = null
    private var searchEdit: EditText? = null
    private var searchBtn: Button? = null
    private var locating = false
    private var locClient: AMapLocationClient? = null
    private var hasInitCoord = false
    private var selfMode = false
    // ===== 持续定位状态（v152：8 秒内边听边挑精度最好的一次） =====
    private var bestLat = Double.NaN
    private var bestLng = Double.NaN
    private var bestAcc = Float.MAX_VALUE
    private var locTries = 0
    private var accTextView: TextView? = null
    private var accuracyCircle: com.amap.api.maps.model.Circle? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // 高德 SDK 8.1.0+ 必须先声明隐私合规，否则 MapView 白屏
        try {
            MapsInitializer.updatePrivacyShow(this, true, true)
            MapsInitializer.updatePrivacyAgree(this, true)
        } catch (t: Throwable) {
            Log.e("GraspLite", "MapsInitializer privacy failed", t)
        }
        try {
            buildUi(savedInstanceState)
        } catch (t: Throwable) {
            Log.e("GraspLite", "MapPickActivity buildUi failed", t)
            finishWithCancel()
        }
    }

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()

    private fun buildUi(savedInstanceState: Bundle?) {
        selfMode = intent.getBooleanExtra(EXTRA_SELF, false)
        val root = FrameLayout(this)
        val mv = MapView(this)
        mapView = mv
        mv.onCreate(savedInstanceState)
        root.addView(mv, FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))

        // 顶部搜索框：输入文字地址定位
        val topBar = LinearLayout(this)
        topBar.orientation = LinearLayout.HORIZONTAL
        topBar.setBackgroundColor(Color.parseColor("#F2FFFFFF"))
        topBar.setPadding(dp(10), dp(10), dp(10), dp(10))
        topBar.gravity = Gravity.CENTER_VERTICAL

        val et = EditText(this)
        searchEdit = et
        et.hint = "输入地址或地名，点搜索"
        et.textSize = 15f
        et.setSingleLine(true)
        et.imeOptions = EditorInfo.IME_ACTION_SEARCH
        et.setTextColor(Color.parseColor("#333333"))
        et.setHintTextColor(Color.parseColor("#999999"))
        et.setBackgroundColor(Color.parseColor("#FFFFFF"))
        et.setPadding(dp(10), dp(8), dp(10), dp(8))
        topBar.addView(et, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))

        val sb = Button(this)
        searchBtn = sb
        sb.text = "搜索"
        sb.textSize = 14f
        sb.setBackgroundColor(Color.parseColor("#E11D2E"))
        sb.setTextColor(Color.WHITE)
        topBar.addView(sb, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(44)))

        val topLp = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT)
        topLp.gravity = Gravity.TOP
        topLp.topMargin = dp(48)
        root.addView(topBar, topLp)

        // 中心图钉：自绘水滴形，尖脚精确落在屏幕中心
        val pinSize = dp(44)
        val pin = PinView(this)
        val pinLp = FrameLayout.LayoutParams(pinSize, (pinSize * 1.45f).toInt())
        pinLp.gravity = Gravity.CENTER
        // 图钉高 = pinSize*1.45，尖脚在最底部：
        // 让尖脚端点与屏幕中心重合 -> 上移高度的一半
        pinLp.bottomMargin = 0
        pinLp.topMargin = 0
        pin.tag = "pin"
        root.addView(pin, pinLp)
        // 将图钉整体向上移半个高度，使尖脚端点落在屏幕中心
        root.post {
            val lp = pin.layoutParams as FrameLayout.LayoutParams
            lp.topMargin = -lp.height / 2
            pin.layoutParams = lp
        }

        // 底部提示 + 按钮
        val bottom = LinearLayout(this)
        bottom.orientation = LinearLayout.VERTICAL
        bottom.setBackgroundColor(Color.parseColor("#F2FFFFFF"))
        bottom.setPadding(dp(16), dp(14), dp(16), dp(16))

        val hint = TextView(this)
        hint.text = if (selfMode) "图钉对准的是你当前所在的位置"
            else "拖动地图，把图钉对准客户门口"
        hint.textSize = 15f
        hint.setTextColor(Color.parseColor("#333333"))
        hint.gravity = Gravity.CENTER
        bottom.addView(hint)
        val accTv = TextView(this)
        accTv.text = ""
        accTv.textSize = 12f
        accTv.setTextColor(Color.parseColor("#888888"))
        accTv.gravity = Gravity.CENTER
        accTv.setPadding(0, dp(4), 0, 0)
        accTextView = accTv
        bottom.addView(accTv)
        val row = LinearLayout(this)
        row.orientation = LinearLayout.HORIZONTAL
        row.setPadding(0, dp(10), 0, 0)
        val cancelBtn = Button(this)
        if (selfMode) row.visibility = View.GONE
        cancelBtn.text = "取消"
        cancelBtn.setBackgroundColor(Color.parseColor("#EEEEEE"))
        cancelBtn.setTextColor(Color.parseColor("#666666"))
        row.addView(cancelBtn, LinearLayout.LayoutParams(0, dp(48), 1f))
        val spacer = View(this)
        row.addView(spacer, LinearLayout.LayoutParams(dp(12), dp(48)))
        val okBtn = Button(this)
        okBtn.text = "确认"
        okBtn.setBackgroundColor(Color.parseColor("#E11D2E"))
        okBtn.setTextColor(Color.WHITE)
        row.addView(okBtn, LinearLayout.LayoutParams(0, dp(48), 1f))
        bottom.addView(row)
        val bottomLp = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT)
        bottomLp.gravity = Gravity.BOTTOM
        root.addView(bottom, bottomLp)

        setContentView(root)

        cancelBtn.setOnClickListener { finishWithCancel() }
        okBtn.setOnClickListener { confirmPick() }
        sb.setOnClickListener { doSearch() }
        et.setOnEditorActionListener { _, actionId, _ ->
            if (actionId == EditorInfo.IME_ACTION_SEARCH) {
                doSearch()
                true
            } else false
        }

        val amap = mv.map
        aMap = amap

        val lat = intent.getDoubleExtra(EXTRA_LAT, Double.NaN)
        val lng = intent.getDoubleExtra(EXTRA_LNG, Double.NaN)
        hasInitCoord = !lat.isNaN() && !lng.isNaN()
        if (selfMode) {
            // 自己位置模式：不先落阜阳默认点，等真实定位回调再显示位置
            startRealtimeLocation()
        } else if (hasInitCoord) {
            moveMap(lat, lng)
        } else {
            // 方案A：有地址优先按地址搜；无地址直接用手机实时位置（不先落阜阳默认点）
            val initAddr = intent.getStringExtra(EXTRA_ADDR)?.trim() ?: ""
            if (initAddr.isNotEmpty()) {
                moveMap(DEFAULT_LAT, DEFAULT_LNG)
                searchEdit?.setText(initAddr)
                doSearch(allowRealtimeFallback = true)
            } else {
                // 无地址：先试实时定位；定位开关关着/无权限时才兜底阜阳默认点
                val locEnabled = try {
                    val lm0 = getSystemService(Context.LOCATION_SERVICE) as LocationManager
                    lm0.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                        lm0.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
                } catch (_: Throwable) { false }
                val permOk = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
                    checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
                if (locEnabled && permOk) {
                    startRealtimeLocation()
                } else if (locEnabled && !permOk) {
                    // 开立即申请权限，申请结果回来后会调 startRealtimeLocation()
                    startRealtimeLocation()
                } else {
                    // 定位开关没开：兜底默认点（确认时会被 isStillAtDefault 拦住）
                    moveMap(DEFAULT_LAT, DEFAULT_LNG)
                }
            }
        }
    }

    private fun moveMap(lat: Double, lng: Double) {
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
                tv.text = "定位精度 ±" + Math.round(acc) + " 米"
            } else {
                tv.text = ""
            }
        } catch (_: Throwable) {}
    }

    /**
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
            // 8 秒兑底：到点用当前最好的一次（已经画过了）就停
            window.decorView.postDelayed({
                if (locating) {
                    stopAmapLocation()
                    if (!hasInitCoord && selfMode) {
                        Log.e("GraspLite", "selfMap locate timeout")
                        Toast.makeText(this, "定位失败，请检查定位开关后再试", Toast.LENGTH_LONG).show()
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
    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_LOC_PERM) {
            if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                startRealtimeLocation()
            }
            // 拒绝也没关系，保持阜阳默认坐标
        }
    }

    /** 输入文字地址 → 地图定位到该地址 */
    private fun doSearch(allowRealtimeFallback: Boolean = false) {
        val text = searchEdit?.text?.toString()?.trim() ?: ""
        if (text.isEmpty()) return
        try {
            val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
            imm.hideSoftInputFromWindow(searchEdit?.windowToken, 0)
        } catch (_: Throwable) {}
        searchEdit?.clearFocus()
        try {
            val geocodeSearch = GeocodeSearch(this)
            geocodeSearch.setOnGeocodeSearchListener(object : GeocodeSearch.OnGeocodeSearchListener {
                override fun onRegeocodeSearched(result: RegeocodeResult?, rCode: Int) {}
                override fun onGeocodeSearched(result: GeocodeResult?, rCode: Int) {
                    if (rCode == AMapException.CODE_AMAP_SUCCESS && result != null) {
                        val addrs: List<GeocodeAddress> = result.geocodeAddressList ?: emptyList()
                        if (addrs.isNotEmpty()) {
                            val ll = addrs[0].latLonPoint
                            if (ll != null) {
                                moveMap(ll.latitude, ll.longitude)
                                return
                            }
                        }
                    }
                    // 地区名地址搜不到：退一步按 POI 关键词搜
                    poiSearchFallback(text, allowRealtimeFallback)
                }
            })
            val query = GeocodeQuery(text, "")
            geocodeSearch.getFromLocationNameAsyn(query)
        } catch (t: Throwable) {
            Log.e("GraspLite", "doSearch failed", t)
            poiSearchFallback(text, allowRealtimeFallback)
        }
    }

    private fun poiSearchFallback(text: String, allowRealtimeFallback: Boolean = false) {
        try {
            val poiSearch = PoiSearch(this, PoiSearch.Query(text, "", ""))
            poiSearch.setOnPoiSearchListener(object : PoiSearch.OnPoiSearchListener {
                override fun onPoiSearched(result: PoiResult?, rCode: Int) {
                    if (rCode == AMapException.CODE_AMAP_SUCCESS && result != null) {
                        val items = result.pois
                        if (items != null && items.isNotEmpty()) {
                            val ll = items[0].latLonPoint
                            if (ll != null) {
                                moveMap(ll.latitude, ll.longitude)
                                return
                            }
                        }
                    }
                    if (allowRealtimeFallback) startRealtimeLocation()
                }
                override fun onPoiItemSearched(poiItem: com.amap.api.services.core.PoiItem?, rCode: Int) {}
            })
            poiSearch.searchPOIAsyn()
        } catch (t: Throwable) {
            Log.e("GraspLite", "poiSearchFallback failed", t)
            if (allowRealtimeFallback) startRealtimeLocation()
        }
    }

    /** 是否仍停在阜阳默认坐标（未定位到目标） */
    private fun isStillAtDefault(target: LatLng): Boolean =
        Math.abs(target.latitude - DEFAULT_LAT) < 0.0015 && Math.abs(target.longitude - DEFAULT_LNG) < 0.0015

    private fun confirmPick() {
        try {
            val target = aMap?.cameraPosition?.target
            if (target == null) {
                finishWithCancel()
                return
            }
            if (!hasInitCoord && isStillAtDefault(target)) {
                Log.w("GraspLite", "confirmPick: still at default coord, refuse")
                finishWithCancel()
                return
            }
            val data = Intent()
            data.putExtra(EXTRA_RESULT_LAT, target.latitude)
            data.putExtra(EXTRA_RESULT_LNG, target.longitude)
            setResult(Activity.RESULT_OK, data)
            finish()
        } catch (t: Throwable) {
            Log.e("GraspLite", "confirmPick failed", t)
            finishWithCancel()
        }
    }

    private fun finishWithCancel() {
        setResult(Activity.RESULT_CANCELED)
        finish()
    }

    override fun onResume() {
        super.onResume()
        try { mapView?.onResume() } catch (_: Throwable) {}
    }

    override fun onPause() {
        super.onPause()
        try { mapView?.onPause() } catch (_: Throwable) {}
    }

    override fun onDestroy() {
        try { locClient?.stopLocation() } catch (_: Throwable) {}
        try { locClient?.onDestroy() } catch (_: Throwable) {}
        locClient = null
        super.onDestroy()
        try { mapView?.onDestroy() } catch (_: Throwable) {}
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        try { mapView?.onSaveInstanceState(outState) } catch (_: Throwable) {}
    }
}

/**
 * 自绘水滴形定位针：上部圆头 + 下部尖脚，尖脚端点精确落在控件最底部中心。
 * 配置为使用时把控件上移一半高度，尖脚就落在屏幕中心。
 */
class PinView(context: Context) : View(context) {
    private val headPaint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.parseColor("#E11D2E")
        style = android.graphics.Paint.Style.FILL
    }
    private val strokePaint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        style = android.graphics.Paint.Style.STROKE
        strokeWidth = 3f
    }
    private val dotPaint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        style = android.graphics.Paint.Style.FILL
    }
    private val shadowPaint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.parseColor("#33000000")
        style = android.graphics.Paint.Style.FILL
    }
    override fun onDraw(canvas: android.graphics.Canvas) {
        super.onDraw(canvas)
        val w = width.toFloat()
        val h = height.toFloat()
        val cx = w / 2f
        val headR = w * 0.40f
        val headCy = headR
        // 地面阴影（横向椭圆，位于尖脚底部）
        val shadowL = cx - headR * 0.9f
        val shadowT = h - headR * 0.50f
        canvas.drawOval(shadowL, shadowT, cx + headR * 0.9f, h, shadowPaint)
        // 滴形路径：圆头 + 两侧切线到尖脚
        val pth = android.graphics.Path()
        pth.moveTo(cx, h)
        val ang = Math.toRadians(38.0) // 切线与垂直方向夹角
        val tx1 = cx + headR * Math.cos(ang).toFloat()
        val ty1 = headCy + headR * Math.sin(ang).toFloat()
        val tx2 = cx - headR * Math.cos(ang).toFloat()
        val ty2 = headCy + headR * Math.sin(ang).toFloat()
        pth.lineTo(tx1, ty1)
        pth.addCircle(cx, headCy, headR, android.graphics.Path.Direction.CW)
        pth.lineTo(cx, h)
        pth.close()
        canvas.drawPath(pth, headPaint)
        canvas.drawPath(pth, strokePaint)
        // 圆心白点
        canvas.drawCircle(cx, headCy, headR * 0.30f, dotPaint)
    }
}

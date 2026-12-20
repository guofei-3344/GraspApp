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

/** \u5185\u7f6e\u5730\u56fe\u9009\u70b9\u9875\uff1a\u62d6\u52a8\u5730\u56fe\uff0c\u4e2d\u5fc3\u56fe\u9489\u6307\u5411\u7684\u4f4d\u7f6e\u5c31\u662f\u9009\u4e2d\u4f4d\u7f6e */
class MapPickActivity : Activity() {
    companion object {
        const val EXTRA_LAT = "lat"
        const val EXTRA_LNG = "lng"
        const val EXTRA_RESULT_LAT = "lat"
        const val EXTRA_RESULT_LNG = "lng"
        const val EXTRA_ADDR = "addr"
        // \u9ed8\u8ba4\u5750\u6807\uff1a\u961c\u9633\u5e02
        private const val DEFAULT_LAT = 32.8900
        private const val DEFAULT_LNG = 115.8199
        private const val REQ_LOC_PERM = 3001
    }

    private var mapView: MapView? = null
    private var aMap: AMap? = null
    private var searchEdit: EditText? = null
    private var searchBtn: Button? = null
    private var locating = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // \u9ad8\u5fb7 SDK 8.1.0+ \u5fc5\u987b\u5148\u58f0\u660e\u9690\u79c1\u5408\u89c4\uff0c\u5426\u5219 MapView \u767d\u5c4f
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
        val root = FrameLayout(this)
        val mv = MapView(this)
        mapView = mv
        mv.onCreate(savedInstanceState)
        root.addView(mv, FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))

        // \u9876\u90e8\u641c\u7d22\u6846：\u8f93\u5165\u6587\u5b57\u5730\u5740\u5b9a\u4f4d
        val topBar = LinearLayout(this)
        topBar.orientation = LinearLayout.HORIZONTAL
        topBar.setBackgroundColor(Color.parseColor("#F2FFFFFF"))
        topBar.setPadding(dp(10), dp(10), dp(10), dp(10))
        topBar.gravity = Gravity.CENTER_VERTICAL

        val et = EditText(this)
        searchEdit = et
        et.hint = "\u8f93\u5165\u5730\u5740\u6216\u5730\u540d\uff0c\u70b9\u641c\u7d22"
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
        sb.text = "\u641c\u7d22"
        sb.textSize = 14f
        sb.setBackgroundColor(Color.parseColor("#E11D2E"))
        sb.setTextColor(Color.WHITE)
        topBar.addView(sb, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(44)))

        val topLp = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT)
        topLp.gravity = Gravity.TOP
        topLp.topMargin = dp(48)
        root.addView(topBar, topLp)

        // \u4e2d\u5fc3\u56fe\u9489
        val pin = TextView(this)
        pin.text = "\uD83D\uDCCD"
        pin.textSize = 40f
        pin.gravity = Gravity.CENTER
        val pinLp = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT)
        pinLp.gravity = Gravity.CENTER
        pinLp.bottomMargin = dp(28)
        root.addView(pin, pinLp)

        // \u5e95\u90e8\u63d0\u793a + \u6309\u94ae
        val bottom = LinearLayout(this)
        bottom.orientation = LinearLayout.VERTICAL
        bottom.setBackgroundColor(Color.parseColor("#F2FFFFFF"))
        bottom.setPadding(dp(16), dp(14), dp(16), dp(16))

        val hint = TextView(this)
        hint.text = "\u62D6\u52A8\u5730\u56FE\uFF0C\u628A\u56FE\u9489\u5BF9\u51C6\u5BA2\u6237\u95E8\u53E3"
        hint.textSize = 15f
        hint.setTextColor(Color.parseColor("#333333"))
        hint.gravity = Gravity.CENTER
        bottom.addView(hint)
        val row = LinearLayout(this)
        row.orientation = LinearLayout.HORIZONTAL
        row.setPadding(0, dp(10), 0, 0)
        val cancelBtn = Button(this)
        cancelBtn.text = "\u53D6\u6D88"
        cancelBtn.setBackgroundColor(Color.parseColor("#EEEEEE"))
        cancelBtn.setTextColor(Color.parseColor("#666666"))
        row.addView(cancelBtn, LinearLayout.LayoutParams(0, dp(48), 1f))
        val spacer = View(this)
        row.addView(spacer, LinearLayout.LayoutParams(dp(12), dp(48)))
        val okBtn = Button(this)
        okBtn.text = "\u786E\u8BA4"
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
        if (!lat.isNaN() && !lng.isNaN()) {
            moveMap(lat, lng)
        } else {
            // \u672a\u4f20\u5165\u5750\u6807\uff1a\u5148\u7528\u5b9e\u65f6\u5b9a\u4f4d\uff0c\u5931\u8d25\u7528\u961c\u9633\u9ed8\u8ba4\u5750\u6807
            moveMap(DEFAULT_LAT, DEFAULT_LNG)
            val initAddr = intent.getStringExtra(EXTRA_ADDR)?.trim() ?: ""
            if (initAddr.isNotEmpty()) {
                searchEdit?.setText(initAddr)
                doSearch()
            } else {
                startRealtimeLocation()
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

    /** \u5b9e\u65f6\u5b9a\u4f4d\uff08Android \u7cfb\u7edf LocationManager\uff09\uff0c\u4e0a\u79fb\u5730\u56fe\u5230\u5f53\u524d\u4f4d\u7f6e */
    private fun startRealtimeLocation() {
        if (locating) return
        val fine = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        val coarse = checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        if (!fine && !coarse) {
            // \u52a8\u6001\u7533\u8bf7\u5b9a\u4f4d\u6743\u9650
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                requestPermissions(arrayOf(
                    Manifest.permission.ACCESS_FINE_LOCATION,
                    Manifest.permission.ACCESS_COARSE_LOCATION), REQ_LOC_PERM)
            }
            return
        }
        locating = true
        try {
            val lm = getSystemService(Context.LOCATION_SERVICE) as LocationManager
            val enabled = lm.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
            if (!enabled) {
                locating = false
                return
            }
            // \u5148\u8bfb\u6700\u540e\u5df2\u77e5\u4f4d\u7f6e\uff0c\u6709\u5c31\u5148\u8df3\u8fc7\u53bb
            var best: Location? = null
            for (p in listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)) {
                try {
                    val loc = lm.getLastKnownLocation(p)
                    if (loc != null && (best == null || loc.accuracy < best!!.accuracy)) best = loc
                } catch (_: Throwable) {}
            }
            if (best != null) {
                moveMap(best!!.latitude, best!!.longitude)
            }
            // \u518d\u8bf7\u6c42\u4e00\u4e2a\u65b0\u4f4d\u7f6e\uff0c\u6709\u66f4\u65b0\u5c31\u8ddf\u7740\u8dd1
            val listener = object : LocationListener {
                override fun onLocationChanged(location: Location) {
                    moveMap(location.latitude, location.longitude)
                    stopLocation(lm, this)
                }
                override fun onStatusChanged(provider: String, status: Int, extras: Bundle?) {}
                override fun onProviderEnabled(provider: String) {}
                override fun onProviderDisabled(provider: String) {}
            }
            try {
                val provider = if (fine && lm.isProviderEnabled(LocationManager.GPS_PROVIDER))
                    LocationManager.GPS_PROVIDER else LocationManager.NETWORK_PROVIDER
                lm.requestLocationUpdates(provider, 2000L, 5f, listener, Looper.getMainLooper())
                // 8\u79d2\u540e\u6ca1\u4f4d\u7f6e\u5c31\u505c\u6b62
                window.decorView.postDelayed({
                    try { lm.removeUpdates(listener) } catch (_: Throwable) {}
                    locating = false
                }, 8000L)
            } catch (t: Throwable) {
                Log.e("GraspLite", "requestLocationUpdates failed", t)
                locating = false
            }
        } catch (t: Throwable) {
            Log.e("GraspLite", "startRealtimeLocation failed", t)
            locating = false
        }
    }

    private fun stopLocation(lm: LocationManager, listener: LocationListener) {
        try { lm.removeUpdates(listener) } catch (_: Throwable) {}
        locating = false
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_LOC_PERM) {
            if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                startRealtimeLocation()
            }
            // \u62d2\u7edd\u4e5f\u6ca1\u5173\u7cfb\uff0c\u4fdd\u6301\u961c\u9633\u9ed8\u8ba4\u5750\u6807
        }
    }

    /** \u8f93\u5165\u6587\u5b57\u5730\u5740 \u2192 \u5730\u56fe\u5b9a\u4f4d\u5230\u8be5\u5730\u5740 */
    private fun doSearch() {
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
                    // \u5730\u533a\u540d\u5730\u5740\u641c\u4e0d\u5230\uff1a\u9000\u4e00\u6b65\u6309 POI \u5173\u952e\u8bcd\u641c
                    poiSearchFallback(text)
                }
            })
            val query = GeocodeQuery(text, "")
            geocodeSearch.getFromLocationNameAsyn(query)
        } catch (t: Throwable) {
            Log.e("GraspLite", "doSearch failed", t)
            poiSearchFallback(text)
        }
    }

    private fun poiSearchFallback(text: String) {
        try {
            val poiSearch = PoiSearch(this, PoiSearch.Query(text, "", ""))
            poiSearch.setOnPoiSearchListener(object : PoiSearch.OnPoiSearchListener {
                override fun onPoiSearched(result: PoiResult?, rCode: Int) {
                    if (rCode == AMapException.CODE_AMAP_SUCCESS && result != null) {
                        val items = result.pois
                        if (items != null && items.isNotEmpty()) {
                            val ll = items[0].latLonPoint
                            if (ll != null) moveMap(ll.latitude, ll.longitude)
                        }
                    }
                }
                override fun onPoiItemSearched(poiItem: com.amap.api.services.core.PoiItem?, rCode: Int) {}
            })
            poiSearch.searchPOIAsyn()
        } catch (t: Throwable) {
            Log.e("GraspLite", "poiSearchFallback failed", t)
        }
    }

    private fun confirmPick() {
        try {
            val target = aMap?.cameraPosition?.target
            if (target == null) {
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
        super.onDestroy()
        try { mapView?.onDestroy() } catch (_: Throwable) {}
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        try { mapView?.onSaveInstanceState(outState) } catch (_: Throwable) {}
    }
}

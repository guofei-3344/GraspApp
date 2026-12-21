# -*- coding: utf-8 -*-
import io, sys

P = "android/app/src/main/kotlin/com/grasp/lite/MapPickActivity.kt"
src = io.open(P, encoding="utf-8").read()

# ---------- 1) 字段：新增定位累积状态 ----------
old = """    private var locating = false
    private var locClient: AMapLocationClient? = null
    private var hasInitCoord = false
    private var selfMode = false
"""
new = """    private var locating = false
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
"""
assert src.count(old) == 1, "field block not found"
src = src.replace(old, new)

# ---------- 2) 图钉：emoji -> 自绘水滴形尖脚图钉 ----------
old = """        // \\u4e2d\\u5fc3\\u56fe\\u9489
        val pin = TextView(this)
        pin.text = "\\uD83D\\uDCCD"
        pin.textSize = 40f
        pin.gravity = Gravity.CENTER
        val pinLp = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.WRAP_CONTENT, FrameLayout.LayoutParams.WRAP_CONTENT)
        pinLp.gravity = Gravity.CENTER
        pinLp.bottomMargin = dp(28)
        root.addView(pin, pinLp)
"""
new = """        // \\u4e2d\\u5fc3\\u56fe\\u9489\\uff1a\\u81ea\\u7ed8\\u6c34\\u6ef4\\u5f62\\uff0c\\u5c16\\u811a\\u7cbe\\u786e\\u843d\\u5728\\u5c4f\\u5e55\\u4e2d\\u5fc3
        val pinSize = dp(44)
        val pin = PinView(this)
        val pinLp = FrameLayout.LayoutParams(pinSize, (pinSize * 1.45f).toInt())
        pinLp.gravity = Gravity.CENTER
        // \\u56fe\\u9489\\u9ad8 = pinSize*1.45\\uff0c\\u5c16\\u811a\\u5728\\u6700\\u5e95\\u90e8\\uff1a
        // \\u8ba9\\u5c16\\u811a\\u7aef\\u70b9\\u4e0e\\u5c4f\\u5e55\\u4e2d\\u5fc3\\u91cd\\u5408 -> \\u4e0a\\u79fb\\u9ad8\\u5ea6\\u7684\\u4e00\\u534a
        pinLp.bottomMargin = 0
        pinLp.topMargin = 0
        pin.tag = "pin"
        root.addView(pin, pinLp)
        // \\u5c06\\u56fe\\u9489\\u6574\\u4f53\\u5411\\u4e0a\\u79fb\\u534a\\u4e2a\\u9ad8\\u5ea6\\uff0c\\u4f7f\\u5c16\\u811a\\u7aef\\u70b9\\u843d\\u5728\\u5c4f\\u5e55\\u4e2d\\u5fc3
        root.post {
            val lp = pin.layoutParams as FrameLayout.LayoutParams
            lp.topMargin = -lp.height / 2
            pin.layoutParams = lp
        }
"""
assert src.count(old) == 1, "pin block not found"
src = src.replace(old, new)

# ---------- 3) 精度文字：加到 hint 下方 ----------
old = """        bottom.addView(hint)
"""
new = """        bottom.addView(hint)
        val accTv = TextView(this)
        accTv.text = ""
        accTv.textSize = 12f
        accTv.setTextColor(Color.parseColor("#888888"))
        accTv.gravity = Gravity.CENTER
        accTv.setPadding(0, dp(4), 0, 0)
        accTextView = accTv
        bottom.addView(accTv)
"""
assert src.count(old) == 1, "hint block not found"
src = src.replace(old, new)

io.open(P, "w", encoding="utf-8").write(src)
print("patch part 1 ok")

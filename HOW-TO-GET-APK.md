# 如何拿到正式版 APK（GraspApp / 逸辰商贸 · 管家婆 Lite）

## 当前状态（已确认）
- 版本：**1.2.3**（versionCode 7），正式版 release 包，**已安装到手机并验证可以正常启动、界面正常渲染**。
- 包大小约 **23.8 MB**，内含 `lib/arm64-v8a/libapp.so`（AOT 快照），无 `kernel_blob.bin`。

## 方式一：GitHub Actions 自动编译（推荐）
1. 打开仓库的 **Actions** 页，选 `Build APK` → `Run workflow`。
   - 推送到 `main` / `master` 或打 `v*` 标签也会自动触发。
2. 等约 3~8 分钟，任务变绿后点进这次运行，页面底部 **Artifacts** 里下载 `grasp-lite-apk`。
3. 解压得到 `grasp-lite-release.apk`，传到手机安装（覆盖安装，**不会清除原有数据**）。

## 方式二：本地编译（Linux x86_64 机器 / CI）
```bash
flutter pub get
flutter build apk --release --no-tree-shake-icons
# 产物：build/app/outputs/flutter-apk/app-release.apk
```

## 方式三：直接装现成的包
手机里已装的就是本次构建出来的 v1.2.3 正式版；构建产物在
`build/app/outputs/flutter-apk/app-release.apk`（仓库里不入库，需要时重编或从 Actions 下载）。

## 版本号在哪里改
改 `pubspec.yaml` 里的 `version: 1.2.3+7`（前半是 versionName，加号后是 versionCode），
Android 侧会自动跟随，不需要改 `build.gradle`。

## 备注
- 构建用 Flutter 3.29.3 / JDK 17 / Gradle 8.7，minSdk 23。
- 覆盖安装不会丢数据；卸载重装会清空本机数据，请不要随意卸载。

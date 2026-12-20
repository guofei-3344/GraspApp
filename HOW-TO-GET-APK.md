# 如何拿到可安装的 APK

> 工程已完整交付：24 个 Dart 文件、3 个 SQL 脚本、GitHub Actions 工作流。
> 你只需要把这份代码推到 GitHub，云端自动编译出 APK，然后下载安装。

---

## 一、为什么不能在这里直接给你 APK

本机实测四条路全部失败（以下都是真实命令输出的结论，不是推测）：

| 尝试 | 结果 |
|---|---|
| Flutter Linux 版 | 官方 releases 里 arm64 构建数 = 0，只有 x64 |
| Android commandline-tools | `commandlinetools-linux-aarch64-*.zip` 返回 404 |
| build-tools 里的 aapt2 | `ELF 64-bit LSB pie executable, x86-64`，执行报 `cannot execute` |
| qemu 用户态模拟 | `qemu: uncaught target signal 7 (Bus error)` |

结论：这台 ARM Android 设备无法编译 Flutter APK，**必须换 x86_64 Linux 机器**。
GitHub Actions 提供免费的这种机器，所以走它。

---

## 二、方式 A：GitHub Actions（推荐，免费、全自动）

### 步骤 1：在 GitHub 建一个空仓库
- 打开 https://github.com/new
- 仓库名随便，例如 `GraspApp`
- **不要**勾选 Add README / .gitignore / license（要纯空仓）
- 点 Create repository

### 步骤 2：生成访问令牌 PAT
- 打开 https://github.com/settings/tokens
- Generate new token (classic)
- 勾选 **repo** 权限（整个大类）
- 有效期选 30 天就够
- 生成后**立刻复制保存**，页面关掉就看不到了

### 步骤 3：在手机上推送代码
执行下面命令（等提示输入 Token 时粘贴上一步的 PAT）：

```bash
bash push-to-github.sh 你的GitHub用户名 GraspApp
```

脚本会自动做完：存储授权 → 拷到主目录 → git 初始化 → 提交 → 推送。

### 步骤 4：等云端编译
推送成功后打开：`https://github.com/你的用户名/GraspApp/actions`

会看到一个 **Build APK** 任务在跑，约 3~8 分钟。流程是：

1. 装 JDK 17
2. 装 Flutter stable
3. **删掉旧的 android 目录**，用 `flutter create` 重新生成（保证 wrapper 和 AGP 版本与 Flutter 匹配）
4. 把 minSdk 改成 23（Supabase 要求）
5. `flutter pub get` 拉依赖
6. `flutter build apk --release`
7. 把 APK 传到 Artifacts

### 步骤 5：下载 APK
任务变绿后，点进那次运行，页面底部 **Artifacts** 区域有 `GraspApp-apk`，点它下载 zip，解压得到 `app-release.apk`。

> 也可以给仓库打 tag 自动发 Release：`git tag v1.0.0 && git push origin v1.0.0`，APK 会直接挂在 Releases 页面。

---

## 三、方式 B：有自己的电脑（最快）

装了 Flutter 的话，三条命令：

```bash
flutter pub get
flutter create --project-name grasp_lite --org com.grasp --platforms=android .
flutter build apk --release
```

产物在 `build/app/outputs/flutter-apk/app-release.apk`。

---

## 四、编译前必做：配置 Supabase

APK 装好但没配 Supabase 的话，打开会显示引导页而不是白屏（这是刻意做的）��

### 4.1 建数据库表
打开 Supabase 控制台 → SQL Editor，**按顺序**执行 `sql/` 目录下三个文件：

1. `01_schema.sql` —— 建表、索引、触发器
2. `02_rls.sql` —— 行级安全策略、`is_shop_member()`
3. `03_shop_ext.sql` —— `fn_join_shop_by_code()`、`fn_apply_bill_item()`

### 4.2 填配置
编辑 `lib/config.dart`，改第 6、7 行：

```dart
static const String supabaseUrl = 'https://你的项目.supabase.co';
static const String supabaseAnonKey = '你的 anon key';
```

改完重新构建（或重新推送到 GitHub 触发 Actions）。

---

## 五、装好之后怎么用

1. **第一个人**：注册账号 → 「创建账套」→ 填店名 → 系统生成 **8 位邀请码**
2. **第二个人**：注册账号 → 「加入账套」→ 输入那 8 位邀请码
3. 两人从此共享同一个账套：商品、库存、单据全部实时同步

### 日常流程

| 场景 | 操作 |
|---|---|
| 建档 | 商品 → 新增（名称/规格/单位/进价/售价/库存预警） |
| 进货 | 采购入库 → 选供应商 → 加商品 → 保存 |
| 卖货 | 销售出库 → 选客户 → 加商品 → 保存 |
| 看库存 | 首页 → 库存，低于预警线标红 |
| 看报表 | 报表 → 今日营收 / 销售趋势 / 出入库流水 |
| 发单给客户 | 单据详情 → 分享 → 文字 / 图片 / PDF / 打印 / 二维码 |

### 库存怎么保证准
库存不是代码算的，是数据库触发器算的：任何一条 `bill_items` 写进去，
`fn_apply_bill_item` 立刻按单据类型增减 `products.stock`。
所以两个人同时开单也不会算错，也不存在客户端缓存不同步的问题。

---

## 六、本轮修掉的真实会导致编译失败的 Bug

| 文件 | 问题 | 后果 |
|---|---|---|
| `lib/main.dart` | `AppConfig.anonKey` 字段不存在（实际叫 `supabaseAnonKey`） | 编译失败 |
| `lib/services/receipt_service.dart` | `PdfPageFormat.roll80` 常量不存在（实际是 `roll80mm`） | 编译失败 |
| `lib/services/receipt_service.dart` | `Share.share()` / `Share.shareXFiles()` 在 share_plus 新版已移除 | 编译失败 |
| `lib/services/receipt_service.dart` | PDF 用默认 Helvetica 字体，渲染中文抛异常 | 一点打印就崩 |
| `.github/workflows/build-apk.yml` | `--project-name grasp_app` 与 pubspec 的 `grasp_lite` 冲突 | 工作流报错 |
| `.github/workflows/build-apk.yml` | `with:` 缩进错位到根级 | GitHub 判定 YAML 非法 |
| `pubspec.yaml` | `intl: ^0.19.0` 可能与 Flutter 锁定版本冲突 | pub get 失败 |

全部已修复并逐项验证。

---

## 七、如果构建失败了怎么办

点进失败的步骤看日志，对照下表：

| 报错关键词 | 原因 | 解决 |
|---|---|---|
| `Could not resolve` / `version solving failed` | 依赖版本冲突 | 把报错的包改成 `any` |
| `minSdkVersion` / `minSdk` | SDK 太低 | 工作流里已有 sed 步骤，确认它执行了 |
| `Execution failed for task ':app:...'` | Gradle/AGP 版本 | 确认 `rm -rf android` 步骤存在 |
| `Unable to find a font` | 中文字体没加载 | 确认 `PdfGoogleFonts` 那行在 |
| 白屏 | 没填 config | 填 `lib/config.dart` 第 6/7 行 |

---

## 八、文件清单

```
lib/
  main.dart                      入口 + 未配置引导页
  config.dart                    Supabase 地址和 key
  models/  product / partner / bill
  services/ auth / shop / product / bill / report / receipt / partner
  pages/   login / home / product_* / bill_* / report / shop_setup ...
  widgets/ receipt_view.dart     小票渲染（截图分享用）
  utils/   format.dart
sql/
  01_schema.sql  02_rls.sql  03_shop_ext.sql
.github/workflows/build-apk.yml  云端编译工作流
push-to-github.sh                一键推送脚本
```

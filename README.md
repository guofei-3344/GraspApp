# 管家婆 Lite

双人协同进销存 App（Flutter + Supabase）。两个用户通过 8 位邀请码共享同一账套。

## 一、准备工作

### 1. 建 Supabase 项目
登录 https://supabase.com 新建项目，记下 **Project URL** 和 **anon public key**（Settings → API）。

### 2. 执行数据库脚本
进入 Supabase 控制台 → SQL Editor，**按顺序**新建查询并执行：

1. `sql/01_schema.sql` —— 表结构、库存触发器、单号唯一索引
2. `sql/02_rls.sql` —— 行级安全策略、`is_shop_member()`
3. `sql/03_shop_ext.sql` —— 店铺扩展、`fn_join_shop_by_code()`

### 3. 填写配置
编辑 `lib/config.dart`，替换两个占位值：

```dart
static const supabaseUrl = 'https://xxxx.supabase.co';
static const supabaseAnonKey = 'eyJhbGciOi...';
```

## 二、编译运行

工程已包含 `lib/`、`sql/`、`test/`、`android/`、`ios/Runner/Info.plist`、`pubspec.yaml`。
但 Flutter 的 **Gradle wrapper（gradlew / gradle-wrapper.jar）** 以及 iOS 的
`project.pbxproj` 属于二进制/机器生成文件，无法手写，需要 Flutter 自动补齐。

```bash
cd GraspApp

# 补全平台骨架（幂等，不会覆盖已有 lib/ 与 android/ 自定义内容）
flutter create .

# 安装依赖
flutter pub get

# 运行（连接手机或启动模拟器）
flutter run
```

> `flutter create .` 会自动写入 `android/gradlew`、`gradle-wrapper.jar`、
> `ios/Runner.xcodeproj` 等生成物，并保留你已有的 `lib/`、`pubspec.yaml`、
> `AndroidManifest.xml` 与 `build.gradle`。

## 三、首次使用

1. 注册账号 A → 选择「创建账套」→ 系统生成 8 位邀请码
2. 注册账号 B → 选择「加入账套」→ 输入该邀请码
3. 两人此后看到同一份商品、单据与库存

## 四、功能

- 商品档案（条码、规格、单位、进价售价、库存预警）
- 采购入库 / 销售出库（自动增减库存，由数据库触发器保证一致性）
- 实时库存列表、低库存高亮
- 报表：今日概览、7/30 天销售趋势、滞销与热销排行
- 单据分享：文字、图片长图、PDF、系统打印、二维码

## 五、单号规则

`XS`（销售）/ `PU`（采购）+ `yyyyMMdd` + 3 位流水，例如 `XS20261208001`。
流水取当日最大号 +1；并发插入若撞号（数据库 23505），客户端自动重试最多 5 次。

## 六、项目结构

```
lib/
  config.dart            环境配置
  main.dart              入口与路由
  models/                bill / partner / product
  services/              auth / shop / product / partner / bill / report / receipt
  pages/                 login setup home product_* bill_* stock report settings
  widgets/receipt_view.dart
  utils/format.dart      金额、数量、日期格式化
sql/                     01_schema / 02_rls / 03_shop_ext
```

# EPIC 喜加一（EpicWrist）

基于 HarmonyOS NEXT（ArkTS）开发的手机应用，用于查看与领取 EPIC 商店每周免费游戏（喜加一），并沉淀一份"历年送过哪些游戏"的历史记录。

当前版本：**1.0.3**（versionCode `1000003`），包名 `com.example.epicwrist`。

## 功能

- **每周免费列表**：抓取 EPIC 官方接口，按"现在免费 / 即将免费"分区展示；卡片带实时倒计时（约每分钟刷新，24 小时内到期高亮警示）；内置解析诊断日志，接口字段变化时可在运行日志里看到被过滤条目的类型分布。
- **手机限免**：从第三方全量名单中筛出 `platform=android` 且处于免费窗口内的手机周免，与 PC 周免一并展示。
- **领取**：
  - 跳转领取：点击卡片用系统浏览器打开官方领取页；
  - 自动领取：应用内登录 EPIC 后，点悬浮按钮批量代领（成功后标记"已领取"）；
  - 失败任务本地留存，首页显示"待补领 N 款 · 一键重试"，全部领完推送系统通知（未开通知则静默）；设置可开启"隐藏已领取"。
- **账号同步**：在"历史"页点"同步已拥有"，用内置网页会话读取账号"交易 → 购买"记录，历史与列表中属于该账号的条目会显示"已领取"；中途停止/返回会保存已抓取到的数据（与本地名单增量合并，不覆盖旧记录）。
- **后台提醒**（复用同一个后台周期任务）：
  - 新免费提醒：检测到新免费游戏推送通知；
  - 临期提醒：免费将在 24 小时内结束且仍未领取时提醒（同一期不重复）；
  - 每周四更新提醒：按"EPIC 免费周"（周四起算）期次去重，每期只提醒一次。
- **加入日历**：把"即将免费"的开领时刻写为系统日历定时日程，到点提醒。
- **历史记录**：
  - 展示本应用检测到的每期免费，并合并第三方历史源补全自 2018 年起历年全量记录；按月分组、滑动加载更多；
  - 支持按游戏名搜索、按"全部 / 已领取 / 未领取"与年份筛选；
  - 页头统计已领取期数与累计省下金额（解析接口原价并随本地历史持久化）。
- **历史封面**：第三方历史源不带封面，应用会优先从行内 Steam 链接解析 appid 取 CDN 封面；仍有缺图时按标题到 Steam 商店搜索补图（EPIC 内容接口兜底），结果持久缓存；封面加载失败回退为首字母占位块。
- **鸿蒙桌面服务卡片**：支持 `1*2`（横条）、`2*2`、`2*4`、`4*4` 四种尺寸，展示本周免费、截止时间、入库状态与下期预告；点卡片打开应用、点"刷新"联网更新；App 拉到新数据或领取状态变化时自动推送同步，系统每天 09:30 定时刷新。
- **智感握持**：开启后，"开始自动领取"按钮跟随左右手握持自动落到右下/左下角。
- **外观与沉浸光感**：深色 / 浅色 / 跟随系统三态切换；底部悬浮 TabBar、悬浮领取按钮使用系统沉浸材质，支持柔和 / 标准 / 增强三档光效强度。
- **运行日志**：设置页可查看、复制、清空应用运行日志，便于排查接口、提醒与自动领取问题。

## 界面

| 页面 / Tab | 内容 |
| --- | --- |
| 游戏 | 现在免费 / 即将免费卡片（含倒计时），右上角手动刷新，待补领一键重试条，自动领取模式下的悬浮领取按钮 |
| 历史 | 页头已领取统计、搜索框与状态/年份筛选，按月分组的历史列表，滑到底部加载更多；右上角"同步已拥有" |
| 设置 | 外观模式、沉浸光效强度、新免费提醒、每周四更新提醒、隐藏已领取、加入日历、领取方式、智感握持、运行日志入口 |
| 领取会话页（Claim） | 内置 WebView：EPIC 登录 / 批量自动领取 / 同步已拥有 |
| 运行日志（Logs） | 查看、复制、清空持久化日志 |
| 桌面服务卡片（Widget） | `1*2` 横条卡：主标题 + 首款游戏状态 + 刷新；`2*2` 小卡：概况 + 首款游戏；`2*4` / `4*4` 大卡：最多 3 款免费 + 下期预告 |

## 数据来源

- **每周免费**：EPIC 商店官方 storefront 接口（当前与即将档期，含原价）。解析规则位于 `common/FreeParse.ets`，兼容 `BASE_GAME / EDITION / BUNDLE` 以及 `offerType=OTHERS` 且 `categories` 含 `games` 的条目（冬促神秘游戏等）。
- **历年历史 / 手机限免**：第三方开源数据源 [josephmate/EpicFreeGamesList](https://github.com/josephmate/EpicFreeGamesList)（每周四自动更新），覆盖 2018-12 起每一期。
- **历史封面**：Steam CDN（`cdn.cloudflare.steamstatic.com`）横版 header 图；解析失败的条目运行时按标题走 Steam 商店搜索接口补图。
- 本地数据（已领取/已拥有名单、待补领任务、历史、封面缓存、设置、提醒去重记录、卡片实例登记、运行日志）均存于 preferences。

## 工程结构

```
entry/src/main/ets
├── common/
│   ├── FreeParse.ets      # 纯解析/纯函数：列表与原价解析、筛选、倒计时、临期与每周期次（不依赖 @kit，可本地单测）
│   ├── EpicFree.ets       # 接口抓取、偏好读写、通知/日历/提醒开关等（再导出 FreeParse）
│   ├── FreeHistory.ets    # 本地历史、第三方历史合并、封面解析与补图缓存、手机限免、价格持久化
│   ├── WidgetData.ets     # 桌面卡片数据构造、卡片实例登记与批量推送
│   ├── Http.ets           # 统一 HTTP GET：连接/读取超时、整体看门狗、非 200 错误归一
│   ├── Store.ets          # preferences 单例缓存（getStore / getStoreSync）
│   ├── Log.ets            # 运行日志：内存缓存 + 延迟批量写盘
│   └── Theme.ets          # 深浅色主题色板与系统栏绘制
├── entryability/          # 入口 Ability（沉浸式、主题同步）
├── entrybackupability/    # 备份能力
├── pages/
│   ├── Index.ets          # 主页面：游戏 / 历史 / 设置 三 Tab
│   ├── Claim.ets          # 领取会话页：网页登录、批量自动领取（含待补领）、同步已拥有（增量保存）
│   └── Logs.ets           # 运行日志查看页
├── widget/pages/
│   ├── WidgetCard.ets     # 桌面卡片页：2*2 / 2*4 / 4*4
│   └── WidgetCard1x2.ets  # 桌面卡片页：1*2 横条
├── widgetability/         # EntryFormAbility：卡片提供方（添加/定时刷新/点刷新/移除）
└── workability/           # 后台周期任务：新免费检测、24h 临期提醒、每周更新提醒

entry/src/main/resources/base/profile/form_config.json  # 卡片声明（尺寸与刷新策略）
entry/hvigorfile.ts       # 打包前保障卡片产物（widgets.abc）的 hvigor 插件
entry/src/test/           # 本地单元测试（Hypium）：FreeParse.test.ets 等
```

## 构建

使用 DevEco Studio（HarmonyOS NEXT SDK，targetSdkVersion 26.0.0）。命令行构建：

```powershell
$env:DEVECO_SDK_HOME='C:\Program Files\Huawei\DevEco Studio\sdk'
$env:Path='C:\Program Files\Huawei\DevEco Studio\jbr\bin;' + $env:Path
& 'C:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.bat' assembleHap --mode module -p product=default --no-daemon
```

产物位于 `entry/build/default/outputs/default/`（带签名时为 `entry-default-signed.hap`）。

**关于桌面卡片产物**：卡片页面编译为独立的 `ets/widgets.abc`，缺失时桌面卡片会整块空白。`entry/hvigorfile.ts` 中的自定义插件会在打包前保障该产物（有备份可补回热重载增量构建丢失的卡片产物）；如修改了卡片页面或 `WidgetData.ets`，请执行一次全量构建（Clean Project / Rebuild Project）确保卡片改动生效。

### 签名说明

仓库中的 `build-profile.json5` 不包含签名配置（`signingConfigs: []`），用 DevEco Studio 打开项目后：

1. `File → Project Structure → Project → Signing Configs`，勾选 **Automatically generate signature**（需登录华为账号）；
2. 自动签名会在本机 `~/.ohos/config/` 生成证书并写入本机 `build-profile.json5`。

本机已启用 `git update-index --skip-worktree build-profile.json5`，让自动签名写入的本地修改不被 Git 跟踪；如需取消：`git update-index --no-skip-worktree build-profile.json5`。**请勿把真实签名配置和密码提交到仓库。**

## 测试

本地单元测试（解析、原价/格式化、筛选、倒计时、临期/每周期次等纯函数用例，无需设备）：

```powershell
& 'C:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.bat' --mode module -p module=entry@default -p product=default test --no-daemon
```

测试代码位于 `entry/src/test/FreeParse.test.ets`，修改 `FreeParse.ets` 的解析规则或纯函数后请同步补充用例。

## 权限

- `ohos.permission.INTERNET`：拉取免费列表、历史、封面与卡片刷新。
- `ohos.permission.DETECT_GESTURE`：智感握持感知左右手。
- `ohos.permission.PUBLISH_AGENT_REMINDER`：清理/兼容旧版本系统提醒（当前每周提醒已改走后台周期任务 + 普通通知）。
- `ohos.permission.WRITE_CALENDAR` / `READ_CALENDAR`：把免费档期写入系统日历（首次开启时向用户申请）。

> 提醒相关开关首次开启时会通过系统弹窗申请通知权限。

## 版本记录

- **1.0.3**：历史页新增搜索与按领取状态/年份筛选；游戏卡片新增实时倒计时；新增免费 24 小时内结束临期提醒与每周四更新提醒（改走后台周期任务）；自动领取失败任务留存"待补领"一键重试、完成通知与"隐藏已领取"开关；历史页新增已领取期数/省下金额统计；新增鸿蒙桌面服务卡片（1*2 / 2*2 / 2*4 / 4*4）；同步已拥有记录中途停止时保存已抓取数据；修复历史列表底部留白与通知权限相关问题；增加卡片产物打包保障插件。
- **1.0.2**：新增解析诊断日志与解析单元测试；清理废弃 API；历史与日志列表改用 `List + LazyForEach`；统一 HTTP 与 preferences 访问层，日志改为批量写盘；README 与工程清理。
- **1.0.1**：修复 EPIC 接口冬促神秘游戏 `offerType=OTHERS` 导致免费列表为空；补齐领取页 `productSlug` / `urlSlug` 回退。
- **1.0.0**：首个版本。

## 免责声明

本项目仅用于学习交流，非官方产品。自动领取依赖网页自动化，请勿滥用；EPIC 账号与游戏均归 EPIC Games 所有。第三方历史数据版权归原数据源作者。

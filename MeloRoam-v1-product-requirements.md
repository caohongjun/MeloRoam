# MeloRoam v1.0 商业化改版需求（Cursor 实施版）

- 文档版本：1.0
- 基准仓库：https://github.com/caohongjun/MeloRoam
- 目标平台：iPhone / iOS
- 首发语言：日语、英语
- 首发重点市场：日本，兼顾英语市场
- 商业模式：免费下载 + 单一非消耗型内购（Pro 永久解锁）
- 实施性质：基于现有 SwiftUI 项目增量改造，不从零重写。

## 0. 给 Cursor 的执行指令

本文件为产品改版需求及验收依据。请先检查当前分支、工作区变更、项目结构和现有实现，再按第 12 节顺序逐阶段修改、编译和测试。不要只给方案或伪代码；在环境支持的范围内实际完成实现。

执行约束：

1. 保留现有 SwiftUI、AVFoundation、Core 模块及本地存储架构。优先复用现有视图、数据模型、播放状态和导入逻辑；不为视觉改版替换播放器引擎。
2. 不删除用户音乐、收藏、播放列表、关联文件夹或本地历史数据，不改变原有数据的可访问性。必要的数据迁移必须向后兼容且可重复执行。
3. 严格执行 P0 范围。P1/P2 为后续需求，不应在首版擅自实现或展示尚不存在的功能。
4. 首版无账户、无自建服务端、无广告、无第三方统计 SDK、无音乐下载服务、无订阅。
5. 新增文件遵循项目现有目录、命名与编码规范。先检查 `Scripts/GenerateXcodeProject.swift` 如何收集源码、资源及生成项目；涉及工程配置时同步更新生成脚本，避免重新生成后丢失改动。
6. 不覆盖已有未提交变更；不擅自提交、推送、发布、修改真实签名或配置生产密钥。
7. 每个阶段完成后执行可用的测试和构建；无法运行的测试明确记录为未验证，不得以模拟或静态检查冒充真机验证。
8. 如果当前分支与本文件引用的文件或方法名称不同，以实际代码为准，保持产品行为一致。发现明确的兼容性、数据安全或审核阻塞时，记录原因并优先处理，不自行改变核心产品规则。

## 1. 产品定义

### 1.1 核心定位

极简、高颜值、无广告、无订阅的私人音乐收藏播放器。

英文定位：A beautiful, minimal player for your own music collection.

日文定位：自分の音楽コレクションを楽しむ、シンプルで美しい音楽プレーヤー。

核心价值：

- 用户拥有自己的音乐文件，而不是依赖流媒体曲库。
- 导入一次，即可方便地管理、收藏和离线收听。
- 无账户、无广告、无订阅，音乐文件保留在用户设备或用户自行关联的文件位置。
- 通过精致的专辑封面、播放动效和个性化播放器样式，提供区别于传统工具播放器的审美体验。
- 一次付费，永久解锁当前 Pro 权益，不按月收费。

目标用户：拥有 MP3、FLAC、ALAC 等本地音乐文件、CD 抓轨收藏、个人音频收藏的 iPhone 用户。首发不试图替代 Spotify、Apple Music 等提供曲库的流媒体服务。

### 1.2 产品范围与优先级

| 模块 | P0 首发 | P1 后续 | P2 暂缓 |
|---|---|---|---|
| 播放能力 | 保留现有播放、后台、锁屏、队列、歌词 | 稳定性与细节提升 | 高级 EQ、DSP、更多格式 |
| 音乐库 | 首页重构、最近播放、导入优化、额度控制 | 更多筛选、收藏展示 | 跨设备同步 |
| 播放器视觉 | Classic + Vinyl 两种样式 | CD、Cassette | 更多复杂主题 |
| 外观 | 系统/浅色/深色；基础封面取色；至少 2 个 Pro 专属配色 | 更多配色、专辑及歌词细节 | 自定义主题编辑器 |
| 商业化 | StoreKit 2 非消耗型购买、恢复购买、权限与付费墙 | 基于实际数据优化额度、价格 | 多档会员、订阅（不计划） |
| 本地化 | 英语、日语完整覆盖 | 根据反馈完善术语 | 更多语言 |
| Widget | 不开发、不展示宣传占位 | — | 基础与 Pro Widget |
| 在线艺人资料 | 移除 | 暂不恢复 | 另行评估授权 |
| 平台 | iPhone | 评估 iPad | Android、macOS |

## 2. 基线能力与改造原则

当前仓库 README、工程与部分源码显示已有：本地音频导入、专辑/艺术家/歌曲分类、搜索、播放列表、收藏、歌词解析、队列、封面取色、锁屏控制、后台播放、关联文件夹与重复歌曲管理。

这些能力在改版过程中全部保留（在线艺术家查询及超出免费权限的新增操作除外）。不得为实现 Pro 权限而禁用基本播放或文件管理能力。

首发前应实测 MP3、AAC/M4A、ALAC、FLAC、WAV、AIFF 的现有兼容性，以实际系统支持的编码为准，不承诺所有变体、DSD 或未验证的 Hi-Res 输出规格。

## 3. 商业化与权限设计（P0）

### 3.1 权益表

| 功能 | Free | Pro |
|---|---|---|
| 音乐库歌曲数量 | 最多 100 首 | 不设产品额度上限，仍受设备空间等条件约束 |
| 自定义播放列表 | 最多 3 个 | 不设产品额度上限 |
| 关联音乐文件夹 | 最多 1 个 | 不设产品额度上限 |
| 本地及离线播放 | 支持 | 支持 |
| 后台、锁屏、系统媒体控制 | 支持 | 支持 |
| 支持的音频格式 | 全部现有格式 | 相同 |
| 随机、循环、队列、进度拖动 | 支持 | 支持 |
| 搜索、专辑、艺术家、收藏、歌词 | 支持 | 支持 |
| 音乐标签编辑、单曲删除、分享原文件 | 支持 | 支持 |
| 普通导入去重、文件刷新、元数据刷新 | 支持 | 支持 |
| 手动高级重复歌曲扫描及批量清理 | 不支持 | 支持 |
| 系统/浅色/深色与默认封面取色 | 支持 | 支持 |
| Classic 播放器 | 支持 | 支持 |
| Vinyl 播放器 | 可静态预览 | 可实际应用 |
| 专属配色（至少 2 个） | 可静态预览 | 可实际应用 |
| 广告 | 无 | 无 |
| 订阅 | 无 | 无 |

首版不宣传未交付的 CD、磁带、Widget 等权益。Pro 用户将来可以获得本产品更新中新增的 Pro 样式，无须为本版本已承诺的权益重复付费。

### 3.2 价格及内购配置

- 唯一商品：MeloRoam Pro — Lifetime Unlock。
- 类型：Non-Consumable（非消耗型内购），不是订阅。
- 日本目标价格：¥980；美国：$6.99；韩国：₩9,900；中国大陆：¥38。价格档位以 App Store Connect 实际支持为准。
- Bundle ID：`app.hojun.meloroam`。Product ID 保持为 `app.meloroam.music.pro.lifetime`；两者是独立标识，商品创建后不要随意变更。
- UI 一律显示 StoreKit 返回的 `Product.displayPrice`，不能硬编码各地区价格、货币符号或虚构折扣。
- 不开发免费试用、倒计时优惠、订阅周期、多 SKU 或外部支付。

### 3.3 统一权限层

建议新增 `ProEntitlementStore.swift`（StoreKit 权限管理）与 `FeatureAccessPolicy.swift`（纯业务权限计算，优先置于 Core 以便测试）。命名可按项目风格微调。

集中定义免费额度：`maxFreeTracks = 100`、`maxFreePlaylists = 3`、`maxFreeLinkedFolders = 1`。统一枚举触发原因：songLimit、playlistLimit、folderLimit、playerStyle、theme、duplicateReview、manualUpgrade。所有入口共享同一权限状态，不允许各页面维护独立的 Pro 布尔值。

权益状态至少区分：checking、free、pro、unavailable/unknown。只有经过 StoreKit 验证的权益可激活 Pro。检查中不短暂错误显示 Pro 未购买或弹出付费墙；已有音乐的播放不得依赖权益检查结束。未知状态无可靠已购记录时，仅在尝试受限新增时提示无法确认购买状态及重试，不视为需要再次付款。

### 3.4 歌曲额度规则（重点）

1. 以本地音乐库索引中已收录的有效独立曲目记录数计数，不按选择的文件数计数。复制导入和关联文件夹中的曲目共享额度；重复添加同一曲目到多个播放列表不增加额度。
2. 计数包含暂时无法访问的已索引曲目（例如关联文件夹断开），恢复访问不应重复占用额度。
3. 批量导入允许先成功添加额度以内的有效新歌曲。例如已存在 95 首，选中 10 首有效新歌曲，导入 5 首、其余 5 首不加入，显示结果及升级入口。
4. 原有文件指纹/去重规则保持不变：重复文件、无效音频、读取失败不消耗额度。尽可能先识别重复项和有效性，再在新记录提交处检查额度；未成功写入不能消耗名额。
5. 必须覆盖所有入库入口：文件选择器、Files 分享/Open In、`onOpenURL`、手动刷新 Music 目录、关联文件夹的首次及后续扫描、App 回到前台自动扫描、恢复隐藏歌曲等实际会新增索引记录的路径。
6. `AppStore` 可做前置提示，但最终额度必须在串行的入库/索引提交层强制检查。审计现有 `LocalMusicLibrary.importFile`、`addExistingFile`、`addTrack`、`syncFolder` 等实际调用路径，防止并发导入超过额度。
7. 达到额度时不自动删除已选择文件、源文件或已导入音乐；若实现中先复制了文件，只能安全清理本次新增且未提交的 App 自有临时副本。
8. 后台自动扫描达到额度只停止新增并显示非打扰提示，不弹付费墙、不反复自动触发购买。用户主动操作时在单次任务结束后统一展示一次升级入口，不在每首歌曲上弹窗。
9. 额度不足导致未导入的文件应可在购买后通过重新选择或重新扫描加入，不因额度被永久标记为隐藏、重复或失败。购买后不依赖失效的文件访问权限自动重试。
10. 删除一首已收录歌曲释放一个名额；已收录歌曲的刷新元数据、路径迁移和标签修改不视为新增。
11. 已有超过额度的用户、退款后失去 Pro 或从旧版本升级的用户保留全部已有音乐、播放列表和文件夹，允许查看、播放、删除、重命名、刷新现有记录。只有使数量增加的操作受限，直到回落至额度以内或重新取得 Pro。

导入结果应分别展示已导入、重复、失败、达到额度未加入的数量。日语示例：`5曲を追加しました。無料版の上限（100曲）に達したため、残り5曲は追加されませんでした。` 英语示例：`5 songs added. 5 were not added because your free library is limited to 100 songs.` 实际文本随数量动态变化。

### 3.5 播放列表、文件夹、其他限制

- Free 可以建立 3 个用户自建列表；收藏、系统最近播放、最近添加不计入。新建第 4 个时触发升级；现有列表可继续添加音乐、编辑、排序、删除。所有新建入口（含从歌曲菜单新建）均在 `AppStore.createPlaylist` 等实际写入边界检查。删除列表后立即释放名额。
- Free 最多关联 1 个独立目录。第二个新关联触发升级；已有目录重新授权、重新连接、修复 bookmark 不视为新增。自动扫描同样受歌曲总额度约束。解绑不删除外部文件，沿用现有安全语义。
- 免费保留导入时的精确去重与手动逐曲删除；仅现有高级重复审查/批量清理功能（`DuplicateReviewView` 及执行入口）设为 Pro。
- Free 可查看样式/配色预览，点击应用锁定样式时触发升级；不通过切换系统外观绕过权限。
- 权益被撤销时 Pro 样式回退 Classic/默认配色，但保留原选择记录；再次获得 Pro 后允许恢复。不得清空播放队列或中断音乐。

### 3.6 付费墙触发与展示

首次启动不弹付费墙，不强制体验引导、不要求登录。

仅在主动触及受限功能或 Settings 中主动点击 Upgrade 时展示统一的 `ProPaywallView`（可关闭的 sheet/full screen，保持现有导航风格）。已达到歌曲上限不应阻止用户进行搜索、播放或删除。

购买页结构：

1. 顶部关闭按钮；可使用轻量黑胶视觉作为品牌元素（使用自制或有授权素材）。
2. 标题 `MeloRoam Pro`，副标题 `Pay once. Make it yours forever.`。
3. 权益：Unlimited songs & playlists / Unlimited music folders / Exclusive player styles & themes / Advanced duplicate management。
4. 触发上下文：由额度触发则说明当前限制，例如 `Your free library is full.`，设置入口则使用通用文案。
5. 主按钮：`Unlock Pro · {displayPrice}`；辅助文案 `One-time purchase. No subscription.`。
6. 底部：`Restore Purchases`、`Privacy Policy`、`Terms of Use`。
7. 价格加载失败时不显示错误价格，保留关闭与重试；已购用户显示 Pro 已激活状态而非购买按钮。

日语关键文案：

| Key / 英文 | 日本語 |
|---|---|
| Unlock Pro | Proをアンロック |
| One-time purchase. No subscription. | 一度の購入でずっと使えます。サブスク不要。 |
| Unlimited songs & playlists | 曲数・プレイリスト数の制限なし |
| Unlimited music folders | 音楽フォルダ数の制限なし |
| Exclusive player styles & themes | Pro限定のプレーヤーとテーマ |
| Advanced duplicate management | 高度な重複曲の管理 |
| Restore Purchases | 購入を復元 |
| Pro is active | Proをご利用中 |

## 4. StoreKit 2 实现（P0）

不接入 RevenueCat 或自建支付后台。使用原生 StoreKit 2。

- 在 App 启动时启动一次长期 `Transaction.updates` 监听，同时读取 `Transaction.currentEntitlements` 并校验 Product ID、验证结果与撤销状态。
- 通过 `Product.products(for:)` 加载真实商品及地区价格；购买期间禁用重复点击。
- 正常购买：处理 `product.purchase()` 的 verified success，刷新权限、`finish()` 对应交易，关闭付费墙并更新界面。对发起购买时的样式/新建意图，可在安全且上下文仍有效时继续操作；文件导入应由用户重新选择或扫描。
- 用户取消：正常关闭加载状态，不报购买失败，不改变权限；pending：提示等待批准，不提前解锁；未验证交易：不解锁、不显示成功，提供重试/恢复。
- 恢复购买：仅在用户主动点击后调用 `AppStore.sync()`（注意当前项目已有同名 `AppStore` 类，使用 `StoreKit.AppStore.sync()` 或适当限定名称），重新获取权益并提示恢复结果。
- 支持 Apple 退款/撤销、跨设备重装后的恢复、App 前台时的权益刷新。
- 已成功验证的买断权益应在正常离线使用时保留；优先使用系统可离线验证的交易和最近已验证权益，网络失败或商品无法加载不得直接降级。只在可靠的撤销/失效确认后降级；不可将随意写入的 `UserDefaults` 布尔值作为授权证明。离线首次安装且没有验证过购买状态时不假装已购。
- 购买交易不得传送到第三方服务；不用账户体系关联购买。
- 添加本地 StoreKit Configuration（测试商品为上述 ID、非消耗型），确保 Xcode 测试与生产配置隔离。正式发行时商品由 App Store Connect 提供。

测试至少覆盖成功、取消、pending、失败、未验证交易、恢复、退款、离线重启、价格加载失败、重复点击、重复回调、同 Apple ID 换机/重装的恢复路径。退款及换机等需使用相应真实或沙盒环境验证，不能只依赖 mock。

## 5. 信息架构与页面改版（P0）

原则：优先复用原有 Library / Search / Settings 三个入口及迷你播放器，不新增复杂一级 Tab。底部标签按原生 iOS 习惯；搜索和设置保持易于找到。不同 iOS 版本可使用各自支持的原生控件，不要求所有视觉像素一致。

### 5.1 Library 首页

主要修改 `LibraryView.swift` 的 `LibraryHomeView`，必要时调整 `MeloRoamApp.swift`。

非空状态从上到下：

1. 原生大标题 `Library`（日语：ライブラリ），右上 `+` 导入入口；可通过菜单选择 Import Music / Link Music Folder，复用当前文件选择器。
2. `Recently Played`：最近播放的有效曲目/专辑，横向滚动或紧凑列表，最多展示 8 项；点击直接播放对应曲目，或进入专辑详情。没有记录则隐藏。
3. `Recently Added`：以专辑封面卡片作为主要视觉元素，使用现有专辑网格或横向卡片，附 View All（当存在更多数据时）。
4. `Your Collection`：Albums / Artists / Songs / Playlists / Favorites，保留完整导航，显示真实数量或简洁图标，不重复展示相同卡片。
5. 播放存在时保持底部 MiniPlayer，内容不能被其遮挡；不改变当前播放状态。

最近播放属于新增轻量数据：通过实际成功进入播放状态记录曲目 ID + 最后播放时间，按最近顺序去重，最多存储 100 条（所有用户相同）。不保存音频副本，不记录暂停、seek 或单纯浏览；清理已经删除的 ID。数据本地持久化，写入节流，不高频监听进度。继续使用现有播放器及导航状态，避免新增第二套队列。

空状态：

- 简洁品牌图形或音符占位，标题 `Your music starts here.` / `あなたの音楽を、ここから。`。
- 说明 `Import your own music files and listen offline.` / `音楽ファイルを追加して、オフラインで楽しめます。`。
- 主 CTA `Import Music` / `音楽を追加`；次级文字入口 `Link a Folder` / `フォルダを連携`。
- 可加一行格式提示 MP3 · FLAC · M4A 等；不虚构在线曲库、不内置无授权音乐、不展示假专辑和假播放记录。
- 导入入口在首页可直接使用，不要求先进入 Settings。无需额外多页 onboarding。

### 5.2 音乐导入体验

保留系统文件选择器和现有文件夹授权机制。支持多选、处理进度、成功/部分成功/错误结果，用户取消选择器不提示错误。无效/损坏音频独立失败，其他文件仍可加入。

Free 在设置或导入界面显示 `X / 100 songs`（超额保留时显示真实 X，不截断），不要在主页面常驻广告式 Pro 横幅。Pro 显示已收录数量，不展示额度进度。

关联 iCloud Drive 等云端文件时，应清楚说明源文件需要已下载至设备才能离线播放；不能把尚未缓存的云端文件承诺为已离线可用。保留现有来源状态和错误恢复流程。

### 5.3 Now Playing 正在播放页

主要修改 `NowPlayingView.swift`、`PlayerBackdrop.swift`、`Appearance.swift`、`Design.swift`，复用 `PlayerStore` / `PlaybackInterfaceState` / `PlayerPresentation` 等。

共同布局：

- 顶部：关闭/下拉操作、当前播放上下文（有真实专辑或列表信息时展示），右上样式选择入口或更多菜单。
- 中部：大尺寸专辑封面或当前播放器样式；统一比例，适配设备宽度和安全区。
- 歌曲信息：标题突出、艺术家次级；长标题支持截断或合理滚动，保持现有进入专辑/艺术家详情的能力。
- 进度：进度条、已播放时间、剩余时间或总时长，复用原有 seek 和 timing 实现。
- 主控制：上一首、播放/暂停、下一首；次控制：随机、循环、歌词、队列等，保持现有操作完整可用。
- 播放器关闭、下拉手势、迷你播放器展开、后台播放和系统远程控制不得退化。

样式 1：Classic（Free，默认）

- 大幅方形专辑封面，圆角 16–20pt，保持清晰，不拉伸变形。
- 使用现有封面取色背景，可降低饱和度、加强前景对比；无封面时使用统一品牌占位。
- 主播放键为清晰的圆形高对比按钮；其他操作尽量使用简洁 SF Symbols。

样式 2：Vinyl（Pro）

- 视觉中心为黑胶唱片：深色盘体、细致同心纹路、中间圆形专辑封面/占位图，整体保持克制，不堆叠复古装饰。
- 播放时缓慢匀速旋转（建议 12–20 秒一圈），暂停时停止并保持角度，恢复时平滑继续；切歌更新中心封面，避免明显跳动。
- 旋转只影响视觉，绝不改变 AVPlayer 播放速度、时间线或队列。
- 减少动态效果开启时使用静态唱片；后台/不可见时停止动画，避免额外耗电；不使用高频状态写入或每帧重绘整个页面。
- 保留与 Classic 相同的播放控制、歌词、队列、进度、关闭手势，不复制播放器引擎。

样式选择器：可从播放页或 Settings 打开同一个界面；Classic 和 Vinyl 卡片展示真实样式预览，选中状态明确；锁定样式显示小 `Pro` 标识。Free 可以查看静态预览，实际应用时走统一付费墙。选择通过本地设置持久化，App 重启后恢复。

### 5.4 外观与主题

系统、浅色、深色模式均免费；现有自动封面取色免费。默认优先跟随系统（新安装），不覆盖已有用户偏好。

首版新增至少两个轻量 Pro 配色（建议 `Warm Paper` 与 `Midnight`）：

- Warm Paper：暖白/低饱和奶油色背景与深色文字；深色系统模式下提供适配变体。
- Midnight：深蓝灰/近黑背景与低饱和蓝色强调；浅色系统模式下提供适配变体。

配色与外观模式、播放器样式为独立设置：主题影响页面色彩/播放器背景，样式影响视觉布局；不以付费为由锁定深色模式或基础取色。落实到现有主题 token 结构，不在各 View 散落硬编码颜色。必须满足可读性及动态字体适配。

### 5.5 Settings

建议分组：

1. **MeloRoam Pro**：Free 显示简洁升级卡片 + 歌曲用量；Pro 显示 `Pro is active` 和小勾选图标，不再重复推销。
2. **Music**：Import Music、Refresh Library、Refresh Metadata、Music Folders、Review Duplicates（Pro）。
3. **Appearance**：Appearance（System / Light / Dark）、Player Style、Theme。
4. **Support & About**：Restore Purchases、Privacy Policy、Terms of Use、Open-source Licenses、Contact/Feedback、Version。

移除 Fetch Artist Info 开关及所有在线艺术家资料入口。隐私政策使用 `https://caohongjun.github.io/MeloRoam_official_website/privacy.html`，用户协议使用 `https://caohongjun.github.io/MeloRoam_official_website/terms.html`；联系方式仍需补充开发者真实可用的地址，不生成虚假 URL 或不可用邮箱。许可证可直接展示本地打包文本，离线可访问。

### 5.6 其他页面

专辑/艺术家/歌曲/播放列表/收藏/搜索：保留现有导航和操作，统一颜色、字体层级、卡片间距、空状态。专辑详情突出封面、标题、艺术家、播放/随机按钮。艺术家详情不展示外部照片或在线 biography，仅使用本地专辑封面或统一占位及歌曲/专辑数据。

歌词：保留已嵌入的纯文本和时间同步歌词功能，无歌词时使用简单空状态，不在线搜索。首版只做必要的可读性和色彩适配，不重写歌词解析器。

## 6. 视觉设计规范（P0）

整体风格：现代极简 + 音乐收藏感 + 少量复古元素。以专辑封面为主角，而不是复杂玻璃效果或过多装饰。

- 页面底色：浅色 `#FFFFFF`、深色 `#101010`（建议值，按现有原生主题及对比度适当调整）。辅助浅色 `#F5F5F5`、深色 `#1B1B1B`。
- 品牌强调色：建议低饱和靛蓝 `#6259C9`，只用于选中态、关键 CTA 或小面积强调；播放页可由封面决定主色。以上为实施起点，不要求替换全部系统 accent。
- 字体：系统 SF Pro 与系统日文字体；标题约 28–34pt，分组标题 20–22pt，正文 15–17pt，辅助 12–14pt。支持 Dynamic Type，不固定截断关键文本。
- 布局：4/8pt 间距系统；标准页面边距 20pt；主要内容间距 16–24pt；卡片圆角 12–20pt。控件可点击区域至少 44×44pt；遵循安全区。
- 使用 SF Symbols 统一常规功能图标；仅为品牌和复古播放器新增必要的原创矢量图形。不要用不同粗细的大量第三方 icon 混搭。
- 封面缺失时使用品牌统一占位，不随机下载网络图片。
- 支持 VoiceOver、减少动态效果、动态字体和深浅色；必要时提供显式 accessibility label，不只靠颜色传达锁定或选中。
- App Icon 重做：使用原创的抽象唱片/音乐波形元素，简洁、高识别度，不沿用原作者图标或模仿 Apple Music、Spotify 商标。建议保留 indigo 品牌方向但更新构图。输出 1024×1024 无预圆角、不带文字的源图，以及项目实际需要的 Icon Composer/asset catalog 资源，确保默认、深色、tinted 及 PNG fallback 一致。不要伪造已完成的高质量图标；若缺设计资产，先做可替换的原创矢量初稿并标记待确认。

## 7. 离线、隐私及开源合规（P0）

1. 移除 Deezer 和 TheAudioDB 在线资料查询及相关网络调用、图片下载、默认开启设置、在线缓存展示和 attribution 跳转（不删除仍需保留的许可证与历史声明）。检查 `Core/Sources/MeloRoamCore/ArtistProfiles.swift`、`ArtistProfileStore.swift`、`ArtistPortraitView.swift`、`ArtistDetailView.swift`、`AppStore.swift`、`SettingsView.swift` 等调用链。
2. 将艺术家展示切换为本地资料/本地封面；不影响核心的艺术家分类、收藏、搜索。若删除废弃模块及其测试，确保替代逻辑有相应覆盖；避免无关重构。已有在线缓存只可清理明确属于在线艺人缓存的数据，不能误清理本地音乐封面。
3. 保留本地数据与用户自主关联文件夹；不上传音乐、文件名、艺术家、歌词、播放历史或设备标识。无第三方统计或广告 SDK。StoreKit 购买/恢复及用户主动打开外部链接仍可能联网，不宣称购买过程无需互联网。
4. 根据实际实现更新 `PRIVACY.md`、`PrivacyInfo.xcprivacy`、README、App Store 隐私申报说明草稿。仅在核验最终代码与 SDK 后填写实际数据收集情况；保留适用的 Required Reason API 声明。
5. 当前根 LICENSE 为 MIT，保留原作者 Ammar Haseeb 的版权声明（2026）及完整 MIT 文本，随 App 打包，并在 Settings 的 Open-source Licenses 中可查看。可追加自己新增部分的版权说明，但不能替换/删除原声明。
6. 核查第三方代码、图片、字体、音频、商标和 API 的独立授权。原项目 MIT 不等同于所有外部素材都获商用许可。发布时不附带无授权音乐、歌词、艺人照片、专辑图或宣传素材。
7. 独立 App 名称、图标、Bundle ID 和签名；先确认 MeloRoam 名称和标识可用性，未确认的资源列为发布阻塞。保持商店介绍、截图与实际功能一致。

## 8. 系统兼容与技术约束（P0）

已读取的基准仓库将最低系统版本设为 iOS 27.0，构建文档要求 Xcode 27 / Swift 6.4 或以上；实际源码使用了 `.glassEffect()`、`.tabViewBottomAccessory(...)`、`.tabBarMinimizeBehavior(...)` 等新系统 API。

首发目标：优先做到 iOS 26+，条件允许再评估 iOS 18+。不能只改 Deployment Target 并宣称兼容。先盘点 API availability、Swift 工具链、资源构建和依赖；必要时通过 `#available` 和轻量兼容视图降级，不拆掉现有播放引擎或为兼容大规模重写。若 iOS 26 兼容成本超出首发预算，记录明确阻塞、保持可构建的系统版本供人工确认后再决定，不静默降低或提高目标。

需要同步核对 `Package.swift`、`Core/Package.swift`、`Scripts/GenerateXcodeProject.swift`、`MeloRoam.xcodeproj/project.pbxproj`、`xtool.yml`、CI workflow、构建文档；依赖当前实际实现更新。

沿用原生 SwiftUI、AVFoundation/AVPlayer、本地文件与 JSON/现有索引、StoreKit 2。不要引入 Flutter、数据库迁移、Firebase、网络播放器或重型动效库。保持项目原有核心测试和数据迁移行为。

## 9. 本地化（P0）

新增/整理 String Catalog（建议 `Localizable.xcstrings`）或项目等效本地化资源，英语为基础语言、日语完整覆盖。不要将文本散落在条件分支中；动态数量、复数、日期、时长、价格使用本地化格式。检查 `String` 变量传给 SwiftUI Text 时的实际本地化行为，以及工程生成脚本是否打包本地化资源。默认随系统语言，其他语言回退英语。

| English | 日本語 |
|---|---|
| Library | ライブラリ |
| Search | 検索 |
| Settings | 設定 |
| Recently Played | 最近再生した曲 |
| Recently Added | 最近追加した項目 |
| Your Collection | コレクション |
| Albums | アルバム |
| Artists | アーティスト |
| Songs | 曲 |
| Playlists | プレイリスト |
| Favorites | お気に入り |
| Import Music | 音楽を追加 |
| Link a Folder | フォルダを連携 |
| Music Folders | 音楽フォルダ |
| Now Playing | 再生中 |
| Lyrics | 歌詞 |
| Queue | 再生キュー |
| Player Style | プレーヤースタイル |
| Theme | テーマ |
| Review Duplicates | 重複曲を確認 |
| Upgrade to Pro | Proにアップグレード |

覆盖所有用户可见的错误、导入结果、付费状态、辅助功能说明、设置以及空状态。用户自己的歌曲名、文件名、艺术家名不做翻译。检查日文长文本布局及大字号。日语文案可做母语润色，但不要改变权益含义。

## 10. 代码改造参考清单

下列路径基于当前已读取的仓库；具体实现请先阅读源代码及调用关系。

| 文件 / 模块 | 修改方向 |
|---|---|
| `MeloRoam/MeloRoamApp.swift` | 注入共享权益状态、启动交易监听、统一付费墙呈现、保留现有 URL 导入/前后台任务 |
| `MeloRoam/AppStore.swift` | 导入调度、额度触发、播放列表和文件夹写入检查、结果统计、最近播放数据接入；移除在线艺人依赖 |
| `MeloRoam/LocalMusicLibrary.swift` | 对所有实际新增索引路径执行统一额度策略；保留去重、持久化、文件安全与自动扫描 |
| `MeloRoam/MusicFilePicker.swift` | 复用系统导入和文件夹授权，结果提示 |
| `MeloRoam/PlaylistLibrary.swift` / `PlaylistsView.swift` / `SongFileActions.swift` | 所有新建路径共享权限策略；保留编辑已有列表 |
| `MeloRoam/MusicFoldersView.swift` | 文件夹关联额度与重连行为、离线状态 |
| `MeloRoam/LibraryView.swift` | 首页重排、导入 CTA、最近播放、空状态 |
| `MeloRoam/NowPlayingView.swift` | Classic / Vinyl 视觉切换、选择器入口；共享现有播放控件 |
| `MeloRoam/PlayerStore.swift` | 仅在需要时暴露稳定的真实播放事件供最近播放和样式使用；不修改核心传输逻辑 |
| `MeloRoam/PlayerBackdrop.swift` / `Appearance.swift` / `Design.swift` | 主题 token、配色、封面取色与可读性 |
| `MeloRoam/SettingsView.swift` | Pro 状态、样式主题入口、恢复购买、合规信息 |
| `MeloRoam/DuplicateReviewView.swift` | 高级重复管理 Pro gate，执行入口也校验 |
| `ArtistProfileStore.swift` / `ArtistPortraitView.swift` / `ArtistDetailView.swift` / `Core/.../ArtistProfiles.swift` | 移除在线调用、以本地封面或占位替代 |
| `MeloRoam/Info.plist` / `PrivacyInfo.xcprivacy` / `PRIVACY.md` / `LICENSE` | 品牌、隐私、许可证与发布配置核对 |
| `MeloRoamIcon.icon` / `AppIcon.png` / `AppIcon.svg` / `Assets.xcassets` | 新品牌视觉与全部构建变体一致 |
| `Scripts/GenerateXcodeProject.swift` / `MeloRoam.xcodeproj` / workflows | 工程生成、资源打包、系统兼容与测试配置 |

建议新增（名称可调整）：

- `MeloRoam/ProEntitlementStore.swift`
- `Core/Sources/MeloRoamCore/FeatureAccessPolicy.swift`
- `MeloRoam/ProPaywallView.swift`
- `MeloRoam/PlayerStylePickerView.swift`、`VinylArtworkView.swift`
- `MeloRoam/ThemePickerView.swift`
- 本地最近播放存储模块及测试
- `MeloRoam/Localizable.xcstrings`
- 本地 StoreKit 测试配置
- 许可证展示页及可打包的原始许可文本

## 11. 验收标准（Definition of Done）

### 11.1 功能 / 商业化回归

| ID | 测试场景 | 预期结果 |
|---|---|---|
| F01 | 新安装首次进入、无音乐 | 不登录、不弹付费墙，可直接导入或关联文件夹 |
| F02 | 有 99 首，导入 1 首有效新曲 | 成功，显示 100 首 |
| F03 | 有 95 首，批量导入 10 首有效新曲 | 成功 5 首，额度跳过 5 首，结果准确，只提示升级一次 |
| F04 | 选入重复/损坏文件及有效新文件 | 重复、失败不占名额；分类统计准确 |
| F05 | 达 100 首后经系统分享、刷新、后台扫描尝试新增 | 所有路径均不突破额度；后台不自动弹付费墙 |
| F06 | 同时导入、刷新与扫描 | 不出现竞态超额、索引损坏或重复记录 |
| F07 | 达 100 首删除 1 首再导入 | 可新增 1 首；源文件安全 |
| F08 | Free 创建第 4 个列表、关联第 2 个目录 | 展示对应升级入口；已有列表/目录正常可用 |
| F09 | Free 重连原目录、编辑现有列表、刷新元数据 | 不消耗新额度、不误弹墙 |
| F10 | 成功购买 Pro | 权限立即刷新，取消全部相应限制；Settings 更新为已激活 |
| F11 | 取消、失败、pending、价格加载失败 | 不误解锁、不显示虚假价格、不阻断已有音乐播放 |
| F12 | 已购用户离线重启、主动恢复、重新安装 | 已验证权益按设计保留/恢复，无重复购买要求 |
| F13 | 退款/撤销或旧版已有超额记录 | 已有音乐与列表完整保留；禁止超额新增；Pro 样式安全回退 |
| F14 | Free 预览 Vinyl / Pro 配色并尝试应用 | 可预览；应用时触发付费墙；取消后恢复原状态 |
| F15 | Pro 应用 Vinyl，播放/暂停/恢复/切歌 | 唱片动效与实际播放状态一致；音乐本身不受影响 |
| F16 | Classic 与 Vinyl 中调用歌词、队列、seek、下拉关闭 | 行为完整、与原有播放引擎一致 |
| F17 | 重启后查看最近播放 | 顺序正确、去重、持久化、已删除记录不展示 |
| F18 | 本地音乐飞行模式、锁屏、后台、蓝牙、耳机及中断 | 已下载且可访问的音乐正常播放，控制正确 |
| F19 | 关联目录中的未下载云文件 | 明确不可离线或需下载，其他曲目正常播放 |
| F20 | 英语、日语、系统深浅色、大字体、VoiceOver、减少动态效果 | 核心页面完整、无严重截断、对比度及交互合理 |
| F21 | 在线艺人功能清理后检查网络请求及本地分类 | 无 Deezer/TheAudioDB 请求；本地艺人/专辑展示仍正常 |
| F22 | 从现有版本升级并加载大音乐库 | 数据不丢失，超额用户可正常访问所有原有数据 |
| F23 | Free/Pro 使用重复歌曲管理 | 普通导入去重均可用；高级扫描/批量清理仅 Pro 可用 |
| F24 | 重新生成工程、构建发行版本 | 新源码、资源、许可证、本地化均正常打包，无测试商品替代生产配置 |

### 11.2 自动化、构建与真机

- 增加权限纯逻辑单元测试：100/3/1 边界、已超额保留、重复项、批量部分成功、各种权益状态。
- 对现有 Core 测试保持回归覆盖；新增最近播放、导入实际写入边界与文件安全测试。针对 StoreKit 可使用协议/mock 与本地 StoreKit Test 结合，不能用布尔值假装验证过支付。
- 执行现有命令 `swift test --package-path Core`。
- 依据 `docs/BUILDING.md` 执行适用的 lint、工程生成与 Xcode 构建；若修改工程生成配置，验证重新生成工程后改动仍在。
- 用实际支持的最老系统版本和当前目标版本运行 iPhone 真机测试；覆盖小屏、长日文、无封面、千首以上音乐库、大体积 FLAC、外部文件提供商。
- 沙盒/TestFlight 真实测试购买及恢复；检查 App Store 商品 ID 和本地化价格。
- 不为通过构建而删掉付费校验、后台播放、测试或隐私约束。

## 12. 实施顺序与交付

| 阶段 | 任务 | 结束条件 |
|---|---|---|
| 0：基线审计 | 检查当前分支、已有构建、核心测试、系统/API 兼容、数据格式、许可证和所有入库路径 | 形成实际改造清单、确认兼容策略和阻塞 |
| 1：基础与合规 | 移除在线艺术家依赖，更新本地艺术家显示，保留许可证，建立本地化与主题基础 | 现有播放和库管理无退化、核心测试通过 |
| 2：商业化核心 | StoreKit 2、集中权益、所有入库/新建路径额度、迁移保护、付费墙 | 权限边界和交易测试通过，Free/Pro 可验证 |
| 3：产品视觉 | Library 首页、导入、最近播放、Classic/Vinyl、Pro 配色、Settings、Icon 初稿 | P0 界面与交互完成，已有功能保留 |
| 4：收尾验证 | 日英本地化、兼容、真机、沙盒、隐私及发布文档 | 测试结果、未验证项和人工发布事项完整列出 |

每阶段只交付可运行且范围明确的修改，最后输出：

- 完成的需求及未完成需求（标注 P0/P1/P2）。
- 实际修改、新增和删除的文件清单及原因。
- 核心架构、额度策略、数据迁移、权限状态与兼容方案说明。
- 已执行的命令、测试通过/失败情况、构建结果、尚未验证的设备和场景。
- 已知缺陷、可能的审核/授权问题及建议修复项。
- 人工操作清单：真实 Bundle ID、签名团队、App Store Connect 创建非消耗型商品、价格、购买本地化、审查截图、隐私政策与条款 URL、支持联系方式、品牌图标确认及授权检查。

不要求 Cursor 自行上架或购买外部服务。项目范围建议以 10–15 个工作日为投入上限（需根据兼容及实际测试结果调整，不是已验证工期）。出现超出预算的系统兼容、授权或数据安全问题，优先保护核心功能，记录后由产品负责人决定是否调整发布范围。

## 13. 本版本明确不做

在线音乐搜索/下载、YouTube 音频提取、内置版权曲库、用户登录、社交、推荐流、AI 推荐、云端同步、广告、订阅、复杂 EQ、CarPlay 新开发、Widget、CD/Cassette 皮肤、Android/iPad 新适配、外部支付、多会员档位、强制 onboarding、复杂运营系统。保留现有确实可用的系统能力，不以本节为理由删除已有基础功能。

## 14. 发布准备（人工确认，不阻塞本地开发）

商店文案方向：

- 英文：`Your music. Yours forever.` / `Offline music. No ads. No subscriptions.`
- 日文：`好きな音楽を、ずっと手元に。` / `広告なし。サブスクなし。自分だけの音楽プレーヤー。`

商店截图优先展示 Library 专辑封面、Classic、Vinyl（注明 Pro）、歌词、离线导入与一次性买断。使用原创或获许可的音频和封面，截图要基于实际 App。ASO、推广和截图正式设计不属于此次 Cursor 功能开发范围。

正式提交前由开发者完成商品配置、真实本地化价格、名称/商标和上游项目分发情况核查，按实际功能检查苹果审核要求、隐私标签、内购审核材料、适用条款。MIT 许可不代表商店一定接受简单换皮；首页、导入流程、原创品牌、最近播放、Vinyl 与主题及商业化应构成真实可用的差异化。

上线后重点观察商店曝光、产品页转化、下载、首次导入反馈、额度反馈及付费数量/金额。首版不接入第三方分析 SDK；使用 App Store Connect 可获得的指标及用户主动反馈，不假定能直接观测应用内部漏斗。

---

实施决策说明：上述 100/3/1 免费额度、¥980/$6.99 目标价、完全离线及首发 iOS + 日英语言沿用已讨论的产品方案。为控制首发体量，将 Classic + Vinyl、两个专属配色及最近播放设为 P0，CD/Cassette、Widget 和复杂音频功能延后；颜色、排版和 Product ID 为可调整的实施建议。当前需求基于仓库文档、工程配置与部分源码检查，未完成实际编译、所有 API availability 审计、完整素材授权核验和真机测试；必须由实施阶段验证。

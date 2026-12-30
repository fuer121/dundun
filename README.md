# 蹲蹲 · DunDun

在 Apple Watch 上做深蹲，在 iPhone 上回看。每次开始到结束保存为一条训练记录，暂停时间不计入时长。当天累计次数每满一组就计入完成组数，可跨记录接着做，也可以超过目标。iPhone 按本地开始日期归档，以手表上最终确认的次数统计；详情保留原始自动计数。首次使用需在 iPhone [登录并填写昵称](docs/Accounts.md)，可选动物头像或上传照片。训练摘要和每日目标自动备份到云端。

配置账户服务后，iPhone 底栏「好友」支持按蹲蹲号添加好友、设置私人备注和删除好友。有进行中的竞赛时默认进入竞赛，否则进入排行榜。可发起 2 至 4 人竞赛，查看 7 个自然日的成绩、结算与历史交手战绩。新版新注册账户默认加入[排行榜](docs/Accounts.md#好友排行榜)，可随时退出。已加入的好友可互相查看今日、本周、本月已同步的深蹲次数。

![训练、日历、核对详情和个人页](docs/Preview.jpg)

[界面设计规范](design.md) · [手表首页](docs/Watch.png) · [设置目标](docs/Goal.png)

发布测试版见 [TestFlight 归档、上传与首轮测试说明](docs/TestFlight.md)。

## 运行

最低系统为 iOS 17、watchOS 10。已用 Xcode 26.2 构建。打开仓库里的工程即可，无需先安装 XcodeGen：

```sh
open DunDun.xcodeproj
```

1. 在 Xcode 的 Signing & Capabilities 为 `DunDun` 和 `DunDunWatch` 选择同一开发团队。手表目标需要 HealthKit 能力。若需修改标识，保持手机 ID 与 `WKCompanionAppBundleIdentifier` 一致，手表 ID 为手机 ID 加 `.watchkitapp`。
2. 选择 `DunDun` 和已配对手表的 iPhone 运行。先在 iPhone 登录并保存个人资料，再检查 Watch App 中「蹲蹲」已安装。也可选 `DunDunWatch` 方案在配对手表上运行。
3. 在手表打开「首次校准」，根据提示授权。表带贴合，双手贴近胸前，先站稳，再以舒适幅度做 3 次，起身稍停。校准不计入当天次数。训练时维持同一手位，换手或换姿势可重新校准。
4. 点「开始深蹲」，每次识别都有轻触。每组完成时手表会播放激励动画，达到每日目标时显示奖杯和「今日目标完成」。可以直接继续加练，也可以结束、核对并保存后再点「继续深蹲」。例如目标为 3 组 × 20 次，累计 80 次时显示 4 / 3 组。
5. 「训练」顶部切换今日、本周、本月；每确认保存一次算一场。点单场记录看识别次数、最终确认次数和云端备份状态，点周月记录跳到对应日期。手表显示「手机已收」只表示手机已回执；是否计分以竞赛页为准。
6. 「日历」默认显示[整月](docs/Month.png)，点月份收起查看最近 7 天，左右滑动切换月份。短线表示进度，满线加「+」表示超额。下方显示截至选中日的 14 天次数。
7. 点首页海报或「我的」里的「[每日目标](docs/Goal.png)」，选一个常用组合，或用加减按钮调整每日组数和每组次数。点「保存」同步到 Apple Watch；关闭或下滑保留原目标。手表训练和核对沿用开练时的目标、账户和开练日已有次数，新目标从手表收到后的下一场起使用。首页和日历仍按当前目标显示，历史次数不变。

Debug 模拟器：手表在点击校准或开始训练后用合成动作驱动同一识别器；手机可按[本地账户说明](docs/Accounts.md#本地体验)测试登录，登录后默认显示真实本地记录，可在 Scheme → Run → Arguments 添加 `-demo` 查看截图样例。样例不写入手机存储；检查同步前请移除 `-demo`。模拟器不验证真实传感器、触感或后台投递。

**Debug 手表本地回放**：正常训练不会自动保存动作轨迹。诊断时，点结束后在「核对次数」页先点「保存本地回放」，再保存或放弃训练记录。每份回放只记录最后一段连续训练的前 2 分钟（最多 7,200 帧，暂停恢复后重新起算），包括相对时间、竖直/横向加速度、角速度、个人校准参数和这段信号对应的自动计数。手表缓存最多保留最近 3 份手动保存的回放，不自动同步，可在手表首页点「删除全部回放」。Release 无此功能。仅在佩戴者同意后，可在已配对的开发 Mac 本地运行：

```sh
mkdir -p .build
swiftc Core/MotionDetector.swift scripts/Replay.swift -o .build/replay
xcrun devicectl list devices
xcrun devicectl device copy from --device '<手表标识>' --domain-type appDataContainer --domain-identifier app.dundun.squats.watchkitapp --source Library/Caches/squat-replay.json --destination .build/squat-replay.json
.build/replay .build/squat-replay.json
```

上面的命令读取最新一份 `squat-replay.json`，兼容旧版回放。按从新到旧的顺序，另外两份的文件名是 `squat-replay-2.json` 和 `squat-replay-3.json`，按需替换命令中的源文件名、目标文件名及回放参数。回放只在本地处理。完成排查后删除 Mac 上的回放副本，不要把个人动作样本提交到仓库。

修改工程配置时先编辑 `project.yml`，再用 `xcodegen generate`（本次使用 2.44.1）更新工程。`Package.swift` 用于在 Mac 上独立测试核心逻辑，不是应用入口。

```sh
swift test
xcodebuild -project DunDun.xcodeproj -scheme DunDun -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath .derived -quiet build
xcodebuild -project DunDun.xcodeproj -scheme DunDun -configuration Release -destination 'generic/platform=iOS' -derivedDataPath .derived CODE_SIGNING_ALLOWED=NO -quiet build
du -sh .derived/Build/Products/Release-iphoneos/DunDun.app .derived/Build/Products/Release-watchos/DunDunWatch.app
```

`du` 只反映构建目录磁盘占用。`Art/`、`docs/` 与旧版 `Poses/` 素材不进入应用包。

## 计数与数据

- `Watch/WorkoutController.swift` 使用 HealthKit 体能训练会话维持训练运行，申请体能训练写入权限，不读取健康历史，也不向「健康」保存训练。Core Motion 请求 50 Hz 采样，将去重力加速度投影到竖直和横向，并计算角速度。
- `Core/MotionDetector.swift` 识别下蹲、起身和制动，利用静止或速度换向分隔连续动作。刚开始的按键轻震或转腕后，可从新的连续下蹲信号开始跟踪。如果快速转腕产生短暂的向上加速度，但手腕仍在向下移动，识别器会重新定位下蹲起点，避免把准备动作带入后续计数。每次计入前仍检查腕部位移、回程、横向晃动和旋转。
- 3 次有效校准的幅度及用时中位数构成个人基线。手表将基线原子写入应用支持目录，兼容旧版偏好。若暂时无法读取，回到前台时会重试，也可在首页点「重新读取」。
- 「动作一致性」按自动识别的动作与个人基线的差异、回程误差及晃动计算。它不是正确概率，也无法评价膝盖、脊柱或髋部姿势。只看手腕不能可靠地区分轨迹相似的坐下再站起、上下移动手臂等动作。校准用于改善计数和提供动作提示。
- `Shared/WorkoutStore.swift` 先把训练和待发送 ID 原子写入表端，再通过 WatchConnectivity 传递摘要。手机按 UUID 去重，落盘后回执。未确认记录在重连或再次打开时重试。原始运动轨迹不自动落盘、不发送，校准参数只保存在手表上。
- 每日目标和账户归属独立同步。手机在手表可达时即时发送；离线时通过最新应用上下文传递，手表忽略旧时间戳。

## 真机验收

合成回放验证的是逻辑。评估真实误差时，请使用**手动修改前**的自动计数，并按动作逐个对照，避免多计和漏计相互抵消。

1. 每位测试者完成独立校准。分慢速、正常、连续变速、底部短暂停留几种节奏，每种做一组舒适数量的动作。记录手表型号、佩戴侧、节奏、人工次数和原始自动次数。另一人逐次对照动作与计数变化，分别标出漏计、重复计数和额外计数。
2. 在计数界面分别测试步行、晃腕、喝水、坐下及起立。记录观察时长和误计次数。比较保持双手贴胸与手位变化时的表现。
3. 分场景计算召回率 `正确匹配次数 / 人工有效次数`、精确率 `正确匹配次数 / 自动次数`、每组绝对误差和无深蹲时的每分钟误计数。分母为零的比例记为不适用。调参后用未参与调参的测试者复测。
4. 放下手腕、暂停再恢复、打断训练并检查时长。每组 20 次时，断开手机后保存两场各 10 次，重启表端，恢复连接并打开两端，确认每场只出现一次、手表从「待传手机」变为「手机已收」，手机显示 2 场、1 组、20 次。
5. 分别在点开始后立即收腕下蹲、站稳再下蹲两种情况下核对前两次计数。单独收腕不应计数；连续做两次和中间稍停的两次都应各计两次。

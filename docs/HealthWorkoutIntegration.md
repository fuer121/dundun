# 2A → 2B、2C：单场健康数据接口

对接基准：[2A #8](https://github.com/fuer121/dundun/pull/8) `57c8b6b`、[2B #10](https://github.com/fuer121/dundun/pull/10) `bbbcb47`、[2C #9](https://github.com/fuer121/dundun/pull/9) `baf8d87`。后两项是独立预览。2A 合入后，两条分支分别同步包含 #8 的最新 `origin/main`，保留 2A 入口和存盘路径，更新预览、测试及文案，按 `project.yml` 重新生成工程。旧预览中的「有效时长」约定已替换。验收见[真机记录](HealthWorkoutAcceptance.md)。

**手机读数的路径：** 先在本人已确认的蹲蹲摘要里选一场 → 用户选择查看健康数据 → 在 **iPhone 本机的 HealthKit** 查询从表端同步过来的那一个 `HKWorkout` → 只读与它关联的样本 → 临时生成 `SessionReadings`。2A 的手机没有 HealthKit 能力、读取授权或查询代码。Apple「健身」能看到一场、手机收到蹲蹲摘要，都不能证明这一条读取路径已通。

## 2A 已交付的边界

| 数据 | 来源 | 不代表什么 |
| --- | --- | --- |
| 本场身份 | `WorkoutContext.identity.owner` + `context.id`。保存后 `Workout.id` 不变；手机以 `accounts.active.workouts` 中已归属本人的记录为准 | `Workout.id` 不是 `HKWorkout.uuid`，开始时间也不是关联键 |
| 健康训练 | `HealthWrite.syncIdentifier(id)` 即 `dundun.squat.<UUID.uuidString>`；`HKMetadataKeySyncVersion = 1`；`.functionalStrengthTraining`。不写账号、昵称或次数 | 同步版本不是写入次数；不要生成新编号重试 |
| 开关 | `WorkoutStore.healthChoice` 按账户保存，`HealthChoiceRow` 经配对设置通道更新。旧版缺字段视为未选择 | 不是手机读取授权、手表写权限或某场已写入的证据 |
| 结果 | `WatchSaveResult` 是手表存盘结果；`WorkoutArchive.healthWrites?[id]` 只在表端（无条目、`.unconfirmed`、`.saved`、`.failed`）。手机的 `uploaded` 只表示备份 | 手机没有按场健康回执。未知不能显示成失败或成功；对账只由手表按编号查询，不再写 |
| 时间 | `WorkoutTiming` 用连续时钟计算正式开始至点结束的总秒数。`Workout.duration` 是保存时冻结的值。新场包含暂停，不含核对；旧场保持原值 | 不按健康读数、墙钟、保存时间或暂停段重算成绩。历史摘要没有计时版本，不能统一反推结束时间 |
| 休息区间 | 表端 `WorkoutArchive.pauses(for:ownership:)` 只读本账户、已归属的本场。新场无暂停为 `[]`，旧场未知或不可访问为 `nil`。开关关闭也随本场原子落盘 | 不经 `WorkoutDelivery` 或云传输。手机只能从已匹配的健康训练尝试取得，不能假设可见 |

## 2B 需要接的表端接口

`WatchTrainingView` 直接显示 `WorkoutController.elapsed`，暂停时只冻结动作、次数和读数，时钟继续走；结束即冻结时长。成果用 `record.duration`，不得改用 `builder.elapsedTime` 或减去休息时间。预览和真机均验 10 秒练 + 20 秒暂停 + 10 秒练，核对 20 秒后成果仍为约 40 秒；另验暂停中直接结束。

1. `Watch/HealthWorkout.swift` 持有唯一的 `HKLiveWorkoutBuilder`，目前没有指标回调。由此对象实现 `HKLiveWorkoutBuilderDelegate`，在 `beginCollection` 前设置 `builder.delegate`，保留现有会话代理、事件策略、权限和保存逻辑。对已更新的类型取 `statistics(for:)`，把**完整快照**交回主线程；单项更新保留另一项。不要另开会话或在动作采样循环里查询。
2. 输出对齐 #10 `WatchWorkoutReadings(workoutID:heartRate:activeKilocalories:averageHeartRate:)`。心率取 `.heartRate` 的 `mostRecentQuantity()` / `averageQuantity()`，单位 `count/min`，分别供训练、成果使用；活动千卡取 `.activeEnergyBurned` 的 `sumQuantity()`，单位 `kcal`，覆盖旧累计值。未开启传整份 `nil`，单项无读数传 `nil`，真实零千卡有效。暂停冻结、恢复继续、换组不清零。结束保存最后可用快照，不等异步结算。表上平均与手机基于可见样本的平均不保证相等。
3. `WorkoutController` 在主线程检查采集实例、`context.id`、账户、选择和阶段，过期回调丢弃。只在显示值变化时刷新。结束不再更新；放弃、切号、关闭、重置或新开一场清掉旧值，离开原账户立即收起成果。成果不持有 builder。
4. 在 `save()` 的 **两条 `.inserted` 路径**，用同一 `context`、最终 `record` 和冻结读数在 `reset()` 前创建 `WatchWorkoutResult(context:record:readings:)`。以 `context.progress(current: record.count)` 判断目标。`.duplicate` 不展示，`.failed` 留核对页；放弃、校准和仅结束没有成果。不要从 `reset()`、健康完成回调或手机回执触发展示。成果独立存在内存，返回时只清该 ID。

## 2C 需要接的手机读取路径

**工程与授权。** 在 `project.yml` 的 iOS `DunDun` 目标增加 HealthKit，保留现有登录能力。同步主 App ID 与开发、分发描述文件，重新生成工程并检查签名产物的 `com.apple.developer.healthkit`。手机只读，加入 `NSHealthShareUsageDescription`（例如「查看训练详情时，蹲蹲读取本场深蹲的体能训练、心率和活动能量，不导入其他运动。」），同步使用说明及隐私说明。2A 不需要这些变更；不要只改生成的 plist。

- 从首页和日历共用的 `SessionDetail` 进入，先显示成绩，保留 `HealthChoiceRow`。另给出清晰的「查看本场健康数据」操作，解释这是手机读取；不因用户同意手表写入就自动申请手机读取。首次主动查看时先检查 `HKHealthStore.isHealthDataAvailable()`，再 `requestAuthorization(toShare: [], read: [HKObjectType.workoutType(), HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)])`。系统是否再弹窗以实机为准。
- `authorizationStatus(for:)` 检查写权限。请求完成、无需弹窗、看见自己写的训练、读不到样本都无法说明用户对各项读取的选择。受限历史、锁屏、权限变化、尚未同步和用户删除都可能造成不可用。关闭读取或离开详情清空内存；读取不反向改变按场保存选择。
- 查询前和每次回填前都检查 `store.sessionVerified`、`store.login?.id == store.accounts.ownership.active`、非空非删除账户、`accounts.active.workouts` 内仍有选中的同一记录。排除 `awaitingReview`。请求绑定登录会话、owner、`Workout.id` 和本次打开的代次；切号、退出、切场、退后台时取消并清空，防止 A → B → A 的早期回调覆盖新值。渲染前再用 `SessionReadings.matches(_:activeOwner:)` 检查。

**先定位本场，再查关联。** 以下是供 #9 适配的 iOS 查询片段，未链接到 2A。`verifiedSourceIDs` 必须来自跨设备真机确认的蹲蹲来源白名单，默认空；`workout` 已通过上述归属检查。只取一个标识，要求唯一命中，来源或版本不明时不显示。不要把表端对账使用的 `HKSource.default()` 直接搬到手机：它指当前 App，不能由此推断表端训练在手机上的来源。

```swift
import HealthKit

func matchedWorkout(_ workout: Workout, in health: HKHealthStore,
                    verifiedSourceIDs: Set<String>) async throws -> HKWorkout? {
    guard !verifiedSourceIDs.isEmpty else { return nil }
    let key = HealthWrite.syncIdentifier(workout.id)
    let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier,
                                                 allowedValues: [key])
    let query = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [], limit: 2)
    let hits = try await query.result(for: health)
    guard hits.count == 1, let hit = hits.first,
          verifiedSourceIDs.contains(hit.sourceRevision.source.bundleIdentifier),
          hit.workoutActivityType == .functionalStrengthTraining,
          hit.metadata?[HKMetadataKeySyncIdentifier] as? String == key,
          (hit.metadata?[HKMetadataKeySyncVersion] as? NSNumber)?.intValue == 1 else { return nil }
    return hit
}

func associated(_ type: HKQuantityType, with hit: HKWorkout,
                in health: HKHealthStore) async throws -> [HKQuantitySample] {
    let linked = HKQuery.predicateForObjects(from: hit)
    let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: type, predicate: linked)],
                                        sortDescriptors: [SortDescriptor(\.startDate)])
    return try await query.result(for: health)
}

// Call only after matching the owner, workout ID, type, source and sync version.
// Missing metadata is not proof that the session had no rests.
func totalTimeRests(_ hit: HKWorkout, for workout: Workout) -> [DateInterval]? {
    guard let count = hit.metadata?[HealthWrite.pauseCountKey] as? NSNumber,
          abs(hit.startDate.timeIntervalSince(workout.startedAt)) < 1,
          abs(hit.endDate.timeIntervalSince(hit.startDate) - workout.duration) < 1 else { return nil }
    let events = hit.workoutEvents ?? []
    guard !events.contains(where: { $0.type == .pause || $0.type == .resume }) else { return nil }
    let rests = events.filter { $0.type == .segment }
    guard count.doubleValue == Double(rests.count),
          rests.allSatisfy({ ($0.metadata?[HealthWrite.restSegmentKey] as? NSNumber)?.doubleValue == 1 })
    else { return nil }
    let intervals = rests.map(\.dateInterval).sorted { $0.start < $1.start }
    var cursor = hit.startDate
    for interval in intervals {
        guard interval.duration > 0, interval.start >= cursor, interval.end <= hit.endDate else { return nil }
        cursor = interval.end
    }
    return intervals
}
```

**时间线版本。** `HKMetadataKeySyncVersion` 仍为 1，不能用它区分计时口径。新场的 `HealthWrite.pauseCountKey`（`app.dundun.squats.pauseCountV1`）是休息段数量，含零；每段是携带 `HealthWrite.restSegmentKey`（`app.dundun.squats.restV1`）值 1 的 `.segment`。读取时先验证起止与总时长一致，再检查数量、标记和边界。末段可一直延续到 `endDate`。1 秒内的起止差只用于对照精度，不据此查找训练或移动采样点。尚未实证这些标记能完整同步到手机。

旧版无该键；不推断为零段。旧摘要照常展示，默认省略无法验证的曲线。若单独兼容已确认的旧 2A 数据，只对完整成对的 `.pause` / `.resume` 校验旧有效秒数，禁止将该逻辑用于新场，也不要改写历史。更新 #9 `SessionReadings` 的旧注释、样例和测试：新场横轴 0–40 秒，10–30 秒断开，末尾没有核对的 20 秒。

**喂给 `SessionReadings` 的规则（建议接口：一次加载一场、各项可缺失）。**

| 输入 | 从哪里取 | 失败或异常 |
| --- | --- | --- |
| `workout`, `owner` | 当前已确认的原始摘要和查询开始时的账户。次数只读 `count`，时长只读 `duration` | 换号或归属变化直接丢弃整份结果 |
| `endedAt`, `pauses` | 通过上面的 `totalTimeRests` 校验后传 `hit.endDate` 和实际休息段。横轴与训练总时长均包含休息 | 起止矛盾、标记丢失、事件不完整或重叠时不给曲线；不从摘要反推暂停 |
| `pulses` | `associated(HKQuantityType(.heartRate), …)` → `SessionReadings.Pulse(time: sample.startDate, bpm: sample.quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute())))`，按样本 UUID 去重。样本关联是条件，不另拿训练的 App 来源过滤传感器样本 | 只留 `[开始, 结束)` 内、`[暂停, 恢复)` 外的有效点。无可靠时间线传 `endedAt: nil, pulses: []`。分段、稀疏点、均值和峰值由 #9 处理 |
| `activeKilocalories` | 单独查 `.activeEnergyBurned` 的关联样本，按 UUID 去重，用 `.kilocalorie()` 取值；只累计能明确归属有效区间的活动能量。用该场 `statistics(for:)?.sumQuantity()` 作实机对照，不再加一次 | 无样本、授权不足或跨暂停的区间无法可靠拆分时传 `nil`，不按时间比例估算。真实零值和无读数分开 |
| `healthStatus` | 仍提供按场保存入口；明确的失败或待确认只来自该场的手表状态 | 2A 没有状态通道。无匹配仅提示「暂无本场健康数据」，不要求重新保存；如确需状态，另议只走配对通道、绑定账户与编号的版本化回执 |

分开处理心率和活动能量查询的错误。先到的数据可以先显示，进前台、重新打开或手动刷新时重新查，替换旧值，不轮询或永久缓存。不要按时间邻近、同日、同类运动、总能量或名称模糊匹配。不得改 `Workout`、`WorkoutDelivery`、`/sync`、好友、计分或上传日志来传递读数、健康对象编号和写入状态。

### 正式接线前的真机门槛

1. 在独立 iOS 开发构建上按用户操作授权。对一场已知来自配对手表的新记录，仅用其精确同步标识作诊断查询。比对 `sourceRevision.source.bundleIdentifier` 与本项目实际签名 ID，确认手机能读标识、版本、训练类型和来源，再确定白名单。不要在生产环境把首次命中的任意来源当作可信来源。读不到标识或来源无法确认时，保留摘要并阻塞读数上线；另行验证能否用只经配对通道传来的真实健康 UUID 定位，不允许用时间猜测。
2. 同日三场、同时间段其他来源训练，逐场比对匹配数、事件完整性和关联采样覆盖；验证暂停中结束、核对等待和短场。分开记录从确认保存到手机摘要、健康训练、心率和能量各自首次可见的延迟，观察有无训练先到、样本后到。不要设固定同步时限。
3. 分别只允许一项、拒绝读取训练、撤销、锁屏后解锁、删除本场健康记录、断连重连、切号后旧查询返回、仅恢复云端摘要。无匹配、歧义或权限变化时不能复用旧值。只记录脱敏计数、耗时和通过情况。

Apple 文档：[授权与读取隐私](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data)、[同步标识与版本](https://developer.apple.com/documentation/healthkit/hkmetadatakeysyncidentifier)、[当前 App 来源](https://developer.apple.com/documentation/healthkit/hksource/default%28%29)、[按训练查关联样本](https://developer.apple.com/documentation/healthkit/hkquery/predicateforobjects%28from:%29-5irg9)。这些接口说明不保证特定配对设备的来源映射、样本可见性和到账时间。上面的 Swift 片段已用 Xcode 26.2、iOS 17 部署目标，连同 2A Core 与 #9 的 `SessionReadings` 做类型检查；**手机 HealthKit 读取真机待验**。

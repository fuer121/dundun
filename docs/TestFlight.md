# 蹲蹲 · TestFlight

## 应用记录

[蹲蹲 · TestFlight](https://appstoreconnect.apple.com/apps/6853138454/testflight/ios) 已建档。Apple ID `6853138454`，主应用 `app.dundun.squats`，SKU `dundun-squats-ios`，主要语言为简体中文。Apple Watch 随手机端一起提交。

1. 使用已开通 Apple Developer Program 的账号登录 Xcode → Settings → Apple Accounts。免费 Personal Team 可以调试，无法分发。[Apple 会员注册说明](https://developer.apple.com/cn/help/account/membership/enrolling-in-the-app/)
2. 确认 `project.yml` 中两个目标的 `DEVELOPMENT_TEAM` 都是正式团队 ID。确认两个 App ID 均属于该团队，手机已启用 Sign in with Apple，手表已启用 HealthKit。若标识被占用，先核对归属。

## 归档与上传

在工程根目录执行。两端版本共用 `project.yml` 中的设置。默认工程已配置 Apple 登录。发布前先按[账户与好友说明](Accounts.md#好友)更新服务端，确认支持头像、空昵称初始化、多人竞赛与排行榜。归档前检查生产服务的 `/healthz`：本轮应为 `accountsEnabled: true`、`smsEnabled: false`。如需开放手机号登录，先核对手机号相关的隐私声明。

```sh
xcodegen generate
swift test
npm test --prefix Server
xcodebuild -project DunDun.xcodeproj -scheme DunDun -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath .derived \
  -archivePath .build/testflight/DunDun.xcarchive -allowProvisioningUpdates archive
```

### 仅限内部测试

确认归档成功后执行下列命令，仅向 TestFlight 内部测试上传。构建号由 Xcode 管理，以 App Store Connect 显示为准。1.0（1）属于此类构建，只能分配给「蹲蹲内测」等[内部测试组](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/)。

```sh
plutil -insert testFlightInternalTestingOnly -bool YES \
  -o .build/testflight/Internal.plist scripts/TestFlight.plist
xcodebuild -exportArchive -archivePath .build/testflight/DunDun.xcarchive \
  -exportOptionsPlist .build/testflight/Internal.plist -exportPath .build/testflight/Upload \
  -allowProvisioningUpdates
```

### 外部测试

2026-12-29 已上传 1.0（4），包含好友查找和昵称未保存时的提示修复。1.0（5）已用于内测，未包含上述昵称修复。以下为后续外测构建示例：先完成上面的工程配置和测试，选用未使用的构建号，使用原始 `scripts/TestFlight.plist`。手机端和手表端共用同一构建号。

```sh
: "${build_number:?请先指定未使用的构建号}"
archive_path=".build/testflight/DunDun-1.0-${build_number}.xcarchive"
xcodebuild -project DunDun.xcodeproj -scheme DunDun -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath .derived \
  -archivePath "$archive_path" -allowProvisioningUpdates \
  CURRENT_PROJECT_VERSION="$build_number" archive
xcodebuild -exportArchive -archivePath "$archive_path" \
  -exportOptionsPlist scripts/TestFlight.plist \
  -exportPath ".build/testflight/Upload-${build_number}" -allowProvisioningUpdates
```

1. 在 TestFlight → 测试信息中填写描述、测试员可见的反馈邮箱及审核联系人。电话须以 `+` 和国家或地区代码开头。联系方式只填在 App Store Connect 中。
2. 勾选「需要登录」，在审核备注写明 Apple 登录、首次填写昵称和选择头像、手表校准、训练保存及手机查看记录的步骤。
3. 在 iOS 构建版本中打开已处理完成的构建，保存「测试内容」。添加「蹲蹲外测」群组，按提示提交 TestFlight App 审核。确认状态已从「准备提交」变为「等待审核」或「正在审核」。
4. 审核通过后，按计划通过邮箱或公开链接[邀请外部测试员](https://developer.apple.com/cn/help/app-store-connect/test-a-beta-version/invite-external-testers/)。如未勾选自动通知，需手动分发。

## 测试版描述

蹲蹲用 Apple Watch 识别深蹲动作并计数。训练结束后可以校对次数，在配对的 iPhone 上查看每天的记录、调整目标和查看趋势。首次使用需在 iPhone 用 Apple 登录并保存昵称和头像。完善资料后自动备份训练摘要和每日目标，可添加好友并参加 2 至 4 人的 7 天挑战。需要 iOS 17 或更高版本，以及已配对、运行 watchOS 10 或更高版本的 Apple Watch。

## 本次测试重点

1. 在 iPhone 的 TestFlight 中安装蹲蹲，确认手表端也已安装。先在手机用 Apple 登录，检查昵称为空时不能提交，选择头像或上传照片并填写昵称，保存后进入训练页。在手表点「首次校准」，允许体能训练权限，双手贴胸，站稳后完成 3 次深蹲。校准不计入训练。
2. 开始训练后数一组动作，试试放下手腕、暂停和继续。结束后先记下自动次数，再核对、调整并保存。检查手机当天的次数和时长。
3. 手机暂时断开时，在手表保存一组。重新连接并打开两端，确认记录只出现一次。在手机修改每日目标，确认手表同步组数和每组次数。
4. 在「我的 → 账户管理」修改头像与昵称。确认自动备份并核对训练记录和目标，退出后应回到登录页，重新登录验证资料和记录。使用专门的测试账户验证注销，注销会永久删除该账户的数据。
5. 双方保存昵称后即可查找好友。其中一人在「好友管理」复制蹲蹲号，另一人用完整的 9 位蹲蹲号查找，核对头像和昵称，申请并接受后检查私人备注。无进行中的比赛时进入好友页应显示排行榜。发起双人赛并接受后重新进入好友页，应显示竞赛，核对每日与累计次数；检查昵称前的头像。确认新版新注册的两个账户成为好友后自动上榜，切换今日、本周、本月核对成绩。从「…」退出，刷新双方榜单确认互不可见；旧账户未加入时确认不会因重新登录自动上榜，主动加入后再核对成绩。
6. 发起人另邀三位互非好友的用户参加四人赛。三人接受邀请后，由发起人开赛。通过赛内「+」发送好友申请，检查通过前发送者看不到接收者的头像和蹲蹲号，通过后好友列表显示完整资料。

旧版 1.0（2）可在保存昵称前复制蹲蹲号。此时别人搜不到该号码，本人打开「我的好友」也可能看到「暂时无法连接」。请在该号码所属手机的「我的 → 账户管理 → 昵称」填写并保存新昵称，再从另一账号查找。若旧版曾关闭「允许通过蹲蹲号找到我」，还需本人重新开启。

遇到问题请通过 TestFlight 反馈，附上手表型号、系统版本、操作步骤；计数问题请注明实际次数和修改前的自动次数。

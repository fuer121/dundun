# 蹲蹲 · TestFlight

## 首次发布

1. 使用已开通 Apple Developer Program 的账号登录 Xcode → Settings → Apple Accounts。免费 Personal Team 可以调试，无法分发。[Apple 会员注册说明](https://developer.apple.com/cn/help/account/membership/enrolling-in-the-app/)
2. 确认 `project.yml` 中两个目标的 `DEVELOPMENT_TEAM` 都是正式团队 ID。如有改动，运行 `xcodegen generate`。确认两个 App ID 均属于该团队，手表 App ID 已启用 HealthKit。若标识被占用，先核对归属。
3. 在 [App Store Connect](https://appstoreconnect.apple.com/apps) 中查找 `app.dundun.squats`。没有记录时[新建一个 iOS App](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/)，名称建议「蹲蹲」，主要语言为简体中文，SKU 建议 `dundun-squats-ios`。Apple Watch 随手机端一起提交，无需单独建 App。

## 归档与上传

在工程根目录执行。首次切换团队后重新归档，两端的版本和构建号共用 `project.yml` 中的设置。

```sh
swift test
xcodebuild -project DunDun.xcodeproj -scheme DunDun -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath .derived \
  -archivePath .build/testflight/DunDun.xcarchive -allowProvisioningUpdates archive
```

确认归档成功后执行下列命令，Xcode 会用归档对应的团队进行分发签名并上传。构建号由 Xcode 管理，以 App Store Connect 显示为准。

```sh
xcodebuild -exportArchive -archivePath .build/testflight/DunDun.xcarchive \
  -exportOptionsPlist scripts/TestFlight.plist -exportPath .build/testflight/Upload \
  -allowProvisioningUpdates
```

在 App Store Connect → 蹲蹲 → TestFlight 等待处理完成。先添加到[内部测试组](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/)，由有权限的团队成员安装。向团队以外的人分发时，需要配置外部测试组、填写真实的反馈邮箱和审核联系人，并按提示提交 Beta 版审核。

## 测试版描述

蹲蹲用 Apple Watch 识别深蹲动作并计数。训练结束后可以校对次数，在配对的 iPhone 上查看每天的记录、调整目标和查看趋势。无需登录。需要 iOS 17 或更高版本，以及已配对、运行 watchOS 10 或更高版本的 Apple Watch。

## 本次测试重点

1. 在 iPhone 的 TestFlight 中安装蹲蹲，确认手表端也已安装。在手表点「首次校准」，允许体能训练权限，双手贴胸，站稳后完成 3 次深蹲。校准不计入训练。
2. 开始训练后数一组动作，试试放下手腕、暂停和继续。结束后先记下自动次数，再核对、调整并保存。检查手机当天的次数和时长。
3. 手机暂时断开时，在手表保存一组。重新连接并打开两端，确认记录只出现一次。在手机修改每日目标，确认手表同步组数和每组次数。

遇到问题请通过 TestFlight 反馈，附上手表型号、系统版本、操作步骤；计数问题请注明实际次数和修改前的自动次数。

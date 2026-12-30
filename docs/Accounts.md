# 蹲蹲账户与备份

iPhone 打开时验证登录状态。未登录或会话失效时显示登录页，验证失败时可重试或退出。默认工程启用 Apple 登录，不含微信 SDK。Apple、微信和手机号各自独立，不按昵称或设备合并。手表收到手机同步的资料完成状态后才能开始校准或训练，离线时沿用最近同步的状态。

## 个人资料

首次登录或仍使用系统占位昵称时，昵称输入框为空。从黑猩猩（默认）、企鹅、鲨鱼、蜜蜂、毛毛虫、青蛙、公鸡和山羊中选择头像或从相册上传照片，填写昵称并保存后进入训练页。在「我的 → 账户管理」可复制 9 位蹲蹲号，点「头像与昵称」编辑。昵称支持 1–16 个文字、数字、空格、短横线、下划线或间隔号，至少有一个文字或数字。昵称可重复，蹲蹲号由服务器随机分配且在现有账户中唯一，不能用作登录凭证。

首次启动新版服务时为已有账户补齐 `profiles`，新账户登录时分配。`/session` 和 `/sync` 返回当前账户的 `profile`。`POST /profile` 需要有效会话，仅按令牌确定账户，接受 `nickname`、`revision` 和可选的 `avatar`；资料版本冲突返回 409。省略头像沿用原值。头像为 `momo`、`penguin`、`shark`、`bee`、`caterpillar`、`frog`、`rooster`、`goat` 或 `data:image/jpeg;base64,` 加 256 × 256 的 JPEG（图片最多 48 KiB）。相册照片在本机居中裁剪、重编码，原件不上传。未填写昵称的账户调用 `/sync` 和 `/friends` 返回 403。升级服务时只清空从未编辑过的系统占位昵称。注销时级联删除资料。没有公开查询接口。

## 好友

登录并完善资料后，从底栏「好友」进入竞赛、排行榜或好友管理。新老账户完善资料后默认可被查找。在「好友管理」可复制自己的蹲蹲号。点右上角「添加好友」，输入对方完整的 9 位蹲蹲号即可查看头像和昵称并申请。发送申请后，接收方能看到发送者的头像、昵称和蹲蹲号，不共享训练明细或登录资料。点好友行的「…」可备注、发起竞赛或删除好友。下拉刷新或回到前台获取最新列表。注销会自动清除好友关系。

`POST /friends` 需要登录。`action` 为 `list`、`search` / `request`（字符串 `number`），或 `accept` / `reject` / `cancel` / `remove`（关系标识 `link`）。每个账户每分钟最多查找及申请合计 20 次。每对用户最多存在一条关系；只有接收人可接受或拒绝，发起人可撤回，任一好友可解除关系。`remark` 传 `link` 和仅自己可见的 `remark`，最多 24 个 Unicode 标量，留空清除。删除关系时双方备注一并清除。过期或冲突操作返回 409。

新版客户端不提供查找开关。旧表 `discoverable` 仅记录主动开启的账户，升级后不再作为查找条件。为兼容旧客户端，仍返回 `discoverable`，并接受 `visibility`（布尔 `enabled`）；升级后旧客户端明确关闭查找的账户会记录在 `search_opt_out`，重新开启即移除。

部署时一并更新 `Server/server.js`、`Server/friends.js`、`Server/challenges.js`、`Server/races.js`、`Server/competition.js`，沿用 Nginx 的 `/friends` 路由。启动时自动创建新表和索引。旧服务不返回 `races` 和 `ranking` 时，客户端只提供原有好友操作和双人赛。

本地联调可在同一个模拟服务下使用本地测试账户和模拟手机号账户，先完善前者的资料并复制号码，再切换到后者完善资料并申请，切回前者接受。

## 7 天好友竞赛

在「好友 → 竞赛 → 发起竞赛」选 1 至 3 位好友，含自己共 2 至 4 人。邀请 7 天内有效。比赛按北京时间的 7 个自然日计算，开赛当日为第 1 天，每天零点换日，第 7 天结束时结算。例如周一 23:10 开赛，周一只计 23:10 起的训练，次周一零点结算。只统计开始时间在本轮内、开始时间不晚于同步时间且截止前首次同步的训练确认次数。插入训练与计分共用 SQLite 事务，重复记录不计分。离线逾期补传仅备份，不改成绩。参赛者可见彼此的昵称、每日次数、累计次数和名次；同分并列。多人赛不会向非好友显示蹲蹲号。

- 双人赛：`invite`、`join`、`dismiss` 均传 `link`，后两项还需传邀请的 `round`。每对好友同一时间仅一轮，受邀方接受即开赛。双方都可在开始前取消邀请。结果保留到下一次邀请或解除好友关系。
- 多人赛：`createRace` 传 2 或 3 个不同的好友关系 `links`，每人可同时发起至多 10 场未结束的多人赛。`joinRace`、`leaveRace`、`startRace` 均传 `round`。至少一位好友接受后，发起人手动开赛，所有未接受的邀请随即失效。开赛前受邀方可拒绝或退出，发起人可取消。与发起人解除好友关系会移除该成员及其分数。只剩发起人时解散，结束后结果可查 7 天。

新赛程按每条合格训练的开始日期记入当天次数和总数，`challenge.myDays`、`challenge.theirDays` 和多人赛 `members[].days` 均从第 1 天到第 7 天排列。升级前已开赛的场次保留原截止时间和总成绩，不能还原的日明细不补算。竞赛结束后，点「查看结算」可重看总排名、七天明细及个人结算效果。全员同分为平局，并列最高或最低时分别共享胜利或惜败效果。

同场已接受邀请的成员可从名字旁的「+」互发申请，无需输入蹲蹲号。`requestRacer` 传 `round` 和成员的本轮 `contact.ticket`，共用好友申请限额。`contact.state` 为 `available`、`outgoing`（灰色加号）或 `incoming`（可接受对方的申请），已是好友则无此字段。收到申请的人可以看到发送者的头像、昵称和蹲蹲号。通过前，赛内申请不会向发送者提供接收方的头像和蹲蹲号。

「好友管理」点好友名展开历史交手战绩。`history` 含 `wins`、`losses`、`draws`，每场结束后按双方总次数比较，多人赛分别为每对成员记一条。历史独立于单场详情保留，重赛、详情过期、删除后重新添加好友均不重复计数；注销账户时级联删除相关战绩。已被旧版本覆盖或清理的历史无法恢复。

## 好友排行榜

「好友 → 排行榜」只展示自己和同样已加入的好友。可在周期旁的「…」退出，退出后双方都看不到彼此的榜单成绩，不影响竞赛。重新加入后，按训练开始时间汇总已同步次数。今日、本周（周一开始）、本月统一按北京时间计算，客户端切换周期，同分并列。删除好友后，双方不再互相展示。

新版在 `/login` 携带 `rankingByDefault: true`，只在首次创建账户时默认加入。沿用 `ranking_members`，不回填历史账户；旧版注册或没有加入记录的账户需主动加入。`/friends` 兼容 `action: "ranking"` 和布尔值 `enabled`，退出后返回 `ranking: false` 和空 `board`。重新登录、重启、重新添加好友均不重置选择。

先更新服务端，再发布客户端。1.0（5）没有加入入口，未加入的用户会看到榜单不可用，需使用带加入入口的版本。回退时保留成员表和双向过滤，不能恢复忽略退出选择的全员榜单。

## 本地体验

![模拟器：登录、完善资料、选择头像和个人页](Login-Local.png)

使用 Node.js 24.12，项目根目录运行：

```sh
npm ci --prefix Server
npm test --prefix Server
node Server/simulator.js
```

在 Xcode 选 `DunDun-LocalAccounts` 和 iPhone 模拟器。同意协议后选择本地测试账户。确认空昵称无法提交；选头像、填写昵称并保存。修改目标、编辑头像和昵称，确认自动备份，退出后检查回到登录页，再登录验证恢复。测试服务只监听 127.0.0.1:8787，重启即清空内存数据库。模拟器独立使用 accounts-simulator.json，勿搭配 -demo。正式服务没有模拟登录入口。

## 手机号登录（+86）

2026-12-24：阿里云号码认证和短信认证均已开启。ECS 已预设赠送签名「恒创联众」、登录/注册模板 `100001`、注销时验证绑定手机号模板 `100005`，已生成号码摘要密钥。服务端仍为 `SMS_ENABLED=0`，号码摘要密钥已备份至 Mac 登录钥匙串（服务 `app.dundun.squats.production`，账户 `SMS_ID_KEY`）并回读核对。单号 HTTPS 联调已通过：真实短信收取、验证码核验、首次建号和退出均成功。数据库确认对应账户 1 个、剩余会话 0 个。临时页面与配置已清理，公网入口关闭，iPhone App 真机联调待完成。账户页读取 `/healthz` 的 `smsEnabled`。开启后会自动展示手机号入口，Apple、微信和手机号各自独立。仅在验证码验证通过后创建账户。同一号码再次登录复用原账户，注销后重建会获得新 ID。

北京 ECS 已绑定 `DunDunSmsRole`，`SMS_ROLE` 同名。唯一权限策略 `DunDunSmsVerifyOnly` 仅允许下述两项操作。`dundun-imds.service` 开机设置 iptables，限制 `100.100.100.200:80` 仅供本机 root 和 dundun 访问，并阻止转发。重置防火墙后需重启该单元并复核规则。已用 dundun 身份通过官方 SDK 获取 IMDSv2 临时凭据，实测 nginx 用户无法连接元数据服务。

本地用 `DunDun-LocalAccounts` 和 `node Server/simulator.js`，输入虚构的 11 位大陆手机号，点击获取验证码后使用 `246810`，不发短信。模拟服务不部署。生产环境使用阿里云号码认证服务的短信认证，由服务商生成并验证 6 位数字。验证码 5 分钟有效，最多试 5 次，成功即失效。登录和注销分场景，注销还需已登录会话及相同号码。每号间隔 60 秒，滚动 24 小时每号最多 5 次、全站 100 次，失败发送也计入。Nginx 对 `/sms` 另按 IP 限速。

开通前核对短信认证服务协议、资费和预算；选择支持 `code`、`min` 参数的签名及登录、注销验证模板。ECS 实例角色只需 `dypns:SendSmsVerifyCode`、`dypns:CheckSmsVerifyCode`，共用机器要限制其他进程访问角色。设置 `SMS_ROLE`、`SMS_SIGN`、`SMS_LOGIN_TEMPLATE`、`SMS_DELETE_TEMPLATE`。`SMS_ID_KEY` 使用独立 32 字节随机值的小写十六进制形式，安全备份，不能随部署重置，否则同号无法匹配原账户。数据库存储带密钥的号码摘要和验证请求状态，不存明文号码、验证码。

单号联调：`SMS_ENABLED=pilot`，`SMS_PILOT_SUBJECT` 为使用 `SMS_ID_KEY` 解码后的密钥计算的 HMAC-SHA256（输入 `+86` 拼接 11 位号码，输出小写十六进制），`SMS_PILOT_UNTIL` 为不超过未来 10 分钟的 Unix 毫秒时间戳。只允许该号码登录，滚动 24 小时内最多发起一次，失败也占用额度。到期拒绝发码和核验。`/healthz` 仍返回 `smsEnabled:false`，联调用 `/sms` 和 `/login`，验证成功会创建或复用真实账户。结束后删除两项 `SMS_PILOT_` 配置，恢复 `SMS_ENABLED=0` 并重启。

[阿里云短信认证 API 计费](https://help.aliyun.com/zh/pnvs/product-overview/product-pricing/)（2026-12-24 核对）：月用量不超过 1,000 次时按 0.06 元/次，按运营商回执计费，核验免费。

正式开放时，在 `/etc/dundun/account.env` 设置 `SMS_ENABLED=1` 后执行下文的 `--check` 和服务重启。检查仅覆盖配置及 SDK 初始化，仍需实测接收、登录和注销。关闭时设为 `0` 并重启，手机号用户将无法重新登录或验证注销。

## 仅使用 Apple 登录

2026-12-24：主 App ID 已开通，ECS 已启用 Apple 登录（`ASSOCIATION_ONLY=0`）。`DunDun Apple Login` 密钥仅关联手机主应用；本机备份目录为 `~/Library/Application Support/DunDun/Signing/`，文件模式 0600。已核对签名和描述文件中的 `com.apple.developer.applesignin` 为 `Default`。公网服务检查通过，Apple 对无效测试码返回 `invalid_grant`；真实用户授权、建号和恢复仍需 iPhone 验证。

为手机 App ID `app.dundun.squats` 开启 Sign in with Apple，使用独立的主 App ID，并更新签名描述文件。创建关联此主 App ID 的 Sign in with Apple 密钥。只在服务端配置私钥和 Key ID。原生登录使用 Bundle ID 作为客户端标识，无需微信 SDK、微信回调或 Associated Domains。

```sh
python3 scripts/accounts.py --apple-only https://dundun.facemirror.top
```

保留 `WX_APP_ID` 和 `WX_APP_SECRET` 为空，其他服务配置及上线检查见下文。默认的 `xcodegen generate` 使用 `project.yml` 中的 Apple 登录配置。只有在覆盖默认服务地址时才需要上面的脚本。

真机验证时先取消一次授权，再授权并记录账户 ID。确认自动备份后，退出并重新登录，核对账户 ID 和训练数据。使用专用测试账户验证注销和 Apple 授权撤销。服务端 `apple.test.js` 使用临时密钥和模拟的 Apple 响应，不会访问真实 Apple 账户。

## 同时启用 Apple 和微信

1. 在微信开放平台为 iOS 应用配置包名、微信登录权限、Universal Link。在 Apple Developer 为手机 App ID 开通 Sign in with Apple、Associated Domains 并更新描述文件。域名的 `/.well-known/apple-app-site-association` 中为正确的 `TeamID.BundleID` 配置回调路径（含子路径）。
2. 服务端设置 `WX_APP_ID`、`WX_APP_SECRET`、`APPLE_CLIENT_ID`（手机 Bundle ID）、`APPLE_TEAM_ID`、`APPLE_KEY_ID`、`APPLE_KEY_FILE`（仅服务进程可读的 p8 路径）、`DB_FILE`（持久化绝对路径）。密钥不要放到客户端或仓库。`node Server/server.js` 默认监听 127.0.0.1:8787。用 HTTPS 反向代理转发 POST /login、/sms、/session、/profile、/friends、/sync、/logout、/delete；限制请求频率与体积，禁记授权码、请求体和 Authorization。仅支持单实例 SQLite。
3. 将下面示例换为真实公开配置。脚本校验微信 SDK 压缩包，生成本地工程、签名能力和回调配置。每次修改 project.yml 后重新运行。不要提交生成的带环境配置的工程；恢复普通工程用 `python3 scripts/accounts.py --disable`。

```sh
python3 scripts/accounts.py https://api.example.org wx1234567890abcdef https://example.org/wechat/
```

4. 用 `DunDun` 真机测试两种登录、拒绝授权、取消、后台返回、同账号换机、手表离线跨账号补发、离线补传、注销后重登。发布前完善运营主体、联系方式、隐私政策和商店数据收集声明，配置生产数据库备份、保留和删除策略。

## 数据规则

- 旧版记录及偏好归游客。登录不会自动迁移。选择迁移会移走游客记录，并将相应时段晚到的训练归入该账户。配对手表按手机下发的身份时间线筛选今日次数；离线时可能暂时显示旧进度。请勿把时间线视为多用户共享设备的安全边界。
- 手表收到换号、退出或训练权限失效的通知后，停止本场采集并隐藏详情。切回开练账户核对保存；未保存的核对页只保留在当前进程。已存手表的场次和待传标记一起落盘。
- 新手表在配对消息中另附开练时的账户和登录时刻（`identity`），不进入云端训练摘要。手机按训练开始时间核对。身份不一致时，仅开练账户在手机「训练」页可核对，确认前不进手机统计和备份；手机缺少该账户档案时先留在手表待传。手表收到更新后的账户时间线后，冲突场次先排除在今日进度之外。本人确认后，手机随该账户的时间线下发已确认的冲突场次编号，手表恢复累计，已开练的场次保持原进度基数。已注销的登录时段不再入账。旧手表未附身份、旧手机忽略身份时，仍按手机时间线处理；两端均更新后才有离线冲突核对。
- 手机首次收到训练或待核对记录时，保存成功才回执。相同编号、内容和归属的重传只补回执；已注销账户的晚到记录只通知手表停止重发。两者都不重写手机存档，也不触发云备份。同编号内容或归属冲突、消息格式错误、手机写入失败时不回成功，手表保留待传；手表收到回执但写入失败时也会重试。
- 手机回执与云备份独立。只有新入账的当前账户训练才直接触发备份，其他账户的训练等本人重新登录，待核对记录等本人确认。手机重启后从已保存的训练和备份清单找出未完成的场次。云端响应漏掉本批记录、同编号内容不一致或本机写入失败时，不更新备份清单；下次同步仍用原编号重试。
- 登录并完善资料后自动备份，旧版关闭过备份的账户同样适用。首次同步拉取历史，前台、训练落盘和偏好变更时重试。每批最多 500 场，按账户和 UUID 去重，开始时间以 Swift Date 参考时间（2001-01-01 UTC）为基准，单位秒。偏好以最后提交的修改为准。同步响应返回全量历史，适合小规模内测。成绩使用允许手动校正的确认次数，适合好友间比较。
- 会话保存在本机钥匙串，服务只存令牌摘要，活跃时续期，闲置 30 天失效。退出立即移除本机凭据并尝试撤销服务端会话。离线退出时远端会话可能保留至过期。注销要求同身份再次授权，删除云端账户及本机对应记录，不远程擦除其他设备或手表文件。

## 北京 ECS 部署

2026-12-24 已验证 `dundun.facemirror.top` 的 Cloudflare A 记录（仅 DNS）、公网 HTTPS、健康检查及 Apple CDN 中的 `/wechat/*` 关联文件。ECS 已启用 `dundun-acme.conf` 和 `dundun-https.conf`。保留 HTTP-01 验证目录 `/var/lib/dundun-acme`。首张证书到期日为 2027-03-24，`certbot-renew.timer` 已启动，模拟续期通过，续期后执行 `nginx -t && systemctl reload nginx`。未绑定证书联系人邮箱。

微信个人主体当前只能进入个人测试型移动应用创建页，要求有关联的同主体合资格小程序，限 100 人。暂无可关联小程序，未取得 AppID。微信登录保持关闭。

现有站点占用 8787，蹲蹲使用 `127.0.0.1:18787`。程序在 `/opt/dundun`，服务为 `dundun.service`，由独立的 `dundun` 系统用户运行。数据库位于 `/var/lib/dundun/accounts.sqlite`。配置文件 `/etc/dundun/account.env` 仅 root 可读，模板见 `Server/deploy/account.env.example`。不要用模板覆盖已有生产配置。模拟器服务不部署。

备用模式 `ASSOCIATION_ONLY=1`：只提供 `/healthz` 和 `/.well-known/apple-app-site-association`，所有账户请求返回 503。健康检查返回的 `accountsEnabled` 表示登录开关，不能代替真实授权测试。独立 HTTPS 站点参考 `Server/deploy/nginx.conf`，替换主机名、证书路径后检查 Nginx 配置。微信回调和 API 建议分别使用同一域名的 `/wechat/` 和根路径。公网检查：

```sh
node Server/deploy/verify.js https://dundun.facemirror.top https://dundun.facemirror.top/wechat/
```

启用登录前，将 Apple 私钥放至 `/etc/dundun/apple.p8`（root:dundun，0640），填写实际平台配置。在 ECS 上以 root 运行 `node --env-file=/etc/dundun/account.env /opt/dundun/server.js --check`。检查仅验证格式与私钥可读取性。通过后将 `ASSOCIATION_ONLY=0`，执行 `systemctl restart dundun`，检查 `curl -fsS http://127.0.0.1:18787/healthz`，然后做两种真机登录及注销测试。如需临时关闭登录，恢复 `ASSOCIATION_ONLY=1` 并重启蹲蹲服务。

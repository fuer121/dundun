import SwiftUI
import AuthenticationServices

struct AccountRow: View {
    var body: some View {
        NavigationLink { AccountView() } label: { Text("账户管理") }.buttonStyle(PillStyle())
    }
}

struct SessionCheck: View {
    @EnvironmentObject private var store: WorkoutStore

    var body: some View {
        VStack(spacing: Spacing.related) {
            if let message = store.accountMessage, !store.syncing, !store.busy {
                Text("暂时无法获取个人资料").font(.heading(20))
                Note(message)
                Button("重新加载") { store.syncAccount(checkSession: true) }.buttonStyle(PillStyle(fill: .volt))
            } else {
                ProgressView("正在获取个人资料…")
            }
            Button("退出登录") { store.signOut() }.frame(minHeight: 44)
        }.padding(Spacing.page)
    }
}

struct LoginView: View {
    @EnvironmentObject private var store: WorkoutStore
    @State private var agreed = false
    @State private var waiting = false

    var body: some View {
        Page(title: "登录") {
            VStack(alignment: .leading, spacing: Spacing.related) {
                Note("首次登录自动创建账户，不同登录方式对应独立账户。完善资料后，训练摘要和每日目标会自动备份到云端。")
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) { consent; documents }
                    VStack(alignment: .leading, spacing: 0) { consent; documents }
                }.font(.footnote)
                if AccountAPI.endpoint != nil {
                    AuthorizationOptions(provider: nil, waiting: $waiting).disabled(!agreed)
                } else {
                    Note("此版本未配置登录服务，请安装支持登录的版本。")
                }
                if store.busy || waiting { ProgressView("正在授权…") }
                if let message = store.accountMessage { Note(message) }
            }
        }
        .disabled(store.busy || waiting)
    }

    private var consent: some View {
        Button { agreed.toggle() } label: {
            HStack(spacing: Spacing.inline) {
                Image(systemName: agreed ? "checkmark.square.fill" : "square")
                    .font(.title3).foregroundStyle(agreed ? Color.volt : Color.muted)
                Text("我已阅读并同意").foregroundStyle(Color.ink)
            }.frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("我已阅读并同意用户协议和隐私政策")
        .accessibilityValue(agreed ? "已勾选" : "未勾选")
    }

    private var documents: some View {
        HStack(spacing: 0) {
            NavigationLink("《用户协议》") { AccountDocument(title: "用户协议") }
            Text("和").foregroundStyle(Color.muted)
            NavigationLink("《隐私政策》") { AccountDocument(title: "隐私政策") }
        }.frame(minHeight: 44)
    }
}

private struct AccountView: View {
    @EnvironmentObject private var store: WorkoutStore
    @State private var copied = false
    @State private var confirmLogout = false
    @State private var confirmImport = false
    @State private var deleting = false
    @State private var waiting = false
    private var guestCount: Int { store.accounts.profiles[""]?.workouts.count ?? 0 }

    var body: some View {
        Page(title: "账户管理") {
            if let login = store.login {
                VStack(spacing: 0) {
                    if let member = store.accounts.active.member {
                        NavigationLink { MemberEditor(session: login, member: member) } label: {
                            HStack(spacing: Spacing.related) {
                                MemberAvatar(value: member.avatar).frame(width: 44, height: 44)
                                MenuRow(title: "头像与昵称", value: member.nickname)
                            }
                        }.disabled(deleting)
                        Button {
                            UIPasteboard.general.string = member.number
                            copied = true
                        } label: {
                            MenuRow(title: copied ? "已复制" : "蹲蹲号", value: member.number, symbol: "doc.on.doc")
                        }.task(id: copied) {
                            if copied { try? await Task.sleep(for: .seconds(2)); copied = false }
                        }
                    } else if store.syncing {
                        ProgressView("正在获取个人资料…")
                    } else {
                        Button("重新获取个人资料") { store.syncAccount(checkSession: true) }
                    }
                    MenuRow(title: "登录方式", value: login.provider == "phone" ? "手机号" : (login.provider == "apple" ? "Apple" : "微信"), symbol: nil)
                }
                if deleting {
                    VStack(alignment: .leading, spacing: 12) {
                        Subhead(title: "再次授权以永久注销")
                        Note("注销将删除账户、云端备份和本机该账户的记录，无法撤销。手表上的本地文件和其他离线设备不会被远程抹除。")
                        AuthorizationOptions(provider: login.provider, waiting: $waiting)
                        Button("取消注销") { deleting = false }.buttonStyle(PillStyle())
                    }
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Subhead(title: "云备份", code: "BACKUP")
                        let profile = store.accounts.active
                        let pending = profile.pendingBackupCount
                        MenuRow(title: "云端已备份", value: "\(profile.workouts.count - pending) 场", symbol: nil)
                        if pending > 0 {
                            Note("已存手机，\(pending) 场待备份。")
                        }
                        if store.syncing { ProgressView("正在同步…") }
                        else if let message = store.backupMessage { Note(message) }
                        Button("立即同步") { store.syncAccount() }.buttonStyle(PillStyle(fill: .volt)).disabled(store.syncing)
                        if guestCount > 0 {
                            Button { confirmImport = true } label: { MenuRow(title: "迁移游客记录", value: "\(guestCount) 场") }
                        }
                    }
                    VStack(spacing: 0) {
                        Button { confirmLogout = true } label: { MenuRow(title: "退出登录") }
                        Button { deleting = true } label: { MenuRow(title: "注销账户") }
                    }
                }
            }
            if store.busy || waiting { ProgressView("正在授权…") }
            if let message = store.accountMessage { Note(message) }
            VStack(spacing: 0) {
                ForEach(["用户协议", "隐私政策"], id: \.self) { title in
                    NavigationLink { AccountDocument(title: title) } label: { MenuRow(title: title) }
                }
            }
        }.buttonStyle(.plain)
        .disabled(store.busy || waiting)
        .navigationBarBackButtonHidden(store.busy || waiting)
        .confirmationDialog("退出后需重新登录才能使用蹲蹲。未备份的数据仅留在本机。", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) { store.signOut() }
        }
        .confirmationDialog("将游客记录移入当前账户并自动备份？", isPresented: $confirmImport, titleVisibility: .visible) {
            Button("迁移记录") { store.importGuestWorkouts() }
            Button("取消", role: .cancel) {}
        }
    }
}

struct AccountDocument: View {
    let title: String
    #if WECHAT
    private let identityNotice = "登录时，蹲蹲通过微信或 Apple 验证身份。微信授权由微信 SDK 处理。"
    #else
    private let identityNotice = "登录时，蹲蹲通过 Apple 验证身份，无需提供姓名或邮箱。"
    #endif

    var body: some View {
        Page(title: title) {
            if title == "用户协议" {
                Text("蹲蹲用于个人运动记录，计数仅供参考。请使用自己的账户，妥善保管登录设备，不要冒用他人身份或上传虚假数据。你可以随时退出登录，或在账户页重新授权后永久注销账户。")
                    .lineSpacing(6)
            } else {
                section("本机训练", "在 iPhone 登录并完善资料后，即可开始训练。手表在校准和训练期间处理腕部动作，通过体能训练会话在放下手腕时持续计数。训练记录默认保存在手表和配对的 iPhone 上。原始动作轨迹和校准参数不会上传到服务器。")
                section("Apple 健康", "体能训练会话用于垂腕计数。手表随训练保留暂停区间。另行开启按场保存并授权后，手表将新确认保存的深蹲和本场暂停区间写入健康，按授权采集本场心率和活动能量，并按训练编号核对写入结果。不导入其他运动。暂停区间、健康读数和写入状态不进入蹲蹲云备份、好友或竞赛。关闭后不再写入，已有健康记录可在「健康」中管理。")
                section("登录与账户", "\(identityNotice)若选择手机号登录，手机号和验证码由阿里云号码认证服务核验，蹲蹲数据库仅保存号码摘要，不保存明文号码或验证码。服务器保存平台用户标识、账户 ID 和会话令牌摘要，以验证身份。昵称、头像和蹲蹲号随账户保存。自选头像仅上传所选照片裁剪压缩后的图片。")
                section("云备份", "登录并完善资料后，服务器自动备份训练 ID、开始时间、时长、确认次数、自动次数、动作一致性和每日目标，用于同步和恢复。游客记录仅在你确认迁移后备份。")
                section("好友与申请", "蹲蹲不读取手机通讯录。服务器保存好友申请、好友关系和仅自己可见的备注。完善资料后，其他已登录并完善资料的用户可以输入你完整的 9 位蹲蹲号，查看你的头像和昵称并申请加好友。发送申请后，对方能看到你的头像、昵称和蹲蹲号。成为好友后，双方能看到彼此的这些资料。")
                section("竞赛与排行榜", "服务器保存邀请、竞赛成绩和交手胜负。参赛者可见彼此的昵称、本轮每日次数、累计次数和排名。同场参赛者可向你发送好友申请，通过前不会因此看到你的头像和蹲蹲号。好友可查看双方的历史交手战绩。新版新注册账户默认加入好友排行榜。仅已加入的好友可互相查看今日、本周、本月已同步的累计次数。可在「好友 → 排行榜」加入或退出。退出或删除好友后不再互相展示。竞赛和排行榜均不分享训练明细。")
                section("退出与删除", "退出后，该账户的本机记录和云端数据会保留。在「账户管理」选择「注销账户」并重新授权，可删除账户、云端数据和这台 iPhone 上该账户的记录。手表和其他设备的本地文件不会被远程抹除。")
            }
        }
    }

    private func section(_ heading: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Subhead(title: heading)
            Text(body).lineSpacing(6)
        }
    }
}

private struct AuthorizationOptions: View {
    @EnvironmentObject private var store: WorkoutStore
    // A signed-in account may only reauthorize with its original provider.
    let provider: String?
    @Binding var waiting: Bool
    @State private var smsEnabled = false
    @State private var nonce = ""
    private var deleting: Bool { provider != nil }

    var body: some View {
        VStack(spacing: Spacing.related) {
            if smsEnabled {
                PhoneLoginForm(deleting: deleting, submit: submit)
            }
            if provider != "phone" { otherProviders }
        }
        .task {
            if provider == nil || provider == "phone" { smsEnabled = await AccountAPI.supportsSMS() }
        }
    }

    @ViewBuilder private var otherProviders: some View {
        #if DEBUG && targetEnvironment(simulator)
        if CommandLine.arguments.contains("-localAccounts") {
            Button {
                submit(Authorization(provider: "wechat", code: "simulator"))
            } label: {
                Text(deleting ? "测试注销" : "登录本地测试账户").frame(maxWidth: .infinity)
            }
            .buttonStyle(PillStyle())
        } else { realProviders }
        #else
        realProviders
        #endif
    }

    @ViewBuilder private var realProviders: some View {
        #if WECHAT
        if provider != "apple" {
            Button {
                waiting = true
                WeChat.shared.start { proof in
                    waiting = false
                    if let proof { submit(proof) } else { store.accountMessage = "微信授权未完成，请确认已安装微信并在真机重试。" }
                }
            } label: {
                Text(deleting ? "微信授权并注销" : "微信登录")
            }.buttonStyle(PillStyle())
        }
        #endif
        if provider != "wechat" {
            SignInWithAppleButton(.continue) { request in
                nonce = UUID().uuidString
                request.nonce = nonce
                request.state = nonce
            } onCompletion: { result in
                guard let credential = (try? result.get())?.credential as? ASAuthorizationAppleIDCredential,
                      credential.state == nonce, let data = credential.authorizationCode,
                      let code = String(data: data, encoding: .utf8) else { store.accountMessage = "Apple 授权未完成。"; return }
                submit(Authorization(provider: "apple", code: code, nonce: nonce))
            }.signInWithAppleButtonStyle(.white).frame(height: 52).clipShape(Capsule())
        }
    }

    private func submit(_ proof: Authorization) {
        let remove = deleting
        store.accountMessage = nil
        Task { await store.authorize(proof, deleting: remove) }
    }
}

private struct PhoneLoginForm: View {
    @EnvironmentObject private var store: WorkoutStore
    let deleting: Bool
    let submit: (Authorization) -> Void
    @State private var phone = ""
    @State private var code = ""
    @State private var challenge: String?
    @State private var sending = false
    @State private var retryAfter = Date.distantPast
    @State private var confirm = false
    @FocusState private var enteringCode: Bool

    private var valid: Bool { phone.range(of: "^1[3-9][0-9]{9}$", options: .regularExpression) != nil }
    private func digits(_ value: String, limit: Int) -> String {
        String(value.filter { $0.isASCII && $0.isNumber }.prefix(limit))
    }
    var body: some View {
        HStack(spacing: Spacing.related) {
            Text("+86").foregroundStyle(Color.muted)
            TextField(deleting ? "当前账户手机号" : "中国大陆手机号", text: $phone)
                .keyboardType(.numberPad).textContentType(.telephoneNumber)
                .disabled(sending)
                .onChange(of: phone) { _, input in
                    var number = digits(input, limit: 13)
                    if number.count == 13 && number.hasPrefix("86") { number.removeFirst(2) }
                    phone = String(number.prefix(11))
                    challenge = nil
                    code = ""
                }
        }
        .fieldSurface()
        HStack(spacing: Spacing.related) {
            TextField("6 位验证码", text: $code)
                .keyboardType(.numberPad).textContentType(.oneTimeCode)
                .focused($enteringCode)
                .onChange(of: code) { _, input in code = digits(input, limit: 6) }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = Int(ceil(retryAfter.timeIntervalSince(context.date)))
                Button(sending ? "发送中…" : (remaining > 0 ? "\(remaining) 秒后重发" : "获取验证码")) {
                    Task { await sendCode() }
                }.buttonStyle(.borderless).disabled(!valid || sending || remaining > 0)
            }
        }
        .fieldSurface()
        if challenge != nil {
            Text("验证码 5 分钟内有效").font(.footnote).foregroundStyle(Color.muted)
        }
        Button(role: deleting ? .destructive : nil) {
            if deleting { confirm = true } else { finish() }
        } label: {
            Text(deleting ? "验证并注销账户" : "手机号登录").bold().frame(maxWidth: .infinity)
        }
        .buttonStyle(PillStyle())
        .disabled(challenge == nil || code.count != 6 || sending)
        .confirmationDialog("永久删除账户和云端备份？", isPresented: $confirm, titleVisibility: .visible) {
            Button("永久注销", role: .destructive) { finish() }
        }
    }

    private func finish() {
        guard let challenge, valid, code.count == 6 else { return }
        submit(Authorization(provider: "phone", code: code, phone: phone, challenge: challenge))
        code = ""
    }

    private func sendCode() async {
        struct Receipt: Decodable { let challenge: String }
        guard valid, !sending, Date() >= retryAfter, deleting == (store.login != nil) else { return }
        sending = true
        defer { sending = false }
        store.accountMessage = nil
        do {
            let result: Receipt = try await AccountAPI.post("sms", ["phone": phone, "purpose": deleting ? "delete" : "login"], store.login)
            challenge = result.challenge
            retryAfter = Date().addingTimeInterval(60)
            code = ""
            enteringCode = true
        } catch AccountError.limited { store.accountMessage = "发送次数已达限制，请稍后再试。" }
        catch AccountError.invalidCode { store.accountMessage = "请使用当前账户的手机号。" }
        catch AccountError.expired { store.accountMessage = "登录已过期，请重新登录。" }
        catch { store.accountMessage = "验证码发送失败，请稍后再试。" }
    }
}

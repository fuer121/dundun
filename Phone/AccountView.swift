import SwiftUI
import AuthenticationServices

struct AccountRow: View {
    @EnvironmentObject private var store: WorkoutStore
    var body: some View {
        if store.login == nil {
            NavigationLink { LoginView() } label: { Text("登录") }.buttonStyle(PillStyle())
        } else {
            NavigationLink { AccountView() } label: { Text("账户管理") }.buttonStyle(PillStyle())
        }
    }
}

private struct LoginView: View {
    @EnvironmentObject private var store: WorkoutStore
    @Environment(\.dismiss) private var dismiss
    @State private var agreed = false
    @State private var waiting = false

    var body: some View {
        Page(title: "登录蹲蹲") {
            VStack(alignment: .leading, spacing: 12) {
                Text("备份训练记录，换机也能恢复。").font(.heading(20))
                Note("首次登录会自动创建账户。不同登录方式对应独立账户。")
            }
            Rule()
            VStack(alignment: .leading, spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) { consent; documents }
                    VStack(alignment: .leading, spacing: 0) { consent; documents }
                }.font(.footnote)
                AuthorizationOptions(provider: nil, waiting: $waiting).disabled(!agreed)
                if store.busy || waiting { ProgressView("正在授权…") }
                if let message = store.accountMessage { Note(message) }
            }
        }.disabled(store.busy || waiting).navigationBarBackButtonHidden(store.busy || waiting)
            .onChange(of: store.login) { _, login in if login != nil { dismiss() } }
    }

    private var consent: some View {
        Button { agreed.toggle() } label: {
            HStack(spacing: Spacing.inline) {
                Image(systemName: agreed ? "square.fill" : "square")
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
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var confirmLogout = false
    @State private var confirmBackup = false
    @State private var deleting = false
    @State private var waiting = false
    private var guestCount: Int { store.accounts.profiles[""]?.workouts.count ?? 0 }

    var body: some View {
        Page(title: "账户管理") {
            if let login = store.login {
                VStack(spacing: 0) {
                    if let member = store.accounts.active.member {
                        NavigationLink { MemberEditor(session: login, draft: member) } label: {
                            MenuRow(title: "昵称", value: member.nickname)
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
                        Note("开启后，训练摘要和每日目标将与云端同步。关闭后保留已有备份。")
                        if store.accounts.active.backup {
                            MenuRow(title: "状态", value: store.syncing ? "正在同步…" : store.syncStatus, symbol: nil)
                            Button("立即同步") { store.syncAccount() }.buttonStyle(PillStyle(fill: .volt)).disabled(store.syncing)
                            Button { store.updateProfile { $0.backup = false } } label: { MenuRow(title: "关闭自动备份") }
                        } else {
                            Button("开启备份并恢复") { confirmBackup = true }.buttonStyle(PillStyle(fill: .volt))
                        }
                        if guestCount > 0 {
                            Button { confirmBackup = true } label: { MenuRow(title: "迁移游客记录", value: "\(guestCount) 组") }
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
        .onChange(of: store.login) { _, login in if login == nil { dismiss() } }
        .confirmationDialog("退出后将切换到游客，未备份的数据仅留在本机。", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) { store.signOut() }
        }
        .confirmationDialog("同步训练摘要和偏好。迁移会将本机游客记录移入当前账户，游客将不再显示这些记录。", isPresented: $confirmBackup, titleVisibility: .visible) {
            if guestCount > 0 { Button("迁移并开启备份") { store.enableBackup(importGuest: true) } }
            Button("仅同步账户数据") { store.enableBackup(importGuest: false) }
        }
    }
}

private struct AccountDocument: View {
    let title: String
    #if WECHAT
    private let identityNotice = "登录时，蹲蹲通过微信或 Apple 验证身份。微信授权由微信 SDK 处理。"
    #else
    private let identityNotice = "登录时，蹲蹲通过 Apple 验证身份，无需提供姓名或邮箱。"
    #endif

    var body: some View {
        Page(title: title) {
            Text(title == "用户协议" ? "蹲蹲用于个人运动记录，计数仅供参考。请使用自己的账户，妥善保管登录设备，不要冒用他人身份或上传虚假数据。你可以随时退出登录，或在账户页重新授权后永久注销账户。" : "无需登录也可以训练。\(identityNotice)使用手机号时，手机号和验证码通过阿里云号码认证服务核验。蹲蹲数据库仅保存手机号的加密摘要，不保存明文号码或验证码。服务器保存平台用户标识、账户 ID 和会话令牌摘要。昵称和蹲蹲号随账户保存，不受训练备份开关影响。服务器保存好友申请、好友关系和仅自己可见的备注。开启按号搜索后，知道完整蹲蹲号的登录用户可查看昵称。发送申请会向对方显示你的昵称和蹲蹲号，好友之间也能看到这些资料。服务器保存邀请、竞赛成绩和交手胜负。参赛者可见彼此的昵称、本轮每天的次数、累计次数和排名，可在竞赛中互发好友申请。即使关闭按号搜索，已参赛的成员也可向你申请。好友之间可查看双方历史交手胜负。主动加入排行榜后，同样已加入的好友可见你今日、本周、本月已同步的累计次数。退出后停止展示。竞赛和榜单均不分享训练明细。开启备份后，服务器保存训练 ID、开始时间、时长、确认次数、自动次数、动作一致性和每日目标，用于同步和恢复。不会上传原始动作轨迹、校准参数，也不会公开训练记录。退出后账户记录仍单独保存在本机；注销会删除该账户和云端数据。")
                .lineSpacing(6)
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

private struct MemberEditor: View {
    @EnvironmentObject private var store: WorkoutStore
    @Environment(\.dismiss) private var dismiss
    let session: LoginSession
    @State var draft: MemberProfile
    @State private var saving = false
    @State private var message: String?
    private var nickname: String { draft.nickname.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping }
    private var valid: Bool {
        nickname.range(of: #"^[\p{L}\p{N} _·-]{1,16}$"#, options: .regularExpression) != nil &&
        nickname.range(of: #"[\p{L}\p{N}]"#, options: .regularExpression) != nil
    }
    var body: some View {
        Page(title: "编辑昵称") {
            VStack(alignment: .leading, spacing: 12) {
                TextField("昵称", text: $draft.nickname).autocorrectionDisabled().fieldSurface()
                Note("1–16 个字符，至少包含一个文字或数字，也可使用空格、下划线、短横线和间隔号。")
            }
            if saving { ProgressView() }
            Button("保存") { Task { await save() } }.buttonStyle(PillStyle(fill: .volt))
                .disabled(!valid || nickname == store.accounts.active.member?.nickname)
        }.disabled(saving).navigationBarBackButtonHidden(saving)
        .alert("未能保存", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好") { message = nil }
        } message: { Text(message ?? "") }
    }
    private func save() async {
        guard valid, !saving else { return }
        saving = true
        defer { saving = false }
        draft.nickname = nickname
        do {
            try await store.saveMember(draft, for: session)
            dismiss()
        } catch AccountError.conflict { message = "资料已在其他设备更新，请返回后重新编辑。" }
        catch AccountError.expired { dismiss() }
        catch { message = "请检查网络后重试。" }
    }
}

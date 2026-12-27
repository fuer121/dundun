import Foundation

@MainActor
final class WeChat: NSObject {
    static let shared = WeChat()
    private var state: String?
    private var reply: ((Authorization?) -> Void)?

    func start(_ callback: @escaping (Authorization?) -> Void) {
        #if WECHAT && !targetEnvironment(simulator)
        guard let id = Bundle.main.object(forInfoDictionaryKey: "WeChatID") as? String,
              let link = Bundle.main.object(forInfoDictionaryKey: "WeChatLink") as? String,
              WXApi.registerApp(id, universalLink: link), WXApi.isWXAppInstalled() else { callback(nil); return }
        let request = SendAuthReq()
        request.scope = "snsapi_userinfo"
        let key = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        request.state = key
        state = key
        reply = callback
        WXApi.send(request) { ok in
            Task { @MainActor in if !ok && self.state == key { self.finish(nil) } }
        }
        Task {
            try? await Task.sleep(for: .seconds(120))
            if state == key { finish(nil) }
        }
        #else
        callback(nil)
        #endif
    }

    private func finish(_ proof: Authorization?) {
        let callback = reply
        state = nil
        reply = nil
        callback?(proof)
    }

    func open(_ url: URL) {
        #if WECHAT && !targetEnvironment(simulator)
        if state != nil { WXApi.handleOpen(url, delegate: self) }
        #endif
    }
    func open(_ activity: NSUserActivity) {
        #if WECHAT && !targetEnvironment(simulator)
        if state != nil { WXApi.handleOpenUniversalLink(activity, delegate: self) }
        #endif
    }
}

#if WECHAT && !targetEnvironment(simulator)
extension WeChat: @preconcurrency WXApiDelegate {
    func onResp(_ resp: BaseResp) {
        guard let response = resp as? SendAuthResp, let state, response.state == state else { return }
        guard response.errCode == 0, let code = response.code else { finish(nil); return }
        finish(Authorization(provider: "wechat", code: code))
    }
}
#endif

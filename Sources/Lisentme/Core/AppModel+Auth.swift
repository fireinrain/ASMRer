import Foundation

extension AppModel {
    static func toUserInfo(_ user: ApiUser) -> UserInfo {
        let name = user.name.isEmpty ? "guest" : user.name
        return UserInfo(
            loggedIn: user.loggedIn && !name.isEmpty,
            name: name,
            group: user.group ?? "guest",
            recommenderUuid: user.recommenderUuid ?? "",
            isGuest: name == "guest"
        )
    }

    /// Decodes the JWT `exp` claim; malformed tokens count as expired.
    static func isExpired(_ token: String) -> Bool {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return true }
        var payload = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while payload.count % 4 != 0 { payload += "=" }
        guard let data = Data(base64Encoded: payload),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let exp = object["exp"] as? Double
        else { return true }
        return exp * 1000 < Date().timeIntervalSince1970 * 1000
    }

    func initializeAuth() async {
        if let token = store.token, !Self.isExpired(token) {
            api.token = token
            if let saved = store.loadUser() { user = saved }
            hasStoredToken = true
            return
        }
        if store.token != nil { Keychain.delete() }
        await loginAsGuest()
    }

    func loginAsGuest() async {
        do {
            let result = try await api.login(name: "guest", password: "guest")
            applyLogin(result, remember: false)
        } catch {
            bootError = error.localizedDescription
            toast("访客登录失败：\(error.localizedDescription)", .error)
        }
    }

    func applyLogin(_ result: LoginResult, remember: Bool) {
        api.token = result.token
        let info = Self.toUserInfo(result.user)
        user = info
        hasStoredToken = remember
        store.saveToken(remember ? result.token : nil, user: info, apiBaseUrl: settings.apiBaseUrl)
    }

    func login(name: String, password: String) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let finalName = trimmed.isEmpty ? "guest" : trimmed
        let result = try await api.login(name: finalName, password: password.isEmpty ? "guest" : password)
        applyLogin(result, remember: finalName != "guest")
        loginOpen = false
        toast(
            user.isGuest ? t("已切换为访客账号。") : t("欢迎回来，\(user.name)！"),
            .success
        )
        await refreshFavorites()
        await loadPlaylists()
        await refreshCurrentList()
    }

    func register(name: String, password: String, recommenderUuid: String) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let result = try await api.register(
            name: trimmed, password: password,
            recommenderUuid: recommenderUuid.isEmpty ? nil : recommenderUuid
        )
        applyLogin(result, remember: true)
        loginOpen = false
        toast(t("注册成功，欢迎 \(user.name)！"), .success)
        await refreshFavorites()
        await loadPlaylists()
        await refreshCurrentList()
    }

    func registrationOpen() async -> Bool {
        (try? await api.registrationStatus()) ?? false
    }

    func logout() async {
        Keychain.delete()
        api.token = nil
        hasStoredToken = false
        await loginAsGuest()
        favoriteIds = []
        favoriteCount = 0
        playlists = []
        historyEntries = store.history
        toast(t("已退出登录，当前使用访客账号。"), .info)
        await refreshCurrentList()
    }

    func handleUnauthorized() async {
        Keychain.delete()
        api.token = nil
        hasStoredToken = false
        await loginAsGuest()
        favoriteIds = []
        favoriteCount = 0
        toast(t("登录状态已过期，已切换为访客。"), .error)
    }

    /// Opens the login sheet when the guest tries an account-only action.
    func requireAccount() -> Bool {
        if user.isGuest {
            toast(t("请先登录 asmr.one 账号后再使用收藏 / 列表功能。"), .error)
            loginOpen = true
            return false
        }
        return true
    }
}

import SwiftUI

// MARK: - Login / register

struct LoginDialog: View {
    @ObservedObject var model: AppModel

    private enum Mode { case login, register }

    @State private var mode: Mode = .login
    @State private var name = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var recommender = ""
    @State private var error: String?
    @State private var busy = false
    @State private var regOpen: Bool?

    private var isGuest: Bool { model.user.isGuest }

    var body: some View {
        ModalOverlay(onClose: close) {
            VStack(spacing: 0) {
                ModalHeader(title: mode == .login ? model.t("账号") : model.t("注册账号")) { close() }
                VStack(alignment: .leading, spacing: 8) {
                    accountCard
                    hintBar
                    fields
                    if let error { FormError(text: error) }
                    Button {
                        Task { await submit() }
                    } label: {
                        HStack(spacing: 4) {
                            if busy { LoadingSpinner(size: 10) }
                            Text(
                                mode == .login
                                    ? (busy ? model.t("登录中…") : model.t("登录"))
                                    : (busy ? model.t("注册中…") : model.t("注册并登录"))
                            )
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(busy || (mode == .register && regOpen == false))
                    Button {
                        mode = mode == .login ? .register : .login
                        error = nil
                        if mode == .register {
                            Task { regOpen = await model.registrationOpen() }
                        }
                    } label: {
                        Text(mode == .login ? model.t("没有账号？注册") : model.t("已有账号？返回登录"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    HStack(spacing: 6) {
                        if !isGuest {
                            Button(model.t("使用访客账号")) {
                                Task { try? await model.login(name: "guest", password: "guest") }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                        if !isGuest {
                            Spacer()
                            Button {
                                Task { await model.logout(); close() }
                            } label: {
                                Label(model.t("退出登录"), systemImage: "rectangle.portrait.and.arrow.right")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                }
                .padding(10)
            }
        }
        .onAppear {
            if !isGuest { name = model.user.name }
        }
    }

    private func close() {
        model.loginOpen = false
        error = nil
    }

    private var accountCard: some View {
        HStack(spacing: 9) {
            ZStack {
                Circle()
                    .fill(isGuest ? Color.gray.opacity(0.2) : Theme.accentColor.opacity(0.14))
                    .frame(width: 36, height: 36)
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 18))
                    .foregroundStyle(isGuest ? Theme.textMuted : Theme.accentColor)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(model.user.name.isEmpty ? "guest" : model.user.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Chip(text: isGuest ? model.t("访客") : (model.user.group.isEmpty ? model.t("用户") : model.user.group))
                    Chip(
                        text: model.user.loggedIn ? model.t("已登录") : model.t("未登录"),
                        tint: Theme.success, background: Theme.success.opacity(0.18)
                    )
                }
            }
            Spacer()
        }
        .padding(7)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    private var hintBar: some View {
        Text(model.t("默认访客账号为 guest / guest。登录自己的 asmr.one 账号可同步收藏与推荐。"))
            .font(.system(size: 9.5))
            .foregroundStyle(Theme.textMuted)
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.gray.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                FieldLabel(text: model.t("用户名"))
                TextField("asmr.one 用户名", text: $name)
                    .inputStyle()
            }
            VStack(alignment: .leading, spacing: 2) {
                FieldLabel(text: model.t("密码"))
                SecureField(model.t("密码"), text: $password)
                    .inputStyle()
            }
            if mode == .register {
                VStack(alignment: .leading, spacing: 2) {
                    FieldLabel(text: model.t("确认密码"))
                    SecureField(model.t("再次输入密码"), text: $confirmPassword)
                        .inputStyle()
                }
                VStack(alignment: .leading, spacing: 2) {
                    FieldLabel(text: model.t("邀请码（可选）"))
                    TextField(model.t("推荐人 UUID"), text: $recommender)
                        .inputStyle()
                }
                if regOpen == false {
                    FieldHint(text: model.t("当前暂不开放注册，请稍后再试。"))
                }
            }
        }
    }

    private func submit() async {
        error = nil
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !password.isEmpty else {
            error = model.t("请输入用户名和密码。")
            return
        }
        if mode == .register {
            guard password == confirmPassword else {
                error = model.t("两次输入的密码不一致。")
                return
            }
            guard regOpen != false else {
                error = model.t("当前暂不开放注册。")
                return
            }
        }
        busy = true
        do {
            if mode == .login {
                try await model.login(name: trimmed, password: password)
            } else {
                try await model.register(name: trimmed, password: password, recommenderUuid: recommender)
            }
        } catch {
            self.error = error.localizedDescription
        }
        busy = false
    }
}

// MARK: - Favorite

struct FavoriteDialog: View {
    @ObservedObject var model: AppModel
    var target: FavoriteTarget

    @State private var rating: Int?
    @State private var text = ""
    @State private var progress: ReviewProgress?
    @State private var error: String?
    @State private var saving = false

    init(model: AppModel, target: FavoriteTarget) {
        self.model = model
        self.target = target
        _rating = State(initialValue: target.review.rating)
        _text = State(initialValue: target.review.reviewText)
        _progress = State(initialValue: target.review.progress)
    }

    private var canSave: Bool {
        rating != nil || !text.trimmingCharacters(in: .whitespaces).isEmpty || progress != nil
    }

    var body: some View {
        ModalOverlay(onClose: close) {
            VStack(spacing: 0) {
                ModalHeader(title: model.t("收藏")) { close() }
                VStack(alignment: .leading, spacing: 8) {
                    workStrip
                    VStack(alignment: .leading, spacing: 3) {
                        FieldLabel(text: model.t("评分"))
                        HStack(spacing: 3) {
                            ForEach(1...5, id: \.self) { index in
                                Button {
                                    rating = rating == index ? nil : index
                                } label: {
                                    Image(systemName: (rating ?? 0) >= index ? "star.fill" : "star")
                                        .font(.system(size: 18))
                                        .foregroundStyle((rating ?? 0) >= index ? Theme.star : Theme.textMuted)
                                }
                                .buttonStyle(.plain)
                                .help("\(index) 星")
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        FieldLabel(text: model.t("听感进度"))
                        FlowLayout(spacing: 4) {
                            ForEach(ReviewProgress.allCases, id: \.self) { value in
                                FilterChip(text: model.t(value.label), active: progress == value) {
                                    progress = progress == value ? nil : value
                                }
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        FieldLabel(text: model.t("评论"))
                        ZStack(alignment: .topLeading) {
                            TextEditor(text: $text)
                                .font(.system(size: 11))
                                .scrollContentBackground(.hidden)
                                .padding(3)
                                .frame(height: 90)
                                .background(Theme.field)
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                            if text.isEmpty {
                                Text(model.t("写下你的评论…"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.textMuted)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 7)
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                    if let error { FormError(text: error) }
                }
                .padding(10)

                HStack(spacing: 6) {
                    if target.review.hasReview {
                        Button(model.t("取消收藏")) {
                            Task { await remove() }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    Spacer()
                    Button(model.t("关闭")) { close() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button {
                        Task { await save() }
                    } label: {
                        HStack(spacing: 3) {
                            if saving { LoadingSpinner(size: 9) }
                            else { Image(systemName: "heart").font(.system(size: 9)) }
                            Text(model.t("保存"))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(!canSave || saving)
                    .help(canSave ? model.t("保存收藏") : model.t("至少填写星级、评论或进度之一"))
                }
                .padding(10)
                .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
            }
        }
    }

    private var workStrip: some View {
        HStack(spacing: 8) {
            ZStack {
                Rectangle().fill(Theme.field)
                if !target.coverUrl.isEmpty { RemoteImage(url: target.coverUrl) }
            }
            .frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 1) {
                Text(target.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text("#\(target.workId)")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textMuted)
            }
            Spacer()
        }
        .padding(6)
        .background(Theme.card)
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    private func close() {
        model.favoriteTarget = nil
        error = nil
    }

    private func save() async {
        saving = true
        error = nil
        do {
            _ = try await model.saveFavorite(
                target: target, rating: rating, reviewText: text, progress: progress
            )
            close()
        } catch {
            self.error = error.localizedDescription
        }
        saving = false
    }

    private func remove() async {
        saving = true
        do {
            try await model.removeFavorite(workId: target.workId)
            close()
        } catch {
            self.error = error.localizedDescription
        }
        saving = false
    }
}

// MARK: - Add to playlist

struct AddToPlaylistDialog: View {
    @ObservedObject var model: AppModel
    var work: WorkSummary

    @State private var newName = ""
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        ModalOverlay(onClose: close) {
            VStack(spacing: 0) {
                ModalHeader(title: model.t("添加到列表")) { close() }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        ZStack {
                            Rectangle().fill(Theme.field)
                            if !work.coverUrl.isEmpty { RemoteImage(url: work.coverUrl) }
                        }
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(work.title)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                            Text("#\(work.id)")
                                .font(.system(size: 9.5))
                                .foregroundStyle(Theme.textMuted)
                        }
                        Spacer()
                    }
                    .padding(6)
                    .background(Theme.card)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.border, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 5))

                    if model.playlists.isEmpty {
                        Text(model.t("还没有列表，先创建一个吧。"))
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textMuted)
                    } else {
                        ScrollView {
                            VStack(spacing: 2) {
                                ForEach(model.playlists) { playlist in
                                    Button {
                                        Task {
                                            busy = true
                                            await model.addToPlaylist(playlist, workId: work.id)
                                            busy = false
                                        }
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: "list.bullet.rectangle").font(.system(size: 11))
                                            Text(playlist.name)
                                                .font(.system(size: 11))
                                                .lineLimit(1)
                                            Spacer()
                                            Text("\(playlist.count)")
                                                .font(.system(size: 9))
                                                .foregroundStyle(Theme.textMuted)
                                        }
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 4)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(busy)
                                }
                            }
                        }
                        .frame(maxHeight: 150)
                    }

                    HStack(spacing: 4) {
                        TextField(model.t("新建列表名称"), text: $newName)
                            .inputStyle()
                            .onSubmit { Task { await create() } }
                        Button {
                            Task { await create() }
                        } label: {
                            HStack(spacing: 3) {
                                if busy { LoadingSpinner(size: 9) } else { Image(systemName: "plus").font(.system(size: 9)) }
                                Text(model.t("新建并添加"))
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                    }
                    if model.playlists.isEmpty {
                        HStack(spacing: 3) {
                            Image(systemName: "folder.badge.plus").font(.system(size: 9))
                            Text(model.t("新建的列表默认仅自己可见。"))
                        }
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.textMuted)
                    }
                    if let error { FormError(text: error) }
                }
                .padding(10)
                HStack {
                    Spacer()
                    Button(model.t("关闭")) { close() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                .padding(10)
                .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
            }
        }
    }

    private func close() {
        model.playlistTarget = nil
        error = nil
    }

    private func create() async {
        guard !newName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        busy = true
        do {
            try await model.createPlaylist(
                name: newName, description: "", privacy: 0, workId: work.id
            )
            close()
        } catch {
            self.error = error.localizedDescription
        }
        busy = false
    }
}

// MARK: - Playlist editor

struct PlaylistEditorDialog: View {
    @ObservedObject var model: AppModel
    var request: PlaylistEditorRequest

    @State private var name: String
    @State private var description: String
    @State private var privacy: Int
    @State private var error: String?
    @State private var busy = false

    init(model: AppModel, request: PlaylistEditorRequest) {
        self.model = model
        self.request = request
        _name = State(initialValue: request.playlist?.name ?? "")
        _description = State(initialValue: request.playlist?.description ?? "")
        _privacy = State(initialValue: request.playlist?.privacy ?? 0)
    }

    var body: some View {
        ModalOverlay(onClose: close) {
            VStack(spacing: 0) {
                ModalHeader(title: request.isNew ? model.t("新建列表") : model.t("编辑列表")) { close() }
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        FieldLabel(text: model.t("名称"))
                        TextField(model.t("列表名称"), text: $name)
                            .inputStyle()
                            .onSubmit { Task { await submit() } }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        FieldLabel(text: model.t("简介"))
                        TextEditor(text: $description)
                            .font(.system(size: 11))
                            .scrollContentBackground(.hidden)
                            .padding(3)
                            .frame(height: 54)
                            .background(Theme.field)
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        FieldLabel(text: model.t("可见性"))
                        Picker("", selection: $privacy) {
                            Text(model.t("私密")).tag(0)
                            Text(model.t("不公开")).tag(1)
                            Text(model.t("公开")).tag(2)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .controlSize(.small)
                    }
                    if let error { FormError(text: error) }
                }
                .padding(10)
                HStack(spacing: 6) {
                    Spacer()
                    Button(model.t("取消")) { close() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button {
                        Task { await submit() }
                    } label: {
                        HStack(spacing: 3) {
                            if busy { LoadingSpinner(size: 9) }
                            Text(request.isNew ? model.t("创建") : model.t("保存"))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                }
                .padding(10)
                .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
            }
        }
    }

    private func close() {
        model.playlistEditor = nil
        error = nil
    }

    private func submit() async {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        busy = true
        error = nil
        do {
            if let playlist = request.playlist {
                try await model.editPlaylist(
                    playlist, name: trimmed, description: description, privacy: privacy
                )
            } else {
                try await model.createPlaylist(
                    name: trimmed, description: description, privacy: privacy,
                    workId: request.workId
                )
            }
            close()
        } catch {
            self.error = error.localizedDescription
        }
        busy = false
    }
}

// MARK: - Confirm

struct ConfirmDialog: View {
    @ObservedObject var model: AppModel
    var request: ConfirmRequest
    @State private var busy = false

    var body: some View {
        ModalOverlay(onClose: { model.confirmRequest = nil }) {
            VStack(spacing: 0) {
                ModalHeader(title: request.title) { model.confirmRequest = nil }
                VStack(alignment: .leading, spacing: 8) {
                    Text(request.message)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                HStack(spacing: 6) {
                    Spacer()
                    Button(model.t("取消")) { model.confirmRequest = nil }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button {
                        busy = true
                        Task {
                            await model.perform(request)
                            busy = false
                        }
                    } label: {
                        HStack(spacing: 3) {
                            if busy { LoadingSpinner(size: 9) }
                            Text(request.confirmLabel)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(busy)
                }
                .padding(10)
                .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
            }
        }
    }
}

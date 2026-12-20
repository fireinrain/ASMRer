import SwiftUI

// MARK: - Resource preview

struct ResourcePreviewDialog: View {
    @ObservedObject var model: AppModel
    var resource: MediaResource

    @State private var text: String?
    @State private var error: String?
    @State private var loading = false

    private var isImage: Bool { resource.kind == .image }
    private var isText: Bool { resource.kind == .text }

    var body: some View {
        ModalOverlay(wide: true, onClose: close) {
            VStack(spacing: 0) {
                ModalHeader(title: resource.title) { close() }
                ScrollView {
                    content
                        .padding(10)
                }
                .frame(maxHeight: 420)
                HStack(spacing: 6) {
                    Spacer()
                    if !resource.remoteUrl.isEmpty {
                        Button {
                            model.openExternal(resource.remoteUrl)
                        } label: {
                            Label(model.t("在浏览器打开"), systemImage: "arrow.up.right.square")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    Button(model.t("关闭")) { close() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
                .padding(10)
                .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
            }
        }
        .task(id: resource.key) { await load() }
    }

    @ViewBuilder private var content: some View {
        if isImage {
            RemoteImage(url: resource.url, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .frame(maxHeight: 420)
                .clipShape(RoundedRectangle(cornerRadius: 4))
        } else if isText {
            if loading {
                HStack(spacing: 5) {
                    LoadingSpinner(size: 12)
                    Text(model.t("正在载入…")).smallText().mutedText()
                }
                .padding(10)
            } else if let error {
                FormError(text: error)
            } else if let text {
                ScrollView {
                    Text(text)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.textPrimary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .frame(maxHeight: 380)
                .background(Theme.field)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "doc.questionmark")
                    .font(.system(size: 26))
                    .foregroundStyle(Theme.textMuted)
                Text(
                    resource.format.lowercased() == "pdf"
                        ? model.t("暂不支持预览 PDF。")
                        : model.t("暂不支持预览此格式。")
                )
                .font(.system(size: 11))
                .foregroundStyle(Theme.textMuted)
                Text(model.t("可以使用「在浏览器打开」查看。"))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textMuted.opacity(0.75))
            }
            .frame(maxWidth: .infinity)
            .padding(24)
        }
    }

    private func close() {
        model.resourcePreview = nil
    }

    private func load() async {
        guard isText else { return }
        loading = true
        error = nil
        text = nil
        do {
            guard let url = URL(string: resource.url) else { throw HTTPError.invalidResponse }
            let (data, _) = try await URLSession.shared.data(from: url)
            text = TextEncoding.decode(data)
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}

// MARK: - Background crop

struct BackgroundCropDialog: View {
    @ObservedObject var model: AppModel

    @State private var x: Double = 50
    @State private var y: Double = 50
    @State private var zoom: Double = 1
    @State private var aspect: CGFloat = 1.6
    @State private var dragStart: (x: Double, y: Double)?

    var body: some View {
        ModalOverlay(wide: true, onClose: close) {
            VStack(spacing: 0) {
                ModalHeader(title: model.t("调整背景图片")) { close() }
                VStack(alignment: .leading, spacing: 8) {
                    GeometryReader { geometry in
                        let width = geometry.size.width
                        let height = min(width / aspect, 240)
                        ZStack {
                            Color.black.opacity(0.4)
                            if let image = model.backgroundImage {
                                Image(nsImage: image)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: width, height: height)
                                    .scaleEffect(zoom)
                                    .offset(
                                        x: ((x / 100) - 0.5) * width * 0.6,
                                        y: ((y / 100) - 0.5) * height * 0.6
                                    )
                                    .clipped()
                            }
                            VStack {
                                Spacer()
                                HStack {
                                    Text(model.t("播放器可视区域"))
                                        .font(.system(size: 9))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 2)
                                        .background(Color.black.opacity(0.5))
                                        .clipShape(RoundedRectangle(cornerRadius: 3))
                                    Spacer()
                                }
                            }
                            .padding(6)
                        }
                        .frame(width: width, height: height)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(Theme.accentColor, lineWidth: 2)
                        )
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture()
                                .onChanged { gesture in
                                    if dragStart == nil { dragStart = (x, y) }
                                    guard let start = dragStart else { return }
                                    x = min(100, max(0, start.x + Double(gesture.translation.width / width) * 100))
                                    y = min(100, max(0, start.y + Double(gesture.translation.height / height) * 100))
                                }
                                .onEnded { _ in dragStart = nil }
                        )
                    }
                    .frame(height: 240)

                    HStack(spacing: 6) {
                        FieldLabel(text: model.t("缩放"))
                        Slider(value: $zoom, in: 1...4)
                            .controlSize(.mini)
                        Text(String(format: "%.2f×", zoom))
                            .font(.system(size: 9).monospacedDigit())
                            .foregroundStyle(Theme.textMuted)
                            .frame(width: 38, alignment: .trailing)
                    }
                    FieldHint(text: model.t("拖动图片选择想要的位置,滚轮或滑杆缩放;方框代表播放器整个界面。"))
                }
                .padding(10)

                HStack(spacing: 6) {
                    Button(model.t("重置")) { x = 50; y = 50; zoom = 1 }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Spacer()
                    Button(model.t("取消")) { close() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(model.t("确定")) {
                        model.updateSetting(\.backgroundPositionX, x)
                        model.updateSetting(\.backgroundPositionY, y)
                        model.updateSetting(\.backgroundZoom, zoom)
                        close()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(10)
                .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
            }
        }
        .onAppear {
            x = model.settings.backgroundPositionX
            y = model.settings.backgroundPositionY
            zoom = model.settings.backgroundZoom
            if let size = NSApp.keyWindow?.contentView?.bounds.size, size.height > 0 {
                aspect = size.width / size.height
            }
        }
    }

    private func close() {
        model.backgroundCropOpen = false
    }
}

// MARK: - DLsite reviews

struct DlsiteReviewsDialog: View {
    @ObservedObject var model: AppModel
    var work: WorkSummary

    @State private var reviews: [DlsiteReview] = []
    @State private var page = 1
    @State private var hasMore = false
    @State private var loading = false
    @State private var error: String?
    @State private var translating = false
    @State private var translations: [String: String] = [:]
    @State private var showOriginal: Set<String> = []

    private let pageSize = 10

    var body: some View {
        ModalOverlay(wide: true, onClose: close) {
            VStack(spacing: 0) {
                ModalHeader(title: "DLsite 评论 · \(Format.truncate(work.title, 24))") {
                    close()
                } trailing: {
                    if model.settings.dlsiteTranslate {
                        Button {
                            Task { await translatePage() }
                        } label: {
                            HStack(spacing: 3) {
                                if translating { LoadingSpinner(size: 9) }
                                else { Image(systemName: "character.bubble").font(.system(size: 9)) }
                                Text(hasTranslations ? model.t("显示原文") : model.t("翻译本页"))
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .disabled(translating || reviews.isEmpty)
                    }
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        if loading {
                            HStack(spacing: 5) {
                                LoadingSpinner(size: 12)
                                Text(model.t("加载中…")).smallText().mutedText()
                            }
                            .padding(10)
                        } else if let error {
                            FormError(text: error)
                        } else if reviews.isEmpty {
                            StateBlock(icon: "bubble.left.and.bubble.right", text: model.t("暂无评论。"))
                        } else {
                            ForEach(reviews) { review in
                                reviewCard(review)
                            }
                        }
                    }
                    .padding(10)
                }
                .frame(maxHeight: 460)

                HStack(spacing: 6) {
                    Button {
                        Task { await load(page - 1) }
                    } label: {
                        Label(model.t("上一页"), systemImage: "chevron.left")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(page <= 1 || loading)
                    Text("\(page) / \(hasMore ? "\(page + 1)+" : String(page))")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textMuted)
                        .frame(minWidth: 44)
                    Button {
                        Task { await load(page + 1) }
                    } label: {
                        Label(model.t("下一页"), systemImage: "chevron.right")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!hasMore || loading)
                    Spacer()
                }
                .padding(10)
                .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
            }
        }
        .task { await load(1) }
    }

    private var hasTranslations: Bool { !translations.isEmpty }

    private func reviewCard(_ review: DlsiteReview) -> some View {
        let translated = translations[review.id]
        let showTranslated = translated != nil && !showOriginal.contains(review.id)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(review.author)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                if let rating = review.rating {
                    HStack(spacing: 1) {
                        ForEach(0..<rating, id: \.self) { _ in
                            Image(systemName: "star.fill").font(.system(size: 8))
                        }
                    }
                    .foregroundStyle(Theme.star)
                }
                if review.spoiler { Chip(text: model.t("剧透")) }
                Spacer()
                if translated != nil {
                    Button(showTranslated ? model.t("原文") : model.t("翻译")) {
                        if showOriginal.contains(review.id) {
                            showOriginal.remove(review.id)
                        } else {
                            showOriginal.insert(review.id)
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9))
                    .padding(.horizontal, 3)
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.border, lineWidth: 1))
                }
                Text(review.date)
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.textMuted)
            }
            if !review.title.isEmpty {
                Text(review.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
            }
            Text(showTranslated ? translated! : review.text)
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }

    private func close() {
        model.dlsiteTarget = nil
        model.dlsiteReviews = []
    }

    private func load(_ target: Int) async {
        guard target >= 1 else { return }
        loading = true
        error = nil
        do {
            let service = DlsiteService(http: model.http)
            let result = try await service.fetch(sourceId: work.sourceId, page: target, pageSize: pageSize)
            reviews = result.reviews
            page = target
            hasMore = result.hasMore
            translations = [:]
            showOriginal = []
            if model.settings.dlsiteTranslate && model.settings.dlsiteTranslateMode == "auto" {
                await translatePage()
            }
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    private func translatePage() async {
        if hasTranslations {
            translations = [:]
            return
        }
        translating = true
        let service = DlsiteService(http: model.http)
        let target = DlsiteService.translationTarget(model.settings.language)
        let texts = reviews.map(\.text)
        let result = await service.translate(texts, target: target)
        for (index, value) in result.enumerated() where index < reviews.count {
            translations[reviews[index].id] = value
        }
        translating = false
    }
}

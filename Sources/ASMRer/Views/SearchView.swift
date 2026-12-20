import SwiftUI

struct SearchView: View {
    @ObservedObject var model: AppModel

    private enum SearchMode: String, CaseIterable, Identifiable {
        case all, works, tags, circles, vas

        var id: String { rawValue }

        var label: String {
            switch self {
            case .all: "全部"
            case .works: "作品"
            case .tags: "标签"
            case .circles: "社团"
            case .vas: "声优"
            }
        }

        var isCatalog: Bool { self == .tags || self == .circles || self == .vas }
    }

    @State private var mode: SearchMode = .all
    @State private var showFilters = false
    @State private var catalogQuery = ""
    @State private var greyTags = false
    @State private var shown = 60

    private var state: ListState { model.lists[.search] ?? ListState() }

    private var selectedCount: Int {
        model.searchDraft.tags.count + model.searchDraft.greyTags.count
            + (model.searchDraft.circle.isEmpty ? 0 : 1)
            + (model.searchDraft.va.isEmpty ? 0 : 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            modeTabs
            if mode.isCatalog {
                catalogSection
            } else {
                toolsRow
                if showFilters { filters }
                results
            }
        }
        .onAppear { if !model.catalogLoaded { Task { await model.loadCatalog() } } }
    }

    // MARK: Mode tabs

    private var modeTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 20) {
                ForEach(SearchMode.allCases) { item in
                    Button {
                        mode = item
                        shown = 60
                    } label: {
                        VStack(spacing: 6) {
                            Text(model.t(item.label))
                                .font(.system(size: 12, weight: mode == item ? .semibold : .regular))
                                .foregroundStyle(mode == item ? Theme.accentColor : Theme.textSecondary)
                            Rectangle()
                                .fill(mode == item ? Theme.accentColor : .clear)
                                .frame(height: 2)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 2)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
        }
    }

    // MARK: Tools

    private var toolsRow: some View {
        HStack(spacing: 6) {
            Button {
                showFilters.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "line.3.horizontal.decrease").font(.system(size: 9))
                    Text(model.t("筛选"))
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .tint(showFilters ? Theme.accentColor : Theme.textMuted)

            if selectedCount > 0 {
                Text(summary)
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.accentColor)
                    .lineLimit(1)
            }
            Spacer()
            Button(model.t("重置")) {
                Task { await model.resetSearch() }
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    private var summary: String {
        var parts: [String] = [model.t("已选")]
        if !model.searchDraft.tags.isEmpty { parts.append("\(model.searchDraft.tags.count) \(model.t("标签"))") }
        if !model.searchDraft.greyTags.isEmpty { parts.append("\(model.searchDraft.greyTags.count) \(model.t("灰标签"))") }
        if !model.searchDraft.circle.isEmpty { parts.append("· \(model.t("社团")) \(model.searchDraft.circle)") }
        if !model.searchDraft.va.isEmpty { parts.append("· \(model.t("声优")) \(model.searchDraft.va)") }
        return parts.joined(separator: " ")
    }

    private var filters: some View {
        Grid(alignment: .leading, horizontalSpacing: 7, verticalSpacing: 5) {
            GridRow {
                VStack(alignment: .leading, spacing: 2) {
                    FieldLabel(text: model.t("社团"))
                    TextField(model.t("社团名称"), text: Binding(
                        get: { model.searchDraft.circle },
                        set: { model.searchDraft.circle = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.mini)
                }
                VStack(alignment: .leading, spacing: 2) {
                    FieldLabel(text: model.t("声优"))
                    TextField(model.t("声优名称"), text: Binding(
                        get: { model.searchDraft.va },
                        set: { model.searchDraft.va = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.mini)
                }
            }
            GridRow {
                VStack(alignment: .leading, spacing: 2) {
                    FieldLabel(text: model.t("年龄分级"))
                    Picker("", selection: Binding(
                        get: { model.searchDraft.age },
                        set: { model.searchDraft.age = $0 }
                    )) {
                        Text(model.t("全部")).tag("")
                        Text(model.t("全年龄")).tag("general")
                        Text("R18").tag("adult")
                    }
                    .labelsHidden()
                    .controlSize(.mini)
                }
                VStack(alignment: .leading, spacing: 2) {
                    FieldLabel(text: model.t("排序"))
                    Picker("", selection: Binding(
                        get: { model.searchDraft.order },
                        set: { model.searchDraft.order = $0 }
                    )) {
                        ForEach(model.sortOrders, id: \.self) { order in
                            Text(model.sortOrderLabel(order)).tag(order)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.mini)
                }
            }
            GridRow {
                Toggle(model.t("升序"), isOn: Binding(
                    get: { model.searchDraft.asc }, set: { model.searchDraft.asc = $0 }
                ))
                .toggleStyle(.checkbox)
                .font(.system(size: 10))
                Toggle(model.t("仅字幕"), isOn: Binding(
                    get: { model.searchDraft.subtitle }, set: { model.searchDraft.subtitle = $0 }
                ))
                .toggleStyle(.checkbox)
                .font(.system(size: 10))
            }
        }
        .padding(.bottom, 8)
    }

    // MARK: Catalog

    private var entries: [BrowseEntry] {
        let all: [BrowseEntry]
        switch mode {
        case .tags: all = model.catalog.tags
        case .circles: all = model.catalog.circles
        case .vas: all = model.catalog.vas
        default: all = []
        }
        let query = catalogQuery.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return all }
        return all.filter { $0.name.lowercased().contains(query) }
    }

    private func isSelected(_ entry: BrowseEntry) -> Bool {
        switch mode {
        case .tags:
            return greyTags
                ? model.searchDraft.greyTags.contains(entry.name)
                : model.searchDraft.tags.contains(entry.name)
        case .circles: return model.searchDraft.circle == entry.name
        case .vas: return model.searchDraft.va == entry.name
        default: return false
        }
    }

    private func toggle(_ entry: BrowseEntry) {
        switch mode {
        case .tags:
            if greyTags {
                if let index = model.searchDraft.greyTags.firstIndex(of: entry.name) {
                    model.searchDraft.greyTags.remove(at: index)
                } else {
                    model.searchDraft.greyTags.append(entry.name)
                }
            } else {
                if let index = model.searchDraft.tags.firstIndex(of: entry.name) {
                    model.searchDraft.tags.remove(at: index)
                } else {
                    model.searchDraft.tags.append(entry.name)
                }
            }
        case .circles:
            model.searchDraft.circle = model.searchDraft.circle == entry.name ? "" : entry.name
        case .vas:
            model.searchDraft.va = model.searchDraft.va == entry.name ? "" : entry.name
        default:
            break
        }
    }

    private var catalogSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                if mode == .tags {
                    FilterChip(text: model.t("标签"), active: !greyTags) { greyTags = false }
                    FilterChip(text: model.t("灰标签"), active: greyTags) { greyTags = true }
                }
                Spacer()
                if selectedCount > 0 {
                    Button(model.t("重置")) {
                        Task { await model.resetSearch() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
            .padding(.top, 10)
            .padding(.bottom, 6)

            HStack(spacing: 4) {
                Image(systemName: "magnifyingglass").font(.system(size: 10)).foregroundStyle(Theme.textMuted)
                TextField(model.t("筛选…"), text: $catalogQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                if !catalogQuery.isEmpty {
                    IconButton(systemName: "xmark.circle.fill", size: 9) { catalogQuery = "" }
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(Theme.tile)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .padding(.bottom, 8)

            if model.catalogLoading && model.catalog.tags.isEmpty {
                Text(model.t("分类加载中…"))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textMuted)
                    .padding(.vertical, 6)
            } else if entries.isEmpty {
                Text(catalogQuery.isEmpty ? model.t("暂无数据。") : model.t("没有匹配项。"))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textMuted)
                    .padding(.vertical, 6)
            } else {
                ScrollView {
                    FlowLayout(spacing: 4) {
                        ForEach(entries.prefix(shown)) { entry in
                            let active = isSelected(entry)
                            Button {
                                toggle(entry)
                            } label: {
                                Text(entry.name)
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(active ? .white : Theme.textSecondary)
                                    .padding(.horizontal, 5)
                                    .frame(height: 18)
                                    .background(active ? Theme.accentColor : Theme.tile)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                            }
                            .buttonStyle(.plain)
                            .help(entry.count > 0 ? "\(entry.count) 个作品" : entry.name)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxHeight: 260)

                HStack {
                    Text(
                        catalogQuery.isEmpty
                            ? "\(model.t("共")) \(entries.count) \(model.t("项"))"
                            : "\(model.t("匹配")) \(entries.count) \(model.t("项"))\(entries.count > shown ? "，\(model.t("已显示")) \(shown)" : "")"
                    )
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textMuted)
                    Spacer()
                    if entries.count > shown {
                        Button(model.t("显示更多")) { shown += 80 }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: Results

    private var results: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let error = state.error, state.works.isEmpty {
                StateBlock(
                    icon: "exclamationmark.triangle", text: error, error: true,
                    actionTitle: model.t("重试"),
                    action: { Task { await model.loadList(.search, reset: true) } }
                )
            } else if state.loading && state.works.isEmpty {
                SkeletonList()
            } else if state.works.isEmpty && state.loaded {
                StateBlock(
                    icon: "music.note", text: model.t("这里还没有作品。"),
                    hint: model.t("换个关键词或分类试试。")
                )
            } else if state.works.isEmpty {
                StateBlock(
                    icon: "magnifyingglass", text: model.t("搜索作品"),
                    hint: model.t("输入关键词，或从标签、社团、声优中筛选。")
                )
            } else {
                let best = Array(state.works.prefix(2))
                let related = Array(state.works.dropFirst(2))

                SectionHeading(title: model.t("最佳匹配"))
                ForEach(best) { work in
                    SearchResultRow(model: model, work: work)
                }

                if !related.isEmpty {
                    SectionHeading(title: model.t("相关作品"))
                    ForEach(related) { work in
                        SearchResultRow(model: model, work: work)
                    }
                }

                ListFooter(model: model, state: state, onLoadMore: {
                    Task { await model.loadList(.search) }
                })
            }
        }
    }
}

// MARK: - Search result row

struct SearchResultRow: View {
    @ObservedObject var model: AppModel
    var work: WorkSummary
    var index: Int? = nil
    var onRemove: (() -> Void)? = nil

    @State private var hovering = false

    private var subtitle: String {
        let name = work.circleName.isEmpty ? (work.vas.first ?? model.t("未知社团")) : work.circleName
        let tags = work.tags.prefix(2).joined(separator: " / ")
        return tags.isEmpty ? name : "\(name) · \(tags)"
    }

    var body: some View {
        HStack(spacing: 10) {
            if let index {
                Text("\(index + 1)")
                    .font(.system(size: 9.5).monospacedDigit())
                    .foregroundStyle(Theme.textMuted)
                    .frame(width: 18, alignment: .leading)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 5).fill(Theme.field)
                if !work.coverUrl.isEmpty { RemoteImage(url: work.coverUrl) }
                else {
                    Image(systemName: "music.note")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.textMuted)
                }
            }
            .frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 5))

            VStack(alignment: .leading, spacing: 1) {
                Text(work.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textMuted)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            if work.duration > 0 {
                Text(Format.duration(Double(work.duration)))
                    .font(.system(size: 9.5).monospacedDigit())
                    .foregroundStyle(Theme.textMuted)
            }

            IconButton(
                systemName: "play.circle.fill", size: 14,
                tooltip: model.t("播放")
            ) {
                Task { await model.playWorkById(work.id) }
            }

            Menu {
                Button(model.t("收藏（标记 / 评论）")) { model.openFavorite(work) }
                Button(model.t("添加到列表")) {
                    if model.requireAccount() { model.playlistTarget = work }
                }
                if let onRemove {
                    Divider()
                    Button(model.t("从列表移除"), role: .destructive) { onRemove() }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.textMuted)
                    .frame(width: 18, height: 16)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .opacity(hovering ? 1 : 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(hovering ? Theme.cardHover : .clear)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { Task { await model.openDetail(work.id) } }
    }
}

// MARK: - Random

struct RandomView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: PlayerController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PageHeader(title: model.t("随心听")) {
                Button(model.t("换一首")) { Task { await model.loadRandom() } }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            if let error = model.randomError, model.randomWork == nil {
                StateBlock(
                    icon: "exclamationmark.triangle", text: error, error: true,
                    actionTitle: model.t("重试"), action: { Task { await model.loadRandom() } }
                )
            } else if let work = model.randomWork {
                RandomCard(model: model, player: player, work: work)
            } else {
                StateBlock(
                    icon: model.randomLoading ? nil : "sparkles",
                    text: model.randomLoading ? model.t("正在挑选…") : model.t("暂时没有可推荐的作品。")
                )
            }
        }
        .onAppear {
            if model.randomWork == nil { Task { await model.loadRandom() } }
        }
    }

    struct RandomCard: View {
        @ObservedObject var model: AppModel
        @ObservedObject var player: PlayerController
        var work: WorkSummary

        @State private var hovering = false

        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        ZStack {
                            Rectangle().fill(Theme.field)
                            if !work.coverUrl.isEmpty { RemoteImage(url: work.coverUrl) }
                            if hovering {
                                Rectangle().fill(Color.black.opacity(0.2))
                            }
                            Button {
                                Task { await model.playWorkById(work.id) }
                            } label: {
                                ZStack {
                                    Circle().fill(Color.black.opacity(0.55)).frame(width: 40, height: 40)
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 16)).foregroundStyle(.white)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                .onHover { hovering = $0 }
                .onTapGesture { Task { await model.openDetail(work.id) } }

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if player.state.current?.workId == work.id { PulseDot() }
                    Text(work.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                }
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textMuted)

                FlowLayout(spacing: 3) {
                    SourceIdBadge(id: work.sourceId)
                    if work.nsfw { R18Chip() }
                    if work.hasSubtitle { Chip(text: model.t("字幕"), icon: "captions.bubble") }
                    ForEach(work.tags.prefix(3), id: \.self) { Chip(text: $0) }
                    if work.rating > 0 {
                        HStack(spacing: 1) {
                            Image(systemName: "star").font(.system(size: 8))
                            Text(String(format: "%.1f", work.rating))
                        }
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.textMuted)
                    }
                    if work.dlCount > 0 {
                        HStack(spacing: 1) {
                            Image(systemName: "arrow.down").font(.system(size: 8))
                            Text(Format.count(work.dlCount))
                        }
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.textMuted)
                    }
                    if !work.release.isEmpty {
                        Text(Format.date(work.release))
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.textMuted)
                    }
                }

                HStack(spacing: 4) {
                    Button(model.t("播放")) {
                        Task { await model.playWorkById(work.id) }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
                    IconButton(
                        systemName: model.isFavorite(work.id) ? "heart.fill" : "heart",
                        size: 13, active: model.isFavorite(work.id)
                    ) { model.openFavorite(work) }
                    IconButton(systemName: "folder.badge.plus", size: 13) {
                        if model.requireAccount() { model.playlistTarget = work }
                    }
                }
            }
            .frame(maxWidth: 420, alignment: .leading)
        }

        private var subtitle: String {
            let name = work.circleName.isEmpty ? (work.vas.first ?? model.t("未知社团")) : work.circleName
            return work.duration > 0
                ? "\(name) · \(Format.duration(Double(work.duration)))" : name
        }
    }
}

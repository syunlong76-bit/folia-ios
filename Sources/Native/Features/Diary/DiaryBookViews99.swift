import SwiftUI
import Photos
import PhotosUI
import UIKit

// DiaryBookViews99.swift — (99) 第 7 项书主页（SwiftUI）：
// 书页式布局（竖屏单页 / 横屏双页摊开，滑动翻页近似实现）、
// 今日草稿、时间轴、日历、歌曲聚合、回收站五页；记一笔编辑器、
// 条目详情、打印机动画＋分享卡导出在本文件内成套。
//
// 配色照已审样板与 DiaryViewController90 纸面口径：暖奶油纸面＋深墨字，
// 深色模式下走深纸面（可读优先）。

/// (102) 印章二维码墨色（与 DiaryPaper99.ink 同值，UIKit 侧；
/// (108) 纸面恒为样板浅纸，墨色不再随系统深色翻转）。
var diaryInkUIColor102: UIColor {
    UIColor(red: 0.18, green: 0.165, blue: 0.149, alpha: 1)
}

/// (108) 日记全书令牌单源——逐值照样板 v2 theme.css：
/// --bg #23201d / --surface #2e2a26 / --surface-alt #38322c /
/// --text #f3ede1 / --dim #a89e8d / --border #453f37 /
/// --accent #c8402a / --paper #faf4e6 / --paper-edge #efe4cb /
/// --ink #2e2a26 / --ink-dim #7a7264 / --rule #ddd0b4；
/// 抽屉底 #2b2723（Panels BottomSheet）、书封 #3a2f26
/// （Book Cover）、标签蓝 #44506b（DiaryPage tags）。
/// 样板 color-scheme 恒 dark：桌面/面板恒深、纸面恒浅，
/// 不随系统外观翻转（(107) 的深色模式深纸面口径撤销）。
enum DiaryPaper99 {
    static let paper = Color(red: 0.980, green: 0.957, blue: 0.902)
    static let paperEdge = Color(red: 0.937, green: 0.894, blue: 0.796)
    /// 卡面 = 纸面上的浅层（歌曲小卡在样板为纸面黑 4.5%，
    /// 单独取色处仍用此近白纸层，与 paper 同族）。
    static let card = Color(red: 1, green: 0.99, blue: 0.96)
    static let ink = Color(red: 0.180, green: 0.165, blue: 0.149)
    /// 纸面淡墨 = 样板 --ink-dim #7a7264。
    static let dim = Color(red: 0.478, green: 0.447, blue: 0.392)
    /// (108) accent 单源：样板红 #c8402a（代 (99)–(107)
    /// 的金 0.85/0.62/0.15）；全书引用此令牌处自动跟随。
    static let accent = Color(red: 0.784, green: 0.251, blue: 0.165)
    // MARK: (108) 深底面板令牌（样板 OverlayShell 口径）
    /// 面板/桌面底 = --bg #23201d。
    static let desk = Color(red: 0.137, green: 0.125, blue: 0.114)
    /// --surface #2e2a26（打印完成态心情面板等）。
    static let surface = Color(red: 0.180, green: 0.165, blue: 0.149)
    /// --space-surface-alt #38322c。
    static let surfaceAlt = Color(red: 0.220, green: 0.196, blue: 0.173)
    /// 底部抽屉底 #2b2723（Panels BottomSheet 实值）。
    static let sheet = Color(red: 0.169, green: 0.153, blue: 0.137)
    /// 书封 #3a2f26（Book Cover 实值）。
    static let cover = Color(red: 0.227, green: 0.184, blue: 0.149)
    /// 面板主文字 = --text #f3ede1。
    static let panelText = Color(red: 0.953, green: 0.929, blue: 0.882)
    /// 面板淡字 = --dim #a89e8d。
    static let panelDim = Color(red: 0.659, green: 0.620, blue: 0.553)
    /// 面板描边 = --border #453f37。
    static let panelBorder = Color(red: 0.271, green: 0.247, blue: 0.216)
    /// 面板行底 = 白 6%（Panels 各行 bg-white/6 实值）。
    static var panelRow: Color { Color.white.opacity(0.06) }
    /// 面板钮底 = 白 8%（OverlayShell/月导航 bg-white/8）。
    static var panelBtn: Color { Color.white.opacity(0.08) }
    /// 面板关闭钮底 = 白 10%（OverlayShell bg-white/10）。
    static var panelClose: Color { Color.white.opacity(0.10) }
    /// 标签 chip 蓝 #44506b（DiaryPage/PrintSheet 同值）。
    static let tagBlue = Color(red: 0.267, green: 0.314, blue: 0.420)
    /// 纸面分隔线 = 样板 --rule #ddd0b4。
    static let rule = Color(red: 0.867, green: 0.816, blue: 0.706)
    /// (107) 第 8 项：样板 font-song / font-kai 的原生字
    /// 体（面板标题/行文走 Songti、空态走 Kaiti，与条目
    /// 页日期行的宋体层级同源）。
    static func song(_ size: CGFloat) -> Font { .custom("Songti SC", size: size) }
    static func kai(_ size: CGFloat) -> Font { .custom("Kaiti SC", size: size) }
}

// MARK: - 封面加载（复用 NativeCoverLoader，与 DiaryViewController90 同口径）

final class DiaryCoverLoader99: ObservableObject {
    @Published var image: UIImage?
    func load(_ raw: String?) {
        guard let raw, image == nil else { return }
        let loader = NativeCoverLoader.shared
        let proxy = loader.proxiedURLString(raw, tier: 256)
        if let key = proxy, let cached = loader.cachedImage(for: key) { image = cached; return }
        if let cached = loader.cachedImageAnyTier(raw: raw, excludingTier: 256) { image = cached; return }
        Task { [weak self] in
            let loaded = await loader.image(for: proxy ?? raw, tier: 256)
            await MainActor.run { self?.image = loaded }
        }
    }
}

struct DiaryCoverView99: View {
    let raw: String?
    var size: CGFloat = 44
    /// (108) 圆角可调：样板 SongCard 封面 rounded-xl = 12。
    var radius: CGFloat = 8
    @StateObject private var loader = DiaryCoverLoader99()
    var body: some View {
        Group {
            if let image = loader.image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                DiaryPaper99.dim.opacity(0.25)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius))
        .onAppear { loader.load(raw) }
    }
}

// MARK: - 编辑器请求

struct DiaryEditorRequest99: Identifiable {
    var id = UUID()
    var song: DiarySong90?
    var prefillText: String = ""
    var isDraftConfirm: Bool = false
    var editing: DiaryEntry99?
    /// (109) 书页工具行直达：打开编辑器即呈对应抽屉
    /// （贴纸/标签/心情/字体），不许用户再找入口。
    var initialDrawer: DiaryEditorDrawer102? = nil
    /// (109) 书页工具行「照片」：打开编辑器即呈相册
    /// 选择器（先进编辑态、再选图，样板口径）。
    var autoPickPhotos: Bool = false
}

// MARK: - 书主页

struct DiaryBookRootView99: View {
    @ObservedObject var store: DiaryStore99
    let initialSong: DiarySong90?
    /// (110) 终口径复核⑤：歌曲「＋」通道带来的歌——非
    /// nil 时进书即翻到今天那页并把该歌贴上（见
    /// attachPlusSong110）；缝/控制台日记本入口传 nil。
    var autoAttachSong110: DiarySong90? = nil
    let onClose: () -> Void
    /// 「＋」自动贴歌只做一次（书根重绘不许重复建页）。
    @State private var didAttachPlus110 = false

    @State private var spreadIndex = 0
    @State private var dragOffset: CGFloat = 0
    /// (110) G #6/#7：就地编辑态（当前页条目 id）；独立
    /// 编辑 sheet 的呈现路径自此退役（DiaryEditorView99
    /// 文件保留备查，书流程不再呈出）。
    @State private var editingEntryId110: String?
    /// (110) 追加：头部控制台展开态（功能钮收进一个按钮）。
    @State private var consoleOpen110 = false
    /// (110) G：书内底部抽屉（贴纸/心情/字体/标签/签名/
    /// 锁设置），自工具行与页内入口唤起，点了才出。
    @State private var drawer110: DiaryBookDrawer110?
    /// (110) G：照片钮直接唤相册（不再经编辑器中转）。
    @State private var photoPicker110 = false
    @State private var shareEntry: DiaryEntry99?
    /// (101) 第 5 项：手写签名板开关（(104) 起入口在条目
    /// 页签名区，头部旧钮随书体重构撤除）。
    @State private var showSignaturePad101 = false
    /// (104) 日记线：面板（日历/时间轴/歌曲/回收站）——
    /// 过审样板定版为书之上的面板，不再是书页（(102) 把
    /// 它们做成书页是图 6「按歌曲卡片列表」的病灶）。
    @State private var panel104: DiaryPanel104?
    /// 草稿「丢弃」：草稿由今日播放计算生成、无条目本体
    /// 可删，丢弃＝本会话内不再作页（数据口径如实记于
    /// (104) 报告与审计表）。
    @State private var draftDismissed104 = false
    /// 朝向盒（非 @Published 的引用盒）：body 构建期写入
    /// 当前朝向，供面板点条目时把单元序换算成 spread 序，
    /// 避开在 body 里写 @State。
    @State private var geoBox104 = DiaryGeoBox104()

    enum DiaryPanel104: String, Identifiable {
        case calendar, timeline, songs, trash
        var id: String { rawValue }
    }

    private enum Unit104: Identifiable {
        case draft
        case entry(DiaryEntry99)
        /// (110) 终口径复核③：末尾恒置一页空白页——翻到
        /// 它点按即在该页新建今日条目就地写（Miller
        /// 14:57：新建不设按钮入口，空白页即入口）。
        case blank
        var id: String {
            switch self {
            case .draft: return "draft"
            case .entry(let entry): return entry.id
            case .blank: return "blank110"
            }
        }
    }

    /// 书的页单元：草稿页（未确认＋未丢弃＋今日有播放时
    /// 在首）＋条目页（store.entries 已倒序）＋末尾空白页。
    private func units() -> [Unit104] {
        var list: [Unit104] = []
        if !store.todayDraftConfirmed, !draftDismissed104,
           !store.todayPlays().isEmpty {
            list.append(.draft)
        }
        list.append(contentsOf: store.entries.map { Unit104.entry($0) })
        list.append(.blank)
        return list
    }

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            let _ = geoBox104.set(landscape)
            let units = units()
            let spreads = makeSpreads(count: units.count, landscape: landscape)
            VStack(spacing: 0) {
                header
                    .sheet(item: $drawer110) { drawer in
                        drawerView110(drawer, spreads: spreads, units: units)
                            .presentationDetents([.medium])
                            .presentationDragIndicator(.hidden)
                    }
                    .sheet(isPresented: $photoPicker110) {
                        DiaryPhotoPicker109 { results in
                            photoPicker110 = false
                            if let entry = currentEntry109(spreads: spreads,
                                                            units: units) {
                                importPhotos110(results, into: entry)
                            }
                        }
                    }
                    .sheet(isPresented: $showSignaturePad101) {
                        DiarySignaturePad99()
                            // (110) G #53：签名板改底部表单式
                            // 呈出（代旧全屏 sheet 观感）。
                            .presentationDetents([.medium, .large])
                            .presentationDragIndicator(.visible)
                    }
                    .onAppear { DiaryDogFrame102.preload() }
                // 书体：纸面容器＋中缝（横屏双页时中缝即书脊）
                ZStack {
                    // (108) 书封照样板 Book：外层 rounded-[22px]
                    // #3a2f26 封皮（外扩 8）＋内层纸面 14。
                    RoundedRectangle(cornerRadius: 22)
                        .fill(DiaryPaper99.cover)
                        .padding(-8)
                        .shadow(color: .black.opacity(0.55), radius: 30, y: 15)
                    RoundedRectangle(cornerRadius: 14)
                        .fill(DiaryPaper99.paper)
                        .shadow(color: .black.opacity(0.25), radius: 12, y: 5)
                    HStack(spacing: 0) {
                        let spread = spreads.isEmpty ? []
                            : spreads[min(spreadIndex, spreads.count - 1)]
                        ForEach(spread, id: \.self) { unitIndex in
                            unitView(units[unitIndex])
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            if landscape, unitIndex == spread.first {
                                Rectangle()
                                    .fill(LinearGradient(colors: [.clear, .black.opacity(0.16), .clear],
                                                         startPoint: .leading, endPoint: .trailing))
                                    .frame(width: 22)
                            }
                        }
                        if units.isEmpty {
                            emptyPage104
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    // (101) 第 5 项：真翻页——拖动时书页绕纵轴
                    // 3D 卷起（perspective + 随动明暗），松手
                    // 弹簧落定换页（下方手势），(104) 沿用。
                    .modifier(DiaryPageCurl101(offset: dragOffset,
                                               width: geo.size.width))
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .gesture(
                    DragGesture(minimumDistance: 24)
                        .onChanged { value in
                            // (110) 追加：横向主导才跟随卷页——
                            // 长文页内竖滚（条目页 ScrollView）
                            // 的纵向拖动不许带动翻页卷角。
                            if abs(value.translation.width)
                                > abs(value.translation.height) * 1.2 {
                                dragOffset = value.translation.width
                            }
                        }
                        .onEnded { value in
                            // (110) G #60：翻页判定改样板口径
                            // ——拖过页宽 35% 或甩动（预测落点
                            // 过 35%）即换页；落定 580ms 样板
                            // 曲线 cubic-bezier(0.32,1.35,0.42,1)。
                            // 追加：纵向主导的拖动（页内滚动）
                            // 不参与翻页判定。
                            var next = spreadIndex
                            let threshold = geo.size.width * 0.35
                            let horizontal = abs(value.translation.width)
                                > abs(value.translation.height) * 1.2
                            if horizontal, value.translation.width < -threshold
                                || horizontal && value.predictedEndTranslation.width < -threshold {
                                next = min(spreadIndex + 1, spreads.count - 1)
                            }
                            if horizontal, value.translation.width > threshold
                                || horizontal && value.predictedEndTranslation.width > threshold {
                                next = max(spreadIndex - 1, 0)
                            }
                            Breadcrumbs.log("p110 diary flip turned=\(next != spreadIndex ? 1 : 0) i=\(next)")
                            withAnimation(.timingCurve(0.32, 1.35, 0.42, 1,
                                                       duration: 0.58)) {
                                spreadIndex = next
                                dragOffset = 0
                            }
                        })
                footer(spreads: spreads, units: units)
                toolRow109(spreads: spreads, units: units)
                    .sheet(item: $shareEntry) { entry in
                        // (117) 探针②：呈出事务已开始构建内容
                        // （tap 有而本行无 ⇒ 卡在书根重算/呈出事务）。
                        let _ = Breadcrumbs.logSync("p117 diary print sheetbuild id=\(entry.id)")
                        DiaryShareView99(entry: entry)
                    }
                    .sheet(item: $panel104) { panel in
                        panelView104(panel)
                    }
            }
            // (108) 书根桌面底 = 样板 App 根 bg-[var(--bg)]
            // #23201d 恒深（不再随系统外观/浅色模式变浅）。
            .background(DiaryPaper99.desk)
            .onAppear { Breadcrumbs.log("p108 diary accent=red panel=dark") }
            // (110) 终口径复核⑤：「＋」通道——锁已由宿主
            // DiaryBookViewController99 在进书前走完，本处
            // 只做落点：翻到今天那页＋该歌贴上＋就地编辑。
            .onAppear {
                guard !didAttachPlus110, let song = autoAttachSong110
                else { return }
                didAttachPlus110 = true
                attachPlusSong110(song)
            }
            // (110) DS 二轮 A7 落痕：六钮抽屉开/关前后当
            // 前页 id 与滚动偏移不变——书根打页 id、条目
            // 页探针打偏移，两枚对照（开/关各一枚）。
            .onChange(of: drawer110) { _, newValue in
                let probe = DiaryPageScrollProbe110.shared
                Breadcrumbs.log("p110 diary drawer \(newValue == nil ? "close" : "open") page=\(currentEntry109(spreads: spreads, units: units)?.id ?? "none") probeid=\(probe.entryId.isEmpty ? "none" : probe.entryId) offset=\(Int(probe.offset))")
            }
            .onChange(of: spreadIndex) { _, newValue in
                // (110) G #8：翻页即退出就地编辑。
                // (111)：清标志前先经提交总线显式驱动落盘。
                if editingEntryId110 != nil {
                    DiaryEditCommitBus111.shared.request()
                    editingEntryId110 = nil
                    Breadcrumbs.log("p111 diary edit exit reason=page-turn commit=bus")
                }
                let unitsNow = self.units()
                let spreadsNow = makeSpreads(count: unitsNow.count,
                                              landscape: geoBox104.landscape)
                guard !spreadsNow.isEmpty else { return }
                let spread = spreadsNow[min(newValue, spreadsNow.count - 1)]
                if let first = spread.first, unitsNow.indices.contains(first) {
                    Breadcrumbs.log("p104 diary page i=\(newValue) id=\(unitsNow[first].id)")
                }
            }
        }
    }

    private func makeSpreads(count: Int, landscape: Bool) -> [[Int]] {
        let pages = Array(0..<count)
        guard landscape else { return pages.map { [$0] } }
        var spreads: [[Int]] = []
        var i = 0
        while i < pages.count {
            spreads.append(i + 1 < pages.count ? [pages[i], pages[i + 1]] : [pages[i]])
            i += 2
        }
        return spreads
    }

    /// (110) 追加（14:42 图证，覆盖同包头部第一稿）：标题
    /// 区回归并独占横向空间——「音乐日记本」宋体 21 半粗
    /// ＋副题「以歌为线索，记下每一个时刻」宋体 11，均
    /// fixedSize 横排、layoutPriority 最高，右侧只许一个
    /// 控制台按钮（40pt 圆钮）＋编辑中的「完成」pill。
    /// 全部功能（隐私锁/日历/时间轴/按歌曲/回收站/记一
    /// 笔/关闭）收进控制台：点开在头部下方展开一排 pill
    /// （横滑兜底），点任一项即收起，不许一排圆钮常驻
    /// 挤占标题（(108) 头部塌版的根因形态）。
    private var header: some View {
        // (110) 终口径复核④：头部收紧一档（标题 21→19、
        // 控制台钮 40→38、上下 padding 收紧），省出的高
        // 度给书页本体；底线＝标题横排完整、副题一行、
        // 控制台钮 ≥36pt 可点。
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("音乐日记本")
                        .font(DiaryPaper99.song(19))
                        .fontWeight(.semibold)
                        .foregroundColor(DiaryPaper99.panelText)
                        .fixedSize(horizontal: true, vertical: false)
                    Text("以歌为线索，记下每一个时刻")
                        .font(DiaryPaper99.song(11))
                        .foregroundColor(DiaryPaper99.panelDim)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .layoutPriority(1)
                Spacer(minLength: 8)
                if editingEntryId110 != nil {
                    Button {
                        // (111)：先经提交总线显式驱动在场页
                        // 落盘，再清编辑标志（旧制只清标志、
                        // 靠条目页 onChange 副作用提交，可静
                        // 默丢失——(110) 日志实证）。
                        DiaryEditCommitBus111.shared.request()
                        editingEntryId110 = nil
                        Breadcrumbs.log("p111 diary edit exit reason=done commit=bus")
                    } label: {
                        Text("完成")
                            .font(DiaryPaper99.song(13))
                            .fontWeight(.semibold)
                            .foregroundColor(.white)
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(Capsule().fill(DiaryPaper99.accent))
                    }
                }
                Button {
                    let next = !consoleOpen110
                    withAnimation(.spring(response: 0.35,
                                          dampingFraction: 0.9)) {
                        consoleOpen110 = next
                    }
                    Breadcrumbs.log("p110 diary console open=\(next ? 1 : 0)")
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(DiaryPaper99.panelClose))
                        .foregroundColor(DiaryPaper99.panelText)
                }
                .accessibilityLabel("控制台")
            }
            if consoleOpen110 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        headerPill110(icon: DiaryLockStore102.shared.configured
                                          ? "lock.fill" : "lock.open",
                                      label: DiaryLockStore102.shared.configured
                                          ? "隐私锁" : "设置锁") {
                            consoleOpen110 = false
                            drawer110 = .lock
                        }
                        headerPill110(icon: "calendar", label: "日历") {
                            consoleOpen110 = false
                            panel104 = .calendar
                        }
                        headerPill110(icon: "list.bullet", label: "时间轴") {
                            consoleOpen110 = false
                            panel104 = .timeline
                        }
                        headerPill110(icon: "music.note.list", label: "按歌曲") {
                            consoleOpen110 = false
                            panel104 = .songs
                        }
                        headerPill110(icon: "trash", label: "回收站") {
                            consoleOpen110 = false
                            panel104 = .trash
                        }
                        // (110) 终口径复核③（Miller 14:57）：
                        // 「记一笔」按钮删除——新建日记不设
                        // 按钮入口，翻到末尾空白页点按即写。
                        headerPill110(icon: "xmark", label: "关闭") {
                            onClose()
                        }
                    }
                    .padding(.vertical, 2)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 2)
    }

    private func headerPill110(icon: String, label: String,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 12))
                Text(label).font(DiaryPaper99.song(13)).fixedSize()
            }
            .foregroundColor(DiaryPaper99.panelText)
            .padding(.horizontal, 11).padding(.vertical, 7)
            .background(Capsule().fill(DiaryPaper99.panelBtn))
        }
    }

    /// (110) 终口径复核③/⑤共用建条目：以指定歌曲建今日
    /// 条目（歌词行取歌词仓缓存中当前播放位置的一行，
    /// 无缓存则 nil 不造假），翻到该页并进入就地编辑。
    /// 入口只剩两条：末尾空白页点按（歌为 nil 或初始歌）
    /// 与歌曲「＋」通道（歌为被点歌曲）——「记一笔」按
    /// 钮入口已按 Miller 14:57 终口径删除。
    @discardableResult
    private func createEntry110(song: DiarySong90?) -> DiaryEntry99 {
        var lyric: String?
        if let song,
           let cached = LyricRepository.shared.cachedEntry(for: song.id),
           !cached.lines.isEmpty {
            let now = PlaybackEngine.shared.currentTime
            lyric = cached.lines.last(where: { $0.time <= now + 0.5 })?.text
                ?? cached.lines.first?.text
        }
        let entry = store.addEntry(
            text: store.editorAutosave, mood: nil, stickerNames: [],
            song: song, lyric: lyric)
        store.setEditorAutosave("")
        focusEntry110(entry)
        editingEntryId110 = entry.id
        Breadcrumbs.log("p110 diary create id=\(entry.id) lyric=\(lyric != nil ? 1 : 0)")
        return entry
    }

    /// (110) 终口径复核③：空白页点按＝在该页直接新建
    /// 今日条目并就地编辑（不设任何按钮入口）。
    private func startBlankEntry110() {
        let entry = createEntry110(song: initialSong)
        Breadcrumbs.log("p110 diary blankpage edit id=\(entry.id)")
    }

    /// (110) 终口径复核⑤＋DS 二轮 A8 边界：「＋」通道
    /// 落点——解锁进书后自动处理被贴歌曲：
    /// · 今日页已有该歌（主卡或追加卡）→ 只翻到该页；
    /// · 今日页存在且已有别的歌曲卡 → **追加新卡**
    ///   （moreSongs），不覆盖主卡、不动用户已写内容；
    /// · 今日页存在但无歌曲卡 → 填主卡；
    /// · 今日无页 → 新建今日页、歌曲以歌曲卡形态贴上。
    /// 落点一律就地可写。
    private func attachPlusSong110(_ song: DiarySong90) {
        let today = DiaryStore99.dateKey(for: Date())
        let todayEntries = store.entries.filter { $0.dateKey == today }
        if let existing = todayEntries.first(where: {
            $0.songId == song.id
                || $0.moreSongs.contains(where: { $0.id == song.id })
        }) {
            focusEntry110(existing)
            editingEntryId110 = existing.id
        } else if var existing = todayEntries.first {
            if existing.songId == nil {
                existing.songId = song.id
                existing.songTitle = song.title
                existing.songArtist = song.artist
                existing.songArtwork = song.artwork
            } else {
                existing.moreSongs.append(song)
            }
            store.updateEntry(existing)
            focusEntry110(existing)
            editingEntryId110 = existing.id
        } else {
            createEntry110(song: song)
        }
        Breadcrumbs.log("p110 diary plus entry song=\(song.id)")
    }

    private func focusEntry110(_ entry: DiaryEntry99) {
        let units = units()
        guard let idx = units.firstIndex(where: { $0.id == entry.id })
        else { return }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
            spreadIndex = geoBox104.landscape ? idx / 2 : idx
        }
    }

    /// (110) G：照片钮导入——落点 PHOTO_SLOTS 轮换、胶带
    /// 色轮换（与旧编辑器 importPhotos109 同口径），直
    /// 接写回当前条目（不再经编辑器会话）。
    private func importPhotos110(_ results: [PHPickerResult],
                                 into entry: DiaryEntry99) {
        DiaryPhotoImport109.process(results) { imported in
            guard !imported.isEmpty else { return }
            var updated = entry
            let base = updated.photos.count
            let slots: [(Double, Double, Double)] = [
                (0.30, 0.34, -5), (0.66, 0.48, 4), (0.38, 0.64, -3),
                (0.70, 0.26, 6), (0.54, 0.56, -6),
            ]
            for (index, media) in imported.enumerated() {
                let slot = slots[(base + index) % slots.count]
                updated.photos.append(DiaryPhotoPlacement109(
                    id: UUID().uuidString,
                    mediaName: media.mediaName,
                    posterName: media.posterName,
                    isVideo: media.isVideo,
                    caption: "", aspect: media.aspect,
                    tape: (base + index) % 4,
                    fx: slot.0, fy: slot.1, scale: 1,
                    rotation: slot.2 * .pi / 180))
            }
            store.updateEntry(updated)
            Breadcrumbs.log("p110 photo add n=\(updated.photos.count) added=\(imported.count)")
        }
    }

    private func footer(spreads: [[Int]], units: [Unit104]) -> some View {
        // (110) 终口径复核③（Miller 14:57）：底部点击翻
        // 页按钮（上一页/下一页 chevron）删除——已有手
        // 动拖动翻页，页脚只留页码。
        HStack {
            Spacer()
            Text(footerText104(spreads: spreads, units: units))
                .font(DiaryPaper99.song(13)).foregroundColor(DiaryPaper99.panelDim)
            Spacer()
        }
        .foregroundColor(DiaryPaper99.panelText)
        .padding(.horizontal, 22)
        .padding(.vertical, 10)
    }

    // MARK: (109) 条目页底部工具行

    /// 当前 spread 首个条目（样板 primary 口径：横屏取左
    /// 页）；草稿页/空书为 nil，工具行整行禁用。
    private func currentEntry109(spreads: [[Int]], units: [Unit104]) -> DiaryEntry99? {
        guard !spreads.isEmpty, !units.isEmpty else { return nil }
        let spread = spreads[min(spreadIndex, spreads.count - 1)]
        guard let first = spread.first, units.indices.contains(first),
              case .entry(let entry) = units[first] else { return nil }
        return entry
    }

    /// (109) 工具行（样板 App footer 工具行同位同式）：六
    /// 钮等分、高 44、白 8% pill、宋体 13、390 宽一屏全显
    /// 零横向溢出；工具名不缩、当前值后缀以 panelDim 截断。
    /// (110) G：贴纸/标签/心情/字体＝进当前页编辑态＋开
    /// 书内底部抽屉；照片＝直接唤相册导入当前条目；打印
    /// ＝既有导出面。全部不再经独立编辑器。
    private func toolRow109(spreads: [[Int]], units: [Unit104]) -> some View {
        let entry = currentEntry109(spreads: spreads, units: units)
        let enabled = entry != nil
        return HStack(spacing: 6) {
            toolButton109(name: "贴纸", enabled: enabled) {
                if let entry {
                    editingEntryId110 = entry.id
                    drawer110 = .stickers
                }
            }
            toolButton109(name: "照片", symbol: "photo",
                          suffix: entry.flatMap {
                              $0.photos.isEmpty ? nil : "· \($0.photos.count)"
                          },
                          enabled: enabled) {
                if entry != nil { photoPicker110 = true }
            }
            toolButton109(name: "标签",
                          suffix: entry.flatMap {
                              $0.tags.isEmpty ? nil : "· \($0.tags.count)"
                          },
                          enabled: enabled) {
                if let entry {
                    editingEntryId110 = entry.id
                    drawer110 = .tags
                }
            }
            toolButton109(name: "心情",
                          suffix: entry?.mood.map { "· \($0)" },
                          enabled: enabled) {
                if let entry {
                    editingEntryId110 = entry.id
                    drawer110 = .mood
                }
            }
            toolButton109(name: "字体",
                          suffix: entry.map {
                              "· \(DiaryBodyFont102.displayName($0.fontName))"
                          },
                          enabled: enabled) {
                if let entry {
                    editingEntryId110 = entry.id
                    drawer110 = .font
                }
            }
            toolButton109(name: "打印", enabled: enabled) {
                if let entry {
                    // (117) 探针①：置位前同步落盘，钉死「点
                    // 打印」时刻（旧制此处零埋点，卡死无从判读）。
                    Breadcrumbs.logSync("p117 diary print tap id=\(entry.id) src=toolbar")
                    shareEntry = entry
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private func toolButton109(name: String, symbol: String? = nil,
                               suffix: String? = nil, enabled: Bool,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 13))
                }
                Text(name)
                    .font(DiaryPaper99.song(13))
                    .fixedSize()
                if let suffix {
                    Text(suffix)
                        .font(DiaryPaper99.song(13))
                        .foregroundColor(DiaryPaper99.panelDim)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .foregroundColor(DiaryPaper99.panelText)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(Capsule().fill(DiaryPaper99.panelBtn))
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }

    private func footerText104(spreads: [[Int]], units: [Unit104]) -> String {
        // (110) G #5：页脚改样板「x / y」（宋体 13 dim），
        // 删旧「第 x / y 页 · 日期」系统字行。
        guard !units.isEmpty, !spreads.isEmpty else { return "" }
        let idx = min(spreadIndex, spreads.count - 1)
        return "\(idx + 1) / \(spreads.count)"
    }

    @ViewBuilder
    private func unitView(_ unit: Unit104) -> some View {
        switch unit {
        case .draft:
            DiaryDraftPage104(store: store,
                              onConfirmEdit: { _, _ in
                                  // (110) G #23：草稿页只剩两钮
                                  // （存进日记本/丢弃）；存进＝
                                  // 以草稿原文确认建条目，翻页
                                  // 就地编辑（页内第三钮已删，
                                  // 此回调保留签名兼容不再触发）。
                                  if let entry = store.confirmTodayDraft() {
                                      focusEntry110(entry)
                                      editingEntryId110 = entry.id
                                  }
                              },
                              onDiscard: { draftDismissed104 = true })
        case .entry(let entry):
            DiaryEntryPage104(entry: entry,
                              editing: editingEntryId110 == entry.id,
                              onEnterEdit: {
                                  editingEntryId110 = entry.id
                                  Breadcrumbs.log("p110 diary edit enter id=\(entry.id)")
                              },
                              onExitEdit: {
                                  if editingEntryId110 == entry.id {
                                      // (111)：退出前显式驱动提交。
                                      DiaryEditCommitBus111.shared.request()
                                      editingEntryId110 = nil
                                  }
                              },
                              onUpdate: { store.updateEntry($0) },
                              onPrint: {
                                  // (117) 探针①：同工具行入口，src=page。
                                  Breadcrumbs.logSync("p117 diary print tap id=\(entry.id) src=page")
                                  shareEntry = entry
                              },
                              onTrash: { store.trashEntry(id: entry.id) },
                              onSignature: { showSignaturePad101 = true })
        case .blank:
            blankPage110
        }
    }

    /// (110) 终口径复核③：空白页——今日日期行＋整页格
    /// 线（与条目页同纸面语法），整页可点，点按即新建
    /// 今日条目并就地进入编辑（落痕 blankpage edit）。
    private var blankPage110: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    Text(blankPrettyDate110)
                        .font(DiaryPaper99.song(15))
                        .fontWeight(.semibold)
                        .foregroundColor(DiaryPaper99.ink)
                    Text(blankWeekday110)
                        .font(DiaryPaper99.song(13))
                        .foregroundColor(DiaryPaper99.dim)
                    Spacer()
                    Text(DiaryStore99.dateKey(for: Date()))
                        .font(DiaryPaper99.song(12))
                        .foregroundColor(DiaryPaper99.dim)
                }
                .frame(height: 32)
                DiaryRuledLines104()
                    .padding(.top, 32)
            }
            .padding(.horizontal, 24)
            .padding(.top, 32)
            .padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { startBlankEntry110() }
    }

    private var blankPrettyDate110: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月d日"
        return f.string(from: Date())
    }

    private var blankWeekday110: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "EEEE"
        return f.string(from: Date())
    }

    private var emptyPage104: some View {
        VStack(spacing: 10) {
            Text("还没有日记")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(DiaryPaper99.ink)
            Text("听几首歌生成今日草稿，或翻到最后的空白页点按书写。")
                .font(.system(size: 12.5))
                .foregroundColor(DiaryPaper99.dim)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 面板容器：(108) 照样板 OverlayShell 实值——深底
    /// bg-[var(--bg)] #23201d、宋体 18 半粗标题（--text）、
    /// 40×40 圆形关闭钮（bg-white/10）、头 padding px-4
    /// pt-3 pb-2；内容区 px-4。内容复用既有四个功能
    /// View（数据通路不动，只换呈现）。
    @ViewBuilder
    private func panelView104(_ panel: DiaryPanel104) -> some View {
        ZStack {
            DiaryPaper99.desk.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Text(panelTitle104(panel))
                        .font(DiaryPaper99.song(18))
                        .fontWeight(.semibold)
                        .foregroundColor(DiaryPaper99.panelText)
                    Spacer()
                    Button { panel104 = nil } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(DiaryPaper99.panelClose))
                            .foregroundColor(DiaryPaper99.panelText)
                    }
                    .accessibilityLabel("关闭\(panelTitle104(panel))")
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)
                switch panel {
                case .calendar:
                    DiaryCalendarPage99(store: store, onSelect: focusEntry104)
                case .timeline:
                    DiaryTimelinePage99(store: store, onSelect: focusEntry104)
                case .songs:
                    DiarySongsPage99(store: store, onSelect: focusEntry104)
                case .trash:
                    DiaryTrashPage99(store: store)
                }
            }
        }
    }

    private func panelTitle104(_ panel: DiaryPanel104) -> String {
        switch panel {
        case .calendar: return "日历"
        case .timeline: return "时间轴"
        case .songs: return "按歌曲"
        case .trash: return "回收站"
        }
    }

    /// 面板内点条目：关面板＋翻书到该条目页。
    private func focusEntry104(_ entry: DiaryEntry99) {
        panel104 = nil
        let units = units()
        guard let idx = units.firstIndex(where: { $0.id == entry.id })
        else { return }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
            spreadIndex = geoBox104.landscape ? idx / 2 : idx
        }
        Breadcrumbs.log("p104 diary focus id=\(entry.id)")
    }
}

/// (110) G：书内底部抽屉种类（贴纸/标签/心情/字体/锁
/// 设置）——样板 BottomSheet 口径：sheet 底 #2b2723、
/// 顶圆角 24、无标题行，点了才出、绝不自弹。
enum DiaryBookDrawer110: Identifiable {
    case stickers, tags, mood, font, lock
    var id: Int { hashValue }
}

extension DiaryBookRootView99 {

    /// 抽屉内容（书根 .sheet 呈出，detents .medium）。
    @ViewBuilder
    private func drawerView110(_ drawer: DiaryBookDrawer110,
                               spreads: [[Int]],
                               units: [Unit104]) -> some View {
        ZStack {
            DiaryPaper99.sheet.ignoresSafeArea()
            Group {
                if drawer == .lock {
                    DiaryLockSettings110()
                } else if let entry = currentEntry109(spreads: spreads, units: units) {
                    switch drawer {
                    case .stickers:
                        DiaryStickerDrawer110(entry: entry) {
                            store.updateEntry($0)
                        }
                    case .tags:
                        DiaryTagsDrawer110(entry: entry) {
                            store.updateEntry($0)
                        }
                    case .mood:
                        DiaryMoodDrawer110(entry: entry) {
                            store.updateEntry($0)
                        }
                    case .font:
                        DiaryFontDrawer110(entry: entry) {
                            store.updateEntry($0)
                        }
                    case .lock:
                        DiaryLockSettings110()
                    }
                } else {
                    Text("先选一页日记")
                        .font(DiaryPaper99.song(13))
                        .foregroundColor(DiaryPaper99.panelDim)
                }
            }
            .padding(18)
        }
        .colorScheme(.dark)
    }
}

/// (110) G #32：贴纸抽屉——4 列、图 56、格 white/6
/// rounded-2xl，无说明文字；点格切换该贴纸上/下页，
/// 新贴纸按预置错开落点入场（代旧全落 0.5/0.5）。
private struct DiaryStickerDrawer110: View {
    let entry: DiaryEntry99
    let onUpdate: (DiaryEntry99) -> Void

    /// 预置错开落点（fx, fy 场分数）。
    private static let slots110: [(Double, Double)] = [
        (0.30, 0.30), (0.68, 0.42), (0.42, 0.58), (0.74, 0.22),
        (0.24, 0.52), (0.58, 0.68), (0.80, 0.60), (0.36, 0.76),
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8),
                                     count: 4), spacing: 8) {
                ForEach(DiarySticker99.all) { sticker in
                    let placed = entry.placements.contains {
                        $0.name == sticker.relativeName
                    }
                    Button {
                        toggle(sticker)
                    } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 16)
                                .fill(Color.white.opacity(0.06))
                            if let img = sticker.image {
                                Image(uiImage: img)
                                    .resizable().scaledToFit()
                                    .frame(width: 56, height: 56)
                            }
                            if placed {
                                RoundedRectangle(cornerRadius: 16)
                                    .strokeBorder(DiaryPaper99.accent, lineWidth: 2)
                            }
                        }
                        .frame(height: 76)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func toggle(_ sticker: DiarySticker99) {
        var updated = entry
        if updated.placements.contains(where: { $0.name == sticker.relativeName }) {
            updated.placements.removeAll { $0.name == sticker.relativeName }
        } else {
            let slot = Self.slots110[updated.placements.count
                % Self.slots110.count]
            updated.placements.append(DiaryStickerPlacement99(
                name: sticker.relativeName,
                fx: slot.0, fy: slot.1, scale: 1, rotation: 0))
        }
        updated.stickerNames = updated.placements.map(\.name)
        onUpdate(updated)
        Breadcrumbs.log("p110 diary sticker toggle n=\(updated.placements.count)")
    }
}

/// (110) G #21/#30：心情抽屉——显式「未设置」在首，
/// 其后样板 6 心情 chip；选中 accent 底。
private struct DiaryMoodDrawer110: View {
    let entry: DiaryEntry99
    let onUpdate: (DiaryEntry99) -> Void

    var body: some View {
        FlowLayout110(spacing: 8) {
            chip(label: "未设置", selected: entry.mood == nil) {
                var updated = entry
                updated.mood = nil
                onUpdate(updated)
            }
            ForEach(DiaryStore99.moods, id: \.self) { mood in
                chip(label: mood, selected: entry.mood == mood) {
                    var updated = entry
                    updated.mood = mood
                    onUpdate(updated)
                }
            }
        }
    }

    private func chip(label: String, selected: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(DiaryPaper99.song(14))
                .foregroundColor(selected ? .white : DiaryPaper99.panelText)
                .padding(.horizontal, 16).padding(.vertical, 9)
                .background(Capsule().fill(selected
                    ? DiaryPaper99.accent
                    : Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
    }
}

/// (110) G #26/#27：字体抽屉——六款逐行，每行以该字
/// 体本身写其名＋样例字；选中行 accent 描边。无标题。
private struct DiaryFontDrawer110: View {
    let entry: DiaryEntry99
    let onUpdate: (DiaryEntry99) -> Void

    var body: some View {
        VStack(spacing: 8) {
            ForEach(DiaryBodyFont102.specs110, id: \.id) { spec in
                let selected = DiaryBodyFont102.spec(for: entry.fontName).id == spec.id
                Button {
                    var updated = entry
                    updated.fontName = spec.id
                    onUpdate(updated)
                } label: {
                    HStack(spacing: 12) {
                        Text(spec.display)
                            .font(.custom(spec.psName, size: 19))
                            .foregroundColor(DiaryPaper99.panelText)
                        Text("把心事说给晚风听")
                            .font(.custom(spec.psName, size: 15))
                            .foregroundColor(DiaryPaper99.panelDim)
                            .lineLimit(1)
                        Spacer()
                        if selected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(DiaryPaper99.accent)
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 14)
                        .fill(Color.white.opacity(0.06)))
                    .overlay(RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(selected ? DiaryPaper99.accent
                                      : Color.clear, lineWidth: 1.5))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// (110) G：标签抽屉——标签池切换＋自定义添加＋扫码
/// 开关（与旧编辑器标签抽屉同数据口径，改直写条目）。
private struct DiaryTagsDrawer110: View {
    let entry: DiaryEntry99
    let onUpdate: (DiaryEntry99) -> Void
    @State private var customTag110 = ""

    private static let pool110 = ["夜晚", "单曲循环", "散步", "下雨", "工作", "周末"]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            FlowLayout110(spacing: 8) {
                ForEach(Self.pool110, id: \.self) { tag in
                    let selected = entry.tags.contains(tag)
                    Button {
                        var updated = entry
                        if selected {
                            updated.tags.removeAll { $0 == tag }
                        } else {
                            updated.tags.append(tag)
                        }
                        onUpdate(updated)
                    } label: {
                        Text("#\(tag)")
                            .font(DiaryPaper99.song(13))
                            .foregroundColor(selected ? .white
                                             : DiaryPaper99.panelText)
                            .padding(.horizontal, 13).padding(.vertical, 7)
                            .background(Capsule().fill(selected
                                ? DiaryPaper99.tagBlue
                                : Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 8) {
                TextField("自定义标签", text: $customTag110)
                    .font(DiaryPaper99.song(14))
                    .foregroundColor(DiaryPaper99.panelText)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 10)
                        .fill(Color.white.opacity(0.08)))
                Button("添加") {
                    let tag = customTag110.trimmingCharacters(
                        in: .whitespacesAndNewlines)
                    guard !tag.isEmpty, !entry.tags.contains(tag) else { return }
                    var updated = entry
                    updated.tags.append(tag)
                    onUpdate(updated)
                    customTag110 = ""
                }
                .font(DiaryPaper99.song(14))
                .fontWeight(.semibold)
                .foregroundColor(DiaryPaper99.accent)
            }
            Toggle(isOn: Binding(
                get: { entry.scanAllowed },
                set: { on in
                    var updated = entry
                    updated.scanAllowed = on
                    onUpdate(updated)
                })) {
                Text("允许扫码访问")
                    .font(DiaryPaper99.song(14))
                    .foregroundColor(DiaryPaper99.panelText)
            }
            .tint(DiaryPaper99.accent)
        }
    }
}

/// 简易流式布局（chip 换行）——抽屉内共用。
private struct FlowLayout110: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews,
                      cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 320
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// 朝向引用盒（见 DiaryBookRootView99.geoBox104 注）。
private final class DiaryGeoBox104 {
    var landscape = false
    func set(_ value: Bool) { landscape = value }
}

// MARK: - (104) 条目页（过审样板 DiaryPage 构成）

/// 一页 = 一条日记（样板 DiaryPage.tsx 逐项）：日期行
/// （大日期＋星期，右为日期）→ 标题行 → 歌曲封面小卡
/// （含歌词行）→ 格线正文（32pt 格线、条目字体、行距
/// 补到整格）→ 标签行 → 底行（左移入回收站、右签名
/// 区）→ 贴纸/照片全页覆盖层（场高契约坐标，与打印/
/// 访客同口径）。心情不上页（样板定版）。(110) G 起
/// 点页身＝就地编辑：标题/正文原位变输入框、贴纸照片
/// 页上直接拖，独立编辑 sheet 呈现路径退役。
/// (110) 追加：条目页内容实测高（长文长纸滚动判定）。
private struct DiaryPageHeightKey110: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// (110) DS 二轮 A2：条目页滚动偏移回传（视口量，仅作
/// 坐标对照/抽屉自证，永不进坐标换算）。
private struct DiaryScrollOffsetKey110: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// (110) DS 二轮 A7：当前页滚动探针——条目页写、书根
/// 在抽屉开/关时读，对照「当前页 id＋滚动偏移不变」。
final class DiaryPageScrollProbe110 {
    static let shared = DiaryPageScrollProbe110()
    var entryId: String = ""
    var offset: CGFloat = 0
}

/// (111) 编辑提交总线：完成钮/翻页退出在清编辑标志之前
/// 先经此总线显式驱动在场条目页提交——旧制只靠条目页
/// onChange(of: editing) 的副作用，视图被分页器回收或标
/// 志竞态时提交可静默丢失（(110) 日志 6 次 edit exit done
/// 无一次伴随 save 实证）。提交本体幂等（基底取 store 现
/// 行条目），总线与 onChange 双路同发不重复写。
final class DiaryEditCommitBus111: ObservableObject {
    static let shared = DiaryEditCommitBus111()
    @Published var token = 0
    func request() { token += 1 }
}

struct DiaryEntryPage104: View {
    let entry: DiaryEntry99
    /// (110) G #6：就地编辑态（根视图持有、翻页即清）。
    let editing: Bool
    let onEnterEdit: () -> Void
    let onExitEdit: () -> Void
    /// 写穿保存（根视图转 store.updateEntry）。
    let onUpdate: (DiaryEntry99) -> Void
    let onPrint: () -> Void
    let onTrash: () -> Void
    let onSignature: () -> Void
    @ObservedObject private var sigStore = DiarySignature99.shared
    @ObservedObject private var fontSig102 = DiaryFontSignature102.shared
    /// (111) 提交总线观察（完成/翻页显式驱动提交）。
    @ObservedObject private var commitBus111 = DiaryEditCommitBus111.shared

    /// 就地编辑草稿（标题/正文）：进入编辑时从条目装载，
    /// 退出编辑（完成/翻页/关书）时提交写穿。
    /// draftsLoaded110：页以 editing=true 首帧出现时
    /// onChange 不触发，须 onAppear 补装载；未装载禁止
    /// 提交（防空草稿覆盖正文）。
    @State private var draftTitle110 = ""
    @State private var draftText110 = ""
    @State private var draftsLoaded110 = false
    @State private var selectedSticker110: String?
    @State private var selectedPhoto110: String?
    /// (110) 追加：内容实测高（长文支持）。
    @State private var contentHeight110: CGFloat = 0
    /// (110) DS 二轮 A2：滚动偏移（视口量）与对照落痕
    /// 分带（0=回位/1=已滚），带变化时打 coord 对照。
    @State private var scrollOffset110: CGFloat = 0
    @State private var coordBand110 = 0
    /// (114) 第 1 条：锚点元素实帧（本面坐标系实测回传）。
    @State private var anchorFramesPage114: [String: CGRect] = [:]
    @FocusState private var focus110: DiaryField110?

    private enum DiaryField110: Hashable { case title, body }

    private static let grid: CGFloat = 32

    private var entryDate: Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: entry.dateKey) ?? Date()
    }

    private var prettyDate: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月d日"
        return f.string(from: entryDate)
    }

    private var weekday: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "EEEE"
        return f.string(from: entryDate)
    }

    /// 正文体 spec（字号/基线偏移逐款值，样板 BODY_FONTS）。
    private var bodySpec110: DiaryFontSpec110 {
        DiaryBodyFont102.spec(for: entry.fontName)
    }

    /// 行距补到 32 整格：spacing = 格高 − spec 字体行高。
    private var bodyLineSpacing110: CGFloat {
        let ui = UIFont(name: bodySpec110.psName, size: bodySpec110.size)
            ?? UIFont.systemFont(ofSize: bodySpec110.size)
        return Self.grid - ui.lineHeight
    }

    var body: some View {
        GeometryReader { pageGeo in
            ScrollView(.vertical, showsIndicators: false) {
                pageSheet110(pageGeo)
            }
            // 内容不超页时禁用滚动（与旧整页形态无差、贴纸
            // 拖动手势零干扰）；超页才成可滚长纸。
            .scrollDisabled(contentHeight110 <= pageGeo.size.height + 1)
            // (111) 打印格式对照（书页侧）：pageGeo 只在
            // 本闭包内，落痕在此打（出现＋宽度变化各一枚）。
            // (112) 贴纸三面对账（书页面）：同条目贴纸坐标
            // 与打印卡面逐值对照（见 logPlacements112）。
            .onAppear {
                logPageFmt111(width: pageGeo.size.width)
                DiaryPlacementCanvas99.logPlacements112(
                    surface: "page", entry: entry)
            }
            .onChange(of: pageGeo.size.width) { _, w in
                logPageFmt111(width: w)
            }
            // (110) DS 二轮 A2：滚动偏移读取坐标空间（页
            // 内容自报 minY 取负＝已滚距离）。
            .coordinateSpace(name: "diaryScroll110")
        }
        .onPreferenceChange(DiaryPageHeightKey110.self) { h in
            if abs(h - contentHeight110) > 0.5 {
                contentHeight110 = h
                Breadcrumbs.log("p110 diary page contenth=\(Int(h)) id=\(entry.id)")
            }
        }
        .onPreferenceChange(DiaryScrollOffsetKey110.self) { v in
            if abs(v - scrollOffset110) > 0.5 {
                scrollOffset110 = v
                DiaryPageScrollProbe110.shared.entryId = entry.id
                DiaryPageScrollProbe110.shared.offset = v
                // 对照落痕：滚动带变化（回位↔已滚）时各打
                // 一枚——同贴纸内容坐标回读必须不变。
                let band = v < 8 ? 0 : 1
                if band != coordBand110 {
                    coordBand110 = band
                    logCoord110()
                }
            }
        }
        // (110) 终口径复核①＋DS 二轮 A4 落痕：首枚贴纸
        // 的书页落点＋所属打印页片/片内偏移（与打印面
        // side=print 对照，同一 point() 换算、误差判据
        // ≤2pt 由真机日志对照）。
        .onAppear {
            if let p = entry.placements.first {
                let pt = DiaryPlacementCanvas99.point(fx: p.fx, fy: p.fy)
                Breadcrumbs.log("p110 diary printcoord side=book name=\(p.name) x=\(Int(pt.x)) y=\(Int(pt.y)) slice=\(DiaryPlacementCanvas99.sliceIndex(forContentY: pt.y)) inY=\(Int(DiaryPlacementCanvas99.sliceOffsetY(forContentY: pt.y)))")
            } else if let ph = entry.photos.first {
                let pt = DiaryPlacementCanvas99.point(fx: ph.fx, fy: ph.fy)
                Breadcrumbs.log("p110 diary printcoord side=book photo=\(ph.id) x=\(Int(pt.x)) y=\(Int(pt.y)) slice=\(DiaryPlacementCanvas99.sliceIndex(forContentY: pt.y)) inY=\(Int(DiaryPlacementCanvas99.sliceOffsetY(forContentY: pt.y)))")
            }
        }
    }

    /// (111) 打印格式对照落痕（书页侧）：字体/行距/正文宽
    /// 与打印面 p111 diary print 同名字段对账——字体与
    /// 行距须逐值相同，断行差只许来自 bodyw 差（书页正文宽
    /// ＝页宽−48，与页内 .padding(.horizontal, 24) 同账）。
    private func logPageFmt111(width: CGFloat) {
        let lh = (UIFont(name: bodySpec110.psName,
                         size: bodySpec110.size)
                  ?? UIFont.systemFont(ofSize: bodySpec110.size)).lineHeight
        Breadcrumbs.log("p111 diary pagefmt id=\(entry.id)"
            + " font=\(bodySpec110.id)"
            + " bodyw=\(Int(width - 48))"
            + " spacing=\(String(format: "%.2f", 32 - lh))"
            + " dy=\(Int(bodySpec110.dy))")
    }

    /// (110) DS 二轮 A2 落痕：贴纸内容坐标与当前滚动偏
    /// 移对照——滚动回位/已滚两带各打一枚，回读坐标由
    /// 存储 fx/fy 经同一 point() 重算，滚动不进换算、
    /// 两带数值必须一致（判据 ≤2pt）。
    private func logCoord110() {
        if let p = entry.placements.first {
            let pt = DiaryPlacementCanvas99.point(fx: p.fx, fy: p.fy)
            Breadcrumbs.log("p110 diary coord name=\(p.name) cx=\(Int(pt.x)) cy=\(Int(pt.y)) offset=\(Int(scrollOffset110)) readx=\(Int(pt.x)) ready=\(Int(pt.y))")
        } else if let ph = entry.photos.first {
            let pt = DiaryPlacementCanvas99.point(fx: ph.fx, fy: ph.fy)
            Breadcrumbs.log("p110 diary coord photo=\(ph.id) cx=\(Int(pt.x)) cy=\(Int(pt.y)) offset=\(Int(scrollOffset110)) readx=\(Int(pt.x)) ready=\(Int(pt.y))")
        }
    }

    /// 正文区最小高：页高减去本页固定件（日期/标题/歌曲
    /// 卡/标签/页脚/边距）的估值，短文也铺满整页。
    private func bodyMinHeight110(_ pageGeo: GeometryProxy) -> CGFloat {
        var chrome: CGFloat = 32 + 32 + 32 + 64
        if entry.songTitle != nil { chrome += 104 }
        if !entry.title.isEmpty || editing { chrome += 50 }
        if !entry.tags.isEmpty { chrome += 62 }
        return max(140, pageGeo.size.height - chrome)
    }

    /// 长文估高（编辑态 TextEditor 定高用）：按正文 spec
    /// 字号估每行字数（CJK 全角≈字号宽），逐段折行×32。
    private func estimatedBodyHeight110(text: String,
                                        pageWidth: CGFloat) -> CGFloat {
        let charsPerLine = max(8, Int((pageWidth - 48) / bodySpec110.size))
        var lines = 0
        for para in text.split(separator: "\n",
                               omittingEmptySubsequences: false) {
            lines += max(1, Int(ceil(Double(para.count)
                                     / Double(charsPerLine))))
        }
        // (110) 终口径复核②：编辑器已关自带滚动（整页
        // 单滚），估高须留一格余量防末行被框高裁掉。
        return CGFloat(max(1, lines)) * Self.grid + 16 + Self.grid
    }

    /// (114) 第 1 条：存量迁移——锚点帧到位后，把未迁移
    /// 落点按本面实帧就近吸附（anchorSuggestion114 单源
    /// 判定）写回条目；全迁完后恒空转（无 nil 项可写）。
    private func migrateAnchors114IfNeeded(frames: [String: CGRect]) {
        guard !frames.isEmpty else { return }
        var writes: [(Bool, String, String, Double, Double)] = []
        for p in entry.placements where p.anchor114 == nil {
            let pt = DiaryPlacementCanvas99.point(fx: p.fx, fy: p.fy)
            if let s = DiaryPlacementCanvas99.anchorSuggestion114(
                point: pt, frames: frames) {
                writes.append((false, p.name, s.anchor, s.dx, s.dy))
            }
        }
        for ph in entry.photos where ph.anchor114 == nil {
            let pt = DiaryPlacementCanvas99.point(fx: ph.fx, fy: ph.fy)
            if let s = DiaryPlacementCanvas99.anchorSuggestion114(
                point: pt, frames: frames) {
                writes.append((true, ph.id, s.anchor, s.dx, s.dy))
            }
        }
        guard !writes.isEmpty else { return }
        let list = writes
        mutate110 { e in
            for w in list {
                if w.0, let i = e.photos.firstIndex(
                    where: { $0.id == w.1 }) {
                    e.photos[i].anchor114 = w.2
                    e.photos[i].adx114 = w.3
                    e.photos[i].ady114 = w.4
                } else if !w.0, let i = e.placements.firstIndex(
                    where: { $0.name == w.1 }) {
                    e.placements[i].anchor114 = w.2
                    e.placements[i].adx114 = w.3
                    e.placements[i].ady114 = w.4
                }
            }
        }
        Breadcrumbs.log("p114 diary migrate surface=page"
            + " entry=\(entry.id) n=\(list.count)")
    }

    /// (110) 追加：长纸本体——页面不再写死一屏：内容实测
    /// 高超页高时整页成一张可竖滚的长纸（正文写几千字不
    /// 截断、格线随正文区生长跟随）；贴纸/照片场仍以页
    /// 宽场高契约（原点＝长纸顶部）定位，滚动不改坐标。
    private func pageSheet110(_ pageGeo: GeometryProxy) -> some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                // 日期行（样板 DiaryPage：宋体 15 半粗＋星
                // 期 13 ink-dim、右侧日期 12）。
                HStack(alignment: .center) {
                    Text(prettyDate)
                        .font(DiaryPaper99.song(15))
                        .fontWeight(.semibold)
                        .foregroundColor(DiaryPaper99.ink)
                    Text(weekday)
                        .font(DiaryPaper99.song(13))
                        .foregroundColor(DiaryPaper99.dim)
                    Spacer()
                    Text(entry.dateKey)
                        .font(DiaryPaper99.song(12))
                        .foregroundColor(DiaryPaper99.dim)
                }
                .frame(height: Self.grid)
                // (110) G #18：标题行——正文字号+3、粗体；
                // 编辑态就地变输入框；空标题读态不渲染。
                if editing {
                    TextField("标题", text: $draftTitle110)
                        .font(.custom(bodySpec110.psName,
                                      size: bodySpec110.size + 3))
                        .fontWeight(.bold)
                        .foregroundColor(DiaryPaper99.ink)
                        .focused($focus110, equals: .title)
                        .submitLabel(.next)
                        .onSubmit { focus110 = .body }
                        .padding(.top, 24)
                } else if !entry.title.isEmpty {
                    Text(entry.title)
                        .font(.custom(bodySpec110.psName,
                                      size: bodySpec110.size + 3))
                        .fontWeight(.bold)
                        .foregroundColor(DiaryPaper99.ink)
                        .padding(.top, 24)
                }
                if let title = entry.songTitle {
                    // 歌曲小卡（样板 SongCard）：封面 48、歌
                    // 名 15 半粗＋歌手 13 同行；(110) G #19
                    // 补歌词行（条目 lyric 非空时渲染）。
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 12) {
                            DiaryCoverView99(raw: entry.songArtwork, size: 48, radius: 12)
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(title)
                                    .font(DiaryPaper99.song(15))
                                    .fontWeight(.semibold)
                                    .foregroundColor(DiaryPaper99.ink)
                                    .lineLimit(1)
                                Text(entry.songArtist ?? "")
                                    .font(DiaryPaper99.song(13))
                                    .foregroundColor(DiaryPaper99.dim)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        if let lyric = entry.lyric, !lyric.isEmpty {
                            Text(lyric)
                                .font(DiaryPaper99.song(12))
                                .foregroundColor(DiaryPaper99.dim)
                                .lineLimit(1)
                                .padding(.leading, 60)
                        }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 16)
                        .fill(DiaryPaper99.ink.opacity(0.045)))
                    // (112) 三面版式统一：歌卡顶距与打印卡逐
                    // 值同式（title 空 24／非空 16）——旧式在
                    // 编辑态空标题时给 16、打印给 24，歌卡及
                    // 其下正文/贴纸相对位移 8pt（(111) 验收
                    // 第 5 条①三面错位的版式侧实差之一）。
                    .padding(.top, entry.title.isEmpty ? 24 : 16)
                    // (114) 第 1 条：歌卡实帧登记为锚点。
                    .diaryAnchor114("song")
                }
                // (110) DS 二轮 A8：「＋」追加卡（同页多卡，
                // 与主卡同式、无歌词行——追加歌无当时歌词
                // 上下文，不造假）。
                ForEach(entry.moreSongs, id: \.id) { extra in
                    HStack(spacing: 12) {
                        DiaryCoverView99(raw: extra.artwork, size: 48, radius: 12)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(extra.title)
                                .font(DiaryPaper99.song(15))
                                .fontWeight(.semibold)
                                .foregroundColor(DiaryPaper99.ink)
                                .lineLimit(1)
                            Text(extra.artist)
                                .font(DiaryPaper99.song(13))
                                .foregroundColor(DiaryPaper99.dim)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 16)
                        .fill(DiaryPaper99.ink.opacity(0.045)))
                    .padding(.top, 16)
                }
                ZStack(alignment: .topLeading) {
                    DiaryRuledLines104()
                    if editing {
                        // 就地编辑：正文原位变 TextEditor，
                        // 字体/行距/基线偏移与读态逐值同。
                        // (110) 追加：编辑器定高随草稿估高生长
                        // （长文边写边长，外层长纸随之可滚）。
                        TextEditor(text: $draftText110)
                            .font(DiaryBodyFont102.bodyFont(name: entry.fontName))
                            .foregroundColor(DiaryPaper99.ink)
                            .lineSpacing(bodyLineSpacing110)
                            .scrollContentBackground(.hidden)
                            // (110) 终口径复核②：正文不许在
                            // 内嵌框里独滚——关掉 TextEditor
                            // 自带滚动，高度随内容生长、由外
                            // 层整页 ScrollView 带着整张纸滚
                            // （日期/歌曲卡/贴纸同纸同滚）。
                            .scrollDisabled(true)
                            .focused($focus110, equals: .body)
                            .padding(.top, bodySpec110.dy - 2)
                            .padding(.horizontal, -5)
                            .frame(height: max(
                                bodyMinHeight110(pageGeo),
                                estimatedBodyHeight110(
                                    text: draftText110,
                                    pageWidth: pageGeo.size.width)))
                    } else {
                        Text(entry.text)
                            .font(DiaryBodyFont102.bodyFont(name: entry.fontName))
                            .foregroundColor(DiaryPaper99.ink)
                            .lineSpacing(bodyLineSpacing110)
                            .padding(.top, bodySpec110.dy - 2)
                            // (110) 终口径复核②：读态正文与
                            // 格线同宽全幅、左缘与格线起笔对
                            // 齐（无内框缩进错位）。
                            .frame(maxWidth: .infinity,
                                   alignment: .leading)
                    }
                }
                .padding(.top, Self.grid)
                // (110) 追加：正文区改 minHeight——读态 Text
                // 自然高可把本区（连同格线）撑长，短文由
                // bodyMinHeight110 铺满整页（旧 maxHeight
                // .infinity 写死一屏、长文截断即此）。
                .frame(maxWidth: .infinity,
                       minHeight: bodyMinHeight110(pageGeo),
                       alignment: .topLeading)
                // (114) 第 1 条：正文区实帧登记为锚点。
                .diaryAnchor114("body")
                if !entry.tags.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(entry.tags, id: \.self) { tag in
                            Text("#\(tag)")
                                .font(DiaryPaper99.song(13))
                                .foregroundColor(DiaryPaper99.tagBlue)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule()
                                    .fill(DiaryPaper99.tagBlue.opacity(0.10)))
                        }
                    }
                    .padding(.top, 32)
                }
                HStack(alignment: .bottom, spacing: 14) {
                    Button(action: onTrash) {
                        Text("移入回收站")
                            .font(DiaryPaper99.song(13))
                            .foregroundColor(DiaryPaper99.dim)
                    }
                    Spacer()
                    // (110) G #24：页内打印图标钮删除（打印
                    // 只在书根工具行，样板页内无此钮）。
                    Button(action: onSignature) {
                        signatureZone104
                    }
                    .accessibilityLabel("签名")
                }
                .padding(.top, 12)
            }
            .padding(.horizontal, 24)
            .padding(.top, 32)
            .padding(.bottom, 20)
            // (110) 追加：内容自然高回传（长纸滚动判定）；
            // DS 二轮 A2 追加滚动偏移回传（命名空间下内容
            // 顶 minY 取负＝视口已滚距离，仅对照不用算）。
            .background(GeometryReader { proxy in
                Color.clear
                    .preference(
                        key: DiaryPageHeightKey110.self,
                        value: proxy.size.height)
                    .preference(
                        key: DiaryScrollOffsetKey110.self,
                        value: -proxy.frame(in: .named("diaryScroll110")).minY)
            })
            // 贴纸/照片场：全页覆盖、场高契约坐标。样板口
            // 径读态即可直接拖（就地编辑的一部分），点选
            // 出手柄（✕/↻/⤢）；视频播放标可点原地播放。
            if !entry.placements.isEmpty || !entry.photos.isEmpty {
                DiaryPlacementCanvas99(
                    placements: entry.placements,
                    photos: entry.photos,
                    photoHitMode: .editable,
                    selectedPhotoId: selectedPhoto110,
                    fontName: entry.fontName,
                    onPhotoMove: { id, fx, fy in
                        mutate110 { e in
                            if let i = e.photos.firstIndex(where: { $0.id == id }) {
                                e.photos[i].fx = fx; e.photos[i].fy = fy
                            }
                        }
                    },
                    onPhotoSelect: { id in
                        selectedPhoto110 = id
                        selectedSticker110 = nil
                    },
                    onPhotoCaption: { id, caption in
                        mutate110 { e in
                            if let i = e.photos.firstIndex(where: { $0.id == id }) {
                                e.photos[i].caption = caption
                            }
                        }
                    },
                    onPhotoScale: { id, scale in
                        mutate110 { e in
                            if let i = e.photos.firstIndex(where: { $0.id == id }) {
                                e.photos[i].scale = min(3, max(0.35, scale))
                            }
                        }
                    },
                    onPhotoRotate: { id, rotation in
                        mutate110 { e in
                            if let i = e.photos.firstIndex(where: { $0.id == id }) {
                                e.photos[i].rotation = rotation
                            }
                        }
                    },
                    onPhotoDelete: { id in
                        mutate110 { e in
                            if let removed = e.photos.first(where: { $0.id == id }) {
                                DiaryPhotoMedia109.deleteAll(of: removed)
                            }
                            e.photos.removeAll { $0.id == id }
                        }
                        selectedPhoto110 = nil
                    },
                    editable: true,
                    selectedName: selectedSticker110,
                    onMove: { name, fx, fy in
                        mutate110 { e in
                            if let i = e.placements.firstIndex(where: { $0.name == name }) {
                                e.placements[i].fx = fx; e.placements[i].fy = fy
                            }
                        }
                    },
                    onSelect: { name in
                        selectedSticker110 = name
                        if name != nil { selectedPhoto110 = nil }
                    },
                    onScale: { name, scale in
                        mutate110 { e in
                            if let i = e.placements.firstIndex(where: { $0.name == name }) {
                                e.placements[i].scale = min(3, max(0.35, scale))
                            }
                        }
                    },
                    onRotate: { name, rotation in
                        mutate110 { e in
                            if let i = e.placements.firstIndex(where: { $0.name == name }) {
                                e.placements[i].rotation = rotation
                            }
                        }
                    },
                    onDelete: { name in
                        mutate110 { e in
                            e.placements.removeAll { $0.name == name }
                            e.stickerNames = e.placements.map(\.name)
                        }
                        selectedSticker110 = nil
                    },
                    // (110) DS 二轮 A2：滚动偏移只作对照项
                    // 传画布落痕（坐标换算不含此项）。
                    contentOffset: scrollOffset110,
                    // (114) 第 1 条：锚点实帧＋落点回锚＋
                    // 第 2 条落点落痕（仅就地编辑态开启——
                    // 独立编辑器自 (110) 起不再呈出，本面即
                    // 实际编辑面；读态不开免噪声）。
                    anchorFrames114: anchorFramesPage114,
                    onReanchor114: { kind, id, anchor, dx, dy in
                        mutate110 { e in
                            if kind == "sticker",
                               let i = e.placements.firstIndex(
                                   where: { $0.name == id }) {
                                e.placements[i].anchor114 = anchor
                                e.placements[i].adx114 = dx
                                e.placements[i].ady114 = dy
                            } else if kind == "photo",
                                      let i = e.photos.firstIndex(
                                          where: { $0.id == id }) {
                                e.photos[i].anchor114 = anchor
                                e.photos[i].adx114 = dx
                                e.photos[i].ady114 = dy
                            }
                        }
                    },
                    // (117) 手势跟手重做②：合并提交——捏
                    // 合的 scale＋rotation、拖动的落位＋
                    // 回锚各并作一次 mutate110（＝一次
                    // save＋一次 uplink gate），终态逐值
                    // 与旧两回调连发不变。
                    onTransform117: { kind, id, scale, rotation in
                        mutate110 { e in
                            if kind == "sticker",
                               let i = e.placements.firstIndex(
                                   where: { $0.name == id }) {
                                if let scale {
                                    e.placements[i].scale = min(3, max(0.35, scale))
                                }
                                if let rotation {
                                    e.placements[i].rotation = rotation
                                }
                            } else if kind == "photo",
                                      let i = e.photos.firstIndex(
                                          where: { $0.id == id }) {
                                if let scale {
                                    e.photos[i].scale = min(3, max(0.35, scale))
                                }
                                if let rotation {
                                    e.photos[i].rotation = rotation
                                }
                            }
                        }
                    },
                    onMoveReanchor117: { kind, id, fx, fy, anchor, dx, dy in
                        mutate110 { e in
                            if kind == "sticker",
                               let i = e.placements.firstIndex(
                                   where: { $0.name == id }) {
                                e.placements[i].fx = fx
                                e.placements[i].fy = fy
                                e.placements[i].anchor114 = anchor
                                e.placements[i].adx114 = dx
                                e.placements[i].ady114 = dy
                            } else if kind == "photo",
                                      let i = e.photos.firstIndex(
                                          where: { $0.id == id }) {
                                e.photos[i].fx = fx
                                e.photos[i].fy = fy
                                e.photos[i].anchor114 = anchor
                                e.photos[i].adx114 = dx
                                e.photos[i].ady114 = dy
                            }
                        }
                    },
                    touchTrace114: editing,
                    surface113: "page")
            }
        }
        .frame(width: pageGeo.size.width,
               height: max(pageGeo.size.height, contentHeight110),
               alignment: .topLeading)
        // (114) 第 1 条：锚点坐标系＋实帧回传（含存量迁移）。
        .coordinateSpace(name: "diaryAnchor114")
        .onPreferenceChange(DiaryAnchorFrameKey114.self) { frames in
            // (117) 等值守卫：与打印卡同型隐患——无守卫回传
            // 会在帧值亚像素漂移时反复失效 body；等值直接返回。
            if frames != anchorFramesPage114 {
                anchorFramesPage114 = frames
                migrateAnchors114IfNeeded(frames: frames)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if editing {
                // (110) E/#58：编辑中点页面空白处只收键盘，
                // 不退出编辑（点书写区由输入框自身聚焦）。
                focus110 = nil
                UIApplication.shared.sendAction(
                    #selector(UIResponder.resignFirstResponder),
                    to: nil, from: nil, for: nil)
            } else {
                onEnterEdit()
            }
        }
        .onAppear {
            if editing, !draftsLoaded110 { loadDrafts110() }
        }
        .onChange(of: editing) { _, isEditing in
            if isEditing {
                loadDrafts110()
            } else {
                commit110()
            }
        }
        // (111)：提交总线——完成/翻页在清标志前显式驱动
        // 本页提交（仅编辑中的页有草稿、其余页 commit 自
        // 守卫空转）。
        .onChange(of: commitBus111.token) { _ in
            if editing { commit110() }
        }
        .onDisappear {
            if editing { commit110() }
        }
    }

    private func loadDrafts110() {
        draftTitle110 = entry.title
        draftText110 = entry.text
        draftsLoaded110 = true
        focus110 = .body
        Breadcrumbs.log("p110 diary page edit fields=insitu id=\(entry.id)")
    }

    /// 草稿提交（(111) 重做）：基底取 store 现行条目（抽
    /// 屉刚改的字体/心情/标签都在 store 里），只覆盖标题/
    /// 正文草稿——旧制以页面 prop 为基底，prop 是翻页缓
    /// 存的旧快照时，提交会把抽屉改的格式整条回退（Miller
    /// (110)「点完成保存不了我改的格式」的结构因）；正文
    /// 不再 trim——首行缩进用的全角空格 U+3000 在
    /// .whitespacesAndNewlines 集内、尾部空行也是用户格
    /// 式，旧 trim 会把首尾格式吃掉（与 mutate110 的不
    /// trim 口径就此统一，标题仍 trim）。写后回读对账落
    /// p111 diary save（id＋字体 id＋字节数＋回读校验）。
    private func commit110() {
        guard draftsLoaded110 else { return }
        let base = DiaryStore99.shared.entries
            .first(where: { $0.id == entry.id }) ?? entry
        var updated = base
        updated.title = draftTitle110.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.text = draftText110
        if updated.title != base.title || updated.text != base.text {
            onUpdate(updated)
            let saved = DiaryStore99.shared.entries
                .first(where: { $0.id == entry.id })
            let wantBytes = updated.text.utf8.count
            let readBytes = saved?.text.utf8.count ?? -1
            let readFont = saved.map {
                DiaryBodyFont102.spec(for: $0.fontName).id
            } ?? "none"
            let match = (saved != nil && readBytes == wantBytes
                         && saved!.title == updated.title) ? 1 : 0
            Breadcrumbs.log("p111 diary save id=\(entry.id)"
                + " font=\(DiaryBodyFont102.spec(for: updated.fontName).id)"
                + " bytes=\(wantBytes) readbytes=\(readBytes)"
                + " readfont=\(readFont) match=\(match)")
        }
    }

    /// 画布类改动即时写穿（拖位/缩放/旋转/删除/题注）。
    private func mutate110(_ change: (inout DiaryEntry99) -> Void) {
        var updated = entry
        // 编辑中先并入未提交的标题/正文草稿，防覆盖。
        if editing, draftsLoaded110 {
            updated.title = draftTitle110
            updated.text = draftText110
        }
        change(&updated)
        onUpdate(updated)
    }

    @ViewBuilder
    private var signatureZone104: some View {
        if fontSig102.channel == "font", fontSig102.hasFontSignature {
            Text(fontSig102.text)
                .font(.custom(fontSig102.fontName, size: 22))
                .foregroundColor(DiaryPaper99.ink)
                // (110) G #50：字体签名倾角 −4°（样板定版）。
                .rotationEffect(.degrees(-4))
        } else if let image = sigStore.beautifiedImage {
            Image(uiImage: image)
                .resizable().scaledToFit().frame(height: 40)
        } else {
            Text("签名")
                .font(.custom("LXGWWenKai-Regular", size: 15))
                .foregroundColor(DiaryPaper99.dim)
                .padding(.bottom, 2)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(DiaryPaper99.dim.opacity(0.6))
                        .frame(height: 1)
                }
        }
    }
}

/// 32pt 格线（样板 paper-lines：横线每 32pt 一行，
/// 色 = --rule #ddd0b4）。
private struct DiaryRuledLines104: View {
    var body: some View {
        Canvas { context, size in
            var path = Path()
            var y: CGFloat = 32
            while y < size.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += 32
            }
            context.stroke(path,
                           with: .color(DiaryPaper99.rule),
                           lineWidth: 1)
        }
    }
}

// MARK: - (104) 草稿页（条目页语法）

/// 今日草稿作书的第一页：日期行＋「今日草稿」徽标＋今
/// 日歌曲清单＋草稿正文＋页内三钮（存进日记本＝直接确
/// 认、编辑并确认、丢弃）。数据与确认通路复用
/// DiaryStore99 既有口径（todayPlays/draftText/
/// confirmTodayDraft），只换呈现为页形态。
struct DiaryDraftPage104: View {
    @ObservedObject var store: DiaryStore99
    let onConfirmEdit: (String, DiarySong90?) -> Void
    let onDiscard: () -> Void

    private var prettyToday: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月d日"
        return f.string(from: Date())
    }

    private var weekdayToday: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "EEEE"
        return f.string(from: Date())
    }

    var body: some View {
        let plays = store.todayPlays()
        VStack(alignment: .leading, spacing: 0) {
            // (108) 日期行与草稿徽标照样板 DiaryPage：
            // 宋体 15 半粗＋星期 13 ink-dim；徽标宋体 12
            // accent、底 accent 10%、px-2.5 py-0.5。
            HStack(alignment: .center) {
                Text(prettyToday)
                    .font(DiaryPaper99.song(15))
                    .fontWeight(.semibold)
                    .foregroundColor(DiaryPaper99.ink)
                Text(weekdayToday)
                    .font(DiaryPaper99.song(13))
                    .foregroundColor(DiaryPaper99.dim)
                Spacer()
                Text("今日草稿")
                    .font(DiaryPaper99.song(12))
                    .foregroundColor(DiaryPaper99.accent)
                    .padding(.horizontal, 10).padding(.vertical, 2)
                    .background(Capsule()
                        .fill(DiaryPaper99.accent.opacity(0.10)))
            }
            .frame(height: 32)
            // (107) 第 8 项：听歌清单改纸面行——行间只以
            // 发丝线（rule）分隔、不再成卡；计数标行右，
            // 与条目页同为 24 页边距、32 格线语言。
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(plays.enumerated()), id: \.element.track.id) { idx, play in
                        HStack(spacing: 10) {
                            DiaryCoverView99(
                                raw: play.track.artworkURL?.absoluteString,
                                size: 40)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(play.track.title)
                                    .font(DiaryPaper99.song(14))
                                    .fontWeight(.semibold)
                                    .foregroundColor(DiaryPaper99.ink)
                                    .lineLimit(1)
                                Text(play.track.artist)
                                    .font(DiaryPaper99.song(12))
                                    .foregroundColor(DiaryPaper99.dim)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text("\(play.playsToday) 次")
                                .font(DiaryPaper99.song(12))
                                .foregroundColor(DiaryPaper99.dim)
                        }
                        .padding(.vertical, 8)
                        if idx < plays.count - 1 {
                            Rectangle()
                                .fill(DiaryPaper99.rule)
                                .frame(height: 1)
                        }
                    }
                    // 草稿正文落在格线纸面上（条目页同款
                    // 32pt 格线），不再是悬浮说明文字。
                    ZStack(alignment: .topLeading) {
                        DiaryRuledLines104()
                        Text(store.draftText(plays: plays))
                            .font(DiaryPaper99.song(13))
                            .foregroundColor(DiaryPaper99.ink.opacity(0.85))
                            .lineSpacing(32 - (UIFont(name: "Songti SC", size: 13)
                                               ?? UIFont.systemFont(ofSize: 13)).lineHeight)
                            .padding(.top, 5)
                    }
                    .frame(minHeight: 96, alignment: .topLeading)
                    .padding(.top, 16)
                }
                .padding(.top, 12)
            }
            // (110) G #23：草稿页底行只剩两钮（样板定版：
            // 存进日记本/丢弃；「编辑并确认」删除——确认后
            // 由根视图翻页进新条目就地编辑，编辑在页上做）。
            HStack(spacing: 10) {
                Button("存进日记本") {
                    Breadcrumbs.log("p110 diary draft act=confirm")
                    let top = plays.first.map { DiarySong90(track: $0.track) }
                    onConfirmEdit(store.draftText(plays: plays), top)
                }
                .font(DiaryPaper99.song(14))
                .fontWeight(.semibold)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(Capsule().fill(DiaryPaper99.ink))
                .foregroundColor(DiaryPaper99.paper)
                Button("丢弃") {
                    Breadcrumbs.log("p107 diary draft act=discard")
                    onDiscard()
                }
                .font(DiaryPaper99.song(14))
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(Capsule().stroke(DiaryPaper99.rule, lineWidth: 1))
                .foregroundColor(DiaryPaper99.dim)
                Spacer()
            }
            .padding(.top, 12)
        }
        .padding(.horizontal, 24)
        .padding(.top, 32)
        .padding(.bottom, 20)
        .onAppear { Breadcrumbs.log("p108 diary face=draft skin=book") }
    }
}

// MARK: - 条目卡（时间轴/日历/歌曲页共用）

struct DiaryEntryCard99: View {
    let entry: DiaryEntry99
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let title = entry.songTitle {
                HStack(spacing: 8) {
                    DiaryCoverView99(raw: entry.songArtwork, size: 30)
                    Text("\(title)\(entry.songArtist.map { " · \($0)" } ?? "")")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(DiaryPaper99.accent).lineLimit(1)
                }
            }
            if !entry.text.isEmpty {
                Text(entry.text).font(.system(size: 14)).foregroundColor(DiaryPaper99.ink)
                    .lineLimit(4)
            }
            // (101) 第 5 项：落点画布回放（分数坐标同源）。
            if !entry.placements.isEmpty {
                // (110) G：卡面缩略不是契约渲染面——画布按
                // 场高契约渲染后整场纵向压进 74pt 条（与旧
                // fy×框高 的视觉等价，书页/打印/访客三面
                // 不受此缩略影响）。
                GeometryReader { geo in
                    let fieldH = DiaryPlacementCanvas99.fieldHeight(
                        forWidth: geo.size.width)
                    DiaryPlacementCanvas99(placements: entry.placements,
                                           surface113: "card")
                        .frame(width: geo.size.width, height: fieldH)
                        .scaleEffect(x: 1, y: 74 / max(fieldH, 1),
                                     anchor: .topLeading)
                }
                .frame(height: 74)
                .background(RoundedRectangle(cornerRadius: 8)
                    .fill(DiaryPaper99.paper.opacity(0.65)))
                .clipped()
            }
            HStack(spacing: 8) {
                if let mood = entry.mood {
                    Text(mood).font(.system(size: 11))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(DiaryPaper99.accent.opacity(0.16)))
                        .foregroundColor(DiaryPaper99.ink)
                }
                ForEach(entry.stickerNames.prefix(4), id: \.self) { name in
                    if let sticker = DiarySticker99.named(name), let image = sticker.image {
                        Image(uiImage: image).resizable().scaledToFit().frame(width: 26, height: 26)
                    }
                }
                Spacer()
                Text(Self.timeText(entry.createdAt)).font(.system(size: 11)).foregroundColor(DiaryPaper99.dim)
            }
        }
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 10).fill(DiaryPaper99.card))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.black.opacity(0.06), lineWidth: 1))
        .contentShape(Rectangle())
    }

    static func timeText(_ ts: TimeInterval) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M 月 d 日 HH:mm"
        return f.string(from: Date(timeIntervalSince1970: ts))
    }
}

// MARK: - (108) 深底行（时间轴/日历/歌曲聚合共用）

/// (108) 完全同步样板 Panels 行式（代 (107) 纸面行
/// DiaryPaperRow107）：行底白 6%、rounded-2xl(16)、
/// px-4 py-3、gap-3；日期宋体 14 定宽 56（w-14）、
/// 标题宋体 15、副行 12 淡字（♪ 歌名 · 歌手），文字
/// 全用面板令牌（--text/--dim）。心情 chip 只在时间
/// 轴出（样板 TimelinePanel 原样：accent 15% 底＋
/// accent 字、px-2 py-0.5、text-xs）。草稿标：时间
/// 轴样板为 --dim、日历列表样板为 accent，由
/// draftAccent 区分。
struct DiaryPanelRow108: View {
    let entry: DiaryEntry99
    var showsDate = true
    var showsMood = false
    var draftAccent = false

    private var dayLabel: String {
        let parts = entry.dateKey.split(separator: "-")
        guard parts.count == 3, let m = Int(parts[1]), let d = Int(parts[2])
        else { return entry.dateKey }
        return "\(m)月\(d)日"
    }

    /// 原生条目无 title 字段：标题取正文首行，无正文时
    /// 取歌名，再无则「无题」（样板 title→songTitle→
    /// 无题的回落序，不造假数据）。
    private var titleText: String {
        let firstLine = entry.text
            .split(separator: "\n", omittingEmptySubsequences: true)
            .first.map(String.init) ?? ""
        if !firstLine.isEmpty { return firstLine }
        return entry.songTitle ?? "无题"
    }

    private var subtitleText: String? {
        guard let title = entry.songTitle else { return nil }
        if title != titleText { return "♪ \(title) · \(entry.songArtist ?? "")" }
        let artist = entry.songArtist ?? ""
        return artist.isEmpty ? nil : artist
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if showsDate {
                Text(dayLabel)
                    .font(DiaryPaper99.song(14))
                    .foregroundColor(DiaryPaper99.panelText)
                    .frame(width: 56, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(titleText)
                    .font(DiaryPaper99.song(15))
                    .foregroundColor(DiaryPaper99.panelText)
                    .lineLimit(1)
                if let subtitleText {
                    Text(subtitleText)
                        .font(.system(size: 12))
                        .foregroundColor(DiaryPaper99.panelDim)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if showsMood, let mood = entry.mood {
                Text(mood)
                    .font(.system(size: 12))
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Capsule().fill(DiaryPaper99.accent.opacity(0.15)))
                    .foregroundColor(DiaryPaper99.accent)
            }
            if entry.fromDraft {
                Text("草稿")
                    .font(.system(size: 12))
                    .foregroundColor(draftAccent
                        ? DiaryPaper99.accent : DiaryPaper99.panelDim)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 16)
            .fill(DiaryPaper99.panelRow))
        .contentShape(Rectangle())
    }
}

// MARK: - 页 1：时间轴

/// (108) 时间轴照样板 TimelinePanel：深底壳内按月分组
/// （数据通路不动），月标宋体 14 tracking-widest
/// --dim、组间距 mb-6、行间 space-y-2、条目为深底行
/// （DiaryPanelRow108）；空态楷体 --dim 居中 py-16。
struct DiaryTimelinePage99: View {
    @ObservedObject var store: DiaryStore99
    let onSelect: (DiaryEntry99) -> Void

    private var monthGroups: [(month: String, items: [DiaryEntry99])] {
        var order: [String] = []
        var map: [String: [DiaryEntry99]] = [:]
        for group in store.entriesByDay() {
            let month = String(group.day.prefix(7))
            if map[month] == nil { order.append(month) }
            map[month, default: []].append(contentsOf: group.items)
        }
        return order.map { (month: $0, items: map[$0] ?? []) }
    }

    private func monthLabel(_ month: String) -> String {
        let parts = month.split(separator: "-")
        guard parts.count == 2, let m = Int(parts[1]) else { return month }
        return "\(parts[0]) 年 \(m) 月"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if store.entries.isEmpty {
                    Text("还没有日记。")
                        .font(DiaryPaper99.kai(16))
                        .foregroundColor(DiaryPaper99.panelDim)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 64)
                }
                let groups = monthGroups
                ForEach(Array(groups.enumerated()), id: \.element.month) { gi, group in
                    Text(monthLabel(group.month))
                        .font(DiaryPaper99.song(14))
                        .tracking(1.5)
                        .foregroundColor(DiaryPaper99.panelDim)
                        .padding(.top, gi == 0 ? 0 : 24)
                        .padding(.bottom, 8)
                    VStack(spacing: 8) {
                        ForEach(group.items, id: \.id) { entry in
                            DiaryPanelRow108(entry: entry, showsMood: true)
                                .onTapGesture { onSelect(entry) }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 20)
        }
        .onAppear { Breadcrumbs.log("p108 diary face=timeline skin=dark") }
    }
}

// MARK: - 页 2：日历

/// (108) 日历照样板 CalendarPanel（深底）：周日起始
/// （日一二三四五六、宋体 12 --dim）、月导航 40 圆钮
/// （bg-white/8）夹宋体 16 半粗月份题、有日记的日格
/// 整格纸底墨字（rounded-xl）＋字下 6pt 小点（正式
/// accent、草稿 --dim），无日记日格只留 --dim 60%
/// 数字；选中日格描 accent 边（原生选中态保留）。
/// 格下为选中日条目深底行（草稿标 accent，样板日历
/// 列表口径）＋往年今日（原生既有功能，数据通路不动）。
struct DiaryCalendarPage99: View {
    @ObservedObject var store: DiaryStore99
    let onSelect: (DiaryEntry99) -> Void
    @State private var monthOffset = 0
    @State private var selectedKey: String = DiaryStore99.dateKey(for: Date())

    var body: some View {
        let cal = Calendar.current
        let base = cal.date(byAdding: .month, value: monthOffset, to: Date()) ?? Date()
        let year = cal.component(.year, from: base)
        let month = cal.component(.month, from: base)
        let firstDay = cal.date(from: DateComponents(year: year, month: month, day: 1)) ?? base
        let daysInMonth = cal.range(of: .day, in: .month, for: firstDay)?.count ?? 30
        let leading = cal.component(.weekday, from: firstDay) - 1 // 周日起始（样板 getDay 口径）
        let pastYears = store.onThisDayPastYears()
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Button { monthOffset -= 1 } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(DiaryPaper99.panelBtn))
                            .foregroundColor(DiaryPaper99.panelText)
                    }
                    .accessibilityLabel("上个月")
                    Spacer()
                    Text("\(year) 年 \(month) 月")
                        .font(DiaryPaper99.song(16))
                        .fontWeight(.semibold)
                        .foregroundColor(DiaryPaper99.panelText)
                    Spacer()
                    Button { monthOffset += 1 } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(DiaryPaper99.panelBtn))
                            .foregroundColor(DiaryPaper99.panelText)
                    }
                    .accessibilityLabel("下个月")
                }
                .padding(.vertical, 8)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 4) {
                    ForEach(["日", "一", "二", "三", "四", "五", "六"], id: \.self) { w in
                        Text(w).font(DiaryPaper99.song(12))
                            .foregroundColor(DiaryPaper99.panelDim)
                            .padding(.vertical, 4)
                    }
                    ForEach(0..<leading, id: \.self) { _ in Color.clear }
                    ForEach(1...daysInMonth, id: \.self) { day in
                        let key = String(format: "%04d-%02d-%02d", year, month, day)
                        let dayEntry = store.entries(onDayKey: key).first
                        Button { selectedKey = key } label: {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(dayEntry != nil ? DiaryPaper99.paper
                                          : Color.clear)
                                // (110) G #57：选中日 accent 描
                                // 边删除（样板日历无此原生自创
                                // 强调；选中态只由下方条目列表
                                // 呈现）。
                                VStack(spacing: 2) {
                                    Text("\(day)")
                                        .font(DiaryPaper99.song(15))
                                        .fontWeight(dayEntry != nil ? .semibold : .regular)
                                        .foregroundColor(dayEntry != nil
                                            ? DiaryPaper99.ink
                                            : DiaryPaper99.panelDim.opacity(0.6))
                                    Circle()
                                        .fill(dayEntry == nil ? Color.clear
                                              : (dayEntry!.fromDraft
                                                 ? DiaryPaper99.panelDim
                                                 : DiaryPaper99.accent))
                                        .frame(width: 6, height: 6)
                                }
                            }
                            .aspectRatio(1, contentMode: .fit)
                        }
                        .buttonStyle(.plain)
                    }
                }
                let dayEntries = store.entries(onDayKey: selectedKey)
                Text(dayEntries.isEmpty ? "\(selectedKey) 没有日记" : "\(selectedKey) 的日记")
                    .font(DiaryPaper99.song(13))
                    .fontWeight(.semibold)
                    .foregroundColor(DiaryPaper99.panelDim)
                    .padding(.top, 24)
                    .padding(.bottom, 8)
                VStack(spacing: 8) {
                    ForEach(dayEntries, id: \.id) { entry in
                        DiaryPanelRow108(entry: entry, showsDate: false,
                                         draftAccent: true)
                            .onTapGesture { onSelect(entry) }
                    }
                }
                if monthOffset == 0, !pastYears.isEmpty {
                    Text("往年今日")
                        .font(DiaryPaper99.song(13))
                        .fontWeight(.semibold)
                        .foregroundColor(DiaryPaper99.panelDim)
                        .padding(.top, 24)
                        .padding(.bottom, 8)
                    VStack(spacing: 8) {
                        ForEach(pastYears, id: \.id) { entry in
                            DiaryPanelRow108(entry: entry, draftAccent: true)
                                .onTapGesture { onSelect(entry) }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 20)
        }
        .onAppear { Breadcrumbs.log("p108 diary face=calendar skin=dark") }
    }
}

// MARK: - 页 3：歌曲聚合

/// (108) 歌曲聚合：样板无此面，按任务书口径以样板
/// 令牌为同源参照落深底——段头＝深底行式歌曲头（行
/// 底白 6%、rounded-2xl、p-3；封面 48 rounded-xl、
/// 歌名宋体 15 半粗 --text、歌手 12 --dim），段内条
/// 目为深底行，行间 space-y-2。展开/收起逻辑不动。
struct DiarySongsPage99: View {
    @ObservedObject var store: DiaryStore99
    let onSelect: (DiaryEntry99) -> Void
    @State private var openSongId: String?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                let groups = store.entriesBySong()
                if groups.isEmpty {
                    Text("还没有挂着歌的日记。点歌曲上的「＋」即可把歌贴进今天的日记页。")
                        .font(DiaryPaper99.kai(16))
                        .foregroundColor(DiaryPaper99.panelDim)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 64)
                }
                ForEach(Array(groups.enumerated()), id: \.element.song.id) { gi, group in
                    Button {
                        openSongId = openSongId == group.song.id ? nil : group.song.id
                    } label: {
                        HStack(spacing: 12) {
                            DiaryCoverView99(raw: group.song.artwork, size: 48, radius: 12)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.song.title)
                                    .font(DiaryPaper99.song(15))
                                    .fontWeight(.semibold)
                                    .foregroundColor(DiaryPaper99.panelText).lineLimit(1)
                                Text(group.song.artist)
                                    .font(.system(size: 12))
                                    .foregroundColor(DiaryPaper99.panelDim).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Text("\(group.items.count) 篇")
                                .font(.system(size: 12))
                                .foregroundColor(DiaryPaper99.panelDim)
                            Image(systemName: openSongId == group.song.id ? "chevron.up" : "chevron.down")
                                .font(.system(size: 11)).foregroundColor(DiaryPaper99.panelDim)
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 16)
                            .fill(DiaryPaper99.panelRow))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if openSongId == group.song.id {
                        VStack(spacing: 8) {
                            ForEach(group.items, id: \.id) { entry in
                                DiaryPanelRow108(entry: entry)
                                    .onTapGesture { onSelect(entry) }
                            }
                        }
                        .padding(.leading, 12)
                        .padding(.top, 8)
                    }
                    if gi < groups.count - 1 {
                        Spacer().frame(height: 16)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 20)
        }
        .onAppear { Breadcrumbs.log("p108 diary face=songs skin=dark") }
    }
}

// MARK: - 页 4：回收站

/// (108) 回收站照样板 TrashPanel：深底行（白 6%、
/// rounded-2xl、px-4 py-3、行间 space-y-2）——日期
/// 宋体 15 --text＋标题宋体 15 --dim 同行、行右恢复
/// 钮为纸底墨字 pill（宋体 14、px-4 py-1.5）；彻底
/// 删除为原生既有功能，作安静的红色文字钮随行保留
/// （红色为破坏性语义、非 accent 用途）。空态楷体
/// --dim 居中 py-16。
struct DiaryTrashPage99: View {
    @ObservedObject var store: DiaryStore99
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if store.trashed.isEmpty {
                    Text("回收站是空的。")
                        .font(DiaryPaper99.kai(16))
                        .foregroundColor(DiaryPaper99.panelDim)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 64)
                }
                ForEach(store.trashed, id: \.id) { entry in
                    HStack(alignment: .center, spacing: 8) {
                        Text(trashDayLabel(entry.dateKey))
                            .font(DiaryPaper99.song(15))
                            .foregroundColor(DiaryPaper99.panelText)
                        Text(trashTitle(entry))
                            .font(DiaryPaper99.song(15))
                            .foregroundColor(DiaryPaper99.panelDim)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Button("彻底删除") { store.purgeEntry(id: entry.id) }
                            .font(.system(size: 13))
                            .foregroundColor(.red.opacity(0.85))
                        Button("恢复") { store.restoreEntry(id: entry.id) }
                            .font(DiaryPaper99.song(14))
                            .padding(.horizontal, 16).padding(.vertical, 6)
                            .background(Capsule().fill(DiaryPaper99.paper))
                            .foregroundColor(DiaryPaper99.ink)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 16)
                        .fill(DiaryPaper99.panelRow))
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 20)
        }
        .onAppear { Breadcrumbs.log("p108 diary face=trash skin=dark") }
    }

    private func trashDayLabel(_ dateKey: String) -> String {
        let parts = dateKey.split(separator: "-")
        guard parts.count == 3, let m = Int(parts[1]), let d = Int(parts[2])
        else { return dateKey }
        return "\(m)月\(d)日"
    }

    private func trashTitle(_ entry: DiaryEntry99) -> String {
        if let title = entry.songTitle { return title }
        let firstLine = entry.text
            .split(separator: "\n", omittingEmptySubsequences: true)
            .first.map(String.init) ?? ""
        return firstLine.isEmpty ? "无题" : firstLine
    }
}

// MARK: - 条目编辑器（(110) 起呈现路径退役，文件备查）
// (110) G：DiaryDetailView99（死代码、无调用点）已删；
// 独立编辑 sheet 自 (110) 起不再从书流程呈出（就地编辑
// 取代），DiaryEditorView99 保留备查与数据口径参照。

struct DiaryEditorView99: View {
    @ObservedObject var store: DiaryStore99
    let request: DiaryEditorRequest99
    @Environment(\.dismiss) private var dismiss
    @State private var text: String = ""
    @State private var mood: String?
    /// (101) 第 5 项：贴纸落点（自由画布手动拖放，系统不
    /// 自动摆放）；selectedSticker101 为当前选中贴纸名。
    @State private var placements: [DiaryStickerPlacement99] = []
    @State private var selectedSticker101: String?
    @State private var song: DiarySong90?
    /// (102) 第 2 项：正文字体（随条目持久化）与底部
    /// 工具栏抽屉（心情/字体/贴纸，点了才出、绝不自弹）。
    @State private var fontName: String?
    @State private var drawer102: DiaryEditorDrawer102?
    /// (109) 照片贴图落点与选中项（与贴纸落点同场编辑）。
    @State private var photos: [DiaryPhotoPlacement109] = []
    @State private var selectedPhotoId: String?
    /// (109) 条目标签与扫码开关（标签抽屉内编辑、随条目存）。
    @State private var tags: [String] = []
    @State private var scanAllowed = true
    /// (109) 相册选择器与本次会话新增照片（取消编辑时清
    /// 其媒体文件，防沙盒孤儿）。
    @State private var pickerPresented109 = false
    @State private var sessionPhotoIds109: [String] = []
    @State private var didSave109 = false

    /// (109) 标签池（样板 TAG_POOL 逐值）。
    private static let tagPool109 = ["夜晚", "单曲循环", "散步", "下雨", "工作", "周末"]
    /// (109) 照片落点轮换（样板 PHOTO_SLOTS：fx/fy/旋转度）。
    private static let photoSlots109: [(fx: Double, fy: Double, deg: Double)] = [
        (0.30, 0.34, -5), (0.66, 0.48, 4), (0.38, 0.64, -3),
        (0.70, 0.26, 6), (0.54, 0.56, -6),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let song {
                        // (108) 编辑页歌曲头照样板 SongCard：
                        // gap 12、p-3、rounded-2xl、纸面黑
                        // 4.5% 底、封面 48 rounded-xl、歌名
                        // 宋体 15 半粗＋歌手 13 ink-dim 同行。
                        HStack(spacing: 12) {
                            DiaryCoverView99(raw: song.artwork, size: 48, radius: 12)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(song.title).font(DiaryPaper99.song(15))
                                        .fontWeight(.semibold).lineLimit(1)
                                    Text(song.artist).font(DiaryPaper99.song(13))
                                        .foregroundColor(DiaryPaper99.dim).lineLimit(1)
                                }
                                Text("记于 \(DiaryEntryCard99.timeText(Date().timeIntervalSince1970))")
                                    .font(.system(size: 11)).foregroundColor(DiaryPaper99.dim)
                            }
                            Spacer()
                            Button("不挂歌") { self.song = nil }
                                .font(.system(size: 12)).foregroundColor(DiaryPaper99.dim)
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 16)
                            .fill(DiaryPaper99.ink.opacity(0.045)))
                    }
                    // (102) 第 2 项：贴纸直接在打字页上拖——
                    // 贴纸画布与 TextEditor 同框叠放、共用同一
                    // 页面相对坐标场（fx/fy 与书页/打印纸同
                    // 一套，所见即所印）；贴纸层只吃贴纸自身
                    // 的点按/拖动，空白处落到 TextEditor。
                    // 心情/字体/贴纸全部移入底部工具栏抽屉
                    // （见 safeAreaInset），绝不自弹遮挡正文。
                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $text)
                            .font(DiaryBodyFont102.font(name: fontName, size: 17))
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .onChange(of: text) { _, newValue in
                                if request.editing == nil { store.setEditorAutosave(newValue) }
                            }
                        DiaryPlacementCanvas99(
                            placements: placements,
                            photos: photos,
                            photoHitMode: .editable,
                            selectedPhotoId: selectedPhotoId,
                            fontName: fontName,
                            onPhotoMove: { id, fx, fy in
                                if let idx = photos.firstIndex(where: { $0.id == id }) {
                                    photos[idx].fx = fx
                                    photos[idx].fy = fy
                                }
                            },
                            onPhotoSelect: {
                                selectedPhotoId = $0
                                selectedSticker101 = nil
                            },
                            onPhotoCaption: { id, caption in
                                if let idx = photos.firstIndex(where: { $0.id == id }) {
                                    photos[idx].caption = caption
                                }
                            },
                            editable: true,
                            selectedName: selectedSticker101,
                            onMove: { name, fx, fy in
                                if let idx = placements.firstIndex(where: { $0.name == name }) {
                                    placements[idx].fx = fx
                                    placements[idx].fy = fy
                                }
                            },
                            onSelect: {
                                selectedSticker101 = $0
                                if $0 != nil { selectedPhotoId = nil }
                            },
                            surface113: "edit")
                    }
                    .frame(height: 265)
                    // (108) 写字区回归纸面本体：纸底＋--rule
                    // 描边（代旧卡面浮层）。
                    .background(RoundedRectangle(cornerRadius: 12).fill(DiaryPaper99.paper))
                    .overlay(RoundedRectangle(cornerRadius: 12)
                        .stroke(DiaryPaper99.rule, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    if let selected = selectedSticker101,
                       let idx = placements.firstIndex(where: { $0.name == selected }) {
                        HStack(spacing: 14) {
                            Button("缩小") {
                                placements[idx].scale = max(0.5, placements[idx].scale - 0.15)
                            }
                            Button("放大") {
                                placements[idx].scale = min(2.2, placements[idx].scale + 0.15)
                            }
                            Button("左转") { placements[idx].rotation -= .pi / 12 }
                            Button("右转") { placements[idx].rotation += .pi / 12 }
                            Spacer()
                            Button("删除", role: .destructive) {
                                placements.remove(at: idx)
                                selectedSticker101 = nil
                            }
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(DiaryPaper99.accent)
                    }
                    // (109) 照片贴图选中行：与贴纸行同式
                    // （缩放/旋转/删除）；题注在拍立得白边
                    // 内直接编辑（画布题注带）。
                    if let selected = selectedPhotoId,
                       let idx = photos.firstIndex(where: { $0.id == selected }) {
                        HStack(spacing: 14) {
                            Button("缩小") {
                                photos[idx].scale = max(0.35, photos[idx].scale - 0.15)
                            }
                            Button("放大") {
                                photos[idx].scale = min(3, photos[idx].scale + 0.15)
                            }
                            Button("左转") { photos[idx].rotation -= .pi / 12 }
                            Button("右转") { photos[idx].rotation += .pi / 12 }
                            Spacer()
                            Button("删除", role: .destructive) {
                                photos.remove(at: idx)
                                selectedPhotoId = nil
                            }
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(DiaryPaper99.accent)
                    }
                }
                .padding(18)
            }
            .background(DiaryPaper99.paper)
            .safeAreaInset(edge: .bottom) { editorToolbar102 }
            .sheet(item: $drawer102) { drawer in
                editorDrawer102(drawer)
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $pickerPresented109) {
                DiaryPhotoPicker109 { results in
                    importPhotos109(results)
                }
            }
            .onDisappear {
                // (109) 取消编辑（未保存）：清本次会话新增
                // 照片的媒体文件，防沙盒孤儿；已保存的由
                // save() 的差集清理负责。
                guard !didSave109 else { return }
                let added = photos.filter { sessionPhotoIds109.contains($0.id) }
                for photo in added { DiaryPhotoMedia109.deleteAll(of: photo) }
            }
            .navigationTitle(request.editing != nil ? "编辑日记" : "记一笔")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { save() }
                        .fontWeight(.semibold)
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                  && song == nil && placements.isEmpty
                                  && photos.isEmpty)
                }
            }
            .onAppear {
                song = request.song
                mood = request.editing?.mood
                fontName = request.editing?.fontName
                photos = request.editing?.photos ?? []
                tags = request.editing?.tags ?? []
                scanAllowed = request.editing?.scanAllowed ?? true
                if let existing = request.editing?.placements, !existing.isEmpty {
                    placements = existing
                } else if let names = request.editing?.stickerNames, !names.isEmpty {
                    placements = names.enumerated().map { index, name in
                        DiaryStickerPlacement99(
                            name: name, fx: 0.5,
                            fy: min(0.85, 0.3 + 0.18 * Double(index)),
                            scale: 1, rotation: 0)
                    }
                } else {
                    placements = []
                }
                text = request.prefillText
                // (109) 工具行直达：抽屉/相册在编辑器落定
                // 后呈出（与 sheet 呈现错开一拍，防同帧竞
                // 争）；autoPick 优先（照片钮语义即选图）。
                if request.autoPickPhotos {
                    Breadcrumbs.log("p109 photo pick open src=toolbar")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        pickerPresented109 = true
                    }
                } else if let drawer = request.initialDrawer {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        drawer102 = drawer
                    }
                }
            }
        }
    }

    /// (109) 相册导入落点：按 PHOTO_SLOTS 轮换错开、胶带
    /// 色按已有照片数轮换（样板 handlePhotoFiles 口径）。
    private func importPhotos109(_ results: [PHPickerResult]) {
        guard !results.isEmpty else { return }
        DiaryPhotoImport109.process(results) { imported in
            guard !imported.isEmpty else { return }
            let base = photos.count
            var added: [DiaryPhotoPlacement109] = []
            for (index, media) in imported.enumerated() {
                let slot = Self.photoSlots109[(base + index) % Self.photoSlots109.count]
                let photo = DiaryPhotoPlacement109(
                    id: UUID().uuidString,
                    mediaName: media.mediaName,
                    posterName: media.posterName,
                    isVideo: media.isVideo,
                    caption: "",
                    aspect: media.aspect,
                    tape: (base + index) % 4,
                    fx: slot.fx, fy: slot.fy, scale: 1,
                    rotation: slot.deg * .pi / 180)
                added.append(photo)
                sessionPhotoIds109.append(photo.id)
            }
            photos.append(contentsOf: added)
            selectedPhotoId = added.last?.id
            selectedSticker101 = nil
            Breadcrumbs.log("p109 photo add n=\(photos.count) added=\(added.count)"
                + " video=\(added.filter { $0.isVideo }.count)")
        }
    }

    private func save() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let names = placements.map(\.name)
        // (101) 第 5 项：落点自证——数量 + manual=1（全部
        // 由用户在画布上拖放产生）。
        Breadcrumbs.log("p101 diary sticker placed n=\(placements.count) manual=1")
        // (109) 照片贴图落盘自证（数量/视频数/题注数）。
        Breadcrumbs.log("p109 photo save n=\(photos.count)"
            + " video=\(photos.filter { $0.isVideo }.count)"
            + " cap=\(photos.filter { !$0.caption.isEmpty }.count)")
        didSave109 = true
        if var editing = request.editing {
            // (109) 被删照片的媒体文件随保存一并清（差集）。
            let kept = Set(photos.map(\.id))
            for removed in editing.photos where !kept.contains(removed.id) {
                DiaryPhotoMedia109.deleteAll(of: removed)
            }
            editing.text = trimmed
            editing.mood = mood
            editing.fontName = fontName
            editing.stickerNames = names
            editing.placements = placements
            editing.photos = photos
            editing.tags = tags
            editing.scanAllowed = scanAllowed
            if let song {
                editing.songId = song.id
                editing.songTitle = song.title
                editing.songArtist = song.artist
                editing.songArtwork = song.artwork
            }
            store.updateEntry(editing)
        } else {
            store.addEntry(text: trimmed, mood: mood, stickerNames: names,
                           placements: placements, song: song, fontName: fontName,
                           scanAllowed: scanAllowed, photos: photos, tags: tags)
            if request.isDraftConfirm { store.markDraftConfirmed() }
        }
        dismiss()
    }

    // MARK: (102) 底部工具栏与抽屉（心情/字体/贴纸）

    /// 底部工具栏：与贴纸钮并列的心情/字体按键，用户
    /// 自由点选才出抽屉；固定行不与正文互相挤压。
    /// (108) 照样板 App 底部工具行：深底（抽屉同族
    /// #2b2723）＋白 8% pill、宋体 14、--text 字。
    private var editorToolbar102: some View {
        // (109) 工具序照样板工具行：贴纸/照片/标签/心情/
        // 字体；钮数增至五颗，改横滑容器承接（不许溢出
        // 出屏、更不许挤压正文——(107) 工具行教训）。
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                toolbarButton102(title: "贴纸", symbol: "heart.circle") {
                    drawer102 = .stickers
                }
                toolbarButton102(title: "照片", symbol: "photo") {
                    Breadcrumbs.log("p109 photo pick open src=editor")
                    pickerPresented109 = true
                }
                toolbarButton102(title: tags.isEmpty ? "标签" : "标签 · \(tags.count)",
                                 symbol: "tag") {
                    drawer102 = .tags
                }
                toolbarButton102(title: mood ?? "心情", symbol: "face.smiling") {
                    drawer102 = .mood
                }
                toolbarButton102(title: "字体 · \(DiaryBodyFont102.displayName(fontName))",
                                 symbol: "textformat") {
                    drawer102 = .font
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
        }
        .background(DiaryPaper99.sheet)
        .overlay(Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1),
                 alignment: .top)
    }

    private func toolbarButton102(title: String, symbol: String,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 14))
                Text(title).font(DiaryPaper99.song(14)).lineLimit(1)
            }
            .foregroundColor(DiaryPaper99.panelText)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Capsule().fill(DiaryPaper99.panelBtn))
        }
    }

    @ViewBuilder
    private func editorDrawer102(_ drawer: DiaryEditorDrawer102) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch drawer {
                    case .mood:
                        // (108) 照样板 MoodDrawer：未选白 8%
                        // pill --text 字、选中 accent 底白字，
                        // 宋体 14、px-4 py-2.5。
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4),
                                  spacing: 8) {
                            ForEach(DiaryStore99.moods, id: \.self) { item in
                                Button(item) { mood = mood == item ? nil : item }
                                    .font(DiaryPaper99.song(14))
                                    .padding(.horizontal, 16).padding(.vertical, 10)
                                    .frame(maxWidth: .infinity)
                                    .background(Capsule().fill(mood == item
                                        ? DiaryPaper99.accent : DiaryPaper99.panelBtn))
                                    .foregroundColor(mood == item ? .white : DiaryPaper99.panelText)
                            }
                        }
                    case .font:
                        // (108) 照样板 FontDrawer：pill 式，
                        // 选中纸底墨字半粗、未选白 8% --text，
                        // 字号 15、各以自家字体预览。
                        VStack(spacing: 8) {
                            ForEach([nil] + DiaryBodyFont102.available.map { $0 as String? },
                                    id: \.self) { name in
                                Button {
                                    fontName = name
                                } label: {
                                    HStack {
                                        Text(DiaryBodyFont102.displayName(name))
                                            .font(DiaryBodyFont102.font(name: name, size: 15))
                                        Spacer()
                                        if fontName == name {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                    .foregroundColor(fontName == name
                                        ? DiaryPaper99.ink : DiaryPaper99.panelText)
                                    .padding(.horizontal, 16).padding(.vertical, 10)
                                    .background(Capsule()
                                        .fill(fontName == name
                                            ? DiaryPaper99.paper : DiaryPaper99.panelBtn))
                                }
                            }
                        }
                    case .tags:
                        // (109) 照样板 TagsDrawer：池内 pill
                        // 多选（选中纸底墨字半粗、未选白 8%
                        // --text，宋体 14、#前缀）；下方同
                        // 抽屉「允许扫码访问」开关（样板同
                        // 位，控制打印印码与访客页可见性）。
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3),
                                  spacing: 8) {
                            ForEach(Self.tagPool109, id: \.self) { tag in
                                let active = tags.contains(tag)
                                Button("#\(tag)") {
                                    if active {
                                        tags.removeAll { $0 == tag }
                                    } else {
                                        tags.append(tag)
                                    }
                                }
                                .font(DiaryPaper99.song(14))
                                .fontWeight(active ? .semibold : .regular)
                                .padding(.horizontal, 16).padding(.vertical, 10)
                                .frame(maxWidth: .infinity)
                                .background(Capsule().fill(active
                                    ? DiaryPaper99.paper : DiaryPaper99.panelBtn))
                                .foregroundColor(active
                                    ? DiaryPaper99.ink : DiaryPaper99.panelText)
                            }
                        }
                        Divider().overlay(Color.white.opacity(0.10))
                        Toggle(isOn: $scanAllowed) {
                            Text("允许扫码访问")
                                .font(DiaryPaper99.song(14))
                                .foregroundColor(DiaryPaper99.panelText)
                        }
                        .tint(DiaryPaper99.accent)
                    case .stickers:
                        Text("点选加入写字页，再直接在页上拖到想要的位置。")
                            .font(.system(size: 12)).foregroundColor(DiaryPaper99.panelDim)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6),
                                  spacing: 8) {
                            ForEach(DiarySticker99.all) { sticker in
                                Group {
                                    if sticker.isAnimatedDog102 {
                                        DiaryAPNGStickerView102(name: "dog-11")
                                    } else if let image = sticker.image {
                                        Image(uiImage: image).resizable().scaledToFit()
                                    } else {
                                        Color.clear
                                    }
                                }
                                .frame(height: 44)
                                .padding(4)
                                // (108) 照样板 StickerDrawer 格：
                                // rounded-2xl 白 6% 底。
                                .background(RoundedRectangle(cornerRadius: 16).fill(
                                    placements.contains { $0.name == sticker.relativeName }
                                        ? DiaryPaper99.accent.opacity(0.25) : DiaryPaper99.panelRow))
                                .onTapGesture { toggleSticker102(sticker) }
                            }
                        }
                    }
                }
                .padding(18)
            }
            // (108) 抽屉壳照样板 BottomSheet：底 #2b2723、
            // 顶圆角 24；深色文字口径由 colorScheme 钉死。
            .background(DiaryPaper99.sheet)
            .colorScheme(.dark)
            .navigationTitle(drawer.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { drawer102 = nil }
                }
            }
        }
    }

    private func toggleSticker102(_ sticker: DiarySticker99) {
        if placements.contains(where: { $0.name == sticker.relativeName }) {
            selectedSticker101 = sticker.relativeName
        } else {
            placements.append(DiaryStickerPlacement99(
                name: sticker.relativeName,
                fx: 0.5, fy: 0.5, scale: 1, rotation: 0))
            selectedSticker101 = sticker.relativeName
        }
        drawer102 = nil
    }
}

/// (102) 编辑器底部抽屉种类。（109) 加标签。
enum DiaryEditorDrawer102: Identifiable {
    case mood, font, stickers, tags
    var id: Int { hashValue }
    var title: String {
        switch self {
        case .mood: return "此刻心情"
        case .font: return "正文字体"
        case .stickers: return "贴纸"
        case .tags: return "标签"
        }
    }
}

// MARK: - 导出：打印机动画 → 分享卡

struct DiaryShareCard99: View {
    let entry: DiaryEntry99
    /// (110) G #35：签名显形进度（手写＝笔划回放、手写
    /// 体＝横扫遮罩），1 = 全显。静态出图传 1。
    var signatureFraction: Double = 1
    /// 卡宽（宿主显式给，场高契约与最小卡高由此算；
    /// 不用 GeometryReader 自测——ImageRenderer 下塌高）。
    var cardWidth: CGFloat = 330
    @ObservedObject private var sigStore = DiarySignature99.shared
    @ObservedObject private var fontSig102 = DiaryFontSignature102.shared
    /// (114) 第 1 条：打印面锚点实帧（本面实测回传；初值
    /// 由 onAppear 从跨实例缓存播种——保存图/PDF 的
    /// ImageRenderer 新实例靠缓存拿到预览面实测帧）。
    @State private var anchorFramesPrint114: [String: CGRect] = [:]
    /// (117) 4-3：页脚 QR 移出 body——init 只读缓存播种
    /// （不触发生成），未命中由卡 .task 后台生成后回填；
    /// body 只读本状态，不再在求值路径上同步跑 CI 渲染。
    @State private var qrImage117: UIImage?

    /// (116) A①：锚点帧改 init 播种——(114) 落痕全会话
    /// aframe 恒「-」的另一半成因：播种在 onAppear，而
    /// ImageRenderer 出图实例的首帧渲染可能先于 onAppear
    /// 播种完成，整图按场坐标回落（静态件在互动预览面
    /// 随锚移、打印图回落，相对构图即散）。init 时即从
    /// 跨实例缓存取帧作 @State 初值，首帧起解析同路；
    /// onAppear 的播种保留作兜底（冷缓存仍回落旧行为）。
    /// (117) 注：A① 播种保留，但卡高已摘除锚帧反馈项、
    /// 回传加等值守卫，首帧武装的回路不复存在。
    init(entry: DiaryEntry99, signatureFraction: Double = 1,
         cardWidth: CGFloat = 330) {
        self.entry = entry
        self.signatureFraction = signatureFraction
        self.cardWidth = cardWidth
        _anchorFramesPrint114 = State(initialValue:
            DiaryAnchorCache114.shared.frames(for: entry.id))
        // (117) 4-3：QR 缓存播种（命中即首帧带码——出图实
        // 例靠它拿到码；未命中留空，互动实例由 .task 补生成
        // 并暖缓存，后开的出图实例随之命中）。
        _qrImage117 = State(initialValue: entry.scanAllowed
            ? DiaryQRCode102.cachedImage(
                for: DiaryQRCode102.shortURL(for: entry.id),
                ink: diaryInkUIColor102)
            : nil)
    }

    /// (108) 打印纸日期（样板 PrintSheet 日期行同式）。
    private var prettyDate: String {
        let parts = entry.dateKey.split(separator: "-")
        guard parts.count == 3, let m = Int(parts[1]), let d = Int(parts[2])
        else { return entry.dateKey }
        return "\(m)月\(d)日"
    }

    private var weekday: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy-MM-dd"
        guard let date = f.date(from: entry.dateKey) else { return "" }
        f.dateFormat = "EEEE"
        return f.string(from: date)
    }

    private var bodySpec110: DiaryFontSpec110 {
        DiaryBodyFont102.spec(for: entry.fontName)
    }

    var body: some View {
        // (117) 探针③：卡 body 已达（body 有而 appear 无
        // ⇒ 卡在卡内布局/呈出，见诊断报告 4-4 判读表）。
        let _ = Breadcrumbs.logSync("p117 diary print body card anchors=\(anchorFramesPrint114.count)")
        return ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    // (110) G #39：打印卡版式＝书页版式逐值
                    // （页边距 24/32/20、日期 15/13/12、歌
                    // 曲卡整卡、标题行、正文 spec 字体）。
                    HStack(alignment: .center) {
                        Text(prettyDate)
                            .font(DiaryPaper99.song(15))
                            .fontWeight(.semibold)
                            .foregroundColor(DiaryPaper99.ink)
                        Text(weekday)
                            .font(DiaryPaper99.song(13))
                            .foregroundColor(DiaryPaper99.dim)
                        Spacer()
                        Text(entry.dateKey)
                            .font(DiaryPaper99.song(12))
                            .foregroundColor(DiaryPaper99.dim)
                    }
                    .frame(height: 32)
                    if !entry.title.isEmpty {
                        Text(entry.title)
                            .font(.custom(bodySpec110.psName,
                                          size: bodySpec110.size + 3))
                            .fontWeight(.bold)
                            .foregroundColor(DiaryPaper99.ink)
                            .padding(.top, 24)
                    }
                    if let title = entry.songTitle {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 12) {
                                DiaryCoverView99(raw: entry.songArtwork,
                                                 size: 48, radius: 12)
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(title)
                                        .font(DiaryPaper99.song(15))
                                        .fontWeight(.semibold)
                                        .foregroundColor(DiaryPaper99.ink)
                                        .lineLimit(1)
                                    Text(entry.songArtist ?? "")
                                        .font(DiaryPaper99.song(13))
                                        .foregroundColor(DiaryPaper99.dim)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            if let lyric = entry.lyric, !lyric.isEmpty {
                                Text(lyric)
                                    .font(DiaryPaper99.song(12))
                                    .foregroundColor(DiaryPaper99.dim)
                                    .lineLimit(1)
                                    .padding(.leading, 60)
                            }
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 16)
                            .fill(DiaryPaper99.ink.opacity(0.045)))
                        .padding(.top, entry.title.isEmpty ? 24 : 16)
                        // (114) 第 1 条：打印歌卡实帧登记。
                        .diaryAnchor114("song")
                    }
                    // (110) DS 二轮 A8：追加卡同印（与书页同式）。
                    ForEach(entry.moreSongs, id: \.id) { extra in
                        HStack(spacing: 12) {
                            DiaryCoverView99(raw: extra.artwork,
                                             size: 48, radius: 12)
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(extra.title)
                                    .font(DiaryPaper99.song(15))
                                    .fontWeight(.semibold)
                                    .foregroundColor(DiaryPaper99.ink)
                                    .lineLimit(1)
                                Text(extra.artist)
                                    .font(DiaryPaper99.song(13))
                                    .foregroundColor(DiaryPaper99.dim)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 16)
                            .fill(DiaryPaper99.ink.opacity(0.045)))
                        .padding(.top, 16)
                    }
                    if !entry.text.isEmpty {
                        // (112) 打印补格线（Miller (111) 验收
                        // 第 5 条⑥：打印没有横线）——打印＝页面
                        // 原样复现：与书页正文区同构（ZStack 内
                        // 格线在下、正文在上；格线距 32 单源、
                        // 首线在区顶 +32、正文基线 dy 同值），
                        // 印出的纸面与书页一样有横线。区高按书
                        // 页同式估算（每行约 16 字）取整格＋一
                        // 格余量，正文更长时随正文生长。
                        ZStack(alignment: .topLeading) {
                            DiaryRuledLines104()
                            Text(entry.text)
                                .font(DiaryBodyFont102.bodyFont(name: entry.fontName))
                                .foregroundColor(DiaryPaper99.ink)
                                .lineSpacing(32 - (UIFont(
                                    name: bodySpec110.psName,
                                    size: bodySpec110.size)
                                    ?? UIFont.systemFont(ofSize: bodySpec110.size)).lineHeight)
                                .padding(.top, bodySpec110.dy - 2)
                        }
                        .frame(minHeight: printBodyZoneHeight112,
                               alignment: .topLeading)
                        // (114) 第 1 条：打印正文区实帧登记。
                        .diaryAnchor114("body")
                        .padding(.top, 32)
                    }
                    if !entry.tags.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(entry.tags, id: \.self) { tag in
                                Text("#\(tag)")
                                    .font(DiaryPaper99.song(13))
                                    .foregroundColor(DiaryPaper99.tagBlue)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Capsule()
                                        .fill(DiaryPaper99.tagBlue.opacity(0.10)))
                            }
                        }
                        .padding(.top, 32)
                    }
                    // (111)：弹性垫高——签名行连同页脚整组被
                    // 推到卡底（printMinHeight110 已按最深贴
                    // 纸坐标留位），杜绝旧制签名行停在流中段、
                    // 被内容坐标场的拍立得压住（(110) 图证）。
                    Spacer()
                    HStack(alignment: .bottom, spacing: 8) {
                        // 情绪状态不印上纸（定版）：左只留时间。
                        // (113) 页脚三改令①：Nº 移到左下——
                        // 日期行正下方、左对齐与日期成列（覆
                        // 盖 (112) 右列成组排法）。
                        // (114) 第 3 条：左下改三层——日期 →
                        // 横线（细分隔线、左列宽）→ Nº；列高
                        // 恒等对账：旧 spacing 3 一档＝新
                        // spacing 1＋线 1＋spacing 1，签名行
                        // 总高不变、页脚 zone 136 不动。
                        VStack(alignment: .leading, spacing: 1) {
                            Text(DiaryEntryCard99.timeText(entry.createdAt)
                                 + (entry.fromDraft ? " · 今日草稿" : ""))
                                .font(DiaryPaper99.song(11))
                                .foregroundColor(DiaryPaper99.dim)
                            Rectangle()
                                .fill(DiaryPaper99.dim.opacity(0.35))
                                // (114) 第 3 条：线宽＝左列宽
                                // （日期行文本宽，Songti SC 11
                                // 实测字宽；不用弹性宽防线体
                                // 撑满整行）。
                                .frame(width: footerDateWidth114,
                                       height: 1)
                            Text(String(format: "Nº %04d",
                                        DiaryStore99.shared.serialNumber(
                                            for: entry.id)))
                                .font(DiaryPaper99.song(9))
                                .foregroundColor(DiaryPaper99.dim.opacity(0.7))
                        }
                        Spacer()
                        signatureZone110
                    }
                    // 纸面页脚（(111) 终版，Miller 2026-11-29
                    // 手绘草图＋18:25 审样片定稿，覆盖一切旧
                    // 版式）：签名在印章上方（上方签名行）→
                    // 右列印章二维码→印章正下方紧凑双行块
                    // （上行「来自 Virelai」在印章下方居中、
                    // 下行「扫码进入 · 所以你今天过的还好吗」
                    // 右对齐、右端与最底行网址右端同线、两
                    // 行紧行距合占约一格行、整块紧贴印章下
                    // 沿）→最底行左端 Nº 靠拢到头、右端访客
                    // 网址靠拢到头。页脚全区（签名行顶→最底
                    // 行）共 8 格行＝256pt（下方弹性区吸收）。
                    // (111) 第四节删除令同批执行：印章上方
                    // 「Virelai」署名旁的 App 图标与压在码上
                    // 沿的音符小签两个音乐图标全删（旧署名
                    // 行整行退役、音符 overlay 摘除）。
                    // 页脚区（Divider→最底行）定高 202：连同
                    // 上方签名行（≈46）与分隔距（10）合计
                    // ≈256＝8 格行（32×8），区内弹性垫吸收差额、
                    // 最底行恒贴区底。
                    // (112) 页脚改令（Miller (111) 验收第 5 条
                    // ②，覆盖 (111) 终版的最底行排法）：Nº 与
                    // 网址离太远——取消最底行两端对齐，Nº＋
                    // 网址移到二维码下方右列、紧随「扫码进入」
                    // 小字成组（同列右对齐）。其余元素不动：
                    // 签名在印章上方、印章、紧凑双行块（来自
                    // 在印章下方居中／扫码行右对齐）。页脚全
                    // 区（签名行 ≈46＋分隔 10＋本区 168）＝
                    // 224＝7 格行（(111) 为 8 格行）。
                    VStack(alignment: .leading, spacing: 0) {
                        Divider().overlay(DiaryPaper99.dim.opacity(0.35))
                        if entry.scanAllowed,
                           let qr = qrImage117 {
                            VStack(alignment: .trailing, spacing: 0) {
                                Image(uiImage: qr)
                                    .resizable().interpolation(.none)
                                    .frame(width: 64, height: 64)
                                    .padding(6)
                                    .background(DiaryPaper99.paper)
                                    .overlay(Rectangle()
                                        .stroke(DiaryPaper99.ink, lineWidth: 1.6))
                                    .padding(2.5)
                                    .overlay(Rectangle()
                                        .stroke(DiaryPaper99.ink.opacity(0.6),
                                                lineWidth: 0.8))
                                // 紧凑双行块：紧贴印章下沿（顶距 3）。
                                Text("来自 Virelai")
                                    .font(DiaryPaper99.song(9))
                                    .tracking(1.6)
                                    .foregroundColor(DiaryPaper99.dim)
                                    .frame(width: 81, alignment: .center)
                                    .padding(.top, 3)
                                Text("扫码进入 · 所以你今天过的还好吗")
                                    .font(DiaryPaper99.song(8.5))
                                    .foregroundColor(DiaryPaper99.dim)
                                    .frame(maxWidth: .infinity,
                                           alignment: .trailing)
                                    .padding(.top, 1)
                                // (113) 页脚三改令②：网址上移
                                // 到右列「扫码进入」行正下方
                                // （右列成组：码→来自 Virelai
                                // →扫码进入→网址，均右对齐）；
                                // Nº 已移左下日期列（见签名行）。
                                Text(DiaryQRCode102.shortLink(for: entry.id))
                                    .font(DiaryPaper99.song(8.5))
                                    .foregroundColor(DiaryPaper99.dim)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.5)
                                    .padding(.top, 1)
                            }
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .padding(.top, 8)
                        } else {
                            // 未开放扫码：无印章/网址，品牌行
                            // 保留右列；Nº 已移左下日期列。
                            VStack(alignment: .trailing, spacing: 0) {
                                Text("来自 Virelai")
                                    .font(DiaryPaper99.song(9))
                                    .tracking(1.6)
                                    .foregroundColor(DiaryPaper99.dim)
                            }
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .padding(.top, 8)
                        }
                    }
                    .frame(height: 136, alignment: .top)
                    .padding(.top, 10)
                }
                .padding(.horizontal, 24)
                .padding(.top, 32)
                .padding(.bottom, 20)
                // 贴纸/照片场：与书页同一 ZStack 顶原点、
                // 同一场高契约（#39 跨面一致）；(110) 删
                // 旧 (101) 兜底贴纸行（#61）。
                if !entry.placements.isEmpty || !entry.photos.isEmpty {
                    DiaryPlacementCanvas99(placements: entry.placements,
                                           photos: entry.photos,
                                           photoStatic: true,
                                           fontName: entry.fontName,
                                           animatedDog: false,
                                           // (114) 第 1 条：打印面
                                           // 按本面实测锚点帧落位。
                                           anchorFrames114: anchorFramesPrint114,
                                           surface113: "print")
                }
            }
            .frame(width: cardWidth)
            .frame(minHeight: Self.paperHeight110(for: entry),
                   alignment: .topLeading)
            .background(DiaryPaper99.paper)
            // (114) 第 1 条：锚点坐标系＋实帧回传（兼写跨
            // 实例缓存供 ImageRenderer 新实例播种）。
            .coordinateSpace(name: "diaryAnchor114")
            .onPreferenceChange(DiaryAnchorFrameKey114.self) { frames in
                // (117) 4-1：等值守卫断反馈环——旧制无条件回
                // 写 @State＋缓存，帧值亚像素漂移即令布局不
                // 收敛、首帧永不提交（(116) 打印冻死头号嫌疑）。
                if frames != anchorFramesPrint114 {
                    anchorFramesPrint114 = frames
                    DiaryAnchorCache114.shared.set(frames, for: entry.id)
                }
            }
            // (110) 终口径复核①＋DS 二轮 A4 落痕：首枚贴
            // 纸的打印落点＋所属页片/片内偏移（与书页
            // side=book 对照——同一 point() 内容坐标、
            // 打印不另设坐标，x/y/slice/inY 必须全同）。
            .task {
                // (117) 4-3：QR 缓存未命中时后台生成后回填
                // （生成走 DiaryQRCode102 自带缓存，出图实例
                // 随后 init 播种即命中）；版式尺寸恒定不跳。
                if qrImage117 == nil, entry.scanAllowed {
                    let url = DiaryQRCode102.shortURL(for: entry.id)
                    let ink = diaryInkUIColor102
                    qrImage117 = await Task.detached(priority: .utility) {
                        DiaryQRCode102.image(for: url, ink: ink)
                    }.value
                }
            }
            .onAppear {
                // (117) 探针④：appearance 已达（与探针/打印
                // 分开定责）；B② 探针已改打印落定后触发，
                // 不再自 onAppear 调用（见 DiaryShareView99）。
                Breadcrumbs.logSync("p117 diary print appear pre-probe")
                // (114) 第 1 条：锚点帧冷播种（ImageRenderer
                // 新实例先读跨实例缓存，实测回传随后覆盖）。
                if anchorFramesPrint114.isEmpty {
                    anchorFramesPrint114 =
                        DiaryAnchorCache114.shared.frames(for: entry.id)
                }
                if let p = entry.placements.first {
                    let pt = DiaryPlacementCanvas99.point(fx: p.fx, fy: p.fy)
                    Breadcrumbs.log("p110 diary printcoord side=print name=\(p.name) x=\(Int(pt.x)) y=\(Int(pt.y)) slice=\(DiaryPlacementCanvas99.sliceIndex(forContentY: pt.y)) inY=\(Int(DiaryPlacementCanvas99.sliceOffsetY(forContentY: pt.y)))")
                } else if let ph = entry.photos.first {
                    let pt = DiaryPlacementCanvas99.point(fx: ph.fx, fy: ph.fy)
                    Breadcrumbs.log("p110 diary printcoord side=print photo=\(ph.id) x=\(Int(pt.x)) y=\(Int(pt.y)) slice=\(DiaryPlacementCanvas99.sliceIndex(forContentY: pt.y)) inY=\(Int(DiaryPlacementCanvas99.sliceOffsetY(forContentY: pt.y)))")
                }
                // (111) 打印格式落痕（(110) 时代零落痕不可
                // 判）：与书页 p111 diary pagefmt 同名字段
                // 对账——字体/行距/dy 须逐值相同；bodyw 为
                // 卡宽−48（已知结构差，断行差只许源于此）。
                let lh = (UIFont(name: bodySpec110.psName,
                                 size: bodySpec110.size)
                          ?? UIFont.systemFont(ofSize: bodySpec110.size)).lineHeight
                Breadcrumbs.log("p111 diary print id=\(entry.id)"
                    + " font=\(bodySpec110.id)"
                    + " bodyw=\(Int(cardWidth - 48))"
                    + " spacing=\(String(format: "%.2f", 32 - lh))"
                    + " dy=\(Int(bodySpec110.dy))"
                    + " chars=\(entry.text.count)"
                    + " cardh=\(Int(Self.paperHeight110(for: entry)))")
                // (112) 贴纸三面对账（打印面）：全量逐枚，
                // 与书页 surface=page 逐值对照。
                DiaryPlacementCanvas99.logPlacements112(
                    surface: "print", entry: entry)
                // (113) 页脚三改令落痕：本卡即打印/保存图/
                // PDF 共用渲染（renderedCardImage102 同源），
                // 一处落痕三面同证。
                Breadcrumbs.log("p113 diary footer"
                    + " no=left-below-date url=right-below-scan"
                    + " rows=6 zone=136 scan=\(entry.scanAllowed ? 1 : 0)")
                // (114) 第 3 条：左下三层（日期→横线→Nº）。
                Breadcrumbs.log("p114 diary footer"
                    + " left=date,rule,no rulew=\(Int(footerDateWidth114))"
                    + " rows=6 zone=136")
                // (117) 探针④：onAppear 全段跑完（appear 有
                // 而 task 无 ⇒ .task 调度问题）。
                Breadcrumbs.logSync("p117 diary print appear post-probe")
            }
    }

    /// (114) 第 3 条：页脚左列宽＝日期行文本宽（Songti
    /// SC 11 字宽实测，与页脚横线同宽）。
    private var footerDateWidth114: CGFloat {
        let s = DiaryEntryCard99.timeText(entry.createdAt)
            + (entry.fromDraft ? " · 今日草稿" : "")
        let font = UIFont(name: "Songti SC", size: 11)
            ?? UIFont.systemFont(ofSize: 11)
        return ceil((s as NSString).size(
            withAttributes: [.font: font]).width)
    }

    /// (112) 打印正文区估高（格线区）：逐段按每行约 16
    /// 字折行（与宿主 cardHeight110 同估口径）×32，另加
    /// 一格余量——格线随区铺满、正文实高超出时 ZStack
    /// 随正文生长（minHeight 语义）。
    private var printBodyZoneHeight112: CGFloat {
        var lines = 0
        for para in entry.text.split(separator: "\n",
                                      omittingEmptySubsequences: false) {
            lines += max(1, Int(ceil(Double(para.count) / 16.0)))
        }
        return CGFloat(max(1, lines)) * 32 + 32
    }

    /// (110) DS 二轮 A4：打印卡最小高须容下最深内容坐
    /// 标（长纸底段贴纸）——卡高＝max(场高＋210, 最深
    /// 贴纸/照片内容 y＋110)，切片落点不被卡高截断。
    /// (111)：第二项改 maxY＋471——签名行与页脚整组被弹
    /// 性垫推到卡底后，签名行顶＝卡高−287（底距 20＋页
    /// 脚区 202＋分隔 10＋签名行 ≈55），须 ≥ 最深贴纸/
    /// 照片底边（maxY＋其高，拍立得/贴纸高上限取 176）
    /// ＋8 间隔 →卡高 ≥ maxY＋471。常见落点（fy ≤0.6、
    /// maxY ≤346）下本项（≤817）与场高项（786）同量级、
    /// 不显著拉长卡面；只有极深落点才延展。
    /// (112) 页脚改令后区高 202→168：签名行顶＝卡高−253
    /// （底距 20＋页脚区 168＋分隔 10＋签名行 ≈55），第
    /// 二项改 maxY＋437、场高项改场高＋176（同差 −34）。
    /// (113) 页脚三改令后区高 168→136（右列少一行、Nº
    /// 移左列日期下）：签名行顶＝卡高−221（底距 20＋页
    /// 脚区 136＋分隔 10＋签名行 ≈55），第二项改
    /// maxY＋405、场高项改场高＋144（同差 −32）；页脚
    /// 全区（签名行 ≈46＋分隔 10＋本区 136）＝192＝6 格行。
    /// (116) C⑤：纸面高单源——同条目在预览/打印运行
    /// 两实例落痕 cardh 988 vs 949（log-114 判读 §2⑤，
    /// 差 39pt），宿主 DiaryShareView99 又自带一套估算
    /// 高（cardHeight110：场高＋176＋行数×32＋…）驱动
    /// 行数/时序——三套口径并存，纸面几何随实例漂移、
    /// 贴纸相对纸面跳。本静态函数收为唯一口径：卡本
    /// 体 minHeight 与宿主行数机共用。（117) 旧「实例
    /// 侧再叠锚点解析实落点」已随 printMinHeight110 反
    /// 馈项摘除，本函数即卡高终值。
    static func paperHeight110(for entry: DiaryEntry99) -> CGFloat {
        let fieldH = DiaryPlacementCanvas99.fieldHeight(forWidth: 330)
        var maxY: CGFloat = 0
        for p in entry.placements {
            maxY = max(maxY, DiaryPlacementCanvas99.point(fx: p.fx, fy: p.fy).y)
        }
        for ph in entry.photos {
            maxY = max(maxY, DiaryPlacementCanvas99.point(fx: ph.fx, fy: ph.fy).y)
        }
        return max(fieldH + 144, maxY + 405)
    }

    // (117) 4-1：旧 printMinHeight110 的「锚帧实测回写卡
    // 高」反馈项整项摘除——它与 onPreferenceChange 无守
    // 卫回传构成布局反馈回路（布局→回传→@State→卡高→再
    // 布局），是 (116) 打印 sheet 首帧不收敛的头号嫌疑。
    // 卡高回归 paperHeight110 单源口径；深位贴纸截断问题
    // 回到 (116) 前行为，不在本 P0 扩围。

    /// 签名落款（双通道，显形进度由打印状态机驱动）：
    /// 字体通道 46pt、倾 −4°、横扫遮罩；手写通道笔划
    /// 回放（DiarySignatureRender101 fraction）。
    @ViewBuilder
    private var signatureZone110: some View {
        if fontSig102.channel == "font", fontSig102.hasFontSignature {
            Text(fontSig102.text)
                .font(.custom(fontSig102.fontName, size: 46))
                .foregroundColor(DiaryPaper99.ink)
                .rotationEffect(.degrees(-4))
                .mask(alignment: .leading) {
                    Rectangle()
                        .scaleEffect(x: max(0.001, signatureFraction),
                                     y: 1, anchor: .leading)
                }
        } else if sigStore.hasSignature {
            let width = min(170, 54 * CGFloat(sigStore.aspect))
            DiarySignatureRender101(strokes: sigStore.strokes,
                                    fraction: signatureFraction)
                .frame(width: width, height: width / CGFloat(sigStore.aspect))
        }
    }
}

/// (116) B②：打印正文区复刻（与 DiaryShareCard99 正文
/// ZStack 逐值同构：格线＋同 spec 字体/行距/dy 垫顶、
/// 同宽 282＝卡宽 330−48）——基线探针的渲染对象，与
/// 卡本体分开渲染以便逐行像素对账。
private struct DiaryPrintBaseZone116: View {
    let text: String
    let spec: DiaryFontSpec110
    let width: CGFloat
    let height: CGFloat
    let withText: Bool
    var body: some View {
        ZStack(alignment: .topLeading) {
            DiaryRuledLines104()
            if withText {
                Text(text)
                    .font(DiaryBodyFont102.bodyFont(name: spec.id))
                    .foregroundColor(DiaryPaper99.ink)
                    .lineSpacing(32 - (UIFont(
                        name: spec.psName, size: spec.size)
                        ?? UIFont.systemFont(ofSize: spec.size)).lineHeight)
                    .padding(.top, spec.dy - 2)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .background(DiaryPaper99.paper)
    }
}

/// (116) B②：打印字体基线像素探针——(114) 判读 §2②：
/// dy/spacing 两面落痕逐值相同、日志量不到渲染像素层
/// 的基线/格线差，本轮不预设修法、先补实测。做法：正
/// 文区复刻渲染两遍（带字/只格线，scale 2），只格线图
/// 定格线 y（整行非纸色），带字图按墨色阈值聚类文本
/// 行（剔除格线行邻域），逐行算「文本行底缘到其下最
/// 近格线」的距离 d（pt）：d≈字 descender 量级＝贴
/// 线，d 明显为正＝整行浮在格线上方（Miller 图 1 症
/// 状）。每条目＋字体只跑一次，落痕 p116 diary
/// printbase 供下轮定源。
enum DiaryPrintBaseProbe116 {
    private static var doneKeys = Set<String>()

    /// (117) 4-2：触发时机改由宿主在打印落定后调用（旧
    /// 制卡 onAppear＋0.6s，与呈出抢主线程）；本函数只
    /// 守卫＋起任务，渲染/扫描分工见 scan。
    static func run(entry: DiaryEntry99, cardWidth: CGFloat) {
        guard !entry.text.isEmpty else { return }
        let spec = DiaryBodyFont102.spec(for: entry.fontName)
        let key = entry.id + "|" + spec.id
        guard !doneKeys.contains(key) else { return }
        doneKeys.insert(key)
        let bodyW = cardWidth - 48
        var lineCount = 0
        for para in entry.text.split(separator: "\n",
                                      omittingEmptySubsequences: false) {
            lineCount += max(1, Int(ceil(Double(para.count) / 16.0)))
        }
        let zoneH = CGFloat(max(1, lineCount)) * 32 + 32
        Task { await scan(entry: entry, spec: spec,
                          bodyW: bodyW, zoneH: zoneH) }
    }

    /// (117) 4-2：拆两段——ImageRenderer 两次渲染保留
    /// @MainActor（隔离要求），渲染后把两图像素拷成
    /// [UInt8] 值数据，三遍逐像素扫描移入 detached 后台
    /// 任务（扫的是拷贝、无 UIKit 对象跨线程；行列隔行
    /// 采样 ×2，d 值口径不变），结果回主线程只打一行。
    /// 旧制整段 @MainActor 百万级逐点扫描是下一個必炸的
    /// 主线程长阻塞，本批拆掉。
    @MainActor
    private static func scan(entry: DiaryEntry99,
                             spec: DiaryFontSpec110,
                             bodyW: CGFloat, zoneH: CGFloat) async {
        let scale: CGFloat = 2
        let linesRenderer = ImageRenderer(content: DiaryPrintBaseZone116(
            text: entry.text, spec: spec, width: bodyW,
            height: zoneH, withText: false))
        linesRenderer.scale = scale
        let textRenderer = ImageRenderer(content: DiaryPrintBaseZone116(
            text: entry.text, spec: spec, width: bodyW,
            height: zoneH, withText: true))
        textRenderer.scale = scale
        guard let linesImg = linesRenderer.uiImage?.cgImage,
              let textImg = textRenderer.uiImage?.cgImage,
              let lraw = linesImg.dataProvider?.data,
              let traw = textImg.dataProvider?.data else {
            Breadcrumbs.log("p116 diary printbase skip=nodata"
                + " font=\(spec.id)")
            return
        }
        let w = textImg.width, h = textImg.height
        let lbpr = linesImg.bytesPerRow, tbpr = textImg.bytesPerRow
        // 像素拷贝（CFData → 值数组，脱离 CGImage 生命周期）。
        let lbytes = [UInt8](lraw as Data)
        let tbytes = [UInt8](traw as Data)
        let ui = UIFont(name: spec.psName, size: spec.size)
            ?? UIFont.systemFont(ofSize: spec.size)
        let desc = -ui.descender, asc = ui.ascender
        let out = await Task.detached(priority: .utility) {
            Self.scanPixels(lbytes: lbytes, tbytes: tbytes,
                            w: w, h: h, lbpr: lbpr, tbpr: tbpr,
                            scale: scale)
        }.value
        Breadcrumbs.log("p116 diary printbase font=\(spec.id)"
            + " bodyw=\(Int(bodyW)) ruled=\(out.ruled)"
            + " textlines=\(out.textlines)"
            + " d=\(out.deltas.map(String.init).joined(separator: ","))"
            + " desc=\(String(format: "%.1f", desc))"
            + " asc=\(String(format: "%.1f", asc))")
    }

    /// 纯像素扫描（无 UIKit 依赖，可在任意线程跑）：格线
    /// 行（只格线图整行 >80% 非纸色）聚类＋文本行墨色聚
    /// 类（剔格线 ±1.5pt 邻域）＋逐行 d。(117) 行列隔行
    /// 采样：y/x 均步 2px（scale 2 下＝1pt 步进），阈值按
    /// 采样数等比，聚类容差与 d 口径同旧制。
    nonisolated private static func scanPixels(
        lbytes: [UInt8], tbytes: [UInt8],
        w: Int, h: Int, lbpr: Int, tbpr: Int, scale: CGFloat
    ) -> (ruled: Int, textlines: Int, deltas: [Int]) {
        func lum(_ bytes: [UInt8], _ bpr: Int,
                 _ x: Int, _ y: Int) -> Double {
            let o = y * bpr + x * 4
            return (0.299 * Double(bytes[o]) + 0.587 * Double(bytes[o + 1])
                + 0.114 * Double(bytes[o + 2])) / 255.0
        }
        let step = 2
        let sampledW = w / step
        // 格线行：只格线图中整行 >80% 非纸色（纸 lum≈0.95）。
        var ruledPt: [Double] = []
        for y in stride(from: 0, to: h, by: step) {
            var nonPaper = 0
            for x in stride(from: 0, to: w, by: step)
            where lum(lbytes, lbpr, x, y) < 0.90 {
                nonPaper += 1
            }
            if nonPaper > Int(Double(sampledW) * 0.8) {
                ruledPt.append(Double(y) / Double(scale))
            }
        }
        // 格线聚类（1pt 线连通取首行）。
        var ruled: [Double] = []
        for y in ruledPt {
            if let last = ruled.last, y - last <= 1.5 { continue }
            ruled.append(y)
        }
        // 文本行：墨色（ink lum≈0.17，阈值 0.5）行聚类，
        // 剔除格线 ±1.5pt 邻域（线本身不算墨行）。
        var bottoms: [Double] = []
        var inCluster = false
        var clusterBottom = 0.0
        for y in stride(from: 0, to: h, by: step) {
            let yPt = Double(y) / Double(scale)
            if ruled.contains(where: { abs($0 - yPt) < 1.5 }) {
                if inCluster {
                    bottoms.append(clusterBottom)
                    inCluster = false
                }
                continue
            }
            var inkCount = 0
            for x in stride(from: 0, to: w, by: step)
            where lum(tbytes, tbpr, x, y) < 0.5 {
                inkCount += 1
            }
            if inkCount >= 2 {
                inCluster = true
                clusterBottom = yPt
            } else if inCluster {
                bottoms.append(clusterBottom)
                inCluster = false
            }
        }
        if inCluster { bottoms.append(clusterBottom) }
        // 逐行 d＝行底缘下方最近格线 − 行底缘。
        var deltas: [Int] = []
        for b in bottoms {
            if let line = ruled.first(where: { $0 >= b - 0.5 }) {
                deltas.append(Int((line - b).rounded()))
            }
        }
        return (ruled.count, bottoms.count, deltas)
    }
}

/// (116) C⑥：打印期 nowplaying 路由抑制门——(114) 真
/// 机落痕：打印未完（17:43:43，done 在 17:43:59）时
/// 经日记宿主发生一次 nowplaying.route 呈出，舞台/播
/// 放台顶到打印页上（判读 §2⑥部分证实）。打印页在场
/// 且未打完时本门置位，SceneDelegate.routeStep 咨询本
/// 门、置位即顺延呈出（不计 attempts、打印落定/离页
/// 后自清），路由本体规则（(31) 后台点入直达）不动。
final class DiaryPrintGate116 {
    static let shared = DiaryPrintGate116()
    var printActive = false
}

struct DiaryShareView99: View {
    let entry: DiaryEntry99
    @Environment(\.dismiss) private var dismiss
    /// (110) G #33：针式行扫状态机——printProgress110
    /// 全程进度（行机按估算行数推进，遮罩按实高比例换
    /// 算行带）、paperKick 回程纸顿、jitter 打印微震。
    @State private var printProgress110: Double = 0
    @State private var signatureFraction: Double = 0
    @State private var printDone = false
    @State private var printRun = 0
    /// (117) 4-3：卡片延迟一帧挂载——sheet 首帧只呈底色
    /// ＋机身＋同尺寸空白纸占位，.task 让出一帧后置真，
    /// 卡 body 成本挪到第二帧，appearance/打印 crumb 先落地。
    @State private var cardMounted117 = false
    /// (110) 追加（全 App 弹出菜单统一毛玻璃）：完成栏
    /// 「状态·心情」菜单开合——原走系统 SwiftUI Menu 实
    /// 心卡，改自绘毛玻璃下拉（moodDropdown110）。
    @State private var moodMenuOpen110 = false
    @State private var showActivity = false
    @State private var shareItems: [Any] = []
    @State private var paperOffset: CGSize = .zero
    @State private var paperTilt: Double = 0
    @State private var paperKick110: CGFloat = 0
    @State private var jitter110: CGFloat = 0
    @State private var paperZoomed110 = false
    @State private var startedSong110 = false
    /// (112) 打印页循环接管：进页时存主队列原播放模式、
    /// 打印期置 .repeatOne（该篇的歌循环不停），退页还原。
    @State private var priorPlayMode112: QueueManager.PlayMode?
    /// (113) §4.5 播歌隔离（落法 (a) 完整快照/还原）：日
    /// 记播歌（打印伴奏唯一入口 startEntrySong110）进场
    /// 只取一次主播放器全量快照——队列全量/当前下标/当
    /// 前曲/进度/playMode/播停态；退场完整还原（队列整
    /// 表回写＋seek 回进度＋按快照播停态收尾），打印期
    /// 的单曲循环只是快照 playMode 的临时覆盖。
    private struct PlaySnapshot113 {
        var queue: [FoliaTrack]
        var index: Int
        var trackId: String?
        var time: TimeInterval
        var playMode: QueueManager.PlayMode
        var wasPlaying: Bool
    }
    @State private var playSnapshot113: PlaySnapshot113?
    /// 本页是否真替换过主队列（同曲借播时不替换、退场
    /// 只还模式与播停态，不整表回写）。
    @State private var playisoTookOver113 = false
    @State private var playisoRestoreToken113 = 0
    /// (112) 保存成功提示（Miller (111) 验收第 5 条⑦：
    /// 保存到相册后无完成提示）——系统风 HUD、约 1.6 秒
    /// 自消。
    @State private var savedToast112 = false
    @ObservedObject private var engine = PlaybackEngine.shared

    /// 打印卡宽（屏上与出图同宽，#41）。
    private static let cardWidth110: CGFloat = 330

    /// (116) C⑤：行数机改读纸面高单源（DiaryShareCard99
    /// .paperHeight110）——旧制宿主自带估算（场高＋176
    /// ＋行数×32＋标题/歌卡加项）与卡本体 printMinHeight
    /// 两套口径并存，行数/时序与真实纸面脱钩（判读 §2
    /// ⑤）。改后 rows 恒由真实纸面高导出，落痕 cardh
    /// 与卡本体 p111 行同值可对账。
    private var cardHeight110: CGFloat {
        DiaryShareCard99.paperHeight110(for: entry)
    }

    private var rows110: Int {
        max(1, Int(ceil(cardHeight110 / 32)))
    }

    private var revealFraction110: CGFloat {
        CGFloat(printProgress110)
    }

    var body: some View {
        // (117) 探针③：宿主 body 已达（sheetbuild 有而本
        // 行无 ⇒ 卡在宿主 body 之前的呈出事务）。
        let _ = Breadcrumbs.logSync("p117 diary print body host")
        return ZStack {
            // (108) 打印覆层底 #17140f。
            Color(red: 0.090, green: 0.078, blue: 0.059)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                overlayHeader110
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        // 打印机机身＋出纸口（样板定版渐变）。
                        RoundedRectangle(cornerRadius: 14)
                            .fill(LinearGradient(
                                colors: [Color(red: 0.290, green: 0.259, blue: 0.220),
                                         Color(red: 0.200, green: 0.176, blue: 0.149)],
                                startPoint: .top, endPoint: .bottom))
                            .frame(width: 240, height: 64)
                            .overlay(
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(Color(red: 0.063, green: 0.051, blue: 0.039))
                                    .frame(width: 200, height: 6)
                                    .offset(y: 22))
                            .zIndex(2)
                        if cardMounted117 {
                            DiaryShareCard99(entry: entry,
                                             signatureFraction: signatureFraction,
                                             cardWidth: Self.cardWidth110)
                                .frame(width: Self.cardWidth110)
                                .overlay(DiaryDotMatrixOverlay102(
                                    fade: 1 - Double(revealFraction110)))
                                .mask(needleMask110)
                                .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
                                .offset(x: paperOffset.width + jitter110,
                                        y: paperOffset.height + paperKick110)
                                .rotationEffect(.degrees(paperTilt))
                                .scaleEffect(paperZoomed110 ? 1.14 : 1)
                                .animation(.spring(response: 0.42, dampingFraction: 0.82),
                                           value: paperZoomed110)
                                .gesture(printDone ? paperDrag110 : nil)
                                .onTapGesture {
                                    if printDone {
                                        paperZoomed110.toggle()
                                        // (116) B④：纸张点按放大同属
                                        // 完成态纸面手势面，一并落痕。
                                        Breadcrumbs.log("p116 diary paperzoom"
                                            + " on=\(paperZoomed110 ? 1 : 0)")
                                    }
                                }
                                .padding(.top, -6)
                        } else {
                            // (117) 4-3：首帧占位纸——与真卡同
                            // 尺寸同位姿（纸先进、内容随打印行
                            // 扫出现，与打印机仿真语义合拍）。
                            DiaryPaper99.paper
                                .frame(width: Self.cardWidth110,
                                       height: cardHeight110)
                                .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
                                .offset(x: paperOffset.width + jitter110,
                                        y: paperOffset.height + paperKick110)
                                .rotationEffect(.degrees(paperTilt))
                                .scaleEffect(paperZoomed110 ? 1.14 : 1)
                                .padding(.top, -6)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 18)
                }
                if printDone {
                    completionBar110
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    Text("正在打印这一页…")
                        .font(DiaryPaper99.song(15))
                        .foregroundColor(DiaryPaper99.panelText)
                        .padding(.vertical, 14)
                }
            }
            // (112) 保存完成提示 HUD（系统风：深色胶囊＋对
            // 勾，顶部滑入、1.6 秒自消；见 saveImage102）。
            if savedToast112 {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 15))
                    Text("已保存到相册")
                        .font(DiaryPaper99.song(14))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Capsule().fill(Color.black.opacity(0.72)))
                .frame(maxWidth: .infinity, maxHeight: .infinity,
                       alignment: .top)
                .padding(.top, 60)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .colorScheme(.dark)
        .task(id: printRun) {
            // (117) 探针⑤：.task 已启动（appear 有而本行无
            // ⇒ .task 调度问题；本行有而 rows 无 ⇒ 起手段）。
            Breadcrumbs.logSync("p117 diary print task start run=\(printRun)")
            // (117) 4-3：让出一帧再挂真卡（首帧占位纸先行）。
            if !cardMounted117 {
                await Task.yield()
                cardMounted117 = true
            }
            Breadcrumbs.log("p110 diary print run=\(printRun) rows=\(rows110)")
            await runPrint110()
        }
        .onAppear {
            // (110) H：打印开始前先上行（扫码开关开时；
            // KV 未通静默跳过，不挡打印）。
            if entry.scanAllowed { DiaryVisitorUpload110.upload(entry) }
        }
        .onDisappear {
            // (116) C⑥：离页清路由抑制门（打印中途关页同理）。
            DiaryPrintGate116.shared.printActive = false
            // (113) §4.5 播歌隔离还原（落法 (a)）：进场快照
            // 在位时退场完整还原——替换过队列的整表回写快
            // 照队列＋下标，装载落地后 seek 回快照进度、按
            // 快照播停态收尾（借 QueueManager.resume-
            // RestoredQueue 的落地轮询范式，令牌防旧轮询与
            // 新一轮进场打架）；同曲借播（未替换）只还模式
            // 与播停态。playMode 还原含在快照回写内（下方
            // (112) 还原行保留作同行对账、值同源）。
            if let snap = playSnapshot113 {
                if playisoTookOver113 {
                    QueueManager.shared.playMode = snap.playMode
                    QueueManager.shared.setQueue(
                        snap.queue, startingAt: snap.index,
                        source: "diary-playiso-restore")
                    playisoRestoreToken113 += 1
                    let token = playisoRestoreToken113
                    let targetId113 = snap.trackId
                        ?? (snap.queue.indices.contains(snap.index)
                            ? snap.queue[snap.index].id : nil)
                    var attempts = 0
                    func settleRestore113() {
                        attempts += 1
                        guard token == playisoRestoreToken113
                        else { return }
                        if snap.queue.isEmpty {
                            if engine.isPlaying { engine.pause() }
                            Breadcrumbs.log("p113 diary playiso phase=out"
                                + " restored=1 engineTrack=-"
                                + " queueCount=0 seek=0 playing=0")
                            return
                        }
                        if engine.currentTrack?.id == targetId113 {
                            engine.seek(to: snap.time)
                            if !snap.wasPlaying { engine.pause() }
                            Breadcrumbs.log("p113 diary playiso phase=out"
                                + " restored=1"
                                + " engineTrack=\(targetId113 ?? "-")"
                                + " queueCount=\(snap.queue.count)"
                                + " seek=\(Int(snap.time))"
                                + " playing=\(snap.wasPlaying ? 1 : 0)")
                            return
                        }
                        if attempts < 40 {
                            DispatchQueue.main.asyncAfter(
                                deadline: .now() + 0.25) {
                                settleRestore113()
                            }
                        } else {
                            Breadcrumbs.log("p113 diary playiso phase=out"
                                + " restored=0 reason=load-timeout"
                                + " engineTrack=\(engine.currentTrack?.id ?? "-")")
                        }
                    }
                    settleRestore113()
                } else {
                    // 同曲借播：队列未动，只收播停态（本页续
                    // 播而快照为暂停时停回）＋模式（下行）。
                    if startedSong110, !snap.wasPlaying,
                       engine.isPlaying { engine.pause() }
                    Breadcrumbs.log("p113 diary playiso phase=out"
                        + " restored=1 borrowed=1"
                        + " engineTrack=\(snap.trackId ?? "-")"
                        + " queueCount=\(snap.queue.count)")
                }
                playSnapshot113 = nil
                playisoTookOver113 = false
            } else if startedSong110, engine.isPlaying {
                // 无快照兜底（songId 为空等未起播路径）：沿
                // (110) 旧口径停本页起播的歌。
                engine.pause()
            }
            // (112) 循环接管还原：播放模式还给主队列（进页
            // 前就在播的用户歌曲不暂停、只还模式）。
            if let prior = priorPlayMode112 {
                QueueManager.shared.playMode = prior
                Breadcrumbs.log("p112 diary printloop off restore=\(prior.rawValue)"
                    + " stopped=\(startedSong110 ? 1 : 0)")
                priorPlayMode112 = nil
            }
        }
        .sheet(isPresented: $showActivity) {
            if !shareItems.isEmpty {
                DiaryActivityView99(items: shareItems)
            }
        }
    }

    /// (110) G #36：覆层头——状态宋体 15＋歌曲行＋两枚
    /// 40px white/10 圆钮（音乐开关/关闭），代旧系统导
    /// 航栏「导出」＋蓝色关闭。
    private var overlayHeader110: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(printDone ? "打印完成" : "正在打印…")
                    .font(DiaryPaper99.song(15))
                    .foregroundColor(DiaryPaper99.panelText)
                if let title = entry.songTitle {
                    HStack(spacing: 7) {
                        DiaryCoverView99(raw: entry.songArtwork, size: 22, radius: 6)
                        Text(title)
                            .font(DiaryPaper99.song(12))
                            .foregroundColor(DiaryPaper99.panelDim)
                            .lineLimit(1)
                    }
                }
            }
            Spacer()
            if entry.songId != nil {
                Button {
                    engine.togglePlayPause()
                } label: {
                    Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 14))
                        .foregroundColor(DiaryPaper99.panelText)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                }
                .accessibilityLabel(engine.isPlaying ? "暂停歌曲" : "播放歌曲")
            }
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(DiaryPaper99.panelText)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.white.opacity(0.10)))
            }
            .accessibilityLabel("关闭")
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    /// (110) G #37/#38：完成栏两行钉底——行一四钮一排
    /// 胶囊横字全显（分享 accent 实心/保存图片/保存
    /// PDF/完成 白 25% 描边，宋体 14，入场错峰升起）；
    /// 行二文字钮（状态·<心情> 可切换、再打印一份）。
    private var completionBar110: some View {
        VStack(spacing: 9) {
            HStack(spacing: 6) {
                completionCapsule110("分享", primary: true, delay: 0) {
                    shareImage102()
                }
                completionCapsule110("保存图片", primary: false, delay: 0.05) {
                    saveImage102()
                }
                completionCapsule110("保存 PDF", primary: false, delay: 0.10) {
                    sharePDF102()
                }
                completionCapsule110("完成", primary: false, delay: 0.15) {
                    dismiss()
                }
            }
            HStack(spacing: 18) {
                // (110) 追加：心情选择改自绘毛玻璃下拉（向
                // 上展开，面板见 moodDropdown110）；写盘通路
                // 不变（updateEntry），点行即收。再点本体收起。
                Button {
                    withAnimation(.spring(response: 0.32,
                                          dampingFraction: 0.85)) {
                        moodMenuOpen110.toggle()
                    }
                    if moodMenuOpen110 {
                        Breadcrumbs.log("p110 menu glass host=diary"
                            + " material=ultraThinMaterial"
                            + " tint=#F3EDE1 opaque=0")
                    }
                } label: {
                    Text("状态 · \(entry.mood ?? "未设置")")
                        .font(DiaryPaper99.song(13))
                        .foregroundColor(.white.opacity(0.75))
                }
                .buttonStyle(.plain)
                .overlay(alignment: .topLeading) {
                    if moodMenuOpen110 {
                        moodDropdown110
                            // 面板高＝内距 6×2＋行 44×7＝320，
                            // 底缘停在本体顶上方 8。
                            .offset(y: -328)
                            .transition(.opacity.combined(
                                with: .scale(scale: 0.95,
                                             anchor: .bottomLeading)))
                    }
                }
                Button {
                    printRun += 1
                } label: {
                    Text("再打印一份")
                        .font(DiaryPaper99.song(13))
                        .foregroundColor(.white.opacity(0.75))
                }
                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 14)
    }

    /// (110) 追加：心情毛玻璃下拉——ultraThinMaterial 打
    /// 底＋黑 0.25 半透色层（与本覆层深底同族、无实心
    /// 底），圆角 18＋描边 1pt 白 0.30 与全 App 弹出菜单
    /// 同语言；行高 44、文字走面板前景单源 panelText，
    /// 当前项白 0.13 高亮＋勾（panelText 色），不许系统蓝。
    /// 行集与旧 Menu 同：未设置＋DiaryStore99.moods 六档。
    private var moodDropdown110: some View {
        VStack(spacing: 0) {
            ForEach([nil as String?] + DiaryStore99.moods.map { $0 as String? },
                    id: \.self) { mood in
                Button {
                    var updated = entry
                    updated.mood = mood
                    DiaryStore99.shared.updateEntry(updated)
                    withAnimation(.spring(response: 0.32,
                                          dampingFraction: 0.85)) {
                        moodMenuOpen110 = false
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text(mood ?? "未设置")
                            .font(DiaryPaper99.song(14))
                            .foregroundColor(DiaryPaper99.panelText)
                        Spacer()
                        if entry.mood == mood {
                            Image(systemName: "checkmark")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(DiaryPaper99.panelText)
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(width: 150, height: 44)
                    .background(RoundedRectangle(cornerRadius: 12)
                        .fill(Color.white.opacity(
                            entry.mood == mood ? 0.13 : 0)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 18).fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 18)
                    .fill(Color.black.opacity(0.25))
            })
        .overlay(RoundedRectangle(cornerRadius: 18)
            .stroke(Color.white.opacity(0.30), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func completionCapsule110(_ title: String, primary: Bool,
                                      delay: Double,
                                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(DiaryPaper99.song(14))
                .fixedSize()
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Capsule().fill(primary
                    ? DiaryPaper99.accent : Color.clear))
                .overlay(Capsule().stroke(primary
                    ? Color.clear : Color.white.opacity(0.25), lineWidth: 1))
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .animation(.spring(response: 0.45, dampingFraction: 0.82)
            .delay(delay), value: printDone)
    }

    /// 针式遮罩：已印行全显＋当前行横扫带（点列 26 步
    /// 量化、smoothstep 在行时前 70% 走完）＋未印行全
    /// 隐。行带按卡实高比例换算（估算行数只驱动时序，
    /// 遮罩永不截断卡尾）。
    private var needleMask110: some View {
        GeometryReader { geo in
            let rows = Double(rows110)
            let rowFloat = printProgress110 * rows
            let solidRows = floor(rowFloat)
            let sweepRaw = rowFloat - solidRows
            let sweep = sweepRaw < 0.7
                ? { let u = sweepRaw / 0.7; return u * u * (3 - 2 * u) }()
                : 1.0
            let bandH = geo.size.height / CGFloat(rows)
            VStack(spacing: 0) {
                Rectangle()
                    .frame(height: bandH * CGFloat(solidRows))
                Rectangle()
                    .scaleEffect(x: max(0.001, floor(sweep * 26) / 26),
                                 y: 1, anchor: .leading)
                    .frame(height: bandH)
                Spacer(minLength: 0)
            }
        }
    }

    /// (110) G #40：完成纸拖动——倾斜 0.045×dx 钳 ±7°、
    /// 上滑 dy<−90 收进日记本（关页）、松手弹簧回位。
    /// (116) B④：完成态纸张手势落痕锁（一拖一行 start、
    /// 一行 end，不逐事件刷屏）——(114) 该面零探针、
    /// 「上滑划不动且会跳」无从分判（判读 §2④无证据）。
    @State private var paperDragTrace116 = false

    private var paperDrag110: some Gesture {
        DragGesture()
            .onChanged { value in
                if !paperDragTrace116 {
                    paperDragTrace116 = true
                    Breadcrumbs.log("p116 diary paperdrag phase=start"
                        + " at=\(Int(value.startLocation.x)),\(Int(value.startLocation.y))")
                }
                paperOffset = value.translation
                paperTilt = min(7, max(-7, Double(value.translation.width) * 0.045))
            }
            .onEnded { value in
                paperDragTrace116 = false
                Breadcrumbs.log("p116 diary paperdrag phase=end"
                    + " dx=\(Int(value.translation.width))"
                    + " dy=\(Int(value.translation.height))"
                    + " predDy=\(Int(value.predictedEndTranslation.height))"
                    + " act=\(value.translation.height < -90 ? "dismiss" : "springback")")
                if value.translation.height < -90 {
                    dismiss()
                } else {
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
                        paperOffset = .zero
                        paperTilt = 0
                    }
                }
            }
    }

    /// (110) G #33/#34/#35：针式打印状态机——逐行横扫
    /// （0.7 行时平滑步进）＋点列量化＋行末字车回程纸
    /// 顿 −3.5＋全程微震；全程播该篇的歌（从头播；(112)
    /// 改：完成不暂停、页面在场期间单曲循环、退页才停，
    /// 见 startEntrySong110/onDisappear）；行扫毕走签名
    /// 显形（手写回放/字体横扫 1.4s）后落定。行时 =
    /// clamp(15000/行数, 700, 1100)ms。
    @MainActor
    private func runPrint110() async {
        printProgress110 = 0
        signatureFraction = 0
        printDone = false
        paperOffset = .zero
        paperTilt = 0
        paperZoomed110 = false
        // (116) C⑥：打印期路由抑制门置位（落定/离页清，
        // 见 DiaryPrintGate116 与 onDisappear）。
        DiaryPrintGate116.shared.printActive = true
        // (117) 探针：打印门进入（同步落盘）。
        Breadcrumbs.logSync("p117 diary print gate on")
        startEntrySong110()
        let rows = rows110
        let rowMs = min(1100, max(700, 15000 / max(rows, 1)))
        // (116) C⑤：cardh 与卡本体 p111 行同源对账。
        Breadcrumbs.log("p110 diary print rows=\(rows) rowMs=\(rowMs)"
            + " cardh=\(Int(cardHeight110))")
        let jitterTask = Task { @MainActor in
            while !Task.isCancelled {
                jitter110 = CGFloat.random(in: -0.6...0.6)
                try? await Task.sleep(nanoseconds: 90_000_000)
            }
        }
        for row in 0..<rows {
            // 行内推进：12 步线性推进本行（横扫 smoothstep
            // 与 26 步量化在遮罩侧换算），步间即行时/12。
            let steps = 12
            for step in 1...steps {
                printProgress110 = (Double(row) + Double(step) / Double(steps))
                    / Double(rows)
                try? await Task.sleep(nanoseconds: UInt64(rowMs) * 1_000_000 / UInt64(steps))
                if Task.isCancelled {
                    jitterTask.cancel()
                    // (117) 探针：打印中途取消（同步落盘）。
                    Breadcrumbs.logSync("p117 diary print cancelled phase=rows")
                    return
                }
            }
            // 字车回程：纸顿 −3.5pt 后落回。
            withAnimation(.easeOut(duration: 0.09)) { paperKick110 = -3.5 }
            try? await Task.sleep(nanoseconds: 90_000_000)
            withAnimation(.easeIn(duration: 0.09)) { paperKick110 = 0 }
            if Task.isCancelled {
                jitterTask.cancel()
                Breadcrumbs.logSync("p117 diary print cancelled phase=kick")
                return
            }
        }
        printProgress110 = 1
        jitterTask.cancel()
        jitter110 = 0
        // 签名显形 1.4s（手写笔划回放/字体横扫同曲线）。
        let sigSteps = 14
        for step in 1...sigSteps {
            signatureFraction = Double(step) / Double(sigSteps)
            try? await Task.sleep(nanoseconds: 100_000_000)
            if Task.isCancelled {
                Breadcrumbs.logSync("p117 diary print cancelled phase=signature")
                return
            }
        }
        signatureFraction = 1
        // (112) 打印页歌曲循环（Miller (111) 验收第 5 条
        // ③）：打印完成不再暂停——只要人还在打印页，该篇
        // 的歌就循环放（.repeatOne 已在起播时接管），退出
        // 打印页才停（onDisappear 口径）。
        withAnimation(.spring(response: 0.46, dampingFraction: 0.8)) {
            printDone = true
        }
        // (116) C⑥：打印落定，路由抑制解除（此后路由呈
        // 出按 (31) 既有规则，不再受本门影响）。
        DiaryPrintGate116.shared.printActive = false
        Breadcrumbs.log("p110 diary print done")
        // (117) 探针：打印落定（同步落盘）。
        Breadcrumbs.logSync("p117 diary print settled")
        // (117) 4-2：B② 基线探针改打印落定后触发——诊断
        // 件永不与呈出/打印抢主线程（扫描已移后台，见
        // DiaryPrintBaseProbe116）。
        DiaryPrintBaseProbe116.run(entry: entry,
                                   cardWidth: Self.cardWidth110)
    }

    /// (110) G #34：打印起播该篇的歌——已是当前曲则续
    /// 播；否则按 id 前缀推来源组单曲队列从头播（样板
    /// 口径优先于旧「绝不切歌」自限，落痕可判）。
    private func startEntrySong110() {
        guard let songId = entry.songId else { return }
        // (113) §4.5：全量快照只取一次（再打印不覆盖）——
        // 退场据此完整还原主播放器，打印伴奏不再顶掉用
        // 户此前的歌曲与队列（(112) 只还 playMode 的实证
        // 缺口，log-112-analysis §五）。
        if playSnapshot113 == nil {
            let qm = QueueManager.shared
            playSnapshot113 = PlaySnapshot113(
                queue: qm.queue, index: qm.currentIndex,
                trackId: engine.currentTrack?.id,
                time: engine.currentTime,
                playMode: qm.playMode,
                wasPlaying: engine.isPlaying)
            Breadcrumbs.log("p113 diary playiso phase=in"
                + " engineTrack=\(engine.currentTrack?.id ?? "-")"
                + " queueCount=\(qm.queue.count)"
                + " queueSource=\(qm.sourcePlaylistId ?? "none")"
                + " idx=\(qm.currentIndex)"
                + " t=\(Int(engine.currentTime))"
                + " playing=\(engine.isPlaying ? 1 : 0)")
        }
        // (112) 循环接管：本页在场期间该篇的歌单曲循环——
        // 原模式只存一次（再打印一份不覆盖原值），退页在
        // onDisappear 还原。接管口径：打印页起播的歌退页
        // 停播；进页前用户已在播的同一首不暂停、只借模式。
        if priorPlayMode112 == nil {
            priorPlayMode112 = QueueManager.shared.playMode
            QueueManager.shared.playMode = .repeatOne
            Breadcrumbs.log("p112 diary printloop on prev=\(priorPlayMode112!.rawValue) id=\(songId)")
        }
        if engine.currentTrack?.id == songId {
            if !engine.isPlaying {
                engine.play()
                startedSong110 = true
                Breadcrumbs.log("p110 print song resume id=\(songId)")
            }
            return
        }
        let source: AudioSourceType
#if !STORE_EDITION
        if songId.hasPrefix("qq_") { source = .qq }
        else if songId.hasPrefix("kg_") { source = .kugou }
        else if songId.hasPrefix("local_") { source = .local }
        else { source = .netease }
#else
        source = .local
#endif
        let track = FoliaTrack(
            id: songId, sourceType: source,
            title: entry.songTitle ?? "", artist: entry.songArtist ?? "",
            album: "", duration: 0,
            artworkURL: entry.songArtwork.flatMap { URL(string: $0) })
        QueueManager.shared.setQueue([track], startingAt: 0,
                                     source: "diary-print")
        startedSong110 = true
        playisoTookOver113 = true
        Breadcrumbs.log("p110 print song play id=\(songId) src=\(source.rawValue)")
    }

    @MainActor
    private func renderedCardImage102() -> UIImage? {
        // (110) G #41：出图与屏上同宽同版（330）。
        let renderer = ImageRenderer(content: DiaryShareCard99(
            entry: entry, signatureFraction: 1,
            cardWidth: Self.cardWidth110).frame(width: Self.cardWidth110))
        renderer.scale = 3
        let image = renderer.uiImage
        // (113) saveimg 对账行（判读调整项，低优先）：
        // 渲染时点封面缓存命中态与出图成败同行——Diary-
        // CoverLoader99 首查同步缓存，preloadCovers112
        // 预热后此处应 ok=1；ok=0 而 saved=1 即灰占位
        // 复现证据（(112) 实测 preload 本身 ok=0 仍 saved）。
        if let raw = entry.songArtwork, !raw.isEmpty {
            let loader = NativeCoverLoader.shared
            let key = loader.proxiedURLString(raw, tier: 256)
            let cached = (key.flatMap { loader.cachedImage(for: $0) } != nil)
                || loader.cachedImageAnyTier(raw: raw,
                                             excludingTier: 256) != nil
            Breadcrumbs.log("p113 diary saveimg renderedCover"
                + " ok=\(cached ? 1 : 0)"
                + " rendered=\(image != nil ? 1 : 0)")
        }
        return image
    }

    /// (112) 渲染前封面预载（Miller (111) 验收第 5 条⑦
    /// 前半：保存图片歌卡封面灰占位）——歌卡封面在卡内走
    /// DiaryCoverView99 异步加载，同步快照时图常未落内
    /// 存缓存＝灰占位。三路出图（保存图/分享图/PDF）统
    /// 一先把主歌＋追加歌封面经 NativeCoverLoader 拉进
    /// 缓存（与 DiaryCoverView99 同一单例、同一 256 档）
    /// 再渲染；逐张落痕供日志复核。
    private func preloadCovers112() async {
        var urls: [String] = []
        if let u = entry.songArtwork, !u.isEmpty { urls.append(u) }
        for s in entry.moreSongs {
            if let u = s.artwork, !u.isEmpty { urls.append(u) }
        }
        if urls.isEmpty {
            Breadcrumbs.log("p112 diary saveimg cover none")
        }
        for u in urls {
            let img = await NativeCoverLoader.shared.image(for: u, tier: 256)
            Breadcrumbs.log("p112 diary saveimg cover ok=\(img != nil ? 1 : 0)")
        }
    }

    /// 分享：只一个入口，调起系统分享窗口（定版）；
    /// (110) G #42 携带短链文本作兜底项。
    /// (112)：渲染前先预载封面（见 preloadCovers112）。
    private func shareImage102() {
        if entry.scanAllowed { DiaryVisitorUpload110.upload(entry) }
        Task { @MainActor in
            await preloadCovers112()
            if let image = renderedCardImage102() {
                shareItems = [image, DiaryQRCode102.shortURL(for: entry.id)]
                showActivity = true
            }
        }
    }

    private func saveImage102() {
        if entry.scanAllowed { DiaryVisitorUpload110.upload(entry) }
        Task { @MainActor in
            await preloadCovers112()
            guard let image = renderedCardImage102() else { return }
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                guard status == .authorized || status == .limited else {
                    Breadcrumbs.log("p102 diary saveimg denied")
                    Breadcrumbs.log("p112 diary saveimg saved=0 reason=auth")
                    return
                }
                PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAsset(from: image)
                } completionHandler: { ok, _ in
                    Breadcrumbs.log("p102 diary saveimg ok=\(ok ? 1 : 0)")
                    Breadcrumbs.log("p112 diary saveimg saved=\(ok ? 1 : 0)")
                    guard ok else { return }
                    // (112) 保存完成提示（Miller (111) 验
                    // 收第 5 条⑦后半：保存后无完成提示）——
                    // HUD 弹「已保存到相册」、约 1.6 秒自消。
                    Task { @MainActor in
                        withAnimation(.spring(response: 0.35,
                                              dampingFraction: 0.85)) {
                            savedToast112 = true
                        }
                        try? await Task.sleep(nanoseconds: 1_600_000_000)
                        withAnimation(.easeOut(duration: 0.25)) {
                            savedToast112 = false
                        }
                    }
                }
            }
        }
    }

    private func sharePDF102() {
        Task { @MainActor in
            await preloadCovers112()
            guard let image = renderedCardImage102() else { return }
        let bounds = CGRect(origin: .zero, size: image.size)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("virelai-diary-\(entry.id.prefix(8)).pdf")
        do {
            try renderer.writePDF(to: url) { context in
                context.beginPage()
                image.draw(in: bounds)
            }
            shareItems = [url]
            showActivity = true
        } catch {
            Breadcrumbs.log("p102 diary pdf fail")
        }
        }
    }
}

/// 点阵罩：规则圆点阵，fade=1 时全显、随打印完成淡出。
struct DiaryDotMatrixOverlay102: View {
    let fade: CGFloat
    var body: some View {
        Canvas { context, size in
            let step: CGFloat = 5
            let radius: CGFloat = 0.85
            var y = step / 2
            while y < size.height {
                var x = step / 2
                while x < size.width {
                    let rect = CGRect(x: x - radius, y: y - radius,
                                      width: radius * 2, height: radius * 2)
                    context.fill(Path(ellipseIn: rect),
                                 with: .color(.black.opacity(0.4 * fade)))
                    x += step
                }
                y += step
            }
        }
        .allowsHitTesting(false)
    }
}

struct DiaryActivityView99: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - (101) 第 5 项：翻页卷曲 / 贴纸自由画布 / 签名美化与签名板

/// 真翻页近似：拖动量驱动整页绕纵轴 3D 旋转（锚点随方向
/// 落在书脊侧）+ perspective + 随动明暗渐变，呈纸页卷起
/// 感；松手由既有弹簧换页落定。
private struct DiaryPageCurl101: ViewModifier {
    let offset: CGFloat
    let width: CGFloat
    func body(content: Content) -> some View {
        let t = max(-1, min(1, offset / max(width, 1)))
        // (110) G #60：卷角加深到 38°＋透视加强，跟手卷
        // 页感向样板靠拢；单叶独立卷曲（样板为单页叶绕
        // 脊旋转）SwiftUI 无原生页卷原语，本实现仍为整
        // 幅绕脊近似——残余差距记 report-110 待真机裁。
        content
            .rotation3DEffect(
                .degrees(Double(-t * 38)),
                axis: (x: 0, y: 1, z: 0),
                anchor: t < 0 ? .leading : .trailing,
                perspective: 0.7)
            .offset(x: offset * 0.22)
            .overlay(
                LinearGradient(
                    colors: [.black.opacity(0.26 * abs(Double(t))), .clear,
                             .black.opacity(0.14 * abs(Double(t)))],
                    startPoint: .leading, endPoint: .trailing)
                    .allowsHitTesting(false))
    }
}

/// (109) 照片贴图在画布上的点按模式：none = 全不吃点按
/// （打印/详情/卡面）；badgeOnly = 阅读页（本体透传、只
/// 播放标可点）；editable = 编辑页（拖动/点选/题注全开）。
enum DiaryPhotoHitMode109 {
    case none, badgeOnly, editable
}

/// 贴纸自由画布：按条目落点（分数坐标）渲染；编辑态可拖
/// 动改落点、点选选中。落点只由用户手势产生与修改。
/// (109) 照片贴图同场渲染：与贴纸同一 fx/fy 分数坐标、
/// 同一宽归一口径（贴纸边 54、拍立得宽 168，均 ×scale
/// ×（场宽/354)）、同一拖动手势管线。
/// (114) 第 1 条：锚点元素实帧回传键——歌卡（"song"）/
/// 正文区（"body"）在宿主面命名坐标系 "diaryAnchor114"
/// 内的帧，由 diaryAnchor114 修饰符实测、宿主以
/// onPreferenceChange 收进状态后喂画布（打印面另经
/// DiaryAnchorCache114 跨实例传递，见 DiaryShareCard99）。
struct DiaryAnchorFrameKey114: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect],
                       nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    /// (114) 第 1 条：把本视图在 "diaryAnchor114" 坐标
    /// 系内的实帧登记为锚点 key 的帧。
    func diaryAnchor114(_ key: String) -> some View {
        background(GeometryReader { proxy in
            Color.clear.preference(
                key: DiaryAnchorFrameKey114.self,
                value: [key: proxy.frame(in: .named("diaryAnchor114"))])
        })
    }
}

/// (114) 第 1 条：打印锚点帧跨实例缓存——保存图/PDF 走
/// ImageRenderer 新建 DiaryShareCard99 实例（实测来不及
/// 回传），由同条目的互动打印预览实例先行实测写入、本
/// 缓存作新实例的初始帧（冷缓存回落场坐标＝旧行为）。
final class DiaryAnchorCache114 {
    static let shared = DiaryAnchorCache114()
    private var store: [String: [String: CGRect]] = [:]
    func frames(for entryId: String) -> [String: CGRect] {
        store[entryId] ?? [:]
    }
    func set(_ frames: [String: CGRect], for entryId: String) {
        if !frames.isEmpty { store[entryId] = frames }
    }
}

struct DiaryPlacementCanvas99: View {
    let placements: [DiaryStickerPlacement99]
    /// (109) 照片贴图落点（默认空，既有调用点零改动）。
    var photos: [DiaryPhotoPlacement109] = []
    var photoHitMode: DiaryPhotoHitMode109 = .none
    /// (109) 打印面口径：视频贴图只显封面帧＋播放标。
    var photoStatic: Bool = false
    var selectedPhotoId: String? = nil
    /// (109) 题注字体 = 条目正文字体名（nil = 默认）。
    var fontName: String? = nil
    var onPhotoMove: ((String, Double, Double) -> Void)? = nil
    var onPhotoSelect: ((String) -> Void)? = nil
    var onPhotoCaption: ((String, String) -> Void)? = nil
    /// (110) G #13：选中物手柄回调（⤢ 缩放/↻ 旋转/✕ 删
    /// 除）——贴纸与照片同构，宿主侧钳制并落盘。
    var onPhotoScale: ((String, Double) -> Void)? = nil
    var onPhotoRotate: ((String, Double) -> Void)? = nil
    var onPhotoDelete: ((String) -> Void)? = nil
    /// (102) 第 2 项：抱心狗动图开关——编辑页/书页 true
    /// （APNG 循环），打印纸面 false（定格帧，所见即所印）。
    var animatedDog: Bool = true
    var editable: Bool = false
    var selectedName: String? = nil
    var onMove: ((String, Double, Double) -> Void)? = nil
    var onSelect: ((String) -> Void)? = nil
    var onScale: ((String, Double) -> Void)? = nil
    var onRotate: ((String, Double) -> Void)? = nil
    var onDelete: ((String) -> Void)? = nil
    /// (110) DS 二轮 A2：宿主 ScrollView 的当前滚动偏移
    /// （视口量）——只进落痕对照、不进坐标换算：本画布
    /// 位于滚动内容之内，手势平移量本身即内容空间增量，
    /// contentOffset 在此结构下恒为对照项（见 drag 落痕
    /// p110 diary coord：同贴纸不同 offset 下内容坐标
    /// 回读不变，判据 ≤2pt 由真机日志对照）。
    var contentOffset: CGFloat = 0
    /// (114) 第 1 条：锚点元素实帧（画布坐标系，宿主以
    /// PreferenceKey 实测回传）——"song"＝歌卡帧、"body"
    /// ＝正文区帧。已迁移落点按「锚点帧左上＋(adx,ady)」
    /// 落位（resolvedPoint114），三面各按自己的实帧解
    /// 析、相对锚点偏移逐面同值（验收 ≤2pt）。
    var anchorFrames114: [String: CGRect] = [:]
    /// (114) 第 1 条：拖动落点后回锚回调（kind, id,
    /// anchor, dx, dy）——宿主据此写 anchor114/adx114/
    /// ady114 落盘；未接线的面（打印/卡面）不回锚。
    var onReanchor114: ((String, String, String, Double, Double) -> Void)? = nil
    /// (117) 手势跟手重做②：合并提交回调（可选，宿主
    /// 接线时优先）——捏合结束 scale＋rotation 一次提
    /// 交、拖动结束落位＋回锚一次提交，各只走一遍宿主
    /// 落盘（旧制两回调连发＝2×save＋2×uplink gate，
    /// log-117 判读 §2 的 commit 保存风暴）。参数：
    /// onTransform117＝(kind, id, scale?, rotation?)，
    /// 分量为 nil 表示该分量未变、不提交；onMoveRe-
    /// anchor117＝(kind, id, fx, fy, anchor, dx, dy)。
    /// 未接线的面走旧分开回调，行为逐值不变。
    var onTransform117: ((String, String, Double?, Double?) -> Void)? = nil
    var onMoveReanchor117: ((String, String, Double, Double,
                             String, Double, Double) -> Void)? = nil
    /// (114) 第 2 条：edit/page 编辑面全局落点落痕开关
    /// （宿主 editable 时传 true）：任何落在画布上的触
    /// 摸先记一行 p114 diary touch（落点＋命中物），与
    /// p113 diary gesture 的 via 行对照分判动态贴纸为
    /// 何收不到手势（落空/命中未触发/触发未提交）。
    var touchTrace114: Bool = false
    @State private var touchTraceLatch114 = false
    // (117) 手势跟手重做①：旧 dragStart101/photoDrag-
    // Start109/scaleStart110/rotateStart112 起手捕获已随
    // live 状态下沉到叶子视图（DiaryStickerItem117/
    // DiaryPhotoItem117）自持，画布不再持有手势期状态。
    /// (113) §四面名（渲染帧对账用）：edit/page/print/card，
    /// 由调用点传入；默认 unknown。
    var surface113: String = "unknown"
    // (117) 手势跟手重做①：旧 LivePinch113/livePinch113/
    // liveDrag116/liveScale116/liveRot116 页级 live 表已
    // 删除——live 状态下沉叶子视图自持（DiaryLivePinch117
    // 等），手势逐帧写入不再失效画布整页（log-117 判读
    // §2：页级 @State 字典每帧写＝整页 body 重算）。

    /// (110) G #9＋终口径复核①：场坐标契约——fx/fy 的
    /// 分母恒为样板基准场 354×576（STICKER_FIELD_W/H），
    /// 原点为页面左上顶边，**不随宿主面宽缩放**。旧式
    /// 「页宽×576/354」在书页（≈366 宽）与打印卡（330
    /// 宽）算出不同场高、且正文版式是绝对 pt 而非等比
    /// 缩放，同一 fy 在两面落点差 ≈8%——Miller 14:56
    /// 点名的打印贴纸移位即此。现书页/打印/访客共用
    /// 同一 `point(fx:fy:)` 绝对换算，落点逐 pt 一致。
    static let fieldRefWidth: CGFloat = 354
    static let fieldRefHeight: CGFloat = 576
    static func fieldHeight(forWidth w: CGFloat) -> CGFloat {
        fieldRefHeight
    }
    /// 唯一坐标换算（渲染与打印对照落痕共用此函数）。
    static func point(fx: Double, fy: Double) -> CGPoint {
        CGPoint(x: fx * Double(fieldRefWidth),
                y: fy * Double(fieldRefHeight))
    }
    /// (112) 贴纸坐标落痕（Miller (111) 验收第 5 条①：
    /// 贴纸编辑/书页/打印三面位置对不上）——契约渲染面
    /// （书页/打印卡）出现时逐枚落画布点坐标＋缩放/旋
    /// 转，下轮日志逐面对账：同条目同贴纸两面坐标必须
    /// 逐值相同（point 为绝对契约、与面宽无关）；若日志
    /// 同值而真机仍错位，断点即在各面布局原点（padding/
    /// 帧），按落痕继续收口。
    static func logPlacements112(surface: String, entry: DiaryEntry99) {
        for p in entry.placements {
            let pt = point(fx: p.fx, fy: p.fy)
            Breadcrumbs.log("p112 diary sticker surface=\(surface) kind=sticker"
                + " x=\(Int(pt.x)) y=\(Int(pt.y))"
                + " sc=\(String(format: "%.2f", p.scale))"
                + " rot=\(Int(p.rotation))")
        }
        for ph in entry.photos {
            let pt = point(fx: ph.fx, fy: ph.fy)
            Breadcrumbs.log("p112 diary sticker surface=\(surface) kind=photo"
                + " x=\(Int(pt.x)) y=\(Int(pt.y))"
                + " sc=\(String(format: "%.2f", ph.scale))"
                + " rot=\(Int(ph.rotation))")
        }
    }
    /// (113) §4.1 渲染帧对账（判读调整项：对账升级为每
    /// 面最终渲染帧）：契约点（p112）已证三面逐值相同，
    /// 错位疑在渲染原点层——本落痕记每面画布在全局坐标
    /// 的原点＋每枚贴纸/照片的最终渲染中心（原点＋契约
    /// 点），下轮日志按 rendered cx/cy 逐面分判。书页在
    /// 滚动容器内、原点随滚动变，offset 同行对照。
    func logRenderedFrames113(origin: CGPoint, size: CGSize) {
        for p in placements {
            let pt = Self.point(fx: p.fx, fy: p.fy)
            Breadcrumbs.log("p113 diary frame surface=\(surface113)"
                + " kind=sticker id=\(p.name)"
                + " cx=\(Int(origin.x + pt.x)) cy=\(Int(origin.y + pt.y))"
                + " ox=\(Int(origin.x)) oy=\(Int(origin.y))"
                + " w=\(Int(size.width)) h=\(Int(size.height))"
                + " offset=\(Int(contentOffset))")
        }
        for ph in photos {
            let pt = Self.point(fx: ph.fx, fy: ph.fy)
            Breadcrumbs.log("p113 diary frame surface=\(surface113)"
                + " kind=photo id=\(ph.id)"
                + " cx=\(Int(origin.x + pt.x)) cy=\(Int(origin.y + pt.y))"
                + " ox=\(Int(origin.x)) oy=\(Int(origin.y))"
                + " w=\(Int(size.width)) h=\(Int(size.height))"
                + " offset=\(Int(contentOffset))")
        }
    }
    /// (114) 第 1 条：锚点解析——已迁移落点按本面锚点
    /// 实帧落位；未迁移/锚点帧缺失回落场坐标 point()
    /// （存量行为不变，迁移由宿主在帧到位后补写）。
    func resolvedPoint114(fx: Double, fy: Double,
                          anchor: String?, adx: Double?,
                          ady: Double?) -> CGPoint {
        Self.resolvedPoint114(fx: fx, fy: fy, anchor: anchor,
                              adx: adx, ady: ady,
                              frames: anchorFrames114)
    }

    /// (117) 叶子视图共用：锚点解析静态版（实例版转调
    /// 于此，口径单源不变）。
    static func resolvedPoint114(fx: Double, fy: Double,
                                 anchor: String?, adx: Double?,
                                 ady: Double?,
                                 frames: [String: CGRect]) -> CGPoint {
        if let anchor, let dx = adx, let dy = ady,
           let f = frames[anchor] {
            return CGPoint(x: f.minX + CGFloat(dx),
                           y: f.minY + CGFloat(dy))
        }
        return point(fx: fx, fy: fy)
    }

    /// (114) 第 1 条：落点就近吸附——点落在歌卡帧（含
    /// 12pt 扩张）内取 song，其余取 body（相对正文区
    /// 帧左上，正文是页面流式内容的主锚）；两帧皆缺失
    /// 返回 nil（不回锚、保留场坐标）。迁移与拖动落点
    /// 共用本判定，口径单源。
    static func anchorSuggestion114(
        point: CGPoint, frames: [String: CGRect]
    ) -> (anchor: String, dx: Double, dy: Double)? {
        if let song = frames["song"],
           song.insetBy(dx: -12, dy: -12).contains(point) {
            return ("song", Double(point.x - song.minX),
                    Double(point.y - song.minY))
        }
        if let body = frames["body"] {
            return ("body", Double(point.x - body.minX),
                    Double(point.y - body.minY))
        }
        return nil
    }

    /// (114) 第 1 条落痕：逐枚记锚点 id＋锚点元素实帧
    /// （aframe）＋解析后渲染中心（cx/cy）＋场坐标对照
    /// （fx/fy）——三面（edit/page/print）同行对读：同
    /// 枚贴纸的相对锚点偏移逐面同值即锚点制成立，渲染
    /// 中心差应 ≤2pt（锚点帧本身在各面的版式差除外，
    /// aframe 同行可分判）。
    func logAnchors114() {
        for p in placements {
            let field = Self.point(fx: p.fx, fy: p.fy)
            let resolved = resolvedPoint114(
                fx: p.fx, fy: p.fy, anchor: p.anchor114,
                adx: p.adx114, ady: p.ady114)
            let f = p.anchor114.flatMap { anchorFrames114[$0] }
            Breadcrumbs.log("p114 diary frame surface=\(surface113)"
                + " kind=sticker id=\(p.name)"
                + " anchor=\(p.anchor114 ?? "field")"
                + " aframe=\(f.map { "\(Int($0.minX)),\(Int($0.minY)),\(Int($0.width))x\(Int($0.height))" } ?? "-")"
                + " cx=\(Int(resolved.x)) cy=\(Int(resolved.y))"
                + " fx=\(Int(field.x)) fy=\(Int(field.y))")
        }
        for ph in photos {
            let field = Self.point(fx: ph.fx, fy: ph.fy)
            let resolved = resolvedPoint114(
                fx: ph.fx, fy: ph.fy, anchor: ph.anchor114,
                adx: ph.adx114, ady: ph.ady114)
            let f = ph.anchor114.flatMap { anchorFrames114[$0] }
            Breadcrumbs.log("p114 diary frame surface=\(surface113)"
                + " kind=photo id=\(ph.id)"
                + " anchor=\(ph.anchor114 ?? "field")"
                + " aframe=\(f.map { "\(Int($0.minX)),\(Int($0.minY)),\(Int($0.width))x\(Int($0.height))" } ?? "-")"
                + " cx=\(Int(resolved.x)) cy=\(Int(resolved.y))"
                + " fx=\(Int(field.x)) fy=\(Int(field.y))")
        }
    }

    /// (114) 第 2 条：全局落点落痕手势——与贴纸本体手
    /// 势 simultaneous（不抢手势、只观察）：每次触摸序
    /// 列首记一行，命中判定按解析后渲染帧（贴纸＝热区
    /// 帧、照片＝拍立得帧近似），落空记 hit=none。
    private var touchTraceGesture114: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                guard touchTrace114, !touchTraceLatch114 else { return }
                touchTraceLatch114 = true
                let loc = v.location
                var hit = "none"
                for p in placements {
                    let c = resolvedPoint114(
                        fx: p.fx, fy: p.fy, anchor: p.anchor114,
                        adx: p.adx114, ady: p.ady114)
                    let side = max(CGFloat(84 * p.scale), 44)
                    if CGRect(x: c.x - side / 2, y: c.y - side / 2,
                              width: side, height: side).contains(loc) {
                        hit = "sticker:\(p.name)"
                        break
                    }
                }
                if hit == "none" {
                    for ph in photos {
                        let c = resolvedPoint114(
                            fx: ph.fx, fy: ph.fy, anchor: ph.anchor114,
                            adx: ph.adx114, ady: ph.ady114)
                        let w = CGFloat(168 * ph.scale)
                        let h = w / CGFloat(max(ph.aspect, 0.2)) + 28
                        if CGRect(x: c.x - w / 2, y: c.y - h / 2,
                                  width: w, height: h).contains(loc) {
                            hit = "photo:\(ph.id)"
                            break
                        }
                    }
                }
                Breadcrumbs.log("p114 diary touch surface=\(surface113)"
                    + " at=\(Int(loc.x)),\(Int(loc.y)) hit=\(hit)")
            }
            .onEnded { _ in touchTraceLatch114 = false }
    }

    /// (110) DS 二轮 A4：打印分页＝内容坐标场纵向切片
    /// ——贴纸按其内容 y 落入所属页片（每片 576），页内
    /// 偏移＝y − 页片起始 y。打印面不另设坐标：绝对落
    /// 点恒＝sliceStart＋inSlice，与书页同一 point()。
    static func sliceIndex(forContentY y: CGFloat) -> Int {
        max(0, Int(y / fieldRefHeight))
    }
    static func sliceOffsetY(forContentY y: CGFloat) -> CGFloat {
        y - CGFloat(sliceIndex(forContentY: y)) * fieldRefHeight
    }
    /// 拖动 fy 上限（内容坐标）：长纸内容高可超一场，
    /// 钳制按宿主内容高换算（fy 可 >1，落中/底段合法）；
    /// 短面仍回落 0.96 不许拖出首场太多。
    static func maxFy(forContentHeight h: CGFloat) -> Double {
        max(0.96, Double((h - 16) / fieldRefHeight))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(placements) { placement in
                    if let sticker = DiarySticker99.named(placement.name) {
                        // (117) 手势跟手重做①：单枚贴纸抽为
                        // 叶子视图自持 live 状态——手势逐帧
                        // 写入只失效本叶，画布整页不再逐帧
                        // 重算（旧制四张 live 字典挂画布
                        // @State，log-117 判读 §2 的 PPT 感
                        // 结构性根因）。
                        DiaryStickerItem117(
                            placement: placement,
                            sticker: sticker,
                            editable: editable,
                            selected: selectedName == placement.name,
                            animatedDog: animatedDog,
                            anchorFrames114: anchorFrames114,
                            contentOffset: contentOffset,
                            canvasSize: geo.size,
                            onMove: onMove,
                            onSelect: onSelect,
                            onScale: onScale,
                            onRotate: onRotate,
                            onDelete: onDelete,
                            onReanchor114: onReanchor114,
                            onTransform117: onTransform117,
                            onMoveReanchor117: onMoveReanchor117)
                    }
                }
                // (109) 照片贴图：样板 z 序在贴纸之上（22 >
                // 20），故在本场后绘。(110) G #11：宽改样
                // 板绝对值 168×scale，不随面宽缩放。
                ForEach(photos) { photo in
                    // (117) 手势跟手重做①：照片同贴纸抽为
                    // 叶子视图自持 live 状态（同上）。
                    DiaryPhotoItem117(
                        photo: photo,
                        editable: photoHitMode == .editable,
                        badgeOnlyHit: photoHitMode == .badgeOnly,
                        hitEnabled: photoHitMode != .none,
                        selected: selectedPhotoId == photo.id,
                        photoStatic: photoStatic,
                        fontName: fontName,
                        anchorFrames114: anchorFrames114,
                        contentOffset: contentOffset,
                        canvasSize: geo.size,
                        onMove: onPhotoMove,
                        onSelect: onPhotoSelect,
                        onCaption: onPhotoCaption,
                        onScale: onPhotoScale,
                        onRotate: onPhotoRotate,
                        onDelete: onPhotoDelete,
                        onReanchor114: onReanchor114,
                        onTransform117: onTransform117,
                        onMoveReanchor117: onMoveReanchor117)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // (114) 第 2 条：全局落点落痕（观察型、与本体
            // 手势并行不抢）。
            .simultaneousGesture(touchTraceGesture114)
            // (113) §4.1：画布出现即落渲染帧对账（原点取
            // 全局帧——书页滚动面以出现时点为准、offset
            // 同行对照；打印 ImageRenderer 下同路触发）。
            .onAppear {
                logRenderedFrames113(
                    origin: geo.frame(in: .global).origin,
                    size: geo.size)
                // (114) 第 1 条：锚点帧对账（含 edit 面）。
                logAnchors114()
            }
            // (116) A①：锚点帧喂入时序修复——(114) 全会
            // 话落痕 aframe 恒「-」：logAnchors114 只在
            // onAppear 跑，而 PreferenceKey 实帧在首帧后
            // 才回传宿主状态再喂画布，落痕实例永远拿到
            // 空帧（判读 §3 第 2 条点名核查项）。帧到位
            // 即补一行对账（帧字典变化极少、无刷屏），
            // 渲染本随状态更新走 resolvedPoint114 同路。
            .onChange(of: anchorFrames114) { _ in
                logAnchors114()
            }
        }
    }

}

/// (117) 手势跟手重做①：捏合/旋转活变换（单元素自持
/// 版，代旧画布 LivePinch113＋页级字典）：factor/angle
/// 手势期只叠 transform，frames 记帧数（落痕自证）。
private struct DiaryLivePinch117 {
    var factor: CGFloat = 1
    var angle: Double = 0
    var frames: Int = 0
}

/// (117) 选中物手柄（✕）：旧画布 handle110 抽为独立视
/// 图，视觉逐值不变（32pt 圆、白字 12pt、padding 扩
/// 44 热区）。
private struct DiaryHandleButton117: View {
    let system: String
    let accent: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Circle().fill(accent
                    ? DiaryPaper99.accent
                    : Color(white: 0.25)))
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                .padding(6)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

/// (117) ⤢ 缩放手柄：旧画布 scaleHandle110 抽为独立视
/// 图、自持起手捕获，逻辑逐值不变——起拖捕获起始
/// scale，拖动输出绝对 scale（起始＋位移换算，每
/// 120pt ≈ +1.0）；热区 padding 扩 44pt（视觉 26 不
/// 变）；live/commit 双通道（(116) A③口径不变）。
private struct DiaryScaleHandle117: View {
    let current: Double
    let live: (Double) -> Void
    let commit: (Double) -> Void
    @State private var start: Double?

    var body: some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 26, height: 26)
            .background(Circle().fill(Color(white: 0.25)))
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            .padding(9)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if start == nil { start = current }
                        guard let start else { return }
                        let delta = Double(v.translation.width
                            + v.translation.height) / 120
                        live(start + delta)
                    }
                    .onEnded { v in
                        if let start {
                            let delta = Double(v.translation.width
                                + v.translation.height) / 120
                            commit(start + delta)
                        }
                        start = nil
                    }
            )
    }
}

/// (117) ↻ 旋转手柄：旧画布 rotateHandle113 抽为独立
/// 视图、自持起手捕获，逻辑逐值不变——拖动连续转角
/// （横拖右/纵拖上为顺时针，140pt ≈ 90°），轻点（位
/// 移 <4pt）步进 +15°；live/commit 双通道。
private struct DiaryRotateHandle117: View {
    let logKey: String
    let current: Double
    let live: (Double) -> Void
    let commit: (Double) -> Void
    @State private var start: Double?

    var body: some View {
        Image(systemName: "arrow.clockwise")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 32, height: 32)
            .background(Circle().fill(Color(white: 0.25)))
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            .padding(6)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if start == nil {
                            start = current
                            Breadcrumbs.log("p113 diary gesture"
                                + " via=handle-rotate key=\(logKey)")
                        }
                        guard let start else { return }
                        let delta = Double(v.translation.width
                            - v.translation.height) / 140
                            * (Double.pi / 2)
                        live(start + delta)
                    }
                    .onEnded { v in
                        if abs(v.translation.width) < 4,
                           abs(v.translation.height) < 4 {
                            commit(current + Double.pi / 12)
                        } else if let start {
                            let delta = Double(v.translation.width
                                - v.translation.height) / 140
                                * (Double.pi / 2)
                            commit(start + delta)
                        }
                        start = nil
                    }
            )
    }
}

/// (117) 手势跟手重做①：单枚贴纸叶子视图。live 变换
/// （拖动场点/把手缩放/把手旋转/捏合旋转）全部自持
/// @State——手势逐帧写入只失效本叶 body，画布整页不
/// 再逐帧重算；落盘值仍以宿主数据为底、live 只叠加
/// 显示，松手经回调向宿主提交一次。渲染链与手势数
/// 学与旧画布内联版逐值一致（尺寸 84×scale、热区下
/// 限 44、场坐标契约、钳制 [0.04, 0.96]/maxFy）。
private struct DiaryStickerItem117: View {
    let placement: DiaryStickerPlacement99
    let sticker: DiarySticker99
    let editable: Bool
    let selected: Bool
    let animatedDog: Bool
    let anchorFrames114: [String: CGRect]
    let contentOffset: CGFloat
    let canvasSize: CGSize
    var onMove: ((String, Double, Double) -> Void)? = nil
    var onSelect: ((String) -> Void)? = nil
    var onScale: ((String, Double) -> Void)? = nil
    var onRotate: ((String, Double) -> Void)? = nil
    var onDelete: ((String) -> Void)? = nil
    var onReanchor114: ((String, String, String, Double, Double) -> Void)? = nil
    var onTransform117: ((String, String, Double?, Double?) -> Void)? = nil
    var onMoveReanchor117: ((String, String, Double, Double,
                             String, Double, Double) -> Void)? = nil

    @State private var liveDrag: CGPoint? = nil
    @State private var liveScale: Double? = nil
    @State private var liveRot: Double? = nil
    @State private var livePinch = DiaryLivePinch117()
    @State private var dragStart: (fx: Double, fy: Double)? = nil
    @State private var pinchStart: (scale: Double, rotation: Double)? = nil

    var body: some View {
        // (110) G #11：贴纸尺寸样板绝对值 84×scale。
        // (116) A③：手势期渲染读活值，落盘值仍为底。
        let effScale = liveScale ?? placement.scale
        let effRot = liveRot ?? placement.rotation
        let side110 = CGFloat(84 * effScale)
        Group {
            if sticker.isAnimatedDog102 && animatedDog {
                DiaryAPNGStickerView102(name: "dog-11")
            } else if let image = sticker.image {
                Image(uiImage: image)
                    .resizable().scaledToFit()
            } else {
                Color.clear
            }
        }
        .frame(width: side110, height: side110)
        // (113) §4.3 热区保底：命中帧不随 scale 缩小——
        // 外层帧下限 44pt，视觉内容仍居中按 side110 成
        // 形，落点/尺寸逐值不变。
        .frame(width: max(side110, 44),
               height: max(side110, 44))
        .rotationEffect(.radians(effRot))
        .overlay {
            if editable && selected {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(DiaryPaper99.accent.opacity(0.7),
                                  style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .rotationEffect(.radians(effRot))
            }
        }
        .overlay(alignment: .topLeading) {
            if editable && selected {
                DiaryHandleButton117(system: "xmark", accent: true) {
                    onDelete?(placement.name)
                }
                .offset(x: -22, y: -22)
            }
        }
        .overlay(alignment: .top) {
            if editable && selected {
                // (113) §4.3：旋转把手可拖（同旧口径）。
                DiaryRotateHandle117(
                    logKey: "s:" + placement.name,
                    current: placement.rotation,
                    live: { liveRot = $0 },
                    commit: {
                        liveRot = nil
                        onRotate?(placement.name, $0)
                    })
                .offset(y: -22)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if editable && selected {
                DiaryScaleHandle117(
                    current: placement.scale,
                    live: { liveScale = $0 },
                    commit: {
                        liveScale = nil
                        onScale?(placement.name, $0)
                    })
                .offset(x: 22, y: 22)
            }
        }
        // (114) 第 1 条：渲染点锚点解析。(116) A③：拖
        // 动中读活值场点直接落位（同旧口径）。
        .position(liveDrag
            .map { DiaryPlacementCanvas99.point(
                fx: Double($0.x), fy: Double($0.y)) }
            ?? DiaryPlacementCanvas99.resolvedPoint114(
                fx: placement.fx, fy: placement.fy,
                anchor: placement.anchor114,
                adx: placement.adx114, ady: placement.ady114,
                frames: anchorFrames114))
        // (113) §4.3/§4.4 活变换：捏合/旋转手势期只叠
        // transform、不写数据（松手提交，见捏合手势）。
        .scaleEffect(livePinch.factor)
        .rotationEffect(.radians(livePinch.angle))
        .onTapGesture {
            if editable { onSelect?(placement.name) }
        }
        .gesture(editable ? makeDragGesture() : nil)
        // (116) A③：捏合＋旋转合一手势（高优先，同旧）。
        .highPriorityGesture(editable ? makePinchGesture() : nil)
        // (109) 读态贴纸不吃点按（同旧口径）。
        .allowsHitTesting(editable)
    }

    /// 本体拖动（数学与旧画布 dragGesture 逐值一致，
    /// 仅状态改自持）：起拖捕获解析点等值场坐标（(114)
    /// 第 1 条，防锚定贴纸首帧跳位）、分数增量、边界
    /// 夹取同旧；手势期只写本叶 liveDrag、不落盘。
    /// (117) ②：宿主接 onMoveReanchor117 时落位＋回锚
    /// 合并为一次提交；未接线走旧两回调（顺序不变）。
    private func makeDragGesture() -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragStart == nil {
                    let rp = DiaryPlacementCanvas99.resolvedPoint114(
                        fx: placement.fx, fy: placement.fy,
                        anchor: placement.anchor114,
                        adx: placement.adx114, ady: placement.ady114,
                        frames: anchorFrames114)
                    dragStart = (
                        fx: Double(rp.x / DiaryPlacementCanvas99.fieldRefWidth),
                        fy: Double(rp.y / DiaryPlacementCanvas99.fieldRefHeight))
                    Breadcrumbs.log("p113 diary gesture via=body-drag"
                        + " kind=sticker id=\(placement.name)"
                        + " selected=\(selected ? 1 : 0)")
                    onSelect?(placement.name)
                }
                guard let start = dragStart else { return }
                let fx = min(0.96, max(0.04,
                    start.fx + Double(value.translation.width
                        / DiaryPlacementCanvas99.fieldRefWidth)))
                // (110) DS 二轮 A2：fy 钳制按内容高。
                let fy = min(DiaryPlacementCanvas99.maxFy(
                        forContentHeight: canvasSize.height),
                             max(0.04,
                    start.fy + Double(value.translation.height
                        / DiaryPlacementCanvas99.fieldRefHeight)))
                liveDrag = CGPoint(x: fx, y: fy)
            }
            .onEnded { value in
                if let start = dragStart {
                    let fx = min(0.96, max(0.04,
                        start.fx + Double(value.translation.width
                            / DiaryPlacementCanvas99.fieldRefWidth)))
                    let fy = min(DiaryPlacementCanvas99.maxFy(
                            forContentHeight: canvasSize.height),
                                 max(0.04,
                        start.fy + Double(value.translation.height
                            / DiaryPlacementCanvas99.fieldRefHeight)))
                    let pt = DiaryPlacementCanvas99.point(fx: fx, fy: fy)
                    // (114) 第 1 条：落点回锚判定（同旧）。
                    let sug = DiaryPlacementCanvas99.anchorSuggestion114(
                        point: pt, frames: anchorFrames114)
                    if let sug, let onMoveReanchor117 {
                        // (117) ②：落位＋回锚一次提交。
                        onMoveReanchor117("sticker", placement.name,
                                          fx, fy, sug.anchor,
                                          sug.dx, sug.dy)
                        liveDrag = nil
                        Breadcrumbs.log("p110 diary coord drag name=\(placement.name) cx=\(Int(pt.x)) cy=\(Int(pt.y)) offset=\(Int(contentOffset))")
                    } else {
                        // (116) A③：松手提交一次＋回锚。
                        onMove?(placement.name, fx, fy)
                        liveDrag = nil
                        Breadcrumbs.log("p110 diary coord drag name=\(placement.name) cx=\(Int(pt.x)) cy=\(Int(pt.y)) offset=\(Int(contentOffset))")
                        if let sug {
                            onReanchor114?("sticker", placement.name,
                                            sug.anchor, sug.dx, sug.dy)
                        }
                    }
                }
                dragStart = nil
            }
    }

    /// (116) A③ 捏合＋旋转合一手势（逻辑与旧画布
    /// pinchRotateLive116 逐值一致，仅状态改自持）：
    /// 同一识别链同帧给 factor 与 angle，手势期只写
    /// 本叶 livePinch，松手提交。(117) ②：宿主接
    /// onTransform117 时 scale/rotation 合并一次提交，
    /// 未接线走旧两回调。
    private func makePinchGesture() -> some Gesture {
        SimultaneousGesture(MagnificationGesture(), RotationGesture())
            .onChanged { value in
                if pinchStart == nil {
                    pinchStart = (scale: placement.scale,
                                  rotation: placement.rotation)
                    Breadcrumbs.log("p113 diary gesture via=body-pinch"
                        + " kind=sticker id=\(placement.name)"
                        + " selected=\(selected ? 1 : 0)")
                }
                if let factor = value.first { livePinch.factor = factor }
                if let angle = value.second { livePinch.angle = angle.radians }
                livePinch.frames += 1
            }
            .onEnded { value in
                let startScale = pinchStart?.scale ?? placement.scale
                let startRot = pinchStart?.rotation ?? placement.rotation
                let newScale = value.first.map { startScale * Double($0) }
                let newRot = value.second.map { startRot + $0.radians }
                if let onTransform117, newScale != nil || newRot != nil {
                    // (117) ②：变换一次提交。
                    onTransform117("sticker", placement.name,
                                   newScale, newRot)
                } else {
                    if let newScale { onScale?(placement.name, newScale) }
                    if let newRot { onRotate?(placement.name, newRot) }
                }
                livePinch = DiaryLivePinch117()
                pinchStart = nil
            }
    }
}

/// (117) 手势跟手重做①：单张照片叶子视图（贴纸同
/// 构）。live 状态自持口径同 DiaryStickerItem117；渲
/// 染宽 168×scale、场坐标契约、钳制与旧画布逐值一
/// 致。
private struct DiaryPhotoItem117: View {
    let photo: DiaryPhotoPlacement109
    let editable: Bool
    let badgeOnlyHit: Bool
    let hitEnabled: Bool
    let selected: Bool
    let photoStatic: Bool
    let fontName: String?
    let anchorFrames114: [String: CGRect]
    let contentOffset: CGFloat
    let canvasSize: CGSize
    var onMove: ((String, Double, Double) -> Void)? = nil
    var onSelect: ((String) -> Void)? = nil
    var onCaption: ((String, String) -> Void)? = nil
    var onScale: ((String, Double) -> Void)? = nil
    var onRotate: ((String, Double) -> Void)? = nil
    var onDelete: ((String) -> Void)? = nil
    var onReanchor114: ((String, String, String, Double, Double) -> Void)? = nil
    var onTransform117: ((String, String, Double?, Double?) -> Void)? = nil
    var onMoveReanchor117: ((String, String, Double, Double,
                             String, Double, Double) -> Void)? = nil

    @State private var liveDrag: CGPoint? = nil
    @State private var liveScale: Double? = nil
    @State private var liveRot: Double? = nil
    @State private var livePinch = DiaryLivePinch117()
    @State private var dragStart: (fx: Double, fy: Double)? = nil
    @State private var pinchStart: (scale: Double, rotation: Double)? = nil

    var body: some View {
        // (116) A③：手势期读活值（同贴纸口径）。
        let effScale = liveScale ?? photo.scale
        let effRot = liveRot ?? photo.rotation
        let width110 = CGFloat(168 * effScale)
        DiaryPolaroid109(
            photo: photo, width: width110,
            editable: editable,
            selected: selected,
            badgeOnlyHit: badgeOnlyHit,
            staticRender: photoStatic,
            fontName: fontName,
            onCaptionChange: { onCaption?(photo.id, $0) })
            .rotationEffect(.radians(effRot))
            .overlay(alignment: .topLeading) {
                if editable && selected {
                    DiaryHandleButton117(system: "xmark", accent: true) {
                        onDelete?(photo.id)
                    }
                    .offset(x: -22, y: -22)
                }
            }
            .overlay(alignment: .top) {
                if editable && selected {
                    // (113) §4.3：旋转把手可拖（同贴纸）。
                    DiaryRotateHandle117(
                        logKey: "p:" + photo.id,
                        current: photo.rotation,
                        live: { liveRot = $0 },
                        commit: {
                            liveRot = nil
                            onRotate?(photo.id, $0)
                        })
                    .offset(y: -22)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if editable && selected {
                    DiaryScaleHandle117(
                        current: photo.scale,
                        live: { liveScale = $0 },
                        commit: {
                            liveScale = nil
                            onScale?(photo.id, $0)
                        })
                    .offset(x: 22, y: 22)
                }
            }
            // (114) 第 1 条：渲染点锚点解析。(116) A③：
            // 拖动中读活值场点（同贴纸）。
            .position(liveDrag
                .map { DiaryPlacementCanvas99.point(
                    fx: Double($0.x), fy: Double($0.y)) }
                ?? DiaryPlacementCanvas99.resolvedPoint114(
                    fx: photo.fx, fy: photo.fy,
                    anchor: photo.anchor114,
                    adx: photo.adx114, ady: photo.ady114,
                    frames: anchorFrames114))
            // (113) §4.4 活变换：照片捏合期只叠 transform
            // （已解码图随 transform 缩放、不重渲染/不重
            // 解码），松手才提交 scale（同旧口径）。
            .scaleEffect(livePinch.factor)
            .rotationEffect(.radians(livePinch.angle))
            .onTapGesture {
                if editable { onSelect?(photo.id) }
            }
            .gesture(editable ? makeDragGesture() : nil)
            // (116) A③：捏合＋旋转合一（同贴纸）。
            .highPriorityGesture(editable ? makePinchGesture() : nil)
            .allowsHitTesting(hitEnabled)
    }

    /// 照片拖动（数学与旧画布 photoDragGesture109 逐
    /// 值一致，仅状态改自持）。(117) ②合并提交口径同
    /// 贴纸。
    private func makeDragGesture() -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragStart == nil {
                    // (114) 第 1 条：起手捕获改解析点等
                    // 值场坐标（同贴纸口径）。
                    let rp = DiaryPlacementCanvas99.resolvedPoint114(
                        fx: photo.fx, fy: photo.fy,
                        anchor: photo.anchor114,
                        adx: photo.adx114, ady: photo.ady114,
                        frames: anchorFrames114)
                    dragStart = (
                        fx: Double(rp.x / DiaryPlacementCanvas99.fieldRefWidth),
                        fy: Double(rp.y / DiaryPlacementCanvas99.fieldRefHeight))
                    Breadcrumbs.log("p113 diary gesture via=body-drag"
                        + " kind=photo id=\(photo.id)"
                        + " selected=\(selected ? 1 : 0)")
                    onSelect?(photo.id)
                }
                guard let start = dragStart else { return }
                let fx = min(0.96, max(0.04,
                    start.fx + Double(value.translation.width
                        / DiaryPlacementCanvas99.fieldRefWidth)))
                // (110) DS 二轮 A2：fy 钳制按内容高。
                let fy = min(DiaryPlacementCanvas99.maxFy(
                        forContentHeight: canvasSize.height),
                             max(0.04,
                    start.fy + Double(value.translation.height
                        / DiaryPlacementCanvas99.fieldRefHeight)))
                liveDrag = CGPoint(x: fx, y: fy)
            }
            .onEnded { value in
                if let start = dragStart {
                    let fx = min(0.96, max(0.04,
                        start.fx + Double(value.translation.width
                            / DiaryPlacementCanvas99.fieldRefWidth)))
                    let fy = min(DiaryPlacementCanvas99.maxFy(
                            forContentHeight: canvasSize.height),
                                 max(0.04,
                        start.fy + Double(value.translation.height
                            / DiaryPlacementCanvas99.fieldRefHeight)))
                    let pt = DiaryPlacementCanvas99.point(fx: fx, fy: fy)
                    let sug = DiaryPlacementCanvas99.anchorSuggestion114(
                        point: pt, frames: anchorFrames114)
                    if let sug, let onMoveReanchor117 {
                        // (117) ②：落位＋回锚一次提交。
                        onMoveReanchor117("photo", photo.id,
                                          fx, fy, sug.anchor,
                                          sug.dx, sug.dy)
                        liveDrag = nil
                        Breadcrumbs.log("p110 diary coord drag photo=\(photo.id) cx=\(Int(pt.x)) cy=\(Int(pt.y)) offset=\(Int(contentOffset))")
                    } else {
                        // (116) A③：松手提交一次＋回锚。
                        onMove?(photo.id, fx, fy)
                        liveDrag = nil
                        Breadcrumbs.log("p110 diary coord drag photo=\(photo.id) cx=\(Int(pt.x)) cy=\(Int(pt.y)) offset=\(Int(contentOffset))")
                        if let sug {
                            onReanchor114?("photo", photo.id,
                                            sug.anchor, sug.dx, sug.dy)
                        }
                    }
                }
                dragStart = nil
            }
    }

    /// (116) A③ 捏合＋旋转合一（照片版，逻辑与旧画布
    /// 逐值一致，仅状态改自持）；结束落 p113 diary
    /// photo zoom 落痕（frames 为本叶计数）。(117) ②
    /// 合并提交口径同贴纸。
    private func makePinchGesture() -> some Gesture {
        SimultaneousGesture(MagnificationGesture(), RotationGesture())
            .onChanged { value in
                if pinchStart == nil {
                    pinchStart = (scale: photo.scale,
                                  rotation: photo.rotation)
                    Breadcrumbs.log("p113 diary gesture via=body-pinch"
                        + " kind=photo id=\(photo.id)"
                        + " selected=\(selected ? 1 : 0)")
                }
                if let factor = value.first { livePinch.factor = factor }
                if let angle = value.second { livePinch.angle = angle.radians }
                livePinch.frames += 1
            }
            .onEnded { value in
                Breadcrumbs.log("p113 diary photo zoom id=\(photo.id)"
                    + " frames=\(livePinch.frames)"
                    + " applies=0 commit=1 mode=transform116")
                let startScale = pinchStart?.scale ?? photo.scale
                let startRot = pinchStart?.rotation ?? photo.rotation
                let newScale = value.first.map { startScale * Double($0) }
                let newRot = value.second.map { startRot + $0.radians }
                if let onTransform117, newScale != nil || newRot != nil {
                    // (117) ②：变换一次提交。
                    onTransform117("photo", photo.id, newScale, newRot)
                } else {
                    if let newScale { onScale?(photo.id, newScale) }
                    if let newRot { onRotate?(photo.id, newRot) }
                }
                livePinch = DiaryLivePinch117()
                pinchStart = nil
            }
    }
}

/// 签名美化渲染：两遍移动平均平滑 + 二次曲线中点重采样
/// + 按速度变线宽、笔划两端收尖（样板美化口径的原生
/// 实现）。输入为分数坐标笔划，渲染到任意尺寸。
struct DiarySignatureRender101: View {
    let strokes: [[DiarySignaturePoint99]]
    var lineColor: Color = DiaryPaper99.ink
    /// (110) G #35：笔划回放进度（0–1，按全签名稠密点
    /// 序截断）——打印签名显形阶段用；默认 1 全显。
    var fraction: Double = 1

    var body: some View {
        Canvas { context, size in
            let allDense = strokes.map { Self.beautified($0, size: size) }
            let totalPoints = allDense.reduce(0) { $0 + $1.count }
            var budget = Int((Double(totalPoints) * fraction).rounded())
            for dense in allDense {
                guard dense.count > 1, budget > 0 else { continue }
                let upto = min(dense.count, budget + 1)
                budget -= dense.count
                for index in 1..<upto {
                    var path = Path()
                    path.move(to: dense[index - 1].point)
                    path.addLine(to: dense[index].point)
                    context.stroke(path, with: .color(lineColor),
                                   style: StrokeStyle(lineWidth: dense[index].width,
                                                      lineCap: .round))
                }
            }
        }
    }

    /// 平滑 + 重采样 + 线宽曲线，返回稠密点列。
    static func beautified(_ stroke: [DiarySignaturePoint99],
                           size: CGSize) -> [(point: CGPoint, width: CGFloat)] {
        guard stroke.count > 1 else { return [] }
        var pts: [CGPoint] = stroke.map {
            CGPoint(x: $0.x * size.width, y: $0.y * size.height)
        }
        var times: [Double] = stroke.map(\.t)
        // (110) G #52：平滑改样板 Chaikin 切角 ×3（代旧
        // 两遍移动平均）——每轮每段插入 1/4、3/4 点，时
        // 标同步插值，端点保持。
        for _ in 0..<3 where pts.count > 2 {
            var next: [CGPoint] = [pts[0]]
            var nextT: [Double] = [times[0]]
            for i in 1..<pts.count {
                let a = pts[i - 1], b = pts[i]
                let ta = times[i - 1], tb = times[i]
                next.append(CGPoint(x: a.x * 0.75 + b.x * 0.25,
                                    y: a.y * 0.75 + b.y * 0.25))
                nextT.append(ta * 0.75 + tb * 0.25)
                next.append(CGPoint(x: a.x * 0.25 + b.x * 0.75,
                                    y: a.y * 0.25 + b.y * 0.75))
                nextT.append(ta * 0.25 + tb * 0.75)
            }
            next.append(pts[pts.count - 1])
            nextT.append(times[times.count - 1])
            pts = next
            times = nextT
        }
        // 二次曲线中点法重采样：每段采样 6 步。
        var dense: [(CGPoint, Double)] = [(pts[0], times[0])]
        var current = pts[0]
        var currentT = times[0]
        for i in 1..<pts.count {
            let control = pts[i - 1]
            let end = i == pts.count - 1
                ? pts[i]
                : CGPoint(x: (pts[i - 1].x + pts[i].x) / 2,
                          y: (pts[i - 1].y + pts[i].y) / 2)
            let endT = i == times.count - 1
                ? times[i]
                : (times[i - 1] + times[i]) / 2
            for step in 1...6 {
                let u = Double(step) / 6
                let x = (1 - u) * (1 - u) * current.x
                    + 2 * (1 - u) * u * control.x + u * u * end.x
                let y = (1 - u) * (1 - u) * current.y
                    + 2 * (1 - u) * u * control.y + u * u * end.y
                dense.append((CGPoint(x: x, y: y),
                              currentT + (endT - currentT) * u))
            }
            current = end
            currentT = endT
        }
        // (110) G #52：线宽改样板公式 clamp(6.4 − speed
        // ×16, 1.5, 5.8)、基准 3.4（首点/零速），两端
        // 12% 收尖保留。speed = pt/ms（与样板同量纲）。
        let total = dense.count
        return dense.enumerated().map { index, item in
            var width: CGFloat = 3.4
            if index > 0 {
                let prev = dense[index - 1]
                let dist = hypot(item.0.x - prev.0.x, item.0.y - prev.0.y)
                let dt = max(item.1 - prev.1, 1)
                let speed = dist / CGFloat(dt) // pt/ms
                width = min(5.8, max(1.5, 6.4 - speed * 16))
            }
            let edge = min(1, Double(min(index, total - 1 - index)) / max(1, Double(total) * 0.12))
            let taper = 0.25 + 0.75 * edge
            return (item.0, width * CGFloat(taper))
        }
    }
}

/// 手写签名板：采集笔划 → 美化预览 → 存档（原始笔划 +
/// 美化 PNG）。打印分享卡落款用美化版。
struct DiarySignaturePad99: View {
    @ObservedObject private var sigStore = DiarySignature99.shared
    @ObservedObject private var fontSig102 = DiaryFontSignature102.shared
    @Environment(\.dismiss) private var dismiss
    /// (102) 第 2 项：签名双通道——hand 手写美化 /
    /// font 打字生成，进板时同步当前落款通道。
    @State private var channelTab102 = "hand"
    /// 本次采集的笔划（像素坐标，存档时按板面尺寸归一化）。
    @State private var strokes: [[DiarySignaturePoint99]] = []
    @State private var strokeStart: Date?
    @State private var padSize: CGSize = .zero

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                // (110) G #53：删说明文字（样板签名板无说明
                // 行）；钮色钉纸面口径（取消＝dim、完成＝
                // accent、清除＝accent 红系同族深红）。
                Picker("签名方式", selection: $channelTab102) {
                    Text("手写签名").tag("hand")
                    Text("打字签名").tag("font")
                }
                .pickerStyle(.segmented)
                if channelTab102 == "hand" {
                // 签名板：原始笔划实时回显。
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(DiaryPaper99.card)
                    if strokes.isEmpty, sigStore.hasSignature,
                       let image = sigStore.beautifiedImage {
                        Image(uiImage: image).resizable().scaledToFit()
                            .frame(maxHeight: 110)
                            .opacity(0.55)
                    }
                    Canvas { context, size in
                        for stroke in strokes {
                            guard stroke.count > 1 else { continue }
                            var path = Path()
                            path.move(to: CGPoint(x: stroke[0].x, y: stroke[0].y))
                            for point in stroke.dropFirst() {
                                path.addLine(to: CGPoint(x: point.x, y: point.y))
                            }
                            context.stroke(path, with: .color(DiaryPaper99.ink),
                                           style: StrokeStyle(lineWidth: 2.4,
                                                              lineCap: .round, lineJoin: .round))
                        }
                    }
                }
                .frame(height: 190)
                .background(GeometryReader { geo in
                    Color.clear.onAppear { padSize = geo.size }
                        .onChange(of: geo.size) { _, new in padSize = new }
                })
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if strokeStart == nil {
                                strokeStart = Date()
                                strokes.append([])
                            }
                            let t = (strokeStart.map {
                                Date().timeIntervalSince($0) * 1000
                            }) ?? 0
                            strokes[strokes.count - 1].append(
                                DiarySignaturePoint99(x: Double(value.location.x),
                                                      y: Double(value.location.y), t: t))
                        }
                        .onEnded { _ in strokeStart = nil })
                // 美化预览（本次笔划）。
                if !strokes.isEmpty, padSize.width > 0 {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("美化预览").font(.system(size: 12, weight: .semibold))
                            .foregroundColor(DiaryPaper99.dim)
                        DiarySignatureRender101(strokes: normalizedStrokes)
                            .frame(height: 74)
                            .background(RoundedRectangle(cornerRadius: 10)
                                .fill(DiaryPaper99.card))
                    }
                }
                HStack(spacing: 12) {
                    Button("清除") {
                        strokes = []
                        if sigStore.hasSignature { sigStore.clear() }
                    }
                    .foregroundColor(DiaryPaper99.accent)
                    Spacer()
                    Button("完成") { save() }
                        .fontWeight(.semibold)
                        .foregroundColor(DiaryPaper99.accent)
                        .disabled(strokes.isEmpty)
                }
                .font(.system(size: 14.5))
                } else {
                    fontSignatureTab102
                }
                Spacer()
            }
            .padding(18)
            .background(DiaryPaper99.paper)
            .navigationTitle("签名")
            .onAppear { channelTab102 = fontSig102.channel }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                        .foregroundColor(DiaryPaper99.dim)
                }
            }
        }
    }

    private var normalizedStrokes: [[DiarySignaturePoint99]] {
        guard padSize.width > 0, padSize.height > 0 else { return [] }
        return strokes.map { stroke in
            stroke.map {
                DiarySignaturePoint99(x: $0.x / padSize.width,
                                      y: $0.y / padSize.height, t: $0.t)
            }
        }
    }

    @MainActor
    private func save() {
        let normalized = normalizedStrokes
        guard !normalized.isEmpty, padSize.width > 0 else { return }
        let aspect = Double(padSize.width / padSize.height)
        let render = DiarySignatureRender101(strokes: normalized)
            .frame(width: 480, height: 480 / aspect)
        let renderer = ImageRenderer(content: render)
        renderer.scale = 2
        let png = renderer.uiImage?.pngData()
        sigStore.save(strokes: normalized, aspect: aspect, png: png)
        fontSig102.channel = "hand"
        dismiss()
    }

    /// 打字签名页：输入 + 选字体（运行时可用集），预览
    /// 即落款形态；完成即把落款通道切到 font。
    private var fontSignatureTab102: some View {
        VStack(alignment: .leading, spacing: 14) {
            // (110) G #53：删说明文字（同手写页口径）。
            TextField("输入你的签名", text: $fontSig102.text)
                .font(.system(size: 17))
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 10).fill(DiaryPaper99.card))
            Text("选一款字体")
                .font(.system(size: 12, weight: .semibold)).foregroundColor(DiaryPaper99.dim)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
                ForEach(DiaryFontSignature102.availableFonts, id: \.self) { name in
                    Button {
                        fontSig102.fontName = name
                    } label: {
                        Text("签名")
                            .font(.custom(name, size: 19))
                            .foregroundColor(DiaryPaper99.ink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 10).fill(
                                fontSig102.fontName == name
                                    ? DiaryPaper99.accent.opacity(0.3) : DiaryPaper99.card))
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("预览").font(.system(size: 12, weight: .semibold))
                    .foregroundColor(DiaryPaper99.dim)
                Text(fontSig102.text.isEmpty ? "你的签名" : fontSig102.text)
                    .font(.custom(fontSig102.fontName, size: 38))
                    .foregroundColor(DiaryPaper99.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(DiaryPaper99.card))
            }
            HStack {
                Spacer()
                Button("完成") {
                    fontSig102.channel = "font"
                    Breadcrumbs.log("p102 diary font signature set")
                    dismiss()
                }
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundColor(DiaryPaper99.accent)
                .disabled(!fontSig102.hasFontSignature)
            }
        }
    }
}

import SwiftUI

/// Full-screen Reading section (Paths, Masters, Curated, Find a Book by Question)
/// plus Selection Detail, Summarise Chat, and Study Voice Mode with flowing subtitles.
/// Strictly aligns its bottom container edge to `referenceCombinedHeight` (Zazen / Menu bottom height).
struct ReadingView: View {
    let referenceCombinedHeight: CGFloat
    let topSafeAreaInset: CGFloat
    let bottomScrollMargin: CGFloat
    let onBackToMenu: () -> Void
    @ObservedObject var learningController: UnifiedLearningController

    init(
        referenceCombinedHeight: CGFloat,
        topSafeAreaInset: CGFloat,
        bottomScrollMargin: CGFloat,
        onBackToMenu: @escaping () -> Void,
        learningController: UnifiedLearningController? = nil
    ) {
        self.referenceCombinedHeight = referenceCombinedHeight
        self.topSafeAreaInset = topSafeAreaInset
        self.bottomScrollMargin = bottomScrollMargin
        self.onBackToMenu = onBackToMenu
        self._learningController = ObservedObject(wrappedValue: learningController ?? UnifiedLearningController())
    }

    private enum Screen: Equatable {
        case home
        case wiki(WikiTarget)
        case detail(ReadingSelection)
        case summarise(ReadingBook, parent: ReadingSelection)
        case study(ReadingBook, parent: ReadingSelection)
    }

    @State private var screen: Screen = .home

    // Home Bento Roller States
    @State private var pathIndex: Int = 0
    @State private var masterIndex: Int = 0
    @State private var curatedIndex: Int = 0
    @State private var curatedActiveChapter: Int? = nil

    // Knowledge Feed (Path / Master Wiki) State
    @State private var wikiHistory: [WikiTarget] = []
    @State private var wikiActiveTag: WikiFilterTag = .all
    @State private var wikiBookIndex: Int = 0
    @State private var detailReturnWiki: WikiTarget? = nil

    // Home Find-a-Book State
    @State private var findQuestion: String = ""
    @State private var findScopeIndex: Int = 0
    @State private var findReply: String? = nil
    @State private var isFindingBook: Bool = false
    private let findScopes = ["All Archive", "By Path", "By Master", "By Mood"]

    // Detail Selection State
    @State private var detailBookIndex: Int = 0
    @State private var detailActiveChapter: Int? = nil
    @State private var detailPrompt: String = ""
    @State private var detailPromptReply: String? = nil
    @State private var isDetailPromptLoading: Bool = false

    // Summarise Chat State
    @State private var chatMessages: [KeisakuChatMessage] = []
    @State private var chatInput: String = ""
    @State private var isChatLoading: Bool = false

    // Study Voice State
    @StateObject private var narrator = ReadingStudyNarrator()
    @State private var isStudyLoading: Bool = false

    @FocusState private var isInputFocused: Bool

    private let bentoGap: CGFloat = 13
    private let bentoPad: CGFloat = 16
    private let headerHeight: CGFloat = 28

    /// Shared container height matching Zazen (Strikes + Gap + Object) & Menu bottom edge.
    private var targetCombinedHeight: CGFloat {
        max(520, referenceCombinedHeight)
    }

    /// Available height below the 28pt Reading header + 13pt gap.
    private var contentBudgetHeight: CGFloat {
        max(420, targetCombinedHeight - headerHeight - bentoGap)
    }

    /// Locked 4-row bento rhythm (Paths 1 row, Masters/Curated 2 rows, Find Chat 1 row).
    private var homeRowHeight: CGFloat {
        let rows: CGFloat = 4
        let totalGaps = (rows - 1) * bentoGap
        return max(92, floor((contentBudgetHeight - totalGaps) / rows))
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: bentoGap) {
                topHeader

                switch screen {
                case .home:
                    homeBentoBody
                case .wiki(let target):
                    wikiBody(target: target)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                case .detail(let selection):
                    detailBody(selection: selection)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                case .summarise(let book, _):
                    summariseBody(book: book)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                case .study(let book, _):
                    studyBody(book: book)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .padding(.horizontal, KeisakuStyle.sideMargin)
        }
        .scrollDismissesKeyboard(.interactively)
        .contentMargins(.top, KeisakuStyle.topMargin, for: .scrollContent)
        .contentMargins(.bottom, bottomScrollMargin, for: .scrollContent)
        .overlay(alignment: .top) {
            VStack(spacing: 0) {
                LinearGradient(
                    stops: [
                        .init(color: Color.keisakuBackground.opacity(1.0), location: 0.0),
                        .init(color: Color.keisakuBackground.opacity(0.65), location: 0.55),
                        .init(color: Color.keisakuBackground.opacity(0.0), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: topSafeAreaInset + KeisakuStyle.topMargin)
                Spacer(minLength: 0)
            }
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
        }
        .onDisappear {
            narrator.stop()
        }
        .onChange(of: learningController.commandToken) { _, _ in
            guard let cmd = learningController.pendingCommand else { return }
            handleUnifiedLearningCommand(cmd)
        }
    }

    private func handleUnifiedLearningCommand(_ command: UnifiedLearningController.Command) {
        let curatedBooks = ReadingCatalog.curatedBooks
        let safeIdx = curatedBooks.isEmpty ? 0 : (curatedIndex % curatedBooks.count)
        let defaultSelection = ReadingSelection(
            kind: .curated,
            title: "Books",
            subtitle: "\(curatedBooks.count) books",
            books: curatedBooks,
            initialBookIndex: safeIdx
        )

        switch command {
        case .back:
            navigateBack()

        case .library:
            isInputFocused = false
            narrator.stop()
            wikiHistory = []
            detailReturnWiki = nil
            withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                screen = .home
            }

        case .chapters:
            switch screen {
            case .home:
                openDetail(defaultSelection)
            case .wiki(let target):
                let books = target.books.isEmpty ? curatedBooks : target.books
                let bIdx = books.isEmpty ? 0 : (wikiBookIndex % books.count)
                openDetail(
                    ReadingSelection(
                        kind: target.kind == .path ? .path : .master,
                        title: target.name,
                        subtitle: "\(books.count) books",
                        books: books,
                        initialBookIndex: bIdx
                    ),
                    returnWiki: target
                )
            case .detail:
                break
            case .summarise(_, let parent), .study(_, let parent):
                isInputFocused = false
                narrator.stop()
                withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                    screen = .detail(parent)
                }
            }

        case .audio:
            switch screen {
            case .study:
                narrator.togglePlayPause()
            case .detail(let selection):
                if !selection.books.isEmpty {
                    let book = selection.books[detailBookIndex % selection.books.count]
                    openStudy(book: book, parent: selection)
                }
            case .summarise(let book, let parent):
                openStudy(book: book, parent: parent)
            case .wiki(let target):
                let books = target.books.isEmpty ? curatedBooks : target.books
                if !books.isEmpty {
                    let bIdx = wikiBookIndex % books.count
                    let sel = ReadingSelection(
                        kind: target.kind == .path ? .path : .master,
                        title: target.name,
                        subtitle: "\(books.count) books",
                        books: books,
                        initialBookIndex: bIdx
                    )
                    openStudy(book: books[bIdx], parent: sel)
                }
            case .home:
                if !curatedBooks.isEmpty {
                    openStudy(book: curatedBooks[safeIdx], parent: defaultSelection)
                }
            }
        }
    }

    // MARK: - Shared Header (Home Icon + Reading OR Back Circle + Selection/Book Title)

    private var topHeader: some View {
        HStack(spacing: 8) {
            switch screen {
            case .home:
                Button {
                    isInputFocused = false
                    onBackToMenu()
                } label: {
                    ZStack {
                        Circle()
                            .strokeBorder(Color.keisakuStrokeMuted, lineWidth: KeisakuStyle.strokeWidth)
                        ReadingHomeIcon(size: 14)
                            .foregroundStyle(Color.keisakuSub)
                    }
                    .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)

                Text("Learning")
                    .keisakuFont(20, tracking: .text)
                    .foregroundStyle(Color.keisakuText)

                Spacer(minLength: 0)

            case .wiki(let target):
                let wiki = ReadingWikiCatalog.entry(for: target)
                backHeaderButton(title: target.name) {
                    navigateBack()
                }
                Spacer(minLength: 8)
                Text(wiki.eraShort)
                    .keisakuFont(10.5, tracking: .number)
                    .foregroundStyle(Color.keisakuSub)
                    .lineLimit(1)

            case .detail(let selection):
                backHeaderButton(title: selection.title) {
                    navigateBack()
                }
                Spacer(minLength: 8)
                Text(selection.subtitle)
                    .keisakuFont(10.5, tracking: .text)
                    .foregroundStyle(Color.keisakuSub)
                    .lineLimit(1)

            case .summarise(let book, _):
                backHeaderButton(title: book.title) {
                    navigateBack()
                }
                Spacer(minLength: 8)
                Text(book.author)
                    .keisakuFont(10.5, tracking: .text)
                    .foregroundStyle(Color.keisakuSub)
                    .lineLimit(1)

            case .study(let book, _):
                backHeaderButton(title: book.title) {
                    navigateBack()
                }
                Spacer(minLength: 8)
                Text("Study")
                    .keisakuFont(10.5, tracking: .text)
                    .foregroundStyle(Color.keisakuSub)
                    .lineLimit(1)
            }
        }
        .frame(height: headerHeight)
        .padding(.horizontal, 4)
    }

    private func backHeaderButton(title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .strokeBorder(Color.keisakuStrokeMuted, lineWidth: KeisakuStyle.strokeWidth)
                    KeisakuChevron(color: Color.keisakuSub)
                        .rotationEffect(.degrees(90))
                }
                .frame(width: 28, height: 28)

                Text(title)
                    .keisakuFont(20, tracking: .text)
                    .foregroundStyle(Color.keisakuText)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func openWiki(_ target: WikiTarget, pushHistory: Bool = true) {
        isInputFocused = false
        narrator.stop()
        if pushHistory, case .wiki(let current) = screen, current != target {
            wikiHistory.append(current)
        } else if case .home = screen {
            wikiHistory = []
        }
        wikiActiveTag = .all
        wikiBookIndex = 0
        withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
            screen = .wiki(target)
        }
    }

    private func navigateBack() {
        isInputFocused = false
        narrator.stop()
        withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
            switch screen {
            case .home:
                onBackToMenu()
            case .wiki:
                if let prev = wikiHistory.popLast() {
                    wikiActiveTag = .all
                    wikiBookIndex = 0
                    screen = .wiki(prev)
                } else {
                    screen = .home
                }
            case .detail:
                if let returnWiki = detailReturnWiki {
                    detailReturnWiki = nil
                    screen = .wiki(returnWiki)
                } else {
                    screen = .home
                }
            case .summarise(_, let parent), .study(_, let parent):
                screen = .detail(parent)
            }
        }
    }

    // MARK: - 1. Reading Home Bento (Locked Layout: Paths 2×1, Masters 1×2 | Curated 1×2, Find 2×1)

    private var homeBentoBody: some View {
        let rowH = homeRowHeight
        let tallH = rowH * 2 + bentoGap

        return VStack(spacing: bentoGap) {
            // Row 1 (2×1): Paths
            pathsTile
                .frame(maxWidth: .infinity)
                .frame(height: rowH)

            // Rows 2–3: Masters (1×2) | Curated (1×2)
            HStack(spacing: bentoGap) {
                mastersTile
                    .frame(maxWidth: .infinity)
                    .frame(height: tallH)

                curatedTile
                    .frame(maxWidth: .infinity)
                    .frame(height: tallH)
            }

            // Row 4 (2×1): Find a Book by Question
            findBookChatCard
                .frame(maxWidth: .infinity)
                .frame(minHeight: rowH)
        }
    }

    private var pathsTile: some View {
        let activePath = ReadingCatalog.paths[pathIndex % ReadingCatalog.paths.count]
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("Paths")
                    .keisakuFont(17, tracking: .text)
                    .foregroundStyle(Color.keisakuText)
                Spacer(minLength: 4)
                Text(activePath.signature)
                    .keisakuFont(11, tracking: .text)
                    .foregroundStyle(Color.keisakuSub)
                    .lineLimit(1)
            }

            KeisakuDivider()

            ReadingPathsRoller(
                paths: ReadingCatalog.paths,
                selectedIndex: $pathIndex
            ) { selected in
                openWiki(.from(path: selected), pushHistory: false)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(bentoPad)
        .background(
            Color.keisakuCard,
            in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
        )
    }

    private var mastersTile: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Masters")
                    .keisakuFont(17, tracking: .text)
                    .foregroundStyle(Color.keisakuText)
                Spacer()
            }

            KeisakuDivider()

            ReadingMastersRoller(
                masters: ReadingCatalog.masters,
                selectedIndex: $masterIndex
            ) { selected in
                openWiki(.from(master: selected), pushHistory: false)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(bentoPad)
        .background(
            Color.keisakuCard,
            in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
        )
    }

    private var curatedTile: some View {
        let books = ReadingCatalog.curatedBooks
        let activeBook = books[curatedIndex % books.count]

        return VStack(spacing: 8) {
            HStack {
                Text("Books")
                    .keisakuFont(17, tracking: .text)
                    .foregroundStyle(Color.keisakuText)
                Spacer()
            }

            KeisakuDivider()

            // Books positioned cleanly upward, bleeding edge-to-edge horizontally inside card
            ReadingBookshelfRoller(
                books: books,
                selectedIndex: $curatedIndex,
                isLarge: false
            ) { tappedIndex in
                openDetail(
                    ReadingSelection(
                        kind: .curated,
                        title: "Books",
                        subtitle: "\(books.count) books",
                        books: books,
                        initialBookIndex: tappedIndex
                    )
                )
            }
            .padding(.horizontal, -bentoPad)
            .onChange(of: curatedIndex) { _, _ in
                curatedActiveChapter = nil
            }

            KeisakuDivider()

            // Scrollable chapters list below each book (no default yellow on chapter 1)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 2) {
                    ForEach(Array(activeBook.chapters.enumerated()), id: \.offset) { idx, title in
                        Button {
                            curatedActiveChapter = idx
                        } label: {
                            HStack(spacing: 7) {
                                Text(String(format: "%02d", idx + 1))
                                    .keisakuFont(9.5, tracking: .number)
                                    .foregroundStyle(curatedActiveChapter == idx ? Color.keisakuAccent : Color.keisakuSub)
                                    .monospacedDigit()
                                    .frame(minWidth: 16, alignment: .leading)

                                Text(title)
                                    .keisakuFont(11, tracking: .number)
                                    .foregroundStyle(curatedActiveChapter == idx ? Color.keisakuAccent : Color.keisakuText)
                                    .lineLimit(1)

                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if idx < activeBook.chapters.count - 1 {
                            Rectangle()
                                .fill(Color.white.opacity(0.035))
                                .frame(height: 1)
                        }
                    }
                }
                .padding(.bottom, 10)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(bentoPad)
        .background(
            Color.keisakuCard,
            in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
        )
        .clipShape(RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous))
    }

    private var findBookChatCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField(
                    "",
                    text: $findQuestion,
                    prompt: Text("Find a book by question.")
                        .foregroundColor(Color.keisakuText.opacity(0.92))
                )
                .keisakuFont(15.5, tracking: .text)
                .foregroundStyle(Color.keisakuText)
                .focused($isInputFocused)
                .submitLabel(.send)
                .onSubmit { submitFindBook() }

                Button {
                    submitFindBook()
                } label: {
                    ZStack {
                        Circle()
                            .strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth)
                        if isFindingBook {
                            ProgressView()
                                .tint(Color.keisakuAccent)
                                .scaleEffect(0.65)
                        } else {
                            Image(systemName: "arrow.right")
                                .font(.system(size: 11, weight: .light))
                                .foregroundStyle(Color.keisakuAccent)
                        }
                    }
                    .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .disabled(isFindingBook)
            }

            if let findReply, !findReply.isEmpty {
                Text(findReply)
                    .keisakuFont(11.5, tracking: .number)
                    .foregroundStyle(Color.keisakuText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.keisakuCardOff, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
                    )
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                Button {
                    findScopeIndex = (findScopeIndex + 1) % findScopes.count
                } label: {
                    HStack(spacing: 5) {
                        Text(findScopes[findScopeIndex])
                            .keisakuFont(11, tracking: .text)
                            .foregroundStyle(Color.keisakuSub)
                        KeisakuChevron(color: Color.keisakuSub)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth)
                    )
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                Text("AI Librarian · Keisaku Archive")
                    .keisakuFont(9.5, tracking: .number)
                    .foregroundStyle(Color.keisakuSub)
                    .lineLimit(1)
            }
        }
        .padding(bentoPad)
        .background(
            Color.keisakuCard,
            in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                .strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth)
        )
    }

    // MARK: - 2. Selection Detail Screen (Path / Master / Curated)

    private func detailBody(selection: ReadingSelection) -> some View {
        let books = selection.books
        let safeIdx = books.isEmpty ? 0 : ((detailBookIndex % books.count) + books.count) % books.count
        let activeBook = books.isEmpty ? ReadingCatalog.curatedBooks[0] : books[safeIdx]

        return VStack(spacing: bentoGap) {
            // Main Detail Card: Bigger 2:3 Book Scroller + Scrollable Chapters + Summarise / Study / Random
            VStack(spacing: 10) {
                ReadingBookshelfRoller(
                    books: books,
                    selectedIndex: $detailBookIndex,
                    isLarge: true
                )
                .padding(.horizontal, -bentoPad)
                .onChange(of: detailBookIndex) { _, _ in
                    detailActiveChapter = nil
                }

                KeisakuDivider()

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 2) {
                        ForEach(Array(activeBook.chapters.enumerated()), id: \.offset) { idx, title in
                            Button {
                                detailActiveChapter = idx
                            } label: {
                                HStack(spacing: 8) {
                                    Text(String(format: "%02d", idx + 1))
                                        .keisakuFont(10.5, tracking: .number)
                                        .foregroundStyle(detailActiveChapter == idx ? Color.keisakuAccent : Color.keisakuSub)
                                        .monospacedDigit()
                                        .frame(minWidth: 20, alignment: .leading)

                                    Text(title)
                                        .keisakuFont(12.5, tracking: .number)
                                        .foregroundStyle(detailActiveChapter == idx ? Color.keisakuAccent : Color.keisakuText)
                                        .lineLimit(1)

                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if idx < activeBook.chapters.count - 1 {
                                Rectangle()
                                    .fill(Color.white.opacity(0.035))
                                    .frame(height: 1)
                            }
                        }
                    }
                    .padding(.bottom, 10)
                }
                .frame(maxHeight: .infinity)

                // Action Row: Summarise (yellow) · Study (grey) · Random Circle (flush right)
                HStack(spacing: KeisakuStyle.dockGap) {
                    Button {
                        openSummarise(book: activeBook, parent: selection)
                    } label: {
                        Text("Summarise")
                            .keisakuFont(17, tracking: .text)
                            .foregroundStyle(Color.keisakuAccent)
                            .padding(.horizontal, 22)
                            .frame(height: KeisakuStyle.dockHeight)
                            .background(Color.keisakuCard, in: Capsule())
                            .overlay(
                                Capsule()
                                    .strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth)
                            )
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 0)

                    Button {
                        openStudy(book: activeBook, parent: selection)
                    } label: {
                        Text("Study")
                            .keisakuFont(17, tracking: .text)
                            .foregroundStyle(Color.keisakuText)
                            .padding(.horizontal, 22)
                            .frame(height: KeisakuStyle.dockHeight)
                            .background(Color.keisakuCard, in: Capsule())
                            .overlay(
                                Capsule()
                                    .strokeBorder(Color.keisakuText, lineWidth: KeisakuStyle.strokeWidth)
                            )
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 0)

                    Button {
                        pickRandomBook(count: books.count)
                    } label: {
                        ZStack {
                            Circle()
                                .fill(Color.keisakuCard)
                            Circle()
                                .strokeBorder(Color.keisakuText, lineWidth: KeisakuStyle.strokeWidth)
                            ReadingShuffleIcon(size: 20)
                                .foregroundStyle(Color.keisakuText)
                        }
                        .frame(width: KeisakuStyle.dockHeight, height: KeisakuStyle.dockHeight)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(bentoPad)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                Color.keisakuCard,
                in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                    .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
            )
            .clipShape(RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous))

            // Bottom Book Prompt Card
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    TextField(
                        "",
                        text: $detailPrompt,
                        prompt: Text("Type your prompt.")
                            .foregroundColor(Color.keisakuText.opacity(0.92))
                    )
                    .keisakuFont(15, tracking: .text)
                    .foregroundStyle(Color.keisakuText)
                    .focused($isInputFocused)
                    .submitLabel(.send)
                    .onSubmit { submitDetailPrompt(book: activeBook) }

                    Button {
                        submitDetailPrompt(book: activeBook)
                    } label: {
                        ZStack {
                            Circle()
                                .strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth)
                            if isDetailPromptLoading {
                                ProgressView()
                                    .tint(Color.keisakuAccent)
                                    .scaleEffect(0.65)
                            } else {
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 11, weight: .light))
                                    .foregroundStyle(Color.keisakuAccent)
                            }
                        }
                        .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                    .disabled(isDetailPromptLoading)
                }

                if let detailPromptReply, !detailPromptReply.isEmpty {
                    Text(detailPromptReply)
                        .keisakuFont(11.5, tracking: .number)
                        .foregroundStyle(Color.keisakuText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.keisakuCardOff, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
                        )
                }

                HStack(spacing: 8) {
                    Text(activeBook.title)
                        .keisakuFont(11, tracking: .text)
                        .foregroundStyle(Color.keisakuSub)
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth)
                        )

                    Spacer(minLength: 4)

                    Text("Prompt selected book")
                        .keisakuFont(9.5, tracking: .number)
                        .foregroundStyle(Color.keisakuSub)
                }
            }
            .padding(bentoPad)
            .background(
                Color.keisakuCard,
                in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                    .strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth)
            )
        }
        .frame(height: contentBudgetHeight)
    }

    // MARK: - 3. Summarise Chat Screen

    private func summariseBody(book: ReadingBook) -> some View {
        VStack(spacing: bentoGap) {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(chatMessages) { msg in
                            if msg.role == .assistant {
                                VStack(alignment: .leading, spacing: 5) {
                                    if let tag = msg.tag {
                                        Text(tag.uppercased())
                                            .keisakuFont(8.5, tracking: .micro)
                                            .foregroundStyle(Color.keisakuAccent)
                                    }
                                    Text(msg.text)
                                        .keisakuFont(13, tracking: .number)
                                        .foregroundStyle(Color.keisakuText)
                                        .lineSpacing(4)
                                }
                                .padding(.leading, 10)
                                .overlay(alignment: .leading) {
                                    Rectangle()
                                        .fill(Color.keisakuAccent.opacity(0.55))
                                        .frame(width: KeisakuStyle.strokeWidth)
                                }
                                .id(msg.id)
                            } else {
                                HStack {
                                    Spacer(minLength: 36)
                                    Text(msg.text)
                                        .keisakuFont(13, tracking: .number)
                                        .foregroundStyle(Color.keisakuText)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(
                                            Color.keisakuCardOff,
                                            in: UnevenRoundedRectangle(
                                                topLeadingRadius: 16,
                                                bottomLeadingRadius: 16,
                                                bottomTrailingRadius: 4,
                                                topTrailingRadius: 16,
                                                style: .continuous
                                            )
                                        )
                                        .overlay(
                                            UnevenRoundedRectangle(
                                                topLeadingRadius: 16,
                                                bottomLeadingRadius: 16,
                                                bottomTrailingRadius: 4,
                                                topTrailingRadius: 16,
                                                style: .continuous
                                            )
                                            .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
                                        )
                                }
                                .id(msg.id)
                            }
                        }

                        if isChatLoading {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .tint(Color.keisakuAccent)
                                    .scaleEffect(0.75)
                                Text("Contemplating…")
                                    .keisakuFont(11.5, tracking: .text)
                                    .foregroundStyle(Color.keisakuSub)
                            }
                            .padding(.leading, 10)
                            .id("chat-loading")
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onChange(of: chatMessages.count) { _, _ in
                    if let last = chatMessages.last {
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }
            .padding(bentoPad)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                Color.keisakuCard,
                in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                    .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
            )

            // Bottom Follow-Up Input Card
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    TextField(
                        "",
                        text: $chatInput,
                        prompt: Text("Continue the conversation.")
                            .foregroundColor(Color.keisakuText.opacity(0.92))
                    )
                    .keisakuFont(15, tracking: .text)
                    .foregroundStyle(Color.keisakuText)
                    .focused($isInputFocused)
                    .submitLabel(.send)
                    .onSubmit { sendChatFollowUp(book: book) }

                    Button {
                        sendChatFollowUp(book: book)
                    } label: {
                        ZStack {
                            Circle()
                                .strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth)
                            Image(systemName: "arrow.right")
                                .font(.system(size: 11, weight: .light))
                                .foregroundStyle(Color.keisakuAccent)
                        }
                        .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                    .disabled(isChatLoading)
                }

                HStack {
                    Text("Summarise")
                        .keisakuFont(11, tracking: .text)
                        .foregroundStyle(Color.keisakuSub)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth)
                        )
                    Spacer()
                    Text("Keisaku Archive Agent")
                        .keisakuFont(9.5, tracking: .number)
                        .foregroundStyle(Color.keisakuSub)
                }
            }
            .padding(bentoPad)
            .background(
                Color.keisakuCard,
                in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                    .strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth)
            )
        }
        .frame(height: contentBudgetHeight)
    }

    // MARK: - 4. Study Voice Mode Screen (Big Flowing Subtitles)

    private func studyBody(book: ReadingBook) -> some View {
        VStack(spacing: bentoGap) {
            VStack(spacing: 10) {
                HStack {
                    Text("\(String(format: "%02d", min(narrator.activeIndex + 1, max(1, narrator.lines.count)))) / \(String(format: "%02d", max(1, narrator.lines.count))) · VOICE STUDY")
                        .keisakuFont(9.5, tracking: .micro)
                        .foregroundStyle(Color.keisakuSub)
                        .monospacedDigit()
                    Spacer()
                    HStack(spacing: 3) {
                        ForEach(0..<4, id: \.self) { i in
                            Capsule()
                                .fill(narrator.isPlaying ? Color.keisakuAccent : Color.keisakuSub)
                                .frame(width: 1.5, height: narrator.isPlaying ? CGFloat([7, 13, 9, 11][i]) : 4)
                                .animation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true).delay(Double(i) * 0.12), value: narrator.isPlaying)
                        }
                    }
                    .frame(height: 14)
                }

                KeisakuDivider()

                if isStudyLoading {
                    Spacer()
                    VStack(spacing: 10) {
                        ProgressView()
                            .tint(Color.keisakuAccent)
                        Text("Preparing spoken contemplation…")
                            .keisakuFont(14, tracking: .text)
                            .foregroundStyle(Color.keisakuSub)
                    }
                    Spacer()
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 20) {
                                ForEach(Array(narrator.lines.enumerated()), id: \.offset) { idx, line in
                                    let isActive = idx == narrator.activeIndex
                                    let isPast = idx < narrator.activeIndex

                                    Button {
                                        narrator.jump(to: idx, autoPlay: true)
                                    } label: {
                                        Text(line)
                                            .keisakuFont(21, tracking: .number)
                                            .foregroundStyle(isActive ? Color.keisakuAccent : Color.keisakuSub)
                                            .opacity(isActive ? 1.0 : (isPast ? 0.24 : 0.38))
                                            .scaleEffect(isActive ? 1.0 : 0.95, anchor: .leading)
                                            .lineSpacing(5)
                                            .multilineTextAlignment(.leading)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .animation(.easeOut(duration: 0.34), value: narrator.activeIndex)
                                    }
                                    .buttonStyle(.plain)
                                    .id(idx)
                                }
                            }
                            .padding(.top, 46)
                            .padding(.bottom, 110)
                        }
                        .mask(
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0.0),
                                    .init(color: .black, location: 0.16),
                                    .init(color: .black, location: 0.78),
                                    .init(color: .clear, location: 1.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .onChange(of: narrator.activeIndex) { _, newIdx in
                            withAnimation(.easeInOut(duration: 0.4)) {
                                proxy.scrollTo(newIdx, anchor: .center)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                Color.keisakuCard,
                in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                    .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
            )

            // Bottom Minimalist Voice Controls
            HStack {
                Button {
                    narrator.cycleSpeed()
                } label: {
                    Text(narrator.speedLabel)
                        .keisakuFont(11, tracking: .number)
                        .foregroundStyle(Color.keisakuSub)
                        .monospacedDigit()
                        .padding(.horizontal, 10)
                        .frame(minWidth: 46)
                        .frame(height: 30)
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.keisakuStrokeMuted, lineWidth: KeisakuStyle.strokeWidth)
                        )
                }
                .buttonStyle(.plain)

                Spacer()

                HStack(spacing: 14) {
                    Button {
                        narrator.previousLine()
                    } label: {
                        ZStack {
                            Circle()
                                .strokeBorder(Color.keisakuStrokeMuted, lineWidth: KeisakuStyle.strokeWidth)
                            KeisakuChevron(color: Color.keisakuSub)
                                .rotationEffect(.degrees(90))
                        }
                        .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)

                    Button {
                        narrator.togglePlayPause()
                    } label: {
                        ZStack {
                            Circle()
                                .strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth)
                            Image(systemName: narrator.isPlaying ? "pause" : "play")
                                .font(.system(size: 16, weight: .light))
                                .foregroundStyle(Color.keisakuAccent)
                        }
                        .frame(width: 52, height: 52)
                    }
                    .buttonStyle(.plain)

                    Button {
                        narrator.nextLine()
                    } label: {
                        ZStack {
                            Circle()
                                .strokeBorder(Color.keisakuStrokeMuted, lineWidth: KeisakuStyle.strokeWidth)
                            KeisakuChevron(color: Color.keisakuSub)
                                .rotationEffect(.degrees(-90))
                        }
                        .frame(width: 34, height: 34)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Button {
                    narrator.toggleMute()
                } label: {
                    ZStack {
                        Circle()
                            .strokeBorder(narrator.isMuted ? Color.keisakuStrokeMuted : Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth)
                        Image(systemName: narrator.isMuted ? "speaker.slash" : "speaker.wave.2")
                            .font(.system(size: 13, weight: .light))
                            .foregroundStyle(narrator.isMuted ? Color.keisakuSub : Color.keisakuAccent)
                    }
                    .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(
                Color.keisakuCard,
                in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                    .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
            )
        }
        .frame(height: contentBudgetHeight)
    }

    // MARK: - Actions & Live Cloudflare AI Calls

    private func openDetail(_ selection: ReadingSelection, returnWiki: WikiTarget? = nil) {
        isInputFocused = false
        detailReturnWiki = returnWiki
        detailBookIndex = selection.initialBookIndex
        detailActiveChapter = nil
        detailPrompt = ""
        detailPromptReply = nil
        withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
            screen = .detail(selection)
        }
    }

    private func pickRandomBook(count: Int) {
        guard count > 1 else { return }
        let current = ((detailBookIndex % count) + count) % count
        let offset = Int.random(in: 1..<count)
        withAnimation(.interpolatingSpring(stiffness: 180, damping: 22)) {
            detailBookIndex = (current + offset) % count
        }
    }

    private func submitFindBook() {
        let q = findQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !isFindingBook else { return }
        findQuestion = ""
        isInputFocused = false
        isFindingBook = true
        findReply = "Searching archive…"

        let scope = findScopes[findScopeIndex]
        Task {
            do {
                let rec = try await KeisakuAIService.shared.findBook(
                    question: q,
                    scope: scope,
                    catalog: ReadingCatalog.curatedBooks
                )
                await MainActor.run {
                    if !rec.title.isEmpty {
                        findReply = "\(rec.title) · \(rec.author) — \(rec.reason)"
                    } else {
                        findReply = rec.reason
                    }
                    isFindingBook = false
                }
            } catch {
                await MainActor.run {
                    findReply = "Error: \(error.localizedDescription)"
                    isFindingBook = false
                }
            }
        }
    }

    private func submitDetailPrompt(book: ReadingBook) {
        let q = detailPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !isDetailPromptLoading else { return }
        detailPrompt = ""
        isInputFocused = false
        isDetailPromptLoading = true
        detailPromptReply = "Consulting archive…"

        Task {
            do {
                let reply = try await KeisakuAIService.shared.summarise(
                    book: book,
                    messages: [KeisakuChatMessage(role: .user, text: q)]
                )
                await MainActor.run {
                    detailPromptReply = reply
                    isDetailPromptLoading = false
                }
            } catch {
                await MainActor.run {
                    detailPromptReply = "Error: \(error.localizedDescription)"
                    isDetailPromptLoading = false
                }
            }
        }
    }

    private func openSummarise(book: ReadingBook, parent: ReadingSelection) {
        isInputFocused = false
        narrator.stop()
        chatMessages = []
        chatInput = ""
        isChatLoading = true
        withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
            screen = .summarise(book, parent: parent)
        }

        Task {
            do {
                let summary = try await KeisakuAIService.shared.summarise(book: book, messages: [])
                await MainActor.run {
                    chatMessages.append(KeisakuChatMessage(role: .assistant, text: summary, tag: "Summary"))
                    isChatLoading = false
                }
            } catch {
                await MainActor.run {
                    chatMessages.append(KeisakuChatMessage(role: .assistant, text: error.localizedDescription, tag: "Error"))
                    isChatLoading = false
                }
            }
        }
    }

    private func sendChatFollowUp(book: ReadingBook) {
        let q = chatInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !isChatLoading else { return }
        chatInput = ""
        chatMessages.append(KeisakuChatMessage(role: .user, text: q))
        isChatLoading = true

        let history = chatMessages
        Task {
            do {
                let reply = try await KeisakuAIService.shared.summarise(book: book, messages: history)
                await MainActor.run {
                    chatMessages.append(KeisakuChatMessage(role: .assistant, text: reply, tag: book.author))
                    isChatLoading = false
                }
            } catch {
                await MainActor.run {
                    chatMessages.append(KeisakuChatMessage(role: .assistant, text: error.localizedDescription, tag: "Error"))
                    isChatLoading = false
                }
            }
        }
    }

    private func openStudy(book: ReadingBook, parent: ReadingSelection) {
        isInputFocused = false
        narrator.stop()
        isStudyLoading = true
        withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
            screen = .study(book, parent: parent)
        }

        let selectedChapter: String? = {
            if let idx = detailActiveChapter, book.chapters.indices.contains(idx) {
                return book.chapters[idx]
            }
            return nil
        }()

        Task {
            do {
                let lines = try await KeisakuAIService.shared.studyScript(book: book, chapter: selectedChapter)
                await MainActor.run {
                    isStudyLoading = false
                    narrator.load(lines: lines, autoPlay: true)
                }
            } catch {
                await MainActor.run {
                    isStudyLoading = false
                    narrator.load(lines: ["Unable to reach Study narrator: \(error.localizedDescription)"], autoPlay: false)
                }
            }
        }
    }

    // MARK: - 5. Path & Master Knowledge Feed (Wikipedia + Obsidian Bento Digital Mind)

    private func wikiShows(_ tags: [WikiFilterTag]) -> Bool {
        wikiActiveTag == .all || tags.contains(wikiActiveTag)
    }

    private func wikiBody(target: WikiTarget) -> some View {
        let isMaster = target.kind == .master
        let wiki = ReadingWikiCatalog.entry(for: target)
        let books = target.books.isEmpty ? ReadingCatalog.curatedBooks : target.books

        return VStack(spacing: bentoGap) {
            // Horizontal Obsidian-style #tag filter bar
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(WikiFilterTag.allCases) { tag in
                        let isActive = wikiActiveTag == tag
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                wikiActiveTag = tag
                            }
                        } label: {
                            Text(tag.label)
                                .keisakuFont(11, tracking: .number)
                                .foregroundStyle(isActive ? Color.keisakuAccent : Color.keisakuSub)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(
                                    isActive ? Color.keisakuAccent.opacity(0.06) : Color.clear,
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(
                                            isActive ? Color.keisakuAccent : Color.keisakuStrokeMuted,
                                            lineWidth: KeisakuStyle.strokeWidth
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }

            // 1. Overview (2×1 full width)
            if wikiShows([.teachings, .history]) {
                wikiCard(title: "Overview", tag: target.subtitle.isEmpty ? (isMaster ? "MASTER" : "PATH") : target.subtitle) {
                    Text(wiki.overview)
                        .keisakuFont(12.5, tracking: .text)
                        .foregroundStyle(Color.keisakuText)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)

                    WikiFlowLayout(spacing: 6) {
                        ForEach(wiki.tags, id: \.self) { tg in
                            Button {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    wikiActiveTag = .teachings
                                }
                            } label: {
                                Text("#\(tg)")
                                    .keisakuFont(10, tracking: .number)
                                    .foregroundStyle(Color.keisakuSub)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.keisakuCardOff, in: Capsule())
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // 2. Time Period / Lifespan (1×1) + Locations (1×1)
            if wikiShows([.history, .places]) {
                HStack(alignment: .top, spacing: bentoGap) {
                    wikiCard(title: isMaster ? "Lifespan" : "Time Period") {
                        Text(wiki.periodBig)
                            .keisakuFont(21, tracking: .number)
                            .foregroundStyle(Color.keisakuAccent)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)

                        Text(wiki.periodSub)
                            .keisakuFont(11, tracking: .text)
                            .foregroundStyle(Color.keisakuSub)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)

                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    wikiCard(title: "Locations") {
                        WikiFlowLayout(spacing: 5) {
                            ForEach(wiki.locations, id: \.self) { loc in
                                Text(loc)
                                    .keisakuFont(11, tracking: .text)
                                    .foregroundStyle(Color.keisakuSub)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
                                    )
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .fixedSize(horizontal: false, vertical: true)
            }

            // 3. Core Teachings (2×1 full width)
            if wikiShows([.teachings]) {
                wikiCard(title: "Core Teachings", tag: "#TEACHINGS") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(wiki.teachings.enumerated()), id: \.element.id) { idx, pt in
                            if idx > 0 { KeisakuDivider() }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(pt.title)
                                    .keisakuFont(13, tracking: .text)
                                    .foregroundStyle(Color.keisakuText)
                                Text(pt.desc)
                                    .keisakuFont(11.5, tracking: .text)
                                    .foregroundStyle(Color.keisakuSub)
                                    .lineSpacing(3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }

            // 4. History & Lineage / Life & Timeline (2×1 full width)
            if wikiShows([.history]) {
                wikiCard(title: isMaster ? "Life & Timeline" : "History & Lineage", tag: "#HISTORY") {
                    VStack(alignment: .leading, spacing: 11) {
                        ForEach(wiki.history) { h in
                            HStack(alignment: .top, spacing: 10) {
                                VStack(spacing: 0) {
                                    Circle()
                                        .fill(Color.keisakuAccent)
                                        .frame(width: 5, height: 5)
                                        .padding(.top, 5)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(h.year)
                                        .keisakuFont(10.5, tracking: .number)
                                        .foregroundStyle(Color.keisakuAccent)
                                        .monospacedDigit()
                                    Text(h.text)
                                        .keisakuFont(11.5, tracking: .text)
                                        .foregroundStyle(Color.keisakuText)
                                        .lineSpacing(3)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    .padding(.leading, 8)
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(Color.keisakuDivider)
                            .frame(width: KeisakuStyle.strokeWidth)
                            .padding(.leading, 2)
                    }
                }
            }

            // 5. Masters / Paths (1×1 — clickable traversal) + Students (1×1)
            if wikiShows([.lineage]) {
                HStack(alignment: .top, spacing: bentoGap) {
                    wikiCard(title: isMaster ? "Paths" : "Masters") {
                        WikiFlowLayout(spacing: 5) {
                            ForEach(wiki.linkedEntities, id: \.self) { entityName in
                                Button {
                                    if isMaster {
                                        if let found = ReadingCatalog.paths.first(where: { $0.name == entityName }) {
                                            openWiki(.from(path: found), pushHistory: true)
                                        }
                                    } else {
                                        if let found = ReadingCatalog.masters.first(where: { $0.name == entityName }) {
                                            openWiki(.from(master: found), pushHistory: true)
                                        }
                                    }
                                } label: {
                                    Text(entityName)
                                        .keisakuFont(11, tracking: .text)
                                        .foregroundStyle(Color.keisakuText)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(Color.keisakuStrokeMuted, lineWidth: KeisakuStyle.strokeWidth)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    wikiCard(title: "Students") {
                        WikiFlowLayout(spacing: 5) {
                            ForEach(wiki.students, id: \.self) { student in
                                Text(student)
                                    .keisakuFont(11, tracking: .text)
                                    .foregroundStyle(Color.keisakuSub)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
                                    )
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .fixedSize(horizontal: false, vertical: true)
            }

            // 6. Books (2×1 horizontal large collapsing bookshelf — title "Books", no categories/chapters)
            if wikiShows([.books]) {
                wikiCard(title: "Books") {
                    ReadingBookshelfRoller(
                        books: books,
                        selectedIndex: $wikiBookIndex,
                        isLarge: true
                    ) { tappedIndex in
                        openDetail(
                            ReadingSelection(
                                kind: isMaster ? .master : .path,
                                title: target.name,
                                subtitle: target.subtitle,
                                books: books,
                                initialBookIndex: tappedIndex
                            ),
                            returnWiki: target
                        )
                    }
                    .padding(.horizontal, -bentoPad)
                }
            }

            // 7. Impact & Influence / Legacy (2×1 full width)
            if wikiShows([.impact]) {
                wikiCard(title: isMaster ? "Impact & Legacy" : "Impact & Influence", tag: "#IMPACT") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(wiki.impact.enumerated()), id: \.element.id) { idx, im in
                            if idx > 0 { KeisakuDivider() }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(im.title)
                                    .keisakuFont(13, tracking: .text)
                                    .foregroundStyle(Color.keisakuText)
                                Text(im.desc)
                                    .keisakuFont(11.5, tracking: .text)
                                    .foregroundStyle(Color.keisakuSub)
                                    .lineSpacing(3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }

            // 8. Connected Mind (Interactive Graph Preview)
            if wikiShows([.graph]) {
                wikiCard(title: "Connected Mind", tag: "GRAPH PREVIEW") {
                    wikiGraphView(centerName: target.name, links: wiki.graphLinks)

                    Text("Tap any connected Path or Master node to traverse the graph.")
                        .keisakuFont(11, tracking: .text)
                        .foregroundStyle(Color.keisakuSub)
                }
            }
        }
        .padding(.bottom, 12)
    }

    private func wikiCard<Content: View>(
        title: String,
        tag: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text(title)
                    .keisakuFont(14.5, tracking: .text)
                    .foregroundStyle(Color.keisakuText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let tag, !tag.isEmpty {
                    Text(tag.uppercased())
                        .keisakuFont(9, tracking: .micro)
                        .foregroundStyle(Color.keisakuSub.opacity(0.8))
                        .lineLimit(1)
                }
            }

            KeisakuDivider()

            content()
        }
        .padding(bentoPad)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.keisakuCard,
            in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
        )
    }

    private func wikiGraphView(centerName: String, links: [WikiGraphLink]) -> some View {
        let normalizedCoords: [(CGFloat, CGFloat)] = [
            (0.16, 0.24),
            (0.84, 0.24),
            (0.14, 0.77),
            (0.50, 0.86),
            (0.85, 0.75)
        ]
        let visibleLinks = Array(links.prefix(5))

        return GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let center = CGPoint(x: w * 0.5, y: h * 0.5)

            ZStack {
                // Edges
                Canvas { ctx, _ in
                    for i in 0..<visibleLinks.count {
                        let pt = CGPoint(x: w * normalizedCoords[i].0, y: h * normalizedCoords[i].1)
                        var line = Path()
                        line.move(to: center)
                        line.addLine(to: pt)
                        ctx.stroke(line, with: .color(Color.white.opacity(0.12)), lineWidth: KeisakuStyle.strokeWidth)
                    }
                }

                // Center active node
                VStack(spacing: 4) {
                    Text(centerName)
                        .keisakuFont(11, tracking: .text)
                        .foregroundStyle(Color.keisakuAccent)
                        .lineLimit(1)
                    Circle()
                        .fill(Color.keisakuCardOff)
                        .frame(width: 16, height: 16)
                        .overlay(Circle().strokeBorder(Color.keisakuAccent, lineWidth: 1.2))
                }
                .position(x: center.x, y: center.y - 8)

                // Linked satellite nodes
                ForEach(Array(visibleLinks.enumerated()), id: \.element.id) { i, link in
                    let pt = CGPoint(x: w * normalizedCoords[i].0, y: h * normalizedCoords[i].1)
                    let isNavigable = link.kind == .path || link.kind == .master

                    Button {
                        if link.kind == .path, let p = ReadingCatalog.paths.first(where: { $0.name == link.label }) {
                            openWiki(.from(path: p), pushHistory: true)
                        } else if link.kind == .master, let m = ReadingCatalog.masters.first(where: { $0.name == link.label }) {
                            openWiki(.from(master: m), pushHistory: true)
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Text(link.label)
                                .keisakuFont(9.5, tracking: .text)
                                .foregroundStyle(Color.keisakuText)
                                .lineLimit(1)
                            Circle()
                                .fill(Color.keisakuCardOff)
                                .frame(width: 11, height: 11)
                                .overlay(
                                    Circle().strokeBorder(
                                        isNavigable ? Color.keisakuAccent : Color.keisakuStrokeMuted,
                                        lineWidth: KeisakuStyle.strokeWidth
                                    )
                                )
                        }
                        .padding(6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!isNavigable)
                    .position(x: pt.x, y: pt.y - 6)
                }
            }
        }
        .frame(height: 140)
        .background(Color.keisakuCardOff, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
        )
    }
}

/// Lightweight wrapping flow layout for Knowledge Feed entity & tag chips.
private struct WikiFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowH: CGFloat = 0

        for sub in subviews {
            let sz = sub.sizeThatFits(.unspecified)
            if x + sz.width > maxW && x > 0 {
                x = 0
                y += rowH + spacing
                rowH = 0
            }
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
        return CGSize(width: proposal.width ?? x, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowH: CGFloat = 0

        for sub in subviews {
            let sz = sub.sizeThatFits(.unspecified)
            if x + sz.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowH + spacing
                rowH = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
    }
}

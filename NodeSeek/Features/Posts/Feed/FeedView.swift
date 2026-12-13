import NodeSeekCore
import NodeSeekClient
import SwiftUI

struct FeedView: View {
    var isSearch = false
    var recommended = false
    var isLinkedPage = false
    var selectedPostID: Int? = nil
    let scrollToTopRequest: UUID?
    private let zoomPresenter: FeedZoomPresenter?
    @Environment(\.openPost) private var openPost
    @Environment(\.openMemberDestination) private var openMember
    @Environment(AccountSession.self) private var account
    @Environment(\.readRecoveryID) private var readRecoveryID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if targetEnvironment(macCatalyst)
    @Environment(MacToolbarModel.self) private var macToolbar: MacToolbarModel?
    #endif
    @AppStorage("showsBlockedContent") private var showsBlocked = false
    private var categories: CategoryStore { account.categories }
    /// The list column's width, which the Mac toolbar search field follows.
    @State private var listWidth: CGFloat = 0
    @State private var posts: [PostSummary] = []
    @State private var pinnedPosts: [PostSummary] = []
    @State private var category = ""
    @State private var sort = FeedSort.replyTime
    @State private var query = ""
    @State private var submittedQuery = ""
    @State private var page = 1
    @State private var hasNextPage = false
    @State private var isLoading = true
    @State private var isLoadingMore = false
    @State private var error: LoadFailure?
    @State private var nextPageError: LoadFailure?
    @State private var showsVerification = false
    @State private var showsSignIn = false
    @State private var collectionError: (postID: Int, collected: Bool, revision: Int, message: String)?
    @State private var showsCollectionError = false
    @State private var refreshID = UUID()
    @State private var loadID = UUID()
    @State private var loadedKey: SiteRequestKey?
    @State private var loadedRefreshID: UUID?
    @State private var showsCategories = false
    @State private var showsPinnedPosts = false
    /// Which pinned post the opened carousel is showing, for the dots inside the bar.
    @State private var pinnedCurrentID: Int?
    /// Keep the reader's current rows until they return to the top.
    @State private var pendingRefresh: (request: String, result: FeedPage)?
    @State private var isPullRefreshing = false
    @State private var isAtTop = false
    @State private var pinnedBarBottomGlobal: CGFloat?
    @State private var isSearchExpanded = false
    @FocusState private var isSearchFocused: Bool
    @ScaledMetric(relativeTo: .body) private var actionSymbolSize = 20.0
    @State private var showsEditor = false
    @State private var openingNewPost = false
    @State private var newPostError: String?
    @State private var showsNewPostError = false

    init(
        isSearch: Bool = false,
        recommended: Bool = false,
        initialCategory: String = "",
        initialSort: FeedSort = .replyTime,
        initialQuery: String = "",
        isLinkedPage: Bool = false,
        selectedPostID: Int? = nil,
        scrollToTopRequest: UUID? = nil,
        zoomPresenter: FeedZoomPresenter? = nil
    ) {
        self.isSearch = isSearch
        self.recommended = recommended
        self.isLinkedPage = isLinkedPage
        self.selectedPostID = selectedPostID
        self.scrollToTopRequest = scrollToTopRequest
        self.zoomPresenter = zoomPresenter
        _category = State(initialValue:initialCategory)
        let remembered = UserDefaults.standard.string(forKey: Self.sortKey).flatMap(FeedSort.init(rawValue:))
        _sort = State(initialValue: Self.remembersSort(isSearch: isSearch, isLinkedPage: isLinkedPage) ? remembered ?? initialSort : initialSort)
        _query = State(initialValue:initialQuery); _submittedQuery = State(initialValue:initialQuery)
    }

    private static let sortKey = "feed.sort"
    /// The community home keeps the last sort across launches; search and linked pages follow the sort in their link.
    private static func remembersSort(isSearch: Bool, isLinkedPage: Bool) -> Bool { !isSearch && !isLinkedPage }

    private var requestKey: String { "\(showsBlocked)|\(category)|\(sort.rawValue)|\(submittedQuery)|\(refreshID)|\(account.revision)" }
    private var feedKind: String { showsBlocked ? "feed-including-blocked" : "feed" }
    private var firstPageKey: SiteRequestKey {
        account.website.feedKey(route(page: 1), includeBlocked: showsBlocked, viewerID: account.user?.id)
    }
    private var showsSortInCategoryPicker: Bool { !isSearch && !isLinkedPage }
    /// The community home on a Mac keeps New Post and its category in the sidebar and search in the toolbar over the list, not a row above it.
    private var usesMacToolbar: Bool {
        #if targetEnvironment(macCatalyst)
        !isSearch && !isLinkedPage && !recommended
        #else
        false
        #endif
    }

    var body: some View {
        Group {
            if isSearch {
                postList
                    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索帖子")
                    .navigationTitle("搜索")
                    .toolbar(.visible,for:.navigationBar)
                    .hidesTabBarWhenPushed()
            } else if isLinkedPage {
                postList.navigationTitle(recommended ? "推荐阅读" : (categories.items.first { $0.id == category }?.title ?? "社区"))
                    .toolbar(.visible,for:.navigationBar).hidesTabBarWhenPushed()
            } else {
                postList
                    .navigationTitle("社区")
                    .toolbar(.hidden, for: .navigationBar)
            }
        }
        // A stable canvas behind the branch switch: search results and the normal feed are different view
        // trees, and without this the list's system background shows through for a frame at the bottom.
        .background(Color.seekCanvas)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isSearch {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("搜索选项", image: .inkSearchOptions) {
                        searchOptions
                    }
                }
            } else if recommended {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: NodeSeekRoute.recommended(page: 1).url) {
                        Label("分享推荐阅读", image: .inkShareFeatured)
                    }
                }
            }
        }
        // With a sidebar the category heads it under New Post and search sits in the toolbar over the list, filling the
        // strip above it; a narrow window folds the sidebar into a tab bar, so New Post and the category join search there.
        .macToolbar(.sidebar, items: usesMacToolbar && showsMacSidebar ? [macCategoryItem] : [])
        .macToolbar(.leading, items: usesMacToolbar ? (showsMacSidebar ? [macSearchItem] : [macSearchItem, macCategoryItem, macComposeItem]) : [])
        #if targetEnvironment(macCatalyst)
        .onChange(of: macToolbar?.composeRequests) { if usesMacToolbar { openingNewPost = true } }
        #endif
        .onSubmit(of: .search, submitSearch)
        .onChange(of: query) { if query.isEmpty { submittedQuery = "" } }
        .onChange(of: sort) {
            if Self.remembersSort(isSearch: isSearch, isLinkedPage: isLinkedPage) {
                UserDefaults.standard.set(sort.rawValue, forKey: Self.sortKey)
            }
        }
        .modifier(OptionalSystemRefresh(isEnabled: !SeekDevice.isPhone) { await load(reset: true, force: true) })
        .menuRefreshable { await refreshFromMenu() }
        .task(id: requestKey) { await load(reset: true) }
        .task(id: readRecoveryID) {
            guard readRecoveryID > 0, !isLoading, loadedKey == firstPageKey else { return }
            if nextPageError?.canRetryRead == true {
                await load(reset: false, force: true)
            } else if error?.canRetryRead == true {
                await load(reset: true, force: true, recovering: true)
            }
        }
        .task(id: account.revision) { if !recommended { await categories.refresh() } }
        .task(id: openingNewPost) {
            if openingNewPost { await openNewPost() }
        }
        .onDisappear { openingNewPost = false }
        .sheet(isPresented: $showsVerification, onDismiss: { refreshID = UUID() }) { WebsiteView(initialURL: NodeSeekRoute.home.url) }
        .sheet(isPresented: $showsSignIn) { SignInView() }
        .alert("无法打开发帖编辑器", isPresented: $showsNewPostError) {
            Button("重试") { openingNewPost = true }
            Button("取消", role: .cancel) { }
        } message: { Text(newPostError ?? "") }
        .alert("收藏操作未完成", isPresented: $showsCollectionError, presenting: collectionError) { failure in
            Button("重试") {
                guard account.revision == failure.revision else { return }
                Task { await setCollection(failure.collected, for: failure.postID) }
            }
            Button("取消", role: .cancel) { }
        } message: { failure in
            Text(failure.message)
        }
        .sheet(isPresented: $showsCategories) {
            CategoryPicker(selection: $category, sort: showsSortInCategoryPicker ? $sort : nil)
        }
        .sheet(isPresented: $showsEditor) {
            ForumEditorView(request: .init(mode: .newPost, seed: EditorDraft(category: category.isEmpty ? "daily" : category))) { result in
                refreshID = UUID()
                if let redirect = result.redirect, let address = PostAddress(redirect) { openPost(address.summary) }
            }
        }
    }

    @ViewBuilder private var searchOptions: some View {
        NavigationLink(value: AppDestination.memberSearch) { Label("搜索用户", image: .inkFindMember) }
        if let url = googleURL { Link("在 Google 搜索", destination: url) }
    }

    private func submitSearch() {
        submittedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        isSearchFocused = false
    }

    private var searchAnimation: Animation? {
        reduceMotion ? nil : .smooth(duration: 0.25)
    }

    private func openSearch() {
        withAnimation(searchAnimation) {
            isSearchExpanded = true
        }
        // Ask for the keyboard on the next run loop, once the field is enabled, instead of waiting for
        // the expand animation to finish.
        Task { @MainActor in
            await Task.yield()
            guard isSearchExpanded else { return }
            isSearchFocused = true
        }
    }

    private func closeSearch() {
        isSearchFocused = false
        withAnimation(searchAnimation) { isSearchExpanded = false }
        query = ""
        submittedQuery = ""
    }

    private var googleURL: URL? {
        guard !query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return nil }
        var c = URLComponents(string:"https://www.google.com/search")
        c?.queryItems = [URLQueryItem(name:"q",value:"site:www.nodeseek.com " + query)]
        return c?.url
    }

    private enum FeedScrollTarget: Hashable {
        case top
    }

    private var postList: some View {
        ScrollViewReader { proxy in
            feedList
                .onChange(of: scrollToTopRequest) {
                    guard scrollToTopRequest != nil else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                        proxy.scrollTo(FeedScrollTarget.top, anchor: .top)
                    }
                }
        }
    }

    private var feedList: some View {
        let matchesVisibility = loadedKey?.kind == feedKind
        let isSwitchingVisibility = !matchesVisibility && (!isSearch || !submittedQuery.isEmpty)
        let verticalMargin: CGFloat = recommended ? 8 : 6
        let hasPins = matchesVisibility && !pinnedPosts.isEmpty
        let atTop = isAtTop
        return List {
            if let error, hasContent {
                topMargin(visualHeight: verticalMargin)
                // A failed refresh keeps the posts already on screen and notes the problem above them.
                LoadFailureBanner(failure: error, isRetrying: isLoading) { refreshID = UUID() }
                    .listRowInsets(EdgeInsets(top: 4, leading: SeekLayout.gutter, bottom: 6, trailing: SeekLayout.gutter))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            Section {
                if error == nil || !hasContent {
                    topMargin(visualHeight: verticalMargin)
                }
                if matchesVisibility {
                    if SeekDevice.isPhone {
                        // Pinned posts stay folded behind a thin capsule until the reader asks for them.
                        if !pinnedPosts.isEmpty {
                            PinnedPostCapsule(count: pinnedPosts.count, isExpanded: showsPinnedPosts,
                                              currentIndex: pinnedPosts.firstIndex { $0.id == pinnedCurrentID } ?? 0) {
                                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                                    showsPinnedPosts.toggle()
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background {
                                FeedTopBoundary().allowsHitTesting(false)
                                if atTop {
                                    GeometryReader { proxy in
                                        let bottom = proxy.frame(in: .global).maxY
                                        Color.clear
                                            // Returning from a post can reveal the exact same frame.
                                            // Restore it on appearance even if no geometry changed.
                                            .onAppear { recordPinnedBottom(bottom) }
                                            .onChange(of: bottom) { _, value in recordPinnedBottom(value) }
                                    }
                                    .allowsHitTesting(false)
                                }
                            }
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: PostRow.listVerticalInset, leading: 16,
                                                      bottom: PostRow.listVerticalInset, trailing: 16))
                            if showsPinnedPosts {
                                // Opened, the pinned posts swipe sideways; the bar carries their page dots.
                                PinnedPostCarousel(posts: pinnedPosts, card: postButton, showsIndicators: false,
                                                   onPageChange: { pinnedCurrentID = $0 })
                                    .id(loadedKey)
                                    .listRowSeparator(.hidden)
                                    .listRowInsets(EdgeInsets())
                            }
                        }
                    } else if pinnedPosts.count > 1 {
                        PinnedPostCarousel(posts: pinnedPosts, card: postButton)
                            .id(loadedKey)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets())
                    } else if let post = pinnedPosts.first {
                        postRow(post)
                    }
                }
                ForEach(matchesVisibility ? posts : []) { post in
                    postRow(post)
                }
                if (isLoading && !isLoadingMore) || isSwitchingVisibility {
                    // Keep the current list visible while refreshing.
                    if isSwitchingVisibility || (posts.isEmpty && pinnedPosts.isEmpty) {
                        HStack { Spacer(); ProgressView("正在加载"); Spacer() }.listRowSeparator(.hidden)
                    }
                } else if isSearch && submittedQuery.isEmpty {
                    ContentUnavailableView("搜索社区帖子", image: .inkSearchPosts, description: Text("输入标题或关键词。"))
                        .listRowSeparator(.hidden)
                } else if hasNextPage && error == nil && loadedKey == firstPageKey && loadedRefreshID == refreshID {
                    LoadMoreRow(error: nextPageError?.message) {
                        await load(reset: false, force: nextPageError != nil)
                    }
                    .id(page)
                } else if posts.isEmpty && pinnedPosts.isEmpty && error == nil {
                    if recommended {
                        ContentUnavailableView("暂无推荐阅读", image: .inkFeatured, description: Text("下拉刷新以重新获取社区精选主题。"))
                            .listRowSeparator(.hidden)
                    } else {
                        ContentUnavailableView("没有找到帖子", image: .inkNoMatchingPosts, description: Text("换个关键词，或浏览其他版块。"))
                            .listRowSeparator(.hidden)
                    }
                }
            }
            .listRowBackground(Color.clear)
            .listSectionSeparator(.hidden)
        }
        .listStyle(.plain)
        .overlay {
            if let error, !hasContent, !isSwitchingVisibility {
                LoadFailureView(failure: error, isRetrying: isLoading,
                                offersWebsite: account.website.needsWebsite,
                                websiteURL: recommended ? NodeSeekRoute.recommended(page: 1).url : NodeSeekRoute.home.url,
                                retry: { refreshID = UUID() }, verify: { showsVerification = true })
            }
        }
        .seekCanvas(margins: .keepsGutter)
        // Search lives in the top bar, so the list must not move when the keyboard comes and goes.
        // Following the keyboard's safe area is what exposes the system background while it collapses.
        .ignoresSafeArea(.keyboard)
        .contentMargins(.top, scrollToTopRequest == nil ? verticalMargin : 0, for: .scrollContent)
        .contentMargins(.bottom, verticalMargin, for: .scrollContent)
        .transformEnvironment(\.defaultMinListRowHeight) { height in
            if scrollToTopRequest != nil { height = 0 }
        }
        // On a Mac the filter row's controls live in the window toolbar and sidebar, so the list starts right under the toolbar.
        .modifier(OptionalFeedFilterBar(isEnabled: !recommended && !usesMacToolbar) { filterBar })
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { listWidth = $0 }
        // An open search folds away once the reader scrolls, taps outside it or leaves the page;
        // a search with results only drops the keyboard.
        .scrollDismissesKeyboard(.immediately)
        .onScrollPhaseChange { _, phase in
            if phase == .interacting {
                ThreadReturnTrace.recordIfSampling("feed scrolling")
                foldSearchIfEmpty()
            }
        }
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top <= 1
        } action: { _, atTop in
            isAtTop = atTop
            if atTop, let pending = pendingRefresh {
                pendingRefresh = nil
                if pending.request == requestKey {
                    // A pagination request for the previous rows may still be in flight.
                    if isLoadingMore {
                        loadID = UUID()
                        isLoadingMore = false
                        isLoading = false
                    }
                    replaceFirstPage(pending.result)
                }
            }
        }
        .modifier(PhonePullToRefresh(isRefreshing: isPullRefreshing, isAtTop: isAtTop,
                                     action: { await refreshFromMenu() },
                                     placement: hasPins ? .belowPins(pinnedBarBottomGlobal) : .top,
                                     allowsPullAfterScroll: true))
        .gesture(TapGesture().onEnded { foldSearchIfEmpty() },
                 including: isSearchExpanded && !isSearch ? .all : .subviews)
        .onAppear {
            ThreadReturnTrace.recordIfSampling("feed appeared")
            isSearchFocused = false
        }
        .onDisappear {
            isSearchFocused = false
            foldSearchIfEmpty()
        }
        #if DEBUG
        .modifier(UITestPostOpener(posts: posts, isEnabled: !isSearch && !recommended && !isLinkedPage))
        #endif
    }

    private func recordPinnedBottom(_ bottom: CGFloat) {
        guard bottom.isFinite, bottom > 0, bottom != pinnedBarBottomGlobal else { return }
        pinnedBarBottomGlobal = bottom
    }

    @ViewBuilder private func topMargin(visualHeight: CGFloat) -> some View {
        if scrollToTopRequest != nil {
            // A row at the top lets the list scroll back to the margin above the first post.
            Color.clear.frame(height: visualHeight)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .accessibilityHidden(true)
                .id(FeedScrollTarget.top)
        }
    }

    private var hasContent: Bool { !posts.isEmpty || !pinnedPosts.isEmpty }

    private func foldSearchIfEmpty() {
        guard isSearchExpanded else { return }
        isSearchFocused = false
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { closeSearch() }
    }

    /// Keeps the fixed spinner above the cards until the new page has arrived.
    private func refreshFromMenu() async {
        guard !isPullRefreshing else { return }
        isPullRefreshing = true
        defer { isPullRefreshing = false }
        await load(reset: true, force: true, fromPull: true)
    }

    private func postRow(_ post: PostSummary) -> some View {
        postButton(post)
            .postCardRow()
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                collectionButton(for: post.id).tint(.seekGreen)
            }
    }

    private func selectPost(_ post: PostSummary) {
        isSearchFocused = false
        foldSearchIfEmpty()
        openPost(post)
    }

    private func postButton(_ post: PostSummary) -> some View {
        let isSelected = selectedPostID == post.id
        return Button { selectPost(post) } label: { PostRow(post: post, isSelected: isSelected) }
            .buttonStyle(.seekCard)
            .background {
                if let zoomPresenter {
                    FeedZoomPresenter.Source(presenter: zoomPresenter, postID: post.id)
                        .allowsHitTesting(false)
                }
                if SeekDevice.isPhone, pinnedPosts.isEmpty, post.id == posts.first?.id {
                    FeedTopBoundary().allowsHitTesting(false)
                }
            }
            .hoverEffect(.highlight)
            .postTransitionSource(post)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .contextMenu {
                Button("阅读全文", image: .inkReadPost) { selectPost(post) }
                if let id = post.authorID {
                    Button { openMember(.profile(id)) } label: {
                        Label("查看作者主页", image: .inkProfile)
                    }
                }
                collectionButton(for: post.id)
                ShareLink(item: post.url) { Label("分享帖子", image: .inkSharePost) }
            } preview: {
                PostPreview(post: post)
                    .environment(account)
            }
    }

    private func collectionButton(for postID: Int) -> some View {
        let isCollected = account.collections.status(postID) == true
        return Button(isCollected ? "取消收藏" : "收藏", image: isCollected ? .inkUnsavePost : .inkSavePost) {
            Task { await setCollection(!isCollected, for: postID) }
        }
        .disabled(account.collections.updating.contains(postID))
    }

    private func setCollection(_ collected: Bool, for postID: Int) async {
        do {
            if try await account.confirmSignedIn() {
                try await account.collections.setCollected(collected, postID: postID)
            } else {
                showsSignIn = true
            }
        } catch is CancellationError {
        } catch {
            collectionError = (postID, collected, account.revision, SiteError.displayMessage(for: error))
            showsCollectionError = true
        }
    }

    private func openNewPost() async {
        defer { if !Task.isCancelled { openingNewPost = false } }
        do {
            try await account.withConfirmedSignIn(onSignedOut: { showsSignIn = true }) { _ in
                showsEditor = true
            }
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            newPostError = SiteError.displayMessage(for: error)
            showsNewPostError = true
        }
    }

    private var filterBar: some View {
        let categoryTitle = categories.items.first { $0.id == category }?.title ?? category
        let sortSelection = showsSortInCategoryPicker ? nil : $sort
        return FeedFilterBar(category: categoryTitle, sort: sortSelection, onCategories: { showsCategories = true },
                             isSearchExpanded: isSearchExpanded) {
            FeedSearchBar(query: $query, isExpanded: isSearchExpanded, focus: $isSearchFocused,
                          onSubmit: submitSearch, onOpen: openSearch, onClose: closeSearch)
        } actions: {
            if !isSearch { newPostButton }
        }
    }

    private var showsMacSidebar: Bool {
        #if targetEnvironment(macCatalyst)
        macToolbar?.tracksSidebar ?? true
        #else
        false
        #endif
    }

    private var macComposeItem: MacToolbarItem {
        MacToolbarItem(id: MacToolbarItem.composeID, label: "发布帖子", image: .inkComposePost,
                       isEnabled: !openingNewPost) { openingNewPost = true }
    }

    private var macSearchItem: MacToolbarItem {
        // Beside the sidebar the field sits alone over the list, so it spans the cards below it.
        let cardWidth = min(listWidth - 2 * SeekLayout.gutter, SeekLayout.readableWidth)
        return MacToolbarItem(id: "search", label: "搜索帖子", image: .inkSearchPosts,
                              kind: .search(prompt: "搜索帖子", text: query),
                              width: showsMacSidebar && cardWidth > 0 ? cardWidth.rounded() : nil,
                              action: submitSearch, onTextChange: { query = $0 })
    }

    private var macCategoryItem: MacToolbarItem {
        let categoryTitle = categories.items.first { $0.id == category }?.title ?? category
        var sections: [[MacToolbarMenuEntry]] = []
        if showsSortInCategoryPicker {
            sections.append(FeedSort.allCases.map { option in
                MacToolbarMenuEntry(id: "sort.\(option.rawValue)", title: option.title, isOn: sort == option) { sort = option }
            })
        }
        sections.append(categories.items.map { item in
            MacToolbarMenuEntry(id: "category.\(item.id)", title: item.title, image: item.inkIcon,
                                isOn: category == item.id) { category = item.id }
        })
        return MacToolbarItem(id: "category", label: "选择版块，当前\(categoryTitle)", image: .inkFilter,
                              kind: .menu(title: categoryTitle, sections: sections))
    }

    private var newPostButton: some View {
        let size = min(actionSymbolSize, 32)
        return Button {
            openingNewPost = true
        } label: {
            Image(.inkComposePost)
                .resizable().scaledToFit()
                .frame(width: size, height: size)
                .foregroundStyle(Color.seekButtonIconOnDark)
                .frame(width: 48, height: 48)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("发布帖子")
        .keyboardShortcut("n", modifiers: .command)
        .disabled(openingNewPost)
        .glassEffect(.clear.tint(.black).interactive(), in: .circle)
    }

    private func route(page: Int) -> NodeSeekRoute {
        if recommended { return .recommended(page: page) }
        if submittedQuery.isEmpty { return .feed(category: category, sort: sort, page: page) }
        return .search(query: submittedQuery, category: category, sort: sort, page: page)
    }

    private func replaceFirstPage(_ result: FeedPage) {
        posts = result.posts
        pinnedPosts = result.pinnedPosts
        page = 1
        hasNextPage = result.hasNextPage
        nextPageError = nil
    }

    private func load(reset: Bool, force: Bool = false, recovering: Bool = false, fromPull: Bool = false) async {
        let key = firstPageKey
        let request = requestKey
        let force = force || (loadedRefreshID != nil && loadedRefreshID != refreshID)
        if reset {
            if !force, loadedKey == key, !posts.isEmpty || !pinnedPosts.isEmpty { return }
        } else {
            guard !isLoading, hasNextPage, error == nil, loadedKey == key, loadedRefreshID == refreshID else { return }
        }
        let operation = UUID()
        if reset { pendingRefresh = nil }
        loadID = operation
        defer {
            if loadID == operation {
                isLoading = false
                isLoadingMore = false
            }
        }
        nextPageError = nil
        if isSearch && submittedQuery.isEmpty {
            posts = []
            pinnedPosts = []
            error = nil
            hasNextPage = false
            return
        }
        let requestedPage = reset ? 1 : page + 1
        let route = route(page: requestedPage)
        loadedRefreshID = refreshID
        if reset {
            if loadedKey != key { posts = []; pinnedPosts = []; hasNextPage = false; page = 1 }
            if posts.isEmpty, pinnedPosts.isEmpty, let cached: FeedPage = account.website.cached(key: key) {
                posts = cached.posts; pinnedPosts = cached.pinnedPosts; hasNextPage = cached.hasNextPage
            }
            loadedKey = key
        }
        isLoading = true
        isLoadingMore = !reset
        error = nil
        let sessionRevision = account.revision
        do {
            let result = try await account.website.feed(route,includeBlocked:showsBlocked,force:force)
            try Task.checkCancellation()
            guard loadID == operation, requestKey == request else { return }
            account.synchronizeAfterRequest(expectedRevision: sessionRevision)
            guard account.revision == sessionRevision else { return }
            // The retry refreshed the cache. Don't replace several pages under the reader.
            if recovering && hasContent && (page > 1 || !isAtTop) { return }
            if reset {
                if fromPull && !isAtTop && hasContent {
                    pendingRefresh = (request, result)
                } else {
                    replaceFirstPage(result)
                }
                return
            } else {
                var pinnedIDs = Set(pinnedPosts.map(\.id))
                let newPins = result.pinnedPosts.filter { pinnedIDs.insert($0.id).inserted }
                if !newPins.isEmpty {
                    pinnedPosts += newPins
                    posts.removeAll { pinnedIDs.contains($0.id) }
                }
                var existingIDs = pinnedIDs
                existingIDs.formUnion(posts.map(\.id))
                posts += result.posts.filter { existingIDs.insert($0.id).inserted }
            }
            page = requestedPage
            hasNextPage = result.hasNextPage
        } catch is CancellationError { return }
        catch {
            guard !Task.isCancelled, loadID == operation, requestKey == request else { return }
            account.synchronizeAfterRequest(expectedRevision: sessionRevision)
            if reset { self.error = LoadFailure(error) }
            else { nextPageError = LoadFailure(error) }
        }
    }
}

private struct OptionalFeedFilterBar<Bar: View>: ViewModifier {
    let isEnabled: Bool
    @ViewBuilder let bar: () -> Bar

    func body(content: Content) -> some View {
        if isEnabled {
            content.safeAreaBar(edge: .top, spacing: 0, content: bar)
        } else {
            content
        }
    }
}

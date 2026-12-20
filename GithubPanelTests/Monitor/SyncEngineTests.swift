import XCTest
@testable import GithubPanel

@MainActor
final class SyncEngineTests: XCTestCase {
    private let clock = TestClock()
    private var session = UUID()
    private var token: String? = "token"

    func testRequestLoadsWithTheTokenIntoTheCacheAndRecordsIt() async throws {
        let api = loadingAPI()
        let cache = PullRequestCache()
        let store = LocalStore.inMemory()
        let engine = makeEngine(api: api, cache: cache, store: store)
        clock.now = Date(timeIntervalSince1970: 100)

        try await engine.request(.detail(reference(1)))
        try await engine.request(.comments(reference(1), PullRequestCommentLimits()))
        try await engine.request(.checks(reference(1)))

        XCTAssertEqual(api.detailCalls.map(\.token), ["token"])
        XCTAssertEqual(cache.entry(for: reference(1))?.content.detail.title, "PR 1")
        XCTAssertNotNil(cache.entry(for: reference(1))?.comments)
        XCTAssertNotNil(cache.entry(for: reference(1))?.checks)
        let state = await store.syncState(for: SyncEngine.Resource.detail(reference(1)).key)
        XCTAssertEqual(state, LocalStore.SyncState(fetchedAt: clock.now, lastAttemptAt: clock.now, lastError: nil))
    }

    func testOpeningAnOlderPreloadUsesCacheAndManualRefreshStillFetches() async throws {
        let api = loadingAPI()
        let cache = PullRequestCache()
        let engine = makeEngine(api: api, cache: cache)
        clock.now = Date(timeIntervalSince1970: 100)
        let resources: [SyncEngine.Resource] = [.detail(reference(1)),
            .comments(reference(1), PullRequestCommentLimits()), .checks(reference(1))]
        for resource in resources { try await engine.request(resource, priority: .background) }
        clock.now = Date(timeIntervalSince1970: 400)

        let viewModel = PullRequestDetailViewModel(reference: reference(1), engine: engine)
        XCTAssertNotNil(viewModel.content)
        XCTAssertNotNil(viewModel.comments)
        XCTAssertNotNil(viewModel.checks)
        await viewModel.load(maxAge: PullRequestDetailViewModel.openMaxAge)
        XCTAssertEqual(api.detailCalls.count, 1)
        XCTAssertEqual(api.commentsCalls.count, 1)
        XCTAssertEqual(api.checksCalls.count, 1)

        await viewModel.load()
        XCTAssertEqual(api.detailCalls.count, 2)
        XCTAssertEqual(api.commentsCalls.count, 2)
        XCTAssertEqual(api.checksCalls.count, 2)
    }

    func testRequestWithoutATokenFails() async {
        let api = loadingAPI()
        token = nil
        let engine = makeEngine(api: api)

        do {
            try await engine.request(.detail(reference(1)))
            XCTFail("Expected an error")
        } catch {
            XCTAssertTrue(error is MissingTokenError)
        }
        XCTAssertTrue(api.detailCalls.isEmpty)
    }

    // MARK: - Dedupe

    func testARequestForAResourceAlreadyLoadingJoinsIt() async throws {
        let api = loadingAPI()
        let gate = Gate()
        let requested = expectation(description: "Detail requested")
        api.detailHandler = { reference in
            requested.fulfill()
            await gate.wait()
            return detailContent(for: reference, title: "Loaded")
        }
        let cache = PullRequestCache()
        let engine = makeEngine(api: api, cache: cache)

        let first = await engine.start(.detail(reference(1)))
        await fulfillment(of: [requested], timeout: 5)
        let second = await engine.start(.detail(reference(1)), maxAge: 60)
        await gate.open()
        try await first.value
        try await second.value

        XCTAssertEqual(api.detailCalls.count, 1)
        XCTAssertEqual(cache.entry(for: reference(1))?.content.detail.title, "Loaded")
    }

    func testARequestMadeAsALoadOfItFinishesUsesThatLoad() async throws {
        // The load can finish while the request checks the cache, which suspends, so repeat to hit that window.
        for number in 1...100 {
            let api = loadingAPI()
            let gate = Gate()
            let requested = expectation(description: "Detail \(number) requested")
            // A second request is the bug this looks for, so it fails the count below instead of crashing.
            requested.assertForOverFulfill = false
            api.detailHandler = { reference in
                requested.fulfill()
                await gate.wait()
                return detailContent(for: reference, title: "Preloaded")
            }
            let cache = PullRequestCache()
            let engine = makeEngine(api: api, cache: cache)
            let preload = await engine.start(.detail(reference(number)), priority: .background)
            await fulfillment(of: [requested], timeout: 5)

            let opened = Task { try await engine.request(.detail(reference(number)), maxAge: .infinity) }
            await gate.open()
            try await preload.value
            try await opened.value

            XCTAssertEqual(api.detailCalls.count, 1, "Attempt \(number)")
            XCTAssertEqual(cache.entry(for: reference(number))?.content.detail.title, "Preloaded")
        }
    }

    func testARefreshAfterAWriteLoadsAgainInsteadOfJoiningARequestAlreadySent() async throws {
        let api = loadingAPI()
        let gate = Gate()
        let requested = expectation(description: "First detail requested")
        var loads = 0
        api.detailHandler = { reference in
            loads += 1
            let title = "Load \(loads)"
            if loads == 1 {
                requested.fulfill()
                await gate.wait()
            }
            return detailContent(for: reference, title: title)
        }
        let cache = PullRequestCache()
        let engine = makeEngine(api: api, cache: cache)

        let first = await engine.start(.detail(reference(1)))
        await fulfillment(of: [requested], timeout: 5)
        let refresh = await engine.start(.detail(reference(1)), maxAge: 0)
        await gate.open()
        try await first.value
        try await refresh.value

        XCTAssertEqual(api.detailCalls.count, 2)
        XCTAssertEqual(cache.entry(for: reference(1))?.content.detail.title, "Load 2", "The newer load is saved last")
    }

    func testCommentsAndChecksWaitForTheDetailLoadingAlongsideThem() async throws {
        let api = loadingAPI()
        let gate = Gate()
        api.detailHandler = { reference in
            await gate.wait()
            return detailContent(for: reference)
        }
        let cache = PullRequestCache()
        let engine = makeEngine(api: api, cache: cache)

        let detail = await engine.start(.detail(reference(1)))
        let comments = await engine.start(.comments(reference(1), PullRequestCommentLimits()))
        let checks = await engine.start(.checks(reference(1)))
        await gate.open()
        try await detail.value
        try await comments.value
        try await checks.value

        XCTAssertNotNil(cache.entry(for: reference(1))?.comments)
        XCTAssertNotNil(cache.entry(for: reference(1))?.checks)
    }

    // MARK: - Priority

    func testUserVisibleRequestsRunBeforeQueuedBackgroundOnes() async throws {
        let api = loadingAPI()
        let gate = Gate()
        let requested = expectation(description: "Background detail requested")
        api.detailHandler = { reference in
            if reference.number == 1 {
                requested.fulfill()
                await gate.wait()
            }
            return detailContent(for: reference)
        }
        let engine = makeEngine(api: api, maxBackgroundRequests: 1)

        let running = await engine.start(.detail(reference(1)), priority: .background)
        await fulfillment(of: [requested], timeout: 5)
        let queued = await engine.start(.detail(reference(2)), priority: .background)
        try await engine.request(.detail(reference(3)), priority: .userVisible)

        XCTAssertEqual(api.detailCalls.map(\.reference.number), [1, 3], "The user's request didn't wait for a slot")
        await gate.open()
        try await running.value
        try await queued.value
        XCTAssertEqual(api.detailCalls.map(\.reference.number), [1, 3, 2])
    }

    func testAUserVisibleRequestStartsTheQueuedBackgroundRequestItJoins() async throws {
        let api = loadingAPI()
        let gate = Gate()
        let requested = expectation(description: "Background detail requested")
        api.detailHandler = { reference in
            if reference.number == 1 {
                requested.fulfill()
                await gate.wait()
            }
            return detailContent(for: reference)
        }
        let engine = makeEngine(api: api, maxBackgroundRequests: 1)

        let running = await engine.start(.detail(reference(1)), priority: .background)
        await fulfillment(of: [requested], timeout: 5)
        let queued = await engine.start(.detail(reference(2)), priority: .background)
        try await engine.request(.detail(reference(2)), priority: .userVisible)

        XCTAssertEqual(api.detailCalls.map(\.reference.number), [1, 2], "Joined, then started without waiting")
        await gate.open()
        try await running.value
        try await queued.value
        XCTAssertEqual(api.detailCalls.count, 2)
    }

    // MARK: - Freshness

    func testAResourceLoadedWithinMaxAgeIsNotLoadedAgain() async throws {
        let api = loadingAPI()
        let cache = PullRequestCache()
        let engine = makeEngine(api: api, cache: cache)

        try await engine.request(.detail(reference(1)))
        clock.now += 59
        try await engine.request(.detail(reference(1)), maxAge: 60)
        XCTAssertEqual(api.detailCalls.count, 1)

        try await engine.request(.detail(reference(1)), maxAge: 0)
        XCTAssertEqual(api.detailCalls.count, 2, "Zero always loads")

        clock.now += 61
        try await engine.request(.detail(reference(1)), maxAge: 60)
        XCTAssertEqual(api.detailCalls.count, 3)

        cache.removeDetails()
        try await engine.request(.detail(reference(1)), maxAge: 60)
        XCTAssertEqual(api.detailCalls.count, 4, "Fresh only while the cache still holds it")
    }

    func testAFailedLoadRecordsTheErrorAndKeepsWhenItLastLoaded() async throws {
        let api = loadingAPI()
        let store = LocalStore.inMemory()
        let engine = makeEngine(api: api, store: store)
        let loadedAt = clock.now
        try await engine.request(.detail(reference(1)))

        api.detailHandler = { _ in throw TestError(message: "Offline") }
        clock.now += 10
        do {
            try await engine.request(.detail(reference(1)))
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Offline")
        }

        let state = await store.syncState(for: SyncEngine.Resource.detail(reference(1)).key)
        XCTAssertEqual(state, LocalStore.SyncState(fetchedAt: loadedAt, lastAttemptAt: clock.now, lastError: "Offline"))
    }

    // MARK: - Backoff

    func testAThrottledLoadBacksOffEveryRequestUntilItEnds() async throws {
        let api = loadingAPI()
        let throttled = GitHubAPIError(message: "Rate limited", documentationURL: nil, statusCode: 403)
        api.detailHandler = { _ in throw throttled }
        let engine = makeEngine(api: api)

        await XCTAssertThrowsAsync(try await engine.request(.detail(reference(1))))
        do {
            try await engine.request(.checks(reference(2)))
            XCTFail("Expected the backoff to fail the request")
        } catch {
            XCTAssertEqual(error.localizedDescription, throttled.localizedDescription)
        }
        XCTAssertTrue(api.checksCalls.isEmpty)

        clock.now += 89
        await XCTAssertThrowsAsync(try await engine.request(.checks(reference(2))))
        XCTAssertTrue(api.checksCalls.isEmpty, "Two refresh intervals, less half of one for the timer's slack")

        clock.now += 1
        try await engine.request(.checks(reference(2)))
        XCTAssertEqual(api.checksCalls.count, 1)
    }

    func testListsAndDetailsShareTheBackoff() async throws {
        let api = loadingAPI()
        let throttled = GitHubAPIError(message: "Rate limited", documentationURL: nil, statusCode: 429)
        api.openHandler = { _ in throw throttled }
        let cache = PullRequestCache()
        let engine = makeEngine(api: api, cache: cache)
        await XCTAssertThrowsAsync(try await engine.request(.openList))

        await XCTAssertThrowsAsync(try await engine.request(.detail(reference(1))))
        await XCTAssertThrowsAsync(try await engine.request(.history(page: 1)))

        XCTAssertTrue(api.detailCalls.isEmpty)
        XCTAssertTrue(api.fetchCurrentUserTokens.isEmpty)
        XCTAssertEqual(cache.state(of: .open).lastError, throttled.localizedDescription)
        XCTAssertNil(cache.state(of: .history(page: 1)).lastError, "A request that backed off sent nothing to fail")
    }

    func testTheBackoffIsMeasuredInRefreshIntervals() async throws {
        let api = loadingAPI()
        api.detailHandler = { _ in throw GitHubAPIError(message: "Rate limited", documentationURL: nil, statusCode: 403) }
        let engine = makeEngine(api: api, refreshInterval: 300)
        await XCTAssertThrowsAsync(try await engine.request(.detail(reference(1))))

        clock.now += 449
        await XCTAssertThrowsAsync(try await engine.request(.checks(reference(1))))
        clock.now += 1
        try await engine.request(.checks(reference(1)))

        XCTAssertEqual(api.checksCalls.count, 1)
    }

    func testRequestsThatFailTogetherCountAsOneFailure() async throws {
        let api = loadingAPI()
        let throttled = GitHubAPIError(message: "Rate limited", documentationURL: nil, statusCode: 403)
        let gate = Gate()
        api.openHandler = { _ in
            await gate.wait()
            throw throttled
        }
        api.reviewRequestsHandler = { _ in
            await gate.wait()
            throw throttled
        }
        let engine = makeEngine(api: api)
        let open = await engine.start(.openList)
        let reviews = await engine.start(.reviewRequests)
        await gate.open()
        await XCTAssertThrowsAsync(try await open.value)
        await XCTAssertThrowsAsync(try await reviews.value)

        clock.now += 90
        try await engine.request(.checks(reference(1)))

        XCTAssertEqual(api.checksCalls.count, 1, "Backed off once, not twice")
    }

    func testASuccessSentBeforeTheBackoffDoesNotEndIt() async throws {
        let api = loadingAPI()
        let gate = Gate()
        let requested = expectation(description: "Checks requested")
        api.checksHandler = { _ in
            requested.fulfill()
            await gate.wait()
            return .empty
        }
        api.detailHandler = { _ in throw GitHubAPIError(message: "Rate limited", documentationURL: nil, statusCode: 403) }
        let engine = makeEngine(api: api)
        let checks = await engine.start(.checks(reference(1)))
        await fulfillment(of: [requested], timeout: 5)
        await XCTAssertThrowsAsync(try await engine.request(.detail(reference(1))))
        await gate.open()
        try await checks.value

        await XCTAssertThrowsAsync(try await engine.request(.detail(reference(2))))
        XCTAssertEqual(api.detailCalls.count, 1)
    }

    func testANewTokenEndsTheBackoff() async throws {
        let api = loadingAPI()
        api.detailHandler = { _ in throw GitHubAPIError(message: "Bad credentials", documentationURL: nil, statusCode: 401) }
        let engine = makeEngine(api: api)
        await XCTAssertThrowsAsync(try await engine.request(.detail(reference(1))))

        session = UUID()
        try await engine.request(.checks(reference(1)))

        XCTAssertEqual(api.checksCalls.count, 1)
    }

    func testOtherFailuresDoNotBackOff() async throws {
        let api = loadingAPI()
        api.detailHandler = { _ in throw GitHubAPIError(message: "Not Found", documentationURL: nil, statusCode: 404) }
        let engine = makeEngine(api: api)
        await XCTAssertThrowsAsync(try await engine.request(.detail(reference(1))))

        try await engine.request(.checks(reference(1)))

        XCTAssertEqual(api.checksCalls.count, 1)
    }

    // MARK: - Lists

    func testAnOlderPageResponseCannotOverwriteNewerNavigation() async throws {
        let api = loadingAPI()
        let store = LocalStore.inMemory()
        let cache = PullRequestCache(store: store)
        let engine = makeEngine(api: api, cache: cache, store: store)
        let started = expectation(description: "Page two sent")
        let gate = Gate()
        api.openPageHandler = { request in
            if request.page == 2 {
                started.fulfill()
                await gate.wait()
            }
            return OpenPullRequests(login: "fred", rows: [row(number: request.page, status: .success)],
                                    pagination: .init(request: request, next: nil, totalCount: 150))
        }
        let old = await engine.start(.openPage(.init(page: 2, after: "page-two")))
        await fulfillment(of: [started], timeout: 5)
        try await engine.request(.openPage(.init(page: 3, after: "page-three")))
        await gate.open()
        try await old.value
        XCTAssertEqual(cache.open?.map(\.number), [3])
        XCTAssertEqual(cache.pagination(of: .open)?.request.page, 3)
    }

    func testRefreshClampsDisappearingLastPageUsingAnEarlierBoundary() async throws {
        let api = loadingAPI()
        let store = LocalStore.inMemory()
        let cache = PullRequestCache(store: store)
        let engine = makeEngine(api: api, cache: cache, store: store)
        cache.store(OpenPullRequests(login: "fred", rows: [], pagination: .init(request: .init(),
                    next: .init(page: 2, after: "page-two"), totalCount: 51)), fetchedAt: Date())
        api.openPageHandler = { request in
            OpenPullRequests(login: "fred", rows: request.page == 1 ? [row(number: 1, status: .success)] : [],
                             pagination: .init(request: request, next: nil, totalCount: 1))
        }
        try await engine.request(.openPage(.init(page: 2, after: "page-two")))
        XCTAssertEqual(api.openPageRequests.map(\.page), [2, 1])
        XCTAssertEqual(cache.pagination(of: .open)?.request.page, 1)
        XCTAssertEqual(store.openPullRequestPage(2, size: 50).total, 1)
        XCTAssertEqual(cache.open?.map(\.number), [1])
    }

    func testListsLoadIntoTheListCacheAndRecordSyncState() async throws {
        let api = loadingAPI()
        api.rows = [row(number: 1, status: .success)]
        api.openSSOAuthorizationURL = SAMLSSO.tokenSettingsURL
        api.reviewRequests = ReviewRequests(fromMe: [reviewRequestRow(number: 2)], fromMyTeams: [])
        let store = LocalStore.inMemory()
        let cache = PullRequestCache(store: store)
        let engine = makeEngine(api: api, cache: cache, store: store)
        clock.now = Date(timeIntervalSince1970: 100)

        try await engine.request(.openList)
        try await engine.request(.reviewRequests)

        XCTAssertEqual(cache.open, api.rows)
        XCTAssertEqual(cache.openSSOAuthorizationURL, SAMLSSO.tokenSettingsURL)
        XCTAssertEqual(cache.reviewRequests?.rows, api.reviewRequests.rows)
        XCTAssertEqual(cache.pagination(of: .reviewRequests)?.totalCount, 1)
        XCTAssertEqual(cache.state(of: .open), PullRequestCache.ListState(fetchedAt: clock.now))
        XCTAssertEqual(PullRequestCache(store: store).open, api.rows, "Restored after a restart")
        let state = await store.syncState(for: PullRequestListKind.reviewRequests.key)
        XCTAssertEqual(state, LocalStore.SyncState(fetchedAt: clock.now, lastAttemptAt: clock.now, lastError: nil))
    }

    func testHistoryPagesAreCachedAndLookUpTheLoginOnce() async throws {
        let api = loadingAPI()
        api.historyPages[2] = PullRequestHistoryPage(rows: [historyRow(number: 11)], page: 2, perPage: 10, totalCount: 11)
        let store = LocalStore.inMemory()
        let cache = PullRequestCache(store: store)
        let engine = makeEngine(api: api, cache: cache, store: store)

        try await engine.request(.history(page: 1))
        try await engine.request(.history(page: 2))

        XCTAssertEqual(api.fetchCurrentUserTokens, ["token"])
        XCTAssertEqual(api.historyUsernames, ["fred", "fred"])
        XCTAssertEqual(api.fetchClosedPRCalls.map(\.perPage), [10, 10])
        XCTAssertEqual(cache.historyPage(2), api.historyPages[2])
        XCTAssertEqual(PullRequestCache(store: store).historyPage(2), api.historyPages[2], "Restored after a restart")
    }

    func testMyPRsSeedTheLoginForHistoryUntilTheTokenChanges() async throws {
        let api = loadingAPI()
        let engine = makeEngine(api: api)

        try await engine.request(.openList)
        try await engine.request(.history(page: 1))
        XCTAssertTrue(api.fetchCurrentUserTokens.isEmpty)

        session = UUID()
        await engine.reset()
        api.user = GitHubUser(login: "new-user")
        try await engine.request(.history(page: 1))
        XCTAssertEqual(api.historyUsernames, ["fred", "new-user"])
    }

    func testAListRefreshJoinsALoadAlreadySent() async throws {
        let api = loadingAPI()
        let gate = Gate()
        let requested = expectation(description: "My PRs requested")
        api.openHandler = { _ in
            requested.fulfill()
            await gate.wait()
            return OpenPullRequests(login: "fred", rows: [])
        }
        let engine = makeEngine(api: api)

        let first = await engine.start(.openList)
        await fulfillment(of: [requested], timeout: 5)
        let second = await engine.start(.openList, joinsLoadInFlight: true)
        await gate.open()
        try await first.value
        try await second.value

        XCTAssertEqual(api.fetchOpenPRTokens.count, 1)
    }

    func testARefreshAfterAWriteDropsTheListLoadedBeforeIt() async throws {
        let api = loadingAPI()
        let gate = Gate()
        let requested = expectation(description: "First load requested")
        var loads = 0
        api.openHandler = { _ in
            loads += 1
            let load = loads
            if load == 1 {
                requested.fulfill()
                await gate.wait()
            }
            return OpenPullRequests(login: "fred", rows: [row(number: load, status: .success)])
        }
        let cache = PullRequestCache()
        var loaded: [[Int]] = []
        let subscription = cache.listUpdates.sink { change in
            if change == .loaded(.open) { loaded.append(cache.open?.map(\.number) ?? []) }
        }
        let engine = makeEngine(api: api, cache: cache)

        let first = await engine.start(.openList)
        await fulfillment(of: [requested], timeout: 5)
        let refresh = await engine.start(.openList)
        await gate.open()
        try await first.value
        try await refresh.value

        _ = subscription
        XCTAssertEqual(loaded, [[2]], "The load sent before the write never shows")
        XCTAssertFalse(cache.state(of: .open).isLoading)
    }

    func testAListLoadsAndFailsInItsState() async throws {
        let api = loadingAPI()
        let gate = Gate()
        let requested = expectation(description: "To Review requested")
        api.reviewRequestsHandler = { _ in
            requested.fulfill()
            await gate.wait()
            throw TestError(message: "Offline")
        }
        let cache = PullRequestCache()
        let engine = makeEngine(api: api, cache: cache)

        let load = await engine.start(.reviewRequests)
        await fulfillment(of: [requested], timeout: 5)
        XCTAssertEqual(cache.state(of: .reviewRequests), PullRequestCache.ListState(isLoading: true))
        await gate.open()
        await XCTAssertThrowsAsync(try await load.value)

        XCTAssertEqual(cache.state(of: .reviewRequests), PullRequestCache.ListState(lastError: "Offline"))
    }

    func testAListLoadedWithinMaxAgeIsNotLoadedAgain() async throws {
        let api = loadingAPI()
        let cache = PullRequestCache()
        let engine = makeEngine(api: api, cache: cache)

        try await engine.request(.openList, priority: .background)
        clock.now += 29
        try await engine.request(.openList, priority: .background, maxAge: 30)
        XCTAssertEqual(api.fetchOpenPRTokens.count, 1)

        cache.removeLists()
        try await engine.request(.openList, priority: .background, maxAge: 30)
        XCTAssertEqual(api.fetchOpenPRTokens.count, 2, "Fresh only while the cache still holds it")
    }

    func testAListLoadedWithAnOldTokenIsDropped() async throws {
        let api = loadingAPI()
        let gate = Gate()
        let requested = expectation(description: "My PRs requested")
        api.openHandler = { _ in
            requested.fulfill()
            await gate.wait()
            return OpenPullRequests(login: "old-user", rows: [row(number: 1, status: .success)])
        }
        let cache = PullRequestCache()
        let engine = makeEngine(api: api, cache: cache)
        let old = await engine.start(.openList)
        await fulfillment(of: [requested], timeout: 5)

        session = UUID()
        cache.stopAllLoading()
        await gate.open()

        await XCTAssertThrowsAsync(try await old.value)
        XCTAssertNil(cache.open)
        XCTAssertEqual(cache.state(of: .open), PullRequestCache.ListState())
    }

    // MARK: - Credential changes

    func testAResultLoadedWithAnOldTokenIsDropped() async throws {
        let api = loadingAPI()
        let gate = Gate()
        let requested = expectation(description: "Detail requested")
        var loads = 0
        api.detailHandler = { reference in
            loads += 1
            if loads == 1 {
                requested.fulfill()
                await gate.wait()
            }
            return detailContent(for: reference, title: "Load \(loads)")
        }
        let cache = PullRequestCache()
        let engine = makeEngine(api: api, cache: cache)
        let old = await engine.start(.detail(reference(1)), maxAge: 60)
        await fulfillment(of: [requested], timeout: 5)

        session = UUID()
        token = "new-token"
        cache.removeDetails()
        let new = await engine.start(.detail(reference(1)), maxAge: 60)
        try await new.value
        await gate.open()

        do {
            try await old.value
            XCTFail("Expected the old load to be dropped")
        } catch {
            XCTAssertTrue(error is SyncEngine.CredentialChangedError)
        }
        XCTAssertEqual(api.detailCalls.map(\.token), ["token", "new-token"], "The new request didn't join the old one")
        XCTAssertEqual(cache.entry(for: reference(1))?.content.detail.title, "Load 2")
    }

    func testResetCancelsQueuedRequests() async throws {
        let api = loadingAPI()
        let gate = Gate()
        let requested = expectation(description: "Background detail requested")
        api.detailHandler = { reference in
            requested.fulfill()
            await gate.wait()
            return detailContent(for: reference)
        }
        let cache = PullRequestCache()
        let engine = makeEngine(api: api, cache: cache, maxBackgroundRequests: 1)
        let running = await engine.start(.detail(reference(1)), priority: .background)
        await fulfillment(of: [requested], timeout: 5)
        let queued = await engine.start(.checks(reference(2)), priority: .background)

        session = UUID()
        await engine.reset()
        await gate.open()

        await XCTAssertThrowsAsync(try await running.value)
        await XCTAssertThrowsAsync(try await queued.value)
        XCTAssertTrue(api.checksCalls.isEmpty)
        XCTAssertEqual(cache.detailCount, 0)
    }

    // MARK: - Helpers

    private func makeEngine(api: FakeGitHubAPI, cache: PullRequestCache? = nil,
                            store: LocalStore = .inMemory(),
                            refreshInterval: TimeInterval = 60, maxBackgroundRequests: Int = 3) -> SyncEngine {
        SyncEngine(api: api, store: store, cache: cache ?? PullRequestCache(),
                   credential: { [unowned self] in token.map { SyncEngine.Credential(token: $0, session: session) } },
                   refreshInterval: { refreshInterval },
                   now: { [clock] in clock.now }, maxBackgroundRequests: maxBackgroundRequests)
    }

    private func loadingAPI() -> FakeGitHubAPI {
        let api = FakeGitHubAPI()
        api.detailHandler = { reference in detailContent(for: reference, title: "PR \(reference.number)") }
        return api
    }

    private func reference(_ number: Int) -> PullRequestReference {
        PullRequestReference(repoFullName: "acme/widgets", number: number)
    }
}

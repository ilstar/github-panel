import Foundation
import XCTest
@testable import GithubPanel

@MainActor
func makeMonitor(api: FakeGitHubAPI = FakeGitHubAPI(),
                         tokenStore: FakeTokenStore = FakeTokenStore(token: nil),
                         notificationPoster: FakeNotificationPoster = FakeNotificationPoster(),
                         defaults: FakeDefaults = FakeDefaults(),
                         timerScheduler: FakeTimerScheduler = FakeTimerScheduler(),
                         dateProvider: FakeDateProvider = FakeDateProvider(now: Date(timeIntervalSince1970: 0)),
                         hookRunner: FakeHookRunner = FakeHookRunner(),
                         store: LocalStore = .inMemory()) -> PRMonitor {
    PRMonitor(api: api,
              tokenStore: tokenStore,
              notificationPoster: notificationPoster,
              defaults: defaults,
              timerScheduler: timerScheduler,
              dateProvider: dateProvider,
              hookRunner: hookRunner,
              store: store)
}

/// Records every call. SyncEngine calls it from many tasks at once, so every property is behind a lock.
final class FakeGitHubAPI: GitHubAPIClient, @unchecked Sendable {
    @Locked var user = GitHubUser(login: "fred")
    @Locked var rows: [PullRequestRow] = []
    @Locked var historyPages: [Int: PullRequestHistoryPage] = [:]
    @Locked var reviewRequests: ReviewRequests = .empty
    @Locked var reviewRequestsHandler: ((String) async throws -> ReviewRequests)? = nil
    @Locked private(set) var fetchReviewRequestsTokens: [String] = []
    @Locked var error: Error? = nil
    @Locked var mergeResult = true

    @Locked private(set) var fetchCurrentUserTokens: [String] = []
    @Locked var openHandler: ((String) async throws -> OpenPullRequests)? = nil
    @Locked var userHandler: ((String) async throws -> GitHubUser)? = nil
    @Locked var historyHandler: ((String, String, Int, Int) async throws -> PullRequestHistoryPage)? = nil
    @Locked private(set) var historyUsernames: [String] = []
    @Locked private(set) var fetchOpenPRTokens: [String] = []
    @Locked private(set) var fetchClosedPRCalls: [(page: Int, perPage: Int)] = []
    @Locked private(set) var enqueueCalls: [String] = []
    @Locked private(set) var markReadyCalls: [String] = []
    @Locked private(set) var enableCalls: [String] = []
    @Locked private(set) var enableMergeMethods: [MergeMethod] = []
    @Locked private(set) var disableCalls: [String] = []
    @Locked private(set) var mergePullRequestCalls: [(repoFullName: String, number: Int, method: MergeMethod)] = []
    @Locked private(set) var detailCalls: [(token: String, reference: PullRequestReference)] = []
    @Locked var detailHandler: ((PullRequestReference) async throws -> PullRequestDetailContent)? = nil
    @Locked var changedFiles: [PullRequestFile] = []
    @Locked var changedFilesHandler: ((String, String, String) async throws -> [PullRequestFile])? = nil
    @Locked private(set) var changedFilesCalls: [(token: String, repoFullName: String, baseSHA: String, headSHA: String)] = []
    @Locked private(set) var setFileViewedCalls: [(token: String, pullRequestID: String, path: String, viewed: Bool)] = []
    @Locked var setFileViewedHandler: ((String, String, Bool) async throws -> Void)? = nil
    @Locked var comments: PullRequestComments = .empty
    @Locked private(set) var commentsLimits: [PullRequestCommentLimits] = []
    @Locked private(set) var setResolvedCalls: [(token: String, threadID: String, resolved: Bool)] = []
    @Locked var setResolvedHandler: ((String, Bool) async throws -> Void)? = nil
    @Locked var commentsHandler: ((PullRequestReference, PullRequestCommentLimits) async throws -> PullRequestComments)? = nil
    @Locked private(set) var commentsCalls: [(token: String, reference: PullRequestReference)] = []
    @Locked private(set) var postCommentCalls: [(token: String, reference: PullRequestReference, comment: NewPullRequestComment)] = []
    /// Answers a posted comment with its REST ID. Without it, comments are numbered from 1.
    @Locked var postCommentHandler: ((NewPullRequestComment, PullRequestReference) async throws -> Int)? = nil
    @Locked private(set) var editCalls: [(token: String, reference: PullRequestReference, title: String?, body: String?)] = []
    @Locked var editHandler: ((PullRequestReference, String?, String?) async throws -> Void)? = nil
    @Locked private(set) var reviewCalls: [(token: String, reference: PullRequestReference, review: NewPullRequestReview)] = []
    @Locked private(set) var updateBranchCalls: [(token: String, pullRequestID: String, expectedHeadSHA: String)] = []
    @Locked private(set) var startPendingReviewCalls: [(token: String, pullRequestID: String, commitID: String)] = []
    @Locked private(set) var pendingCommentCalls: [(token: String, reviewID: String, comment: PendingReviewComment)] = []
    @Locked private(set) var submitPendingReviewCalls: [(token: String, reviewID: String, event: PullRequestReviewEvent, body: String)] = []
    @Locked private(set) var deletePendingReviewCalls: [(token: String, reviewID: String)] = []
    /// Answers a review with its REST ID. Without it, reviews are numbered from 1.
    @Locked var reviewHandler: ((NewPullRequestReview, PullRequestReference) async throws -> Int)? = nil
    /// Answers with the started review's node ID. Without it, every review is `PRR_pending`.
    @Locked var startPendingReviewHandler: ((String, String) async throws -> String)? = nil
    /// Answers a draft with its REST ID, if any.
    @Locked var pendingCommentHandler: ((PendingReviewComment, String) async throws -> Int?)? = nil
    /// Answers a submitted pending review with its REST ID, if any.
    @Locked var submitPendingReviewHandler: ((String, PullRequestReviewEvent, String) async throws -> Int?)? = nil
    @Locked var deletePendingReviewHandler: ((String) async throws -> Void)? = nil
    @Locked var checks: PullRequestChecks = .empty
    @Locked var checksHandler: ((PullRequestReference) async throws -> PullRequestChecks)? = nil
    @Locked var reviewerCandidates: [ReviewerCandidate] = []
    @Locked private(set) var reviewerCandidateCalls: [(token: String, reference: PullRequestReference, query: String)] = []
    @Locked var mentionCandidates: [MentionCandidate] = []
    @Locked private(set) var mentionCandidateCalls: [(token: String, reference: PullRequestReference, query: String)] = []
    @Locked private(set) var setReviewRequestedCalls: [(token: String, reference: PullRequestReference, name: String,
                                                        kind: PullRequestReviewer.Kind, requested: Bool)] = []
    @Locked var setReviewRequestedHandler: ((PullRequestReference, String, PullRequestReviewer.Kind, Bool) async throws -> Void)? = nil
    @Locked private(set) var checksCalls: [(token: String, reference: PullRequestReference)] = []
    @Locked private(set) var rerunCalls: [(token: String, repoFullName: String, rerun: CheckRerun)] = []
    @Locked var enableHandler: ((String) async -> Void)? = nil
    @Locked var openSSOAuthorizationURL: URL? = nil
    @Locked var enqueueHandler: ((String) async -> Void)? = nil

    func fetchCurrentUser(token: String) async throws -> GitHubUser {
        if let error { throw error }
        $fetchCurrentUserTokens.append(token)
        if let userHandler { return try await userHandler(token) }
        return user
    }

    @Locked private(set) var openPageRequests: [PullRequestPageRequest] = []
    @Locked private(set) var reviewPageRequests: [PullRequestPageRequest] = []
    @Locked var openPageHandler: ((PullRequestPageRequest) async throws -> OpenPullRequests)? = nil

    func fetchOpenPRPage(token: String, request: PullRequestPageRequest) async throws -> OpenPullRequests {
        $openPageRequests.append(request)
        if let openPageHandler { return try await openPageHandler(request) }
        return try await fetchOpenPRs(token: token).page(request)
    }

    func fetchReviewRequestPage(token: String, request: PullRequestPageRequest,
                                hidden: [String: HiddenReviewRequest]) async throws -> ReviewRequests {
        $reviewPageRequests.append(request)
        return try await fetchReviewRequests(token: token).page(request, hidden: hidden)
    }

    func fetchOpenPRs(token: String) async throws -> OpenPullRequests {
        $fetchOpenPRTokens.append(token)
        if let openHandler { return try await openHandler(token) }
        if let error { throw error }
        return OpenPullRequests(login: user.login,
                                rows: rows,
                                ssoAuthorizationURL: openSSOAuthorizationURL)
    }

    func fetchClosedPRs(token: String, username: String, page: Int, perPage: Int) async throws -> PullRequestHistoryPage {
        if let error { throw error }
        $historyUsernames.append(username)
        $fetchClosedPRCalls.append((page, perPage))
        if let historyHandler { return try await historyHandler(token, username, page, perPage) }
        return historyPages[page] ?? PullRequestHistoryPage(rows: [],
                                                            page: page,
                                                            perPage: perPage,
                                                            totalCount: 0)
    }

    func fetchReviewRequests(token: String) async throws -> ReviewRequests {
        if let error { throw error }
        $fetchReviewRequestsTokens.append(token)
        if let reviewRequestsHandler { return try await reviewRequestsHandler(token) }
        return reviewRequests
    }

    func enqueuePullRequest(token: String, pullRequestID: String) async throws {
        if let error { throw error }
        $enqueueCalls.append(pullRequestID)
        await enqueueHandler?(pullRequestID)
    }

    func markPullRequestReadyForReview(token: String, pullRequestID: String) async throws {
        if let error { throw error }
        $markReadyCalls.append(pullRequestID)
    }

    func enableAutoMerge(token: String, pullRequestID: String, mergeMethod: MergeMethod) async throws {
        if let error { throw error }
        $enableCalls.append(pullRequestID)
        $enableMergeMethods.append(mergeMethod)
        await enableHandler?(pullRequestID)
    }

    func disableAutoMerge(token: String, pullRequestID: String) async throws {
        if let error { throw error }
        $disableCalls.append(pullRequestID)
    }

    func mergePullRequest(token: String, repoFullName: String, number: Int, method: MergeMethod) async throws -> Bool {
        if let error { throw error }
        $mergePullRequestCalls.append((repoFullName, number, method))
        return mergeResult
    }

    func fetchPullRequestDetail(token: String, reference: PullRequestReference) async throws -> PullRequestDetailContent {
        if let error { throw error }
        $detailCalls.append((token, reference))
        guard let detailHandler else { throw URLError(.fileDoesNotExist) }
        return try await detailHandler(reference)
    }

    func fetchChangedFiles(token: String, repoFullName: String, baseSHA: String, headSHA: String) async throws -> [PullRequestFile] {
        if let error { throw error }
        $changedFilesCalls.append((token, repoFullName, baseSHA, headSHA))
        if let changedFilesHandler { return try await changedFilesHandler(repoFullName, baseSHA, headSHA) }
        return changedFiles
    }

    func setFileViewed(token: String, pullRequestID: String, path: String, viewed: Bool) async throws {
        if let error { throw error }
        $setFileViewedCalls.append((token, pullRequestID, path, viewed))
        try await setFileViewedHandler?(pullRequestID, path, viewed)
    }

    func fetchPullRequestComments(token: String, reference: PullRequestReference,
                                  limits: PullRequestCommentLimits) async throws -> PullRequestComments {
        if let error { throw error }
        $commentsCalls.append((token, reference))
        $commentsLimits.append(limits)
        if let commentsHandler { return try await commentsHandler(reference, limits) }
        return comments
    }

    func postPullRequestComment(token: String, reference: PullRequestReference, comment: NewPullRequestComment) async throws -> Int {
        if let error { throw error }
        let count = $postCommentCalls.append((token, reference, comment))
        if let postCommentHandler { return try await postCommentHandler(comment, reference) }
        return count
    }

    func setReviewThreadResolved(token: String, threadID: String, resolved: Bool) async throws {
        if let error { throw error }
        $setResolvedCalls.append((token, threadID, resolved))
        try await setResolvedHandler?(threadID, resolved)
    }

    func editPullRequest(token: String, reference: PullRequestReference, title: String?, body: String?) async throws {
        if let error { throw error }
        $editCalls.append((token, reference, title, body))
        try await editHandler?(reference, title, body)
    }

    func submitReview(token: String, reference: PullRequestReference, review: NewPullRequestReview) async throws -> Int {
        if let error { throw error }
        let count = $reviewCalls.append((token, reference, review))
        if let reviewHandler { return try await reviewHandler(review, reference) }
        return count
    }

    func updatePullRequestBranch(token: String, pullRequestID: String, expectedHeadSHA: String) async throws {
        if let error { throw error }
        $updateBranchCalls.append((token, pullRequestID, expectedHeadSHA))
    }

    func startPendingReview(token: String, pullRequestID: String, commitID: String) async throws -> String {
        if let error { throw error }
        $startPendingReviewCalls.append((token, pullRequestID, commitID))
        if let startPendingReviewHandler { return try await startPendingReviewHandler(pullRequestID, commitID) }
        return "PRR_pending"
    }

    func addPendingReviewComment(token: String, reviewID: String, comment: PendingReviewComment) async throws -> Int? {
        if let error { throw error }
        $pendingCommentCalls.append((token, reviewID, comment))
        return try await pendingCommentHandler?(comment, reviewID) ?? nil
    }

    func submitPendingReview(token: String, reviewID: String, event: PullRequestReviewEvent, body: String) async throws -> Int? {
        if let error { throw error }
        $submitPendingReviewCalls.append((token, reviewID, event, body))
        return try await submitPendingReviewHandler?(reviewID, event, body) ?? nil
    }

    func deletePendingReview(token: String, reviewID: String) async throws {
        if let error { throw error }
        $deletePendingReviewCalls.append((token, reviewID))
        try await deletePendingReviewHandler?(reviewID)
    }

    func fetchPullRequestChecks(token: String, reference: PullRequestReference) async throws -> PullRequestChecks {
        if let error { throw error }
        $checksCalls.append((token, reference))
        if let checksHandler { return try await checksHandler(reference) }
        return checks
    }

    func rerunChecks(token: String, repoFullName: String, rerun: CheckRerun) async throws {
        if let error { throw error }
        $rerunCalls.append((token, repoFullName, rerun))
    }

    func fetchReviewerCandidates(token: String, reference: PullRequestReference, query: String) async throws -> [ReviewerCandidate] {
        if let error { throw error }
        $reviewerCandidateCalls.append((token, reference, query))
        return reviewerCandidates
    }

    func searchMentionCandidates(token: String, reference: PullRequestReference, query: String) async throws -> [MentionCandidate] {
        if let error { throw error }
        $mentionCandidateCalls.append((token, reference, query))
        return mentionCandidates
    }

    func setReviewRequested(token: String, reference: PullRequestReference, name: String,
                            kind: PullRequestReviewer.Kind, requested: Bool) async throws {
        if let error { throw error }
        $setReviewRequestedCalls.append((token, reference, name, kind, requested))
        try await setReviewRequestedHandler?(reference, name, kind, requested)
    }
}

/// A value read and written under a lock, for fakes that the code under test calls from several tasks at once.
/// Assigning through the property replaces the whole value; use `$name.append` or `$name.mutate` to change it in
/// place without losing a concurrent change.
@propertyWrapper
final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(wrappedValue: Value) {
        value = wrappedValue
    }

    var wrappedValue: Value {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }

    var projectedValue: Locked<Value> { self }

    @discardableResult
    func mutate<T>(_ body: (inout Value) throws -> T) rethrows -> T {
        try lock.withLock { try body(&value) }
    }
}

extension Locked where Value: RangeReplaceableCollection {
    /// Appends `element` and returns the new count.
    @discardableResult
    func append(_ element: Value.Element) -> Int {
        mutate { $0.append(element); return $0.count }
    }
}

final class FakeTokenStore: TokenStoring {
    var token: String?
    private(set) var loadTokenCallCount = 0

    init(token: String?) {
        self.token = token
    }

    var hasToken: Bool {
        token != nil
    }

    func saveToken(_ token: String) {
        self.token = token
    }

    func loadToken() -> String? {
        loadTokenCallCount += 1
        return token
    }

    func clearToken() {
        token = nil
    }
}

final class FakeNotificationPoster: NotificationPosting {
    struct Post {
        let state: CheckState
        let title: String
        let repoFullName: String
        let number: Int
        let htmlURL: URL
    }

    private(set) var posts: [Post] = []
    private(set) var reviewPosts: [PullRequestNotification] = []

    func postPullRequestNotification(_ notification: PullRequestNotification) {
        reviewPosts.append(notification)
    }

    func postStatusNotification(state: CheckState,
                                title: String,
                                repoFullName: String,
                                number: Int,
                                htmlURL: URL) {
        posts.append(Post(state: state,
                          title: title,
                          repoFullName: repoFullName,
                          number: number,
                          htmlURL: htmlURL))
    }
}

final class FakeDefaults: DefaultsStoring {
    var boolValues: [String: Bool] = [:]

    func object(forKey defaultName: String) -> Any? {
        boolValues[defaultName]
    }

    func set(_ value: Bool, forKey defaultName: String) {
        boolValues[defaultName] = value
    }

    var values: [String: Double] = [:]
    var stringValues: [String: String] = [:]

    func double(forKey defaultName: String) -> Double {
        values[defaultName] ?? 0
    }

    func string(forKey defaultName: String) -> String? {
        stringValues[defaultName]
    }

    func set(_ value: Double, forKey defaultName: String) {
        values[defaultName] = value
    }

    func set(_ value: String, forKey defaultName: String) {
        stringValues[defaultName] = value
    }

    func removeObject(forKey defaultName: String) {
        boolValues.removeValue(forKey: defaultName)
        values.removeValue(forKey: defaultName)
        stringValues.removeValue(forKey: defaultName)
    }
}

final class FakeHookRunner: PullRequestHookRunning {
    struct Run {
        let script: String
        let context: PullRequestHookContext
    }

    private(set) var runs: [Run] = []

    func run(script: String, context: PullRequestHookContext) {
        guard !script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        runs.append(Run(script: script, context: context))
    }
}

final class FakeDateProvider: DateProviding {
    /// SyncEngine reads it from its own actor.
    @Locked var now: Date

    init(now: Date) {
        self.now = now
    }
}

final class PublicationCounter {
    var count = 0
}

actor SuspendedOpenRequests {
    private(set) var requestCount = 0
    private var continuations: [CheckedContinuation<OpenPullRequests, Error>] = []
    private var requestWaiters: [CheckedContinuation<Void, Never>] = []

    func next() async throws -> OpenPullRequests {
        requestCount += 1
        let waiters = requestWaiters
        requestWaiters.removeAll()
        waiters.forEach { $0.resume() }
        return try await withCheckedThrowingContinuation { continuation in
            continuations.append(continuation)
        }
    }

    func waitForRequestCount(_ expected: Int) async {
        guard requestCount < expected else { return }
        await withCheckedContinuation { continuation in
            requestWaiters.append(continuation)
        }
    }

    func resumeNext(returning response: OpenPullRequests) {
        precondition(!continuations.isEmpty)
        continuations.removeFirst().resume(returning: response)
    }
}

actor SuspendedHistoryRequests {
    private(set) var requestCount = 0
    private var continuations: [CheckedContinuation<PullRequestHistoryPage, Error>] = []
    private var requestWaiters: [CheckedContinuation<Void, Never>] = []

    func next(page: Int, perPage: Int) async throws -> PullRequestHistoryPage {
        requestCount += 1
        let waiters = requestWaiters
        requestWaiters.removeAll()
        waiters.forEach { $0.resume() }
        return try await withCheckedThrowingContinuation { continuation in
            continuations.append(continuation)
        }
    }

    func waitForRequestCount(_ expected: Int) async {
        guard requestCount < expected else { return }
        await withCheckedContinuation { continuation in
            requestWaiters.append(continuation)
        }
    }

    func resumeNext(returning response: PullRequestHistoryPage) {
        precondition(!continuations.isEmpty)
        continuations.removeFirst().resume(returning: response)
    }
}

actor MutationCalls {
    private var count = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func record(_ id: String) {
        count += 1
        let waiters = waiters
        self.waiters.removeAll()
        waiters.forEach { $0.resume() }
    }

    func waitForCount(_ expected: Int) async {
        guard count < expected else { return }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }
}

final class FakeTimerScheduler: TimerScheduling {
    private(set) var intervals: [TimeInterval] = []
    private(set) var timers: [FakeTimer] = []

    func scheduledTimer(withTimeInterval interval: TimeInterval,
                        repeats: Bool,
                        block: @escaping @MainActor () -> Void) -> RefreshTimer {
        intervals.append(interval)
        let timer = FakeTimer(block: block)
        timers.append(timer)
        return timer
    }
}

final class FakeTimer: RefreshTimer {
    private(set) var isInvalidated = false
    private let block: @MainActor () -> Void

    init(block: @escaping @MainActor () -> Void) {
        self.block = block
    }

    func invalidate() {
        isInvalidated = true
    }

    @MainActor
    func fire() {
        block()
    }
}

struct TestError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

func historyRow(number: Int,
                        mergedAt: Date? = Date(timeIntervalSince1970: 100)) -> PullRequestHistoryRow {
    PullRequestHistoryRow(id: "acme/widgets#\(number)",
                          title: "PR \(number)",
                          number: number,
                          repoFullName: "acme/widgets",
                          htmlURL: URL(string: "https://github.com/acme/widgets/pull/\(number)")!,
                          updatedAt: Date(timeIntervalSince1970: TimeInterval(number)),
                          closedAt: Date(timeIntervalSince1970: TimeInterval(number)),
                          mergedAt: mergedAt)
}

func row(number: Int,
                 status: CheckState,
                 autoMerge: Bool = false,
                 canEnableAutoMerge: Bool = false,
                 canDisableAutoMerge: Bool = false,
                 mergeQueue: Bool = false,
                 inMergeQueue: Bool = false,
                 isDraft: Bool = false,
                 mergeStateStatus: String = "CLEAN",
                 updatedAt: Date? = nil,
                 mergeMethods: RepositoryMergeMethods = RepositoryMergeMethods(),
                 baseRefName: String? = nil,
                 headRefName: String? = nil) -> PullRequestRow {
    PullRequestRow(id: "acme/widgets#\(number)",
                   nodeID: "node-\(number)",
                   title: "PR \(number)",
                   number: number,
                   repoFullName: "acme/widgets",
                   htmlURL: URL(string: "https://github.com/acme/widgets/pull/\(number)")!,
                   headSHA: "sha-\(number)",
                   status: status,
                   isDraft: isDraft,
                   isAutoMergeEnabled: autoMerge,
                   canEnableAutoMerge: canEnableAutoMerge,
                   canDisableAutoMerge: canDisableAutoMerge,
                   isMergeQueueEnabled: mergeQueue,
                   isInMergeQueue: inMergeQueue,
                   mergeStateStatus: mergeStateStatus,
                   updatedAt: updatedAt ?? Date(timeIntervalSince1970: TimeInterval(number)),
                   mergeMethods: mergeMethods,
                   baseRefName: baseRefName,
                   headRefName: headRefName)
}

func reviewRequestRow(number: Int, author: String? = "octocat") -> ReviewRequestRow {
    ReviewRequestRow(id: "acme/widgets#\(number)",
                     title: "Review \(number)",
                     number: number,
                     repoFullName: "acme/widgets",
                     htmlURL: URL(string: "https://github.com/acme/widgets/pull/\(number)")!,
                     authorLogin: author,
                     isDraft: false,
                     updatedAt: Date(timeIntervalSince1970: TimeInterval(number)))
}

func detailContent(for reference: PullRequestReference,
                   title: String = "PR",
                   updatedAt: Date? = nil) -> PullRequestDetailContent {
    PullRequestDetailContent(
        detail: PullRequestDetail(reference: reference,
                                  nodeID: "node-\(reference.number)",
                                  title: title,
                                  body: "",
                                  authorLogin: "octocat",
                                  state: .open,
                                  baseRef: "main",
                                  headRef: "feature",
                                  headSHA: "sha-\(reference.number)",
                                  htmlURL: URL(string: "https://github.com/\(reference.repoFullName)/pull/\(reference.number)")!,
                                  createdAt: Date(timeIntervalSince1970: 0),
                                  additions: 0,
                                  deletions: 0,
                                  changedFiles: 0,
                                  commits: 1,
                                  updatedAt: updatedAt),
        files: []
    )
}

import Foundation

actor ForumAPI {
    static let defaultBaseURL = Forum.lessWrong.baseURL
    private static let maxResponseBytes = 8 * 1024 * 1024

    private let session: URLSession
    private let baseURLOverride: URL?
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder
    private var forum: Forum
    private var token: String?

    init(
        forum: Forum = .lessWrong,
        session: URLSession = ForumAPI.makeSession(),
        baseURL: URL? = nil
    ) {
        self.forum = forum
        self.session = session
        self.baseURLOverride = baseURL
        self.decoder = ForumAPI.makeDecoder()
        self.encoder = JSONEncoder()
    }

    private var baseURL: URL {
        baseURLOverride ?? forum.baseURL
    }

    private var keychainAccount: String {
        forum.rawValue
    }

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: configuration)
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let value = try container.decode(String.self)
            guard let date = APIDate.parse(value) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid forum date")
            }
            return date
        }
        return decoder
    }

    // MARK: - Session

    func setForum(_ forum: Forum) throws -> Bool {
        self.forum = forum
        token = nil
        return try restoreToken()
    }

    func restoreToken() throws -> Bool {
        do {
            let stored = try Keychain.read(account: keychainAccount)
            token = stored
            return stored != nil
        } catch {
            throw APIError.keychain
        }
    }

    func forgetToken() throws {
        do {
            try Keychain.delete(account: keychainAccount)
            token = nil
        } catch {
            throw APIError.keychain
        }
    }

    func signIn(username: String, password: String) async throws -> LWUser {
        struct Variables: Encodable {
            let username: String
            let password: String
        }
        struct LoginPayload: Decodable {
            let token: String?
        }
        struct Payload: Decodable {
            let login: LoginPayload?
        }

        let payload: Payload = try await execute(
            query: ForumAPI.loginQuery,
            variables: Variables(username: username, password: password),
            attachToken: false,
            requiresAuthentication: false
        )
        guard let newToken = payload.login?.token, !newToken.isEmpty else {
            throw APIError.unauthorized
        }

        do {
            try Keychain.save(newToken, account: keychainAccount)
        } catch {
            throw APIError.keychain
        }
        token = newToken

        guard let user = try await currentUser() else {
            try? Keychain.delete(account: keychainAccount)
            token = nil
            throw APIError.unauthorized
        }
        return user
    }

    func signOut() async throws -> Bool {
        var remoteRevoked = false
        if token != nil {
            struct Payload: Decodable {
                let logout: LoginPayload?
            }
            struct LoginPayload: Decodable {
                let token: String?
            }
            do {
                let _: Payload = try await execute(
                    query: ForumAPI.logoutQuery,
                    variables: EmptyVariables(),
                    attachToken: true,
                    requiresAuthentication: true
                )
                remoteRevoked = true
            } catch {
                remoteRevoked = false
            }
        }

        do {
            try Keychain.delete(account: keychainAccount)
            token = nil
        } catch {
            throw APIError.keychain
        }
        return remoteRevoked
    }

    func currentUser() async throws -> LWUser? {
        struct Payload: Decodable {
            let currentUser: LWUser?
        }
        let payload: Payload = try await execute(
            query: ForumAPI.currentUserQuery,
            variables: EmptyVariables(),
            attachToken: true,
            requiresAuthentication: true
        )
        return payload.currentUser
    }

    // MARK: - Public reading

    func posts(view: String, limit: Int, offset: Int = 0) async throws -> [LWPost] {
        struct Variables: Encodable {
            let view: String
            let limit: Int
            let offset: Int
        }
        struct Payload: Decodable {
            let posts: PostsPayload
        }
        struct PostsPayload: Decodable {
            let results: [LWPost]
        }
        let payload: Payload = try await execute(
            query: ForumAPI.feedQuery,
            variables: Variables(view: view, limit: limit, offset: offset),
            attachToken: true,
            requiresAuthentication: false
        )
        return payload.posts.results
    }

    /// EA's GraphQL is behind a challenge that the browser bridge cannot
    /// reliably clear. This public RSS document is not challenged and includes
    /// the complete post HTML, so it is the durable EA feed path.
    func eaForumRSSPosts() async throws -> [LWPost] {
        guard forum == .eaForum else { return [] }
        var request = URLRequest(url: baseURL.appendingPathComponent("feed.xml"))
        request.timeoutInterval = 25
        request.setValue(AppUserAgent.value, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await send(request)
        try requireSuccessful(response: response, data: data)
        return try EAForumRSS.posts(from: data)
    }

    func userPosts(userID: String, limit: Int, offset: Int) async throws -> [LWPost] {
        struct Variables: Encodable {
            let userId: String
            let limit: Int
            let offset: Int
        }
        struct Payload: Decodable {
            let posts: PostsPayload
        }
        struct PostsPayload: Decodable {
            let results: [LWPost]
        }
        let payload: Payload = try await execute(
            query: ForumAPI.userPostsQuery,
            variables: Variables(userId: userID, limit: limit, offset: offset),
            attachToken: true,
            requiresAuthentication: false
        )
        return payload.posts.results
    }

    func post(id: String) async throws -> LWPost {
        struct Variables: Encodable {
            let id: String
        }
        struct Result: Decodable {
            let result: LWPost?
        }
        struct Payload: Decodable {
            let post: Result?
        }
        let payload: Payload = try await execute(
            query: ForumAPI.postQuery,
            variables: Variables(id: id),
            attachToken: true,
            requiresAuthentication: false
        )
        guard let post = payload.post?.result else { throw APIError.notFound }
        return post
    }

    func comments(postID: String, limit: Int) async throws -> [LWComment] {
        struct Variables: Encodable {
            let postId: String
            let limit: Int
        }
        struct Results: Decodable {
            let results: [LWComment]
        }
        struct Payload: Decodable {
            let comments: Results
        }
        let payload: Payload = try await execute(
            query: ForumAPI.commentsQuery,
            variables: Variables(postId: postID, limit: limit),
            attachToken: true,
            requiresAuthentication: false
        )
        return payload.comments.results
    }

    func votePost(
        id: String,
        direction: VoteDirection,
        currentVote: String?
    ) async throws -> PostVoteState {
        struct Variables: Encodable {
            let documentId: String
            let voteType: String
        }
        struct Document: Decodable {
            let baseScore: Double?
            let currentUserVote: String?
        }
        struct Result: Decodable {
            let document: Document
        }
        struct Payload: Decodable {
            let performVotePost: Result
        }

        let voteType = PostVoteState.voteType(for: direction, currentVote: currentVote)
        let payload: Payload = try await execute(
            query: ForumAPI.votePostQuery,
            variables: Variables(documentId: id, voteType: voteType),
            attachToken: true,
            requiresAuthentication: true,
            allowsChallengeRetry: false
        )
        return PostVoteState(
            score: payload.performVotePost.document.baseScore ?? 0,
            currentUserVote: payload.performVotePost.document.currentUserVote
        )
    }

    /// Lightweight freshness check for a post opened from a cached feed row or
    /// an offline copy. It avoids re-downloading the article content just to
    /// know the signed-in reader's current vote.
    func postVoteState(id: String) async throws -> PostVoteState {
        struct Variables: Encodable {
            let id: String
        }
        struct Document: Decodable {
            let baseScore: Double?
            let currentUserVote: String?
        }
        struct Result: Decodable {
            let result: Document?
        }
        struct Payload: Decodable {
            let post: Result?
        }
        let payload: Payload = try await execute(
            query: ForumAPI.postVoteStateQuery,
            variables: Variables(id: id),
            attachToken: true,
            requiresAuthentication: false
        )
        guard let document = payload.post?.result else { throw APIError.notFound }
        return PostVoteState(
            score: document.baseScore ?? 0,
            currentUserVote: document.currentUserVote
        )
    }

    func userProfile(slug: String) async throws -> LWUser {
        struct Variables: Encodable {
            let slug: String
        }
        struct Results: Decodable {
            let results: [LWUser]
        }
        struct Payload: Decodable {
            let users: Results
        }
        let payload: Payload = try await execute(
            query: ForumAPI.profileQuery,
            variables: Variables(slug: slug),
            attachToken: true,
            requiresAuthentication: false
        )
        guard let user = payload.users.results.first else { throw APIError.notFound }
        return user
    }

    func searchUsers(query: String) async throws -> [LWUser] {
        struct Options: Encodable {
            let emptyStringSearchResults: String
        }
        struct Params: Encodable {
            let query: String
            let hitsPerPage: Int
        }
        struct SearchQuery: Encodable {
            let indexName: String
            let params: Params
        }
        struct RequestBody: Encodable {
            let options: Options
            let queries: [SearchQuery]
        }
        struct Hit: Decodable {
            let id: String?
            let objectID: String?
            let displayName: String?
            let username: String?
            let slug: String?
            let karma: Double?
            let bio: String?
            let createdAt: Date?
            let profileImageId: String?

            enum CodingKeys: String, CodingKey {
                case id = "_id"
                case objectID
                case displayName
                case username
                case slug
                case karma
                case bio
                case createdAt
                case profileImageId
            }
        }
        struct Group: Decodable {
            let hits: [Hit]
        }

        let trimmed = String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        guard !trimmed.isEmpty else { return [] }
        let body = RequestBody(
            options: Options(emptyStringSearchResults: "default"),
            queries: [SearchQuery(indexName: "users", params: Params(query: trimmed, hitsPerPage: 20))]
        )

        var request = URLRequest(url: baseURL.appendingPathComponent("api/search"))
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(AppUserAgent.value, forHTTPHeaderField: "User-Agent")
        if let token { request.setValue(token, forHTTPHeaderField: "loginToken") }
        request.httpBody = try encoder.encode(body)

        let (data, response) = try await send(request)
        try requireSuccessful(response: response, data: data)

        let groups: [Group]
        do {
            groups = try decoder.decode([Group].self, from: data)
        } catch {
            throw APIError.malformedResponse
        }

        return groups.flatMap(\.hits).compactMap { hit in
            guard let id = hit.id ?? hit.objectID else { return nil }
            let slug = hit.slug
            return LWUser(
                id: id,
                displayName: hit.displayName,
                username: hit.username,
                slug: slug,
                pageUrl: slug.map { "\(baseURL.absoluteString)/users/\($0)" },
                karma: hit.karma,
                postCount: nil,
                bio: hit.bio,
                createdAt: hit.createdAt,
                profileImageId: hit.profileImageId
            )
        }
    }

    // MARK: - Drafts

    func drafts(limit: Int = 50, offset: Int = 0) async throws -> [LWPost] {
        struct Variables: Encodable {
            let limit: Int
            let offset: Int
        }
        struct Results: Decodable {
            let results: [LWPost]
        }
        struct Payload: Decodable {
            let posts: Results
        }
        let payload: Payload = try await execute(
            query: ForumAPI.draftsQuery,
            variables: Variables(limit: limit, offset: offset),
            attachToken: true,
            requiresAuthentication: true
        )
        return payload.posts.results
    }

    func createDraft(title: String, markdown: String) async throws -> LWPost {
        struct Variables: Encodable {
            let data: JSONValue
        }
        struct Payload: Decodable {
            let createPost: PostOutput?
        }
        struct PostOutput: Decodable {
            let data: LWPost?
        }
        let data = ForumAPI.draftData(title: title, markdown: markdown)
        let payload: Payload = try await execute(
            query: ForumAPI.createDraftQuery,
            variables: Variables(data: data),
            attachToken: true,
            requiresAuthentication: true,
            allowsChallengeRetry: false
        )
        guard let post = payload.createPost?.data else { throw APIError.malformedResponse }
        return post
    }

    func updateDraft(id: String, title: String, markdown: String) async throws -> LWPost {
        struct Variables: Encodable {
            let id: String
            let data: JSONValue
        }
        struct Payload: Decodable {
            let updatePost: PostOutput?
        }
        struct PostOutput: Decodable {
            let data: LWPost?
        }
        let payload: Payload = try await execute(
            query: ForumAPI.updateDraftQuery,
            variables: Variables(id: id, data: ForumAPI.draftData(title: title, markdown: markdown)),
            attachToken: true,
            requiresAuthentication: true
        )
        guard let post = payload.updatePost?.data else { throw APIError.malformedResponse }
        return post
    }

    private static func draftData(title: String, markdown: String) -> JSONValue {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return .object([
            "title": .string(cleanTitle.isEmpty ? "Untitled Draft" : cleanTitle),
            "draft": .bool(true),
            "contents": .object([
                "originalContents": .object([
                    "type": .string("markdown"),
                    "data": .string(markdown),
                ]),
            ]),
        ])
    }

    // MARK: - Transport

    private struct EmptyVariables: Encodable {}

    private struct GraphQLBody<Variables: Encodable>: Encodable {
        let query: String
        let variables: Variables
    }

    private struct GraphQLEnvelope<Payload: Decodable>: Decodable {
        let data: Payload?
        let errors: [GraphQLError]?
    }

    private struct GraphQLError: Decodable {
        let extensions: Extensions?

        struct Extensions: Decodable {
            let code: String?
        }
    }

    private func execute<Payload: Decodable, Variables: Encodable>(
        query: String,
        variables: Variables,
        attachToken: Bool,
        requiresAuthentication: Bool,
        allowsChallengeRetry: Bool = true
    ) async throws -> Payload {
        if requiresAuthentication, token == nil {
            throw APIError.unauthorized
        }

        var request = URLRequest(url: baseURL.appendingPathComponent("graphql"))
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(AppUserAgent.value, forHTTPHeaderField: "User-Agent")
        if attachToken, let token {
            request.setValue(token, forHTTPHeaderField: "loginToken")
        }
        let bodyData = try encoder.encode(GraphQLBody(query: query, variables: variables))
        request.httpBody = bodyData

        var data: Data
        var statusCode: Int
        var contentType: String?
        do {
            let (firstData, firstResponse) = try await send(request)
            data = firstData
            statusCode = firstResponse.statusCode
            contentType = firstResponse.value(forHTTPHeaderField: "Content-Type")
            if statusCode == 429, forum == .eaForum, allowsChallengeRetry {
                var retry = request
                retry.setValue(AppUserAgent.browserFallback, forHTTPHeaderField: "User-Agent")
                let (retryData, retryResponse) = try await send(retry)
                data = retryData
                statusCode = retryResponse.statusCode
                contentType = retryResponse.value(forHTTPHeaderField: "Content-Type")
            }
        } catch APIError.rateLimited where forum == .eaForum && allowsChallengeRetry {
            data = Data()
            statusCode = 429
            contentType = nil
        }

        if forum == .eaForum, allowsChallengeRetry,
           Self.isEAChallenge(status: statusCode, contentType: contentType, data: data) {
            let bridge = await MainActor.run { EAForumChallengeBridge.shared }
            let response = try await bridge.graphQL(
                body: bodyData,
                loginToken: attachToken ? token : nil
            )
            data = response.data
            statusCode = response.statusCode
            guard data.count <= ForumAPI.maxResponseBytes else {
                throw APIError.responseTooLarge
            }
        }

        let envelope = try decodeGraphQL(Payload.self, statusCode: statusCode, data: data)
        if let errors = envelope.errors, !errors.isEmpty {
            throw ForumAPI.map(errors: errors)
        }
        guard let payload = envelope.data else { throw APIError.malformedResponse }
        return payload
    }

    private static func isEAChallenge(status: Int, contentType: String?, data: Data) -> Bool {
        if status == 429 { return true }
        guard status == 200 || status == 403 || status == 503 else { return false }
        let mime = contentType?.lowercased() ?? ""

        let text = String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("{") {
            if status == 200 { return false }
            guard let json = text.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
                  let error = object["error"] as? [String: Any],
                  let code = error["code"] as? String else {
                return false
            }
            return code.lowercased() == "challenge"
        }
        if text.hasPrefix("[") || text.hasPrefix("\"") { return false }
        let lower = text.lowercased()
        let html = mime.contains("text/html") || text.hasPrefix("<")
        return lower.contains("security checkpoint")
            || lower.contains("just a moment")
            || lower.contains("checking your browser")
            || (html && lower.contains("vercel"))
    }

    private func decodeGraphQL<Payload: Decodable>(
        _ type: Payload.Type,
        statusCode: Int,
        data: Data
    ) throws -> GraphQLEnvelope<Payload> {
        // GraphQL servers return 400/422 for validation and resolver errors.
        // Read the envelope before treating the HTTP status as the whole story.
        if statusCode == 400 || statusCode == 422 {
            if let envelope = try? decoder.decode(GraphQLEnvelope<Payload>.self, from: data),
               let errors = envelope.errors, !errors.isEmpty {
                throw ForumAPI.map(errors: errors)
            }
            throw APIError.validation
        }

        let envelope: GraphQLEnvelope<Payload>
        do {
            envelope = try decoder.decode(GraphQLEnvelope<Payload>.self, from: data)
        } catch {
            throw APIError.malformedResponse
        }

        switch statusCode {
        case 200...299:
            return envelope
        case 401:
            throw APIError.unauthorized
        case 403:
            throw APIError.forbidden
        case 404:
            throw APIError.notFound
        case 429:
            throw APIError.rateLimited
        default:
            throw APIError.server
        }
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else { throw APIError.malformedResponse }
            if http.expectedContentLength > Int64(ForumAPI.maxResponseBytes) {
                throw APIError.responseTooLarge
            }
            var data = Data()
            if http.expectedContentLength > 0 {
                data.reserveCapacity(Int(min(http.expectedContentLength, Int64(ForumAPI.maxResponseBytes))))
            }
            // Bound the body while reading, not after URLSession has buffered
            // the entire (untrusted) response.
            for try await byte in bytes {
                guard data.count < ForumAPI.maxResponseBytes else {
                    throw APIError.responseTooLarge
                }
                data.append(byte)
            }
            return (data, http)
        } catch let error as APIError {
            throw error
        } catch is CancellationError {
            throw APIError.cancelled
        } catch let error as URLError {
            throw ForumAPI.map(error)
        } catch {
            throw APIError.server
        }
    }

    private func requireSuccessful(response: HTTPURLResponse, data: Data) throws {
        guard response.statusCode >= 200, response.statusCode < 300 else {
            switch response.statusCode {
            case 400, 422:
                if let payload = try? decoder.decode([String: String].self, from: data), payload["error"] != nil {
                    throw APIError.validation
                }
                throw APIError.validation
            case 401:
                throw APIError.unauthorized
            case 403:
                throw APIError.forbidden
            case 404:
                throw APIError.notFound
            case 429:
                throw APIError.rateLimited
            default:
                throw APIError.server
            }
        }
    }

    private static func map(errors: [GraphQLError]) -> APIError {
        for error in errors {
            guard let code = error.extensions?.code?.uppercased() else { continue }
            switch code {
            case "UNAUTHENTICATED":
                return .unauthorized
            case "FORBIDDEN":
                return .forbidden
            case "BAD_USER_INPUT", "GRAPHQL_VALIDATION_FAILED":
                return .validation
            case "RATE_LIMIT_EXCEEDED":
                return .rateLimited
            default:
                continue
            }
        }
        return .validation
    }

    private static func map(_ error: URLError) -> APIError {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed:
            return .offline
        case .timedOut:
            return .timedOut
        case .cancelled:
            return .cancelled
        default:
            return .server
        }
    }

    // MARK: - Queries

    private static let loginQuery = """
    mutation Login($username: String!, $password: String!) {
      login(username: $username, password: $password) {
        token
      }
    }
    """

    private static let logoutQuery = """
    mutation Logout {
      logout {
        token
      }
    }
    """

    private static let currentUserQuery = """
    query CurrentUser {
      currentUser {
        _id
        displayName
        username
        slug
        pageUrl
        karma
        postCount
        bio
        createdAt
        profileImageId
      }
    }
    """

    private static let feedQuery = """
    query Feed($view: String!, $limit: Int!, $offset: Int!) {
      posts(input: {
        terms: {
          view: $view,
          limit: $limit,
          offset: $offset,
          forum: true
        }
      }) {
        results {
          _id
          title
          slug
          pageUrl
          postedAt
          modifiedAt
          frontpageDate
          curatedDate
          baseScore
          commentCount
          wordCount
          readTimeMinutes
          voteCount
          isBookmarked
          currentUserVote
          draft
          socialPreviewData {
            imageUrl
          }
          user {
            _id
            displayName
            username
            slug
            pageUrl
            karma
            postCount
          }
          coauthors {
            _id
            displayName
            username
            slug
          }
          tags {
            name
            slug
          }
        }
      }
    }
    """

    private static let userPostsQuery = """
    query UserPosts($userId: String!, $limit: Int!, $offset: Int!) {
      posts(input: {
        terms: {
          view: "userPosts",
          userId: $userId,
          limit: $limit,
          offset: $offset
        }
      }) {
        results {
          _id
          title
          slug
          pageUrl
          postedAt
          modifiedAt
          frontpageDate
          curatedDate
          baseScore
          commentCount
          wordCount
          readTimeMinutes
          draft
          user {
            _id
            displayName
            username
            slug
          }
          tags {
            name
            slug
          }
        }
      }
    }
    """

    private static let postQuery = """
    query Post($id: String!) {
      post(input: { selector: { _id: $id } }, allowNull: true) {
        result {
          _id
          title
          slug
          pageUrl
          postedAt
          modifiedAt
          frontpageDate
          curatedDate
          baseScore
          commentCount
          wordCount
          readTimeMinutes
          voteCount
          isBookmarked
          currentUserVote
          draft
          socialPreviewData {
            imageUrl
          }
          user {
            _id
            displayName
            username
            slug
            pageUrl
            karma
            postCount
          }
          coauthors {
            _id
            displayName
            username
            slug
          }
          tags {
            name
            slug
          }
          contents {
            html
            markdown
            originalContents {
              type
            }
          }
        }
      }
    }
    """

    private static let votePostQuery = """
    mutation VotePost($documentId: String!, $voteType: String!) {
      performVotePost(documentId: $documentId, voteType: $voteType) {
        document {
          _id
          baseScore
          currentUserVote
        }
      }
    }
    """

    private static let postVoteStateQuery = """
    query PostVoteState($id: String!) {
      post(input: { selector: { _id: $id } }, allowNull: true) {
        result {
          _id
          baseScore
          currentUserVote
        }
      }
    }
    """

    private static let commentsQuery = """
    query Comments($postId: String!, $limit: Int!) {
      comments(input: {
        terms: {
          view: "postCommentsTop",
          postId: $postId
        }
      }, limit: $limit) {
        results {
          _id
          parentCommentId
          topLevelCommentId
          contents {
            html
          }
          user {
            _id
            displayName
            username
            slug
          }
          baseScore
          postedAt
        }
      }
    }
    """

    private static let profileQuery = """
    query Profile($slug: String!) {
      users(input: {
        terms: {
          view: "usersProfile",
          slug: $slug
        }
      }, limit: 1) {
        results {
          _id
          displayName
          username
          slug
          pageUrl
          karma
          postCount
          bio
          createdAt
          profileImageId
        }
      }
    }
    """

    private static let draftsQuery = """
    query Drafts($limit: Int!, $offset: Int!) {
      posts(input: {
        terms: {
          view: "drafts",
          limit: $limit,
          offset: $offset
        }
      }) {
        results {
          _id
          title
          draft
          postedAt
          modifiedAt
          contents {
            html
            markdown
            originalContents {
              type
            }
          }
        }
      }
    }
    """

    private static let createDraftQuery = """
    mutation CreateDraft($data: CreatePostDataInput!) {
      createPost(data: $data) {
        data {
          _id
          title
          draft
          modifiedAt
          contents {
            originalContents {
              type
            }
          }
        }
      }
    }
    """

    private static let updateDraftQuery = """
    mutation UpdateDraft($id: String!, $data: UpdatePostDataInput!) {
      updatePost(selector: {_id: $id}, data: $data) {
        data {
          _id
          title
          draft
          modifiedAt
          contents {
            originalContents {
              type
            }
          }
        }
      }
    }
    """
}

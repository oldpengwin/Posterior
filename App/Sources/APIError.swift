import Foundation

enum APIError: Error, Equatable, Sendable {
    case offline
    case timedOut
    case cancelled
    case unauthorized
    case forbidden
    case notFound
    case rateLimited
    case server
    case malformedResponse
    case validation
    case responseTooLarge
    case graphQL(code: String)
    case keychain

    var userMessage: String {
        switch self {
        case .offline:
            return "LessWrong is unreachable. Check your connection and try again."
        case .timedOut:
            return "LessWrong took too long to respond. Try again."
        case .cancelled:
            return "The request was cancelled."
        case .unauthorized:
            return "Sign in to continue."
        case .forbidden:
            return "LessWrong did not allow that action for this account."
        case .notFound:
            return "That content is no longer available on LessWrong."
        case .rateLimited:
            return "LessWrong is rate-limiting requests. Wait a moment and try again."
        case .server:
            return "LessWrong had a problem. Try again."
        case .malformedResponse:
            return "LessWrong returned something this app could not read."
        case .validation:
            return "LessWrong did not accept that request."
        case .responseTooLarge:
            return "That response was too large to open safely."
        case .graphQL:
            return "LessWrong rejected the request."
        case .keychain:
            return "The saved session could not be read from this device."
        }
    }
}

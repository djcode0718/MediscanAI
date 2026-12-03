import Foundation
import SwiftUI

/// Central dependency container and runtime environment for MediScanAI iOS.
/// Provides configuration and dependency injection hooks for core services.
@Observable
public final class AppEnvironment {

    // MARK: - Application Metadata

    public let appName: String = "MediScanAI"
    public let appVersion: String = "1.0.0"
    public let buildNumber: String = "1"

    // MARK: - Core Networking Services

    public let networkConfiguration: NetworkConfiguration
    public let authProvider: AuthorizationHeaderProviding
    public let networkClient: NetworkClientProtocol
    public let networkMonitor: NetworkMonitoring
    public let keychain: KeychainStorageProtocol
    public let authManager: AuthManager
    public let serverConnectionManager: ServerConnectionManager

    /// Current base URL for server communications.
    public var defaultBaseURL: URL {
        networkConfiguration.baseURL
    }

    // MARK: - Initialization & Dependency Injection

    public init(
        networkConfiguration: NetworkConfiguration = NetworkConfiguration(),
        authProvider: AuthorizationHeaderProviding = InMemoryAuthorizationHeaderProvider(),
        keychain: KeychainStorageProtocol = KeychainStorage(),
        networkClient: NetworkClientProtocol? = nil,
        networkMonitor: NetworkMonitoring = NetworkMonitor(),
        authManager: AuthManager? = nil,
        serverConnectionManager: ServerConnectionManager? = nil
    ) {
        self.networkConfiguration = networkConfiguration
        self.authProvider = authProvider
        self.keychain = keychain
        self.networkMonitor = networkMonitor

        #if DEBUG
        let defaultTransport: NetworkTransport = ProcessInfo.processInfo.arguments.contains("-UITest_AuthenticatedUser")
            ? UITestStubNetworkTransport()
            : URLSessionTransport()
        #else
        let defaultTransport: NetworkTransport = URLSessionTransport()
        #endif

        let client = networkClient ?? NetworkClient(
            configuration: networkConfiguration,
            transport: defaultTransport,
            authProvider: authProvider
        )
        self.networkClient = client

        let manager = authManager ?? AuthManager(
            networkClient: client,
            keychain: keychain,
            authProvider: authProvider
        )
        self.authManager = manager

        let connManager = serverConnectionManager ?? ServerConnectionManager(
            networkClient: client,
            configuration: networkConfiguration,
            networkMonitor: networkMonitor
        )
        self.serverConnectionManager = connManager

        // Wire 401 automatic session revocation (AUTH-05)
        client.onUnauthorized = { [weak manager] in
            Task { @MainActor in
                manager?.handleUnauthorized()
            }
        }
    }
}

#if DEBUG
/// Deterministic local transport used exclusively when `-UITest_AuthenticatedUser`
/// is passed in XCUITests, preventing live localhost backend 401 responses from
/// evicting the mocked UI test session.
private final class UITestStubNetworkTransport: NetworkTransport {
    func execute(request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url ?? URL(string: "http://127.0.0.1:8000/")!
        let path = url.path
        let jsonString: String

        if path.contains("/api/analyses") {
            jsonString = #"{"items":[],"total":0,"limit":3,"offset":0}"#
        } else if path.contains("/api/health") {
            jsonString = #"{"status":"alive","app":"MediScanAI","environment":"uitest","timestamp":1700000000}"#
        } else if path.contains("/api/ready") {
            jsonString = #"{"status":"ready","app":"MediScanAI","environment":"uitest","components":{"database":"connected","models_loaded":"ready","ocr_prewarmed":"ready"}}"#
        } else {
            jsonString = "{}"
        }

        let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (Data(jsonString.utf8), response)
    }
}
#endif

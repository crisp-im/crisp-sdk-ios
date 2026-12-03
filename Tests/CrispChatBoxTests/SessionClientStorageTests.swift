@testable import CrispChatBox
import CrispDomain
import Foundation
import Testing
import TestMocks

@Suite("Session storage tests")
struct SessionClientStorageTests {
  /// The session JSON as the 2.x SDK stored it in the suite.
  static func legacySession(_ sessionId: String) -> Data {
    Data("""
    {"settings":{"pushNotificationsPermissionRequested":false},\
    "sessionId":"\(sessionId)","websiteId":"website-id"}
    """.utf8)
  }

  static func storedSession(_ sessionId: SessionId) throws -> Data {
    try JSONEncoder().encode(Session(websiteId: .mock, sessionId: sessionId))
  }

  @Test func keepsLegacySessionWithoutStandardState() throws {
    try self.withDefaults { standard, suite in
      suite.set(Self.legacySession("legacy-session"), forKey: "session")

      SessionClient.moveSessionState(from: standard, to: suite)

      let client = SessionClient.live(userDefaults: suite)
      #expect(client.load(.mock)?.sessionId == "legacy-session")
    }
  }

  @Test func replacesLegacySessionWithStandardState() throws {
    try self.withDefaults { standard, suite in
      suite.set(Self.legacySession("legacy-session"), forKey: "session")
      suite.set(Self.legacySession("legacy-previous"), forKey: "previous_session")
      try standard.set(Self.storedSession("current-session"), forKey: "session")

      SessionClient.moveSessionState(from: standard, to: suite)

      let client = SessionClient.live(userDefaults: suite)
      #expect(client.load(.mock)?.sessionId == "current-session")
      #expect(client.loadPrevious(.mock) == nil)
      #expect(standard.object(forKey: "session") == nil)
    }
  }

  /// A reset done in 3.x leaves only the previous session and the pending flag behind.
  @Test func doesNotRestoreLegacySessionAfterReset() throws {
    try self.withDefaults { standard, suite in
      suite.set(Self.legacySession("legacy-session"), forKey: "session")
      try standard.set(Self.storedSession("reset-session"), forKey: "previous_session")
      standard.set(true, forKey: "session_reset_pending")

      SessionClient.moveSessionState(from: standard, to: suite)

      let client = SessionClient.live(userDefaults: suite)
      #expect(client.load(.mock) == nil)
      #expect(client.loadPrevious(.mock)?.sessionId == "reset-session")
      #expect(client.isResetPending())
      #expect(standard.object(forKey: "previous_session") == nil)
      #expect(standard.object(forKey: "session_reset_pending") == nil)
    }
  }

  @Test func leavesForeignStandardKeysAlone() throws {
    try self.withDefaults { standard, suite in
      suite.set(Self.legacySession("legacy-session"), forKey: "session")
      standard.set("app-value", forKey: "session")

      SessionClient.moveSessionState(from: standard, to: suite)

      let client = SessionClient.live(userDefaults: suite)
      #expect(client.load(.mock)?.sessionId == "legacy-session")
      #expect(standard.string(forKey: "session") == "app-value")
    }
  }

  @Test func appliesPendingResetWithoutStandardSession() throws {
    try self.withDefaults { standard, suite in
      suite.set(Self.legacySession("legacy-session"), forKey: "session")
      standard.set(true, forKey: "session_reset_pending")

      SessionClient.moveSessionState(from: standard, to: suite)

      let client = SessionClient.live(userDefaults: suite)
      #expect(client.load(.mock) == nil)
      #expect(client.isResetPending())
      #expect(standard.object(forKey: "session_reset_pending") == nil)
    }
  }

  @Test func leavesUndecodableStandardDataAlone() throws {
    try self.withDefaults { standard, suite in
      let appData = Data("app-data".utf8)
      suite.set(Self.legacySession("legacy-session"), forKey: "session")
      standard.set(appData, forKey: "session")

      SessionClient.moveSessionState(from: standard, to: suite)

      let client = SessionClient.live(userDefaults: suite)
      #expect(client.load(.mock)?.sessionId == "legacy-session")
      #expect(standard.data(forKey: "session") == appData)
    }
  }

  @Test func movesOnlyOnce() throws {
    try self.withDefaults { standard, suite in
      try standard.set(Self.storedSession("current-session"), forKey: "session")
      SessionClient.moveSessionState(from: standard, to: suite)

      try standard.set(Self.storedSession("later-session"), forKey: "session")
      standard.set(true, forKey: "session_reset_pending")
      SessionClient.moveSessionState(from: standard, to: suite)

      let client = SessionClient.live(userDefaults: suite)
      #expect(client.load(.mock)?.sessionId == "current-session")
      #expect(!client.isResetPending())
      #expect(standard.data(forKey: "session") != nil)
      #expect(standard.bool(forKey: "session_reset_pending"))
    }
  }

  @Test func movesOnlyOnceWhenFirstMoveFoundNothing() throws {
    try self.withDefaults { standard, suite in
      suite.set(Self.legacySession("legacy-session"), forKey: "session")
      SessionClient.moveSessionState(from: standard, to: suite)

      standard.set(true, forKey: "session_reset_pending")
      SessionClient.moveSessionState(from: standard, to: suite)

      let client = SessionClient.live(userDefaults: suite)
      #expect(client.load(.mock)?.sessionId == "legacy-session")
      #expect(!client.isResetPending())
      #expect(standard.bool(forKey: "session_reset_pending"))
    }
  }

  private func withDefaults(
    _ body: (_ standard: UserDefaults, _ suite: UserDefaults) throws -> Void,
  ) throws {
    let standardName = "test-standard-\(UUID().uuidString)"
    let suiteName = "test-suite-\(UUID().uuidString)"
    let standard = try #require(UserDefaults(suiteName: standardName))
    let suite = try #require(UserDefaults(suiteName: suiteName))
    defer {
      standard.removePersistentDomain(forName: standardName)
      suite.removePersistentDomain(forName: suiteName)
    }
    try body(standard, suite)
  }
}

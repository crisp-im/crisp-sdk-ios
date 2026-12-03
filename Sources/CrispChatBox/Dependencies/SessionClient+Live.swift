import CrispDomain
import CrispLogging
import Foundation

private enum Key {
  static let currentSession = "session"
  static let previousSession = "previous_session"
  static let resetPending = "session_reset_pending"
  static let sessionStateMoved = "session_state_moved_from_standard_defaults"
}

package extension SessionClient {
  /// The client for the stored native session, shared by the API (which persists pending resets)
  /// and the host model.
  static let shared: Self = {
    // We store the session in our own suite so that our keys don't clash with the app's keys in
    // the standard defaults. The 2.x SDK used the same suite.
    guard let suite = UserDefaults(suiteName: "im.crisp.chatbox") else {
      log.error("Could not create the UserDefaults suite. Falling back to the standard defaults.")
      return .live(userDefaults: .standard)
    }
    moveSessionState(from: .standard, to: suite)
    return .live(userDefaults: suite)
  }()

  static func live(userDefaults: UserDefaults) -> Self {
    // https://developer.apple.com/forums/thread/757527?answerId=792408022#792408022
    nonisolated(unsafe) let userDefaults = userDefaults

    let encoder = JSONEncoder()
    let decoder = JSONDecoder()

    @Sendable func loadSession(forKey key: String, websiteId: WebsiteId) -> Session? {
      do {
        let session = try userDefaults.data(forKey: key)
          .map { data in try decoder.decode(Session.self, from: data) }

        guard session?.websiteId == websiteId else {
          userDefaults.removeObject(forKey: key)
          userDefaults.synchronize()
          return nil
        }

        return session
      } catch {
        log.error("Failed to load saved session. Reason: \(error.localizedDescription)")
        return nil
      }
    }

    @Sendable func saveSession(_ session: Session) {
      do {
        let data = try encoder.encode(session)
        userDefaults.set(data, forKey: Key.currentSession)
        userDefaults.synchronize()
        log.debug("Successfully saved session \(session.sessionId)")
      } catch {
        log.error("Failed to save session. Reason \(error.localizedDescription)")
      }
    }

    return .init(
      save: { newSession in
        saveSession(newSession)
      },
      load: { websiteId in
        loadSession(forKey: Key.currentSession, websiteId: websiteId)
      },
      loadPrevious: { websiteId in
        loadSession(forKey: Key.previousSession, websiteId: websiteId)
      },
      reset: {
        if let currentSessionData = userDefaults.data(forKey: Key.currentSession) {
          userDefaults.set(currentSessionData, forKey: Key.previousSession)
        }
        userDefaults.removeObject(forKey: Key.currentSession)
        userDefaults.synchronize()
      },
      resetPrevious: {
        userDefaults.removeObject(forKey: Key.previousSession)
        userDefaults.synchronize()
      },
      isResetPending: {
        userDefaults.bool(forKey: Key.resetPending)
      },
      setResetPending: { isPending in
        if isPending {
          userDefaults.set(true, forKey: Key.resetPending)
        } else {
          userDefaults.removeObject(forKey: Key.resetPending)
        }
        userDefaults.synchronize()
      },
      modifySettings: { websiteId, modify in
        guard var session = loadSession(forKey: Key.currentSession, websiteId: websiteId) else {
          return
        }
        modify(&session.settings)
        saveSession(session)
      },
    )
  }
}

extension SessionClient {
  /// Moves the session state that SDK versions 3.0 to 3.1.1 stored in `source` into
  /// `destination`.
  ///
  /// We run the move once and store a marker in `destination`, so that we never look at the
  /// app's keys in `source` on a later launch.
  ///
  /// When `source` holds none of the keys, we keep the 2.x session in `destination`, because the
  /// app either comes straight from 2.x or those versions never stored a session. Otherwise the
  /// state in `source` is newer and replaces the one in `destination` as a whole, so that a reset
  /// done in 3.x doesn't bring back the 2.x session. We only take values that decode as our own,
  /// so that we never touch an app's key of the same name.
  ///
  /// There is one moment in which 3.x holds none of the keys: after it completes a reset without
  /// a current session and before it stores the next session. We accept that an app killed in
  /// that moment gets the 2.x session back.
  static func moveSessionState(from source: UserDefaults, to destination: UserDefaults) {
    guard !destination.bool(forKey: Key.sessionStateMoved) else {
      return
    }

    let decoder = JSONDecoder()

    func session(forKey key: String) -> Data? {
      guard
        let data = source.data(forKey: key),
        (try? decoder.decode(Session.self, from: data)) != nil
      else {
        return nil
      }
      return data
    }

    let currentSession = session(forKey: Key.currentSession)
    let previousSession = session(forKey: Key.previousSession)
    let isResetPending = source.object(forKey: Key.resetPending) as? Bool == true

    guard currentSession != nil || previousSession != nil || isResetPending else {
      destination.set(true, forKey: Key.sessionStateMoved)
      destination.synchronize()
      return
    }

    destination.set(currentSession, forKey: Key.currentSession)
    destination.set(previousSession, forKey: Key.previousSession)
    destination.set(isResetPending ? true : nil, forKey: Key.resetPending)
    destination.set(true, forKey: Key.sessionStateMoved)
    destination.synchronize()

    if currentSession != nil {
      source.removeObject(forKey: Key.currentSession)
    }
    if previousSession != nil {
      source.removeObject(forKey: Key.previousSession)
    }
    if isResetPending {
      source.removeObject(forKey: Key.resetPending)
    }
    source.synchronize()

    log.debug("Moved the stored session state into the Crisp UserDefaults suite")
  }
}

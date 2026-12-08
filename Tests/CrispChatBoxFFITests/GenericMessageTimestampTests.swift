@testable import CrispChatBoxFFI
import CrispDomain
import Foundation
import Testing

struct GenericMessageTimestampTests {
  private let date = Date(timeIntervalSince1970: 1_765_190_000.123)
  private let milliseconds: Int64 = 1_765_190_000_123

  private var message: GenericMessage {
    GenericMessage(content: .text("hi"), origin: .chat, timestamp: self.date, from: .user)
  }

  @Test func encodesTimestampAsMillisecondsSince1970() throws {
    let json = try JSONSerialization.jsonObject(with: Data(jsEncode(self.message).utf8))

    let timestamp = try #require((json as? [String: Any])?["timestamp"] as? NSNumber)
    #expect(timestamp.int64Value == self.milliseconds)
  }

  @Test func decodesTimestampAsMillisecondsSince1970() throws {
    let decoder = JSONDecoder()
    decoder.userInfo[ConversationMessageDecodingContext.userInfoKey]
      = ConversationMessageDecodingContext()

    let decoded = try decoder.decode(
      GenericMessage.self,
      from: Data(jsEncode(self.message).utf8),
    )

    #expect(abs(decoded.timestamp.timeIntervalSince(self.date)) < 0.001)
  }
}

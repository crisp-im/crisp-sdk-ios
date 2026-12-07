@testable import CrispChatBox
import Foundation
import Testing

struct LinkDestinationTests {
  @Test(arguments: [
    ("https://example.com/article", LinkDestination.inAppBrowser),
    ("http://example.com", .inAppBrowser),
    ("HTTPS://example.com", .inAppBrowser),
    ("mailto:foo@bar.com", .system),
    ("MAILTO:foo@bar.com", .system),
    ("tel:+33600129711", .system),
    ("hostapp://settings", .ignored),
    ("maps://?q=Berlin", .ignored),
    ("httpx://example.com", .ignored),
    ("https-app://example.com", .ignored),
    ("sms:+33600129711", .ignored),
    ("file:///etc/hosts", .ignored),
    ("crisp-local://file/index.html", .ignored),
    ("example.com", .ignored),
  ])
  func opensWebMailAndPhoneLinksOnly(link: String, expected: LinkDestination) throws {
    let url = try #require(URL(string: link))

    #expect(LinkDestination(url: url) == expected)
  }
}

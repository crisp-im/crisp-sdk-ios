@testable import CrispChatBoxFFI
import CrispDomain
import Foundation
import Testing

struct LoadIndexHTMLTests {
  @Test func escapesMarkupInTokenId() throws {
    let html = try self.loadIndexHTML(tokenId: "x' onerror='alert(1)'><img src=\"x\">&")

    #expect(html.contains(
      "token-id='x&#39; onerror=&#39;alert(1)&#39;&gt;&lt;img src=&quot;x&quot;&gt;&amp;'",
    ))
  }

  @Test func keepsPlaceholderInTokenIdLiteral() throws {
    let html = try self.loadIndexHTML(tokenId: "{{CRISP_CLIENT_JS}}")

    #expect(html.contains("token-id='{{CRISP_CLIENT_JS}}'"))
  }

  @Test func insertsPlainValues() throws {
    let html = try self.loadIndexHTML(tokenId: "token-123")

    #expect(html.contains("website-id='website-123'"))
    #expect(html.contains("session-id=''"))
    #expect(html.contains("token-id='token-123'"))
    #expect(html.contains("browser-locales='[&quot;en&quot;]'"))
    #expect(html.contains("url-client-assets='crisp-local://file'"))
    #expect(!html.contains("{{"))
  }

  @Test func givesEveryInlineScriptTheNonceOfThePolicy() throws {
    let html = try self.loadIndexHTML(tokenId: "token-123")

    let nonce = try #require(self.policyNonce(in: html))
    let scripts = self.matches(of: "<script[^>]*>", in: html)

    #expect(scripts.count == 4)
    #expect(scripts.allSatisfy { $0.contains("nonce='\(nonce)'") })
  }

  @Test func usesANewNonceForEveryPage() throws {
    let first = try self.policyNonce(in: self.loadIndexHTML(tokenId: "token-123"))
    let second = try self.policyNonce(in: self.loadIndexHTML(tokenId: "token-123"))

    #expect(first != nil)
    #expect(first != second)
  }

  private func policyNonce(in html: String) -> String? {
    // The policy sits in an attribute of the page, so its quotes are escaped.
    self.matches(of: "(?<=script-src &#39;nonce-)[A-Za-z0-9-]+(?=&#39;)", in: html).first
  }

  /// We use NSRegularExpression because `Regex` needs iOS 16, and the deployment target of
  /// the tests is lower.
  private func matches(of pattern: String, in string: String) -> [String] {
    // swiftlint:disable:next force_try
    let regex = try! NSRegularExpression(pattern: pattern)
    let range = NSRange(string.startIndex..., in: string)
    return regex.matches(in: string, range: range).map {
      (string as NSString).substring(with: $0.range)
    }
  }

  @Test(arguments: [
    // Text without a known key stays unchanged.
    ("", ""),
    ("text", "text"),
    ("{{", "{{"),
    ("}}", "}}"),
    ("{{}}", "{{}}"),
    ("{{{{}}", "{{{{}}"),
    ("{{KEY", "{{KEY"),
    ("{{UNKNOWN}}", "{{UNKNOWN}}"),
    ("{{ KEY }}", "{{ KEY }}"),
    ("{{key}}", "{{key}}"),
    // Known keys are replaced, wherever they are.
    ("{{KEY}}", "v"),
    ("a {{KEY}} b {{KEY}}", "a v b v"),
    ("{{KEY}}{{KEY}}", "vv"),
    ("a {{KEY}} b {{UNKNOWN}} c", "a v b {{UNKNOWN}} c"),
    // Other braces don't hide a known key.
    ("{{{KEY}}}", "{v}"),
    ("{{{KEY}}} {{", "{v} {{"),
    ("f = () => {{ x {{KEY}} }}", "f = () => {{ x v }}"),
    // An inserted value is never scanned again.
    ("{{NESTED}}", "{{KEY}}"),
  ])
  func rendersTemplate(template: String, expected: String) {
    let values = ["KEY": "v", "NESTED": "{{KEY}}"]

    #expect(renderTemplate(template, values: values) == expected)
  }
}

private extension LoadIndexHTMLTests {
  func loadIndexHTML(tokenId: String) throws -> String {
    try CrispChatBoxFFI.loadIndexHTML(
      websiteId: WebsiteId(rawValue: "website-123"),
      sessionId: nil,
      tokenId: TokenId(rawValue: tokenId),
      resetsSession: false,
      locales: [LocaleId(identifier: "en")],
      presentation: .default,
      assetsURL: #require(URL(string: "crisp-local://file")),
    )
  }
}

import CrispClient
import CrispDomain
import Foundation

package enum Presentation: String {
  case `default`
  case sheet
}

package func loadIndexHTML(
  websiteId: WebsiteId,
  sessionId: SessionId?,
  tokenId: TokenId?,
  resetsSession: Bool,
  locales: [LocaleId],
  presentation: Presentation,
  assetsURL: URL,
) throws(CrispClientError) -> String {
  guard let url = Bundle.module.url(forResource: "index", withExtension: "html") else {
    throw .htmlMissing
  }

  let locales = locales
    .map { "\"\($0.identifier)\"" }
    .joined(separator: ",")

  let template: String
  do {
    template = try String(contentsOf: url, encoding: .utf8)
  } catch {
    throw .htmlReadFailed(url: url)
  }

  return renderTemplate(template, values: [
    "WEBSITE_ID": websiteId.rawValue.htmlAttributeEscaped,
    "SESSION_ID": (sessionId?.rawValue ?? "").htmlAttributeEscaped,
    "TOKEN_ID": (tokenId?.rawValue ?? "").htmlAttributeEscaped,
    "RESET_SESSION": resetsSession ? "true" : "false",
    "USER_LOCALES": "[\(locales)]".htmlAttributeEscaped,
    "PRESENTATION": presentation.rawValue.htmlAttributeEscaped,
    "MOBILE_SDK_ENABLED": "true",
    "CRISP_CLIENT_JS": CrispClient.generatedJS,
    "ASSETS_URL": assetsURL.absoluteString.htmlAttributeEscaped,
  ])
}

/// Replaces every `{{KEY}}` in the template whose key has a value, and keeps all other text,
/// including other braces. We scan the template once and never scan an inserted value, so that a
/// value containing `{{KEY}}` stays literal text.
func renderTemplate(_ template: String, values: [String: String]) -> String {
  var result = ""
  var rest = template[...]

  while let open = rest.range(of: "{{") {
    result += rest[..<open.lowerBound]

    let afterOpen = rest[open.upperBound...]
    if
      let close = afterOpen.range(of: "}}"),
      let value = values[String(afterOpen[..<close.lowerBound])]
    {
      result += value
      rest = afterOpen[close.upperBound...]
    } else {
      // These braces don't enclose a known key. We skip only the first brace, so that we still
      // find a placeholder that starts at the second brace or anywhere after it.
      result += "{"
      rest = rest[rest.index(after: open.lowerBound)...]
    }
  }

  return result + rest
}

extension String {
  /// The string as the value of a quoted HTML attribute. The host app supplies values such as the
  /// token ID, so we escape the characters that would end the attribute or start markup.
  var htmlAttributeEscaped: String {
    self
      .replacingOccurrences(of: "&", with: "&amp;")
      .replacingOccurrences(of: "'", with: "&#39;")
      .replacingOccurrences(of: "\"", with: "&quot;")
      .replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;")
  }
}

package func distBundleURL() throws(CrispClientError) -> URL {
  do {
    return try CrispWebClient.bundleURL()
  } catch {
    throw CrispClientError.bundleMissing
  }
}

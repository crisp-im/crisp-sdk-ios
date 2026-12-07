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

  // We generate a random value for every page load. WebKit runs an inline script only when its
  // nonce attribute has this value.
  let scriptNonce = UUID().uuidString

  return renderTemplate(template, values: [
    "CONTENT_SECURITY_POLICY": contentSecurityPolicy(scriptNonce: scriptNonce).htmlAttributeEscaped,
    "SCRIPT_NONCE": scriptNonce.htmlAttributeEscaped,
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

/// The policy for the chat page. We limit scripts to the bundled web client and our own inline
/// scripts, and requests to Crisp's hosts. We allow images, media and frames from any https host,
/// because conversations and helpdesk articles embed content from hosts we don't know.
func contentSecurityPolicy(scriptNonce: String) -> String {
  let bundle = "\(LocalFileSchemeHandler.scheme):"
  let crisp = "https://crisp.chat https://*.crisp.chat"

  return [
    "default-src 'none'",
    "script-src 'nonce-\(scriptNonce)' \(bundle)",
    // The web client injects its component styles as inline styles without a nonce, so we allow
    // inline styles.
    "style-src 'unsafe-inline' \(bundle)",
    "font-src data: \(bundle) \(crisp)",
    "img-src data: blob: https: \(bundle)",
    "media-src data: https: \(bundle)",
    "frame-src https:",
    "connect-src data: \(bundle) \(crisp) wss://*.crisp.chat https://hugo.ai",
    "worker-src blob: \(bundle)",
    "object-src 'none'",
    "base-uri 'none'",
    "form-action 'none'",
  ].joined(separator: "; ")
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

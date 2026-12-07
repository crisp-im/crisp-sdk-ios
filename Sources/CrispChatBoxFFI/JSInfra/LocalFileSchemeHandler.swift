import CrispLogging
import Foundation
import WebKit

package final class LocalFileSchemeHandler: NSObject, WKURLSchemeHandler {
  package nonisolated static let scheme = "crisp-local"
  package nonisolated static let host = "file"

  private let baseDir: URL

  package init(baseDir: URL) {
    self.baseDir = baseDir
  }

  package func webView(_: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
    guard let url = urlSchemeTask.request.url else {
      urlSchemeTask.didFailWithError(URLError(.badURL))
      return
    }

    guard let fileURL = self.fileURL(for: url) else {
      log.warn("[LocalFileSchemeHandler] Path is outside the bundle: \(url)")
      urlSchemeTask.didFailWithError(URLError(.noPermissionsToReadFile))
      return
    }

    #if DEBUG
      log.debug("[LocalFileSchemeHandler] \(url) → \(fileURL.path)")
    #endif

    guard let data = try? Data(contentsOf: fileURL) else {
      log.warn("[LocalFileSchemeHandler] File not found: \(fileURL.path)")
      urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
      return
    }

    let mimeType = switch fileURL.pathExtension {
    case "html": "text/html"
    case "js": "application/javascript"
    case "css": "text/css"
    case "json": "application/json"
    case "woff": "font/woff"
    case "woff2": "font/woff2"
    case "png": "image/png"
    case "svg": "image/svg+xml"
    case "jpg", "jpeg": "image/jpeg"
    default: "application/octet-stream"
    }

    guard let response = HTTPURLResponse(
      url: url,
      statusCode: 200,
      httpVersion: nil,
      headerFields: [
        "Content-Type": mimeType,
        "Access-Control-Allow-Origin": "*",
      ],
    ) else {
      urlSchemeTask.didFailWithError(URLError(.badURL))
      return
    }

    urlSchemeTask.didReceive(response)
    urlSchemeTask.didReceive(data)
    urlSchemeTask.didFinish()
  }

  package func webView(_: WKWebView, stop _: any WKURLSchemeTask) {}

  /// The file in `baseDir` that the URL's path names, e.g. `crisp-local://file/crisp-client.css`
  /// names `crisp-client.css`. Returns nil when the path leads outside `baseDir`.
  func fileURL(for url: URL) -> URL? {
    let path = url.path.hasPrefix("/") ? String(url.path.dropFirst()) : url.path

    // WebKit resolves `../` in a URL but keeps `..%2F`, which Foundation decodes to `../` in
    // `url.path`. We resolve the file URL ourselves and compare it with `baseDir`, so that we
    // never read a file outside the bundle.
    let baseDir = self.baseDir.standardizedFileURL.resolvingSymlinksInPath()
    let fileURL = baseDir.appendingPathComponent(path).standardizedFileURL.resolvingSymlinksInPath()

    guard fileURL.path.hasPrefix(baseDir.path + "/") else {
      return nil
    }

    return fileURL
  }
}

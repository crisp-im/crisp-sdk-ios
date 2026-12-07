@testable import CrispChatBoxFFI
import Foundation
import Testing

@MainActor
struct LocalFileSchemeHandlerTests {
  @Test(arguments: [
    // Paths inside the bundle name a file.
    ("crisp-local://file/index.html", "index.html"),
    ("crisp-local://file/javascripts/client.js", "javascripts/client.js"),
    ("crisp-local://file/javascripts%2Fclient.js", "javascripts/client.js"),
    ("crisp-local://file/javascripts/..%2Findex.html", "index.html"),
    // Paths that leave the bundle name no file.
    ("crisp-local://file/..%2Fsecret.txt", nil),
    ("crisp-local://file/%2E%2E%2Fsecret.txt", nil),
    ("crisp-local://file/javascripts/..%2F..%2Fsecret.txt", nil),
    ("crisp-local://file/..%2Fdist-other%2Fsecret.txt", nil),
    ("crisp-local://file/..%2Fdist", nil),
    ("crisp-local://file/", nil),
  ] as [(String, String?)])
  func servesFilesInsideTheBundleOnly(url: String, expectedPath: String?) throws {
    let baseDir = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
      .appendingPathComponent("dist", isDirectory: true)
    let handler = LocalFileSchemeHandler(baseDir: baseDir)

    let fileURL = try handler.fileURL(for: #require(URL(string: url)))

    let expected = expectedPath.map {
      baseDir.appendingPathComponent($0).standardizedFileURL.resolvingSymlinksInPath()
    }
    #expect(fileURL == expected)
  }
}

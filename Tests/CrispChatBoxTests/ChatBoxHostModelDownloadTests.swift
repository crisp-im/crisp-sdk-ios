@testable import CrispChatBox
import CrispChatBoxFFI
import Foundation
import Testing

@Suite("Download tests")
@MainActor struct ChatBoxHostModelDownloadTests {
  @Test(arguments: [
    ("https://storage.crisp.chat/file.pdf", true),
    ("HTTPS://storage.crisp.chat/file.pdf", true),
    ("http://storage.crisp.chat/file.pdf", false),
    ("file:///var/mobile/Library/Preferences/app.plist", false),
    ("data:text/plain,hello", false),
    ("crisp-local://file/index.html", false),
    ("httpsx://storage.crisp.chat/file.pdf", false),
  ])
  func downloadsOverHttpsOnly(url: String, downloads: Bool) throws {
    let model = ChatBoxHostModel { _ in }

    try model.onInterfaceAction(event: .download(url: url))

    if case .downloading = model.route {
      #expect(downloads)
    } else {
      #expect(!downloads)
    }
  }
}

private extension CrispClient.InterfaceActionEvent {
  static func download(url: String) throws -> Self {
    let json = """
    {
      "action": "download",
      "data": {
        "file": { "type": "application/pdf", "url": "\(url)", "name": "file.pdf" },
        "pointer": { "x": 10, "y": 20 }
      }
    }
    """
    return try JSONDecoder().decode(Self.self, from: Foundation.Data(json.utf8))
  }
}

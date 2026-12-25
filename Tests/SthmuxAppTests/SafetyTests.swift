import Foundation
import Testing
@testable import SthmuxApp

@MainActor @Test func testsNeverReachTheRealShellOrSettings() {
  let start = ProcessInfo.processInfo.environment
  #expect(start["ZDOTDIR"]?.contains("sthmux-shell-") == true)
  #expect(start["STHMUX_CONFIG"]?.contains("sthmux-test-config") == true)
  #expect(start["GHOSTTY_RESOURCES_DIR"]?.hasSuffix("Vendor/share/ghostty") == true)
  #expect(Theme(Engine.shared.config).opacity == 1)
}

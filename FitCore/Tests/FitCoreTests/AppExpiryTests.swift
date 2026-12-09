import Foundation
import Testing
@testable import FitCore

@Suite struct AppExpiryTests {
    @Test func readsExpirationFromSignedProfile() throws {
        // 실제 프로파일처럼 앞뒤에 서명(이진) 바이트가 붙은 plist
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>ExpirationDate</key><date>2026-09-22T09:57:40Z</date><key>Name</key><string>iOS Team Provisioning Profile</string></dict></plist>
        """
        var data = Data([0x30, 0x80, 0x06, 0x09, 0xFF, 0x00])
        data.append(Data(plist.utf8))
        data.append(Data([0x00, 0xA0, 0x82]))
        let d = try #require(AppExpiry.expirationDate(provisionData: data))
        #expect(d == ISO8601DateFormatter().date(from: "2026-09-22T09:57:40Z"))
        #expect(AppExpiry.expirationDate(provisionData: Data("garbage".utf8)) == nil)
    }

    @Test func levelsAndDaysLeft() {
        let exp = ISO8601DateFormatter().date(from: "2026-09-22T09:57:40Z")! // 한국 시간 18:57
        let day: TimeInterval = 24 * 3600
        #expect(AppExpiry.level(expiresAt: exp, now: exp.addingTimeInterval(-5 * day)) == .ok)
        #expect(AppExpiry.level(expiresAt: exp, now: exp.addingTimeInterval(-day)) == .soon)
        #expect(AppExpiry.level(expiresAt: exp, now: exp.addingTimeInterval(1)) == .expired)
        let sept17evening = ISO8601DateFormatter().date(from: "2026-09-17T10:00:00Z")! // 19:00 KST
        #expect(AppExpiry.daysLeft(expiresAt: exp, now: sept17evening) == 5)
        let sept22morning = ISO8601DateFormatter().date(from: "2026-09-22T00:30:00Z")! // 09:30 KST
        #expect(AppExpiry.daysLeft(expiresAt: exp, now: sept22morning) == 0)
    }
}

import XCTest
@testable import Studio

final class UpdateCheckerTests: XCTestCase {

    func testSemanticVersionComparison() {
        // Basic newer comparisons
        XCTAssertTrue(UpdateChecker.isNewer(remote: "3.1.0", current: "3.0.0"))
        XCTAssertTrue(UpdateChecker.isNewer(remote: "v3.10.0", current: "3.2.0"))
        XCTAssertTrue(UpdateChecker.isNewer(remote: "V4.0.0", current: "3.9.9"))
        XCTAssertTrue(UpdateChecker.isNewer(remote: "3.1.1", current: "3.1.0"))
        XCTAssertTrue(UpdateChecker.isNewer(remote: "3.1.0.1", current: "3.1.0"))
        XCTAssertTrue(UpdateChecker.isNewer(remote: "v3.2.0-rc1", current: "3.1.0"))

        // Equal and older versions must return false
        XCTAssertFalse(UpdateChecker.isNewer(remote: "3.1.0", current: "3.1.0"))
        XCTAssertFalse(UpdateChecker.isNewer(remote: "v3.1.0", current: "3.1"))
        XCTAssertFalse(UpdateChecker.isNewer(remote: "3.0.9", current: "3.1.0"))
        XCTAssertFalse(UpdateChecker.isNewer(remote: "2.9.9", current: "3.0.0"))

        // Malformed tags must safely return false
        XCTAssertFalse(UpdateChecker.isNewer(remote: "", current: "3.1.0"))
        XCTAssertFalse(UpdateChecker.isNewer(remote: "v", current: "3.1.0"))
        XCTAssertFalse(UpdateChecker.isNewer(remote: "release-alpha", current: "3.1.0"))
        XCTAssertFalse(UpdateChecker.isNewer(remote: "3..1", current: "3.1.0"))
        XCTAssertFalse(UpdateChecker.isNewer(remote: "-1.0.0", current: "3.1.0"))
        XCTAssertFalse(UpdateChecker.isNewer(remote: "3.2.0", current: "not-a-version"))
    }

    func testReleaseJSONParsingAssetPreferenceAndFallback() throws {
        // 1. Newer release with both .zip and .dmg prefers .dmg download URL.
        let dmgAndZipJSON = """
        {
          "tag_name": "v3.2.0",
          "body": "  - Improved SmartType\\n  - Faster A4 PDF export  ",
          "html_url": "https://github.com/florentkurtalani/1564-studio/releases/tag/v3.2.0",
          "assets": [
            {
              "name": "1564-Studio-3.2.0.zip",
              "browser_download_url": "https://github.com/florentkurtalani/1564-studio/releases/download/v3.2.0/1564-Studio-3.2.0.zip"
            },
            {
              "name": "1564-Studio-3.2.0.dmg",
              "browser_download_url": "https://github.com/florentkurtalani/1564-studio/releases/download/v3.2.0/1564-Studio-3.2.0.dmg"
            }
          ]
        }
        """
        let dmgResult = UpdateChecker.parseReleaseResponse(
            data: Data(dmgAndZipJSON.utf8),
            currentVersion: "3.1.0",
            language: .en
        )
        XCTAssertEqual(
            dmgResult,
            .updateAvailable(
                version: "3.2.0",
                releaseNotes: "- Improved SmartType\n  - Faster A4 PDF export",
                downloadURL: URL(string: "https://github.com/florentkurtalani/1564-studio/releases/download/v3.2.0/1564-Studio-3.2.0.dmg")!,
                releasePageURL: URL(string: "https://github.com/florentkurtalani/1564-studio/releases/tag/v3.2.0")!
            )
        )

        // 2. Newer release with only .zip asset uses .zip download URL.
        let zipOnlyJSON = """
        {
          "tag_name": "v3.2.0",
          "body": "Bug fixes.",
          "html_url": "https://github.com/florentkurtalani/1564-studio/releases/tag/v3.2.0",
          "assets": [
            {
              "name": "1564-Studio-3.2.0-arm64.zip",
              "browser_download_url": "https://github.com/florentkurtalani/1564-studio/releases/download/v3.2.0/1564-Studio-3.2.0-arm64.zip"
            }
          ]
        }
        """
        let zipResult = UpdateChecker.parseReleaseResponse(
            data: Data(zipOnlyJSON.utf8),
            currentVersion: "3.1.0",
            language: .en
        )
        if case .updateAvailable(let version, let notes, let downloadURL, let pageURL) = zipResult {
            XCTAssertEqual(version, "3.2.0")
            XCTAssertEqual(notes, "Bug fixes.")
            XCTAssertEqual(downloadURL.lastPathComponent, "1564-Studio-3.2.0-arm64.zip")
            XCTAssertEqual(pageURL.absoluteString, "https://github.com/florentkurtalani/1564-studio/releases/tag/v3.2.0")
        } else {
            XCTFail("Expected .updateAvailable for zip-only release, got \(zipResult)")
        }

        // 3. Newer release with no .dmg/.zip assets falls back cleanly to html_url.
        let noAssetJSON = """
        {
          "tag_name": "v3.3.0",
          "body": "",
          "html_url": "https://github.com/florentkurtalani/1564-studio/releases/tag/v3.3.0",
          "assets": [
            {
              "name": "SHA256SUMS.txt",
              "browser_download_url": "https://github.com/florentkurtalani/1564-studio/releases/download/v3.3.0/SHA256SUMS.txt"
            }
          ]
        }
        """
        let fallbackResult = UpdateChecker.parseReleaseResponse(
            data: Data(noAssetJSON.utf8),
            currentVersion: "3.1.0",
            language: .en
        )
        XCTAssertEqual(
            fallbackResult,
            .updateAvailable(
                version: "3.3.0",
                releaseNotes: "",
                downloadURL: URL(string: "https://github.com/florentkurtalani/1564-studio/releases/tag/v3.3.0")!,
                releasePageURL: URL(string: "https://github.com/florentkurtalani/1564-studio/releases/tag/v3.3.0")!
            )
        )

        // 4. Same or older release returns .upToDate.
        let upToDateResult = UpdateChecker.parseReleaseResponse(
            data: Data(dmgAndZipJSON.utf8),
            currentVersion: "3.2.0",
            language: .sq
        )
        XCTAssertEqual(upToDateResult, .upToDate(currentVersion: "3.2.0"))

        // 5. Malformed JSON or non-HTTPS URL returns .failed gracefully.
        let malformedResult = UpdateChecker.parseReleaseResponse(
            data: Data("{not json".utf8),
            currentVersion: "3.1.0",
            language: .en
        )
        if case .failed(let msg) = malformedResult {
            XCTAssertFalse(msg.isEmpty)
        } else {
            XCTFail("Expected .failed for malformed JSON")
        }

        let insecureJSON = """
        {
          "tag_name": "v3.9.0",
          "html_url": "http://example.com/release"
        }
        """
        let insecureResult = UpdateChecker.parseReleaseResponse(
            data: Data(insecureJSON.utf8),
            currentVersion: "3.1.0",
            language: .en
        )
        if case .failed = insecureResult {
            // ok
        } else {
            XCTFail("Expected .failed for non-HTTPS release URL")
        }

        // Verify configured endpoint matches expected GitHub Releases API path.
        XCTAssertEqual(
            UpdateChecker.latestReleaseEndpoint.absoluteString,
            "https://api.github.com/repos/\(UpdateChecker.githubRepo)/releases/latest"
        )
    }
}

import Foundation

@main
struct UpdateManifestTests {
    static func expect(_ value: @autoclosure () -> Bool, _ text: String) { precondition(value(), text) }
    static func data(_ json: String) -> Data { json.data(using: .utf8)! }

    static func main() {
        expect(AyuGramUpdates.channelURL == "https://t.me/NortGram", "Update notices use the NortGram channel")
        expect(AyuGramUpdates.manifestURL.absoluteString == "https://nortgram-badges.skytutorial.workers.dev/v1/updates/custom", "Updates use the NortGram manifest")
        let release = AyuGramUpdates.nortGramUpdate(data(#"{"build": 300000, "url": "https://t.me/NortGram", "ipa": {"custom": "https://example.org/file.ipa"}}"#), currentBuild: 200201)
        expect(release?.build == 300000 && release?.ipa.isEmpty == true, "Channel notices never install files")
        expect(AyuGramUpdates.nortGramUpdate(data(#"{"build": 300000, "url": "https://example.org"}"#), currentBuild: 1) == nil, "No alternate channel")
        let newer = AyuGramUpdates.parse(data(#"{"build": 200301, "version": "12.6", "url": "https://t.me/ayugramiosupdates/5"}"#), currentBuild: 200201)
        expect(newer == AyuGramUpdateInfo(build: 200301, version: "12.6", url: "https://t.me/ayugramiosupdates/5"), "A newer build is offered")
        expect(AyuGramUpdates.parse(data(#"{"build": 200201, "url": "https://t.me/x"}"#), currentBuild: 200201) == nil, "The same build is not offered")
        expect(AyuGramUpdates.parse(data(#"{"build": 100, "url": "https://t.me/x"}"#), currentBuild: 200201) == nil, "An older build is not offered")
        expect(AyuGramUpdates.parse(data(#"{"build": 300000, "url": "http://t.me/x"}"#), currentBuild: 1) == nil, "Only https links are accepted")
        expect(AyuGramUpdates.parse(data(#"{"build": "300000", "url": "https://t.me/x"}"#), currentBuild: 1)?.version == "300000", "A string build works and names the version")
        expect(AyuGramUpdates.parse(data("not json"), currentBuild: 1) == nil, "A broken manifest is ignored")
        let installable = AyuGramUpdates.parse(data(#"{"build": 300000, "url": "https://t.me/x", "ipa": {"standard": "https://github.com/a.ipa", "custom": "http://insecure/b.ipa"}}"#), currentBuild: 1)
        expect(installable?.ipa == ["standard": "https://github.com/a.ipa"], "IPA links are read per variant, https only")
        print("Update manifest: newer builds only, https links only")
    }
}

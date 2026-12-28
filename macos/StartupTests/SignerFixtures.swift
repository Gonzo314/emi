import Foundation

func signerFixtures() {
    var count = 0
    func expect(_ result: Bool, _ why: String) {
        guard result else { fatalError("Startup signer: " + why) }
        count += 1
    }
    let team = "ABCD123456"
    let prefix = "Developer ID Application: "
    let suffix = " (" + team + ")"
    for name in ["Example Inc.", "App & Co., Ltd.", "Пример", "株式会社テスト"] {
        expect(StartupSigner.developerName(prefix + name + suffix, team:team) == name, "publisher")
    }
    for name in ["", " ", " Example", "Example ", "Example\nTrusted", "Foo\u{202e}Bar",
                 "Foo\u{2066}Bar", "Foo\u{034F}Bar", "Foo\u{3164}Bar", "...", "Foo\u{200b}Bar", String(repeating:"A",count:91)] {
        expect(StartupSigner.developerName(prefix + name + suffix, team:team) == nil, "invalid publisher")
    }
    expect(StartupSigner.developerName("Apple Development: Example" + suffix, team:team) == nil, "development certificate")
    expect(StartupSigner.developerName(prefix + "Example" + suffix, team:"ABCD123457") == nil, "other team")
    expect(StartupSigner.developerName(prefix + "Example (ABCDEF\"000)", team:"ABCDEF\"000") == nil, "unsafe team")
    expect(StartupSigner.productName("com.example.Test-Agent_v2") == "Test-Agent_v2", "signed identifier")
    expect(StartupSigner.productName("org.example.SampleSync") == "Sample Sync","readable signed label")
    expect(StartupSigner.productName("org.example.Sync.Helper") == "Sync Helper","qualify generic helper")
    for id in ["", "com.foo.", ".app", "com..app", "A\nB", "test\0ignored", "a\" or true", "a/b",
               "com.\u{202e}spoof", String(repeating:"x",count:193)] {
        expect(StartupSigner.productName(id) == nil, "unsafe identifier")
    }
    expect(StartupSigner.productName(String(repeating:"x",count:100))?.count == 52, "bounded display")
    expect(StartupSigner.verify(executable:"relative") == nil, "relative path")
    expect(StartupSigner.verify(executable:"/usr/bin/true\0other") == nil, "embedded NUL")
    expect(StartupSigner.verify(executable:URL(fileURLWithPath:CommandLine.arguments[0]).path) == nil, "local test binary")
    let apple = StartupSigner.verify(executable:"/usr/bin/true")
    if unavailableTrust {
        expect(apple == nil,"reject when system trust is unavailable")
        print("Apple trust unavailable. Verified rejection only.")
    } else {
        expect(apple?.publisher == "Apple" && apple?.identifier == "com.apple.true", "Apple platform executable")
    }
    print("Startup signer: \(count) checks passed.")
}

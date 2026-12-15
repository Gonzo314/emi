import Foundation

var checks = 0
func inspect(_ raw:String, _ level: LinkReview.Level, _ host:String = "") {
    let r = LinkReview.check(raw)
    precondition(r.level == level && r.host == host, "Incorrect state or host at case \(checks+1)")
    precondition(!r.host.contains("PRIVATE") && !r.message.contains("PRIVATE"))
    checks += 1
}
inspect("https://example.test/PRIVATE?auth=PRIVATE#PRIVATE", .ordinary,"example.test")
inspect("https://mail.example.test:443/a@b",.ordinary,"mail.example.test")
inspect("HTTPS://ExAmple.TesT?contact=a@b",.ordinary,"example.test")
inspect("https://example.test:PRIVATE@notice.invalid/PRIVATE",.stop,"notice.invalid")
inspect("https://example.test@notice.invalid",.stop,"notice.invalid")
inspect("https://@notice.invalid",.stop,"notice.invalid")
inspect("https://example.test@x@notice.invalid",.unclear)
inspect("http://example.test",.review,"example.test")
inspect("https://example.test:8000",.review,"example.test")
inspect("https://192.0.2.1",.review,"192.0.2.1")
inspect("https://пример.рф/PRIVATE",.review,"xn--e1afmkfd.xn--p1ai")
inspect("https://xn--e1afmkfd.xn--p1ai",.review,"xn--e1afmkfd.xn--p1ai")
inspect("https://a.b.c.d.example.test",.review,"a.b.c.d.example.test")
inspect("https://a.test/p?q=https://other.invalid",.ordinary,"a.test")
inspect("https://example.test/тест",.ordinary,"example.test")
for raw in ["","hello","https:","https:///blank","file:///PRIVATE","//example.test","mailto:PRIVATE",
            "https://a..test","https://a.test:0","https://a.test:70000","https://a.test:-1",
            "https://a.test:","https://a.test:foo","https://a.test\\@b.test",
            "https://a.test\u{202e}b.test","https://a.test\nb.test","https://a.test\u{200b}",
            "https://a.test%2fb.test","https://[::1]","https://127.1",
            "https://a.test./", "https://a.test/a b", "https://-a.test",
            "https://a.test/" + String(repeating:"x",count:4096)] {
    inspect(raw,.unclear)
}
let longest = [63,63,63,61].map{String(repeating:"x",count:$0)}.joined(separator:".")
inspect("https://"+longest,.ordinary,longest)
inspect("https://"+longest+"a",.unclear)
inspect("https://a.test/\u{2066}a",.unclear)
inspect("https://user@a.test:8080",.stop,"a.test")
inspect("https://a.test:443",.ordinary,"a.test")
print("Local link cases passed:", checks)

import Foundation

let missing = PrivacyReview.describe(nil)
precondition(missing.contains("unavailable") && !missing.contains("No active"))
let none = PrivacyReview.describe([])
precondition(none.contains("No active input identified"))
let active = PrivacyReview.describe(["org.demo.App", "org.demo.App", "demo\n\u{202e}.app", nil])
precondition(active.contains("could not be checked") && active.contains("demo??.app"))
precondition(active.components(separatedBy: "org.demo.App").count == 2)
precondition(active.contains("does not prove") && active.contains("Full Disk Access"))
let many = PrivacyReview.describe((0..<20).map { "app\($0)" })
precondition(many.contains("8 more"))
print("Audio activity and privacy guidance · synthetic cases passed.")

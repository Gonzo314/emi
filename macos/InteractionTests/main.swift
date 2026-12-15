// Deterministic contract tests, including stale dismissals after a reopen.
private var count = 0
private var ui = Interaction()
private func check(_ event: Interaction.Request, _ action: Interaction.Response, _ open: Bool) {
    precondition(ui.receive(event) == action, "Wrong response to \(event)")
    precondition(ui.visible == open, "Wrong panel state after \(event)")
    count += 1
}
private let left = Interaction.Request.click(right: false, control: false, count: 1)
private let double = Interaction.Request.click(right: false, control: false, count: 2)
private let right = Interaction.Request.click(right: true, control: false, count: 1)
private let ctrl = Interaction.Request.click(right: false, control: true, count: 1)
check(.close, .ignore, false)
check(left, .show, true)
let first = ui.generation
check(double, .show, true)
check(.open, .show, true)
precondition(ui.generation == first)
check(left, .hide, false)
check(double, .show, true)
precondition(ui.generation != first)
check(.outside(first), .ignore, true)
check(.outside(ui.generation), .hide, false)
check(.outside(ui.generation), .ignore, false)
check(right, .menu, false)
check(.details, .showDetails, true)
check(right, .menu, false)
check(.open, .show, true)
check(.details, .showDetails, true)
check(.close, .hide, false)
check(ctrl, .menu, false)
check(left, .show, true)
check(ctrl, .menu, false)
check(.click(right:true, control:true, count:2), .menu, false)
check(.click(right:false, control:false, count:0), .show, true)
check(.close, .hide, false)
for _ in 0..<100 {
    let old = ui.generation
    check(left, .show, true)
    check(.outside(old), .ignore, true)
    check(.outside(ui.generation), .hide, false)
}
print("Interaction checks passed:", count)

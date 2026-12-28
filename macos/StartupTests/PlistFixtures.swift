import Foundation

// Only in-memory jobs. No launch, path lookup, reads or real user records.
func plistFixtures() {
    var count = 0
    func expect(_ data: Data, _ wanted: String?, _ test: String) {
        precondition(StartupPlist.executable(in: data) == wanted, test)
        count += 1
    }
    func encode(_ job: Any, _ format: PropertyListSerialization.PropertyListFormat) -> Data {
        try! PropertyListSerialization.data(fromPropertyList: job, format: format, options: 0)
    }
    func check(_ job: Any, _ expected: String? = nil, _ name: String = "Unsupported job") {
        for f in [PropertyListSerialization.PropertyListFormat.xml,.binary] { expect(encode(job,f), expected, name) }
    }
    let file = "/Applications/Sample Helper.app/Contents/MacOS/Sample Helper"
    let helper = "/Library/Application Support/Example/Current/Service.app/Contents/MacOS/Service"
    let flags = ["--wake-all","--enable-logging","--vmodule=*/components/update_client/*=2,*/service/*=2","--system"]
    check(["Program":file], file, "Program alone")
    check(["Program":file,"ProgramArguments":[file,"-start","--interval=120","--idle=true"]], file, "Same target twice")
    check(["ProgramArguments":[helper]+flags, "Label":"org.example.service", "StartInterval":3600,
           "AssociatedBundleIdentifiers":["org.example.service"],"AbandonProcessGroup":true,
           "LimitLoadToSessionType":"System"],helper,"System service")
    check(["ProgramArguments":[helper]+flags.dropLast(),"Label":"org.example.helper","StartInterval":3600,
           "KeepAlive":["PathState":["/tmp/synthetic":true]],"LimitLoadToSessionType":"Aqua"],helper,"User service")
    let cyrillic = "/Applications/Проект.app/Contents/MacOS/Проект"
    check(["Program":cyrillic],cyrillic,"Non-ASCII path")
    check(["Program":file, "TestArray":Array(repeating:"Shared",count:50)],file,"Extended count and shared scalar")
    check(["Program":file, "TestString":String(repeating:"A",count:900)],file,"Two-byte offsets")
    check(["Program":file,"ProgramArguments":[helper]])
    check(["Program":file,"ProgramArguments":[]])
    check(["Program":file,"ProgramArguments":"not an array"])
    check(["Program":3,"ProgramArguments":[file]])
    check(["ProgramArguments":[file,true]])
    check(["ProgramArguments":[file]+Array(repeating:"--flag",count:24)])
    check(["ProgramArguments":[file,"--"+String(repeating:"q",count:512)]])
    check(["ProgramArguments":[]])
    check(["Label":"org.example.empty"])
    check([file])
    for key in ["EnvironmentVariables","UserEnvironmentVariables","RootDirectory","WorkingDirectory","BundleProgram",
                "EnableGlobbing","DYLD_LIBRARY_PATH","DYLD_INSERT_LIBRARIES","PATH"] {
        check(["Program":file,key:"redacted"],nil,key)
    }
    for path in ["", "/", "/single","helper","./relative","~/Tool","/A/B/","/A//B","/A/./B","/A/../B",
                 "/A/raw*.bin","/A/raw?","/A/[ab]","/A/$HOME","/A/\u{202e}name","/A/\u{2066}x","/A/\u{200b}x",
                 "/A/\nname","/A/\tname","/A/" + String(repeating:"W",count:256), "/bin/sh","/usr/bin/env",
                 "/usr/bin/osascript","/usr/bin/python3.12","/usr/bin/open","/Applications/a.sh","/Temp/sample.command"] {
        check(["ProgramArguments":[path]],nil,"Indirect or unsafe path")
    }
    for arg in ["","-c","-e","--","mail","/tmp/file","--eval=1","--load-extension=/tmp","--LOAD-plugin",
                "--enable-extensions","--import","--script","--dyld","--debug","--command","--flag=*.txt",
                "--arg=../bin","--env","--arg=\u{202e}x","--one\ntwo","--vmodule=../hidden","--vmodule=foo;bar",
                "--vmodule","--vmodule=/tmp/path","--vmodule=../hidden=1","--vmodule=*=yes"] {
        check(["ProgramArguments":[file,arg]],nil,"Indirect or unsupported arguments")
    }
    var nested: Any = "value"
    for _ in 0..<26 { nested = [nested] }
    check(["Program":file,"Other":nested])
    let valid = "<dict><key>Program</key><string>\(file)</string></dict>"
    for xml in ["<plist>\(valid)</plist>", "<?xml version=\"1.0\"?><plist version=\"1.0\">\(valid)</plist>"] {
        expect(Data(xml.utf8),file,"Simple XML")
    }
    for invalid in ["", "{ Program = \"\(file)\"; }", "<plist>\(valid)</plist>junk", "<plist><!ENTITY x 'test'>\(valid)</plist>",
                    "<!DOCTYPE plist PUBLIC \"x\" \"z\" [<!ENTITY x 'y'>]><plist>\(valid)</plist>",
                    "<plist><dict><key>Program</key><string>\(file)</string><key>Program</key><string>\(helper)</string></dict></plist>",
                    "<plist>\(valid)</plist><plist></plist>",
                    "<?xml version=\"1.0\" encoding=\"UTF-16\"?><plist>\(valid)</plist>",
                    "bplist00", "<plist>\(valid)"] {
        expect(Data(invalid.utf8),nil,"Bad envelope or duplicate")
    }
    expect(Data(repeating:0x20,count:65_537),nil,"Input cap")
    let good = encode(["Program":file],.binary)
    for n in [0,8,12,30,good.count-1] { expect(good.prefix(n),nil,"Truncated binary") }
    for offset in [1,9,17,25,26] {
        var malformed = good
        malformed[malformed.count-offset] = 0xff
        expect(malformed,nil,"Invalid binary trailer")
    }
    var cycle = good
    // Native serialization puts the top-level, one-pair dictionary at offset 8.
    if cycle[8] == 0xd1 && cycle[cycle.count-25] == 1 {
        cycle[10] = 0
        expect(cycle,nil,"Self reference")
    }
    print("Startup plist: \(count) synthetic cases passed.")
}

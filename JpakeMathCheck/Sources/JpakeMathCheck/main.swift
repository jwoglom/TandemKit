import Foundation

print("Int is \(MemoryLayout<Int>.size) bytes")

var failed = false
for check in SHA256.checks + NativeP256KnownAnswers.checks {
    let failures = check.failures()
    print("\(failures.isEmpty ? "ok  " : "FAIL") \(check.name)")
    for failure in failures {
        print("     \(failure)")
    }
    failed = failed || !failures.isEmpty
}
exit(failed ? 1 : 0)

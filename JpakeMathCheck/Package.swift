// swift-tools-version: 5.9
import PackageDescription

// NativeP256 and EcJpake on their own, which scripts/jpake-32bit-check.sh builds for wasm32, where Int is 32 bits:
// the TandemKit package does not build for WASI. Their sources and checks are symlinks into Sources/ and Tests/.
let package = Package(
    name: "JpakeMathCheck",
    targets: [
        .executableTarget(name: "JpakeMathCheck")
    ]
)

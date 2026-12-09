// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "FitCore",
    defaultLocalization: "ko",
    // ⚠️ macOS 플랫폼을 명시하면 Command Line Tools만 있을 때 Swift Testing 매크로
    // 플러그인이 로드되지 않는다 (swift test 빌드 실패). Xcode가 설치된 뒤로는 문제없다.
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "FitCore", targets: ["FitCore"]),
        .executable(name: "fitcore-preview", targets: ["fitcore-preview"]),
    ],
    targets: [
        .target(name: "FitCore", resources: [.process("Resources")]),
        .executableTarget(name: "fitcore-preview", dependencies: ["FitCore"]),
        .testTarget(name: "FitCoreTests", dependencies: ["FitCore"]),
    ]
)

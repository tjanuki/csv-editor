// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CSVEditor",
    platforms: [.macOS(.v13)],
    targets: [
        // Parsing, writing and the editable grid model. No AppKit, so it is unit-testable.
        .target(name: "CSVCore"),
        // The macOS app (AppKit, document-based).
        .executableTarget(name: "CSVEditor", dependencies: ["CSVCore"]),
        .testTarget(name: "CSVCoreTests", dependencies: ["CSVCore"]),
    ]
)

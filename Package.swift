// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "MarkdownNotes",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "MarkdownNotes", targets: ["MarkdownNotes"])
    ],
    dependencies: [
        // GitHub-flavored Markdown parser/renderer (cmark-gfm), maintained by the Swift project.
        .package(url: "https://github.com/swiftlang/swift-cmark.git", from: "0.6.0")
    ],
    targets: [
        .executableTarget(
            name: "MarkdownNotes",
            dependencies: [
                .product(name: "cmark-gfm", package: "swift-cmark"),
                .product(name: "cmark-gfm-extensions", package: "swift-cmark"),
            ],
            path: "Sources/MarkdownNotes"
        )
    ]
)

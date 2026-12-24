import Foundation

/// What a file is, and so what deleting it costs.
public enum CleanKind: String, Codable, CaseIterable, Sendable {
    case appCaches, browserCaches, logs, crashReports
    case xcodeBuilds, deviceSupport, simulatorCaches, packageCaches, projectBuilds, models, xcodeArchives
    case oldDownloads, largeFiles, deviceBackups

    public enum Group: CaseIterable, Sendable { case apps, developer, ownFiles }

    public enum Level: Comparable, Sendable {
        /// Made again when it is needed.
        case comesBack
        case lookFirst
        /// Can hold something that exists nowhere else.
        case careful
    }

    public var group: Group {
        switch self {
        case .appCaches, .browserCaches, .logs, .crashReports: .apps
        case .oldDownloads, .largeFiles, .deviceBackups: .ownFiles
        default: .developer
        }
    }

    public var level: Level {
        switch self {
        case .appCaches, .browserCaches, .logs, .crashReports, .xcodeBuilds, .simulatorCaches, .packageCaches:
            .comesBack
        case .deviceSupport, .projectBuilds, .models, .oldDownloads: .lookFirst
        case .xcodeArchives, .largeFiles, .deviceBackups: .careful
        }
    }
}

/// One place to look at. New ones need no other code.
public struct CleanRule: Equatable, Sendable {
    public let kind: CleanKind
    /// In the home folder.
    public let path: String
    /// True lists everything inside, false the folder itself.
    public let takesContents: Bool
    /// The app that should be closed first.
    public let owner: String?

    init(_ kind: CleanKind, _ path: String, contents: Bool = false, owner: String? = nil) {
        self.kind = kind
        self.path = path
        takesContents = contents
        self.owner = owner
    }

    public static let all: [CleanRule] = [
        CleanRule(.browserCaches, "Library/Caches/Google/Chrome", owner: "com.google.Chrome"),
        CleanRule(.browserCaches, "Library/Caches/BraveSoftware", owner: "com.brave.Browser"),
        CleanRule(.browserCaches, "Library/Caches/Microsoft Edge", owner: "com.microsoft.edgemac"),
        CleanRule(.browserCaches, "Library/Caches/Arc", owner: "company.thebrowser.Browser"),
        CleanRule(.browserCaches, "Library/Caches/Vivaldi", owner: "com.vivaldi.Vivaldi"),
        CleanRule(.browserCaches, "Library/Caches/Firefox", owner: "org.mozilla.firefox"),
        CleanRule(.logs, "Library/Logs", contents: true),
        CleanRule(.crashReports, "Library/Logs/DiagnosticReports", contents: true),
        CleanRule(
            .xcodeBuilds, "Library/Developer/Xcode/DerivedData", contents: true, owner: "com.apple.dt.Xcode"),
        CleanRule(.xcodeArchives, "Library/Developer/Xcode/Archives", contents: true),
        CleanRule(.deviceSupport, "Library/Developer/Xcode/iOS DeviceSupport", contents: true),
        CleanRule(.deviceSupport, "Library/Developer/Xcode/watchOS DeviceSupport", contents: true),
        CleanRule(.deviceSupport, "Library/Developer/Xcode/tvOS DeviceSupport", contents: true),
        CleanRule(
            .simulatorCaches, "Library/Developer/CoreSimulator/Caches", contents: true,
            owner: "com.apple.iphonesimulator"),
        CleanRule(.packageCaches, "Library/Caches/Homebrew"),
        CleanRule(.packageCaches, "Library/Caches/CocoaPods"),
        CleanRule(.packageCaches, "Library/Caches/org.swift.swiftpm"),
        CleanRule(.packageCaches, "Library/Caches/Yarn"),
        CleanRule(.packageCaches, "Library/Caches/pip"),
        CleanRule(.packageCaches, "Library/Caches/go-build"),
        CleanRule(.packageCaches, "Library/Caches/ms-playwright"),
        CleanRule(.packageCaches, ".npm/_cacache"),
        CleanRule(.packageCaches, ".npm/_npx"),
        CleanRule(.packageCaches, ".bun/install/cache"),
        CleanRule(.packageCaches, ".cache/uv"),
        CleanRule(.packageCaches, ".cache/pip"),
        CleanRule(.packageCaches, ".cache/pre-commit"),
        CleanRule(.packageCaches, ".cache/puppeteer"),
        CleanRule(.packageCaches, ".cargo/registry/cache"),
        CleanRule(.packageCaches, ".cargo/registry/src"),
        CleanRule(.packageCaches, ".gradle/caches"),
        CleanRule(.packageCaches, ".pub-cache/hosted"),
        CleanRule(.models, ".cache/huggingface"),
        CleanRule(.models, ".cache/torch"),
        CleanRule(.models, ".ollama/models", owner: "com.electron.ollama"),
        CleanRule(.appCaches, "Library/Caches", contents: true),
        CleanRule(.deviceBackups, "Library/Application Support/MobileSync/Backup", contents: true),
    ]

    /// Whether another, more exact rule speaks for this file, or for something inside it.
    public func leaves(_ path: String) -> Bool {
        takesContents
            && Self.all.contains {
                $0 != self && $0.path != self.path
                    && (SafePaths.isInside($0.path, path)
                        || SafePaths.isInside(path, $0.path) && $0.path.count > self.path.count)
            }
    }

    /// macOS and Snugbar keep more than copies in some of these.
    public static func isLeftAlone(cache name: String) -> Bool {
        let name = name.lowercased()
        return [
            "com.apple.", "cloudkit", "familycircle", "passkit", "gamekit", "icloud", "app.snugbar.",
            "geoservices", ".",
        ]
        .contains(where: name.hasPrefix)
    }
}

/// Folders that a project's own tools make, and can make again.
public enum ProjectRules {
    /// - Parameter siblings: names beside the folder, which prove what made it.
    public static func isBuild(_ folder: String, siblings: Set<String>) -> Bool {
        func has(_ names: String...) -> Bool { names.contains(where: siblings.contains) }
        return switch folder {
        case "node_modules", ".next", ".nuxt", ".parcel-cache", ".turbo", ".expo": has("package.json")
        case ".build": has("Package.swift")
        case "Pods": has("Podfile")
        case "target": has("Cargo.toml", "pom.xml")
        case ".dart_tool": has("pubspec.yaml")
        case ".gradle": has("build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts")
        case "build":
            has(
                "pubspec.yaml", "build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts",
                "CMakeLists.txt")
        case "DerivedData": siblings.contains { $0.hasSuffix(".xcodeproj") || $0.hasSuffix(".xcworkspace") }
        default: false
        }
    }
}

import Foundation

let fm = FileManager.default
let infoData = try Data(contentsOf: URL(fileURLWithPath: "MeloRoam/Info.plist"))
let info = try PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any]

// Info.plist is the source of truth. Xcode can strip these two keys because GENERATE_INFOPLIST_FILE
// injects them, so fall back to the version already in the generated project.
func value(in text: String, pattern: String) -> String? {
    guard let regex = try? NSRegularExpression(pattern: pattern),
        let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
        let range = Range(match.range(at: 1), in: text)
    else { return nil }
    return String(text[range])
}
var appVersion = info?["CFBundleShortVersionString"] as? String
var buildNumber = info?["CFBundleVersion"] as? String
if appVersion == nil || buildNumber == nil {
    if let existing = try? String(contentsOfFile: "MeloRoam.xcodeproj/project.pbxproj", encoding: .utf8) {
        appVersion = appVersion ?? value(in: existing, pattern: "MARKETING_VERSION = ([0-9.]+)")
        buildNumber = buildNumber ?? value(in: existing, pattern: "CURRENT_PROJECT_VERSION = ([0-9]+)")
    }
    if let v = appVersion, let b = buildNumber {
        print("note: version and build number taken from project.pbxproj (\(v) build \(b))")
    }
}
guard let appVersion, let buildNumber else {
    fatalError("Cannot determine the app version: set CFBundleShortVersionString and CFBundleVersion.")
}

let sources = (fm.enumerator(atPath: "MeloRoam")?.allObjects as? [String] ?? [])
    .filter { $0.hasSuffix(".swift") }.sorted().map { "MeloRoam/" + $0 }
let shareSources = (fm.enumerator(atPath: "MeloRoamShareExtension")?.allObjects as? [String] ?? [])
    .filter { $0.hasSuffix(".swift") }.sorted().map { "MeloRoamShareExtension/" + $0 }
let hasShareExtension = !shareSources.isEmpty && fm.fileExists(atPath: "MeloRoamShareExtension/Info.plist")

func id(_ value: Int) -> String { String(format: "%024X", value) }
var objects: [String] = []
var sourceRefs: [String] = []
var sourceBuilds: [String] = []
for (index, path) in sources.enumerated() {
    let ref = id(100 + index), build = id(200 + index)
    objects.append(
        "\(ref) = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = \"\(path)\"; sourceTree = SOURCE_ROOT; };"
    )
    objects.append("\(build) = {isa = PBXBuildFile; fileRef = \(ref); };")
    sourceRefs.append(ref)
    sourceBuilds.append(build)
}

var shareSourceRefs: [String] = []
var shareSourceBuilds: [String] = []
if hasShareExtension {
    for (index, path) in shareSources.enumerated() {
        let ref = id(1100 + index), build = id(1200 + index)
        objects.append(
            "\(ref) = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = \"\(path)\"; sourceTree = SOURCE_ROOT; };"
        )
        objects.append("\(build) = {isa = PBXBuildFile; fileRef = \(ref); };")
        shareSourceRefs.append(ref)
        shareSourceBuilds.append(build)
    }
}

var extraGroupRefs: [String] = []
var extraResourceBuilds: [String] = []
var shareResourceBuilds: [String] = []

if fm.fileExists(atPath: "LICENSE") {
    objects.append(
        "\(id(311)) = {isa = PBXFileReference; lastKnownFileType = text; path = LICENSE; sourceTree = SOURCE_ROOT; };"
    )
    objects.append("\(id(312)) = {isa = PBXBuildFile; fileRef = \(id(311)); };")
    extraGroupRefs.append(id(311))
    extraResourceBuilds.append(id(312))
}
if fm.fileExists(atPath: "MeloRoam/Localizable.xcstrings") {
    objects.append(
        "\(id(313)) = {isa = PBXFileReference; lastKnownFileType = text.json.xcstrings; path = MeloRoam/Localizable.xcstrings; sourceTree = SOURCE_ROOT; };"
    )
    objects.append("\(id(314)) = {isa = PBXBuildFile; fileRef = \(id(313)); };")
    extraGroupRefs.append(id(313))
    extraResourceBuilds.append(id(314))
    if hasShareExtension {
        objects.append("\(id(518)) = {isa = PBXBuildFile; fileRef = \(id(313)); };")
        shareResourceBuilds.append(id(518))
    }
}
let hasStoreKitConfig = fm.fileExists(atPath: "MeloRoam/MeloRoam.storekit")
if hasStoreKitConfig {
    objects.append(
        "\(id(315)) = {isa = PBXFileReference; lastKnownFileType = text.json.storekit; path = MeloRoam/MeloRoam.storekit; sourceTree = SOURCE_ROOT; };"
    )
    extraGroupRefs.append(id(315))
}
let hasAppEntitlements = fm.fileExists(atPath: "MeloRoam/MeloRoam.entitlements")
if hasAppEntitlements {
    objects.append(
        "\(id(316)) = {isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = MeloRoam/MeloRoam.entitlements; sourceTree = SOURCE_ROOT; };"
    )
    extraGroupRefs.append(id(316))
}

var productRefs = [id(305)]
var projectTargets = [id(4)]
var appBuildPhases = [id(5), id(6), id(7)]
var appDependencies: [String] = []

if hasShareExtension {
    objects += [
        "\(id(500)) = {isa = PBXFileReference; explicitFileType = \"wrapper.app-extension\"; includeInIndex = 0; path = MeloRoamShareExtension.appex; sourceTree = BUILT_PRODUCTS_DIR; };",
        "\(id(501)) = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = MeloRoamShareExtension/Info.plist; sourceTree = SOURCE_ROOT; };",
        "\(id(502)) = {isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = MeloRoamShareExtension/MeloRoamShareExtension.entitlements; sourceTree = SOURCE_ROOT; };",
        "\(id(503)) = {isa = XCSwiftPackageProductDependency; package = \(id(400)); productName = MeloRoamCore; };",
        "\(id(504)) = {isa = PBXBuildFile; productRef = \(id(503)); };",
        "\(id(505)) = {isa = PBXNativeTarget; buildConfigurationList = \(id(510)); buildPhases = (\(id(506)), \(id(507)), \(id(508))); buildRules = (); dependencies = (); name = MeloRoamShareExtension; packageProductDependencies = (\(id(503))); productName = MeloRoamShareExtension; productReference = \(id(500)); productType = \"com.apple.product-type.app-extension\"; };",
        "\(id(506)) = {isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = (\(shareSourceBuilds.joined(separator: ","))); runOnlyForDeploymentPostprocessing = 0; };",
        "\(id(507)) = {isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (\(id(504))); runOnlyForDeploymentPostprocessing = 0; };",
        "\(id(508)) = {isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = (\(shareResourceBuilds.joined(separator: ","))); runOnlyForDeploymentPostprocessing = 0; };",
        "\(id(510)) = {isa = XCConfigurationList; buildConfigurations = (\(id(511)), \(id(512))); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; };",
        "\(id(513)) = {isa = PBXContainerItemProxy; containerPortal = \(id(1)); proxyType = 1; remoteGlobalIDString = \(id(505)); remoteInfo = MeloRoamShareExtension; };",
        "\(id(514)) = {isa = PBXTargetDependency; target = \(id(505)); targetProxy = \(id(513)); };",
        "\(id(515)) = {isa = PBXBuildFile; fileRef = \(id(500)); settings = {ATTRIBUTES = (RemoveHeadersOnCopy, ); }; };",
        "\(id(516)) = {isa = PBXCopyFilesBuildPhase; buildActionMask = 2147483647; dstPath = \"\"; dstSubfolderSpec = 13; files = (\(id(515))); name = \"Embed Foundation Extensions\"; runOnlyForDeploymentPostprocessing = 0; };",
    ]
    extraGroupRefs += shareSourceRefs + [id(501), id(502)]
    productRefs.append(id(500))
    projectTargets.append(id(505))
    appBuildPhases.append(id(516))
    appDependencies.append(id(514))
}
let widgetFiles = ["MeloRoamWidget/MeloRoamWidget.swift", "MeloRoam/WidgetSnapshot.swift"]
let hasWidget = widgetFiles.allSatisfy { fm.fileExists(atPath: $0) }
if hasWidget {
    let snapshot = sourceRefs[sources.firstIndex(of: widgetFiles[1])!]
    objects += [
        "\(id(620)) = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = MeloRoamWidget/MeloRoamWidget.swift; sourceTree = SOURCE_ROOT; };",
        "\(id(621)) = {isa = PBXBuildFile; fileRef = \(id(620)); };",
        "\(id(622)) = {isa = PBXBuildFile; fileRef = \(snapshot); };",
        "\(id(623)) = {isa = PBXBuildFile; fileRef = \(id(313)); };",
    ]
    objects += [
        "\(id(600)) = {isa = PBXFileReference; explicitFileType = \"wrapper.app-extension\"; includeInIndex = 0; path = MeloRoamWidget.appex; sourceTree = BUILT_PRODUCTS_DIR; };",
        "\(id(601)) = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = MeloRoamWidget/Info.plist; sourceTree = SOURCE_ROOT; };",
        "\(id(624)) = {isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = MeloRoamWidget/MeloRoamWidget.entitlements; sourceTree = SOURCE_ROOT; };",
        "\(id(605)) = {isa = PBXNativeTarget; buildConfigurationList = \(id(610)); buildPhases = (\(id(606)), \(id(607)), \(id(608))); buildRules = (); dependencies = (); name = MeloRoamWidget; packageProductDependencies = (); productName = MeloRoamWidget; productReference = \(id(600)); productType = \"com.apple.product-type.app-extension\"; };",
        "\(id(606)) = {isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = (\([id(621), id(622)].joined(separator: ","))); runOnlyForDeploymentPostprocessing = 0; };",
        "\(id(607)) = {isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; };",
        "\(id(608)) = {isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = (\(id(623))); runOnlyForDeploymentPostprocessing = 0; };",
        "\(id(610)) = {isa = XCConfigurationList; buildConfigurations = (\(id(611)), \(id(612))); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; };",
        "\(id(613)) = {isa = PBXContainerItemProxy; containerPortal = \(id(1)); proxyType = 1; remoteGlobalIDString = \(id(605)); remoteInfo = MeloRoamWidget; };",
        "\(id(614)) = {isa = PBXTargetDependency; target = \(id(605)); targetProxy = \(id(613)); };",
        "\(id(615)) = {isa = PBXBuildFile; fileRef = \(id(600)); settings = {ATTRIBUTES = (RemoveHeadersOnCopy, ); }; };",
        "\(id(616)) = {isa = PBXCopyFilesBuildPhase; buildActionMask = 2147483647; dstPath = \"\"; dstSubfolderSpec = 13; files = (\(id(615))); name = \"Embed Widget Extension\"; runOnlyForDeploymentPostprocessing = 0; };",
    ]
    extraGroupRefs += [id(620), id(601), id(624)]
    productRefs.append(id(600))
    projectTargets.append(id(605))
    appBuildPhases.append(id(616))
    appDependencies.append(id(614))
}

objects += [
    "\(id(300)) = {isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = MeloRoam/Assets.xcassets; sourceTree = SOURCE_ROOT; };",
    "\(id(301)) = {isa = PBXBuildFile; fileRef = \(id(300)); };",
    "\(id(302)) = {isa = PBXFileReference; lastKnownFileType = text.xml; path = MeloRoam/PrivacyInfo.xcprivacy; sourceTree = SOURCE_ROOT; };",
    "\(id(303)) = {isa = PBXBuildFile; fileRef = \(id(302)); };",
    "\(id(304)) = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = MeloRoam/Info.plist; sourceTree = SOURCE_ROOT; };",
    "\(id(305)) = {isa = PBXFileReference; explicitFileType = wrapper.application; path = MeloRoam.app; sourceTree = BUILT_PRODUCTS_DIR; };",
    "\(id(306)) = {isa = PBXBuildFile; productRef = \(id(401)); };",
    "\(id(309)) = {isa = PBXFileReference; lastKnownFileType = folder.iconcomposer.icon; path = MeloRoamIcon.icon; sourceTree = SOURCE_ROOT; };",
    "\(id(310)) = {isa = PBXBuildFile; fileRef = \(id(309)); };",
    "\(id(400)) = {isa = XCLocalSwiftPackageReference; relativePath = Core; };",
    "\(id(401)) = {isa = XCSwiftPackageProductDependency; package = \(id(400)); productName = MeloRoamCore; };",
    "\(id(1)) = {isa = PBXProject; attributes = {BuildIndependentTargetsInParallel = YES; LastUpgradeCheck = 2630; }; buildConfigurationList = \(id(10)); compatibilityVersion = \"Xcode 14.0\"; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = (en, ja, ko, \"zh-Hant\", Base); mainGroup = \(id(2)); productRefGroup = \(id(3)); projectDirPath = \"\"; projectRoot = \"\"; packageReferences = (\(id(400))); targets = (\(projectTargets.joined(separator: ","))); };",
    "\(id(2)) = {isa = PBXGroup; children = (\((sourceRefs + [id(300), id(302), id(304), id(309)] + extraGroupRefs + [id(3)]).joined(separator: ","))); sourceTree = \"<group>\"; };",
    "\(id(3)) = {isa = PBXGroup; children = (\(productRefs.joined(separator: ","))); name = Products; sourceTree = \"<group>\"; };",
    "\(id(4)) = {isa = PBXNativeTarget; buildConfigurationList = \(id(11)); buildPhases = (\(appBuildPhases.joined(separator: ","))); buildRules = (); dependencies = (\(appDependencies.joined(separator: ","))); name = MeloRoam; packageProductDependencies = (\(id(401))); productName = MeloRoam; productReference = \(id(305)); productType = \"com.apple.product-type.application\"; };",
    "\(id(5)) = {isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = (\(sourceBuilds.joined(separator: ","))); runOnlyForDeploymentPostprocessing = 0; };",
    "\(id(6)) = {isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (\(id(306))); runOnlyForDeploymentPostprocessing = 0; };",
    "\(id(7)) = {isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = (\(([id(301), id(303), id(310)] + extraResourceBuilds).joined(separator: ","))); runOnlyForDeploymentPostprocessing = 0; };",
    "\(id(10)) = {isa = XCConfigurationList; buildConfigurations = (\(id(12)), \(id(13))); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; };",
    "\(id(11)) = {isa = XCConfigurationList; buildConfigurations = (\(id(14)), \(id(15))); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; };",
]
for (index, name) in ["Debug", "Release"].enumerated() {
    let projectSettings =
        "CLANG_ENABLE_MODULES = YES; SDKROOT = iphoneos; IPHONEOS_DEPLOYMENT_TARGET = 26.0; SWIFT_VERSION = 6.0; SWIFT_OPTIMIZATION_LEVEL = \"\(index == 0 ? "-Onone" : "-O")\"; DEBUG_INFORMATION_FORMAT = \"\(index == 0 ? "dwarf" : "dwarf-with-dsym")\"; \(index == 0 ? "SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG; ONLY_ACTIVE_ARCH = YES;" : "")"
    let appEntitlementsSetting = hasAppEntitlements ? "CODE_SIGN_ENTITLEMENTS = MeloRoam/MeloRoam.entitlements; " : ""
    let appSettings =
        "ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon; ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor; \(appEntitlementsSetting)CODE_SIGN_STYLE = Automatic; DEVELOPMENT_TEAM = QXMPXDNWT5; CURRENT_PROJECT_VERSION = \(buildNumber); GENERATE_INFOPLIST_FILE = YES; INFOPLIST_FILE = MeloRoam/Info.plist; LOCALIZATION_PREFERS_STRING_CATALOGS = YES; MARKETING_VERSION = \(appVersion); PRODUCT_BUNDLE_IDENTIFIER = app.hojun.meloroam; PRODUCT_NAME = \"$(TARGET_NAME)\"; TARGETED_DEVICE_FAMILY = \"1,2\"; LD_RUNPATH_SEARCH_PATHS = \"$(inherited) @executable_path/Frameworks\"; INFOPLIST_KEY_UILaunchScreen_Generation = YES; INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone = \"UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight\";"
    objects.append(
        "\(id(12 + index)) = {isa = XCBuildConfiguration; buildSettings = {\(projectSettings)}; name = \(name); };")
    objects.append(
        "\(id(14 + index)) = {isa = XCBuildConfiguration; buildSettings = {\(appSettings)}; name = \(name); };")
    if hasShareExtension {
        let shareSettings =
            "APPLICATION_EXTENSION_API_ONLY = YES; CODE_SIGN_ENTITLEMENTS = MeloRoamShareExtension/MeloRoamShareExtension.entitlements; CODE_SIGN_STYLE = Automatic; DEVELOPMENT_TEAM = QXMPXDNWT5; CURRENT_PROJECT_VERSION = \(buildNumber); GENERATE_INFOPLIST_FILE = YES; INFOPLIST_FILE = MeloRoamShareExtension/Info.plist; LOCALIZATION_PREFERS_STRING_CATALOGS = YES; MARKETING_VERSION = \(appVersion); PRODUCT_BUNDLE_IDENTIFIER = app.hojun.meloroam.ShareExtension; PRODUCT_NAME = \"$(TARGET_NAME)\"; SKIP_INSTALL = YES; TARGETED_DEVICE_FAMILY = \"1,2\"; LD_RUNPATH_SEARCH_PATHS = \"$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks\";"
        objects.append(
            "\(id(511 + index)) = {isa = XCBuildConfiguration; buildSettings = {\(shareSettings)}; name = \(name); };")
    }
    if hasWidget {
        let widgetSettings =
            "APPLICATION_EXTENSION_API_ONLY = YES; CODE_SIGN_ENTITLEMENTS = MeloRoamWidget/MeloRoamWidget.entitlements; CODE_SIGN_STYLE = Automatic; DEVELOPMENT_TEAM = QXMPXDNWT5; CURRENT_PROJECT_VERSION = \(buildNumber); GENERATE_INFOPLIST_FILE = YES; INFOPLIST_FILE = MeloRoamWidget/Info.plist; LOCALIZATION_PREFERS_STRING_CATALOGS = YES; MARKETING_VERSION = \(appVersion); PRODUCT_BUNDLE_IDENTIFIER = app.hojun.meloroam.Widget; PRODUCT_NAME = \"$(TARGET_NAME)\"; SKIP_INSTALL = YES; TARGETED_DEVICE_FAMILY = \"1,2\"; LD_RUNPATH_SEARCH_PATHS = \"$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks\";"
        objects.append(
            "\(id(611 + index)) = {isa = XCBuildConfiguration; buildSettings = {\(widgetSettings)}; name = \(name); };")
    }
}
try fm.createDirectory(atPath: "MeloRoam.xcodeproj", withIntermediateDirectories: true)
let project =
    "// !$*UTF8*$!\n{archiveVersion = 1; classes = {}; objectVersion = 56; objects = {\n"
    + objects.joined(separator: "\n") + "\n}; rootObject = \(id(1)); }\n"
try project.write(toFile: "MeloRoam.xcodeproj/project.pbxproj", atomically: true, encoding: .utf8)
let schemeDir = "MeloRoam.xcodeproj/xcshareddata/xcschemes"
try fm.createDirectory(atPath: schemeDir, withIntermediateDirectories: true)
let reference =
    "<BuildableReference BuildableIdentifier=\"primary\" BlueprintIdentifier=\"\(id(4))\" BuildableName=\"MeloRoam.app\" BlueprintName=\"MeloRoam\" ReferencedContainer=\"container:MeloRoam.xcodeproj\"/>"
let storeKitElement =
    hasStoreKitConfig
    ? "\n      <StoreKitConfigurationFileReference identifier = \"../../MeloRoam/MeloRoam.storekit\"/>"
    : ""
let scheme = """
    <?xml version="1.0" encoding="UTF-8"?>
    <Scheme LastUpgradeVersion="2630" version="1.3">
    <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">\(reference)</BuildActionEntry></BuildActionEntries></BuildAction>
    <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables/></TestAction>
    <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">\(reference)</BuildableProductRunnable>\(storeKitElement)</LaunchAction>
    <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">\(reference)</BuildableProductRunnable></ProfileAction>
    <AnalyzeAction buildConfiguration="Debug"/>
    <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
    </Scheme>
    """
try scheme.write(toFile: schemeDir + "/MeloRoam.xcscheme", atomically: true, encoding: .utf8)
print(
    "Generated MeloRoam.xcodeproj with \(sources.count) app Swift files"
        + (hasShareExtension ? " and \(shareSources.count) share extension Swift files." : "."))

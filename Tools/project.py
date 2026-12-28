"""Regenerate the Vela Mac Xcode project, shared scheme and Info.plist."""
import json
from pathlib import Path
import plistlib

root = Path(__file__).resolve().parents[1]
project = root / "Vela.xcodeproj"
(project / "xcshareddata/xcschemes").mkdir(parents=True, exist_ok=True)
objects = {}


def obj(kind, **props):
    uid = f"{len(objects) + 1:024X}"
    objects[uid] = dict(isa=kind, **props)
    return uid


def configs(settings):
    items = []
    for name, optimization, condition in [("Debug", "-Onone", "DEBUG"), ("Release", "-O", "")]:
        items.append(obj(
            "XCBuildConfiguration", name=name,
            buildSettings=dict(settings, SWIFT_OPTIMIZATION_LEVEL=optimization,
                               SWIFT_ACTIVE_COMPILATION_CONDITIONS=condition),
        ))
    return obj("XCConfigurationList", buildConfigurations=items,
               defaultConfigurationName="Release", defaultConfigurationIsVisible="0")


groups = []
swift_files = []
for folder in ("Shared", "Mac"):
    children = [
        obj("PBXFileReference", lastKnownFileType="sourcecode.swift",
            path=source.name, sourceTree="<group>")
        for source in sorted((root / folder).glob("*.swift"))
    ]
    swift_files.extend(children)
    if folder == "Mac":
        assets = obj("PBXFileReference", lastKnownFileType="folder.assetcatalog",
                     path="Assets.xcassets", sourceTree="<group>")
        children.append(assets)
    groups.append(obj("PBXGroup", path=folder, children=children, sourceTree="<group>"))

info = dict(
    CFBundleDevelopmentRegion="en",
    CFBundleDisplayName="Vela",
    CFBundleExecutable="$(EXECUTABLE_NAME)",
    CFBundleIdentifier="$(PRODUCT_BUNDLE_IDENTIFIER)",
    CFBundleName="Vela",
    CFBundlePackageType="APPL",
    CFBundleShortVersionString="1.2.0",
    CFBundleVersion="4",
    LSMinimumSystemVersion="$(MACOSX_DEPLOYMENT_TARGET)",
    NSPrincipalClass="NSApplication",
    NSMicrophoneUsageDescription="Speak to Vela to control your Mac.",
    NSSpeechRecognitionUsageDescription="Vela transcribes spoken commands using Apple Speech.",
    NSScreenCaptureUsageDescription="Find text in your front window when you ask Vela to point or click.",
)
(root / "Mac/Info.plist").write_bytes(plistlib.dumps(info))

name = "Vela Mac"
product = obj("PBXFileReference", explicitFileType="wrapper.application",
              path="Vela.app", sourceTree="BUILT_PRODUCTS_DIR")
sources = obj("PBXSourcesBuildPhase", files=[obj("PBXBuildFile", fileRef=f) for f in swift_files])
resources = obj("PBXResourcesBuildPhase", files=[obj("PBXBuildFile", fileRef=assets)])
settings = dict(
    PRODUCT_NAME="Vela",
    PRODUCT_BUNDLE_IDENTIFIER="app.velacursor.mac",
    SDKROOT="macosx",
    SUPPORTED_PLATFORMS="macosx",
    MACOSX_DEPLOYMENT_TARGET="15.0",
    SWIFT_VERSION="5.0",
    INFOPLIST_FILE="Mac/Info.plist",
    ASSETCATALOG_COMPILER_APPICON_NAME="AppIcon",
    GENERATE_INFOPLIST_FILE="NO",
    ENABLE_USER_SCRIPT_SANDBOXING="YES",
    ENABLE_APP_SANDBOX="NO",
    CODE_SIGN_STYLE="Automatic",
)
target = obj("PBXNativeTarget", name=name, productName="Vela", productReference=product,
             productType="com.apple.product-type.application", buildConfigurationList=configs(settings),
             buildPhases=[sources, resources], dependencies=[], buildRules=[])
ref=f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target}" BuildableName="Vela.app" BlueprintName="{name}" ReferencedContainer="container:Vela.xcodeproj"/>'
(project/f'xcshareddata/xcschemes/{name}.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme version="1.7">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries>
<BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{ref}</BuildActionEntry></BuildActionEntries></BuildAction>
<TestAction buildConfiguration="Debug"/>
<LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref}</BuildableProductRunnable></LaunchAction>
<ProfileAction buildConfiguration="Release"><BuildableProductRunnable runnableDebuggingMode="0">{ref}</BuildableProductRunnable></ProfileAction>
<AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>''')

products = obj("PBXGroup", name="Products", children=[product], sourceTree="<group>")
project_id = obj(
    "PBXProject",
    buildConfigurationList=configs(dict(CLANG_ENABLE_MODULES="YES", CLANG_ENABLE_OBJC_ARC="YES")),
    compatibilityVersion="Xcode 14.0", developmentRegion="en", knownRegions=["en", "Base"],
    mainGroup=obj("PBXGroup", children=groups + [products], sourceTree="<group>"),
    productRefGroup=products, targets=[target], projectDirPath="", projectRoot="",
)
data = dict(archiveVersion="1", objectVersion="56", objects=objects, rootObject=project_id)
(project / "project.pbxproj").write_text(json.dumps(data, indent=2))

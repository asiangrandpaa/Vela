"""Regenerate Vela's two Xcode targets. No third-party dependencies."""
from pathlib import Path
import os, json, plistlib
os.chdir(Path(__file__).resolve().parents[1])
project = Path("Vela.xcodeproj")
(project/"xcshareddata/xcschemes").mkdir(parents=True,exist_ok=True)
objects={}
def obj(kind, **props):
    uid=f'{len(objects)+1:024X}'
    objects[uid]=dict(isa=kind,**props)
    return uid
def configs(settings):
    return obj('XCConfigurationList',buildConfigurations=[obj('XCBuildConfiguration',name=name,buildSettings=dict(settings,SWIFT_OPTIMIZATION_LEVEL=opt,SWIFT_ACTIVE_COMPILATION_CONDITIONS=cond)) for name,opt,cond in [('Debug','-Onone','DEBUG'),('Release','-O','')]],defaultConfigurationName='Release',defaultConfigurationIsVisible='0')
groups=[]
files={}
for folder in ['Shared','Mac','iPhone']:
    files[folder]=[obj('PBXFileReference',lastKnownFileType='sourcecode.swift',path=f.name,sourceTree='<group>') for f in sorted(Path(folder).glob('*.swift'))]
    if folder!='Shared':
        files[folder]+= [obj('PBXFileReference',lastKnownFileType='folder.assetcatalog',path='Assets.xcassets',sourceTree='<group>')]
    groups.append(obj('PBXGroup',path=folder,children=files[folder],sourceTree='<group>'))
products=[]
targets=[]
for folder in ['Mac','iPhone']:
    mac=folder=='Mac'
    name='Vela '+folder
    info=dict(CFBundleDevelopmentRegion='en',CFBundleDisplayName='Vela',CFBundleExecutable='$(EXECUTABLE_NAME)',CFBundleIdentifier='$(PRODUCT_BUNDLE_IDENTIFIER)',CFBundleName='Vela',CFBundlePackageType='APPL',CFBundleShortVersionString='1.1.0',CFBundleVersion='3',NSMicrophoneUsageDescription='Speak to Vela to control your device.',NSSpeechRecognitionUsageDescription='Vela transcribes spoken commands using Apple Speech.',NSBonjourServices=['_vela-pair._tcp'],NSLocalNetworkUsageDescription='Find your nearby Mac or iPhone to exchange commands when you choose Pair.',NSCameraUsageDescription='Vela uses the torch when you request the flashlight.')
    if mac:
        info.update(LSMinimumSystemVersion='$(MACOSX_DEPLOYMENT_TARGET)',NSPrincipalClass='NSApplication',NSScreenCaptureUsageDescription='Find text in your front window when you ask Vela to point or click.')
    else:
        info.update(UILaunchScreen={},UIApplicationSceneManifest=dict(UIApplicationSupportsMultipleScenes=False),UISupportedInterfaceOrientations=['UIInterfaceOrientationPortrait'])
    Path(folder+'/Info.plist').write_bytes(plistlib.dumps(info))
    product=obj('PBXFileReference',explicitFileType='wrapper.application',path='Vela.app',sourceTree='BUILT_PRODUCTS_DIR')
    products.append(product)
    sources=obj('PBXSourcesBuildPhase',files=[obj('PBXBuildFile',fileRef=f) for f in files['Shared']+files[folder][:-1]])
    resources=obj('PBXResourcesBuildPhase',files=[obj('PBXBuildFile',fileRef=files[folder][-1])])
    settings=dict(PRODUCT_NAME='Vela',PRODUCT_BUNDLE_IDENTIFIER='app.velacursor.'+folder.lower(),SDKROOT='macosx' if mac else 'iphoneos',SWIFT_VERSION='5.0',INFOPLIST_FILE=folder+'/Info.plist',ASSETCATALOG_COMPILER_APPICON_NAME='AppIcon',CODE_SIGN_STYLE='Automatic',GENERATE_INFOPLIST_FILE='NO',ENABLE_USER_SCRIPT_SANDBOXING='YES')
    if mac: settings.update(MACOSX_DEPLOYMENT_TARGET='15.0',DEVELOPMENT_TEAM='U2DGSTAD7U',CODE_SIGN_IDENTITY='Apple Development',ENABLE_APP_SANDBOX='NO')
    else: settings.update(DEVELOPMENT_TEAM='U2DGSTAD7U',IPHONEOS_DEPLOYMENT_TARGET='18.0',TARGETED_DEVICE_FAMILY='1',SUPPORTS_MACCATALYST='NO',SUPPORTED_PLATFORMS='iphoneos iphonesimulator')
    target=obj('PBXNativeTarget',name=name,productName='Vela',productReference=product,productType='com.apple.product-type.application',buildConfigurationList=configs(settings),buildPhases=[sources,resources],dependencies=[],buildRules=[])
    targets.append(target)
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
productsID=obj('PBXGroup',name='Products',children=products,sourceTree='<group>')
root=obj('PBXProject',buildConfigurationList=configs(dict(CLANG_ENABLE_MODULES='YES',CLANG_ENABLE_OBJC_ARC='YES')),compatibilityVersion='Xcode 14.0',developmentRegion='en',knownRegions=['en','Base'],mainGroup=obj('PBXGroup',children=groups+[productsID],sourceTree='<group>'),productRefGroup=productsID,targets=targets,projectDirPath='',projectRoot='')
(project/'project.pbxproj').write_text(json.dumps(dict(archiveVersion='1',objectVersion='56',objects=objects,rootObject=root),indent=2))


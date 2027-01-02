"""Writes PilotUITests.xcodeproj: a small host app, which Xcode's UI tests need, and the UI tests that drive
Pilot Trial, already installed on the simulator, by its bundle id. Run from this folder:

    python3 make_project.py
"""
import hashlib
import os

def uid(name):
    return hashlib.sha1(name.encode()).hexdigest()[:24].upper()

I = {k: uid(k) for k in [
    "project", "main", "products", "host_group", "tests_group",
    "host_file", "test_file", "host_ref", "test_ref", "host_build", "test_build",
    "host_product", "test_product", "host_target", "test_target",
    "host_sources", "test_sources", "host_frameworks", "test_frameworks",
    "dep", "proxy", "proj_list", "proj_debug", "host_list", "host_debug", "test_list", "test_debug",
]}

common = """
				CODE_SIGN_IDENTITY = "-";
				CODE_SIGN_STYLE = Manual;
				DEVELOPMENT_TEAM = "";
				GENERATE_INFOPLIST_FILE = YES;
				IPHONEOS_DEPLOYMENT_TARGET = 26.0;
				SDKROOT = iphoneos;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = 1;"""

pbx = f"""// !$*UTF8*$!
{{
	archiveVersion = 1;
	classes = {{}};
	objectVersion = 56;
	objects = {{
		{I['host_build']} = {{isa = PBXBuildFile; fileRef = {I['host_ref']}; }};
		{I['test_build']} = {{isa = PBXBuildFile; fileRef = {I['test_ref']}; }};
		{I['proxy']} = {{isa = PBXContainerItemProxy; containerPortal = {I['project']}; proxyType = 1; remoteGlobalIDString = {I['host_target']}; remoteInfo = Host; }};
		{I['host_ref']} = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = Host.swift; sourceTree = "<group>"; }};
		{I['test_ref']} = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = PilotUITests.swift; sourceTree = "<group>"; }};
		{I['host_product']} = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = Host.app; sourceTree = BUILT_PRODUCTS_DIR; }};
		{I['test_product']} = {{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = PilotUITests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};
		{I['host_frameworks']} = {{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; }};
		{I['test_frameworks']} = {{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; }};
		{I['main']} = {{isa = PBXGroup; children = ({I['host_ref']}, {I['test_ref']}, {I['products']}, ); sourceTree = "<group>"; }};
		{I['products']} = {{isa = PBXGroup; children = ({I['host_product']}, {I['test_product']}, ); name = Products; sourceTree = "<group>"; }};
		{I['host_target']} = {{isa = PBXNativeTarget; buildConfigurationList = {I['host_list']}; buildPhases = ({I['host_sources']}, {I['host_frameworks']}, ); buildRules = (); dependencies = (); name = Host; productName = Host; productReference = {I['host_product']}; productType = "com.apple.product-type.application"; }};
		{I['test_target']} = {{isa = PBXNativeTarget; buildConfigurationList = {I['test_list']}; buildPhases = ({I['test_sources']}, {I['test_frameworks']}, ); buildRules = (); dependencies = ({I['dep']}, ); name = PilotUITests; productName = PilotUITests; productReference = {I['test_product']}; productType = "com.apple.product-type.bundle.ui-testing"; }};
		{I['project']} = {{isa = PBXProject; attributes = {{LastUpgradeCheck = 1600; TargetAttributes = {{ {I['test_target']} = {{TestTargetID = {I['host_target']}; }}; }}; }}; buildConfigurationList = {I['proj_list']}; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = (en, Base, ); mainGroup = {I['main']}; productRefGroup = {I['products']}; projectDirPath = ""; projectRoot = ""; targets = ({I['host_target']}, {I['test_target']}, ); }};
		{I['host_sources']} = {{isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ({I['host_build']}, ); runOnlyForDeploymentPostprocessing = 0; }};
		{I['test_sources']} = {{isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ({I['test_build']}, ); runOnlyForDeploymentPostprocessing = 0; }};
		{I['dep']} = {{isa = PBXTargetDependency; target = {I['host_target']}; targetProxy = {I['proxy']}; }};
		{I['proj_debug']} = {{isa = XCBuildConfiguration; buildSettings = {{ ONLY_ACTIVE_ARCH = YES; ENABLE_TESTABILITY = YES; SWIFT_OPTIMIZATION_LEVEL = "-Onone"; {common} }}; name = Debug; }};
		{I['host_debug']} = {{isa = XCBuildConfiguration; buildSettings = {{ PRODUCT_BUNDLE_IDENTIFIER = dev.uni.examples.pilot.uitests.host; PRODUCT_NAME = Host; INFOPLIST_KEY_UILaunchScreen_Generation = YES; {common} }}; name = Debug; }};
		{I['test_debug']} = {{isa = XCBuildConfiguration; buildSettings = {{ PRODUCT_BUNDLE_IDENTIFIER = dev.uni.examples.pilot.uitests; PRODUCT_NAME = PilotUITests; TEST_TARGET_NAME = Host; {common} }}; name = Debug; }};
		{I['proj_list']} = {{isa = XCConfigurationList; buildConfigurations = ({I['proj_debug']}, ); defaultConfigurationIsVisible = 0; defaultConfigurationName = Debug; }};
		{I['host_list']} = {{isa = XCConfigurationList; buildConfigurations = ({I['host_debug']}, ); defaultConfigurationIsVisible = 0; defaultConfigurationName = Debug; }};
		{I['test_list']} = {{isa = XCConfigurationList; buildConfigurations = ({I['test_debug']}, ); defaultConfigurationIsVisible = 0; defaultConfigurationName = Debug; }};
	}};
	rootObject = {I['project']};
}}
"""

scheme = f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1600" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "NO" buildForArchiving = "NO" buildForAnalyzing = "NO">
            <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{I['host_target']}" BuildableName = "Host.app" BlueprintName = "Host" ReferencedContainer = "container:PilotUITests.xcodeproj"/>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "" selectedLauncherIdentifier = "Xcode.IDEFoundation.Launcher.PosixSpawn" shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference skipped = "NO">
            <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{I['test_target']}" BuildableName = "PilotUITests.xctest" BlueprintName = "PilotUITests" ReferencedContainer = "container:PilotUITests.xcodeproj"/>
         </TestableReference>
      </Testables>
   </TestAction>
</Scheme>
"""

os.makedirs("PilotUITests.xcodeproj/xcshareddata/xcschemes", exist_ok=True)
open("PilotUITests.xcodeproj/project.pbxproj", "w").write(pbx)
open("PilotUITests.xcodeproj/xcshareddata/xcschemes/PilotUITests.xcscheme", "w").write(scheme)

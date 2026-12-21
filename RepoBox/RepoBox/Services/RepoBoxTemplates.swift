import Foundation

struct TemplateFile: Sendable {
    let path: String
    let content: String
}

enum StarterTemplate: String, CaseIterable, Identifiable {
    case swiftUI
    case expo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .swiftUI: return "Swift iOS app"
        case .expo: return "Expo app"
        }
    }

    var shortName: String {
        switch self {
        case .swiftUI: return "Swift starter"
        case .expo: return "Expo starter"
        }
    }

    var systemImage: String {
        switch self {
        case .swiftUI: return "swift"
        case .expo: return "atom"
        }
    }

    var details: String {
        switch self {
        case .swiftUI:
            return "A small SwiftUI app with a GitHub Actions workflow. It builds an unsigned arm64 IPA and publishes it as release ipa-<run_number> (file StarterApp-unsigned.ipa)."
        case .expo:
            return "A small Expo (React Native) app with a GitHub Actions workflow. It runs expo prebuild, builds an unsigned IPA, and publishes it as release ipa-<run_number> (file ExpoStarter-unsigned.ipa)."
        }
    }

    var files: [TemplateFile] {
        switch self {
        case .swiftUI: return StarterTemplate.swiftFiles
        case .expo: return StarterTemplate.expoFiles
        }
    }

    // MARK: - Swift iOS starter

    private static let swiftFiles: [TemplateFile] = [
        TemplateFile(path: "README.md", content: #"""
        # Swift iOS starter

        This repository was created with RepoBox. It has a small SwiftUI app and a GitHub Actions workflow that builds an unsigned arm64 IPA and publishes it as a release tagged `ipa-<run_number>` with the file `StarterApp-unsigned.ipa`.

        ## Get an installable IPA

        1. Open the **Actions** tab and wait for **Build unsigned IPA** to finish (it starts on the first push to `main`).
        2. Open **Releases** and download `StarterApp-unsigned.ipa` from `ipa-1`.
        3. Sign the IPA with your own certificate and provisioning profile, then install it on your iPhone.

        You can also start a build by hand: **Actions > Build unsigned IPA > Run workflow**.

        ## Change the app

        - App code: `StarterApp/StarterApp/App.swift`
        - Bundle ID: `com.example.starterapp` in `StarterApp/StarterApp.xcodeproj/project.pbxproj` (change it to the bundle ID of your provisioning profile before you sign).
        - Display name: `StarterApp/StarterApp/Info.plist`

        ## Token scopes (if you push from RepoBox)

        RepoBox needs a classic token with the `repo` and `workflow` scopes to create this repository and commit the workflow file.
        """#),
        TemplateFile(path: ".gitignore", content: #"""
        .DS_Store
        xcuserdata/
        *.xcuserstate
        DerivedData/
        build/
        *.ipa
        Payload/
        xcodebuild.log
        """#),
        TemplateFile(path: "StarterApp/StarterApp/App.swift", content: #"""
        import SwiftUI

        @main
        struct StarterApp: App {
            var body: some Scene {
                WindowGroup {
                    ContentView()
                }
            }
        }

        struct ContentView: View {
            @State private var count = 0

            var body: some View {
                VStack(spacing: 20) {
                    Image(systemName: "shippingbox.fill")
                        .font(.system(size: 56))
                        .foregroundColor(.accentColor)
                    Text("StarterApp")
                        .font(.largeTitle.bold())
                    Text("Built on GitHub Actions as an unsigned IPA.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Tap me: \(count)") {
                        count += 1
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(32)
            }
        }
        """#),
        TemplateFile(path: "StarterApp/StarterApp/Info.plist", content: #"""
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
        	<key>CFBundleDevelopmentRegion</key>
        	<string>en</string>
        	<key>CFBundleDisplayName</key>
        	<string>StarterApp</string>
        	<key>CFBundleExecutable</key>
        	<string>$(EXECUTABLE_NAME)</string>
        	<key>CFBundleIdentifier</key>
        	<string>$(PRODUCT_BUNDLE_IDENTIFIER)</string>
        	<key>CFBundleInfoDictionaryVersion</key>
        	<string>6.0</string>
        	<key>CFBundleName</key>
        	<string>$(PRODUCT_NAME)</string>
        	<key>CFBundlePackageType</key>
        	<string>APPL</string>
        	<key>CFBundleShortVersionString</key>
        	<string>$(MARKETING_VERSION)</string>
        	<key>CFBundleVersion</key>
        	<string>$(CURRENT_PROJECT_VERSION)</string>
        	<key>LSRequiresIPhoneOS</key>
        	<true/>
        	<key>UIApplicationSceneManifest</key>
        	<dict>
        		<key>UIApplicationSupportsMultipleScenes</key>
        		<false/>
        	</dict>
        	<key>UILaunchScreen</key>
        	<dict/>
        	<key>UISupportedInterfaceOrientations</key>
        	<array>
        		<string>UIInterfaceOrientationPortrait</string>
        	</array>
        </dict>
        </plist>
        """#),
        TemplateFile(path: "StarterApp/StarterApp.xcodeproj/project.pbxproj", content: #"""
        // !$*UTF8*$!
        {
        	archiveVersion = 1;
        	classes = {
        	};
        	objectVersion = 56;
        	objects = {

        /* Begin PBXBuildFile section */
        		B00000000000000000000001 /* App.swift in Sources */ = {isa = PBXBuildFile; fileRef = F00000000000000000000001 /* App.swift */; };
        /* End PBXBuildFile section */

        /* Begin PBXFileReference section */
        		A10000000000000000000021 /* StarterApp.app */ = {isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = StarterApp.app; sourceTree = BUILT_PRODUCTS_DIR; };
        		F00000000000000000000001 /* App.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = App.swift; sourceTree = "<group>"; };
        		F00000000000000000000017 /* Info.plist */ = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; };
        /* End PBXFileReference section */

        /* Begin PBXFrameworksBuildPhase section */
        		A10000000000000000000031 /* Frameworks */ = {
        			isa = PBXFrameworksBuildPhase;
        			buildActionMask = 2147483647;
        			files = (
        			);
        			runOnlyForDeploymentPostprocessing = 0;
        		};
        /* End PBXFrameworksBuildPhase section */

        /* Begin PBXGroup section */
        		A10000000000000000000002 = {
        			isa = PBXGroup;
        			children = (
        				A10000000000000000000008 /* StarterApp */,
        				A10000000000000000000003 /* Products */,
        			);
        			sourceTree = "<group>";
        		};
        		A10000000000000000000003 /* Products */ = {
        			isa = PBXGroup;
        			children = (
        				A10000000000000000000021 /* StarterApp.app */,
        			);
        			name = Products;
        			sourceTree = "<group>";
        		};
        		A10000000000000000000008 /* StarterApp */ = {
        			isa = PBXGroup;
        			children = (
        				F00000000000000000000001 /* App.swift */,
        				F00000000000000000000017 /* Info.plist */,
        			);
        			path = StarterApp;
        			sourceTree = "<group>";
        		};
        /* End PBXGroup section */

        /* Begin PBXNativeTarget section */
        		A10000000000000000000020 /* StarterApp */ = {
        			isa = PBXNativeTarget;
        			buildConfigurationList = A10000000000000000000043 /* Build configuration list for PBXNativeTarget "StarterApp" */;
        			buildPhases = (
        				A10000000000000000000030 /* Sources */,
        				A10000000000000000000031 /* Frameworks */,
        				A10000000000000000000032 /* Resources */,
        			);
        			buildRules = (
        			);
        			dependencies = (
        			);
        			name = StarterApp;
        			productName = StarterApp;
        			productReference = A10000000000000000000021 /* StarterApp.app */;
        			productType = "com.apple.product-type.application";
        		};
        /* End PBXNativeTarget section */

        /* Begin PBXProject section */
        		A10000000000000000000001 /* Project object */ = {
        			isa = PBXProject;
        			attributes = {
        				BuildIndependentTargetsInParallel = 1;
        				LastSwiftUpdateCheck = 1600;
        				LastUpgradeCheck = 1600;
        				TargetAttributes = {
        					A10000000000000000000020 = {
        						CreatedOnToolsVersion = 16.0;
        					};
        				};
        			};
        			buildConfigurationList = A10000000000000000000040 /* Build configuration list for PBXProject "StarterApp" */;
        			compatibilityVersion = "Xcode 14.0";
        			developmentRegion = en;
        			hasScannedForEncodings = 0;
        			knownRegions = (
        				en,
        				Base,
        			);
        			mainGroup = A10000000000000000000002;
        			productRefGroup = A10000000000000000000003 /* Products */;
        			projectDirPath = "";
        			projectRoot = "";
        			targets = (
        				A10000000000000000000020 /* StarterApp */,
        			);
        		};
        /* End PBXProject section */

        /* Begin PBXResourcesBuildPhase section */
        		A10000000000000000000032 /* Resources */ = {
        			isa = PBXResourcesBuildPhase;
        			buildActionMask = 2147483647;
        			files = (
        			);
        			runOnlyForDeploymentPostprocessing = 0;
        		};
        /* End PBXResourcesBuildPhase section */

        /* Begin PBXSourcesBuildPhase section */
        		A10000000000000000000030 /* Sources */ = {
        			isa = PBXSourcesBuildPhase;
        			buildActionMask = 2147483647;
        			files = (
        				B00000000000000000000001 /* App.swift in Sources */,
        			);
        			runOnlyForDeploymentPostprocessing = 0;
        		};
        /* End PBXSourcesBuildPhase section */

        /* Begin XCBuildConfiguration section */
        		A10000000000000000000041 /* Debug */ = {
        			isa = XCBuildConfiguration;
        			buildSettings = {
        				ALWAYS_SEARCH_USER_PATHS = NO;
        				CLANG_ENABLE_MODULES = YES;
        				CLANG_ENABLE_OBJC_ARC = YES;
        				COPY_PHASE_STRIP = NO;
        				DEBUG_INFORMATION_FORMAT = dwarf;
        				ENABLE_STRICT_OBJC_MSGSEND = YES;
        				ENABLE_TESTABILITY = YES;
        				GCC_DYNAMIC_NO_PIC = NO;
        				GCC_OPTIMIZATION_LEVEL = 0;
        				GCC_PREPROCESSOR_DEFINITIONS = (
        					"DEBUG=1",
        					"$(inherited)",
        				);
        				IPHONEOS_DEPLOYMENT_TARGET = 17.0;
        				MTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;
        				ONLY_ACTIVE_ARCH = YES;
        				SDKROOT = iphoneos;
        				SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited)";
        				SWIFT_OPTIMIZATION_LEVEL = "-Onone";
        			};
        			name = Debug;
        		};
        		A10000000000000000000042 /* Release */ = {
        			isa = XCBuildConfiguration;
        			buildSettings = {
        				ALWAYS_SEARCH_USER_PATHS = NO;
        				CLANG_ENABLE_MODULES = YES;
        				CLANG_ENABLE_OBJC_ARC = YES;
        				COPY_PHASE_STRIP = NO;
        				DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
        				ENABLE_NS_ASSERTIONS = NO;
        				ENABLE_STRICT_OBJC_MSGSEND = YES;
        				IPHONEOS_DEPLOYMENT_TARGET = 17.0;
        				SDKROOT = iphoneos;
        				SWIFT_COMPILATION_MODE = wholemodule;
        				VALIDATE_PRODUCT = YES;
        			};
        			name = Release;
        		};
        		A10000000000000000000044 /* Debug */ = {
        			isa = XCBuildConfiguration;
        			buildSettings = {
        				CODE_SIGN_STYLE = Automatic;
        				CURRENT_PROJECT_VERSION = 1;
        				DEVELOPMENT_TEAM = "";
        				ENABLE_PREVIEWS = YES;
        				GENERATE_INFOPLIST_FILE = NO;
        				INFOPLIST_FILE = StarterApp/Info.plist;
        				IPHONEOS_DEPLOYMENT_TARGET = 17.0;
        				LD_RUNPATH_SEARCH_PATHS = (
        					"$(inherited)",
        					"@executable_path/Frameworks",
        				);
        				MARKETING_VERSION = 1.0;
        				PRODUCT_BUNDLE_IDENTIFIER = com.example.starterapp;
        				PRODUCT_NAME = "$(TARGET_NAME)";
        				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
        				SUPPORTS_MACCATALYST = NO;
        				SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD = NO;
        				SWIFT_VERSION = 5.0;
        				TARGETED_DEVICE_FAMILY = 1;
        			};
        			name = Debug;
        		};
        		A10000000000000000000045 /* Release */ = {
        			isa = XCBuildConfiguration;
        			buildSettings = {
        				CODE_SIGN_STYLE = Automatic;
        				CURRENT_PROJECT_VERSION = 1;
        				DEVELOPMENT_TEAM = "";
        				ENABLE_PREVIEWS = YES;
        				GENERATE_INFOPLIST_FILE = NO;
        				INFOPLIST_FILE = StarterApp/Info.plist;
        				IPHONEOS_DEPLOYMENT_TARGET = 17.0;
        				LD_RUNPATH_SEARCH_PATHS = (
        					"$(inherited)",
        					"@executable_path/Frameworks",
        				);
        				MARKETING_VERSION = 1.0;
        				PRODUCT_BUNDLE_IDENTIFIER = com.example.starterapp;
        				PRODUCT_NAME = "$(TARGET_NAME)";
        				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
        				SUPPORTS_MACCATALYST = NO;
        				SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD = NO;
        				SWIFT_VERSION = 5.0;
        				TARGETED_DEVICE_FAMILY = 1;
        			};
        			name = Release;
        		};
        /* End XCBuildConfiguration section */

        /* Begin XCConfigurationList section */
        		A10000000000000000000040 /* Build configuration list for PBXProject "StarterApp" */ = {
        			isa = XCConfigurationList;
        			buildConfigurations = (
        				A10000000000000000000041 /* Debug */,
        				A10000000000000000000042 /* Release */,
        			);
        			defaultConfigurationIsVisible = 0;
        			defaultConfigurationName = Release;
        		};
        		A10000000000000000000043 /* Build configuration list for PBXNativeTarget "StarterApp" */ = {
        			isa = XCConfigurationList;
        			buildConfigurations = (
        				A10000000000000000000044 /* Debug */,
        				A10000000000000000000045 /* Release */,
        			);
        			defaultConfigurationIsVisible = 0;
        			defaultConfigurationName = Release;
        		};
        /* End XCConfigurationList section */
        	};
        	rootObject = A10000000000000000000001 /* Project object */;
        }
        """#),
        TemplateFile(path: "StarterApp/StarterApp.xcodeproj/xcshareddata/xcschemes/StarterApp.xcscheme", content: #"""
        <?xml version="1.0" encoding="UTF-8"?>
        <Scheme
           LastUpgradeVersion = "1600"
           version = "1.7">
           <BuildAction
              parallelizeBuildables = "YES"
              buildImplicitDependencies = "YES">
              <BuildActionEntries>
                 <BuildActionEntry
                    buildForTesting = "YES"
                    buildForRunning = "YES"
                    buildForProfiling = "YES"
                    buildForArchiving = "YES"
                    buildForAnalyzing = "YES">
                    <BuildableReference
                       BuildableIdentifier = "primary"
                       BlueprintIdentifier = "A10000000000000000000020"
                       BuildableName = "StarterApp.app"
                       BlueprintName = "StarterApp"
                       ReferencedContainer = "container:StarterApp.xcodeproj">
                    </BuildableReference>
                 </BuildActionEntry>
              </BuildActionEntries>
           </BuildAction>
           <TestAction
              buildConfiguration = "Debug"
              selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
              selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
              shouldUseLaunchSchemeArgsEnv = "YES">
           </TestAction>
           <LaunchAction
              buildConfiguration = "Debug"
              selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
              selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
              launchStyle = "0"
              useCustomWorkingDirectory = "NO"
              ignoresPersistentStateOnLaunch = "NO"
              debugDocumentVersioning = "YES"
              debugServiceExtension = "internal"
              allowLocationSimulation = "YES">
              <BuildableProductRunnable
                 runnableDebuggingMode = "0">
                 <BuildableReference
                    BuildableIdentifier = "primary"
                    BlueprintIdentifier = "A10000000000000000000020"
                    BuildableName = "StarterApp.app"
                    BlueprintName = "StarterApp"
                    ReferencedContainer = "container:StarterApp.xcodeproj">
                 </BuildableReference>
              </BuildableProductRunnable>
           </LaunchAction>
           <ProfileAction
              buildConfiguration = "Release"
              shouldUseLaunchSchemeArgsEnv = "YES"
              savedToolIdentifier = ""
              useCustomWorkingDirectory = "NO"
              debugDocumentVersioning = "YES">
              <BuildableProductRunnable
                 runnableDebuggingMode = "0">
                 <BuildableReference
                    BuildableIdentifier = "primary"
                    BlueprintIdentifier = "A10000000000000000000020"
                    BuildableName = "StarterApp.app"
                    BlueprintName = "StarterApp"
                    ReferencedContainer = "container:StarterApp.xcodeproj">
                 </BuildableReference>
              </BuildableProductRunnable>
           </ProfileAction>
           <AnalyzeAction
              buildConfiguration = "Debug">
           </AnalyzeAction>
           <ArchiveAction
              buildConfiguration = "Release"
              revealArchiveInOrganizer = "YES">
           </ArchiveAction>
        </Scheme>
        """#),
        TemplateFile(path: ".github/workflows/build-ipa.yml", content: #"""
        name: Build unsigned IPA

        on:
          workflow_dispatch:
          push:
            branches: [main]

        permissions:
          contents: write

        concurrency:
          group: starter-ipa-${{ github.ref }}
          cancel-in-progress: false

        jobs:
          build:
            runs-on: macos-latest
            steps:
              - uses: actions/checkout@v4

              - name: Build app
                working-directory: StarterApp
                run: |
                  set -o pipefail
                  xcodebuild \
                    -project StarterApp.xcodeproj \
                    -scheme StarterApp \
                    -configuration Release \
                    -sdk iphoneos \
                    -destination 'generic/platform=iOS' \
                    -derivedDataPath build \
                    MARKETING_VERSION="1.0.${{ github.run_number }}" \
                    CURRENT_PROJECT_VERSION="${{ github.run_number }}" \
                    CODE_SIGNING_ALLOWED=NO \
                    CODE_SIGNING_REQUIRED=NO \
                    CODE_SIGN_IDENTITY="" \
                    CODE_SIGN_ENTITLEMENTS="" \
                    AD_HOC_CODE_SIGNING_ALLOWED=NO \
                    build

              - name: Package unsigned IPA
                run: |
                  set -euo pipefail
                  APP="StarterApp/build/Build/Products/Release-iphoneos/StarterApp.app"
                  if [ ! -d "$APP" ]; then
                    echo "App not found at $APP"
                    exit 1
                  fi
                  rm -rf Payload StarterApp-unsigned.ipa
                  mkdir -p Payload
                  cp -R "$APP" Payload/
                  zip -qry StarterApp-unsigned.ipa Payload/
                  lipo -archs "Payload/StarterApp.app/StarterApp" || true
                  ls -lh StarterApp-unsigned.ipa

              - name: Publish release
                env:
                  GH_TOKEN: ${{ github.token }}
                run: |
                  TAG="ipa-${{ github.run_number }}"
                  gh release create "$TAG" StarterApp-unsigned.ipa \
                    --title "StarterApp $TAG" \
                    --notes "Unsigned StarterApp IPA (arm64, iOS 17+), version 1.0.${{ github.run_number }} (build ${{ github.run_number }})."
        """#)
    ]

    // MARK: - Expo starter

    private static let expoFiles: [TemplateFile] = [
        TemplateFile(path: "README.md", content: #"""
        # Expo iOS starter

        This repository was created with RepoBox. It has a small Expo (React Native) app and a GitHub Actions workflow that builds an unsigned arm64 IPA and publishes it as release `ipa-<run_number>` with the file `ExpoStarter-unsigned.ipa`.

        ## Get an installable IPA

        1. Open the **Actions** tab and wait for **Build unsigned IPA (Expo)** to finish (it starts on the first push to `main`).
        2. Open **Releases** and download `ExpoStarter-unsigned.ipa` from `ipa-1`.
        3. Sign the IPA with your own certificate and provisioning profile, then install it on your iPhone.

        You can also start a build by hand: **Actions > Build unsigned IPA (Expo) > Run workflow**.

        ## App files

        - `App.tsx`: screen code
        - `app.json`: app name (`ExpoStarter`), slug, and iOS bundle ID (`com.example.expostarter`). Change the bundle ID to match your provisioning profile before you sign.
        - `package.json`: Expo SDK 52 and React Native 0.76

        The workflow runs `npx expo prebuild --platform ios`, builds with `xcodebuild` without code signing, and uploads the IPA to a GitHub release.
        """#),
        TemplateFile(path: ".gitignore", content: #"""
        .DS_Store
        node_modules/
        ios/
        android/
        build/
        *.ipa
        Payload/
        xcodebuild.log
        """#),
        TemplateFile(path: "package.json", content: #"""
        {
          "name": "expo-starter",
          "version": "1.0.0",
          "main": "index.ts",
          "private": true,
          "scripts": {
            "start": "expo start",
            "ios": "expo run:ios"
          },
          "dependencies": {
            "expo": "~52.0.0",
            "expo-status-bar": "~2.0.0",
            "react": "18.3.1",
            "react-native": "0.76.9"
          },
          "devDependencies": {
            "@types/react": "~18.3.12",
            "typescript": "~5.3.3"
          }
        }
        """#),
        TemplateFile(path: "app.json", content: #"""
        {
          "expo": {
            "name": "ExpoStarter",
            "slug": "expo-starter",
            "version": "1.0.0",
            "orientation": "portrait",
            "userInterfaceStyle": "automatic",
            "newArchEnabled": true,
            "scheme": "expostarter",
            "ios": {
              "supportsTablet": false,
              "bundleIdentifier": "com.example.expostarter"
            }
          }
        }
        """#),
        TemplateFile(path: "tsconfig.json", content: #"""
        {
          "extends": "expo/tsconfig.base",
          "compilerOptions": {
            "strict": true
          }
        }
        """#),
        TemplateFile(path: "index.ts", content: #"""
        import { registerRootComponent } from 'expo';

        import App from './App';

        registerRootComponent(App);
        """#),
        TemplateFile(path: "App.tsx", content: #"""
        import { StatusBar } from 'expo-status-bar';
        import { useState } from 'react';
        import { Pressable, StyleSheet, Text, View } from 'react-native';

        export default function App() {
          const [count, setCount] = useState(0);

          return (
            <View style={styles.container}>
              <Text style={styles.title}>ExpoStarter</Text>
              <Text style={styles.subtitle}>Built on GitHub Actions as an unsigned IPA.</Text>
              <Pressable style={styles.button} onPress={() => setCount((value) => value + 1)}>
                <Text style={styles.buttonText}>Tap me: {count}</Text>
              </Pressable>
              <StatusBar style="auto" />
            </View>
          );
        }

        const styles = StyleSheet.create({
          container: {
            flex: 1,
            alignItems: 'center',
            justifyContent: 'center',
            padding: 32,
            backgroundColor: '#0B1220',
          },
          title: {
            color: '#FFFFFF',
            fontSize: 34,
            fontWeight: '700',
          },
          subtitle: {
            color: '#AAB6C8',
            fontSize: 15,
            marginTop: 8,
            textAlign: 'center',
          },
          button: {
            marginTop: 24,
            backgroundColor: '#2F80ED',
            paddingHorizontal: 20,
            paddingVertical: 12,
            borderRadius: 12,
          },
          buttonText: {
            color: '#FFFFFF',
            fontSize: 16,
            fontWeight: '600',
          },
        });
        """#),
        TemplateFile(path: ".github/workflows/ios-build.yml", content: #"""
        name: Build unsigned IPA (Expo)

        on:
          workflow_dispatch:
          push:
            branches: [main]

        permissions:
          contents: write

        concurrency:
          group: expo-ipa-${{ github.ref }}
          cancel-in-progress: false

        jobs:
          build:
            runs-on: macos-latest
            env:
              CI: "true"
            steps:
              - uses: actions/checkout@v4

              - uses: actions/setup-node@v4
                with:
                  node-version: 20

              - name: Install packages
                run: npm install --no-audit --no-fund

              - name: Generate iOS project
                run: npx expo prebuild --platform ios --clean

              - name: Build app
                working-directory: ios
                run: |
                  set -o pipefail
                  xcodebuild \
                    -workspace ExpoStarter.xcworkspace \
                    -scheme ExpoStarter \
                    -configuration Release \
                    -sdk iphoneos \
                    -destination 'generic/platform=iOS' \
                    -derivedDataPath build \
                    MARKETING_VERSION="1.0.${{ github.run_number }}" \
                    CURRENT_PROJECT_VERSION="${{ github.run_number }}" \
                    CODE_SIGNING_ALLOWED=NO \
                    CODE_SIGNING_REQUIRED=NO \
                    CODE_SIGN_IDENTITY="" \
                    CODE_SIGN_ENTITLEMENTS="" \
                    AD_HOC_CODE_SIGNING_ALLOWED=NO \
                    build

              - name: Package unsigned IPA
                run: |
                  set -euo pipefail
                  APP="ios/build/Build/Products/Release-iphoneos/ExpoStarter.app"
                  if [ ! -d "$APP" ]; then
                    echo "App not found at $APP"
                    exit 1
                  fi
                  rm -rf Payload ExpoStarter-unsigned.ipa
                  mkdir -p Payload
                  cp -R "$APP" Payload/
                  zip -qry ExpoStarter-unsigned.ipa Payload/
                  lipo -archs "Payload/ExpoStarter.app/ExpoStarter" || true
                  ls -lh ExpoStarter-unsigned.ipa

              - name: Publish release
                env:
                  GH_TOKEN: ${{ github.token }}
                run: |
                  TAG="ipa-${{ github.run_number }}"
                  gh release create "$TAG" ExpoStarter-unsigned.ipa \
                    --title "ExpoStarter $TAG" \
                    --notes "Unsigned ExpoStarter IPA (arm64, iOS 15+), version 1.0.${{ github.run_number }} (build ${{ github.run_number }})."
        """#)
    ]
}

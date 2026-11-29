# 默认生成可交给外部签名工具使用的 Demo IPA。
.DEFAULT_GOAL := demo-ipa

# See if we want verbose make.
V                  ?= 0
# Beta build or not?
BETA               ?= 0
# Build Nightly or not?
NIGHTLY            ?= 0
# Build from automation or not
AUTOMATION         ?= 0
# Build for all bootstraps or not
ALL_BOOTSTRAPS     ?= 1

DEBUG              ?= 0
IOS_DEPLOYMENT_TARGET ?= 15.0
RUN_CLANG_STATIC_ANALYZER ?= NO
SWIFT_TREAT_WARNINGS_AS_ERRORS ?= NO
GCC_TREAT_WARNINGS_AS_ERRORS ?= NO
CLANG_TREAT_WARNINGS_AS_ERRORS ?= NO

# Demo 使用独立构建目录，避免与越狱版或模拟器产物混用。
DEMO_CONFIGURATION ?= $(if $(filter-out 0,$(DEBUG)),Debug,Release)
DEMO_DERIVED_DATA_PATH ?= $(CURDIR)/build/demo-ipa
DEMO_OUTPUT_DIR     ?= $(CURDIR)/packages
DEMO_JOBS           ?= 2
DEMO_APP_DIR        = $(DEMO_DERIVED_DATA_PATH)/Build/Products/$(DEMO_CONFIGURATION)-iphoneos/Sileo Demo.app

TARGET_CODESIGN = $(shell which ldid)

SILEOTMP = $(TMPDIR)/sileo
SILEO_STAGE_DIR = $(SILEOTMP)/stage

# Platform to build for.
SILEO_PLATFORM ?= iphoneos-arm
PREFIX ?=

ifeq ($(SILEO_PLATFORM),iphoneos-arm)
ARCH            = arm64
PLATFORM        = iphoneos
DEB_ARCH        = iphoneos-arm
DESTINATION     =
CONTENTS        =
SCHEME          = Sileo
BUILD_CONFIG	= Release
SILEO_APP_DIR 	= $(SILEOTMP)/Build/Products/Release-iphoneos/Sileo.app
else ifeq ($(SILEO_PLATFORM),iphoneos-arm64)
ARCH            = arm64
PLATFORM        = iphoneos
DEB_ARCH        = iphoneos-arm64
DESTINATION     =
CONTENTS        =
PREFIX          = /var/jb
SCHEME 			= Sileo
BUILD_CONFIG	= Release
SILEO_APP_DIR 	= $(SILEOTMP)/Build/Products/Release-iphoneos/Sileo.app

else ifeq ($(SILEO_PLATFORM),darwin-arm64)
# These trues are temporary
ARCH            = arm64
PLATFORM        = macosx
DEB_ARCH        = darwin-arm64
DEB_DEPENDS     = coreutils (>= 8.32-4), dpkg (>= 1.20.0), apt (>= 2.3.0), libzstd1
PREFIX          = /opt/procursus
MAC             = 1
DESTINATION     = -destination "generic/platform=macOS,variant=Mac Catalyst,name=Any Mac"
CONTENTS        = Contents/
SCHEME 			= Sileo
else ifeq ($(SILEO_PLATFORM),darwin-amd64)
# These trues are temporary
ARCH            = x86_64
PLATFORM        = macosx
DEB_ARCH        = darwin-amd64
DEB_DEPENDS     = coreutils (>= 8.32-4), dpkg (>= 1.20.0), apt (>= 2.3.0), libzstd1
PREFIX          = /opt/procursus
MAC             = 1
DESTINATION     = -destination "generic/platform=macOS,variant=Mac Catalyst,name=Any Mac"
CONTENTS        = Contents/
SCHEME 			= Sileo
endif

ifeq ($(PLATFORM),macosx)

ifneq ($(DEBUG),0)
BUILD_CONFIG  := Debug
SILEO_APP_DIR = $(SILEOTMP)/Build/Products/Debug-maccatalyst/Sileo.app
else
BUILD_CONFIG  := Release
SILEO_APP_DIR = $(SILEOTMP)/Build/Products/Release-maccatalyst/Sileo.app
endif

ifeq ($(AUTOMATION),1)
BUILD_CONFIG  := Mac_Automations
SILEO_APP_DIR = $(SILEOTMP)/Build/Products/Mac_Automations-maccatalyst/Sileo.app
endif

else
ifneq ($(DEBUG),0)
BUILD_CONFIG  := Debug
SILEO_APP_DIR = $(SILEOTMP)/Build/Products/Debug-iphoneos/Sileo.app
endif
endif

ifeq ($(PLATFORM),iphoneos)
ifeq ($(ALL_BOOTSTRAPS), 1)
DEB_DEPENDS     = firmware (>= 11.0), firmware(>=12.2) | org.swift.libswift (>=5.0), coreutils (>= 8.30-1), dpkg (>= 1.19.4-1), apt (>= 1.8.2), libzstd1
else
DEB_DEPENDS     = firmware (>= 11.0), firmware(>=12.2) | org.swift.libswift (>=5.0), coreutils (>= 8.32-4), dpkg (>= 1.20.0), apt (>= 2.3.0), libzstd1
endif
endif

ifneq (,$(shell which xcpretty))
ifeq ($(V),0)
XCPRETTY := | xcpretty
endif
endif

ifeq ($(PLATFORM),iphoneos)
ifeq ($(ALL_BOOTSTRAPS), 1)
DEB_DEPENDS     = firmware (>= 11.0), firmware(>=12.2) | org.swift.libswift (>=5.0), coreutils (>= 8.30-1), dpkg (>= 1.19.4-1), apt (>= 1.8.2), libzstd1
else
DEB_DEPENDS     = firmware (>= 11.0), firmware(>=12.2) | org.swift.libswift (>=5.0), coreutils (>= 8.32-4), dpkg (>= 1.20.0), apt (>= 2.3.0), libzstd1
endif
endif

ifneq (,$(shell which xcpretty))
ifeq ($(V),0)
XCPRETTY := | xcpretty
endif
endif

MAKEFLAGS += --no-print-directory

export EXPANDED_CODE_SIGN_IDENTITY =
export EXPANDED_CODE_SIGN_IDENTITY_NAME =

STRIP = xcrun strip

ifneq ($(MAC), 1)
export PRODUCT_BUNDLE_IDENTIFIER = "org.coolstar.SileoStore"
SILEO_ID   = org.coolstar.sileo
else
export PRODUCT_BUNDLE_IDENTIFIER = "sileo"
SILEO_ID   = sileo
endif
export DISPLAY_NAME = "Sileo"
ICON = https:\/\/getsileo.app\/img\/icon.png
SILEO_NAME = Sileo
SILEO_APP  = Sileo.app
SILEO_VERSION = $$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" $(SILEO_STAGE_DIR)/$(PREFIX)/Applications/$(SILEO_APP)/$(CONTENTS)Info.plist)


ifeq ($(BETA), 1)
ifeq ($(MAC), 1)
export PRODUCT_BUNDLE_IDENTIFIER = "sileobeta"
SILEO_ID   = sileobeta
SILEO_APP  = Sileo.app
else
export PRODUCT_BUNDLE_IDENTIFIER = "org.coolstar.SileoBeta"
SILEO_ID   = org.coolstar.sileobeta
SILEO_APP  = Sileo-Beta.app
endif
ICON = https:\/\/getsileo.app\/img\/icon.png
export DISPLAY_NAME = "Sileo Beta"
SILEO_NAME = Sileo (Beta Channel)
SILEO_VERSION = $$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" $(SILEO_STAGE_DIR)/$(PREFIX)/Applications/$(SILEO_APP)/$(CONTENTS)Info.plist)+$$(git show -s --format=%cd --date=short HEAD | sed s/-//g).$$(git show -s --format=%cd --date=unix HEAD | sed s/-//g).$$(git rev-parse --short=7 HEAD)
endif

ifeq ($(NIGHTLY), 1)
ifeq ($(MAC), 1)
export PRODUCT_BUNDLE_IDENTIFIER = "sileonightly"
SILEO_ID   = sileonightly
SILEO_APP  = Sileo.app
else
export PRODUCT_BUNDLE_IDENTIFIER = "org.coolstar.SileoNightly"
SILEO_ID   = org.coolstar.sileonightly
SILEO_APP  = Sileo-Nightly.app
endif
export DISPLAY_NAME = "Sileo Nightly"
ICON = https:\/\/github.com\/Sileo\/Sileo\/raw\/stable\/Icons\/Nightly\/Nightly_iOS.png
SILEO_NAME = Sileo (Nightly Channel)
SILEO_VERSION = $$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" $(SILEO_STAGE_DIR)/$(PREFIX)/Applications/$(SILEO_APP)/$(CONTENTS)Info.plist)+$$(git show -s --format=%cd --date=short HEAD | sed s/-//g).$$(git show -s --format=%cd --date=unix HEAD | sed s/-//g).$$(git rev-parse --short=7 HEAD)
endif

ifeq ($(ALL_BOOTSTRAPS), 1)
DPKG_TYPE ?= xz
else ifeq ($(shell dpkg-deb --help | grep -qi "zstd" && echo 1),1)
DPKG_TYPE ?= zstd
else
DPKG_TYPE ?= xz
endif

.PHONY: demo demo-ipa
demo: demo-ipa

# Demo 不依赖 giveMeRoot、ldid 或 dpkg；签名由使用 IPA 的工具完成。
demo-ipa: SHELL := /bin/bash
demo-ipa:
	@echo "构建未签名 Sileo Demo（$(DEMO_CONFIGURATION)）"
	@set -o pipefail; \
		env -u PRODUCT_BUNDLE_IDENTIFIER -u DISPLAY_NAME \
		xcodebuild -jobs "$(DEMO_JOBS)" -project Sileo.xcodeproj -scheme "Sileo Demo" \
		-configuration "$(DEMO_CONFIGURATION)" -sdk iphoneos -destination 'generic/platform=iOS' \
		-derivedDataPath "$(DEMO_DERIVED_DATA_PATH)" ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
		CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= DEVELOPMENT_TEAM= \
		PROVISIONING_PROFILE= PROVISIONING_PROFILE_SPECIFIER= \
		IPHONEOS_DEPLOYMENT_TARGET="$(IOS_DEPLOYMENT_TARGET)" \
		RUN_CLANG_STATIC_ANALYZER="$(RUN_CLANG_STATIC_ANALYZER)" \
		SWIFT_TREAT_WARNINGS_AS_ERRORS="$(SWIFT_TREAT_WARNINGS_AS_ERRORS)" \
		GCC_TREAT_WARNINGS_AS_ERRORS="$(GCC_TREAT_WARNINGS_AS_ERRORS)" \
		CLANG_TREAT_WARNINGS_AS_ERRORS="$(CLANG_TREAT_WARNINGS_AS_ERRORS)" \
		build $(XCPRETTY)
	@set -euo pipefail; \
		test -f "$(DEMO_APP_DIR)/Info.plist"; \
		mkdir -p "$(DEMO_OUTPUT_DIR)"; \
		output_dir=$$(cd "$(DEMO_OUTPUT_DIR)" && pwd); \
		stage_dir=$$(mktemp -d "$$output_dir/.sileo-demo.XXXXXX"); \
		trap 'rm -rf "$$stage_dir"' EXIT; \
		app_dir="$$stage_dir/Payload/Sileo Demo.app"; \
		mkdir -p "$$stage_dir/Payload"; \
		ditto "$(DEMO_APP_DIR)" "$$app_dir"; \
		find "$$app_dir" -type d -name _CodeSignature -prune -exec rm -rf {} +; \
		find "$$app_dir" -type f -name embedded.mobileprovision -delete; \
		while IFS= read -r -d '' binary; do \
			if file -b "$$binary" | grep -q 'Mach-O'; then \
				if codesign -d "$$binary" >/dev/null 2>&1; then \
					codesign --remove-signature "$$binary"; \
				fi; \
			fi; \
		done < <(find "$$app_dir" -type f -print0); \
		version=$$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$$app_dir/Info.plist"); \
		ipa_name="Sileo-Demo_$$version-unsigned.ipa"; \
		(cd "$$stage_dir" && COPYFILE_DISABLE=1 /usr/bin/zip -qry "$$ipa_name" Payload); \
		mv -f "$$stage_dir/$$ipa_name" "$$output_dir/$$ipa_name"; \
		echo "已生成未签名 IPA：$$output_dir/$$ipa_name"

giveMeRoot/bin/giveMeRoot: giveMeRoot/giveMeRoot.c
	$(MAKE) -C giveMeRoot \
		CC="xcrun -sdk $(PLATFORM) clang -arch $(ARCH) -mios-version-min=15.0"
		
ifneq ($(MAC), 1)
all:: giveMeRoot/bin/giveMeRoot
else
all ::
endif

ifneq ($(MAC),1)
stage: all
	@echo $(BUILD_CONFIG)
	@echo $(ARCH)
	@echo $(PLATFORM)
	@echo $(SILEO_APP_DIR)
	@echo $(SILEO_STAGE_DIR)/$(PREFIX)/Applications/$(SILEO_APP)
	@set -o pipefail; \
		xcodebuild -jobs $(shell sysctl -n hw.ncpu) -project 'Sileo.xcodeproj' -scheme "$(SCHEME)" -configuration $(BUILD_CONFIG) -arch $(ARCH) -sdk $(PLATFORM) -derivedDataPath $(SILEOTMP) \
		CODE_SIGNING_ALLOWED=NO SILEO_STORAGE_PREFIX="$(PREFIX)" IPHONEOS_DEPLOYMENT_TARGET=$(IOS_DEPLOYMENT_TARGET) RUN_CLANG_STATIC_ANALYZER=$(RUN_CLANG_STATIC_ANALYZER) SWIFT_TREAT_WARNINGS_AS_ERRORS=$(SWIFT_TREAT_WARNINGS_AS_ERRORS) GCC_TREAT_WARNINGS_AS_ERRORS=$(GCC_TREAT_WARNINGS_AS_ERRORS) CLANG_TREAT_WARNINGS_AS_ERRORS=$(CLANG_TREAT_WARNINGS_AS_ERRORS) PRODUCT_BUNDLE_IDENTIFIER=$(PRODUCT_BUNDLE_IDENTIFIER) DISPLAY_NAME=$(DISPLAY_NAME) \
		DSTROOT=$(SILEOTMP)/install $(XCPRETTY) ALWAYS_EMBED_SWIFT_STANDARD_LIBRARIES=NO
	@rm -rf $(SILEO_STAGE_DIR)/
	@mkdir -p $(SILEO_STAGE_DIR)/$(PREFIX)/Applications/
	@mv $(SILEO_APP_DIR) $(SILEO_STAGE_DIR)/$(PREFIX)/Applications/$(SILEO_APP)
	
	@function process_exec { \
		$(STRIP) $$1; \
	}; \
	function process_bundle { \
		process_exec $$1/$$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" $$1/Info.plist); \
	}; \
	export -f process_exec process_bundle; \
	find $(SILEO_STAGE_DIR)/$(PREFIX)/Applications/$(SILEO_APP) -name '*.dylib' -print0 | xargs -I{} -0 bash -c 'process_exec "$$@"' _ {}; \
	find $(SILEO_STAGE_DIR)/$(PREFIX)/Applications/$(SILEO_APP) \( -name '*.framework' -or -name '*.appex' \) -print0 | xargs -I{} -0 bash -c 'process_bundle "$$@"' _ {}; \
	process_bundle $(SILEO_STAGE_DIR)/$(PREFIX)/Applications/$(SILEO_APP)
	
	@rm -rf $(SILEO_STAGE_DIR)/$(PREFIX)/Applications/$(SILEO_APP)/_CodeSignature
	@rm -rf $(SILEO_STAGE_DIR)/$(PREFIX)/Applications/$(SILEO_APP)/Frameworks
	@cp giveMeRoot/bin/giveMeRoot $(SILEO_STAGE_DIR)/$(PREFIX)/Applications/$(SILEO_APP)/
	@$(TARGET_CODESIGN) -SSileo/Entitlements.entitlements $(SILEO_STAGE_DIR)/$(PREFIX)/Applications/$(SILEO_APP)/
	@$(TARGET_CODESIGN) -SgiveMeRoot/Entitlements.plist $(SILEO_STAGE_DIR)/$(PREFIX)/Applications/$(SILEO_APP)/giveMeRoot
	@chmod 4755 $(SILEO_STAGE_DIR)/$(PREFIX)/Applications/$(SILEO_APP)/giveMeRoot
else
stage: all
	@set -o pipefail; \
		xcodebuild -jobs $(shell sysctl -n hw.ncpu) -project 'Sileo.xcodeproj' -scheme 'Sileo' $(DESTINATION) -configuration $(BUILD_CONFIG) ARCHS=$(ARCH) -derivedDataPath $(SILEOTMP) \
		RUN_CLANG_STATIC_ANALYZER=$(RUN_CLANG_STATIC_ANALYZER) SWIFT_TREAT_WARNINGS_AS_ERRORS=$(SWIFT_TREAT_WARNINGS_AS_ERRORS) GCC_TREAT_WARNINGS_AS_ERRORS=$(GCC_TREAT_WARNINGS_AS_ERRORS) CLANG_TREAT_WARNINGS_AS_ERRORS=$(CLANG_TREAT_WARNINGS_AS_ERRORS) \
		DSTROOT=$(SILEOTMP)/install $(XCPRETTY) ALWAYS_EMBED_SWIFT_STANDARD_LIBRARIES=NO
	@rm -rf $(SILEO_STAGE_DIR)
	@mkdir -p $(SILEO_STAGE_DIR)/$(PREFIX)/Applications/
	@rm -rf $(SILEO_STAGE_DIR)/$(PREFIX)/Applications/$(SILEO_APP)
	@mv $(SILEO_APP_DIR) $(SILEO_STAGE_DIR)/$(PREFIX)/Applications/$(SILEO_APP)
	@rm -rf $(SILEO_STAGE_DIR)/$(PREFIX)/Applications/$(SILEO_APP)/Frameworks
endif

ifeq ($(MAC), 1)
package: stage
	@cp -a ./layout/DEBIAN $(SILEO_STAGE_DIR)
	@sed -e s/@@MARKETING_VERSION@@/$(SILEO_VERSION)/ \
		-e 's/@@PACKAGE_ID@@/$(SILEO_ID)/' \
		-e 's/@@PACKAGE_NAME@@/$(SILEO_NAME)/' \
		-e 's/@@DEB_ARCH@@/$(DEB_ARCH)/' \
		-e 's/@@ICON@@/$(ICON)/' \
		-e 's/@@DEB_DEPENDS@@/$(DEB_DEPENDS)/' $(SILEO_STAGE_DIR)/DEBIAN/control.in > $(SILEO_STAGE_DIR)/DEBIAN/control
	@mv $(SILEO_STAGE_DIR)/DEBIAN/postinst-mac.in $(SILEO_STAGE_DIR)/DEBIAN/postinst
	@chmod 0755 $(SILEO_STAGE_DIR)/DEBIAN/postinst
	@rm -f $(SILEO_STAGE_DIR)/DEBIAN/control.in
	@rm -rf $(SILEO_STAGE_DIR)/DEBIAN/postinst.in
	@rm -rf $(SILEO_STAGE_DIR)/DEBIAN/postinst-mac.in
	@rm -rf $(SILEO_STAGE_DIR)/DEBIAN/prerm
	@rm -rf $(SILEO_STAGE_DIR)/DEBIAN/triggers
	@rm -rf $(SILEO_STAGE_DIR)/$(PREFIX)/Applications/$(SILEO_APP)/Contents/PkgInfo
	@mv $(SILEO_STAGE_DIR)/DEBIAN/prerm-mac $(SILEO_STAGE_DIR)/DEBIAN/prerm
	@chmod 0755 $(SILEO_STAGE_DIR)/DEBIAN/prerm
	@mkdir -p ./packages
	@dpkg-deb -Z$(DPKG_TYPE) --root-owner-group -b $(SILEO_STAGE_DIR) ./packages/$(SILEO_ID)_$(SILEO_VERSION)_$(DEB_ARCH).deb
else
package: stage
	@cp -a ./layout/DEBIAN $(SILEO_STAGE_DIR)
	@sed -e s/@@MARKETING_VERSION@@/$(SILEO_VERSION)/ \
		-e 's/@@PACKAGE_ID@@/$(SILEO_ID)/' \
		-e 's/@@PACKAGE_NAME@@/$(SILEO_NAME)/' \
		-e 's/@@DEB_ARCH@@/$(DEB_ARCH)/' \
		-e 's/@@ICON@@/$(ICON)/' \
		-e 's/@@DEB_DEPENDS@@/$(DEB_DEPENDS)/' $(SILEO_STAGE_DIR)/DEBIAN/control.in > $(SILEO_STAGE_DIR)/DEBIAN/control
	@rm -f $(SILEO_STAGE_DIR)/DEBIAN/control.in
	@sed -e s/@@SILEO_APP@@/$(SILEO_APP)/ \
		$(SILEO_STAGE_DIR)/DEBIAN/postinst.in > $(SILEO_STAGE_DIR)/DEBIAN/postinst
	@chmod 0755 $(SILEO_STAGE_DIR)/DEBIAN/postinst
	@rm -f $(SILEO_STAGE_DIR)/DEBIAN/postinst.in
	@rm -rf $(SILEO_STAGE_DIR)/DEBIAN/postinst-mac.in
	@rm -rf $(SILEO_STAGE_DIR)/DEBIAN/prerm-mac
	@rm -rf "$(SILEO_STAGE_DIR)/Applications/$(SILEO_APP)/Down_Down.bundle/DownView (macOS).bundle"
	@mkdir -p ./packages
	@dpkg-deb -Z$(DPKG_TYPE) --root-owner-group -b $(SILEO_STAGE_DIR) ./packages/$(SILEO_ID)_$(SILEO_VERSION)_$(DEB_ARCH).deb
endif

clean::
	@$(MAKE) -C giveMeRoot clean
	@rm -rf $(SILEOTMP)

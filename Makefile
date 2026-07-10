# P-SFLS (Pragun's Superfast Laser Simulation)
# Build targets: test, cli, gui, app, run, clean

SWIFTC       := swiftc
CACHE_DIR    := /tmp/psfls-module-cache
BUILD_DIR    := .build
DIST_DIR     := dist
APP_BUNDLE   := $(DIST_DIR)/P-SFLS.app
SWIFT_FLAGS  := -O -module-cache-path $(CACHE_DIR) -swift-version 5

KERNEL_SRCS  := $(wildcard src/geometry/*.swift) \
                $(wildcard src/kinematics/*.swift) \
                $(wildcard src/dynamics/*.swift) \
                $(wildcard src/mechanics/*.swift) \
                $(wildcard src/thermal/*.swift) \
                $(wildcard src/solver/*.swift)

CLI_SRCS     := $(wildcard src/cli/*.swift)
GUI_SRCS    := $(wildcard src/gui/*.swift)
GUI_VIEWS   := $(filter-out src/gui/PSFLSApp.swift,$(GUI_SRCS))
TEST_SRCS   := $(wildcard tests/*.swift)

.PHONY: all test cli gui app run docs-assets clean

all: cli gui

$(CACHE_DIR) $(BUILD_DIR):
	@mkdir -p $@

test: $(CACHE_DIR) $(BUILD_DIR)
	@TMPDIR=/tmp CLANG_MODULE_CACHE_PATH=$(CACHE_DIR) \
		$(SWIFTC) $(SWIFT_FLAGS) -parse-as-library $(KERNEL_SRCS) $(TEST_SRCS) -o $(BUILD_DIR)/verify
	@$(BUILD_DIR)/verify

cli: $(CACHE_DIR) $(BUILD_DIR)
	@test -n "$(CLI_SRCS)" || (echo "cli sources not present"; exit 1)
	@TMPDIR=/tmp CLANG_MODULE_CACHE_PATH=$(CACHE_DIR) \
		$(SWIFTC) $(SWIFT_FLAGS) -parse-as-library $(KERNEL_SRCS) $(CLI_SRCS) -o $(BUILD_DIR)/psfls

gui: $(CACHE_DIR) $(BUILD_DIR)
	@test -n "$(GUI_SRCS)" || (echo "gui sources not present"; exit 1)
	@TMPDIR=/tmp CLANG_MODULE_CACHE_PATH=$(CACHE_DIR) \
		$(SWIFTC) $(SWIFT_FLAGS) -parse-as-library \
		-framework SwiftUI -framework AppKit -framework Foundation \
		$(KERNEL_SRCS) $(GUI_SRCS) -o $(BUILD_DIR)/P-SFLS

app: gui
	@./scripts/bundle_app.sh

run: app
	@open "$(APP_BUNDLE)"

docs-assets: $(CACHE_DIR) $(BUILD_DIR)
	@TMPDIR=/tmp CLANG_MODULE_CACHE_PATH=$(CACHE_DIR) \
		$(SWIFTC) $(SWIFT_FLAGS) -parse-as-library \
		-framework SwiftUI -framework AppKit -framework Foundation \
		$(KERNEL_SRCS) $(GUI_VIEWS) scripts/render_docs_assets.swift -o $(BUILD_DIR)/render-docs
	@$(BUILD_DIR)/render-docs

clean:
	@rm -rf $(BUILD_DIR) $(DIST_DIR) out

# Recipes rely on bash (PIPESTATUS).
SHELL := /bin/bash
.DEFAULT_GOAL := help

# A step's log file: $(CI_LOGS)/<name>.log when CI_LOGS is set (CI uploads it from a failed job),
# else a new temp file.
log_path = $(if $(CI_LOGS),$$(mkdir -p "$(CI_LOGS)" && echo "$(CI_LOGS)/$(1).log"),$$(mktemp /tmp/$(1).XXXXXX))

##@ Setup

.PHONY: setup
setup: addons-install ## Install addons, the pinned Rust toolchain, and the library when bin/ lacks one; safe to rerun
	"$(MAKE)" -C addons/GdPlanningAI/rust setup
	@if [ -z "$$(find addons/GdPlanningAI/bin -type f \( -name '*.so' -o -name '*.dll' -o -name '*.dylib' \) | head -1)" ]; then \
		echo "No library in addons/GdPlanningAI/bin: building..."; \
		"$(MAKE)" -C addons/GdPlanningAI/rust build-release; \
	fi

##@ Testing

.PHONY: godot-import
godot-import: ## Refresh the .godot import and class-name cache; every GUT target depends on it (~4 s when nothing changed)
	@scripts/godot-import.sh "$(call log_path,godot-import)"

.PHONY: test
test: ## Run all tests (Rust + Godot); exits nonzero if any sub-suite fails
	@LOG=$$(mktemp /tmp/gdplanningai-test.XXXXXX); \
	STATUS=0; \
	echo "==> test-rust" >> $$LOG; \
	"$(MAKE)" test-rust >> $$LOG 2>&1 || STATUS=1; \
	echo "==> test-godot" >> $$LOG; \
	"$(MAKE)" test-godot >> $$LOG 2>&1 || STATUS=1; \
	cat $$LOG; \
	if [ $$STATUS -ne 0 ] || grep -qE "^GUT-SUITE-FAILED:|^CARGO-TEST-FAILED:" $$LOG; then \
		echo "ALL-TESTS-FAILED: a sub-suite failed (full log at $$LOG)"; \
		exit 1; \
	fi; \
	echo "ALL-TESTS-OK"; \
	exit 0

.PHONY: test-rust
test-rust: ## Run Rust tests only (propagates cargo test exit code)
	"$(MAKE)" -C addons/GdPlanningAI/rust test

.PHONY: test-rust-verbose
test-rust-verbose: ## Run Rust tests with cargo's full output and exit code (CI)
	"$(MAKE)" -C addons/GdPlanningAI/rust test-verbose

.PHONY: test-rust-coverage
test-rust-coverage: ## Run the Rust tests instrumented (CI): summary, HTML and LCOV coverage in target/llvm-cov (make setup installs the tools)
	"$(MAKE)" -C addons/GdPlanningAI/rust coverage

.PHONY: test-verbose
test-verbose: test-rust-verbose test-godot-verbose ## Run both suites with full output (CI); stops at the first failing suite

.PHONY: test-godot
test-godot: godot-import ## Run Godot integration tests (GUT headless); concise output, exits 0
	@echo "Running tests..."
	@LOG=$$(mktemp /tmp/gut-XXXXXX.log); \
	godot --headless -s --path . addons/gut/gut_cmdln.gd -gexit > $$LOG 2>&1; \
	STATUS=$$?; \
	OK=1; \
	for PAT in "SCRIPT ERROR" "Failed to load script" "Parse error"; do \
		if grep -qF "$$PAT" $$LOG; then \
			echo "GUT-SUITE-FAILED: output contains '$$PAT' (a test file failed to LOAD/parse)"; \
			OK=0; \
		fi; \
	done; \
	if [ $$STATUS -ne 0 ]; then \
		echo "GUT-SUITE-FAILED: gut_cmdln exited with $$STATUS"; \
		OK=0; \
	fi; \
	if [ $$OK -ne 1 ]; then \
		echo "GUT-SUITE-FAILED: see full log at $$LOG"; \
		grep -E "^(Passing Tests|Failing Tests|Asserts|Scripts|Warnings|Orphans)" $$LOG || cat $$LOG; \
	else \
		PASS=$$(grep -E "^Passing Tests" $$LOG | awk '{print $$NF}'); \
		FAIL=$$(grep -E "^Failing Tests" $$LOG | awk '{print $$NF}'); \
		[ -z "$$FAIL" ] && FAIL=0; \
		if [ -z "$$PASS" ] || [ "$$PASS" = 0 ]; then \
			echo "GUT-SUITE-FAILED: no tests ran; see $$LOG"; \
		else \
			echo "GUT-SUITE-OK ($$PASS passing, $$FAIL failing)"; \
		fi; \
	fi; \
	exit 0

.PHONY: test-godot-verbose
test-godot-verbose: godot-import ## Run the GUT suite with its full output and a real exit code (CI; test-godot is quiet on purpose)
	@LOG=$(call log_path,gut); \
	godot --headless -s --path . addons/gut/gut_cmdln.gd -gexit 2>&1 | tee $$LOG; \
	STATUS=$${PIPESTATUS[0]}; \
	OK=1; \
	for PAT in "SCRIPT ERROR" "Failed to load script" "Parse error"; do \
		if grep -qF "$$PAT" $$LOG; then \
			echo "GUT-SUITE-FAILED: output contains '$$PAT' (a test file failed to LOAD/parse)"; \
			OK=0; \
		fi; \
	done; \
	if [ $$STATUS -ne 0 ]; then \
		echo "GUT-SUITE-FAILED: gut_cmdln exited with $$STATUS"; \
		OK=0; \
	fi; \
	PASS=$$(grep -E "^Passing Tests" $$LOG | awk '{print $$NF}'); \
	if [ -z "$$PASS" ] || [ "$$PASS" = 0 ]; then \
		echo "GUT-SUITE-FAILED: no tests ran"; \
		OK=0; \
	fi; \
	[ $$OK -eq 1 ] && echo "GUT-SUITE-OK ($$PASS passing)"; \
	[ $$OK -eq 1 ]

.PHONY: test-e2e
test-e2e: godot-import ## Run the end-to-end example-scene cases (e2e=true in test/scenarios/scenes.cfg), one after another; a minute each
	@LOG=$(call log_path,e2e); \
	GDPAI_E2E=1 godot --headless -s --path . addons/gut/gut_cmdln.gd -gselect=test_scene_scenarios -gexit 2>&1 | tee $$LOG; \
	STATUS=$${PIPESTATUS[0]}; \
	if [ $$STATUS -ne 0 ] || grep -qE "SCRIPT ERROR|^Failing Tests" $$LOG; then \
		echo "E2E-FAILED: see $$LOG"; exit 1; \
	fi; \
	echo "E2E-OK"

.PHONY: test-godot-pipe-output
test-godot-pipe-output: godot-import ## Run Godot integration tests with full output to file
	@echo "Running tests with full output to test_output.log..."
	@rm -f test_output.log
	@godot --headless -s --path . addons/gut/gut_cmdln.gd -gexit > test_output.log 2>&1

.PHONY: test-compat
test-compat: ## Smoke-test the built library on the oldest supported Godot (Linux; downloads that editor)
	@dir=$$(GODOT_VERSION=$$("$(MAKE)" --no-print-directory godot-min-version) scripts/install-godot.sh .godot-bin/compat) && \
		scripts/compat-smoke.sh "$$dir/godot"

##@ Formatting and linting

.PHONY: necro
necro: ## Check every file against necro.yaml: house rules (README safety, Godot floor, effect specs) and the rust, rust-style, gdscript, gdscript-style, godot-arch, python, python-style and behaviors packs (rustfmt, clippy, gdformat, gdlint, Godot's analyzer, ruff, ty, style, arch, the behavior catalog)
	uv run --frozen necro

.PHONY: necro-fix
necro-fix: ## Fix what can be fixed with necro --fix (rustfmt, gdformat, ruff format, GDScript spacing); reports what's left
	uv run --frozen necro --fix

##@ Checks

.PHONY: check
check: ## Run every hook in .pre-commit-config.yaml on every file, as CI's precommit job does (formatters may rewrite, then it fails)
	uv run prek run --all-files --show-diff-on-failure

##@ Cleaning

.PHONY: clean
clean: ## Remove intermediates (media/captures, logs, instrumented profiles); bins, caches and addons stay
	@size=$$(du -sch media/captures *.log default_*.profraw 2>/dev/null | tail -n 1 | cut -f1); \
	rm -rf media/captures *.log default_*.profraw; \
	echo "clean: removed intermediates ($${size:-nothing there})"

.PHONY: clean-cache
clean-cache: clean ## Also remove caches (.godot/, Rust target/); addons and bins stay
	@du -sh .godot addons/GdPlanningAI/rust/target 2>/dev/null || true
	@rm -rf .godot
	"$(MAKE)" -C addons/GdPlanningAI/rust clean-cache
	@echo "clean-cache: removed .godot/ and the Rust target/ cache"

##@ Documentation

.PHONY: check-docs
check-docs: ## Check consistency of README and LICENSE between root and addon directory
	@echo "Checking documentation consistency..."
	@diff -u README.md addons/GdPlanningAI/README.md || (echo "ERROR: README.md differs between root and addon directory (see diff above). Run 'make sync-docs' to sync." && exit 1)
	@diff -u LICENSE.txt addons/GdPlanningAI/LICENSE.txt || (echo "ERROR: LICENSE.txt differs between root and addon directory (see diff above). Run 'make sync-docs' to sync." && exit 1)
	@echo "Documentation is consistent"

.PHONY: sync-docs
sync-docs: ## Copy README and LICENSE from root to addon directory
	@echo "Syncing documentation to addon directory..."
	@cp README.md addons/GdPlanningAI/README.md
	@cp LICENSE.txt addons/GdPlanningAI/LICENSE.txt
	@echo "Documentation synced successfully"

.PHONY: docs
docs: ## Re-embed docs/generated/*.mmd into docs/ARCHITECTURE.md
	python3 scripts/generate_docs.py

.PHONY: api
api: ## Rewrite docs/API.md, the public surface, from the code (necro fails while it is stale)
	uv run --frozen scripts/api_surface.py

.PHONY: docs-check
docs-check: ## Fail when docs/ARCHITECTURE.md drifts from docs/generated/ (CI runs this)
	python3 scripts/generate_docs.py --check

##@ Editor

.PHONY: launch-editor
launch-editor: ## Launch the Godot editor with this project (uses godotenv pinned version if available)
	@if command -v godotenv >/dev/null 2>&1; then \
		echo "Using godotenv pinned Godot version..."; \
		$$(godotenv godot env get) --editor --path .; \
	else \
		echo "Warning: godotenv not found, falling back to system godot"; \
		godot --editor --path .; \
	fi

##@ Addons

.PHONY: addons-install
addons-install: ## Install Godot addons from addons.jsonc
	godotenv addons install

##@ Godot Version

.PHONY: godot-pin
godot-pin: ## Pin current Godot version to .godotrc (uses godotenv)
	godotenv godot pin

.PHONY: godot-pin-version
godot-pin-version: ## Pin specific Godot version (usage: make godot-pin-version VERSION=4.6-stable)
	@if [ -z "$(VERSION)" ]; then echo "Usage: make godot-pin-version VERSION=4.6-stable"; exit 1; fi
	godotenv godot use $(VERSION) --no-dotnet
	godotenv godot pin

.PHONY: godot-version
godot-version: ## Print the pinned Godot version (global.json, the one source CI and godotenv read)
	@uv run --no-project python -c "import json; print(json.load(open('global.json'))['msbuild-sdks']['Godot.NET.Sdk'])"

.PHONY: godot-min-version
godot-min-version: ## Print the oldest supported Godot (compatibility_minimum in the .gdextension)
	@sed -n 's/^compatibility_minimum *= *"\([^"]*\)".*/\1/p' addons/GdPlanningAI/gdplanningai.gdextension

.PHONY: godot-install-pinned
godot-install-pinned: ## Install the pinned Godot version (uses godotenv)
	godotenv godot install --no-dotnet

##@ Help

.PHONY: help
help: ## Show this help message
	@awk 'BEGIN {FS = ":.*?## "}; /^##@ / {printf "\n\033[1m%s\033[0m\n", substr($$0, 5)}; /^[a-zA-Z_-]+:.*?## / {printf "  \033[36m%-18s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

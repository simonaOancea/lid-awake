# Swift Testing ships with the command line tools but is not on their default
# search path, so the test build names its location explicitly.
CLT := /Library/Developer/CommandLineTools
ifneq ($(wildcard $(CLT)/Library/Developer/Frameworks/Testing.framework),)
TEST_FLAGS := \
	-Xswiftc -F -Xswiftc $(CLT)/Library/Developer/Frameworks \
	-Xswiftc -plugin-path -Xswiftc $(CLT)/usr/lib/swift/host/plugins/testing \
	-Xlinker -F -Xlinker $(CLT)/Library/Developer/Frameworks \
	-Xlinker -rpath -Xlinker $(CLT)/Library/Developer/Frameworks \
	-Xlinker -rpath -Xlinker $(CLT)/Library/Developer/usr/lib
endif

.PHONY: build test

build:
	swift build -c release

test:
	swift test $(TEST_FLAGS)

# --- the guard (root) --------------------------------------------------------

LABEL := com.simonaoancea.lid-awake.guard
GUARD_BIN := /Library/PrivilegedHelperTools/$(LABEL)
GUARD_PLIST := /Library/LaunchDaemons/$(LABEL).plist
# Extra guard arguments for a test install, e.g. make install-guard GUARD_ARGS="--time-limit 120"
GUARD_ARGS ?=

.PHONY: dry-run install-guard uninstall-guard

dry-run:
	swift run lid-awake-guard --dry-run $(GUARD_ARGS)

# Run this as yourself. It asks for your password once, for the root-owned parts.
install-guard: build
	support/make-guard-plist.sh $$(id -u) .build/guard.plist $(GUARD_ARGS)
	sudo install -d -o root -g wheel -m 0755 /Library/PrivilegedHelperTools
	sudo install -o root -g wheel -m 0755 .build/release/lid-awake-guard $(GUARD_BIN)
	sudo install -o root -g wheel -m 0644 .build/guard.plist $(GUARD_PLIST)
	-sudo launchctl bootout system/$(LABEL) 2>/dev/null
	sleep 1
	sudo rm -f /var/run/lid-awake/status.json
	sudo launchctl bootstrap system $(GUARD_PLIST)
	sleep 6
	cat /var/run/lid-awake/status.json

uninstall-guard:
	-sudo launchctl bootout system/$(LABEL) 2>/dev/null
	sudo /usr/bin/pmset -a disablesleep 0
	sudo rm -f $(GUARD_BIN) $(GUARD_PLIST) /var/log/lid-awake.log /var/log/lid-awake.log.1 /var/log/lid-awake.err
	sudo rm -rf /var/run/lid-awake

# --- the app (you) -----------------------------------------------------------

# Extra app arguments for a dry run, e.g. make dry-run-app APP_ARGS="--sessions-dir /tmp/s"
APP_ARGS ?=

.PHONY: dry-run-app

# Meets `make dry-run` in its temporary folder. Sends no message.
dry-run-app:
	swift run lid-awake --dry-run $(APP_ARGS)

APP_LABEL := com.simonaoancea.lid-awake
APP := $(HOME)/Applications/lid-awake.app
APP_PLIST := $(HOME)/Library/LaunchAgents/$(APP_LABEL).plist
APP_ERRORS := $(HOME)/Library/Logs/lid-awake.err

.PHONY: app install-app uninstall-app install uninstall

app: build
	support/make-app.sh .build/release/lid-awake .build

# No password needed: everything goes into your own folders.
install-app: app
	-launchctl bootout gui/$$(id -u)/$(APP_LABEL) 2>/dev/null
	mkdir -p "$(HOME)/Applications" "$(HOME)/Library/LaunchAgents" "$(HOME)/Library/Logs"
	rm -rf "$(APP)"
	cp -R .build/lid-awake.app "$(APP)"
	support/make-agent-plist.sh "$(APP)/Contents/MacOS/lid-awake" "$(APP_ERRORS)" "$(APP_PLIST)"
	sleep 1
	launchctl bootstrap gui/$$(id -u) "$(APP_PLIST)"
	sleep 3
	tail -n 3 "$(HOME)/Library/Logs/lid-awake.log"

uninstall-app:
	-launchctl bootout gui/$$(id -u)/$(APP_LABEL) 2>/dev/null
	rm -rf "$(APP)"
	rm -f "$(APP_PLIST)" "$(HOME)/Library/Logs/lid-awake.log" "$(HOME)/Library/Logs/lid-awake.log.1" "$(APP_ERRORS)"
	-defaults delete $(APP_LABEL) 2>/dev/null

# --- both --------------------------------------------------------------------

install: install-app install-guard

uninstall: uninstall-app uninstall-guard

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

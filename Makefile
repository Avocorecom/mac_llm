PREFIX ?= /usr/local
BINARY_NAME = macllm
BUILD_DIR = .build/release
SWIFT_FLAGS = -c release --disable-sandbox

.PHONY: build install uninstall clean

build:
	swift build $(SWIFT_FLAGS)
	@echo "\n✅ Built: $(BUILD_DIR)/$(BINARY_NAME)"
	@echo "   Size: $$(du -h $(BUILD_DIR)/$(BINARY_NAME) | cut -f1)"

install: build
	install -d $(PREFIX)/bin
	install -m 755 $(BUILD_DIR)/$(BINARY_NAME) $(PREFIX)/bin/$(BINARY_NAME)
	@echo "✅ Installed to $(PREFIX)/bin/$(BINARY_NAME)"

uninstall:
	rm -f $(PREFIX)/bin/$(BINARY_NAME)
	@echo "✅ Removed $(PREFIX)/bin/$(BINARY_NAME)"

clean:
	swift package clean
	rm -rf .build
	@echo "✅ Cleaned"

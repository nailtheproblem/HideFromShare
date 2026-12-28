.PHONY: build install check check-ui check-live package examples

build:
	@Scripts/build.sh

install: build
	@Scripts/install.sh

check:
	swift test
	Tests/Fixtures/Offline/check.sh

check-ui:
	Scripts/check-windows.sh

check-live:
	Scripts/check-live.sh

package:
	@Scripts/build.sh --universal

examples:
	@Scripts/examples.sh

PREFIX ?= /usr/local
DESTDIR ?=
TCLSH ?= ttrek run tclsh9.1
PACKAGE_DIR = $(DESTDIR)$(PREFIX)/lib/stripe-sdk-tcl-core0.1.3

.PHONY: all install test
all:
	@echo "Tcl package. Run make install."

install:
	install -d "$(PACKAGE_DIR)/library"
	install -m 644 pkgIndex.tcl LICENSE "$(PACKAGE_DIR)/"
	install -m 644 library/*.tcl "$(PACKAGE_DIR)/library/"

test:
	$(TCLSH) "$(CURDIR)/tests/all.tcl"

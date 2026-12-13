# Builds the drag-and-drop helper for yazi (needs gtk3).
OUT = ../bin/drag
CFLAGS ?= -O2 -Wall -Wextra
PKGS = gtk+-3.0

$(OUT): drag.c
	$(CC) $(CFLAGS) drag.c -o $(OUT) $$(pkg-config --cflags --libs $(PKGS))

clean:
	rm -f $(OUT)
.PHONY: clean

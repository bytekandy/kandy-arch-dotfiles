# Builds the waybar dropdown panels (needs gtk3, gtk-layer-shell, json-glib).
OUT = ../bin/dropdown
CFLAGS ?= -O2 -Wall -Wextra
PKGS = gtk+-3.0 gtk-layer-shell-0 json-glib-1.0

$(OUT): dropdown.c
	$(CC) $(CFLAGS) dropdown.c -o $(OUT) $$(pkg-config --cflags --libs $(PKGS))

clean:
	rm -f $(OUT)
.PHONY: clean

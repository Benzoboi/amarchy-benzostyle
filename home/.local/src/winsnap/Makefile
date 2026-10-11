CXXFLAGS ?= -O2
CXXFLAGS += -shared -fPIC -std=c++2b -Wno-c++11-narrowing --no-gnu-unique
INCLUDES = `pkg-config --cflags pixman-1 libdrm hyprland libinput libudev wayland-server xkbcommon`

winsnap.so: main.cpp
	g++ $(CXXFLAGS) $(INCLUDES) $^ -o $@

clean:
	rm -f winsnap.so

# Replace the installed file atomically: overwriting a loaded .so in place
# crashes Hyprland.
DEST = $(HOME)/.local/lib/hyprland/winsnap.so
install: winsnap.so
	cp winsnap.so $(DEST).new && mv -f $(DEST).new $(DEST)

.PHONY: clean install

vptr: vptr.c vp.c vp.h
	cc -O2 -I. -o $@ vptr.c vp.c $$(pkg-config --cflags --libs wayland-client)

vp.h: wlr-virtual-pointer-unstable-v1.xml
	wayland-scanner client-header $< $@

vp.c: wlr-virtual-pointer-unstable-v1.xml
	wayland-scanner private-code $< $@

clean:
	rm -f vptr vp.c vp.h

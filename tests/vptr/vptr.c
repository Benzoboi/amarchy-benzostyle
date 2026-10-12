// vptr: drive a virtual pointer for UI tests (wlr-virtual-pointer).
//   vptr move X Y            absolute, global layout coordinates
//   vptr click X Y [right]
//   vptr drag X1 Y1 X2 Y2 [steps] [holdms]
// VPTR_W / VPTR_H: layout size (default 3840 x 1080).
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <time.h>
#include <wayland-client.h>
#include <linux/input-event-codes.h>
#include "vp.h"

static struct zwlr_virtual_pointer_manager_v1 *mgr;
static struct wl_seat *seat;
static struct zwlr_virtual_pointer_v1 *ptr;
static struct wl_display *dpy;
static unsigned W = 3840, H = 1080;

static void reg(void *d, struct wl_registry *r, uint32_t name, const char *iface, uint32_t v) {
  if (!strcmp(iface, zwlr_virtual_pointer_manager_v1_interface.name))
    mgr = wl_registry_bind(r, name, &zwlr_virtual_pointer_manager_v1_interface, 1);
  else if (!strcmp(iface, wl_seat_interface.name) && !seat)
    seat = wl_registry_bind(r, name, &wl_seat_interface, 1);
}
static void unreg(void *d, struct wl_registry *r, uint32_t n) {}
static const struct wl_registry_listener rl = {reg, unreg};

static uint32_t now(void) {
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return t.tv_sec * 1000 + t.tv_nsec / 1000000;
}
static void move(double x, double y) {
  zwlr_virtual_pointer_v1_motion_absolute(ptr, now(), (uint32_t)x, (uint32_t)y, W, H);
  zwlr_virtual_pointer_v1_frame(ptr);
  wl_display_roundtrip(dpy);
}
static void button(uint32_t b, int down) {
  zwlr_virtual_pointer_v1_button(ptr, now(), b, down ? WL_POINTER_BUTTON_STATE_PRESSED : WL_POINTER_BUTTON_STATE_RELEASED);
  zwlr_virtual_pointer_v1_frame(ptr);
  wl_display_roundtrip(dpy);
}

int main(int argc, char **argv) {
  if (argc < 4) { fprintf(stderr, "usage: vptr move|click|drag ...\n"); return 1; }
  if (getenv("VPTR_W")) W = atoi(getenv("VPTR_W"));
  if (getenv("VPTR_H")) H = atoi(getenv("VPTR_H"));
  dpy = wl_display_connect(NULL);
  if (!dpy) { fprintf(stderr, "no wayland\n"); return 1; }
  struct wl_registry *r = wl_display_get_registry(dpy);
  wl_registry_add_listener(r, &rl, NULL);
  wl_display_roundtrip(dpy);
  if (!mgr) { fprintf(stderr, "no virtual pointer manager\n"); return 1; }
  ptr = zwlr_virtual_pointer_manager_v1_create_virtual_pointer(mgr, seat);
  wl_display_roundtrip(dpy);

  if (!strcmp(argv[1], "move")) {
    move(atof(argv[2]), atof(argv[3]));
  } else if (!strcmp(argv[1], "click")) {
    uint32_t b = (argc > 4 && !strcmp(argv[4], "right")) ? BTN_RIGHT : BTN_LEFT;
    move(atof(argv[2]), atof(argv[3]));
    usleep(80000);
    button(b, 1);
    usleep(60000);
    button(b, 0);
  } else if (!strcmp(argv[1], "drag") && argc >= 6) {
    double x1 = atof(argv[2]), y1 = atof(argv[3]), x2 = atof(argv[4]), y2 = atof(argv[5]);
    int steps = argc > 6 ? atoi(argv[6]) : 30, hold = argc > 7 ? atoi(argv[7]) : 150;
    move(x1, y1);
    usleep(100000);
    button(BTN_LEFT, 1);
    usleep(hold * 1000);
    for (int i = 1; i <= steps; i++) {
      move(x1 + (x2 - x1) * i / steps, y1 + (y2 - y1) * i / steps);
      usleep(16000);
    }
    usleep(150000);
    button(BTN_LEFT, 0);
  }
  usleep(50000);
  zwlr_virtual_pointer_v1_destroy(ptr);
  wl_display_roundtrip(dpy);
  wl_display_disconnect(dpy);
  return 0;
}

/* menubar-gtk-probe -- X-level probe + XTest driver for the XEmacs GTK menubar harness.
 *
 * Subcommands:
 *   frame [wait_secs]    Find XEmacs frame window id + geometry.
 *                        If wait_secs is provided, retries every 0.5s until viewable.
 *   pin X Y             XMoveWindow the frame to X Y, report back new geometry.
 *   focus               XSetInputFocus to the frame.
 *   click X Y [btn=1]   XTest motion + settle 120ms + press + release.
 *   move X Y            XTest motion + settle 120ms.
 *   key NAME [n=1]      XTest key press/release n times (keysym name).
 *   popups              List viewable override-redirect root children (id WxH+X+Y).
 *   items Y0 Y1          Per-row ink cluster detection in the frame band [Y0, Y1).
 *                        Prints: "run start-end center=C"
 *   tree                Recursive window tree under the frame.
 */
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/keysym.h>
#include <X11/extensions/XTest.h>
#include <ctype.h>
#include <string.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static Display *d;
static Window root;
static int xerrors;

static int swallow (Display *dd, XErrorEvent *ev) { (void) dd; (void) ev; xerrors++; return 0; }

typedef struct { Window w; int x, y, wd, ht; unsigned long area; int named; } Winfo;

static int is_xemacs_window (Window w) {
  char *nm = NULL; XClassHint ch; int hit = 0;
  if (XFetchName (d, w, &nm) && nm && strncmp (nm, "XEmacs", 6) == 0) hit = 1;
  if (!hit && nm) {
    char *p; for (p = nm; *p; p++) *p = tolower ((unsigned char) *p);
    if (strstr (nm, "xemacs")) hit = 1;
  }
  if (nm) XFree (nm);
  if (!hit && XGetClassHint (d, w, &ch)) {
    if ((ch.res_name && strcasecmp (ch.res_name, "xemacs") == 0)
	 || (ch.res_class && strcasecmp (ch.res_class, "xemacs") == 0)) hit = 1;
    if (ch.res_name) XFree (ch.res_name);
    if (ch.res_class) XFree (ch.res_class);
  }
  return hit;
}

static int find_frame (Winfo *out) {
  Window r, p, *kids = NULL; unsigned int n = 0, i;
  memset (out, 0, sizeof *out);
  if (!XQueryTree (d, root, &r, &p, &kids, &n)) return 1;
  for (i = 0; i < n; i++) {
    XWindowAttributes a;
    if (!XGetWindowAttributes (d, kids[i], &a)) continue;
    if (a.map_state != IsViewable || a.override_redirect) continue;
    Winfo cand = { kids[i], a.x, a.y, a.width, a.height, (unsigned long) a.width * a.height, 0 };
    cand.named = is_xemacs_window (kids[i]);
    if (cand.named) {
      if (!out->named || out->w == 0 || cand.area > out->area) *out = cand;
    } else if (out->w == 0 || (!out->named && cand.area > out->area)) {
      *out = cand;
    }
  }
  XFree (kids);
  return out->w ? 0 : 1;
}

static void list_popups (void) {
  Window r, p, *kids = NULL; unsigned int n = 0, i;
  if (!XQueryTree (d, root, &r, &p, &kids, &n)) return;
  for (i = 0; i < n; i++) {
    XWindowAttributes a;
    if (!XGetWindowAttributes (d, kids[i], &a)) continue;
    if (a.override_redirect && a.map_state == IsViewable)
	  printf ("id=0x%lx %dx%d+%d+%d\n", kids[i], a.width, a.height, a.x, a.y);
  }
  XFree (kids);
}

typedef struct { unsigned char *px; int w, h; } Band;

static int grab_band (Window w, int x0, int y0, int bw, int bh, Band *out) {
  XImage *im = XGetImage (d, w, x0, y0, bw, bh, AllPlanes, ZPixmap);
  if (!im) return 0;
  if (im->bits_per_pixel != 32 && im->bits_per_pixel != 24) { XDestroyImage (im); return 0; }
  out->w = bw; out->h = bh; out->px = malloc ((size_t) bw * bh);
  if (!out->px) { XDestroyImage (im); return 0; }
  int ro = (im->red_mask == 0xff0000) ? 2 : 0;
  int go = (im->green_mask == 0xff00) ? 1 : 0;
  int bo = (im->blue_mask == 0xff0000) ? 0 : 2;
  for (int yi = 0; yi < bh; yi++)
    for (int xi = 0; xi < bw; xi++) {
      unsigned char *p = (unsigned char *) im->data
	+ (size_t) yi * im->bytes_per_line
	+ (size_t) xi * (im->bits_per_pixel / 8);
      out->px[(size_t) yi * bw + xi] = (unsigned char) ((p[ro] + p[go] + p[bo]) / 3);
    }
  XDestroyImage (im);
  return 1;
}

static int band_bg (Band *b) {
  int hist[256] = {0}, i, best = 0, bestv = -1;
  for (i = 0; i < b->w * b->h; i++) hist[b->px[i]]++;
  for (i = 0; i < 256; i++) if (hist[i] > bestv) { bestv = hist[i]; best = i; }
  return best;
}

int main (int argc, char **argv) {
  Winfo f;
  if (argc < 2) return 64;
  d = XOpenDisplay (NULL); if (!d) return 2;
  root = DefaultRootWindow (d); XSetErrorHandler (swallow);
  const char *cmd = argv[1];
  if (strcmp (cmd, "frame") == 0) {
    int wait = (argc >= 3) ? atoi (argv[2]) : 0;
    while (find_frame (&f) && wait > 0) { usleep (500000); wait--; }
    if (find_frame (&f)) { printf ("none\n"); return 1; }
    printf ("id=0x%lx %dx%d+%d+%d\n", f.w, f.wd, f.ht, f.x, f.y);
  } else if (strcmp (cmd, "pin") == 0 && argc >= 4) {
    if (find_frame (&f)) return 1;
    XMoveWindow (d, f.w, atoi (argv[2]), atoi (argv[3]));
    XSync (d, False); usleep (300000);
    find_frame (&f);
    printf ("id=0x%lx %dx%d+%d+%d errors=%d\n", f.w, f.wd, f.ht, f.x, f.y, xerrors);
  } else if (strcmp (cmd, "focus") == 0) {
    if (find_frame (&f)) return 1;
    XSetInputFocus (d, f.w, RevertToNone, CurrentTime);
    XSync (d, False); printf ("focus errors=%d\n", xerrors);
  } else if (strcmp (cmd, "click") == 0 && argc >= 4) {
    int x = atoi (argv[2]), y = atoi (argv[3]), btn = (argc > 4) ? atoi (argv[4]) : 1;
    XTestFakeMotionEvent (d, -1, x, y, CurrentTime); XSync (d, False); usleep (120000);
    XTestFakeButtonEvent (d, btn, True, CurrentTime); XSync (d, False); usleep (60000);
    XTestFakeButtonEvent (d, btn, False, CurrentTime); XSync (d, False);
    printf ("clicked %d,%d btn=%d\n", x, y, btn);
  } else if (strcmp (cmd, "move") == 0 && argc >= 4) {
    XTestFakeMotionEvent (d, -1, atoi (argv[2]), atoi (argv[3]), CurrentTime);
    XSync (d, False); usleep (120000);
    printf ("moved %d,%d\n", atoi (argv[2]), atoi (argv[3]));
  } else if (strcmp (cmd, "key") == 0 && argc >= 3) {
    KeySym ks = XStringToKeysym (argv[2]); KeyCode kc = XKeysymToKeycode (d, ks);
    int n = (argc > 3) ? atoi (argv[3]) : 1;
    for (int i = 0; i < n; i++) {
      XTestFakeKeyEvent (d, kc, True, CurrentTime); XSync (d, False); usleep (60000);
      XTestFakeKeyEvent (d, kc, False, CurrentTime); XSync (d, False); usleep (60000);
    }
    printf ("key %s x%d\n", argv[2], n);
  } else if (strcmp (cmd, "popups") == 0) {
    list_popups ();
  } else if (strcmp (cmd, "items") == 0 && argc >= 4) {
    Winfo fw; if (find_frame (&fw)) return 1;
    int y0 = atoi (argv[2]), y1 = atoi (argv[3]);
    Band b; if (!grab_band (fw.w, 0, y0, fw.wd, y1 - y0, &b)) return 1;
    int bg = band_bg (&b);
    /* Merge letter runs into words: letters sit up to 3 px apart, words
       about 19 px, so a gap of 8 px or less joins letters. */
    int in_run = 0, run_start = 0, merged_start = -1, merged_end = -1;
    for (int i = 0; i <= b.w; i++) {
      int ink = 0, is_ink = 0;
      if (i < b.w) {
        for (int x = 0; x < b.h; x++) if (abs (b.px[x * b.w + i] - bg) > 55) ink++;
        is_ink = ink >= 2;
      }
      if (is_ink && !in_run) { in_run = 1; run_start = i; }
      else if (!is_ink && in_run) {
        in_run = 0;
        int start = run_start, end = i - 1;
        if (merged_start < 0) { merged_start = start; merged_end = end; }
        else if (start - merged_end <= 8) { merged_end = end; }
        else {
          printf ("%d-%d center=%d\n", merged_start, merged_end, (merged_start + merged_end) / 2);
          merged_start = start; merged_end = end;
        }
      }
    }
    if (merged_start >= 0)
      printf ("%d-%d center=%d\n", merged_start, merged_end, (merged_start + merged_end) / 2);
    free (b.px);
  } else {
    fprintf (stderr, "unknown command: %s\n", cmd); return 64;
  }
  return 0;
}

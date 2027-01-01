/* wf286-sampler -- tick-loop ink sampler for the XEmacs GTK frame.
 * Reuses menubar-gtk-probe.c's frame-finding and band-ink logic.
 *
 *   wf286-sampler INTERVAL_MS DURATION_SECS [stopfile]
 *
 * Each tick prints one line:
 *   <epoch_s> <WxH+X+Y> title=<ink>/<clusters> menu=<ink>/<clusters>
 *             text=<ink>/<clusters> bot=<ink>/<clusters>
 * or "<epoch_s> noframe". Clusters = ink column runs merged with an 8px gap
 * (same merge as menubar-gtk-probe 'items').  "stopfile" ends the run early.
 */
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <ctype.h>
#include <string.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <time.h>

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

/* Count ink pixels and merged word clusters; prints "ink/clusters" into buf. */
static void band_stats (Band *b, char *buf, size_t bufsz) {
  int bg = band_bg (b);
  long ink = 0;
  int in_run = 0, run_start = 0, clusters = 0;
  int merged_start = -1, merged_end = -1;
  for (int i = 0; i <= b->w; i++) {
    int inkcols = 0, is_ink = 0;
    if (i < b->w) {
      for (int x = 0; x < b->h; x++)
	if (abs (b->px[x * b->w + i] - bg) > 55) { inkcols++; ink++; }
      is_ink = inkcols >= 2;
    }
    if (is_ink && !in_run) { in_run = 1; run_start = i; }
    else if (!is_ink && in_run) {
      in_run = 0;
      int start = run_start, end = i - 1;
      if (merged_start < 0) { merged_start = start; merged_end = end; }
      else if (start - merged_end <= 8) { merged_end = end; }
      else { clusters++; merged_start = start; merged_end = end; }
    }
  }
  if (merged_start >= 0) clusters++;
  snprintf (buf, bufsz, "%ld/%d", ink, clusters);
}

static double now_epoch (void) {
  struct timespec ts;
  clock_gettime (CLOCK_REALTIME, &ts);
  return (double) ts.tv_sec + ts.tv_nsec / 1e9;
}

int main (int argc, char **argv) {
  if (argc < 3) { fprintf (stderr, "usage: %s INTERVAL_MS DURATION_SECS [stopfile]\n", argv[0]); return 64; }
  int interval = atoi (argv[1]);
  double duration = atof (argv[2]);
  const char *stopfile = (argc > 3) ? argv[3] : NULL;
  d = XOpenDisplay (NULL); if (!d) { fprintf (stderr, "no display\n"); return 2; }
  root = DefaultRootWindow (d); XSetErrorHandler (swallow);
  double t_end = now_epoch () + duration;
  char t1[32], t2[32], t3[32], t4[32];
  while (now_epoch () < t_end) {
    double t = now_epoch ();
    Winfo f;
    if (find_frame (&f)) {
      printf ("%.3f noframe\n", t);
    } else {
      int y1 = (32 < f.ht) ? 32 : 0, y2 = (58 < f.ht) ? 58 : f.ht;      /* title bar */
      int m1 = (59 < f.ht) ? 59 : 0, m2 = (95 < f.ht) ? 95 : f.ht;      /* menubar */
      int x1 = (105 < f.ht) ? 105 : f.ht, x2 = (180 < f.ht) ? 180 : f.ht; /* text */
      int b1 = (f.ht - 45 > 0) ? f.ht - 45 : 0, b2 = (f.ht - 12 > 0) ? f.ht - 12 : 0; /* modeline */
      Band bt, bm, bx, bb;
      char *pt = NULL, *pm = NULL, *px = NULL, *pb = NULL;
      if (grab_band (f.w, 0, y1, f.wd, y2 - y1, &bt)) { band_stats (&bt, t1, sizeof t1); free (bt.px); pt = t1; }
      if (grab_band (f.w, 0, m1, f.wd, m2 - m1, &bm)) { band_stats (&bm, t2, sizeof t2); free (bm.px); pm = t2; }
      if (grab_band (f.w, 0, x1, f.wd, x2 - x1, &bx)) { band_stats (&bx, t3, sizeof t3); free (bx.px); px = t3; }
      if (grab_band (f.w, 0, b1, f.wd, b2 - b1, &bb)) { band_stats (&bb, t4, sizeof t4); free (bb.px); pb = t4; }
      printf ("%.3f %dx%d+%d+%d name=%d title=%s menu=%s text=%s bot=%s\n",
	      t, f.wd, f.ht, f.x, f.y, f.named,
	      pt ? pt : "-", pm ? pm : "-", px ? px : "-", pb ? pb : "-");
    }
    fflush (stdout);
    if (stopfile && access (stopfile, F_OK) == 0) break;
    usleep (interval * 1000);
  }
  return 0;
}

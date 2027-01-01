/* wf286-snap -- capture the XEmacs frame's top 110 rows at first map as PNG.
 *   wf286-snap OUT.png
 * Prints title-band (32..58) and menu-band (59..95) cluster x-ranges, saves PNG.
 */
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <ctype.h>
#include <string.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <zlib.h>

static Display *d;
static Window root;

typedef struct { Window w; int x, y, wd, ht; unsigned long area; int named; } Winfo;

static int is_xemacs_window (Window w) {
  char *nm = NULL; XClassHint ch; int hit = 0;
  if (XFetchName (d, w, &nm) && nm && strncmp (nm, "XEmacs", 6) == 0) hit = 1;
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
    if (cand.named) { if (!out->named || !out->w || cand.area > out->area) *out = cand; }
    else if (!out->w || (!out->named && cand.area > out->area)) *out = cand;
  }
  XFree (kids);
  return out->w ? 0 : 1;
}

static void put_be32 (unsigned char *p, unsigned long v) {
  p[0] = v >> 24; p[1] = v >> 16; p[2] = v >> 8; p[3] = v;
}

static unsigned char *chunk (const char *type, const unsigned char *data, unsigned long len, unsigned long *outlen) {
  unsigned long n = 8 + len + 4;
  unsigned char *c = malloc (n);
  put_be32 (c, len);
  memcpy (c + 4, type, 4);
  if (len) memcpy (c + 8, data, len);
  uLong crc = crc32 (0L, Z_NULL, 0);
  crc = crc32 (crc, c + 4, 4 + len);
  put_be32 (c + 8 + len, crc);
  *outlen = n;
  return c;
}

static int write_png (const char *path, unsigned char *rgb, int w, int h) {
  unsigned long rowlen = 1 + (unsigned long) w * 3;
  unsigned char *raw = malloc (rowlen * h);
  for (int y = 0; y < h; y++) {
    raw[y * rowlen] = 0;
    memcpy (raw + y * rowlen + 1, rgb + (size_t) y * w * 3, (size_t) w * 3);
  }
  uLongf zlen = compressBound ((unsigned long) h * rowlen);
  unsigned char *zbuf = malloc (zlen);
  if (compress (zbuf, &zlen, raw, h * rowlen) != Z_OK) return 0;
  unsigned char ihdr[13];
  put_be32 (ihdr, w); put_be32 (ihdr + 4, h);
  ihdr[8] = 8; ihdr[9] = 2; ihdr[10] = 0; ihdr[11] = 0; ihdr[12] = 0;
  FILE *f = fopen (path, "wb");
  if (!f) return 0;
  static const unsigned char sig[8] = {137, 80, 78, 71, 13, 10, 26, 10};
  fwrite (sig, 1, 8, f);
  unsigned long cl;
  unsigned char *c;
  c = chunk ("IHDR", ihdr, 13, &cl); fwrite (c, 1, cl, f); free (c);
  c = chunk ("IDAT", zbuf, zlen, &cl); fwrite (c, 1, cl, f); free (c);
  c = chunk ("IEND", NULL, 0, &cl); fwrite (c, 1, cl, f); free (c);
  fclose (f);
  free (raw); free (zbuf);
  return 1;
}

/* print merged ink-cluster x-ranges for rows [y0,y1) */
static void print_clusters (unsigned char *rgb, int w, int y0, int y1) {
  static int colink[4096];
  for (int x = 0; x < w; x++) {
    int bg = 0; int val = rgb[((size_t) y0 * w + x) * 3];
    int ink = 0;
    (void) bg; (void) val;
    colink[x] = 0;
  }
  /* bg = most common luminance over band */
  int hist[256] = {0}, bg = 0, best = -1;
  for (int y = y0; y < y1; y++) for (int x = 0; x < w; x++) {
    unsigned char *p = rgb + ((size_t) y * w + x) * 3;
    int l = (p[0] + p[1] + p[2]) / 3;
    hist[l]++;
  }
  for (int i = 0; i < 256; i++) if (hist[i] > best) { best = hist[i]; bg = i; }
  for (int y = y0; y < y1; y++) for (int x = 0; x < w; x++) {
    unsigned char *p = rgb + ((size_t) y * w + x) * 3;
    int l = (p[0] + p[1] + p[2]) / 3;
    if (abs (l - bg) > 55) colink[x]++;
  }
  int in_run = 0, run_start = 0, ms = -1, me = -1, first = 1;
  for (int x = 0; x <= w; x++) {
    int is_ink = (x < w) && colink[x] >= 2;
    if (is_ink && !in_run) { in_run = 1; run_start = x; }
    else if (!is_ink && in_run) {
      in_run = 0;
      int s = run_start, e = x - 1;
      if (ms < 0) { ms = s; me = e; }
      else if (s - me <= 8) me = e;
      else { if (!first) putchar (' '); printf ("%d-%d", ms, me); first = 0; ms = s; me = e; }
    }
  }
  if (ms >= 0) { if (!first) putchar (' '); printf ("%d-%d", ms, me); }
  putchar ('\n');
}

int main (int argc, char **argv) {
  if (argc < 2) return 64;
  d = XOpenDisplay (NULL); if (!d) return 2;
  root = DefaultRootWindow (d);
  Winfo f;
  while (find_frame (&f)) usleep (20000);
  int h = f.ht < 110 ? f.ht : 110;
  XImage *im = XGetImage (d, f.w, 0, 0, f.wd, h, AllPlanes, ZPixmap);
  if (!im) { fprintf (stderr, "XGetImage failed\n"); return 3; }
  unsigned char *rgb = malloc ((size_t) f.wd * h * 3);
  for (int y = 0; y < h; y++) for (int x = 0; x < f.wd; x++) {
    unsigned long px = XGetPixel (im, x, y);
    unsigned char *o = rgb + ((size_t) y * f.wd + x) * 3;
    o[0] = (px >> 16) & 0xff; o[1] = (px >> 8) & 0xff; o[2] = px & 0xff;
  }
  XDestroyImage (im);
  if (!write_png (argv[1], rgb, f.wd, h)) { fprintf (stderr, "png write failed\n"); return 4; }
  printf ("frame %dx%d+%d+%d top %d rows\n", f.wd, f.ht, f.x, f.y, h);
  printf ("title band (32..58): "); print_clusters (rgb, f.wd, 32, 58);
  printf ("menu band  (59..95): "); print_clusters (rgb, f.wd, 59, 95);
  free (rgb);
  return 0;
}

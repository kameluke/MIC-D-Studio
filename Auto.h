// Percentile-based software adjustment. Always measure uncorrected frame
// pixels.
typedef struct {
  double light, contrast, red, blue;
} Settings;
static double clampD(double x, double l, double h) {
  return fmax(l, fmin(x, h));
}
static int quant(const int *hist, int target) {
  for (int k = 0; k < 256; k++)
    if ((target -= hist[k]) <= 0)
      return k;
  return 255;
}
static Settings estimate(const unsigned char *rgb, int n) {
  int lum[256] = {0}, low[256] = {0}, high[256] = {0};
  for (int i = 0; i < n; i++) {
    const unsigned char *p = rgb + 3 * i;
    lum[(54 * p[0] + 183 * p[1] + 19 * p[2]) >> 8]++;
  }
  int cutoff = MAX(45, quant(lum, n * 7 / 10));
  double R = 0, G = 0, B = 0;
  int samples = 0;
  for (int i = 0; i < n; i++) {
    const unsigned char *p = rgb + 3 * i;
    int m = MIN(p[0], MIN(p[1], p[2])), M = MAX(p[0], MAX(p[1], p[2]));
    if (M < 253 && m >= cutoff * .78 && M - m <= M * .24 &&
        ((54 * p[0] + 183 * p[1] + 19 * p[2]) >> 8) >= cutoff) {
      R += p[0];
      G += p[1];
      B += p[2];
      samples++;
    }
  }
  double r = samples >= n / 50 ? clampD(G / R, .83, 1.20) : 1;
  double b = samples >= n / 50 ? clampD(G / B, .83, 1.20) : 1;
  for (int i = 0; i < n; i++) {
    const unsigned char *p = rgb + 3 * i;
    int a = clip(p[0] * r), c = clip(p[2] * b);
    low[MIN(a, MIN(p[1], c))]++;
    high[MAX(a, MAX(p[1], c))]++;
  }
  double l = quant(low, n / 200), h = quant(high, n - n / 200), span = h - l;
  double factor = clampD(232 / fmax(span, 1), .9, 1.7);
  double mix = clampD((span - 16) / 60, 0, 1);
  double k = 1 + (factor - 1) * mix;
  double offset = clampD((128 - (l + h) / 2) * k * mix, -62, 62);
  offset = clampD(offset, 5 - 128 - (l - 128) * k, 249 - 128 - (h - 128) * k);
  return (Settings){offset, k, r, b};
}
static const double periods[] = {0, .2, .4, .5, .6,  .8,  1,   2,
                                 5, 10, 30, 60, 300, 600, 3600};
// Keep the original schedule after jitter. Never repeat a frame to fill a gap.
static BOOL due(double t, double *next, double step, double tolerance) {
  if (!step)
    return YES;
  if (*next == 0)
    *next = t;
  if (t + tolerance < *next)
    return NO;
  *next += step * (1 + floor((t + tolerance - *next) / step));
  return YES;
}

#include <config.h>
#include "lisp.h"
#include "file-coding.h"
#include <unicode/ucsdet.h>
#include <string.h>

int icu_detect_confidence (struct icu_detect_sample *smp,
                           const unsigned char *src, Bytecount n,
                           const char *const *names, int name_count,
                           int *best_index)
{
  if (best_index)
    *best_index = -1;

  if (n > 0)
    {
      int space_left = 8192 - smp->len;
      int to_copy = (n < space_left) ? n : space_left;
      memcpy (smp->bytes + smp->len, src, to_copy);
      smp->len += to_copy;
    }

  if (smp->len == 0)
    return -1;

  UErrorCode err = U_ZERO_ERROR;
  UCharsetDetector *det = ucsdet_open (&err);
  if (U_FAILURE (err))
    return -1;

  ucsdet_setText (det, smp->bytes, smp->len, &err);
  int32_t nmatch = 0;
  const UCharsetMatch **ms = ucsdet_detectAll (det, &nmatch, &err);

  int best_conf = -1;
  if (U_SUCCESS (err) && ms)
    {
      for (int i = 0; i < nmatch; i++)
        {
          UErrorCode e2 = U_ZERO_ERROR;
          const char *name = ucsdet_getName (ms[i], &e2);
          if (name)
            {
              for (int j = 0; j < name_count; j++)
                {
                  if (strstr (name, names[j]) != NULL)
                    {
                      int conf = ucsdet_getConfidence (ms[i], &e2);
                      if (conf > best_conf)
                        {
                          best_conf = conf;
                          if (best_index)
                            *best_index = j;
                        }
                    }
                }
            }
        }
    }

  ucsdet_close (det);
  return best_conf;
}

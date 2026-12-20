/* coro-frame.h — shared initial-frame layout for coro_spawn and coro_swap.
   Included by both async-scheduler.c (C) and coro-asm.S (assembly), so this
   header must stay free of C declarations and standard headers.

   coro_spawn writes an initial frame that coro_swap must pop, slot for slot.
   Keeping the architecture/ABI choice and the frame sizes here makes the two
   sides share one definition instead of mirroring it by hand. */

#ifndef XEMACS_CORO_FRAME_H
#define XEMACS_CORO_FRAME_H

#if defined (__aarch64__)
#define CORO_ARCH_AARCH64 1
#define CORO_ARCH_X86_64 0
#elif defined (__x86_64__)
#define CORO_ARCH_AARCH64 0
#define CORO_ARCH_X86_64 1
#else
#error "coro-frame.h: unsupported architecture (need aarch64 or x86_64)"
#endif

#if CORO_ARCH_AARCH64
/* Six callee-saved GPR pairs, x29/x30 through x19/x20: 16 bytes each. */
#define CORO_AARCH64_GPR_FRAME_SIZE (6 * 16)

#if defined (__APPLE__)
/* Apple's arm64 ABI preserves all 128 bits of v8-v15 (q8-q15):
   4 pairs of 2 x 16 bytes. */
#define CORO_AARCH64_FULL_VECTOR_SAVE 1
#define CORO_AARCH64_FP_FRAME_SIZE (4 * 32)
#else
/* AAPCS64 (Linux et al.) preserves only the low 64 bits of v8-v15
   (d8-d15): 4 pairs of 2 x 8 bytes. */
#define CORO_AARCH64_FULL_VECTOR_SAVE 0
#define CORO_AARCH64_FP_FRAME_SIZE (4 * 16)
#endif

/* Total save area written by coro_swap on entry: vector area at the
   bottom (pushed last), GPR pairs above it. */
#define CORO_AARCH64_FRAME_SIZE \
  (CORO_AARCH64_FP_FRAME_SIZE + CORO_AARCH64_GPR_FRAME_SIZE)
#endif /* CORO_ARCH_AARCH64 */

#endif /* XEMACS_CORO_FRAME_H */

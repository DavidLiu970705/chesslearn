import 'dart:ffi';
import 'dart:io';

/// Instruction-set level of this CPU, used to pick the fastest engine build
/// that will still run here.
enum CpuTier {
  generic('通用'),
  avx2('AVX2'),
  avx512('AVX-512');

  const CpuTier(this.label);
  final String label;
}

CpuTier? _cached;

/// Detects the CPU tier. Windows asks the OS directly; elsewhere it assumes
/// AVX2 (any desktop CPU from the last ten years), and the engine installer
/// falls back to a slower build if that one fails to start.
CpuTier detectCpuTier() {
  return _cached ??= () {
    if (!Platform.isWindows) return CpuTier.avx2;
    try {
      final k32 = DynamicLibrary.open('kernel32.dll');
      final present = k32
          .lookupFunction<Int32 Function(Uint32), int Function(int)>(
            'IsProcessorFeaturePresent',
          );
      const pfAvx2 = 40;
      const pfAvx512f = 41;
      if (present(pfAvx512f) != 0) return CpuTier.avx512;
      if (present(pfAvx2) != 0) return CpuTier.avx2;
      return CpuTier.generic;
    } catch (_) {
      return CpuTier.avx2;
    }
  }();
}

/// The tiers to try, fastest first, for a CPU of [tier].
List<CpuTier> tiersFor(CpuTier tier) => [
  for (final t in CpuTier.values.reversed)
    if (t.index <= tier.index) t,
];

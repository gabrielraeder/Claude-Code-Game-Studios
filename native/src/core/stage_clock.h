#pragma once
/// One monotonic microsecond clock for the per-tick timers (RaceSim stage timers, KartBody collision stamps; story 012).
/// Allocation-free and header-only, so every per-tick file reads the same clock.

#include <chrono>

namespace dogworks {

/// Microseconds on a monotonic clock. Allocation-free.
inline double now_usec() {
	return std::chrono::duration<double, std::micro>(std::chrono::steady_clock::now().time_since_epoch()).count();
}

} // namespace dogworks

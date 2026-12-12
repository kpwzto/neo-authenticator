import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

final class _Timespec extends Struct {
  @Long()
  external int seconds;

  @Long()
  external int nanoseconds;
}

typedef _ClockGettimeNative = Int32 Function(Int32 clock, Pointer<_Timespec> out);
typedef _ClockGettime = int Function(int clock, Pointer<_Timespec> out);
typedef _TickCountNative = Uint64 Function();
typedef _TickCount = int Function();

/// Linux / Android: time since boot, counting suspend.
const _clockBoottime = 7;

/// macOS / iOS: keeps counting while the system sleeps (`CLOCK_UPTIME_RAW` does not).
const _clockMonotonicDarwin = 6;

/// Time since the device started, counting sleep. Unlike [DateTime.now] it does
/// not move when the date or time is changed in the system settings, so it is
/// what the app-lock delay is measured with. Null when it cannot be read.
Duration? timeSinceBoot() {
  try {
    if (Platform.isWindows) {
      final ticks = DynamicLibrary.open('kernel32.dll').lookupFunction<_TickCountNative, _TickCount>('GetTickCount64');
      return Duration(milliseconds: ticks());
    }
    final clock = Platform.isMacOS || Platform.isIOS ? _clockMonotonicDarwin : _clockBoottime;
    final read = DynamicLibrary.process().lookupFunction<_ClockGettimeNative, _ClockGettime>('clock_gettime');
    return using((arena) {
      final out = arena<_Timespec>();
      if (read(clock, out) != 0) return null;
      return Duration(seconds: out.ref.seconds, microseconds: out.ref.nanoseconds ~/ 1000);
    });
  } catch (_) {
    return null;
  }
}

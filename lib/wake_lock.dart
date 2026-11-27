// Blokada wygaszania ekranu: na webie Screen Wake Lock API, gdzie indziej – brak.
export 'wake_lock_stub.dart' if (dart.library.js_interop) 'wake_lock_web.dart';

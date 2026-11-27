/// Platforma bez obsługi blokady ekranu.
bool get wakeLockSupported => false;

/// Zwraca false – nie udało się włączyć.
Future<bool> setWakeLock(bool on) async => false;

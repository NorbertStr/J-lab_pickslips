/// Blokada wygaszania ekranu przez Screen Wake Lock API
/// (`navigator.wakeLock.request('screen')`).
///
/// Przeglądarka sama zwalnia blokadę, gdy aplikacja schodzi w tło
/// (inna karta, ekran zablokowany przyciskiem). Po powrocie blokada jest
/// zakładana ponownie, dopóki użytkownik jej nie wyłączy.
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

JSObject? _sentinel;
bool _wanted = false;
bool _listening = false;

JSObject get _navigator => web.window.navigator as JSObject;

bool get wakeLockSupported => _navigator.has('wakeLock');

/// Włącza / wyłącza blokadę. Zwraca true, gdy stan jest zgodny z żądanym.
Future<bool> setWakeLock(bool on) async {
  _wanted = on;
  if (!wakeLockSupported) return false;
  _listenForVisibility();
  if (on) return _acquire();
  await _release();
  return true;
}

void _listenForVisibility() {
  if (_listening) return;
  _listening = true;
  web.document.addEventListener(
    'visibilitychange',
    ((web.Event _) {
      if (_wanted && web.document.visibilityState == 'visible') {
        _acquire();
      }
    }).toJS,
  );
}

bool get _isHeld {
  final s = _sentinel;
  if (s == null) return false;
  final released = s['released'];
  return !(released is JSBoolean && released.toDart);
}

Future<bool> _acquire() async {
  if (_isHeld) return true;
  try {
    final wakeLock = _navigator['wakeLock'] as JSObject;
    final promise =
        wakeLock.callMethod<JSPromise<JSObject>>('request'.toJS, 'screen'.toJS);
    _sentinel = await promise.toDart;
    return true;
  } catch (_) {
    // Np. strona niewidoczna albo oszczędzanie baterii – spróbujemy po powrocie.
    _sentinel = null;
    return false;
  }
}

Future<void> _release() async {
  final s = _sentinel;
  _sentinel = null;
  if (s == null) return;
  try {
    await s.callMethod<JSPromise<JSAny?>>('release'.toJS).toDart;
  } catch (_) {}
}

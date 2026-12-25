import 'dart:js_interop';

@JS('console')
external JSObject get _browserConsole;

@JS()
extension type _BrowserConsole(JSObject _) implements JSObject {
  external void log(JSString message);
}

void emitWebLibrarySmokeTrace(String message) {
  _BrowserConsole(_browserConsole).log('ANYMEX_WEB_LIBRARY $message'.toJS);
}

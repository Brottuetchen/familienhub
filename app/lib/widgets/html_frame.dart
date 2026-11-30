/// An iframe in the widget tree (web only); elsewhere an empty box.
library;

export 'html_frame_stub.dart' if (dart.library.js_interop) 'html_frame_web.dart';

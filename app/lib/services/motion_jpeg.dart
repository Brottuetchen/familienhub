import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

final _length = RegExp(r'content-length:\s*(\d{1,8})', caseSensitive: false);

/// Cuts the single JPEG pictures out of a motion JPEG answer (`multipart/x-mixed-replace`).
///
/// A part normally names its length. Without it the picture ends where the next part starts, so a thumbnail inside
/// a picture does not end it.
Stream<Uint8List> jpegFrames(Stream<List<int>> source) async* {
  const limit = 8 * 1024 * 1024; // more than this without a picture: not what we asked for
  var buffer = Uint8List(0);
  var from = 0; // searched for the end up to here
  await for (final chunk in source) {
    final joined = Uint8List(buffer.length + chunk.length);
    joined.setRange(0, buffer.length, buffer);
    joined.setRange(buffer.length, joined.length, chunk);
    buffer = joined;
    while (true) {
      final start = _find(buffer, 0, 0xFF, 0xD8);
      if (start < 0) {
        if (buffer.length > 2048) buffer = buffer.sublist(buffer.length - 1024); // the part's header may be in there
        break;
      }
      final named = _length.allMatches(latin1.decode(Uint8List.sublistView(buffer, 0, start))).lastOrNull;
      final int end;
      if (named != null) {
        end = start + int.parse(named.group(1)!);
        if (end > limit) throw const FormatException('picture too large');
        if (end > buffer.length) break;
      } else {
        end = _end(buffer, from > start + 2 ? from : start + 2);
        if (end < 0) {
          if (buffer.length > limit) throw const FormatException('picture too large');
          from = buffer.length - 6;
          break;
        }
      }
      yield buffer.sublist(start, end);
      buffer = buffer.sublist(end);
      from = 0;
    }
  }
}

/// Behind the end marker FF D9 that a part boundary follows; -1 if it is not there yet.
int _end(Uint8List b, int from) {
  for (var i = from < 0 ? 0 : from; (i = _find(b, i, 0xFF, 0xD9)) >= 0; i++) {
    var k = i + 2;
    while (k < b.length && (b[k] == 0x0D || b[k] == 0x0A)) {
      k++;
    }
    if (k + 1 >= b.length) return -1;
    if (b[k] == 0x2D && b[k + 1] == 0x2D) return i + 2;
  }
  return -1;
}

int _find(Uint8List b, int from, int first, int second) {
  for (var i = b.indexOf(first, from); i >= 0 && i + 1 < b.length; i = b.indexOf(first, i + 1)) {
    if (b[i + 1] == second) return i;
  }
  return -1;
}

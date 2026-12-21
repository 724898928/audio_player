import 'package:path/path.dart' as p;

const Set<int> _trackSeparators = {
  0x2E,
  0x5F,
  0x2D,
  0x3001,
  0xFF0E,
  0xFF0D,
  0xFF3F,
  0x3002,
  0x2013,
  0x2014,
  0x2212,
  0xFE63,
};

const Set<int> _dashSeparators = {
  0x2D,
  0x2013,
  0x2014,
  0x2212,
  0xFF0D,
  0xFE63,
};

bool _isAsciiAlpha(int codeUnit) {
  return (codeUnit >= 0x41 && codeUnit <= 0x5A) ||
      (codeUnit >= 0x61 && codeUnit <= 0x7A);
}

bool _isAsciiDigit(int codeUnit) {
  return codeUnit >= 0x30 && codeUnit <= 0x39;
}

bool _isAsciiAlnum(int codeUnit) {
  return _isAsciiAlpha(codeUnit) || _isAsciiDigit(codeUnit);
}

bool _isWhitespace(int codeUnit) {
  return String.fromCharCode(codeUnit).trim().isEmpty;
}

String _stripTrackPrefix(String name) {
  final prefix = RegExp(r'^\d{1,3}(?!\d)').firstMatch(name);
  if (prefix == null) return name;
  final rest = name.substring(prefix.end);
  final trimmedLeft = rest.trimLeft();
  if (trimmedLeft.isEmpty) return name;
  final hadSpace = trimmedLeft.length != rest.length;
  if (_trackSeparators.contains(trimmedLeft.codeUnitAt(0))) {
    var index = 1;
    while (index < trimmedLeft.length) {
      final codeUnit = trimmedLeft.codeUnitAt(index);
      if (_isWhitespace(codeUnit) || _trackSeparators.contains(codeUnit)) {
        index++;
      } else {
        break;
      }
    }
    if (index < trimmedLeft.length) {
      return trimmedLeft.substring(index).trim();
    }
  } else if (hadSpace) {
    return trimmedLeft.trim();
  }
  return name;
}

bool _looksLikeInternalAsciiHyphen(
  String name,
  int pos,
  String left,
  String right,
) {
  if (name.codeUnitAt(pos) != 0x2D) return false;
  if (pos == 0 || pos + 1 >= name.length) return false;
  final prev = name.codeUnitAt(pos - 1);
  final next = name.codeUnitAt(pos + 1);
  if (!_isAsciiAlnum(prev) || !_isAsciiAlnum(next)) return false;
  if (left.length == 1 && _isAsciiAlpha(left.codeUnitAt(0))) return true;
  var end = 0;
  while (end < right.length) {
    final codeUnit = right.codeUnitAt(end);
    if (_isWhitespace(codeUnit) || _dashSeparators.contains(codeUnit)) {
      break;
    }
    end++;
  }
  return end == 1 && _isAsciiAlpha(right.codeUnitAt(0));
}

({String title, String artist}) parseMusicFileNameInfo(String filePath) {
  final base = p.basenameWithoutExtension(filePath).trim();
  if (base.isEmpty) return (title: 'Unknown', artist: 'Unknown');
  var name = _stripTrackPrefix(base).trim();
  if (name.isEmpty) name = base;
  for (var index = 1; index < name.length - 1; index++) {
    if (!_dashSeparators.contains(name.codeUnitAt(index))) continue;
    final left = name.substring(0, index).trim();
    final right = name.substring(index + 1).trim();
    if (left.isEmpty || right.isEmpty) continue;
    if (_looksLikeInternalAsciiHyphen(name, index, left, right)) continue;
    return (title: right, artist: left);
  }
  return (title: name, artist: 'Unknown');
}

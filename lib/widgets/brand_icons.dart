import 'package:flutter/material.dart';

/// Renders a simple-icons brand glyph ([pathData], 24×24 viewBox)
/// filled with [color], or the Instagram gradient when [gradient].
class BrandGlyph extends StatelessWidget {
  const BrandGlyph({
    super.key,
    required this.pathData,
    required this.color,
    this.gradient = false,
    this.size = 20,
  });

  final String pathData;
  final Color color;
  final bool gradient;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: BrandGlyphPainter(pathData, color, gradient)),
    );
  }
}

class BrandGlyphPainter extends CustomPainter {
  const BrandGlyphPainter(this.pathData, this.color, this.gradient);

  final String pathData;
  final Color color;
  final bool gradient;

  @override
  void paint(Canvas canvas, Size size) {
    final path = parseBrandGlyphPath(pathData);
    final paint = Paint()..style = PaintingStyle.fill;
    if (gradient) {
      paint.shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFFFEDA75),
          Color(0xFFFA7E1E),
          Color(0xFFD62976),
          Color(0xFF962FBF),
          Color(0xFF4F5BD5),
        ],
      ).createShader(const Rect.fromLTWH(0, 0, 24, 24));
    } else {
      paint.color = color;
    }
    canvas.save();
    canvas.scale(size.width / 24);
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant BrandGlyphPainter old) =>
      old.pathData != pathData ||
      old.color != color ||
      old.gradient != gradient;
}

/// Parsed brand paths, cached (three glyphs repaint on theme/hover
/// changes; parsing SVG path data per frame would be wasteful).
final Map<String, Path> _brandPathCache = {};

Path parseBrandGlyphPath(String data) =>
    _brandPathCache.putIfAbsent(data, () => _SvgPathParser(data).parse());

/// Minimal SVG path-data parser for the simple-icons glyphs below:
/// M/L/H/V/C/S/Q/T/A/Z absolute + relative, implicit parameter
/// repetition, glued separators, and single-digit arc flags.
class _SvgPathParser {
  _SvgPathParser(this.data);

  final String data;
  int _i = 0;
  double _x = 0;
  double _y = 0;
  double _sx = 0;
  double _sy = 0;
  double? _pcx;
  double? _pcy;
  double? _pqx;
  double? _pqy;

  bool get _eof => _i >= data.length;

  void _skip() {
    while (!_eof && ' ,\t\n\r'.contains(data[_i])) {
      _i++;
    }
  }

  bool _isDigitAt(int idx) {
    if (idx < 0 || idx >= data.length) return false;
    final u = data.codeUnitAt(idx);
    return u >= 0x30 && u <= 0x39;
  }

  bool _isDigit() => !_eof && _isDigitAt(_i);

  bool _isLetterAt(int idx) {
    if (idx < 0 || idx >= data.length) return false;
    final u = data.codeUnitAt(idx);
    return (u >= 0x41 && u <= 0x5A) || (u >= 0x61 && u <= 0x7A);
  }

  bool _hasNumber() {
    _skip();
    if (_eof) return false;
    final c = data[_i];
    return _isDigit() || c == '.' || c == '-' || c == '+';
  }

  double _num() {
    _skip();
    final start = _i;
    if (!_eof && (data[_i] == '-' || data[_i] == '+')) _i++;
    var seenDot = false;
    while (!_eof) {
      final c = data[_i];
      if (_isDigit()) {
        _i++;
      } else if (c == '.' && !seenDot) {
        seenDot = true;
        _i++;
      } else {
        break;
      }
    }
    if (!_eof && (data[_i] == 'e' || data[_i] == 'E')) {
      var j = _i + 1;
      if (j < data.length && (data[j] == '-' || data[j] == '+')) j++;
      if (_isDigitAt(j)) {
        _i = j;
        while (_isDigit()) {
          _i++;
        }
      }
    }
    final s = data.substring(start, _i);
    if (s.isEmpty ||
        s == '-' ||
        s == '+' ||
        s == '.' ||
        s == '-.' ||
        s == '+.') {
      return 0;
    }
    return double.parse(s);
  }

  bool _flag() {
    _skip();
    if (_eof) return false;
    final value = data[_i] == '1';
    _i++;
    return value;
  }

  Path parse() {
    final path = Path();
    String? cmd;
    while (true) {
      _skip();
      if (_eof) break;
      final isCmd = _isLetterAt(_i);
      if (isCmd) {
        cmd = data[_i];
        _i++;
      } else if (cmd == null) {
        break;
      }
      final c = cmd;
      final upper = c.toUpperCase();
      final rel = c == c.toLowerCase();
      if (upper == 'Z') {
        path.close();
        _x = _sx;
        _y = _sy;
        _pcx = _pcy = _pqx = _pqy = null;
        cmd = null;
        continue;
      }
      var first = true;
      while (_hasNumber()) {
        switch (upper) {
          case 'M':
            final x = _num();
            final y = _num();
            final ax = rel ? _x + x : x;
            final ay = rel ? _y + y : y;
            if (first) {
              path.moveTo(ax, ay);
              _sx = ax;
              _sy = ay;
            } else {
              path.lineTo(ax, ay);
            }
            _x = ax;
            _y = ay;
            break;
          case 'L':
            final x = _num();
            final y = _num();
            final ax = rel ? _x + x : x;
            final ay = rel ? _y + y : y;
            path.lineTo(ax, ay);
            _x = ax;
            _y = ay;
            break;
          case 'H':
            final x = _num();
            final ax = rel ? _x + x : x;
            path.lineTo(ax, _y);
            _x = ax;
            break;
          case 'V':
            final y = _num();
            final ay = rel ? _y + y : y;
            path.lineTo(_x, ay);
            _y = ay;
            break;
          case 'C':
            final x1 = _num();
            final y1 = _num();
            final x2 = _num();
            final y2 = _num();
            final x = _num();
            final y = _num();
            final ax1 = rel ? _x + x1 : x1;
            final ay1 = rel ? _y + y1 : y1;
            final ax2 = rel ? _x + x2 : x2;
            final ay2 = rel ? _y + y2 : y2;
            final ax = rel ? _x + x : x;
            final ay = rel ? _y + y : y;
            path.cubicTo(ax1, ay1, ax2, ay2, ax, ay);
            _pcx = ax2;
            _pcy = ay2;
            _pqx = _pqy = null;
            _x = ax;
            _y = ay;
            break;
          case 'S':
            final x2 = _num();
            final y2 = _num();
            final x = _num();
            final y = _num();
            final ax2 = rel ? _x + x2 : x2;
            final ay2 = rel ? _y + y2 : y2;
            final ax = rel ? _x + x : x;
            final ay = rel ? _y + y : y;
            final pcx = _pcx;
            final pcy = _pcy;
            final ax1 = pcx != null ? 2 * _x - pcx : _x;
            final ay1 = pcy != null ? 2 * _y - pcy : _y;
            path.cubicTo(ax1, ay1, ax2, ay2, ax, ay);
            _pcx = ax2;
            _pcy = ay2;
            _pqx = _pqy = null;
            _x = ax;
            _y = ay;
            break;
          case 'Q':
            final x1 = _num();
            final y1 = _num();
            final x = _num();
            final y = _num();
            final ax1 = rel ? _x + x1 : x1;
            final ay1 = rel ? _y + y1 : y1;
            final ax = rel ? _x + x : x;
            final ay = rel ? _y + y : y;
            path.quadraticBezierTo(ax1, ay1, ax, ay);
            _pqx = ax1;
            _pqy = ay1;
            _pcx = _pcy = null;
            _x = ax;
            _y = ay;
            break;
          case 'T':
            final x = _num();
            final y = _num();
            final ax = rel ? _x + x : x;
            final ay = rel ? _y + y : y;
            final pqx = _pqx;
            final pqy = _pqy;
            final ax1 = pqx != null ? 2 * _x - pqx : _x;
            final ay1 = pqy != null ? 2 * _y - pqy : _y;
            path.quadraticBezierTo(ax1, ay1, ax, ay);
            _pqx = ax1;
            _pqy = ay1;
            _pcx = _pcy = null;
            _x = ax;
            _y = ay;
            break;
          case 'A':
            final rx = _num();
            final ry = _num();
            final rot = _num();
            final large = _flag();
            final sweep = _flag();
            final x = _num();
            final y = _num();
            final ax = rel ? _x + x : x;
            final ay = rel ? _y + y : y;
            path.arcToPoint(
              Offset(ax, ay),
              radius: Radius.elliptical(rx.abs(), ry.abs()),
              rotation: rot,
              largeArc: large,
              clockwise: sweep,
            );
            _x = ax;
            _y = ay;
            _pcx = _pcy = _pqx = _pqy = null;
            break;
          default:
            _i = data.length;
            break;
        }
        if (upper != 'C' && upper != 'S') _pcx = _pcy = null;
        if (upper != 'Q' && upper != 'T') _pqx = _pqy = null;
        first = false;
      }
      if (upper == 'M') {
        // Subsequent implicit coordinate pairs are linetos.
        cmd = rel ? 'l' : 'L';
      }
    }
    return path;
  }
}

// Brand glyph path data (simple-icons, CC0, 24x24 viewBox).
const kGithubPathData =
    r'M12 .297c-6.63 0-12 5.373-12 12 0 5.303 3.438 9.8 8.205 11.385.6.113.82-.258.82-.577 0-.285-.01-1.04-.015-2.04-3.338.724-4.042-1.61-4.042-1.61C4.422 18.07 3.633 17.7 3.633 17.7c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.07 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.76-1.605-2.665-.3-5.466-1.332-5.466-5.93 0-1.31.465-2.38 1.235-3.22-.135-.303-.54-1.523.105-3.176 0 0 1.005-.322 3.3 1.23.96-.267 1.98-.399 3-.405 1.02.006 2.04.138 3 .405 2.28-1.552 3.285-1.23 3.285-1.23.645 1.653.24 2.873.12 3.176.765.84 1.23 1.91 1.23 3.22 0 4.61-2.805 5.625-5.475 5.92.42.36.81 1.096.81 2.22 0 1.606-.015 2.896-.015 3.286 0 .315.21.69.825.57C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12';

const kTelegramPathData =
    r'M11.944 0A12 12 0 0 0 0 12a12 12 0 0 0 12 12 12 12 0 0 0 12-12A12 12 0 0 0 12 0a12 12 0 0 0-.056 0zm4.962 7.224c.1-.002.321.023.465.14a.506.506 0 0 1 .171.325c.016.093.036.306.02.472-.18 1.898-.962 6.502-1.36 8.627-.168.9-.499 1.201-.82 1.23-.696.065-1.225-.46-1.9-.902-1.056-.693-1.653-1.124-2.678-1.8-1.185-.78-.417-1.21.258-1.91.177-.184 3.247-2.977 3.307-3.23.007-.032.014-.15-.056-.212s-.174-.041-.249-.024c-.106.024-1.793 1.14-5.061 3.345-.48.33-.913.49-1.302.48-.428-.008-1.252-.241-1.865-.44-.752-.245-1.349-.374-1.297-.789.027-.216.325-.437.893-.663 3.498-1.524 5.83-2.529 6.998-3.014 3.332-1.386 4.025-1.627 4.476-1.635z';

const kInstagramPathData =
    r'M7.0301.084c-1.2768.0602-2.1487.264-2.911.5634-.7888.3075-1.4575.72-2.1228 1.3877-.6652.6677-1.075 1.3368-1.3802 2.127-.2954.7638-.4956 1.6365-.552 2.914-.0564 1.2775-.0689 1.6882-.0626 4.947.0062 3.2586.0206 3.6671.0825 4.9473.061 1.2765.264 2.1482.5635 2.9107.308.7889.72 1.4573 1.388 2.1228.6679.6655 1.3365 1.0743 2.1285 1.38.7632.295 1.6361.4961 2.9134.552 1.2773.056 1.6884.069 4.9462.0627 3.2578-.0062 3.668-.0207 4.9478-.0814 1.28-.0607 2.147-.2652 2.9098-.5633.7889-.3086 1.4578-.72 2.1228-1.3881.665-.6682 1.0745-1.3378 1.3795-2.1284.2957-.7632.4966-1.636.552-2.9124.056-1.2809.0692-1.6898.063-4.948-.0063-3.2583-.021-3.6668-.0817-4.9465-.0607-1.2797-.264-2.1487-.5633-2.9117-.3084-.7889-.72-1.4568-1.3876-2.1228C21.2982 1.33 20.628.9208 19.8378.6165 19.074.321 18.2017.1197 16.9244.0645 15.6471.0093 15.236-.005 11.977.0014 8.718.0076 8.31.0215 7.0301.0839m.1402 21.6932c-1.17-.0509-1.8053-.2453-2.2287-.408-.5606-.216-.96-.4771-1.3819-.895-.422-.4178-.6811-.8186-.9-1.378-.1644-.4234-.3624-1.058-.4171-2.228-.0595-1.2645-.072-1.6442-.079-4.848-.007-3.2037.0053-3.583.0607-4.848.05-1.169.2456-1.805.408-2.2282.216-.5613.4762-.96.895-1.3816.4188-.4217.8184-.6814 1.3783-.9003.423-.1651 1.0575-.3614 2.227-.4171 1.2655-.06 1.6447-.072 4.848-.079 3.2033-.007 3.5835.005 4.8495.0608 1.169.0508 1.8053.2445 2.228.408.5608.216.96.4754 1.3816.895.4217.4194.6816.8176.9005 1.3787.1653.4217.3617 1.056.4169 2.2263.0602 1.2655.0739 1.645.0796 4.848.0058 3.203-.0055 3.5834-.061 4.848-.051 1.17-.245 1.8055-.408 2.2294-.216.5604-.4763.96-.8954 1.3814-.419.4215-.8181.6811-1.3783.9-.4224.1649-1.0577.3617-2.2262.4174-1.2656.0595-1.6448.072-4.8493.079-3.2045.007-3.5825-.006-4.848-.0608M16.953 5.5864A1.44 1.44 0 1 0 18.39 4.144a1.44 1.44 0 0 0-1.437 1.4424M5.8385 12.012c.0067 3.4032 2.7706 6.1557 6.173 6.1493 3.4026-.0065 6.157-2.7701 6.1506-6.1733-.0065-3.4032-2.771-6.1565-6.174-6.1498-3.403.0067-6.156 2.771-6.1496 6.1738M8 12.0077a4 4 0 1 1 4.008 3.9921A3.9996 3.9996 0 0 1 8 12.0077';

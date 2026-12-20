import 'dart:math' as math;
import 'dart:typed_data';

/// Metadata extracted from an audio file's embedded tags/headers.
/// All fields are optional; callers fall back to filename/folder parsing.
class AudioMetadataInfo {
  const AudioMetadataInfo({
    this.title,
    this.artist,
    this.album,
    this.trackNo,
    this.year,
    this.duration,
    this.pictureBytes,
  });

  final String? title;
  final String? artist;
  final String? album;
  final int? trackNo;
  final int? year;
  final Duration? duration;
  final Uint8List? pictureBytes;
}

/// Pure-Dart tag/header parser for the formats Phoenix scans.
///
/// Durations are exact where the container carries them (FLAC STREAMINFO,
/// WAV/AIFF fmt chunks, MP4 mvhd, OGG granule positions, MP3 Xing header)
/// and frame-extrapolated for MP3/ADTS streams without a header count.
/// Everything is bounds-checked: malformed files yield partial results
/// instead of throwing.
class AudioMetadataParser {
  const AudioMetadataParser._();

  static const int maxPictureBytes = 512 * 1024;

  /// Parse [head] (start of file), [tail] (end of file) and, when supplied,
  /// the exact [id3Tag] / [mp4Moov] byte ranges located by the scanner.
  static AudioMetadataInfo parse({
    required Uint8List head,
    required Uint8List tail,
    required int fileSize,
    required String extension,
    Uint8List? id3Tag,
    Uint8List? mp4Moov,
  }) {
    // Dispatch on the actual container when the header identifies one:
    // files are routinely misnamed (e.g. MP4/M4A payloads saved as
    // .mp3 — the scanner's package parser sniffed those correctly,
    // but the built-in parser used to hunt for MP3 frames inside MP4
    // data and invent a bogus duration).
    final ext = _sniffedExtension(head) ?? extension.toLowerCase();
    return switch (ext) {
      '.mp3' => _parseMp3(head, tail, fileSize, id3Tag),
      '.flac' => _merge(
        _parseFlac(head),
        _guessDurationFallback(ext, fileSize),
      ),
      '.wav' => _parseWav(head, fileSize),
      '.aiff' || '.aif' => _parseAiff(head, fileSize),
      '.ogg' || '.oga' => _parseOgg(head, tail),
      '.opus' => _parseOgg(head, tail),
      '.m4a' || '.mp4' || '.alac' => _parseMp4(mp4Moov),
      '.aac' => AudioMetadataInfo(
        duration:
            _parseAdts(head, fileSize) ?? _estimateDuration(ext, fileSize),
      ),
      _ => const AudioMetadataInfo(),
    };
  }

  /// Container type from the leading magic bytes of [head], or null
  /// when the header is inconclusive (extension dispatch then applies).
  static String? _sniffedExtension(Uint8List head) {
    bool startsWith(String magic, [int offset = 0]) {
      if (head.length < offset + magic.length) return false;
      for (var i = 0; i < magic.length; i++) {
        if (head[offset + i] != magic.codeUnitAt(i)) return false;
      }
      return true;
    }

    if (startsWith('ftyp', 4)) return '.m4a';
    if (startsWith('fLaC')) return '.flac';
    if (startsWith('OggS')) return '.ogg';
    if (startsWith('RIFF')) return '.wav';
    if (startsWith('FORM')) return '.aiff';
    if (startsWith('ID3')) return '.mp3';
    return null;
  }

  // -------------------------------------------------------------------------
  // MP3: ID3v2 (exact tag bytes) + ID3v1 + Xing/frame duration
  // -------------------------------------------------------------------------

  static AudioMetadataInfo _parseMp3(
    Uint8List head,
    Uint8List tail,
    int fileSize,
    Uint8List? id3Tag,
  ) {
    var info = const AudioMetadataInfo();
    if (id3Tag != null && id3Tag.isNotEmpty) {
      info = _merge(info, _parseId3v2(id3Tag));
    }
    if (tail.length >= 128) {
      info = _merge(info, _parseId3v1(tail.sublist(tail.length - 128)));
    }
    final duration = _mp3Duration(head, fileSize, tail);
    if (duration != null) info = _withDuration(info, duration);
    return info;
  }

  static AudioMetadataInfo _parseId3v2(Uint8List tag) {
    if (tag.length < 10 || !_startsWith(tag, 0, 'ID3')) {
      return const AudioMetadataInfo();
    }
    final major = tag[3];
    // 28-bit syncsafe tag size (excluding the 10-byte header).
    final tagSize =
        ((tag[6] & 0x7f) << 21) |
        ((tag[7] & 0x7f) << 14) |
        ((tag[8] & 0x7f) << 7) |
        (tag[9] & 0x7f);
    var offset = 10;
    final end = math.min(tag.length, 10 + tagSize);

    // Skip extended header when flagged.
    if (tag[5] & 0x40 != 0 && offset + 4 <= end) {
      if (major == 4) {
        final extSize = _syncsafe(tag, offset);
        offset += extSize;
      } else {
        offset += 4 + _u32be(tag, offset);
      }
    }

    String? title, artist, albumArtist, album, yearText;
    int? track;
    Uint8List? picture;

    while (offset < end) {
      if (major == 2) {
        if (offset + 6 > end) break;
        final id = _ascii(tag, offset, offset + 3);
        if (id.trim().isEmpty) break;
        final size = _u24be(tag, offset + 3);
        final bodyStart = offset + 6;
        final bodyEnd = math.min(end, bodyStart + size);
        if (bodyEnd <= bodyStart) break;
        final body = tag.sublist(bodyStart, bodyEnd);
        switch (id) {
          case 'TT2':
            title ??= _id3Text(body);
          case 'TP1':
            artist ??= _id3Text(body);
          case 'TP2':
            albumArtist ??= _id3Text(body);
          case 'TAL':
            album ??= _id3Text(body);
          case 'TRK':
            track ??= _trackNo(_id3Text(body));
          case 'TYE':
            yearText ??= _id3Text(body);
          case 'APIC':
            picture ??= _id3Picture(body);
        }
        offset = bodyEnd;
      } else {
        if (offset + 10 > end) break;
        final id = _ascii(tag, offset, offset + 4);
        if (id.trim().isEmpty) break;
        final size = major == 4
            ? _syncsafe(tag, offset + 4)
            : _u32be(tag, offset + 4);
        final bodyStart = offset + 10;
        final bodyEnd = math.min(end, bodyStart + size);
        if (bodyEnd <= bodyStart) break;
        final body = tag.sublist(bodyStart, bodyEnd);
        switch (id) {
          case 'TIT2':
            title ??= _id3Text(body);
          case 'TPE1':
            artist ??= _id3Text(body);
          case 'TPE2':
            albumArtist ??= _id3Text(body);
          case 'TALB':
            album ??= _id3Text(body);
          case 'TRCK':
            track ??= _trackNo(_id3Text(body));
          case 'TYER':
          case 'TDRC':
            yearText ??= _id3Text(body);
          case 'APIC':
            picture ??= _id3Picture(body);
        }
        offset = bodyEnd;
      }
    }

    return AudioMetadataInfo(
      title: _clean(title),
      artist: _clean(artist) ?? _clean(albumArtist),
      album: _clean(album),
      trackNo: track,
      year: _year(yearText),
      pictureBytes: picture,
    );
  }

  static AudioMetadataInfo _parseId3v1(Uint8List tail128) {
    if (tail128.length < 128 || !_startsWith(tail128, 0, 'TAG')) {
      return const AudioMetadataInfo();
    }
    String? field(int start, int len) =>
        _clean(_ascii(tail128, start, start + len));
    int? track;
    if (tail128[125] == 0 && tail128[126] != 0) {
      track = tail128[126];
    }
    return AudioMetadataInfo(
      title: field(3, 30),
      artist: field(33, 30),
      album: field(63, 30),
      trackNo: track,
      year: _year(field(93, 4)),
    );
  }

  static String? _id3Text(Uint8List body) {
    if (body.isEmpty) return null;
    final encoding = body[0];
    final bytes = body.sublist(1);
    switch (encoding) {
      case 1: // UTF-16 with BOM
        return _decodeUtf16(bytes);
      case 2: // UTF-16BE
        return _decodeUtf16(bytes, forceBigEndian: true);
      case 3: // UTF-8
        return _utf8(bytes);
      default: // ISO-8859-1
        return _latin1Bytes(bytes);
    }
  }

  static Uint8List? _id3Picture(Uint8List body) {
    if (body.length < 4) return null;
    final encoding = body[0];
    var offset = 1;
    // MIME type: null-terminated in the frame encoding.
    if (encoding == 1 || encoding == 2) {
      offset = _skipUtf16Z(body, offset);
    } else {
      final zero = body.indexOf(0, offset);
      if (zero < 0) return null;
      offset = zero + 1;
    }
    if (offset >= body.length) return null;
    offset++; // picture type
    if (encoding == 1 || encoding == 2) {
      offset = _skipUtf16Z(body, offset);
    } else {
      final zero = body.indexOf(0, offset);
      if (zero < 0) return null;
      offset = zero + 1;
    }
    if (offset >= body.length) return null;
    final data = body.sublist(offset);
    // Enforce the same retained-size cap as the other artwork paths;
    // previously an ID3 picture could be kept at tag size (up to 1 MiB).
    if (data.length > maxPictureBytes) return null;
    return _plausiblePicture(data) ? data : null;
  }

  static int _skipUtf16Z(Uint8List bytes, int start) {
    var i = start;
    while (i + 1 < bytes.length) {
      if (bytes[i] == 0 && bytes[i + 1] == 0) return i + 2;
      i += 2;
    }
    return bytes.length;
  }

  static Duration? _mp3Duration(Uint8List head, int fileSize, Uint8List tail) {
    var offset = 0;
    var tagBytes = 0;
    if (head.length >= 10 && _startsWith(head, 0, 'ID3')) {
      tagBytes =
          10 +
          (((head[6] & 0x7f) << 21) |
              ((head[7] & 0x7f) << 14) |
              ((head[8] & 0x7f) << 7) |
              (head[9] & 0x7f));
      offset = tagBytes;
    }
    final first = _findMp3Frame(head, offset);
    if (first < 0) return null;
    final header = _mp3FrameHeader(head, first);
    if (header == null) return null;

    // Xing/Info header in the first frame carries an exact frame count.
    final searchEnd = math.min(head.length, first + 512);
    final xingAt = _indexOfAscii(head, first, searchEnd, 'Xing');
    final infoAt = xingAt >= 0
        ? xingAt
        : _indexOfAscii(head, first, searchEnd, 'Info');
    if (infoAt >= 0 && infoAt + 12 <= head.length) {
      final flags = _u32be(head, infoAt + 4);
      if (flags & 0x1 != 0 && infoAt + 12 <= head.length) {
        final frames = _u32be(head, infoAt + 8);
        if (frames > 0) {
          final seconds = frames * header.samplesPerFrame / header.sampleRate;
          return Duration(microseconds: (seconds * 1e6).round());
        }
      }
    }

    // Extrapolate from sampled frames at the head of the stream.
    var frames = 0;
    var sampledBytes = 0;
    var pos = first;
    while (pos + 4 <= head.length) {
      final h = _mp3FrameHeader(head, pos);
      if (h == null || h.frameLength <= 4) break;
      frames++;
      sampledBytes += h.frameLength;
      pos += h.frameLength;
      if (frames > 4096) break;
    }
    if (frames == 0 || sampledBytes == 0) return null;

    var audioBytes = fileSize - tagBytes;
    if (tail.length >= 128 && _startsWith(tail, tail.length - 128, 'TAG')) {
      audioBytes -= 128;
    }
    if (audioBytes <= 0) audioBytes = sampledBytes;

    final sampledSeconds = frames * header.samplesPerFrame / header.sampleRate;
    final seconds = sampledSeconds * (audioBytes / sampledBytes);
    if (!seconds.isFinite || seconds <= 0) return null;
    return Duration(seconds: seconds.round());
  }

  static int _findMp3Frame(Uint8List bytes, int start) {
    final limit = math.min(bytes.length - 1, start + 65536);
    for (var i = start; i < limit; i++) {
      if (bytes[i] == 0xff && (bytes[i + 1] & 0xe0) == 0xe0) {
        if (_mp3FrameHeader(bytes, i) != null) return i;
      }
    }
    return -1;
  }

  static _Mp3Header? _mp3FrameHeader(Uint8List b, int offset) {
    if (offset + 4 > b.length) return null;
    if (b[offset] != 0xff || (b[offset + 1] & 0xe0) != 0xe0) return null;
    final versionBits = (b[offset + 1] >> 3) & 0x3;
    final layerBits = (b[offset + 1] >> 1) & 0x3;
    if (versionBits == 1 || layerBits != 1) return null; // Layer III only
    final bitrateIndex = (b[offset + 2] >> 4) & 0xf;
    final sampleIndex = (b[offset + 2] >> 2) & 0x3;
    final padding = (b[offset + 2] >> 1) & 0x1;
    if (bitrateIndex == 0 || bitrateIndex == 15 || sampleIndex == 3) {
      return null;
    }
    final sampleRate = switch (versionBits) {
      3 => const [44100, 48000, 32000][sampleIndex],
      2 => const [22050, 24000, 16000][sampleIndex],
      _ => const [11025, 12000, 8000][sampleIndex],
    };
    final bitrateKbps = versionBits == 3
        ? const [
            0,
            32,
            40,
            48,
            56,
            64,
            80,
            96,
            112,
            128,
            160,
            192,
            224,
            256,
            320,
          ][bitrateIndex]
        : const [
            0,
            8,
            16,
            24,
            32,
            40,
            48,
            56,
            64,
            80,
            96,
            112,
            128,
            144,
            160,
          ][bitrateIndex];
    final factor = versionBits == 3 ? 144 : 72;
    final frameLength = (factor * bitrateKbps * 1000) ~/ sampleRate + padding;
    return _Mp3Header(
      sampleRate: sampleRate,
      bitrateKbps: bitrateKbps,
      frameLength: frameLength,
      samplesPerFrame: versionBits == 3 ? 1152 : 576,
    );
  }

  // -------------------------------------------------------------------------
  // FLAC: STREAMINFO duration + Vorbis comments + picture block
  // -------------------------------------------------------------------------

  static AudioMetadataInfo _parseFlac(Uint8List b) {
    if (b.length < 8 || !_startsWith(b, 0, 'fLaC')) {
      return const AudioMetadataInfo();
    }
    String? title, artist, album, yearText;
    int? track;
    Duration? duration;
    Uint8List? picture;

    var offset = 4;
    while (offset + 4 <= b.length) {
      final last = b[offset] & 0x80 != 0;
      final type = b[offset] & 0x7f;
      final length = _u24be(b, offset + 1);
      final start = offset + 4;
      final end = math.min(b.length, start + length);
      if (end < start) break;

      if (type == 0 && length >= 18 && end - start >= 18) {
        final sampleRate =
            (b[start + 10] << 12) | (b[start + 11] << 4) | (b[start + 12] >> 4);
        final totalSamples =
            ((b[start + 12] & 0x0f) << 32) |
            (b[start + 13] << 24) |
            (b[start + 14] << 16) |
            (b[start + 15] << 8) |
            b[start + 16];
        if (sampleRate > 0 && totalSamples > 0) {
          duration = Duration(
            microseconds: (totalSamples * 1000000 / sampleRate).round(),
          );
        }
      } else if (type == 4) {
        final comments = _parseVorbisComment(b, start, end, base: 0);
        title ??= comments['TITLE'];
        artist ??= comments['ARTIST'];
        album ??= comments['ALBUM'];
        track ??= _trackNo(comments['TRACKNUMBER']);
        yearText ??= comments['DATE'] ?? comments['YEAR'];
      } else if (type == 6 && picture == null) {
        picture = _parseFlacPicture(b, start, end);
      }

      offset = start + length;
      if (last) break;
    }

    return AudioMetadataInfo(
      title: _clean(title),
      artist: _clean(artist),
      album: _clean(album),
      trackNo: track,
      year: _year(yearText),
      duration: duration,
      pictureBytes: picture,
    );
  }

  static Uint8List? _parseFlacPicture(Uint8List b, int start, int end) {
    var offset = start;
    int readLen() {
      if (offset + 4 > end) return -1;
      final v = _u32be(b, offset);
      offset += 4;
      return v;
    }

    if (readLen() < 0) return null; // picture type
    final mimeLen = readLen();
    if (mimeLen < 0 || offset + mimeLen > end) return null;
    offset += mimeLen;
    final descLen = readLen();
    if (descLen < 0 || offset + descLen > end) return null;
    offset += descLen;
    if (offset + 16 > end) return null;
    offset += 16; // width/height/depth/colors
    final dataLen = readLen();
    if (dataLen <= 0 || dataLen > maxPictureBytes) return null;
    if (offset + dataLen > end) return null;
    final data = b.sublist(offset, offset + dataLen);
    return _plausiblePicture(data) ? data : null;
  }

  /// Parses a Vorbis comment packet/block in [start, end). [base] is the
  /// offset of the vendor-length field within [b] (0 for FLAC blocks,
  /// packet start for OGG where the field follows the packet signature).
  static Map<String, String> _parseVorbisComment(
    Uint8List b,
    int start,
    int end, {
    required int base,
  }) {
    final result = <String, String>{};
    var offset = start + base;
    if (offset + 4 > end) return result;
    final vendorLen = _u32le(b, offset);
    offset += 4 + vendorLen;
    if (offset + 4 > end) return result;
    final count = _u32le(b, offset);
    offset += 4;
    for (var i = 0; i < count; i++) {
      if (offset + 4 > end) break;
      final len = _u32le(b, offset);
      offset += 4;
      if (len <= 0 || offset + len > end) break;
      final raw = _utf8(b.sublist(offset, offset + len));
      offset += len;
      final eq = raw.indexOf('=');
      if (eq > 0) {
        result[raw.substring(0, eq).toUpperCase()] = raw.substring(eq + 1);
      }
    }
    return result;
  }

  // -------------------------------------------------------------------------
  // WAV / AIFF
  // -------------------------------------------------------------------------

  static AudioMetadataInfo _parseWav(Uint8List b, int fileSize) {
    if (b.length < 44 ||
        !_startsWith(b, 0, 'RIFF') ||
        !_startsWith(b, 8, 'WAVE')) {
      return const AudioMetadataInfo();
    }
    int? byteRate;
    Duration? duration;
    final info = <String, String>{};

    var offset = 12;
    while (offset + 8 <= b.length) {
      final id = _ascii(b, offset, offset + 4);
      final size = _u32le(b, offset + 4);
      final start = offset + 8;
      final end = math.min(b.length, start + size);

      if (id == 'fmt ' && end - start >= 12) {
        byteRate = _u32le(b, start + 8);
      } else if (id == 'data') {
        final dataBytes = size == 0xffffffff
            ? math.max(0, fileSize - start)
            : size;
        if (byteRate != null && byteRate > 0) {
          duration = Duration(
            microseconds: (dataBytes * 1000000 / byteRate).round(),
          );
        }
        break;
      } else if (id == 'LIST' &&
          end - start >= 4 &&
          _startsWith(b, start, 'INFO')) {
        var pos = start + 4;
        while (pos + 8 <= end) {
          final subId = _ascii(b, pos, pos + 4);
          final subSize = _u32le(b, pos + 4);
          final valueStart = pos + 8;
          final valueEnd = math.min(end, valueStart + subSize);
          if (valueEnd > valueStart) {
            info[subId] = _cleanText(b.sublist(valueStart, valueEnd));
          }
          pos = valueStart + subSize + (subSize & 1);
        }
      }
      offset = start + size + (size & 1);
    }

    Duration? estimated;
    if (duration == null && byteRate != null && byteRate > 0) {
      // No data chunk in the read window: rough byte-rate estimate.
      estimated = Duration(
        microseconds: (fileSize * 1000000 / byteRate).round(),
      );
    }

    return AudioMetadataInfo(
      title: info['INAM'],
      artist: info['IART'],
      album: info['IPRM'],
      trackNo: _trackNo(info['ITRK']),
      year: _year(info['IYEAR'] ?? info['ICRD']),
      duration: duration ?? estimated,
    );
  }

  static AudioMetadataInfo _parseAiff(Uint8List b, int fileSize) {
    if (b.length < 20 ||
        !_startsWith(b, 0, 'FORM') ||
        !_startsWith(b, 8, 'AIFF')) {
      return const AudioMetadataInfo();
    }
    Duration? duration;
    String? title, artist;

    var offset = 12;
    while (offset + 8 <= b.length) {
      final id = _ascii(b, offset, offset + 4);
      final size = _u32be(b, offset + 4);
      final start = offset + 8;
      final end = math.min(b.length, start + size);

      if (id == 'COMM' && end - start >= 18) {
        final frames = _u32be(b, start + 2);
        final rate = _extendedFloat(b, start + 8);
        if (rate > 0 && frames > 0) {
          duration = Duration(microseconds: (frames * 1000000 / rate).round());
        }
      } else if (id == 'NAME' && end > start + 1) {
        title ??= _cleanText(b.sublist(start + 1, end));
      } else if (id == 'AUTH' && end > start + 1) {
        artist ??= _cleanText(b.sublist(start + 1, end));
      }
      offset = start + size + (size & 1);
    }

    return AudioMetadataInfo(
      title: title,
      artist: artist,
      duration: duration ?? _estimateDuration('.aiff', fileSize),
    );
  }

  static double _extendedFloat(Uint8List b, int offset) {
    if (offset + 10 > b.length) return 0;
    final exponent = (((b[offset] & 0x7f) << 8) | b[offset + 1]);
    final mantissa = _u64be(b, offset + 2);
    if (exponent == 0 || mantissa == 0) return 0;
    return mantissa * math.pow(2, exponent - 16383 - 63).toDouble();
  }

  // -------------------------------------------------------------------------
  // OGG (Vorbis / Opus): comments from head packets, duration from the
  // granule position of the last page in the tail window.
  // -------------------------------------------------------------------------

  static AudioMetadataInfo _parseOgg(Uint8List head, Uint8List tail) {
    String? title, artist, album, yearText;
    int? track;
    int? sampleRate;

    void handlePacket(Uint8List packet) {
      if (packet.length > 7 &&
          packet[0] == 1 &&
          _startsWith(packet, 1, 'vorbis')) {
        if (sampleRate == null && packet.length >= 16) {
          sampleRate = _u32le(packet, 12);
        }
      } else if (packet.length > 11 &&
          packet[0] == 3 &&
          _startsWith(packet, 1, 'vorbis')) {
        final comments = _parseVorbisComment(packet, 0, packet.length, base: 7);
        title ??= comments['TITLE'];
        artist ??= comments['ARTIST'];
        album ??= comments['ALBUM'];
        track ??= _trackNo(comments['TRACKNUMBER']);
        yearText ??= comments['DATE'] ?? comments['YEAR'];
      } else if (_startsWith(packet, 0, 'OpusHead')) {
        sampleRate ??= 48000; // granule positions are always at 48 kHz
      } else if (_startsWith(packet, 0, 'OpusTags')) {
        final comments = _parseVorbisComment(packet, 0, packet.length, base: 8);
        title ??= comments['TITLE'];
        artist ??= comments['ARTIST'];
        album ??= comments['ALBUM'];
        track ??= _trackNo(comments['TRACKNUMBER']);
        yearText ??= comments['DATE'] ?? comments['YEAR'];
      }
    }

    _scanOggPages(head, (packet) => handlePacket(packet), scanPackets: true);

    Duration? duration;
    final rate = sampleRate;
    if (rate != null && rate > 0) {
      final granule = _lastOggGranule(tail);
      if (granule != null && granule > 0) {
        duration = Duration(microseconds: (granule * 1000000 / rate).round());
      }
    }
    return AudioMetadataInfo(
      title: _clean(title),
      artist: _clean(artist),
      album: _clean(album),
      trackNo: track,
      year: _year(yearText),
      duration: duration,
    );
  }

  /// Walks Ogg pages in [b], reassembling packets; calls [onPacket] for each
  /// completed packet when [scanPackets] is true.
  static void _scanOggPages(
    Uint8List b,
    void Function(Uint8List packet)? onPacket, {
    required bool scanPackets,
  }) {
    var offset = 0;
    final packet = BytesBuilder(copy: false);
    while (true) {
      final pageAt = _indexOfOggS(b, offset);
      if (pageAt < 0 || pageAt + 27 > b.length) return;
      final segCount = b[pageAt + 26];
      if (pageAt + 27 + segCount > b.length) return;
      var payloadLen = 0;
      for (var i = 0; i < segCount; i++) {
        payloadLen += b[pageAt + 27 + i];
      }
      final pageEnd = pageAt + 27 + segCount + payloadLen;
      if (pageEnd > b.length) return;

      if (scanPackets && onPacket != null) {
        var pos = pageAt + 27 + segCount;
        for (var i = 0; i < segCount; i++) {
          final segLen = b[pageAt + 27 + i];
          packet.add(Uint8List.sublistView(b, pos, pos + segLen));
          pos += segLen;
          if (segLen < 255) {
            onPacket(packet.takeBytes());
          }
        }
      }
      offset = pageEnd;
    }
  }

  static int? _lastOggGranule(Uint8List tail) {
    int? last;
    var offset = 0;
    while (true) {
      final pageAt = _indexOfOggS(tail, offset);
      if (pageAt < 0 || pageAt + 27 > tail.length) break;
      final segCount = tail[pageAt + 26];
      if (pageAt + 27 + segCount > tail.length) break;
      var payloadLen = 0;
      for (var i = 0; i < segCount; i++) {
        payloadLen += tail[pageAt + 27 + i];
      }
      final pageEnd = pageAt + 27 + segCount + payloadLen;
      if (pageEnd > tail.length) break;
      final granule = _i64le(tail, pageAt + 6);
      if (granule > 0) last = granule;
      offset = pageEnd;
    }
    return last;
  }

  static int _indexOfOggS(Uint8List b, int start) {
    for (var i = start; i + 4 <= b.length; i++) {
      if (b[i] == 0x4f &&
          b[i + 1] == 0x67 &&
          b[i + 2] == 0x67 &&
          b[i + 3] == 0x53) {
        return i;
      }
    }
    return -1;
  }

  // -------------------------------------------------------------------------
  // MP4 / M4A: mvhd duration + udta/meta/ilst tags
  // -------------------------------------------------------------------------

  static AudioMetadataInfo _parseMp4(Uint8List? moov) {
    if (moov == null || moov.isEmpty) return const AudioMetadataInfo();
    Duration? duration;
    String? title, artist, albumArtist, album, yearText;
    int? track;
    Uint8List? picture;

    void visit(
      String type,
      int payloadStart,
      int payloadEnd,
      List<String> path,
    ) {
      final current = [...path, type];
      if (type == 'mvhd' &&
          duration == null &&
          payloadEnd - payloadStart >= 20) {
        final version = moov[payloadStart];
        final int timescale;
        final int units;
        if (version == 1 && payloadEnd - payloadStart >= 32) {
          timescale = _u32be(moov, payloadStart + 20);
          units = _u64be(moov, payloadStart + 24);
        } else if (payloadEnd - payloadStart >= 20) {
          timescale = _u32be(moov, payloadStart + 12);
          units = _u32be(moov, payloadStart + 16);
        } else {
          return;
        }
        if (timescale > 0 && units > 0) {
          duration = Duration(
            microseconds: (units * 1000000 / timescale).round(),
          );
        }
        return;
      }
      if (type == 'data' && payloadEnd - payloadStart > 8) {
        final parent = path.isEmpty ? '' : path.last;
        final valueStart = payloadStart + 8;
        final value = moov.sublist(valueStart, payloadEnd);
        switch (parent) {
          case '©nam':
            title ??= _utf8(value);
          case '©ART':
          case 'aART':
            artist ??= _utf8(value);
            albumArtist ??= _utf8(value);
          case '©alb':
            album ??= _utf8(value);
          case '©day':
            yearText ??= _utf8(value);
          case 'trkn':
            if (value.length >= 4) track ??= _u16be(value, 2);
          case 'covr':
            if (picture == null && value.length <= maxPictureBytes) {
              picture = _plausiblePicture(value) ? value : null;
            }
        }
        return;
      }
      // Recurse ONLY into known container boxes: leaf payloads (sample
      // tables, free-space, …) are arbitrary bytes, and interpreting
      // them as nested boxes recurses thousands of levels deep until
      // stack overflow (observed on real M4A files). ilst entries
      // (©nam, covr, …) are containers by position: their parent is
      // ilst. meta is a FullBox: 4 bytes of version/flags first.
      const containers = {
        'moov',
        'trak',
        'mdia',
        'minf',
        'stbl',
        'udta',
        'meta',
        'ilst',
        'edts',
        'dinf',
      };
      final isContainer =
          containers.contains(type) || (path.isNotEmpty && path.last == 'ilst');
      if (!isContainer || current.length > 12) return;
      final childrenStart = type == 'meta' ? payloadStart + 4 : payloadStart;
      if (childrenStart < payloadEnd) {
        _walkBoxes(moov, childrenStart, payloadEnd, (childType, s, e) {
          visit(childType, s, e, current);
        });
      }
    }

    _walkBoxes(
      moov,
      0,
      moov.length,
      (type, s, e) => visit(type, s, e, const []),
    );

    return AudioMetadataInfo(
      title: _clean(title),
      artist: _clean(artist) ?? _clean(albumArtist),
      album: _clean(album),
      trackNo: track,
      year: _year(yearText),
      duration: duration,
      pictureBytes: picture,
    );
  }

  static void _walkBoxes(
    Uint8List b,
    int start,
    int end,
    void Function(String type, int payloadStart, int payloadEnd) visit,
  ) {
    var offset = start;
    while (offset + 8 <= end) {
      var size = _u32be(b, offset);
      final type = _ascii(b, offset + 4, offset + 8);
      var header = 8;
      if (size == 1) {
        if (offset + 16 > end) break;
        size = _u64be(b, offset + 8);
        header = 16;
      } else if (size == 0) {
        size = end - offset;
      }
      if (size < header) break;
      final payloadStart = offset + header;
      final payloadEnd = math.min(end, offset + size);
      if (payloadEnd < payloadStart) break;
      visit(type, payloadStart, payloadEnd);
      offset += size;
    }
  }

  // -------------------------------------------------------------------------
  // ADTS AAC: extrapolated duration from the frame stream in the head window
  // -------------------------------------------------------------------------

  static Duration? _parseAdts(Uint8List head, int fileSize) {
    const rates = [
      96000,
      88200,
      64000,
      48000,
      44100,
      32000,
      24000,
      22050,
      16000,
      12000,
      11025,
      8000,
      7350,
    ];
    var offset = 0;
    int? sampleRate;
    var frames = 0;
    var sampledBytes = 0;
    while (offset + 7 <= head.length) {
      if (head[offset] != 0xff || (head[offset + 1] & 0xf0) != 0xf0) break;
      final srIndex = (head[offset + 2] >> 2) & 0xf;
      if (srIndex >= rates.length) break;
      sampleRate = rates[srIndex];
      final frameLength =
          (((head[offset + 3] & 0x3) << 11) |
          (head[offset + 4] << 3) |
          (head[offset + 5] >> 5));
      if (frameLength <= 7 || offset + frameLength > head.length) break;
      frames++;
      sampledBytes += frameLength;
      offset += frameLength;
      if (frames > 8192) break;
    }
    if (frames < 4 || sampledBytes == 0 || sampleRate == null) return null;
    final sampledSeconds = frames * 1024 / sampleRate;
    final seconds = sampledSeconds * (fileSize / sampledBytes);
    if (!seconds.isFinite || seconds <= 0) return null;
    return Duration(seconds: seconds.round());
  }

  // -------------------------------------------------------------------------
  // Helpers
  // -------------------------------------------------------------------------

  static AudioMetadataInfo _guessDurationFallback(String ext, int fileSize) =>
      AudioMetadataInfo(duration: _estimateDuration(ext, fileSize));

  static AudioMetadataInfo _withDuration(AudioMetadataInfo info, Duration d) =>
      AudioMetadataInfo(
        title: info.title,
        artist: info.artist,
        album: info.album,
        trackNo: info.trackNo,
        year: info.year,
        duration: d,
        pictureBytes: info.pictureBytes,
      );

  /// First non-null field wins per key (a comes before b).
  static AudioMetadataInfo _merge(AudioMetadataInfo a, AudioMetadataInfo b) =>
      AudioMetadataInfo(
        title: a.title ?? b.title,
        artist: a.artist ?? b.artist,
        album: a.album ?? b.album,
        trackNo: a.trackNo ?? b.trackNo,
        year: a.year ?? b.year,
        duration: a.duration ?? b.duration,
        pictureBytes: a.pictureBytes ?? b.pictureBytes,
      );

  static Duration? _estimateDuration(String ext, int fileSize) {
    final kbps = switch (ext) {
      '.mp3' || '.m4a' || '.aac' || '.alac' => 256,
      '.flac' => 800,
      '.wav' || '.aiff' => 1411,
      '.ogg' => 192,
      '.opus' => 128,
      _ => 256,
    };
    if (fileSize <= 0) return null;
    final seconds = (fileSize * 8 / (kbps * 1000)).round();
    return Duration(seconds: seconds.clamp(1, 7200));
  }

  static bool _startsWith(Uint8List b, int offset, String text) {
    if (offset < 0 || offset + text.length > b.length) return false;
    for (var i = 0; i < text.length; i++) {
      if (b[offset + i] != text.codeUnitAt(i)) return false;
    }
    return true;
  }

  static int _indexOfAscii(Uint8List b, int start, int end, String needle) {
    final codes = needle.codeUnits;
    outer:
    for (var i = start; i + codes.length <= end; i++) {
      for (var j = 0; j < codes.length; j++) {
        if (b[i + j] != codes[j]) continue outer;
      }
      return i;
    }
    return -1;
  }

  static bool _plausiblePicture(Uint8List bytes) {
    if (bytes.length < 8) return false;
    // JPEG FF D8 FF, PNG 89 50 4E 47, GIF 47 49 46, WebP RIFF....WEBP
    if (bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff) return true;
    if (bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4e) return true;
    if (bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46) return true;
    if (_startsWith(bytes, 0, 'RIFF') && _startsWith(bytes, 8, 'WEBP')) {
      return true;
    }
    return false;
  }

  static int _u16be(Uint8List b, int o) => (b[o] << 8) | b[o + 1];
  static int _u24be(Uint8List b, int o) =>
      (b[o] << 16) | (b[o + 1] << 8) | b[o + 2];
  static int _u32be(Uint8List b, int o) =>
      (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
  static int _u32le(Uint8List b, int o) =>
      b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);
  static int _u64be(Uint8List b, int o) {
    var v = 0;
    for (var i = 0; i < 8; i++) {
      v = (v << 8) | b[o + i];
    }
    return v;
  }

  static int _i64le(Uint8List b, int o) {
    var v = 0;
    for (var i = 7; i >= 0; i--) {
      v = (v << 8) | b[o + i];
    }
    return v;
  }

  static int _syncsafe(Uint8List b, int o) =>
      ((b[o] & 0x7f) << 21) |
      ((b[o + 1] & 0x7f) << 14) |
      ((b[o + 2] & 0x7f) << 7) |
      (b[o + 3] & 0x7f);

  static String _ascii(Uint8List b, int start, int end) =>
      String.fromCharCodes(b.sublist(start, end));

  static String _utf8(Uint8List bytes) {
    try {
      return _decodeUtf8Strict(bytes);
    } catch (_) {
      return _latin1Bytes(bytes);
    }
  }

  static String _latin1Bytes(Uint8List bytes) => String.fromCharCodes(bytes);

  static String _cleanText(Uint8List bytes) {
    // Try UTF-8 first, fall back to Latin-1 for legacy tags.
    String decoded;
    try {
      decoded = _decodeUtf8Strict(bytes);
    } catch (_) {
      decoded = _latin1Bytes(bytes);
    }
    return _clean(decoded) ?? '';
  }

  static String _decodeUtf8Strict(Uint8List bytes) {
    // dart:convert is avoided to keep this parser dependency-free; validate
    // leading bytes of each sequence, then map code units 1:1 is wrong for
    // multi-byte, so decode manually.
    final sb = StringBuffer();
    var i = 0;
    while (i < bytes.length) {
      final b0 = bytes[i];
      if (b0 < 0x80) {
        sb.writeCharCode(b0);
        i++;
      } else if ((b0 & 0xe0) == 0xc0 && i + 1 < bytes.length) {
        final cp = ((b0 & 0x1f) << 6) | (bytes[i + 1] & 0x3f);
        sb.writeCharCode(cp);
        i += 2;
      } else if ((b0 & 0xf0) == 0xe0 && i + 2 < bytes.length) {
        final cp =
            ((b0 & 0x0f) << 12) |
            ((bytes[i + 1] & 0x3f) << 6) |
            (bytes[i + 2] & 0x3f);
        sb.writeCharCode(cp);
        i += 3;
      } else if ((b0 & 0xf8) == 0xf0 && i + 3 < bytes.length) {
        final cp =
            ((b0 & 0x07) << 18) |
            ((bytes[i + 1] & 0x3f) << 12) |
            ((bytes[i + 2] & 0x3f) << 6) |
            (bytes[i + 3] & 0x3f);
        if (cp > 0xffff) {
          final v = cp - 0x10000;
          sb.writeCharCode(0xd800 + (v >> 10));
          sb.writeCharCode(0xdc00 + (v & 0x3ff));
        } else {
          sb.writeCharCode(cp);
        }
        i += 4;
      } else {
        throw FormatException('Invalid UTF-8 at $i');
      }
    }
    return sb.toString();
  }

  static String _decodeUtf16(Uint8List bytes, {bool forceBigEndian = false}) {
    if (bytes.length < 2) return '';
    var bigEndian = forceBigEndian;
    var start = 0;
    if (!forceBigEndian && bytes.length >= 2) {
      if (bytes[0] == 0xfe && bytes[1] == 0xff) {
        bigEndian = true;
        start = 2;
      } else if (bytes[0] == 0xff && bytes[1] == 0xfe) {
        bigEndian = false;
        start = 2;
      }
    }
    final sb = StringBuffer();
    for (var i = start; i + 1 < bytes.length; i += 2) {
      final unit = bigEndian
          ? (bytes[i] << 8) | bytes[i + 1]
          : bytes[i] | (bytes[i + 1] << 8);
      if (unit == 0) break;
      sb.writeCharCode(unit);
    }
    return sb.toString();
  }

  static String? _clean(String? value) {
    if (value == null) return null;
    final cleaned = value.replaceAll('\x00', ' ').trim();
    return cleaned.isEmpty ? null : cleaned;
  }

  static int? _trackNo(String? value) {
    final cleaned = _clean(value);
    if (cleaned == null) return null;
    final head = cleaned.split('/').first.trim();
    return int.tryParse(head);
  }

  static int? _year(String? value) {
    final cleaned = _clean(value);
    if (cleaned == null || cleaned.length < 4) return null;
    return int.tryParse(cleaned.substring(0, 4));
  }
}

class _Mp3Header {
  const _Mp3Header({
    required this.sampleRate,
    required this.bitrateKbps,
    required this.frameLength,
    this.samplesPerFrame = 1152,
  });

  final int sampleRate;
  final int bitrateKbps;
  final int frameLength;
  final int samplesPerFrame;
}

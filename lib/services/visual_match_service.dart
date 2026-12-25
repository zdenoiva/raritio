import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

class VisualMatch {
  const VisualMatch({required this.cardId, required this.similarity});

  final String cardId;
  final double similarity;
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}

/// Visual fallback for card scanning: matches the photo against an index of
/// the TCGdex catalogue (DINOv2-small embeddings, int8 quantized) when OCR
/// cannot read the name or the collector number.
///
/// The model (~24 MB) and the index (~9 MB) are downloaded once into the app
/// support folder and reused until the manifest version changes.
class VisualMatchService {
  static const String manifestUrl =
      'https://zdenoiva.github.io/raritio/visual/manifest.json';
  static const int _size = 224;
  static const int _dim = 384;
  static const double _meanR = 0.485;
  static const double _meanG = 0.456;
  static const double _meanB = 0.406;
  static const double _stdR = 0.229;
  static const double _stdG = 0.224;
  static const double _stdB = 0.225;

  Future<void>? _preparing;
  bool _ready = false;
  bool get isReady => _ready && _session != null && _count > 0;

  OrtSession? _session;
  String _inputName = 'pixel_values';
  String _outputName = 'last_hidden_state';

  List<String> _ids = const [];
  Int8List _vectors = Int8List(0);
  Float32List _scales = Float32List(0);
  int _count = 0;

  Future<void> ensureReady() {
    if (_ready) return Future.value();
    return _preparing ??= _prepare();
  }

  Future<void> _prepare() async {
    try {
      final dir = await _visualDir();
      final remote = await _fetchManifest();
      final localManifestFile = File('${dir.path}/manifest.json');
      Map<String, dynamic>? manifest = remote;
      if (manifest == null && await localManifestFile.exists()) {
        try {
          final decoded = jsonDecode(await localManifestFile.readAsString());
          if (decoded is Map) {
            manifest = Map<String, dynamic>.from(decoded);
          }
        } catch (_) {}
      }
      if (manifest == null) return;
      final modelInfo = manifest['modelFile'] is Map
          ? Map<String, dynamic>.from(manifest['modelFile'] as Map)
          : null;
      final indexInfo = manifest['index'] is Map
          ? Map<String, dynamic>.from(manifest['index'] as Map)
          : null;
      if (modelInfo == null || indexInfo == null) return;

      final modelFile = File('${dir.path}/dinov2-small.onnx');
      final indexFile = File('${dir.path}/index.bin');
      if (!await _fileOk(modelFile, modelInfo)) {
        final ok = await _download(
          modelInfo['url']?.toString() ?? '',
          modelFile,
          modelInfo,
        );
        if (!ok) return;
      }
      if (!await _fileOk(indexFile, indexInfo)) {
        final ok = await _download(
          indexInfo['url']?.toString() ?? '',
          indexFile,
          indexInfo,
        );
        if (!ok) return;
      }
      if (remote != null) {
        try {
          await localManifestFile.writeAsString(jsonEncode(remote));
        } catch (_) {}
      }
      await _loadIndex(indexFile);
      await _openSession(modelFile);
      _ready = true;
    } catch (e) {
      print('Visual matching not available: $e');
    } finally {
      _preparing = null;
    }
  }

  Future<Directory> _visualDir() async {
    Directory base;
    try {
      base = await getApplicationSupportDirectory();
    } catch (_) {
      base = await getApplicationDocumentsDirectory();
    }
    final dir = Directory('${base.path}/visual');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<Map<String, dynamic>?> _fetchManifest() async {
    try {
      final response = await http
          .get(
            Uri.parse(
              '$manifestUrl?t=${DateTime.now().millisecondsSinceEpoch}',
            ),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return null;
      final manifest = Map<String, dynamic>.from(decoded);
      if (manifest['format'] != 'raritio-visual-index') return null;
      if (int.tryParse(manifest['version']?.toString() ?? '') != 1) {
        return null;
      }
      return manifest;
    } catch (_) {
      return null;
    }
  }

  Future<bool> _fileOk(File file, Map<String, dynamic> info) async {
    try {
      if (!await file.exists()) return false;
      final size = int.tryParse(info['size']?.toString() ?? '');
      if (size != null && size > 0 && await file.length() != size) {
        return false;
      }
      final sha = (info['sha256'] ?? '').toString().toLowerCase();
      if (sha.isEmpty) return true;
      final digest = await sha256.bind(file.openRead()).first;
      return digest.toString().toLowerCase() == sha;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _download(
    String url,
    File target,
    Map<String, dynamic> info,
  ) async {
    if (url.isEmpty) return false;
    final tmp = File('${target.path}.part');
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(url));
      final response = await client.send(request);
      if (response.statusCode != 200) return false;
      final sink = tmp.openWrite();
      final digestSink = _DigestSink();
      final digestInput = sha256.startChunkedConversion(digestSink);
      try {
        await for (final chunk in response.stream.timeout(
          const Duration(seconds: 90),
        )) {
          sink.add(chunk);
          digestInput.add(chunk);
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
      digestInput.close();
      final expected = (info['sha256'] ?? '').toString().toLowerCase();
      if (expected.isNotEmpty &&
          digestSink.value?.toString().toLowerCase() != expected) {
        await _deleteQuietly(tmp);
        return false;
      }
      if (await target.exists()) await target.delete();
      await tmp.rename(target.path);
      return true;
    } catch (e) {
      print('Visual asset download failed: $e');
      await _deleteQuietly(tmp);
      return false;
    } finally {
      client.close();
    }
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  Future<void> _loadIndex(File file) async {
    final bytes = await file.readAsBytes();
    if (bytes.length < 16) throw const FormatException('Index je príliš malý.');
    if (String.fromCharCodes(bytes.sublist(0, 4)) != 'RVIX') {
      throw const FormatException('Neplatný index.');
    }
    final data = ByteData.sublistView(bytes);
    final version = data.getUint32(4, Endian.little);
    final dim = data.getUint32(8, Endian.little);
    final count = data.getUint32(12, Endian.little);
    if (version != 1 || dim != _dim) {
      throw const FormatException('Nepodporovaný formát indexu.');
    }
    final ids = <String>[];
    final vectors = Int8List(count * dim);
    final scales = Float32List(count);
    var pos = 16;
    for (var i = 0; i < count; i++) {
      final idLen = data.getUint16(pos, Endian.little);
      pos += 2;
      ids.add(utf8.decode(bytes.sublist(pos, pos + idLen)));
      pos += idLen;
      final view = Int8List.view(bytes.buffer, bytes.offsetInBytes + pos, dim);
      vectors.setRange(i * dim, (i + 1) * dim, view);
      pos += dim;
      scales[i] = data.getFloat32(pos, Endian.little);
      pos += 4;
    }
    _ids = ids;
    _vectors = vectors;
    _scales = scales;
    _count = count;
  }

  Future<void> _openSession(File model) async {
    final ort = OnnxRuntime();
    final options = OrtSessionOptions(
      intraOpNumThreads: 4,
      interOpNumThreads: 1,
      providers: const [OrtProvider.CPU],
    );
    final session = await ort.createSession(model.path, options: options);
    _session = session;
    if (session.inputNames.isNotEmpty) {
      _inputName = session.inputNames.first;
    }
    if (session.outputNames.isNotEmpty) {
      _outputName = session.outputNames.first;
    }
  }

  /// The scan frame covers roughly half of the photo width, depending on the
  /// preview/photo aspect ratio. A few inner crops of the (already 95 % wide)
  /// photo crop are tried and the best matching one per card is kept.
  static const List<double> _photoScales = [0.52, 0.66, 0.80];
  static const double _cardAspect = 2.5 / 3.5;
  static const double _frameCenterY = 0.46;

  /// Returns the closest catalogue cards for a card image, best first.
  /// [fullCard] means the image is already cropped to just the card (live
  /// scanner), so it is fed to DINOv2 as-is instead of inner frame crops.
  Future<List<VisualMatch>> matchFile(
    String path, {
    int limit = 6,
    bool fullCard = false,
  }) async {
    if (!isReady) return const [];
    try {
      // Decode once and build the normalized model inputs off the UI thread.
      final prepared = await Isolate.run(
        () => _prepareQueriesTask(<String, dynamic>{
          'path': path,
          'fullCard': fullCard,
        }),
      );
      if (prepared == null || prepared.isEmpty) return const [];

      final bestById = <String, double>{};
      for (final input in prepared) {
        final query = await _embedInput(input);
        if (query == null) continue;
        // Dot products over the whole catalogue run in a background isolate.
        final raw = await Isolate.run(
          () => _searchTask(
            query,
            _vectors,
            _scales,
            _ids,
            _count,
            limit + 2,
          ),
        );
        for (final item in raw) {
          final cardId = item['cardId'] as String;
          final similarity = item['similarity'] as double;
          final previous = bestById[cardId];
          if (previous == null || similarity > previous) {
            bestById[cardId] = similarity;
          }
        }
      }
      final list = bestById.entries
          .map(
            (entry) =>
                VisualMatch(cardId: entry.key, similarity: entry.value),
          )
          .toList()
        ..sort((a, b) => b.similarity.compareTo(a.similarity));
      return list.take(limit).toList();
    } catch (e) {
      print('Visual match failed: $e');
      return const [];
    }
  }

  Future<Float32List?> _embedInput(Float32List input) async {
    final tensor = await OrtValue.fromList(input, [1, 3, _size, _size]);
    final Map<String, OrtValue> outputs;
    try {
      outputs = await _session!.run({_inputName: tensor});
    } finally {
      await tensor.dispose();
    }
    if (outputs.isEmpty) return null;
    final out = outputs[_outputName] ?? outputs.values.first;
    final flat = await out.asFlattenedList();
    for (final value in outputs.values) {
      await value.dispose();
    }
    if (flat.length < _dim) return null;
    final query = Float32List(_dim);
    var norm = 0.0;
    for (var d = 0; d < _dim; d++) {
      final v = (flat[d] as num).toDouble();
      query[d] = v;
      norm += v * v;
    }
    norm = norm <= 0 ? 1 : math.sqrt(norm);
    for (var d = 0; d < _dim; d++) {
      query[d] /= norm;
    }
    return query;
  }

  Future<void> dispose() async {
    final session = _session;
    _session = null;
    _ready = false;
    if (session != null) {
      try {
        await session.close();
      } catch (_) {}
    }
  }
}

/// Builds normalized DINOv2 inputs (NCHW, ImageNet mean/std) from a card
/// photo. A few inner card crops cover different camera aspect ratios.
List<Float32List>? _prepareQueriesTask(Map<String, dynamic> args) {
  try {
    const meanR = VisualMatchService._meanR;
    const meanG = VisualMatchService._meanG;
    const meanB = VisualMatchService._meanB;
    const stdR = VisualMatchService._stdR;
    const stdG = VisualMatchService._stdG;
    const stdB = VisualMatchService._stdB;
    const size = VisualMatchService._size;
    final path = args['path'] as String;
    final fullCard = args['fullCard'] == true;
    final bytes = File(path).readAsBytesSync();
    final photo = img.decodeImage(bytes);
    if (photo == null) return null;

    final scales = fullCard
        ? const <double>[1.0]
        : VisualMatchService._photoScales;
    final centerY = fullCard ? 0.5 : VisualMatchService._frameCenterY;
    final plane = size * size;
    final result = <Float32List>[];
    for (final scale in scales) {
      final crop = _frameCrop(photo, scale, centerY);
      if (crop == null) continue;
      final resized = img.copyResize(
        crop,
        width: size,
        height: size,
        interpolation: img.Interpolation.cubic,
      );
      final rgb = resized.getBytes(order: img.ChannelOrder.rgb);
      final input = Float32List(3 * plane);
      for (var i = 0; i < plane; i++) {
        final r = rgb[i * 3] / 255.0;
        final g = rgb[i * 3 + 1] / 255.0;
        final b = rgb[i * 3 + 2] / 255.0;
        input[i] = (r - meanR) / stdR;
        input[plane + i] = (g - meanG) / stdG;
        input[2 * plane + i] = (b - meanB) / stdB;
      }
      result.add(input);
    }
    return result;
  } catch (_) {
    return null;
  }
}

img.Image? _frameCrop(img.Image source, double widthFraction, double centerYFraction) {
  const cardAspect = VisualMatchService._cardAspect;
  var cropWidth = (source.width * widthFraction).round();
  var cropHeight = (cropWidth / cardAspect).round();
  if (cropHeight > source.height) {
    cropHeight = source.height;
    cropWidth = (cropHeight * cardAspect).round();
  }
  if (cropWidth < 8 || cropHeight < 8) return null;
  final x = ((source.width - cropWidth) / 2).clamp(0, source.width - cropWidth).toInt();
  final centerY = (source.height * centerYFraction).round();
  final y = (centerY - cropHeight ~/ 2).clamp(0, source.height - cropHeight).toInt();
  return img.copyCrop(
    source,
    x: x,
    y: y,
    width: cropWidth,
    height: cropHeight,
  );
}

List<Map<String, dynamic>> _searchTask(
  Float32List query,
  Int8List vectors,
  Float32List scales,
  List<String> ids,
  int count,
  int limit,
) {
  const dim = VisualMatchService._dim;
  final bestIdx = <int>[];
  final bestSim = <double>[];
  for (var i = 0; i < count; i++) {
    final offset = i * dim;
    var dot = 0.0;
    for (var d = 0; d < dim; d++) {
      dot += query[d] * vectors[offset + d];
    }
    final sim = dot * scales[i];
    if (bestSim.length < limit) {
      var pos = bestSim.length;
      while (pos > 0 && bestSim[pos - 1] < sim) {
        pos--;
      }
      bestSim.insert(pos, sim);
      bestIdx.insert(pos, i);
    } else if (sim > bestSim[limit - 1]) {
      var pos = limit - 1;
      while (pos > 0 && bestSim[pos - 1] < sim) {
        pos--;
      }
      bestSim[pos] = sim;
      bestIdx[pos] = i;
    }
  }
  return [
    for (var k = 0; k < bestIdx.length; k++)
      <String, dynamic>{
        'cardId': ids[bestIdx[k]],
        'similarity': bestSim[k],
      },
  ];
}

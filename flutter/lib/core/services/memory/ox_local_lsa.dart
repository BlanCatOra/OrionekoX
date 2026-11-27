import 'dart:math' as math;
import 'dart:typed_data';

/// 从当前 Agent 语料学习的 TF-IDF 潜在语义空间，与原生 OxEmbeddingProvider 同标识。
class OxLocalLsa {
  OxLocalLsa._(this._vocabulary, this._idf, this._projection, this.rank);

  static const model = 'ox-lsa-local-1';
  static const minDocuments = 8;
  static const dimensions = 48;
  static const _vocabularyLimit = 256;
  static final _terms = RegExp(r'[\p{L}\p{N}]+', unicode: true);

  final Map<String, int> _vocabulary;
  final Float64List _idf;
  final List<Float64List> _projection;
  final int rank;
  final List<Float64List> _documents = [];

  static Map<String, int> _counts(String text) {
    final counts = <String, int>{};
    void add(String term) => counts[term] = (counts[term] ?? 0) + 1;
    // 分开汉字与相邻拉丁文字，保留汉字单字和相邻双字。
    for (final match in _terms.allMatches(text.toLowerCase())) {
      final term = match.group(0)!;
      var start = 0;
      for (final run in _hanRun.allMatches(term)) {
        if (start < run.start) add(term.substring(start, run.start));
        _addHan(run.group(0)!, add);
        start = run.end;
      }
      if (start < term.length) add(term.substring(start));
    }
    return counts;
  }

  static final _hanRun = RegExp(
    r'[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\u{20000}-\u{323af}]+',
    unicode: true,
  );
  static void _addHan(String word, void Function(String) add) {
    String? previous;
    for (final rune in word.runes) {
      final token = String.fromCharCode(rune);
      add(token);
      if (previous != null) add(previous + token);
      previous = token;
    }
  }

  static OxLocalLsa? train(List<String> texts) {
    if (texts.length < minDocuments) return null;
    final counts = texts.map(_counts).toList();
    final frequency = <String, int>{};
    for (final row in counts) {
      for (final term in row.keys) {
        frequency[term] = (frequency[term] ?? 0) + 1;
      }
    }
    if (frequency.isEmpty) return null;
    final ordered = frequency.keys.toList()
      ..sort((a, b) {
        final byFrequency = frequency[b]!.compareTo(frequency[a]!);
        return byFrequency == 0 ? a.compareTo(b) : byFrequency;
      });
    final size = math.min(ordered.length, _vocabularyLimit);
    final vocabulary = {for (var j = 0; j < size; j++) ordered[j]: j};
    final idf = Float64List.fromList([
      for (var j = 0; j < size; j++)
        math.log((texts.length + 1) / (frequency[ordered[j]]! + 1)) + 1,
    ]);
    final gram = List.generate(size, (_) => Float64List(size));
    for (final row in counts) {
      final weighted = <int, double>{};
      for (final field in row.entries) {
        final col = vocabulary[field.key];
        if (col != null) weighted[col] = field.value * idf[col];
      }
      for (final a in weighted.entries) {
        for (final b in weighted.entries) {
          gram[a.key][b.key] += a.value * b.value;
        }
      }
    }
    final eigenvectors = List.generate(size, (i) => Float64List(size)..[i] = 1);
    _diagonalize(gram, eigenvectors);
    final indices = List.generate(size, (i) => i)
      ..sort((i, j) => gram[j][j].compareTo(gram[i][i]));
    final columns = indices
        .where((j) => gram[j][j] > 1e-9)
        .take(dimensions)
        .toList();
    if (columns.isEmpty) return null;
    final projection = List.generate(
      size,
      (i) => Float64List.fromList([
        for (final j in columns) eigenvectors[i][j] / math.sqrt(gram[j][j]),
      ]),
    );
    final space = OxLocalLsa._(vocabulary, idf, projection, columns.length);
    space._documents.addAll(counts.map(space._project));
    return space;
  }

  Float64List _project(Map<String, int> terms) {
    final vector = Float64List(rank);
    for (final term in terms.entries) {
      final index = _vocabulary[term.key];
      if (index == null) continue;
      final weight = term.value * _idf[index];
      for (var k = 0; k < rank; k++) {
        vector[k] += weight * _projection[index][k];
      }
    }
    final norm = math.sqrt(_dot(vector, vector));
    if (norm > 1e-9) {
      for (var k = 0; k < rank; k++) {
        vector[k] /= norm;
      }
    }
    return vector;
  }

  List<({int row, double similarity})>? nearest(String query) {
    final projected = _project(_counts(query));
    if (_dot(projected, projected) < 1e-9) return null;
    final matches = <({int row, double similarity})>[];
    for (var i = 0; i < _documents.length; i++) {
      final similarity = _dot(projected, _documents[i]).clamp(-1.0, 1.0);
      if (similarity >= 0.10) matches.add((row: i, similarity: similarity));
    }
    matches.sort((a, b) {
      final byScore = b.similarity.compareTo(a.similarity);
      return byScore == 0 ? a.row.compareTo(b.row) : byScore;
    });
    return matches;
  }

  static double _dot(Float64List left, Float64List right) {
    var product = 0.0;
    for (var i = 0; i < left.length; i++) {
      product += left[i] * right[i];
    }
    return product;
  }

  // 对称 Gram 矩阵的循环 Jacobi 分解。每次旋转同时维护特征向量。
  static void _diagonalize(List<Float64List> a, List<Float64List> v) {
    final size = a.length;
    for (var sweep = 0; sweep < 60; sweep++) {
      var off = 0.0;
      for (var p = 0; p < size; p++) {
        for (var q = p + 1; q < size; q++) {
          off += a[p][q] * a[p][q];
        }
      }
      if (off < 1e-12) break;
      for (var p = 0; p < size; p++) {
        for (var q = p + 1; q < size; q++) {
          final cross = a[p][q];
          if (cross.abs() < 1e-15) continue;
          final theta = (a[q][q] - a[p][p]) / (2 * cross);
          final tangent =
              (theta >= 0 ? 1 : -1) /
              (theta.abs() + math.sqrt(theta * theta + 1));
          final cosine = 1 / math.sqrt(tangent * tangent + 1);
          final sine = tangent * cosine;
          a[p][p] -= tangent * cross;
          a[q][q] += tangent * cross;
          a[p][q] = a[q][p] = 0;
          for (var i = 0; i < size; i++) {
            if (i != p && i != q) {
              final ip = a[i][p], iq = a[i][q];
              a[i][p] = a[p][i] = cosine * ip - sine * iq;
              a[i][q] = a[q][i] = sine * ip + cosine * iq;
            }
            final vp = v[i][p], vq = v[i][q];
            v[i][p] = cosine * vp - sine * vq;
            v[i][q] = sine * vp + cosine * vq;
          }
        }
      }
    }
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'market_data_repository.dart';

/// 날짜 목록과 (있으면) 날짜별 값. 거래일 목록은 값이 없다.
class DatedSeries {
  const DatedSeries(this.dates, [this.values]);
  final List<DateTime> dates;
  final List<double>? values;

  bool get isEmpty => dates.isEmpty;
}

/// 키별 시리즈를 메모리와 기기 파일에 캐시한다.
///
/// - 파일 캐시가 [freshFor]보다 새로우면 네트워크 없이 바로 쓴다.
/// - 네트워크가 안 되면 오래된 캐시라도 쓴다.
/// - 같은 키를 동시에 두 번 받지 않는다. 실패한 요청은 캐시하지 않는다.
///
/// 원본 시세는 여기에 넣지 않는다 (거래일·환율만).
class SeriesCache {
  SeriesCache({DateTime Function()? now, this._cacheDir})
    : now = now ?? DateTime.now;

  final DateTime Function() now;

  /// 파일 캐시 폴더. null이면 파일 캐시를 쓰지 않는다 (테스트).
  final Future<Directory?> Function()? _cacheDir;

  /// 이 시간 안에 받은 캐시는 그대로 쓴다.
  ///
  /// 종가는 하루 한 번 바뀌지만 서버에 언제 올라올지 정확히 알 수 없어서,
  /// 새 거래일이 올라오면 늦어도 1시간 안에 보이도록 짧게 둔다.
  static const freshFor = Duration(hours: 1);

  /// 파일 형식 버전. 예전 형식(원본 종가가 든 v1)은 읽지 않는다.
  static const _version = 2;

  final _memory = <String, Future<DatedSeries>>{};

  /// [key]의 시리즈. 없으면 [fetch]로 받는다. 실패하면 [fetch]가 던진 오류.
  Future<DatedSeries> get(String key, Future<DatedSeries> Function() fetch) {
    final f = _memory[key] ??= _load(key, fetch);
    f.catchError((_) {
      if (identical(_memory[key], f)) _memory.remove(key);
      return const DatedSeries([]);
    });
    return f;
  }

  Future<DatedSeries> _load(
    String key,
    Future<DatedSeries> Function() fetch,
  ) async {
    final file = await _file(key);
    final cached = file == null ? null : await _read(file);
    if (cached != null && now().difference(cached.fetchedAt) < freshFor) {
      return cached.series;
    }
    try {
      final series = await fetch();
      if (file != null) unawaited(_write(file, series));
      return series;
    } on MarketDataException catch (e) {
      // 오프라인 등 일시적 오류면 마지막으로 받아 둔 데이터를 쓴다.
      if (cached != null && e.retryable) return cached.series;
      rethrow;
    }
  }

  Future<File?> _file(String key) async {
    try {
      final dir = await _cacheDir?.call();
      if (dir == null) return null;
      final name = key.replaceAll(RegExp(r'[^A-Za-z0-9.\-]'), '_');
      return File('${dir.path}/$name.json');
    } catch (_) {
      return null; // 캐시는 없어도 동작해야 한다.
    }
  }

  /// 파일 형식: {"v":2,"t":받은시각(ms),"d":[yyyymmdd…],"c":[값…] (없을 수 있음)}
  Future<({DateTime fetchedAt, DatedSeries series})?> _read(File file) async {
    try {
      if (!await file.exists()) return null;
      final body = await file.readAsString();
      return await Isolate.run(() {
        final j = jsonDecode(body) as Map<String, dynamic>;
        if (j['v'] != _version) return null;
        final d = (j['d'] as List).cast<int>();
        final c = (j['c'] as List?)?.cast<num>();
        if (c != null && c.length != d.length) return null;
        return (
          fetchedAt: DateTime.fromMillisecondsSinceEpoch(j['t'] as int),
          series: DatedSeries([
            for (final v in d) fromYmd(v),
          ], c == null ? null : [for (final v in c) v.toDouble()]),
        );
      });
    } catch (_) {
      return null; // 깨진 캐시는 무시하고 새로 받는다.
    }
  }

  Future<void> _write(File file, DatedSeries s) async {
    try {
      await file.parent.create(recursive: true);
      final body = jsonEncode({
        'v': _version,
        't': now().millisecondsSinceEpoch,
        'd': [for (final d in s.dates) toYmd(d)],
        if (s.values != null) 'c': s.values,
      });
      // 쓰다 끊겨도 깨진 파일이 남지 않게 임시 파일에 쓰고 바꿔 끼운다.
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(body, flush: true);
      await tmp.rename(file.path);
    } catch (_) {
      // 저장 실패는 무시 (다음에 다시 받으면 된다).
    }
  }
}

/// yyyymmdd 정수 → 날짜.
DateTime fromYmd(int v) => DateTime(v ~/ 10000, v ~/ 100 % 100, v % 100);

/// 날짜 → yyyymmdd 정수.
int toYmd(DateTime d) => d.year * 10000 + d.month * 100 + d.day;

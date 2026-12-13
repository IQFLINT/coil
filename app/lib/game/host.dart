// The host's side of a class challenge: the link the QR opens and the results people report.
// There is one class and one room, so nobody has to type a code. Pure Dart, so it can be unit tested.
import 'dart:convert';
import 'dart:math' as math;

import 'engine.dart';

/// Where the web version of the game lives. The QR code sends players here.
const String defaultJoinLink = 'https://iqflint.github.io/coil/';

/// Where the website lived before it moved. A board saved with this link moves to the new one.
const String _oldJoinLink = 'https://claude.ai/artifact/8Cbvqo9VM35ADQD3cU6v4V';
/// The one room everyone plays in. It is never shown: joining takes a name and nothing else.
const String defaultClassCode = 'COIL';

class ClassResult {
  ClassResult({required this.name, required this.score, required this.check});

  final String name;
  final int score;
  final String check;

  Map<String, dynamic> toJson() => {'name': name, 'score': score, 'check': check};

  factory ClassResult.fromJson(Map<String, dynamic> json) => ClassResult(
        name: '${json['name'] ?? ''}',
        score: (json['score'] as num?)?.toInt() ?? 0,
        check: '${json['check'] ?? ''}',
      );
}

class HostBoard {
  HostBoard({this.link = defaultJoinLink, List<ClassResult>? results}) : results = results ?? [];

  String get code => defaultClassCode;
  String link;
  final List<ClassResult> results;

  /// True when the check code is the one the game would have shown for this name and score.
  bool verified(ClassResult r) => r.check == checkCode(code, r.name, r.score);

  /// Verified scores first, then highest score first.
  List<ClassResult> ranked() {
    final list = [...results];
    list.sort((a, b) {
      final va = verified(a) ? 1 : 0, vb = verified(b) ? 1 : 0;
      return va != vb ? vb - va : b.score.compareTo(a.score);
    });
    return list;
  }

  /// The address behind the QR code: the game, opened on its join card.
  String get joinLink => '${link.trim().replaceFirst(RegExp(r'#.*$'), '')}#class-$code';

  void add(String name, int score, String check) {
    results.add(ClassResult(name: cleanName(name), score: math.max(0, score), check: cleanCode(check)));
  }

  String encode() => jsonEncode({'code': code, 'link': link, 'results': [for (final r in results) r.toJson()]});

  static HostBoard decode(String text) {
    try {
      final json = jsonDecode(text) as Map<String, dynamic>;
      final code = cleanCode('${json['code'] ?? defaultClassCode}');
      final link = '${json['link'] ?? ''}'.trim();
      return HostBoard(
        link: link.isEmpty || link == _oldJoinLink ? defaultJoinLink : link,
        // Scores saved under an old class code have check codes that no longer match: they are dropped.
        results: [
          if (code == defaultClassCode)
            for (final r in (json['results'] as List? ?? const [])) ClassResult.fromJson(r as Map<String, dynamic>)
        ],
      );
    } catch (_) {
      return HostBoard();
    }
  }
}

import 'package:coil_app/game/engine.dart';
import 'package:coil_app/game/host.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('verified scores rank above unverified ones', () {
    final board = HostBoard()
      ..add('Bob', 9999, 'AAA')
      ..add('Sawda', 30, checkCode(defaultClassCode, 'Sawda', 30))
      ..add('Lina', 80, checkCode(defaultClassCode, 'Lina', 80))
      ..add('Omar', 500, '');
    expect(board.ranked().map((r) => r.name).toList(), ['Lina', 'Sawda', 'Bob', 'Omar']);
    expect(board.verified(board.results[1]), isTrue);
    expect(board.verified(board.results[0]), isFalse);
  });

  test('the QR link opens the join card, and there is one room for everyone', () {
    expect(HostBoard().code, 'COIL');
    expect(HostBoard().joinLink, 'https://iqflint.github.io/coil/#class-COIL');
    expect(HostBoard(link: ' https://example.org/coil/#host ').joinLink, 'https://example.org/coil/#class-COIL');
  });

  test('the board survives being saved and loaded', () {
    final board = HostBoard(link: 'https://example.org/')..add('Sawda', 30, checkCode(defaultClassCode, 'Sawda', 30).toLowerCase());
    final copy = HostBoard.decode(board.encode());
    expect(copy.link, 'https://example.org/');
    expect(copy.results.single.check, checkCode(defaultClassCode, 'Sawda', 30));
    expect(copy.verified(copy.results.single), isTrue);
    expect(HostBoard.decode('not json').results, isEmpty);
  });

  test('scores saved under an old class code are dropped, the link is kept', () {
    final saved = '{"code":"KMRT","link":"https://example.org/","results":[{"name":"Sawda","score":30,"check":"HH2"}]}';
    final board = HostBoard.decode(saved);
    expect(board.results, isEmpty);
    expect(board.link, 'https://example.org/');
    expect(board.code, 'COIL');
  });

  test('a board saved with the old website link moves to the new one', () {
    final saved = '{"code":"COIL","link":"https://claude.ai/artifact/8Cbvqo9VM35ADQD3cU6v4V","results":[]}';
    expect(HostBoard.decode(saved).link, defaultJoinLink);
    expect(HostBoard.decode('{"code":"COIL","link":"https://example.org/","results":[]}').link, 'https://example.org/');
  });
}

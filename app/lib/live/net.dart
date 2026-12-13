// One connection that listens to live rooms.
//
// It uses a WebSocket, and falls back to long-polling over plain HTTPS on networks that
// block WebSockets. Sending always goes through a small HTTPS request. Pure Dart.
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import 'protocol.dart';

typedef LiveMessage = void Function(String room, String event, Map<String, dynamic> payload);
typedef LiveStatus = void Function(String status);

/// What the player and the host need from a connection. Tests swap in a fake one.
abstract class LiveLink {
  /// 'connecting', 'live' or 'off'.
  String get status;
  Future<bool> send(String room, String event, Map<String, Object?> payload);

  /// Call when the app comes back to the front: reconnects if the line went quiet.
  void wake();
  void close();
}

typedef LinkOpener = LiveLink Function(List<String> rooms, LiveMessage onMessage, LiveStatus onStatus);

LiveLink openLiveNet(List<String> rooms, LiveMessage onMessage, LiveStatus onStatus) =>
    LiveNet(rooms: rooms, onMessage: onMessage, onStatus: onStatus);

class LiveNet implements LiveLink {
  LiveNet({
    required this.rooms,
    required this.onMessage,
    required this.onStatus,
    this.config = defaultLive,
    bool pollOnly = false,
  })  : _noWs = pollOnly,
        _tryPoll = pollOnly || _wsBlocked {
    _open();
  }

  final List<String> rooms;
  final LiveMessage onMessage;
  final LiveStatus onStatus;
  final LiveConfig config;

  /// Remembered for as long as the app runs: WebSockets did not get through, long-polling did.
  static bool _wsBlocked = false;

  @override
  String status = 'connecting';

  /// 'ws' or 'poll': how the current attempt talks to the server.
  String via = '';

  final bool _noWs;
  bool _tryPoll;
  bool _closed = false;
  int _gen = 0, _ref = 0, _oks = 0, _lastRx = 0;
  double _backoff = 300;
  String? _token;
  WebSocketChannel? _ws;
  StreamSubscription<dynamic>? _wsSub;
  http.Client? _client;
  Timer? _beat, _wait, _giveUp;
  final http.Client _sender = http.Client();

  String get _query => '?apikey=${Uri.encodeQueryComponent(config.key)}&vsn=1.0.0';
  int get _now => DateTime.now().millisecondsSinceEpoch;

  void _set(String s) {
    if (status == s) return;
    status = s;
    onStatus(s);
  }

  Map<String, Object?> _joinMsg(String room) {
    final r = '${++_ref}';
    return {
      'topic': 'realtime:$room',
      'event': 'phx_join',
      'payload': {
        'config': {
          'broadcast': {'ack': false, 'self': false},
          'presence': {'key': ''},
          'postgres_changes': <Object>[],
          'private': false,
        },
      },
      'ref': r,
      'join_ref': r,
    };
  }

  Map<String, Object?> _beatMsg() => {'topic': 'phoenix', 'event': 'heartbeat', 'payload': <String, Object>{}, 'ref': '${++_ref}'};

  void _handle(Object? m) {
    if (m is! Map) return;
    final event = m['event'];
    if (event is! String) return;
    _lastRx = _now;
    final topic = '${m['topic']}';
    final room = topic.startsWith('realtime:');
    final payload = m['payload'];
    if (event == 'broadcast' && payload is Map) {
      final inner = payload['payload'];
      onMessage(room ? topic.substring(9) : topic, '${payload['event']}', inner is Map ? Map<String, dynamic>.from(inner) : <String, dynamic>{});
    } else if (event == 'phx_reply' && room) {
      if (payload is! Map || payload['status'] != 'ok') return _lost();
      if (++_oks >= rooms.length) {
        _backoff = 300;
        _giveUp?.cancel();
        if (_tryPoll && !_noWs) _wsBlocked = true;
        _set('live');
      }
    } else if (room && (event == 'phx_error' || event == 'phx_close')) {
      _lost();
    }
  }

  void _clean() {
    _gen++;
    _beat?.cancel();
    _wait?.cancel();
    _giveUp?.cancel();
    _oks = 0;
    _token = null;
    _wsSub?.cancel();
    _wsSub = null;
    final w = _ws;
    _ws = null;
    if (w != null) w.sink.close().catchError((Object _) {});
    _client?.close();
    _client = null;
  }

  /// The connection dropped or never came up: try again shortly.
  void _lost() {
    final wasLive = status == 'live';
    _clean();
    if (_closed) return;
    if (!wasLive && !_wsBlocked && !_noWs) _tryPoll = !_tryPoll; // take turns until one of the two ways works
    _set('connecting');
    _wait = Timer(Duration(milliseconds: _backoff.round()), _open);
    _backoff = (_backoff * 1.7).clamp(300, 8000).toDouble();
  }

  void _open() {
    _clean();
    if (_closed) return;
    final g = _gen;
    via = _tryPoll ? 'poll' : 'ws';
    _giveUp = Timer(Duration(milliseconds: _tryPoll ? 12000 : 4500), () {
      if (g == _gen) _lost();
    });
    if (_tryPoll) {
      _openPoll(g);
    } else {
      _openWs(g);
    }
  }

  void _openWs(int g) {
    final WebSocketChannel w;
    try {
      w = WebSocketChannel.connect(Uri.parse('${config.url.replaceFirst(RegExp('^http'), 'ws')}/websocket$_query'));
    } catch (_) {
      _wait = Timer(Duration.zero, () {
        if (g == _gen) _lost();
      });
      return;
    }
    _ws = w;
    void send(Map<String, Object?> m) {
      try {
        w.sink.add(jsonEncode(m));
      } catch (_) {}
    }

    _wsSub = w.stream.listen(
      (data) {
        if (g != _gen || data is! String) return;
        Object? m;
        try {
          m = jsonDecode(data);
        } catch (_) {}
        _handle(m);
      },
      onError: (Object _) {
        if (g == _gen) _lost();
      },
      onDone: () {
        if (g == _gen) _lost();
      },
      cancelOnError: true,
    );
    w.ready.then((_) {
      if (g != _gen) return;
      for (final room in rooms) {
        send(_joinMsg(room));
      }
      _beat = Timer.periodic(const Duration(seconds: 25), (_) {
        if (_now - _lastRx > 70000) return _lost();
        send(_beatMsg());
      });
    }).catchError((Object _) {
      if (g == _gen) _lost();
    });
  }

  Uri _pollUri() {
    final t = _token;
    return Uri.parse('${config.url}/longpoll$_query${t == null ? '' : '&token=${Uri.encodeQueryComponent(t)}'}');
  }

  Future<void> _pollPost(http.Client client, Map<String, Object?> m) =>
      client.post(_pollUri(), headers: const {'Content-Type': 'text/plain'}, body: jsonEncode(m));

  Future<void> _openPoll(int g) async {
    final client = _client = http.Client();
    try {
      final first = jsonDecode((await client.get(_pollUri())).body);
      if (g != _gen) return;
      if (first is! Map || first['token'] is! String) throw StateError('refused');
      _token = first['token'] as String;
      await Future.wait([for (final room in rooms) _pollPost(client, _joinMsg(room))]);
      if (g != _gen) return;
      _beat = Timer.periodic(const Duration(seconds: 25), (_) {
        _pollPost(client, _beatMsg()).catchError((Object _) {});
      });
      while (g == _gen) {
        final j = jsonDecode((await client.get(_pollUri()).timeout(const Duration(seconds: 25))).body);
        if (g != _gen) return;
        if (j is! Map || (j['status'] != 200 && j['status'] != 204)) throw StateError('gone');
        if (j['token'] is String) _token = j['token'] as String;
        _lastRx = _now;
        final messages = j['messages'];
        if (messages is List) {
          for (final m in messages) {
            if (g != _gen) return;
            Object? o = m;
            if (m is String) {
              try {
                o = jsonDecode(m);
              } catch (_) {
                o = null;
              }
            }
            _handle(o);
          }
        }
      }
    } catch (_) {
      if (g == _gen) _lost();
    }
  }

  @override
  Future<bool> send(String room, String event, Map<String, Object?> payload) async {
    try {
      final r = await _sender
          .post(
            Uri.parse('${config.url}/api/broadcast'),
            headers: {'apikey': config.key, 'Content-Type': 'application/json'},
            body: jsonEncode({
              'messages': [
                {'topic': room, 'event': event, 'payload': payload},
              ],
            }),
          )
          .timeout(const Duration(seconds: 10));
      return r.statusCode >= 200 && r.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  @override
  void wake() {
    if (_closed || (status == 'live' && _now - _lastRx < 30000)) return;
    _backoff = 300;
    _set('connecting');
    _open();
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _clean();
    status = 'off';
    // Let a goodbye that is already on its way finish before the sender shuts.
    Timer(const Duration(seconds: 3), _sender.close);
  }
}

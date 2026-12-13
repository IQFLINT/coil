// A stand-in for the live server that keeps everything in memory, with a clock the test moves by hand.
import 'dart:convert';

import 'package:coil_app/live/net.dart';

/// Delivers every message to everyone else listening to the same room, like the real server.
class Hub {
  int now = 1000000;
  final List<FakeLink> links = [];
  final List<(String room, String event, Map<String, dynamic> payload)> log = [];

  LinkOpener opener() => (rooms, onMessage, onStatus) {
        final link = FakeLink(this, rooms, onMessage, onStatus);
        links.add(link);
        return link;
      };

  void deliver(FakeLink from, String room, String event, Map<String, Object?> payload) {
    // Through JSON and back, so the test sees exactly what travels over the wire.
    final copy = jsonDecode(jsonEncode(payload)) as Map<String, dynamic>;
    log.add((room, event, copy));
    for (final l in [...links]) {
      if (!identical(l, from) && !l.closed && l.status == 'live' && l.rooms.contains(room)) l.onMessage(room, event, copy);
    }
  }
}

class FakeLink implements LiveLink {
  FakeLink(this.hub, this.rooms, this.onMessage, this.onStatus);
  final Hub hub;
  final List<String> rooms;
  final LiveMessage onMessage;
  final LiveStatus onStatus;
  bool closed = false;

  @override
  String status = 'connecting';

  void goLive() {
    status = 'live';
    onStatus('live');
  }

  void drop() {
    status = 'connecting';
    onStatus('connecting');
  }

  @override
  Future<bool> send(String room, String event, Map<String, Object?> payload) async {
    if (!closed) hub.deliver(this, room, event, payload);
    return true;
  }

  @override
  void wake() {}

  @override
  void close() => closed = true;
}

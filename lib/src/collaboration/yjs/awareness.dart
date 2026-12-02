import 'dart:async';
import 'dart:typed_data';

import 'package:collection/collection.dart';

import 'decoding.dart';
import 'doc.dart';
import 'encoding.dart';
import 'json.dart';
import 'observable.dart';

class AwarenessMeta {
  final int clock;
  final int lastUpdated;

  AwarenessMeta(this.clock, this.lastUpdated);
}

class AwarenessChange {
  final List<int> added;
  final List<int> updated;
  final List<int> removed;
  final Object? origin;

  AwarenessChange(this.added, this.updated, this.removed, this.origin);
}

class Awareness {
  static const int defaultOutdatedTimeout = 30000;
  static const DeepCollectionEquality equality = DeepCollectionEquality();

  final Doc document;
  final int clientID;
  final Map<int, Map<String, Object?>> states = {};
  final Map<int, AwarenessMeta> meta = {};
  final int outdatedTimeout;
  final int Function() clock;
  Timer? checkTimer;

  final Observable<AwarenessChange> onChange = Observable();
  final Observable<AwarenessChange> onUpdate = Observable();
  final Observable<Awareness> onDestroy = Observable();

  Awareness(
    this.document, {
    this.outdatedTimeout = defaultOutdatedTimeout,
    int Function()? clock,
    bool startTimer = true,
  }) : clientID = document.clientID,
       clock = clock ?? currentTime {
    if (startTimer) {
      checkTimer = Timer.periodic(Duration(milliseconds: outdatedTimeout ~/ 10), (timer) => checkOutdated());
    }
    document.onDestroy.add(destroyHandler);
    setLocalState({});
  }

  static int currentTime() => DateTime.now().millisecondsSinceEpoch;

  void destroyHandler(Doc document) {
    destroy();
  }

  void checkOutdated() {
    final now = clock();
    final localState = getLocalState();
    if (localState != null && outdatedTimeout / 2 <= now - meta[clientID]!.lastUpdated) {
      setLocalState(localState);
    }
    final remove = <int>[];
    meta.forEach((client, clientMeta) {
      if (client != clientID && outdatedTimeout <= now - clientMeta.lastUpdated && states.containsKey(client)) {
        remove.add(client);
      }
    });
    if (remove.isNotEmpty) {
      removeAwarenessStates(remove, 'timeout');
    }
  }

  void destroy() {
    onDestroy.emit(this);
    setLocalState(null);
    checkTimer?.cancel();
    checkTimer = null;
    document.onDestroy.remove(destroyHandler);
  }

  Map<String, Object?>? getLocalState() => states[clientID];

  void setLocalState(Map<String, Object?>? state) {
    final currentLocalMeta = meta[clientID];
    final nextClock = currentLocalMeta == null ? 0 : currentLocalMeta.clock + 1;
    final previousState = states[clientID];
    if (state == null) {
      states.remove(clientID);
    } else {
      states[clientID] = state;
    }
    meta[clientID] = AwarenessMeta(nextClock, clock());
    final added = <int>[];
    final updated = <int>[];
    final filteredUpdated = <int>[];
    final removed = <int>[];
    if (state == null) {
      removed.add(clientID);
    } else if (previousState == null) {
      added.add(clientID);
    } else {
      updated.add(clientID);
      if (!equality.equals(previousState, state)) {
        filteredUpdated.add(clientID);
      }
    }
    if (added.isNotEmpty || filteredUpdated.isNotEmpty || removed.isNotEmpty) {
      onChange.emit(AwarenessChange(added, filteredUpdated, removed, 'local'));
    }
    onUpdate.emit(AwarenessChange(added, updated, removed, 'local'));
  }

  void setLocalStateField(String field, Object? value) {
    final state = getLocalState();
    if (state != null) {
      setLocalState({...state, field: value});
    }
  }

  Map<int, Map<String, Object?>> getStates() => states;

  void removeAwarenessStates(List<int> clients, Object? origin) {
    final removed = <int>[];
    for (final client in clients) {
      if (states.containsKey(client)) {
        states.remove(client);
        if (client == clientID) {
          final currentMeta = meta[client]!;
          meta[client] = AwarenessMeta(currentMeta.clock + 1, clock());
        }
        removed.add(client);
      }
    }
    if (removed.isNotEmpty) {
      onChange.emit(AwarenessChange([], [], removed, origin));
      onUpdate.emit(AwarenessChange([], [], removed, origin));
    }
  }

  Uint8List encodeAwarenessUpdate(List<int> clients, [Map<int, Map<String, Object?>>? statesOverride]) {
    final source = statesOverride ?? states;
    final encoder = Encoder();
    encoder.writeVarUint(clients.length);
    for (final client in clients) {
      encoder.writeVarUint(client);
      encoder.writeVarUint(meta[client]!.clock);
      encoder.writeVarString(YJson.stringify(source[client]));
    }
    return encoder.toBytes();
  }

  void applyAwarenessUpdate(Uint8List update, Object? origin) {
    final decoder = Decoder(update);
    final timestamp = clock();
    final added = <int>[];
    final updated = <int>[];
    final filteredUpdated = <int>[];
    final removed = <int>[];
    final length = decoder.readVarUint();
    for (var index = 0; index < length; index++) {
      final client = decoder.readVarUint();
      var clientClock = decoder.readVarUint();
      final parsed = YJson.parse(decoder.readVarString());
      final state = parsed is Map ? parsed.cast<String, Object?>() : null;
      final clientMeta = meta[client];
      final previousState = states[client];
      final currentClock = clientMeta == null ? 0 : clientMeta.clock;
      if (currentClock < clientClock || (currentClock == clientClock && state == null && states.containsKey(client))) {
        if (state == null) {
          if (client == clientID && getLocalState() != null) {
            clientClock++;
          } else {
            states.remove(client);
          }
        } else {
          states[client] = state;
        }
        meta[client] = AwarenessMeta(clientClock, timestamp);
        if (clientMeta == null && state != null) {
          added.add(client);
        } else if (clientMeta != null && state == null) {
          removed.add(client);
        } else if (state != null) {
          if (!equality.equals(state, previousState)) {
            filteredUpdated.add(client);
          }
          updated.add(client);
        }
      }
    }
    if (added.isNotEmpty || filteredUpdated.isNotEmpty || removed.isNotEmpty) {
      onChange.emit(AwarenessChange(added, filteredUpdated, removed, origin));
    }
    if (added.isNotEmpty || updated.isNotEmpty || removed.isNotEmpty) {
      onUpdate.emit(AwarenessChange(added, updated, removed, origin));
    }
  }
}

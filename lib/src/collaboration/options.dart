import 'dart:async';

import 'yjs/yjs.dart';

class CollaborationUser {
  static const CollaborationUser anonymous = CollaborationUser(name: 'Anonymous', color: '#2383e2');

  final String name;
  final String color;
  final String? kind;
  final Map<String, Object?> extra;

  const CollaborationUser({required this.name, required this.color, this.kind, this.extra = const {}});

  Map<String, Object?> toJson() => {...extra, 'name': name, 'color': color, 'kind': ?kind};
}

class CaretLabel {
  static String text(Object user) {
    final json = user is CollaborationUser ? user.toJson() : user as Map<String, Object?>;
    final name = '${json['name']}';
    final kind = json['kind'];
    return kind is String && kind.isNotEmpty ? '$name · $kind' : name;
  }
}

class SyncedSignal {
  bool value;
  final Set<void Function()> listeners = {};

  SyncedSignal([this.value = true]);

  void update(bool synced) {
    final changed = synced != value;
    value = synced;
    if (changed && synced) {
      for (final listener in List.of(listeners)) {
        listener();
      }
    }
  }

  void listen(void Function() listener) {
    listeners.add(listener);
    if (value) {
      scheduleMicrotask(() {
        if (listeners.contains(listener)) listener();
      });
    }
  }

  void unlisten(void Function() listener) {
    listeners.remove(listener);
  }

  void destroy() {
    listeners.clear();
  }
}

class CollaborationOptions {
  final Doc document;
  final Awareness? awareness;
  final String field;
  final CollaborationUser user;
  final SyncedSignal synced;

  CollaborationOptions({
    required this.document,
    this.awareness,
    this.field = 'default',
    this.user = CollaborationUser.anonymous,
    SyncedSignal? synced,
  }) : synced = synced ?? SyncedSignal();

  YXmlFragment get fragment => document.getXmlFragment(field);
}

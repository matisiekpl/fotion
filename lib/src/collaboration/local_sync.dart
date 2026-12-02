import 'yjs/yjs.dart';

class LocalPeer {
  final Doc document;
  final Awareness awareness;

  const LocalPeer(this.document, this.awareness);
}

class LocalSync {
  static final Object remoteOrigin = Object();

  static LocalPeer createLocalPeer({bool startTimer = true}) {
    final document = Doc();
    return LocalPeer(document, Awareness(document, startTimer: startTimer));
  }

  static void Function() connectLocalPeers(List<LocalPeer> peers) {
    final cleanups = <void Function()>[];
    for (final source in peers) {
      void onUpdate(DocUpdate update) {
        if (identical(update.origin, remoteOrigin)) return;
        for (final target in peers) {
          if (!identical(target, source)) YUpdate.applyUpdate(target.document, update.update, remoteOrigin);
        }
      }

      void onAwareness(AwarenessChange change) {
        if (identical(change.origin, remoteOrigin)) return;
        final update = source.awareness.encodeAwarenessUpdate([...change.added, ...change.updated, ...change.removed]);
        for (final target in peers) {
          if (!identical(target, source)) target.awareness.applyAwarenessUpdate(update, remoteOrigin);
        }
      }

      source.document.onUpdate.add(onUpdate);
      source.awareness.onUpdate.add(onAwareness);
      cleanups.add(() {
        source.document.onUpdate.remove(onUpdate);
        source.awareness.onUpdate.remove(onAwareness);
      });
    }
    for (final source in peers) {
      for (final target in peers) {
        if (!identical(target, source)) {
          YUpdate.applyUpdate(target.document, YUpdate.encodeStateAsUpdate(source.document), remoteOrigin);
        }
      }
    }
    return () {
      for (final cleanup in cleanups) {
        cleanup();
      }
    };
  }
}

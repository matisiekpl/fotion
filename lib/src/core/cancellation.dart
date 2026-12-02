class CancellationToken {
  bool cancelled = false;
  final List<void Function()> listeners = [];

  void cancel() {
    if (cancelled) return;
    cancelled = true;
    for (final listener in List.of(listeners)) {
      listener();
    }
  }

  void onCancel(void Function() listener) {
    if (cancelled) {
      listener();
    } else {
      listeners.add(listener);
    }
  }
}

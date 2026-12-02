class Observable<T> {
  final List<void Function(T value)> listeners = [];

  bool get hasListeners => listeners.isNotEmpty;

  void add(void Function(T value) listener) {
    listeners.add(listener);
  }

  void remove(void Function(T value) listener) {
    listeners.remove(listener);
  }

  void emit(T value) {
    for (final listener in List.of(listeners)) {
      listener(value);
    }
  }

  void clear() {
    listeners.clear();
  }
}

class EventHandler<A, B> {
  List<void Function(A first, B second)> listeners = [];

  void add(void Function(A first, B second) listener) {
    listeners.add(listener);
  }

  void remove(void Function(A first, B second) listener) {
    listeners = listeners.where((element) => element != listener).toList();
  }

  void clear() {
    listeners = [];
  }

  void call(A first, B second) {
    final current = listeners;
    callAll([for (final listener in current) () => listener(first, second)]);
  }

  static void callAll(List<void Function()> functions) {
    Object? firstError;
    StackTrace? firstStackTrace;
    for (var index = 0; index < functions.length; index++) {
      try {
        functions[index]();
      } catch (error, stackTrace) {
        firstError ??= error;
        firstStackTrace ??= stackTrace;
      }
    }
    if (firstError != null) {
      Error.throwWithStackTrace(firstError, firstStackTrace!);
    }
  }
}

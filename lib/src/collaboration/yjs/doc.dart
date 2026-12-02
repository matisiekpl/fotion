import 'dart:math' as math;
import 'dart:typed_data';

import 'item.dart';
import 'observable.dart';
import 'store.dart';
import 'transaction.dart';
import 'types/abstract.dart';
import 'types/array.dart';
import 'types/element.dart';
import 'types/fragment.dart';
import 'types/map.dart';
import 'types/text.dart';

class DocUpdate {
  final Uint8List update;
  final Object? origin;
  final Transaction transaction;

  DocUpdate(this.update, this.origin, this.transaction);
}

class Doc {
  static final math.Random random = math.Random.secure();

  final bool gc;
  final bool Function(Item item) gcFilter;
  int clientID;
  final String guid;
  final Map<String, AbstractType> share = {};
  final StructStore store = StructStore();
  Transaction? currentTransaction;
  List<Transaction> transactionCleanups = [];
  bool isDestroyed = false;

  final Observable<Transaction> onBeforeTransaction = Observable();
  final Observable<Transaction> onBeforeObserverCalls = Observable();
  final Observable<Transaction> onAfterTransaction = Observable();
  final Observable<Transaction> onAfterTransactionCleanup = Observable();
  final Observable<Doc> onBeforeAllTransactions = Observable();
  final Observable<List<Transaction>> onAfterAllTransactions = Observable();
  final Observable<DocUpdate> onUpdate = Observable();
  final Observable<Doc> onDestroy = Observable();

  Doc({this.gc = true, bool Function(Item item)? gcFilter, int? clientID, String? guid})
    : gcFilter = gcFilter ?? acceptAll,
      clientID = clientID ?? generateNewClientId(),
      guid = guid ?? generateGuid();

  static bool acceptAll(Item item) => true;

  static int generateNewClientId() => random.nextInt(1 << 32);

  static String generateGuid() {
    final bytes = List<int>.generate(16, (index) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  T transact<T>(T Function(Transaction transaction) callback, [Object? origin]) =>
      Transaction.transact(this, callback, origin);

  T get<T extends AbstractType>(String name, T Function() create) {
    final existing = share[name];
    if (existing == null) {
      final type = create();
      type.integrate(this, null);
      share[name] = type;
      return type;
    }
    if (T == AbstractType || existing.runtimeType == T) {
      return existing as T;
    }
    if (existing.runtimeType == AbstractType) {
      final type = create();
      type.typeMap = existing.typeMap;
      for (final mapItem in existing.typeMap.values) {
        Item? current = mapItem;
        while (current != null) {
          current.parent = type;
          current = current.left;
        }
      }
      type.start = existing.start;
      for (var current = type.start; current != null; current = current.right) {
        current.parent = type;
      }
      type.typeLength = existing.typeLength;
      share[name] = type;
      type.integrate(this, null);
      return type;
    }
    throw StateError('Type with the name $name has already been defined with a different constructor');
  }

  AbstractType getType(String name) => get<AbstractType>(name, AbstractType.new);

  YArray getArray([String name = '']) => get<YArray>(name, YArray.new);

  YText getText([String name = '']) => get<YText>(name, YText.new);

  YMap getMap([String name = '']) => get<YMap>(name, YMap.new);

  YXmlElement getXmlElement([String name = '']) => get<YXmlElement>(name, YXmlElement.new);

  YXmlFragment getXmlFragment([String name = '']) => get<YXmlFragment>(name, YXmlFragment.new);

  String findRootTypeKey(AbstractType type) {
    for (final entry in share.entries) {
      if (identical(entry.value, type)) {
        return entry.key;
      }
    }
    throw StateError('Unexpected case');
  }

  Map<String, Object?> toJson() => {for (final entry in share.entries) entry.key: entry.value.toJson()};

  void destroy() {
    isDestroyed = true;
    onDestroy.emit(this);
  }
}

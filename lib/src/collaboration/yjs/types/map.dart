import '../coder.dart';
import '../content.dart';
import '../event.dart';
import '../transaction.dart';
import 'abstract.dart';

class YMapEvent extends YEvent {
  final Set<String?> keysChanged;

  YMapEvent(super.target, super.transaction, this.keysChanged);
}

class YMap extends AbstractType {
  Map<String, Object?>? prelimContent;

  YMap([Map<String, Object?>? entries]) : prelimContent = entries == null ? {} : Map.of(entries);

  @override
  void integrate(document, item) {
    super.integrate(document, item);
    prelimContent!.forEach(set);
    prelimContent = null;
  }

  @override
  YMap copy() => YMap();

  @override
  YMap clone() {
    final result = YMap();
    forEach((value, key) => result.set(key, value is AbstractType ? value.clone() : value));
    return result;
  }

  @override
  void callObserver(Transaction transaction, Set<String?> parentSubs) {
    callTypeObservers(transaction, YMapEvent(this, transaction, parentSubs));
  }

  @override
  Map<String, Object?> toJson() {
    final result = <String, Object?>{};
    typeMap.forEach((key, item) {
      if (!item.deleted) {
        final value = item.content.getContent()[item.length - 1];
        result[key] = value is AbstractType ? value.toJson() : value;
      }
    });
    return result;
  }

  int get size => typeMap.values.where((item) => !item.deleted).length;

  Iterable<String> get keys => typeMap.entries.where((entry) => !entry.value.deleted).map((entry) => entry.key);

  Iterable<Object?> get values => typeMap.values
      .where((item) => !item.deleted)
      .map((item) => item.content.getContent()[item.length - 1]);

  void forEach(void Function(Object? value, String key) callback) {
    typeMap.forEach((key, item) {
      if (!item.deleted) {
        callback(item.content.getContent()[item.length - 1], key);
      }
    });
  }

  void delete(String key) {
    final document = this.document;
    if (document != null) {
      document.transact((transaction) => mapDelete(transaction, key));
    } else {
      prelimContent!.remove(key);
    }
  }

  Object? set(String key, Object? value) {
    final document = this.document;
    if (document != null) {
      document.transact((transaction) => mapSet(transaction, key, value));
    } else {
      prelimContent![key] = value;
    }
    return value;
  }

  Object? get(String key) => mapGet(key);

  bool has(String key) => mapHas(key);

  void clear() {
    final document = this.document;
    if (document != null) {
      document.transact((transaction) {
        forEach((value, key) => mapDelete(transaction, key));
      });
    } else {
      prelimContent!.clear();
    }
  }

  @override
  void write(UpdateEncoder encoder) {
    encoder.writeTypeRef(ContentType.mapRefID);
  }
}

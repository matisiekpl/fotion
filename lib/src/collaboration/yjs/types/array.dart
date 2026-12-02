import '../coder.dart';
import '../content.dart';
import '../event.dart';
import '../transaction.dart';
import 'abstract.dart';

class YArrayEvent extends YEvent {
  YArrayEvent(super.target, super.transaction);
}

class YArray extends AbstractType {
  List<Object?>? prelimContent = [];

  YArray();

  static YArray from(List<Object?> items) => YArray()..push(items);

  @override
  void integrate(document, item) {
    super.integrate(document, item);
    insert(0, prelimContent!);
    prelimContent = null;
  }

  @override
  YArray copy() => YArray();

  @override
  YArray clone() => YArray()..insert(0, [for (final value in toArray()) value is AbstractType ? value.clone() : value]);

  int get length => prelimContent?.length ?? typeLength;

  @override
  void callObserver(Transaction transaction, Set<String?> parentSubs) {
    callTypeObservers(transaction, YArrayEvent(this, transaction));
  }

  void insert(int index, List<Object?> content) {
    final document = this.document;
    if (document != null) {
      document.transact((transaction) => listInsertGenerics(transaction, index, content));
    } else {
      prelimContent!.insertAll(index, content);
    }
  }

  void push(List<Object?> content) {
    final document = this.document;
    if (document != null) {
      document.transact((transaction) => listPushGenerics(transaction, content));
    } else {
      prelimContent!.addAll(content);
    }
  }

  void unshift(List<Object?> content) {
    insert(0, content);
  }

  void delete(int index, [int length = 1]) {
    final document = this.document;
    if (document != null) {
      document.transact((transaction) => listDelete(transaction, index, length));
    } else {
      prelimContent!.removeRange(index, index + length);
    }
  }

  Object? get(int index) => listGet(index);

  List<Object?> toArray() => listToArray();

  List<Object?> slice([int start = 0, int? end]) => listSlice(start, end ?? length);

  @override
  List<Object?> toJson() => [for (final value in toArray()) value is AbstractType ? value.toJson() : value];

  void forEach(void Function(Object? value, int index) callback) {
    listForEach(callback);
  }

  @override
  void write(UpdateEncoder encoder) {
    encoder.writeTypeRef(ContentType.arrayRefID);
  }
}

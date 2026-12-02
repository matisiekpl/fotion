import '../coder.dart';
import '../content.dart';
import '../event.dart';
import '../item.dart';
import '../transaction.dart';
import 'abstract.dart';

class YXmlEvent extends YEvent {
  bool childListChanged = false;
  final Set<String> attributesChanged = {};

  YXmlEvent(super.target, Set<String?> subs, super.transaction) {
    for (final sub in subs) {
      if (sub == null) {
        childListChanged = true;
      } else {
        attributesChanged.add(sub);
      }
    }
  }
}

class YXmlFragment extends AbstractType {
  List<Object?>? prelimContent = [];

  YXmlFragment();

  Object? get firstChild {
    final firstItem = first;
    return firstItem?.content.getContent()[0];
  }

  @override
  void integrate(document, item) {
    super.integrate(document, item);
    final content = prelimContent!;
    prelimContent = null;
    insert(0, content);
  }

  @override
  YXmlFragment copy() => YXmlFragment();

  @override
  YXmlFragment clone() =>
      YXmlFragment()..insert(0, [for (final value in toArray()) value is AbstractType ? value.clone() : value]);

  int get length => prelimContent?.length ?? typeLength;

  @override
  void callObserver(Transaction transaction, Set<String?> parentSubs) {
    callTypeObservers(transaction, YXmlEvent(this, parentSubs, transaction));
  }

  @override
  String toString() {
    final buffer = StringBuffer();
    listForEach((value, index) => buffer.write(value.toString()));
    return buffer.toString();
  }

  @override
  Object? toJson() => toString();

  void insert(int index, List<Object?> content) {
    final document = this.document;
    if (document != null) {
      document.transact((transaction) => listInsertGenerics(transaction, index, content));
    } else {
      prelimContent!.insertAll(index, content);
    }
  }

  void insertAfter(Object? reference, List<Object?> content) {
    final document = this.document;
    if (document != null) {
      document.transact((transaction) {
        final referenceItem = reference is AbstractType ? reference.item : reference as Item?;
        listInsertGenericsAfter(transaction, referenceItem, content);
      });
    } else {
      final prelim = prelimContent!;
      final index = reference == null ? 0 : prelim.indexWhere((element) => identical(element, reference)) + 1;
      if (index == 0 && reference != null) {
        throw StateError('Reference item not found');
      }
      prelim.insertAll(index, content);
    }
  }

  void delete(int index, [int length = 1]) {
    final document = this.document;
    if (document != null) {
      document.transact((transaction) => listDelete(transaction, index, length));
    } else {
      prelimContent!.removeRange(index, index + length);
    }
  }

  List<Object?> toArray() => prelimContent != null ? List.of(prelimContent!) : listToArray();

  void push(List<Object?> content) {
    insert(length, content);
  }

  void unshift(List<Object?> content) {
    insert(0, content);
  }

  Object? get(int index) => listGet(index);

  List<Object?> slice([int start = 0, int? end]) => listSlice(start, end ?? length);

  void forEach(void Function(Object? value, int index) callback) {
    listForEach(callback);
  }

  @override
  void write(UpdateEncoder encoder) {
    encoder.writeTypeRef(ContentType.xmlFragmentRefID);
  }
}

import 'coder.dart';
import 'id.dart';
import 'store.dart';
import 'transaction.dart';

abstract class AbstractStruct {
  ID id;
  int length;

  AbstractStruct(this.id, this.length);

  bool get deleted;

  bool mergeWith(AbstractStruct right) => false;

  void write(UpdateEncoder encoder, int offset);

  void integrate(Transaction transaction, int offset);

  int? getMissing(Transaction transaction, StructStore store) => null;
}

class GC extends AbstractStruct {
  static const int refNumber = 0;

  GC(super.id, super.length);

  @override
  bool get deleted => true;

  @override
  bool mergeWith(AbstractStruct right) {
    if (right.runtimeType != GC) {
      return false;
    }
    length += right.length;
    return true;
  }

  @override
  void integrate(Transaction transaction, int offset) {
    if (offset > 0) {
      id.clock += offset;
      length -= offset;
    }
    transaction.document.store.addStruct(this);
  }

  @override
  void write(UpdateEncoder encoder, int offset) {
    encoder.writeInfo(refNumber);
    encoder.writeLength(length - offset);
  }
}

class Skip extends AbstractStruct {
  static const int refNumber = 10;

  Skip(super.id, super.length);

  @override
  bool get deleted => true;

  @override
  bool mergeWith(AbstractStruct right) {
    if (right.runtimeType != Skip) {
      return false;
    }
    length += right.length;
    return true;
  }

  @override
  void integrate(Transaction transaction, int offset) {
    throw StateError('Unexpected case');
  }

  @override
  void write(UpdateEncoder encoder, int offset) {
    encoder.writeInfo(refNumber);
    encoder.restEncoder.writeVarUint(length - offset);
  }
}

import '../coder.dart';
import '../content.dart';
import 'map.dart';

class YXmlHook extends YMap {
  final String hookName;

  YXmlHook(this.hookName);

  @override
  YXmlHook copy() => YXmlHook(hookName);

  @override
  YXmlHook clone() {
    final result = YXmlHook(hookName);
    forEach((value, key) => result.set(key, value));
    return result;
  }

  @override
  void write(UpdateEncoder encoder) {
    encoder.writeTypeRef(ContentType.xmlHookRefID);
    encoder.writeKey(hookName);
  }
}

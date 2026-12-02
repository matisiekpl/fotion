import 'fragment.dart';

class FragmentDiff {
  static int? findDiffStart(Fragment first, Fragment second, int position) {
    for (var index = 0;; index++) {
      if (index == first.childCount || index == second.childCount) {
        return first.childCount == second.childCount ? null : position;
      }
      final childFirst = first.child(index);
      final childSecond = second.child(index);
      if (identical(childFirst, childSecond)) {
        position += childFirst.nodeSize;
        continue;
      }
      if (!childFirst.sameMarkup(childSecond)) return position;
      if (childFirst.isText && childFirst.text != childSecond.text) {
        final textFirst = childFirst.text!;
        final textSecond = childSecond.text!;
        var offset = 0;
        while (offset < textFirst.length && offset < textSecond.length && textFirst.codeUnitAt(offset) == textSecond.codeUnitAt(offset)) {
          offset++;
          position++;
        }
        if (offset > 0 &&
            offset < textFirst.length &&
            offset < textSecond.length &&
            isSurrogateHigh(textFirst.codeUnitAt(offset - 1)) &&
            isSurrogateLow(textFirst.codeUnitAt(offset))) {
          position--;
        }
        return position;
      }
      if (childFirst.content.size > 0 || childSecond.content.size > 0) {
        final inner = findDiffStart(childFirst.content, childSecond.content, position + 1);
        if (inner != null) return inner;
      }
      position += childFirst.nodeSize;
    }
  }

  static ({int a, int b})? findDiffEnd(Fragment first, Fragment second, int positionFirst, int positionSecond) {
    for (var indexFirst = first.childCount, indexSecond = second.childCount;;) {
      if (indexFirst == 0 || indexSecond == 0) {
        return indexFirst == indexSecond ? null : (a: positionFirst, b: positionSecond);
      }
      final childFirst = first.child(--indexFirst);
      final childSecond = second.child(--indexSecond);
      final size = childFirst.nodeSize;
      if (identical(childFirst, childSecond)) {
        positionFirst -= size;
        positionSecond -= size;
        continue;
      }
      if (!childFirst.sameMarkup(childSecond)) return (a: positionFirst, b: positionSecond);
      if (childFirst.isText && childFirst.text != childSecond.text) {
        final textFirst = childFirst.text!;
        final textSecond = childSecond.text!;
        var offsetFirst = textFirst.length;
        var offsetSecond = textSecond.length;
        while (offsetFirst > 0 && offsetSecond > 0 && textFirst.codeUnitAt(offsetFirst - 1) == textSecond.codeUnitAt(offsetSecond - 1)) {
          offsetFirst--;
          offsetSecond--;
          positionFirst--;
          positionSecond--;
        }
        if (offsetFirst > 0 &&
            offsetSecond > 0 &&
            offsetFirst < textFirst.length &&
            isSurrogateHigh(textFirst.codeUnitAt(offsetFirst - 1)) &&
            isSurrogateLow(textFirst.codeUnitAt(offsetFirst))) {
          positionFirst++;
          positionSecond++;
        }
        return (a: positionFirst, b: positionSecond);
      }
      if (childFirst.content.size > 0 || childSecond.content.size > 0) {
        final inner = findDiffEnd(childFirst.content, childSecond.content, positionFirst - 1, positionSecond - 1);
        if (inner != null) return inner;
      }
      positionFirst -= size;
      positionSecond -= size;
    }
  }

  static bool isSurrogateLow(int character) => character >= 0xDC00 && character < 0xE000;

  static bool isSurrogateHigh(int character) => character >= 0xD800 && character < 0xDC00;
}

import 'dart:math' as math;

import '../model/model.dart';
import 'convert.dart';
import 'sync.dart';
import 'yjs/yjs.dart';

typedef MappedAnchor = ({int sharedIndex, int nodeIndex, AbstractType child});

extension Reconcile on BindingMeta {
  void transactShared(Doc? document, void Function() body) {
    if (document == null) {
      body();
    } else {
      document.transact((transaction) => body(), SyncPlugin.key);
    }
  }

  void updateFragment(Doc? document, YXmlFragment fragment, Node node) {
    if (fragment is YXmlElement && fragment.nodeName != node.type.name) throw StateError('node name mismatch!');
    mapping[fragment] = node;
    if (fragment is YXmlElement) {
      final sharedAttributes = fragment.getAttributes();
      node.attrs.forEach((key, value) {
        if (value == null) {
          fragment.removeAttribute(key);
        } else if (key != 'ychange' && !DeepEquality.equal(sharedAttributes[key], value)) {
          fragment.setAttribute(key, value);
        }
      });
      for (final key in sharedAttributes.keys) {
        if (!node.attrs.containsKey(key)) fragment.removeAttribute(key);
      }
    }
    final nodeChildren = YConvert.normalize(node);
    final sharedChildren = fragment.toArray().cast<AbstractType>();
    final nodeCount = nodeChildren.length;
    final sharedCount = sharedChildren.length;
    final minimum = math.min(nodeCount, sharedCount);
    var reconciled = false;
    transactShared(document, () => reconciled = reconcileMapped(document, fragment, nodeChildren, sharedChildren));
    if (reconciled) return;
    var left = 0;
    var right = 0;
    for (; left < minimum; left++) {
      if (YConvert.mappedIdentity(mapping[sharedChildren[left]], nodeChildren[left])) continue;
      if (!equalTypeNode(sharedChildren[left], nodeChildren[left])) break;
      mapping[sharedChildren[left]] = nodeChildren[left];
    }
    for (; right + left + 1 < minimum; right++) {
      final rightShared = sharedChildren[sharedCount - right - 1];
      final rightNode = nodeChildren[nodeCount - right - 1];
      if (YConvert.mappedIdentity(mapping[rightShared], rightNode)) continue;
      if (!equalTypeNode(rightShared, rightNode)) break;
      mapping[rightShared] = rightNode;
    }
    transactShared(document, () {
      while (sharedCount - left - right > 0 && nodeCount - left - right > 0) {
        final leftShared = sharedChildren[left];
        final leftNode = nodeChildren[left];
        final rightShared = sharedChildren[sharedCount - right - 1];
        final rightNode = nodeChildren[nodeCount - right - 1];
        if (leftShared is YXmlText && leftNode is List<Node>) {
          if (!YConvert.equalText(leftShared, leftNode)) updateText(leftShared, leftNode);
          left += 1;
          continue;
        }
        var updateLeft = leftShared is YXmlElement && leftNode is Node && leftShared.nodeName == leftNode.type.name;
        var updateRight = rightShared is YXmlElement && rightNode is Node && rightShared.nodeName == rightNode.type.name;
        if (updateLeft && updateRight) {
          final equalityLeft = childEquality(leftShared, leftNode);
          final equalityRight = childEquality(rightShared, rightNode);
          if (equalityLeft.foundMappedChild && !equalityRight.foundMappedChild) {
            updateRight = false;
          } else if (!equalityLeft.foundMappedChild && equalityRight.foundMappedChild) {
            updateLeft = false;
          } else if (equalityLeft.factor < equalityRight.factor) {
            updateLeft = false;
          } else {
            updateRight = false;
          }
        }
        if (updateLeft) {
          updateFragment(document, leftShared as YXmlElement, leftNode as Node);
          left += 1;
          continue;
        }
        if (updateRight) {
          updateFragment(document, rightShared as YXmlElement, rightNode as Node);
          right += 1;
          continue;
        }
        deleteMapping(fragment.get(left));
        fragment.delete(left, 1);
        fragment.insert(left, [createType(leftNode)]);
        left += 1;
      }
      final first = sharedChildren.firstOrNull;
      if (sharedCount == 1 && nodeCount == 0 && first is YXmlText) {
        deleteMapping(first);
        first.delete(0, first.length);
      } else {
        deleteChildren(fragment, left, sharedCount - left - right);
      }
      insertChildren(fragment, left, nodeChildren, left, nodeCount - right);
    });
  }

  ({int factor, bool foundMappedChild}) childEquality(YXmlElement type, Node node) {
    final sharedChildren = type.toArray().cast<AbstractType>();
    final nodeChildren = YConvert.normalize(node);
    final minimum = math.min(sharedChildren.length, nodeChildren.length);
    var left = 0;
    var right = 0;
    var foundMappedChild = false;
    for (; left < minimum; left++) {
      if (YConvert.mappedIdentity(mapping[sharedChildren[left]], nodeChildren[left])) {
        foundMappedChild = true;
      } else if (!equalTypeNode(sharedChildren[left], nodeChildren[left])) {
        break;
      }
    }
    for (; left + right < minimum; right++) {
      final rightShared = sharedChildren[sharedChildren.length - right - 1];
      final rightNode = nodeChildren[nodeChildren.length - right - 1];
      if (YConvert.mappedIdentity(mapping[rightShared], rightNode)) {
        foundMappedChild = true;
      } else if (!equalTypeNode(rightShared, rightNode)) {
        break;
      }
    }
    return (factor: left + right, foundMappedChild: foundMappedChild);
  }

  bool equalTypeNode(AbstractType type, Object content) {
    if (type is YXmlElement && content is Node && type.nodeName == content.type.name) {
      final normalized = YConvert.normalize(content);
      final children = type.toArray().cast<AbstractType>();
      if (type.typeLength != normalized.length || !YConvert.equalAttributes(type.getAttributes(), content.attrs)) return false;
      for (var index = 0; index < children.length; index++) {
        if (!YConvert.mappedIdentity(mapping[children[index]], normalized[index]) && !equalTypeNode(children[index], normalized[index])) {
          return false;
        }
      }
      return true;
    }
    return type is YXmlText && content is List<Node> && YConvert.equalText(type, content);
  }

  void updateText(YXmlText text, List<Node> nodes) {
    mapping[text] = nodes;
    final buffer = StringBuffer();
    final nullAttributes = <String, Object?>{};
    for (var item = text.start; item != null; item = item.right) {
      if (item.deleted) continue;
      final content = item.content;
      if (item.countable && content is ContentString) {
        buffer.write(content.string);
      } else if (content is ContentFormat) {
        nullAttributes[content.key] = null;
      }
    }
    final contents = [
      for (final node in nodes) (insert: node.text ?? '', attributes: {...nullAttributes, ...marksToAttributes(node.marks)}),
    ];
    final diff = YConvert.simpleDiff(buffer.toString(), contents.map((content) => content.insert).join());
    text.delete(diff.index, diff.remove);
    text.insert(diff.index, diff.insert);
    text.applyDelta([
      for (final content in contents) {'retain': content.insert.length, 'attributes': content.attributes},
    ]);
  }

  bool reconcileMapped(Doc? document, YXmlFragment fragment, List<Object> nodeChildren, List<AbstractType> sharedChildren) {
    final anchors = mappedAnchors(sharedChildren, nodeChildren);
    if (anchors.length < 2 ||
        !anchors.any((anchor) => anchor.sharedIndex != anchor.nodeIndex) ||
        anchors.any((anchor) {
          final nodeChild = nodeChildren[anchor.nodeIndex];
          return !((anchor.child is YXmlText && nodeChild is List<Node>) || (anchor.child is YXmlElement && nodeChild is Node));
        })) {
      return false;
    }
    var sharedIndex = 0;
    var nodeIndex = 0;
    for (final anchor in anchors) {
      reconcileUnanchored(document, fragment, nodeChildren, sharedChildren, sharedIndex, anchor.sharedIndex, nodeIndex, anchor.nodeIndex);
      updateMatchingChild(document, anchor.child, nodeChildren[anchor.nodeIndex]);
      sharedIndex = anchor.sharedIndex + 1;
      nodeIndex = anchor.nodeIndex + 1;
    }
    reconcileUnanchored(document, fragment, nodeChildren, sharedChildren, sharedIndex, sharedChildren.length, nodeIndex, nodeChildren.length);
    return true;
  }

  List<MappedAnchor> mappedAnchors(List<AbstractType> sharedChildren, List<Object> nodeChildren) {
    final nodeIndices = Map<Object, int>.identity();
    for (var index = 0; index < nodeChildren.length; index++) {
      nodeIndices.putIfAbsent(nodeChildren[index], () => index);
    }
    final candidates = <MappedAnchor>[];
    for (var sharedIndex = 0; sharedIndex < sharedChildren.length; sharedIndex++) {
      final mapped = mapping[sharedChildren[sharedIndex]];
      final nodeIndex = mapped == null ? null : nodeIndices[mapped];
      if (nodeIndex != null && YConvert.mappedIdentity(mapped, nodeChildren[nodeIndex])) {
        candidates.add((sharedIndex: sharedIndex, nodeIndex: nodeIndex, child: sharedChildren[sharedIndex]));
      }
    }
    if (candidates.isEmpty) return const [];
    final predecessors = List<int>.filled(candidates.length, -1);
    final tails = <int>[];
    for (var index = 0; index < candidates.length; index++) {
      var low = 0;
      var high = tails.length;
      while (low < high) {
        final middle = (low + high) >> 1;
        if (candidates[tails[middle]].nodeIndex < candidates[index].nodeIndex) {
          low = middle + 1;
        } else {
          high = middle;
        }
      }
      predecessors[index] = low > 0 ? tails[low - 1] : -1;
      if (low == tails.length) {
        tails.add(index);
      } else {
        tails[low] = index;
      }
    }
    final anchors = <MappedAnchor>[];
    for (var index = tails.last; index != -1; index = predecessors[index]) {
      anchors.add(candidates[index]);
    }
    return anchors.reversed.toList();
  }

  void reconcileUnanchored(
    Doc? document,
    YXmlFragment fragment,
    List<Object> nodeChildren,
    List<AbstractType> sharedChildren,
    int sharedStart,
    int sharedEnd,
    int nodeStart,
    int nodeEnd,
  ) {
    final matching = math.min(sharedEnd - sharedStart, nodeEnd - nodeStart);
    for (var index = 0; index < matching; index++) {
      if (!updateMatchingChild(document, sharedChildren[sharedStart + index], nodeChildren[nodeStart + index])) {
        deleteChildren(fragment, nodeStart + index, 1);
        insertChildren(fragment, nodeStart + index, nodeChildren, nodeStart + index, nodeStart + index + 1);
      }
    }
    deleteChildren(fragment, nodeStart + matching, sharedEnd - sharedStart - matching);
    insertChildren(fragment, nodeStart + matching, nodeChildren, nodeStart + matching, nodeEnd);
  }

  bool updateMatchingChild(Doc? document, AbstractType child, Object content) {
    if (child is YXmlText && content is List<Node>) {
      if (YConvert.equalText(child, content)) {
        mapping[child] = content;
      } else {
        updateText(child, content);
      }
      return true;
    }
    if (child is YXmlElement && content is Node && child.nodeName == content.type.name) {
      if (equalTypeNode(child, content)) {
        mapping[child] = content;
      } else {
        updateFragment(document, child, content);
      }
      return true;
    }
    return false;
  }

  void deleteChildren(YXmlFragment fragment, int index, int length) {
    if (length <= 0) return;
    fragment.slice(index, index + length).forEach(deleteMapping);
    fragment.delete(index, length);
  }

  void insertChildren(YXmlFragment fragment, int index, List<Object> nodeChildren, int start, int end) {
    if (start < end) fragment.insert(index, [for (var position = start; position < end; position++) createType(nodeChildren[position])]);
  }
}

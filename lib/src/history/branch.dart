import '../state/state.dart';
import '../transform/transform.dart';
import 'history.dart';

class Item {
  final StepMap map;
  final Step? step;
  final SelectionBookmark? selection;
  final int? mirrorOffset;

  Item(this.map, [this.step, this.selection, this.mirrorOffset]);

  Item? merge(Item other) {
    final ownStep = step;
    final otherStep = other.step;
    if (ownStep != null && otherStep != null && other.selection == null) {
      final merged = otherStep.merge(ownStep);
      if (merged != null) return Item(merged.getMap().invert(), merged, selection);
    }
    return null;
  }
}

class PoppedEvent {
  final Branch remaining;
  final Transaction transform;
  final SelectionBookmark selection;

  PoppedEvent(this.remaining, this.transform, this.selection);
}

class Branch {
  static const int maxEmptyItems = 500;
  static const int depthOverflow = 20;

  final List<Item> items;
  final int eventCount;

  Branch(this.items, this.eventCount);

  static final Branch empty = Branch(const <Item>[], 0);

  static void iterate(List<Item> items, bool? Function(Item item, int index) visitor, [int from = 0, int? to]) {
    final end = to ?? items.length;
    if (from <= end) {
      for (var index = from; index < end; index++) {
        if (visitor(items[index], index) == false) return;
      }
    } else {
      for (var index = from - 1; index >= end; index--) {
        if (visitor(items[index], index) == false) return;
      }
    }
  }

  PoppedEvent? popEvent(EditorState state, bool preserveItems) {
    if (eventCount == 0) return null;
    var end = items.length;
    for (;; end--) {
      final next = items[end - 1];
      if (next.selection != null) {
        --end;
        break;
      }
    }
    Mapping? remap;
    var mapFrom = 0;
    if (preserveItems) {
      remap = remapping(end, items.length);
      mapFrom = remap.maps.length;
    }
    final transform = state.transaction;
    SelectionBookmark? selection;
    Branch? remaining;
    final addAfter = <Item>[];
    final addBefore = <Item>[];
    Branch.iterate(items, (item, index) {
      final itemStep = item.step;
      if (itemStep == null) {
        if (remap == null) {
          remap = remapping(end, index + 1);
          mapFrom = remap!.maps.length;
        }
        mapFrom--;
        addBefore.add(item);
        return null;
      }
      final currentRemap = remap;
      if (currentRemap != null) {
        addBefore.add(Item(item.map));
        final step = itemStep.map(currentRemap.slice(mapFrom));
        StepMap? map;
        if (step != null && transform.maybeStep(step).doc != null) {
          map = transform.mapping.maps[transform.mapping.maps.length - 1];
          addAfter.add(Item(map, null, null, addAfter.length + addBefore.length));
        }
        mapFrom--;
        if (map != null) currentRemap.appendMap(map, mapFrom);
      } else {
        transform.maybeStep(itemStep);
      }
      if (item.selection != null) {
        selection = remap != null ? item.selection!.map(remap!.slice(mapFrom)) : item.selection;
        remaining = Branch([...items.sublist(0, end), ...addBefore.reversed, ...addAfter], eventCount - 1);
        return false;
      }
      return null;
    }, items.length, 0);
    return PoppedEvent(remaining!, transform, selection!);
  }

  Branch addTransform(Transform transform, SelectionBookmark? selection, HistoryOptions options, bool preserveItems) {
    final newItems = <Item>[];
    var events = eventCount;
    var oldItems = items;
    Item? lastItem = !preserveItems && oldItems.isNotEmpty ? oldItems[oldItems.length - 1] : null;
    var bookmark = selection;
    for (var index = 0; index < transform.steps.length; index++) {
      final step = transform.steps[index].invert(transform.docs[index]);
      var item = Item(transform.mapping.maps[index], step, bookmark);
      final merged = lastItem?.merge(item);
      if (merged != null) {
        item = merged;
        if (index > 0) {
          newItems.removeLast();
        } else {
          oldItems = oldItems.sublist(0, oldItems.length - 1);
        }
      }
      newItems.add(item);
      if (bookmark != null) {
        events++;
        bookmark = null;
      }
      if (!preserveItems) lastItem = item;
    }
    final overflow = events - options.depth;
    if (overflow > depthOverflow) {
      oldItems = Branch.cutOffEvents(oldItems, overflow);
      events -= overflow;
    }
    return Branch([...oldItems, ...newItems], events);
  }

  Mapping remapping(int from, int to) {
    final maps = Mapping();
    Branch.iterate(items, (item, index) {
      final mirrorOffset = item.mirrorOffset;
      final mirrorPosition = mirrorOffset != null && index - mirrorOffset >= from ? maps.maps.length - mirrorOffset : null;
      maps.appendMap(item.map, mirrorPosition);
      return null;
    }, from, to);
    return maps;
  }

  Branch addMaps(List<StepMap> array) {
    if (eventCount == 0) return this;
    return Branch([...items, for (final map in array) Item(map)], eventCount);
  }

  Branch rebased(Transform rebasedTransform, int rebasedCount) {
    if (eventCount == 0) return this;
    final count = rebasedCount < items.length ? rebasedCount : items.length;
    final rebasedItems = <Item>[];
    final start = items.length - count;
    final mapping = rebasedTransform.mapping;
    var newUntil = rebasedTransform.steps.length;
    var events = eventCount;
    Branch.iterate(items, (item, index) {
      if (item.selection != null) events--;
      return null;
    }, start);
    var rebasedIndex = count;
    Branch.iterate(items, (item, index) {
      final position = mapping.getMirror(--rebasedIndex);
      if (position == null) return null;
      if (position < newUntil) newUntil = position;
      final map = mapping.maps[position];
      if (item.step != null) {
        final step = rebasedTransform.steps[position].invert(rebasedTransform.docs[position]);
        final selection = item.selection?.map(mapping.slice(rebasedIndex + 1, position));
        if (selection != null) events++;
        rebasedItems.add(Item(map, step, selection));
      } else {
        rebasedItems.add(Item(map));
      }
      return null;
    }, start);
    final newMaps = <Item>[];
    for (var index = count; index < newUntil; index++) {
      newMaps.add(Item(mapping.maps[index]));
    }
    final rebasedList = [...items.sublist(0, start), ...newMaps, ...rebasedItems];
    var branch = Branch(rebasedList, events);
    if (branch.emptyItemCount() > maxEmptyItems) branch = branch.compress(items.length - rebasedItems.length);
    return branch;
  }

  int emptyItemCount() {
    var count = 0;
    for (final item in items) {
      if (item.step == null) count++;
    }
    return count;
  }

  Branch compress([int? upto]) {
    final limit = upto ?? items.length;
    final remap = remapping(0, limit);
    var mapFrom = remap.maps.length;
    final result = <Item>[];
    var events = 0;
    Branch.iterate(items, (item, index) {
      final itemStep = item.step;
      if (index >= limit) {
        result.add(item);
        if (item.selection != null) events++;
      } else if (itemStep != null) {
        final step = itemStep.map(remap.slice(mapFrom));
        final map = step?.getMap();
        mapFrom--;
        if (map != null) remap.appendMap(map, mapFrom);
        if (step != null) {
          final selection = item.selection?.map(remap.slice(mapFrom));
          if (selection != null) events++;
          final newItem = Item(map!.invert(), step, selection);
          final last = result.length - 1;
          final merged = result.isNotEmpty ? result[last].merge(newItem) : null;
          if (merged != null) {
            result[last] = merged;
          } else {
            result.add(newItem);
          }
        }
      } else {
        mapFrom--;
      }
      return null;
    }, items.length, 0);
    return Branch(result.reversed.toList(), events);
  }

  static List<Item> cutOffEvents(List<Item> items, int count) {
    var remaining = count;
    int? cutPoint;
    Branch.iterate(items, (item, index) {
      if (item.selection != null && (remaining-- == 0)) {
        cutPoint = index;
        return false;
      }
      return null;
    });
    return items.sublist(cutPoint!);
  }
}

import '../model/model.dart';
import 'plugin.dart';
import 'selection.dart';
import 'transaction.dart';

export 'plugin.dart';
export 'selection.dart';
export 'transaction.dart';
export 'view.dart';

class FieldDescription {
  final String name;
  final Object? Function(EditorStateConfig config, EditorState instance) init;
  final Object? Function(Transaction transaction, Object? value, EditorState oldState, EditorState newState) apply;

  FieldDescription(this.name, this.init, this.apply);

  static FieldDescription fromPlugin(Plugin plugin) {
    final field = plugin.spec.state!;
    return FieldDescription(
      plugin.key,
      (config, instance) => field.init(config, instance),
      (transaction, value, oldState, newState) => field.apply(transaction, value, oldState, newState),
    );
  }

  static final List<FieldDescription> baseFields = [
    FieldDescription(
      'doc',
      (config, instance) => config.doc ?? config.schema!.topNodeType.createAndFill(),
      (transaction, value, oldState, newState) => transaction.doc,
    ),
    FieldDescription(
      'selection',
      (config, instance) => config.selection ?? Selection.atStart(instance.doc),
      (transaction, value, oldState, newState) => transaction.selection,
    ),
    FieldDescription(
      'storedMarks',
      (config, instance) => config.storedMarks,
      (transaction, value, oldState, newState) {
        final selection = newState.selection;
        return selection is TextSelection && selection.resolvedCursor != null ? transaction.storedMarks : null;
      },
    ),
    FieldDescription(
      'scrollToSelection',
      (config, instance) => 0,
      (transaction, value, oldState, newState) => transaction.scrolledIntoView ? (value as int) + 1 : value,
    ),
  ];
}

class Configuration {
  final Schema schema;
  final List<FieldDescription> fields;
  final List<Plugin> plugins = [];
  final Map<String, Plugin> pluginsByKey = {};

  Configuration(this.schema, [List<Plugin>? plugins]) : fields = List.of(FieldDescription.baseFields) {
    if (plugins != null) {
      for (final plugin in plugins) {
        if (pluginsByKey.containsKey(plugin.key)) {
          throw RangeError('Adding different instances of a keyed plugin (${plugin.key})');
        }
        this.plugins.add(plugin);
        pluginsByKey[plugin.key] = plugin;
        if (plugin.spec.state != null) fields.add(FieldDescription.fromPlugin(plugin));
      }
    }
  }
}

class EditorStateConfig {
  final Schema? schema;
  final Node? doc;
  final Selection? selection;
  final List<Mark>? storedMarks;
  final List<Plugin>? plugins;

  const EditorStateConfig({this.schema, this.doc, this.selection, this.storedMarks, this.plugins});
}

class EditorState {
  final Configuration config;
  final Map<String, Object?> values = {};

  EditorState(this.config);

  Node get doc => values['doc'] as Node;

  Selection get selection => values['selection'] as Selection;

  List<Mark>? get storedMarks => values['storedMarks'] as List<Mark>?;

  int get scrollToSelection => values['scrollToSelection'] as int;

  Object? fieldValue(String name) => values[name];

  Schema get schema => config.schema;

  List<Plugin> get plugins => config.plugins;

  EditorState apply(Transaction transaction) => applyTransaction(transaction).state;

  bool filterTransaction(Transaction transaction, [int ignore = -1]) {
    for (var index = 0; index < config.plugins.length; index++) {
      if (index == ignore) continue;
      final plugin = config.plugins[index];
      final filter = plugin.spec.filterTransaction;
      if (filter != null && !filter(transaction, this)) return false;
    }
    return true;
  }

  ({EditorState state, List<Transaction> transactions}) applyTransaction(Transaction rootTransaction) {
    if (!filterTransaction(rootTransaction)) return (state: this, transactions: const <Transaction>[]);
    final transactions = <Transaction>[rootTransaction];
    var newState = applyInner(rootTransaction);
    List<({EditorState state, int count})>? seen;
    for (;;) {
      var haveNew = false;
      for (var index = 0; index < config.plugins.length; index++) {
        final plugin = config.plugins[index];
        final append = plugin.spec.appendTransaction;
        if (append != null) {
          final count = seen != null ? seen[index].count : 0;
          final oldState = seen != null ? seen[index].state : this;
          final appended = count < transactions.length ? append(count > 0 ? transactions.sublist(count) : transactions, oldState, newState) : null;
          if (appended != null && newState.filterTransaction(appended, index)) {
            appended.setMeta('appendedTransaction', rootTransaction);
            if (seen == null) {
              seen = [];
              for (var other = 0; other < config.plugins.length; other++) {
                seen.add(other < index ? (state: newState, count: transactions.length) : (state: this, count: 0));
              }
            }
            transactions.add(appended);
            newState = newState.applyInner(appended);
            haveNew = true;
          }
          if (seen != null) seen[index] = (state: newState, count: transactions.length);
        }
      }
      if (!haveNew) return (state: newState, transactions: transactions);
    }
  }

  EditorState applyInner(Transaction transaction) {
    if (!transaction.before.eq(doc)) throw RangeError('Applying a mismatched transaction');
    final newInstance = EditorState(config);
    for (final field in config.fields) {
      newInstance.values[field.name] = field.apply(transaction, values[field.name], this, newInstance);
    }
    return newInstance;
  }

  Transaction get transaction => Transaction(this);

  static EditorState create(EditorStateConfig config) {
    final configuration = Configuration(config.doc != null ? config.doc!.type.schema : config.schema!, config.plugins);
    final instance = EditorState(configuration);
    for (final field in configuration.fields) {
      instance.values[field.name] = field.init(config, instance);
    }
    return instance;
  }

  EditorState reconfigure({List<Plugin>? plugins}) {
    final configuration = Configuration(schema, plugins);
    final instance = EditorState(configuration);
    final config = EditorStateConfig(plugins: plugins);
    for (final field in configuration.fields) {
      instance.values[field.name] = values.containsKey(field.name) ? values[field.name] : field.init(config, instance);
    }
    return instance;
  }

  Map<String, Object?> toJson([Map<String, Plugin>? pluginFields]) {
    final result = <String, Object?>{'doc': doc.toJson(), 'selection': selection.toJson()};
    if (storedMarks != null) result['storedMarks'] = [for (final mark in storedMarks!) mark.toJson()];
    if (pluginFields != null) {
      for (final entry in pluginFields.entries) {
        if (entry.key == 'doc' || entry.key == 'selection') {
          throw RangeError('The JSON fields `doc` and `selection` are reserved');
        }
        final plugin = entry.value;
        final field = plugin.spec.state;
        if (field != null && field.serializable) result[entry.key] = field.toJson(values[plugin.key]);
      }
    }
    return result;
  }

  static EditorState fromJson(EditorStateConfig config, Object? json, [Map<String, Plugin>? pluginFields]) {
    if (json is! Map) throw RangeError('Invalid input for EditorState.fromJSON');
    final schema = config.schema;
    if (schema == null) throw RangeError("Required config field 'schema' missing");
    final configuration = Configuration(schema, config.plugins);
    final instance = EditorState(configuration);
    for (final field in configuration.fields) {
      if (field.name == 'doc') {
        instance.values['doc'] = Node.fromJson(schema, json['doc']);
      } else if (field.name == 'selection') {
        instance.values['selection'] = Selection.fromJson(instance.doc, json['selection']);
      } else if (field.name == 'storedMarks') {
        final storedMarks = json['storedMarks'];
        if (storedMarks is List) {
          instance.values['storedMarks'] = [for (final mark in storedMarks) schema.markFromJson(mark)];
        } else {
          instance.values['storedMarks'] = null;
        }
      } else {
        var handled = false;
        if (pluginFields != null) {
          for (final entry in pluginFields.entries) {
            final plugin = entry.value;
            final state = plugin.spec.state;
            if (plugin.key == field.name && state != null && state.deserializable && json.containsKey(entry.key)) {
              instance.values[field.name] = state.fromJson(config, json[entry.key], instance);
              handled = true;
              break;
            }
          }
        }
        if (!handled) instance.values[field.name] = field.init(config, instance);
      }
    }
    return instance;
  }
}

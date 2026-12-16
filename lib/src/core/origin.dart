import '../collaboration/sync.dart';
import '../state/state.dart';

enum ChangeOrigin {
  local,
  remote;

  static const String remoteMeta = 'fotion:remote';

  static bool isRemote(Transaction transaction) => transaction.getMeta(remoteMeta) == true || SyncPlugin.isChangeOrigin(transaction);

  static ChangeOrigin of(Transaction transaction) => isRemote(transaction) ? ChangeOrigin.remote : ChangeOrigin.local;

  static final PluginKey<ChangeOrigin> key = PluginKey<ChangeOrigin>('fotionOrigin');

  static ChangeOrigin last(EditorState state) => key.getState(state) ?? ChangeOrigin.local;

  static Plugin<ChangeOrigin> plugin() {
    return Plugin<ChangeOrigin>(PluginSpec<ChangeOrigin>(
      key: key,
      state: StateField<ChangeOrigin>(
        init: (config, instance) => ChangeOrigin.local,
        apply: (transaction, previous, oldState, newState) => transaction.docChanged ? ChangeOrigin.of(transaction) : previous,
      ),
    ));
  }
}

class EditorMeta {
  static const String init = 'fotion:init';
  static const String allowLocked = 'fotion:allowLocked';
  static const String pinned = 'fotion:pinned';
  static const String popover = 'fotion:popover';
  static const String selectBlock = 'fotion:selectBlock';
  static const String openToggle = 'fotion:openToggle';
  static const String addToHistory = 'addToHistory';
  static const String preventUpdate = 'preventUpdate';
  static const String paste = 'paste';
  static const String uiEvent = 'uiEvent';

  static Transaction inheritHistory(Transaction target, List<Transaction> transactions) {
    if (transactions.isNotEmpty && transactions.first.getMeta(addToHistory) == false) target.setMeta(addToHistory, false);
    return target;
  }
}

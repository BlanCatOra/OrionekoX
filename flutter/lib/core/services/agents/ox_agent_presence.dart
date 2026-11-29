import 'package:flutter/foundation.dart';

import '../attachments/ox_workspace_store.dart';
import 'ox_agent_reading_store.dart';

class OxAgentPresence extends ChangeNotifier {
  OxAgentPresence(this._reading, this._workspace) {
    _reading.addListener(_removeEndedReadings);
    _workspace.addListener(_removeEndedReadings);
  }

  final OxAgentReadingStore _reading;
  final OxWorkspaceStore _workspace;
  final _readings = <Object, OxAgentReadingItem>{};
  bool _disposed = false;

  OxAgentReadingItem? readingFor(String agentId) {
    OxAgentReadingItem? current;
    for (final reading in _readings.values) {
      if (reading.agentId == agentId) current = reading;
    }
    return current;
  }

  void beginReading(Object operation, OxAgentReadingItem item) {
    if (_disposed || !_reading.isReading(item)) return;
    final previous = _readings[operation];
    if (previous?.id == item.id && previous?.agentId == item.agentId) return;
    _readings.remove(operation);
    _readings[operation] = item;
    notifyListeners();
  }

  void end(Object operation) {
    if (_disposed || _readings.remove(operation) == null) return;
    notifyListeners();
  }

  void _removeEndedReadings() {
    final before = _readings.length;
    _readings.removeWhere((_, item) => !_reading.isReading(item));
    if (before != _readings.length) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _workspace.removeListener(_removeEndedReadings);
    _reading.removeListener(_removeEndedReadings);
    _readings.clear();
    super.dispose();
  }
}

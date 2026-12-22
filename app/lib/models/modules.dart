/// Welche Bereiche der Server anbietet (Kern + aktive Plugins), aus `/api/modules`.
class AppModules {
  final Set<String> enabled;
  final Map<String, String> pluginFor;

  /// Areas an admin hid for the whole family. Older servers do not send any.
  final Set<String> hidden;

  const AppModules({required this.enabled, this.pluginFor = const {}, this.hidden = const {}});

  /// Areas that can be hidden, in the order of the admin screen.
  static const hideable = ['meals', 'reminders', 'birthdays', 'timetable', 'stars'];

  /// Ohne Antwort vom Server: alles zeigen (die Bereiche melden selbst „nicht eingerichtet“).
  static const all = AppModules(enabled: {
    'today', 'reminders', 'meals', 'tasks', 'calendar', 'shopping', 'books', 'weather', 'meal_source',
  });

  bool has(String module) => enabled.contains(module);

  /// Whether the family uses an area (one of [hideable]).
  bool shows(String area) => !hidden.contains(area);

  factory AppModules.fromJson(Map<String, dynamic> json) {
    final mods = (json['modules'] as Map?)?.cast<String, dynamic>() ?? const {};
    final enabled = <String>{};
    final plugins = <String, String>{};
    mods.forEach((key, value) {
      if (value is Map && value['enabled'] == true) {
        enabled.add(key);
        if (value['plugin'] is String) plugins[key] = value['plugin'] as String;
      }
    });
    final hidden = json['hidden'];
    return AppModules(
      enabled: enabled,
      pluginFor: plugins,
      hidden: {if (hidden is List) ...hidden.whereType<String>().where(hideable.contains)},
    );
  }
}

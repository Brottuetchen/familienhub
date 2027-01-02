import 'dart:convert';

import 'package:http/http.dart' as http;

import '../l10n/l10n.dart';
import 'demo_data.dart';
import 'demo_themes.dart';

/// Stand-in for the server in the browser demo: answers the app's requests from [DemoData] in memory.
///
/// It is an [http.Client], so the app runs unchanged on top of it and never contacts a hub. Answers have the shape of
/// the real API (recorded from the backend). What needs a real server says so with status 501.
class DemoBackend extends http.BaseClient {
  DemoBackend({DateTime Function()? clock}) : _now = clock ?? DateTime.now {
    data = DemoData(_now());
  }

  final DateTime Function() _now;
  late final DemoData data;

  DateTime get _today => demoDay(_now(), 0);
  Json get _me => data.people.first;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final segments = request.url.pathSegments.where((s) => s.isNotEmpty).toList();
    final api = segments.indexOf('api'); // the demo may live below a sub-path
    final raw = request is http.Request && request.body.isNotEmpty ? jsonDecode(request.body) : null;
    var status = 200;
    Object? body;
    try {
      body = _answer(request.method, segments.sublist(api + 1), request.url.queryParameters, raw is Json ? raw : const {}, raw);
    } on _DemoError catch (e) {
      status = e.status;
      body = {'detail': e.detail};
    }
    final bytes = utf8.encode(jsonEncode(body));
    return http.StreamedResponse(Stream.value(bytes), status,
        contentLength: bytes.length, request: request, headers: const {'content-type': 'application/json; charset=utf-8'});
  }

  Object? _answer(String method, List<String> path, Map<String, String> q, Json b, Object? raw) => switch ((method, path)) {
        // Session: every name and password opens the demo
        (_, ['health']) => {'status': 'online', 'app': 'Familienhub', 'version': 'demo', 'features': const {'oidc': false, 'push': false}},
        ('POST', ['auth', 'login']) || ('POST', ['auth', 'refresh']) =>
          {'access_token': 'demo', 'refresh_token': 'demo', 'token_type': 'bearer', 'user': _user},
        ('POST', ['auth', 'logout']) || ('POST', ['client-errors']) => {'status': 'ok'},
        ('GET', ['auth', 'me']) => _user,
        ('GET', ['auth', 'people']) => data.people,
        ('GET', ['auth', 'api-tokens']) => const [],
        ('PATCH', ['me', 'profile']) => _saveProfile(b),
        ('GET', ['modules']) => {
            'modules': {
              for (final m in const ['today', 'reminders', 'meals', 'tasks', 'calendar', 'shopping'])
                m: const {'enabled': true, 'plugin': null},
            },
            'hidden': const [],
            'plugins': const [],
          },
        ('GET', ['themes']) => {'items': jsonDecode(demoThemes)},

        // Today
        ('GET', ['today']) => _todayData(),
        ('GET', ['me', 'today-layout']) => _todayLayout(),
        ('PUT', ['me', 'today-layout']) => _setTodayLayout(b['cards'] as List),
        ('DELETE', ['me', 'today-layout']) => _setTodayLayout(null),
        ('GET', ['house', 'controls']) => _ok(data.houseControls),
        ('POST', ['house', 'actions']) => _houseAction(b),

        // Tasks
        ('GET', ['tasks']) => {..._ok(_tasks(q['view'] ?? 'mine').map(_taskOut).toList()), 'providers': const {}},
        ('POST', ['tasks']) => _createTask(b),
        ('GET', ['tasks', 'providers']) => _items(const [
            {'id': 'hub_tasks', 'name': DemoText('Aufgaben im Hub', 'Tasks in the hub'), 'account': '$alex:hub', 'configured': true},
          ]),
        ('GET', ['tasks', 'me', 'place']) => const {
            'place': 'hub_tasks', 'explicit': null, 'auto': 'hub_tasks',
            'options': [{'id': 'hub_tasks', 'name': DemoText('Aufgaben im Hub', 'Tasks in the hub'), 'available': true}],
          },
        ('GET', ['tasks', 'place', _]) => const {'place': 'hub_tasks'},
        ('GET', ['tasks', 'me', 'caldav']) => throw const _DemoError(404, 'No CalDAV account configured'),
        ('GET', ['tasks', 'lists']) => const {'status': 'not_configured', 'error': null, 'lists': []},
        ('GET', ['tasks', 'me', 'task-lists']) => const [],
        ('POST', ['tasks', final uid, 'complete']) => _completeTask(uid),
        ('PATCH', ['tasks', final uid]) when uid != 'me' => _taskOut(_find(data.tasks, uid, 'uid')
          ..addAll({...b, if (b['due'] is String) 'due': DateTime.parse(b['due'] as String)})),
        ('DELETE', ['tasks', final uid]) when uid != 'me' => _remove(data.tasks, uid, 'uid'),

        // Shopping
        ('GET', ['shopping']) => {'status': 'ok', 'error': null, 'groups': [{'key': 'manual', 'entity': 'hub', 'items': _shopping()}]},
        ('GET', ['shopping', 'recent']) => [for (final i in data.shopping) if (i['status'] == 'completed') i['summary']],
        ('POST', ['shopping']) => _shoppingAdded(_addToShopping([b['item'] as Object])),
        ('PATCH', ['shopping', final uid]) => _setBought(uid, b['done'] == true),
        ('DELETE', ['shopping', final uid]) => _remove(data.shopping, uid, 'uid'),

        // Template lists and named lists
        ('GET', ['templates']) => _items(data.templates.map(_templateOut).toList()),
        ('POST', ['templates']) => _saveTemplate(null, b),
        ('POST', ['templates', 'from-shopping']) => _saveTemplate(null, {
            'name': b['name'],
            'items': [for (final i in _shopping()) if (i['status'] != 'completed') {'name': i['summary'], 'note': ''}],
          }),
        ('PUT', ['templates', final id]) => _saveTemplate(id, b),
        ('DELETE', ['templates', final id]) => _remove(data.templates, id),
        ('POST', ['templates', final id, 'apply', final target]) => _applyTemplate(id, target, b),
        ('GET', ['lists']) => _items([
            for (final l in data.lists)
              if (l['kind'] == q['kind'] && (l['assignee_id'] == null || l['assignee_id'] == alex)) _listOut(l),
          ]),
        ('POST', ['lists']) => _listOut(_added(data.lists, data.list(b['kind'] as String, b['name'] as Object, const [], assignee: b['assignee_id'] as int?))),
        ('GET', ['lists', final id]) => _listOut(_find(data.lists, id)),
        ('PATCH', ['lists', final id]) => _listOut(_find(data.lists, id)..addAll(b)),
        ('DELETE', ['lists', final id]) => _remove(data.lists, id),
        ('POST', ['lists', final id, 'items']) => _addListItem(_find(data.lists, id), b),
        ('PATCH', ['lists', final id, 'items', final item]) => _patchListItem(_find(data.lists, id), item, b),

        // Meals and recipes
        ('GET', ['meals']) => _mealWeek(q['week']!),
        ('POST', ['meals', 'plan']) => _planMeal(b),
        ('POST', ['meals', 'shopping-list']) => _mealsToShopping(q),
        ('DELETE', ['meals', final id]) => _remove(data.meals, id),
        ('GET', ['recipe-sources']) => const [],
        ('GET', ['recipe-sources', 'book']) => const {'source': null, 'name': null, 'status': 'ok', 'error': null, 'items': []},
        ('GET', ['recipe-sources', 'hub', 'recipes', final id]) => _recipeDetails(_find(data.recipes, id)),
        ('GET', ['recipes']) => [
            for (final r in data.recipes)
              if ('${r['title']} ${r['tags'] ?? ''}'.toLowerCase().contains((q['q'] ?? '').toLowerCase())) r,
          ],
        ('GET', ['recipes', final id]) => _find(data.recipes, id),
        ('POST', ['recipes']) => _saveRecipe(null, b),
        ('PUT', ['recipes', final id]) => _saveRecipe(id, b),
        ('DELETE', ['recipes', final id]) => _deleteRecipe(id),
        ('POST', ['recipes', final id, 'shopping']) => {'added': _recipeToShopping(_find(data.recipes, id))},

        // Calendar and reminders
        ('GET', ['calendar', 'calendars']) => _calendars(),
        ('GET', ['calendar', 'events']) => _eventsOut(_day(q['start']) ?? _today, int.parse(q['days'] ?? '14')),
        ('POST', ['calendar', 'events']) => _eventOut(_added(data.events, {'id': data.nextId(), 'location': null, 'notes': null, 'recurrence': 'none', ..._eventBody(b)})),
        ('PUT', ['calendar', 'events', final id]) => _eventOut(_find(data.events, id)..addAll(_eventBody(b))),
        ('DELETE', ['calendar', 'events', final id]) => _remove(data.events, id),
        ('GET', ['calendar', 'me', 'reminders']) => {'calendar_on_phone': data.calendarOnPhone},
        ('PUT', ['calendar', 'me', 'reminders']) => {'calendar_on_phone': data.calendarOnPhone = b['calendar_on_phone'] == true},
        ('GET', ['reminders']) => [for (final r in data.reminders) if (r['completed'] != true) _reminderOut(r)],
        ('POST', ['reminders']) => _createReminder(b),
        ('POST', ['reminders', final id, 'snooze']) => _snooze(_find(data.reminders, id), b['minutes'] as int),
        ('PATCH', ['reminders', final id]) => _completeReminder(_find(data.reminders, id)),

        // Birthdays
        ('GET', ['birthdays']) => _birthdays(),
        ('POST', ['birthdays']) => _birthdayOut(_added(data.birthdays, {'id': data.nextId(), ...b})),
        ('PUT', ['birthdays', final id]) => _birthdayOut(_find(data.birthdays, id)..addAll(b)),
        ('DELETE', ['birthdays', final id]) => _remove(data.birthdays, id),
        ('GET', ['birthdays', final id, 'gifts']) => [for (final g in data.gifts) if ('${g['birthday_id']}' == id) g],
        ('POST', ['birthdays', final id, 'gifts']) =>
          _added(data.gifts, {'id': data.nextId(), 'birthday_id': int.parse(id), 'link': null, ...b, 'done': false, 'created_by': alex}),
        ('PATCH', ['birthdays', _, 'gifts', final gift]) => _find(data.gifts, gift)..addAll(b),
        ('DELETE', ['birthdays', _, 'gifts', final gift]) => _remove(data.gifts, gift),

        // Kids mode
        ('GET', ['stars', 'me']) => {..._starAccount(alex), 'enabled': true, 'next_reward': null, 'pending': _starsPendingCount()},
        ('GET', ['stars', 'settings']) => {'confirm_tasks': data.confirmTasks},
        ('PUT', ['stars', 'settings']) => {'confirm_tasks': data.confirmTasks = b['confirm_tasks'] == true},
        ('GET', ['stars', 'rewards']) => _items(data.rewards),
        ('POST', ['stars', 'rewards']) => _added(data.rewards, {'id': data.nextId(), 'active': true, 'action': null, ...b}),
        ('PATCH', ['stars', 'rewards', final id]) => _find(data.rewards, id)..addAll(b),
        ('GET', ['stars', 'reward-actions']) => _items(const []),
        ('GET', ['stars', 'people']) => _items([{'id': mia, 'name': 'Mia', 'role': 'child', ..._starAccount(mia)}]),
        ('GET', ['stars', 'pending']) => {
            'requests': _named(data.starRequests.where((r) => r['status'] == 'pending')),
            'awards': _named(data.starEntries.where((e) => e['status'] == 'pending')),
          },
        ('GET', ['stars', 'ledger']) => _items(_named(data.starEntries.where((e) => '${e['user_id']}' == (q['user_id'] ?? '$alex')))),
        ('POST', ['stars', 'adjust']) => _adjustStars(b),
        ('POST', ['stars', 'requests']) => throw const _DemoError(409, DemoText('Nicht genug Sterne', 'Not enough stars')), // Alex has none
        ('POST', ['stars', 'requests', final id, final decision]) => _decideRequest(_find(data.starRequests, id), decision),
        ('POST', ['stars', 'ledger', final id, final decision]) => _decideEntry(_find(data.starEntries, id), decision),

        // Timetable
        ('GET', ['timetable', 'children']) => const [{'id': mia, 'name': 'Mia'}],
        ('GET', ['timetable']) => {
            'child': const {'id': mia, 'name': 'Mia'},
            'entries': data.lessons,
            'settings': {'ab_reference': _date(data.abReference), 'holiday_feed': null, 'feeds': const []},
            'current_week': _abWeek(_today),
            'holidays': const [],
            'can_edit': true,
            'plugin': null,
          },
        ('GET', ['timetable', 'week']) => _timetableWeek(_day(q['start'])!),
        ('GET', ['timetable', 'sources']) || ('PUT', ['timetable', 'sources']) => const {
            'children': [{'child_id': mia, 'name': 'Mia', 'plugin_id': null, 'person_id': null}], 'plugins': [],
          },
        ('PUT', ['timetable', 'settings']) => {'ab_reference': _date(data.abReference = _day(b['ab_reference']))},
        ('POST', ['timetable']) => _added(data.lessons, {'id': data.nextId(), 'location': null, 'week': 'all', ...b}),
        ('POST', ['timetable', 'copy-day']) => _copyLessons(
            (l) => l['weekday'] == b['from_weekday'] && l['week'] == b['week'], [for (final d in b['to_weekdays'] as List) {'weekday': d}]),
        ('POST', ['timetable', 'copy-week']) => _copyLessons((l) => l['week'] == b['from_week'], [{'week': b['to_week']}]),
        ('PATCH', ['timetable', final id]) => _find(data.lessons, id)..addAll(b),
        ('DELETE', ['timetable', final id]) => _remove(data.lessons, id),

        // Notifications: the inbox works, real push needs a server
        ('GET', ['me', 'notifications']) => {'unread': _unread, 'items': [for (final n in data.notifications) {...n, 'created_at': _utc(n['created_at'])}]},
        ('POST', ['me', 'notifications', 'read']) => _markRead(b['ids'] as List?),
        ('GET', ['me', 'ntfy']) => const {'available': false, 'server': null, 'enabled': false, 'topic': null, 'subscribe_url': null},
        ('GET', ['push', 'devices']) => const [],
        ('GET', ['push', 'me', 'notification-prefs']) => data.notificationPrefs,
        ('PUT', ['push', 'me', 'notification-prefs']) => data.notificationPrefs = raw as List,
        ('GET', ['plugins', 'personal-settings']) || ('GET', ['plugin-pages']) => _items(const []),
        _ => throw _DemoError(501, l10n.demoNotAvailable),
      };

  // ── Helpers ────────────────────────────────────────────────────────────────

  static String _two(int v) => v.toString().padLeft(2, '0');
  static String? _date(DateTime? d) => d == null ? null : '${d.year}-${_two(d.month)}-${_two(d.day)}';
  static DateTime? _day(Object? raw) => raw is String && raw.length >= 10 ? DateTime.parse(raw.substring(0, 10)) : null;
  static String? _utc(Object? d) => d is DateTime ? d.toUtc().toIso8601String() : null;

  static Json _ok(List<Object?> items) => {'status': 'ok', 'error': null, 'items': items};
  static Json _items(List<Object?> items) => {'items': items};

  static Json _find(List<Json> rows, String id, [String key = 'id']) => rows.firstWhere((r) => '${r[key]}' == id,
      orElse: () => throw const _DemoError(404, DemoText('Nicht gefunden', 'Not found')));

  static Json _added(List<Json> rows, Json row) {
    rows.add(row);
    return row;
  }

  static Json _remove(List<Json> rows, String id, [String key = 'id']) {
    rows.remove(_find(rows, id, key));
    return const {'status': 'ok'};
  }

  /// Next date of a series, or null when it does not repeat.
  static DateTime? _next(DateTime d, Object? recurrence) => switch (recurrence) {
        'daily' => d.copyWith(day: d.day + 1),
        'weekdays' => d.copyWith(day: d.day + (d.weekday >= DateTime.friday ? 8 - d.weekday : 1)),
        'weekly' => d.copyWith(day: d.day + 7),
        'monthly' => d.copyWith(month: d.month + 1),
        'yearly' => d.copyWith(year: d.year + 1),
        _ => null,
      };

  // ── Profile and Today ──────────────────────────────────────────────────────

  Json get _user => {..._me, 'email': 'alex@example.org', 'full_name': 'Alex', 'role': 'partner', 'is_admin': false, 'is_active': true};

  Json _saveProfile(Json b) {
    _me.addAll({
      if (b.containsKey('display_name')) 'display_name': '${b['display_name']}'.isEmpty ? 'Alex' : b['display_name'],
      if (b.containsKey('avatar_color')) 'avatar_color': b['avatar_color'],
    });
    return _user;
  }

  int get _unread => data.notifications.where((n) => n['read'] != true).length;

  Json _markRead(List<dynamic>? ids) {
    for (final n in data.notifications) {
      if (ids == null || ids.contains(n['id'])) n['read'] = true;
    }
    return {'unread': _unread};
  }

  Json _todayData() {
    final today = _today, tomorrow = demoDay(today, 1);
    return {
      'date': _date(today),
      'notifications_unread': _unread,
      'events': [
        for (final e in _eventsOut(today, 1))
          if (e['source'] != 'birthdays') e, // birthdays have their own card
      ],
      // like the server: open, due until today or given to me by name
      'tasks': _ok([
        for (final t in _tasks('mine'))
          if (t['done'] != true && (t['assignee'] == alex || (t['due'] as DateTime?)?.isBefore(tomorrow) == true)) _taskOut(t),
      ]),
      'meals': [for (final m in data.meals) if (m['date'] == today) {'source': 'hub', 'title': _mealTitle(m)}],
      'shopping_open': data.shopping.where((i) => i['status'] != 'completed').length,
      'reminders': [
        for (final r in data.reminders)
          if (r['completed'] != true && r['due_at'] is DateTime && demoDay(r['due_at'] as DateTime, 0) == today)
            {'id': r['id'], 'title': r['title'], 'due': _utc(r['due_at'])},
      ],
      'weather': const {'temperature': 18.4, 'code': 2}, // °C and WMO code, the app names the rest
      'house': _ok(data.houseStates),
      'birthdays': [for (final b in _birthdays()) if ((b['days_until'] as int) <= 30) b],
      'timetable': {
        'status': 'ok',
        'children': [{'child_id': mia, 'name': 'Mia', 'holiday': null, 'entries': _lessonsOn(today)}],
      },
      'plugin_cards': const [],
    };
  }

  Json _todayLayout() => {'cards': data.todayCards, 'source': data.todayCards == null ? 'builtin' : 'user'};

  Json _setTodayLayout(List<dynamic>? cards) {
    data.todayCards = cards;
    return _todayLayout();
  }

  Json _houseAction(Json b) {
    final control = _find(data.houseControls, '${b['entity_id']}', 'entity_id');
    switch (b['action']) {
      case 'turn_on':
        control['state'] = 'on';
      case 'turn_off':
        control['state'] = 'off';
      case 'brightness':
        control.addAll({'state': 'on', 'brightness': b['brightness']});
    }
    return {'accepted': true, 'control': control};
  }

  // ── Tasks ──────────────────────────────────────────────────────────────────

  /// Same rules as the hub's own task list: which open and done tasks a view shows to Alex.
  Iterable<Json> _tasks(String view) => data.tasks.where((t) {
        final shared = identical(t['list'], DemoData.family), by = t['created_by'], to = t['assignee'];
        final mine = shared ? to == alex : (to ?? by) == alex;
        return switch (view) {
          'mine' => mine,
          'for_me' => mine && by != alex,
          'from_me' => by == alex && to != null && to != alex,
          'family' => shared,
          _ => true,
        };
      });

  static Json _taskOut(Json t) => {...t, 'due': _date(t['due'] as DateTime?)};

  Json _createTask(Json b) {
    final rotation = [for (final id in (b['rotation'] as List?) ?? const []) id as int];
    final task = data.task(b['title'] as Object,
        to: b['assignee_id'] as int? ?? rotation.firstOrNull,
        shared: b['list'] == 'family',
        stars: b['stars'] as int? ?? 0,
        notes: b['notes'] as Object? ?? '',
        recurrence: b['recurrence'] as String? ?? 'none',
        rotation: rotation)
      ..addAll({'due': _day(b['due']), 'priority': b['priority']});
    return _taskOut(_added(data.tasks, task));
  }

  Json _completeTask(String uid) {
    final task = _find(data.tasks, uid, 'uid');
    if (task['done'] == true) return _taskOut(task);
    task['done'] = true;
    final rotation = task['rotation'] as List<int>;
    if (rotation.isNotEmpty) {
      // household rotation: the next person's turn appears by itself
      final turn = rotation.indexOf(task['assignee'] as int? ?? rotation.last);
      data.tasks.add({
        ...task,
        'uid': 'task-${data.nextId()}',
        'done': false,
        'assignee': rotation[(turn + 1) % rotation.length],
        'due': _next(task['due'] as DateTime? ?? _today, task['recurrence']),
      });
    }
    return _taskOut(task);
  }

  // ── Shopping, templates, named lists ───────────────────────────────────────

  List<Json> _shopping() => [
        for (final done in const [false, true])
          ...data.shopping.where((i) => (i['status'] == 'completed') == done),
      ];

  /// Adds what is not on the open list yet; returns how many entries are new.
  int _addToShopping(Iterable<Object> names, {Object? recipe}) {
    final open = {for (final i in data.shopping) if (i['status'] != 'completed') '${i['summary']}'.toLowerCase()};
    final fresh = [for (final n in names) if (open.add('$n'.toLowerCase())) n];
    data.shopping.addAll([for (final n in fresh) data.item(n, recipes: [if (recipe != null) recipe])]);
    return fresh.length;
  }

  static Json _shoppingAdded(int count) => {'status': 'ok', 'added': count};

  Json _setBought(String uid, bool done) {
    _find(data.shopping, uid, 'uid')['status'] = done ? 'completed' : 'needs_action';
    return const {'status': 'ok'};
  }

  static Json _templateOut(Json t) => {...t, 'item_count': (t['items'] as List).length};

  Json _saveTemplate(String? id, Json b) {
    final row = id == null ? _added(data.templates, {'id': data.nextId()}) : _find(data.templates, id);
    row.addAll({
      'name': b['name'],
      'items': [for (final i in (b['items'] as List).cast<Json>()) {'id': data.nextId(), 'name': i['name'], 'note': i['note'] ?? ''}],
    });
    return _templateOut(row);
  }

  Json _applyTemplate(String id, String target, Json b) {
    final wanted = b['item_ids'] as List?;
    final names = <Object>[
      for (final i in (_find(data.templates, id)['items'] as List).cast<Json>())
        if (wanted == null || wanted.contains(i['id'])) '${i['note']}'.isEmpty ? i['name'] as Object : '${i['name']} (${i['note']})',
    ];
    switch (target) {
      case 'shopping':
        final added = _addToShopping(names);
        return {'status': 'ok', 'added': added, 'skipped': names.length - added, 'failed': 0};
      case 'tasks':
        data.tasks.addAll([for (final n in names) data.task(n, shared: b['list'] == 'family')]);
        return {'status': 'ok', 'created': names.length, 'failed': 0};
      default:
        return _listOut(_added(data.lists, data.list(b['kind'] as String, b['name'] as Object, names, assignee: b['assignee_id'] as int?)));
    }
  }

  static Json _listItemOut(Json list, Json item) =>
      {...item, 'assignee_id': item['assignee_id'] ?? list['assignee_id'], 'own_assignee': item['assignee_id'] != null};

  static Json _listOut(Json l) => {
        ...l,
        'mine': l['assignee_id'] == null || l['assignee_id'] == alex,
        'items': [for (final i in (l['items'] as List).cast<Json>()) _listItemOut(l, i)],
      };

  Json _addListItem(Json list, Json b) =>
      _listItemOut(list, _added(list['items'] as List<Json>, data.listItem(b['summary'] as Object, assignee: b['assignee_id'] as int?)));

  Json _patchListItem(Json list, String item, Json b) => _listItemOut(list, _find(list['items'] as List<Json>, item)..addAll(b));

  // ── Meals ──────────────────────────────────────────────────────────────────

  Json? _recipeOf(Json meal) => data.recipes.where((r) => r['id'] == meal['recipe_id']).firstOrNull;

  Object _mealTitle(Json meal) => (meal['custom_title'] ?? _recipeOf(meal)?['title'] ?? '') as Object;

  Json _mealWeek(String isoWeek) {
    final parts = isoWeek.split('-W');
    final jan4 = DateTime(int.parse(parts[0]), 1, 4); // always in week 1
    final monday = demoDay(jan4, 1 - jan4.weekday + (int.parse(parts[1]) - 1) * 7);
    return {
      'status': 'ok',
      'error': null,
      'days': [
        for (var i = 0; i < 7; i++)
          {
            'date': _date(demoDay(monday, i)),
            'entries': [
              for (final m in data.meals)
                if (m['date'] == demoDay(monday, i))
                  {
                    'id': m['id'],
                    'meal_type': m['meal_type'],
                    'recipe_id': m['recipe_id'],
                    'title': _mealTitle(m),
                    'minutes': _recipeOf(m)?['prep_minutes'],
                    'source': 'hub',
                  },
            ],
          },
      ],
    };
  }

  Json _planMeal(Json b) {
    final meal = _added(data.meals, {
      'id': data.nextId(),
      'date': _day(b['date']),
      'meal_type': b['meal_type'],
      'recipe_id': b['recipe_id'],
      'custom_title': b['custom_title'],
    });
    return {'id': meal['id'], 'date': b['date'], 'meal_type': b['meal_type']};
  }

  Json _mealsToShopping(Map<String, String> q) {
    final from = _day(q['start']) ?? _today, to = _day(q['end']) ?? demoDay(from, 6);
    var added = 0;
    for (final m in data.meals) {
      final day = m['date'] as DateTime, recipe = _recipeOf(m);
      if (recipe != null && !day.isBefore(from) && !day.isAfter(to)) added += _recipeToShopping(recipe);
    }
    return {'added': added, 'sources': const []};
  }

  int _recipeToShopping(Json recipe) =>
      _addToShopping((recipe['ingredients'] as List).cast<Object>(), recipe: recipe['title'] as Object);

  static Json _recipeDetails(Json r) => {
        'status': 'ok',
        'error': null,
        'id': '${r['id']}',
        'source': 'hub',
        'title': r['title'],
        'image': null,
        'minutes': r['prep_minutes'],
        'servings': r['servings'],
        'ingredients': r['ingredients'],
        'steps': [for (final line in '${r['instructions'] ?? ''}'.split('\n')) if (line.trim().isNotEmpty) line.trim()],
        'url': null,
      };

  Json _saveRecipe(String? id, Json b) {
    const empty = {'description': null, 'instructions': null, 'prep_minutes': null, 'tags': null, 'source_url': null, 'image_url': null};
    return (id == null ? _added(data.recipes, {'id': data.nextId()}) : _find(data.recipes, id))..addAll({...empty, ...b});
  }

  Json _deleteRecipe(String id) {
    data.meals.removeWhere((m) => '${m['recipe_id']}' == id);
    return _remove(data.recipes, id);
  }

  // ── Calendar, reminders, birthdays ─────────────────────────────────────────

  static const _calendarNames = {
    DemoData.hubCalendar: DemoText('Familie', 'Family'),
    DemoData.binCalendar: DemoText('Müllabfuhr', 'Bin collection'),
    DemoData.birthdayCalendar: DemoText('Geburtstage', 'Birthdays'),
  };

  static String _sourceOf(String calendar) => calendar.split(':').first;

  static List<Json> _calendars() => [
        for (final MapEntry(key: id, value: name) in _calendarNames.entries)
          {
            'id': id,
            'name': name,
            'source': _sourceOf(id),
            'color': null,
            'writable': id == DemoData.hubCalendar,
            'family': id == DemoData.hubCalendar,
          },
      ];

  static Json _eventBody(Json b) => {
        ...b,
        for (final key in const ['start', 'end'])
          key: b['all_day'] == true ? _day(b[key]) : DateTime.parse(b[key] as String).toLocal(),
        for (final key in const ['location', 'notes'])
          if (b[key] == '') key: null,
        'calendar_id': DemoData.hubCalendar, // the only one that can be written to
      };

  static Json _eventOut(Json e, [DateTime? start]) {
    final from = start ?? e['start'] as DateTime;
    final to = from.add((e['end'] as DateTime).difference(e['start'] as DateTime));
    final allDay = e['all_day'] == true, calendar = e['calendar_id'] as String;
    String out(DateTime d) => allDay ? _date(d)! : '${_date(d)}T${_two(d.hour)}:${_two(d.minute)}:00';
    return {...e, 'start': out(from), 'end': out(to), 'calendar': _calendarNames[calendar], 'source': _sourceOf(calendar)};
  }

  /// Events that touch the [days] days from [from] on, with every occurrence of a series.
  List<Json> _eventsOut(DateTime from, int days) {
    final until = demoDay(from, days);
    final found = <(DateTime, Json)>[];
    for (final e in data.events) {
      final length = (e['end'] as DateTime).difference(e['start'] as DateTime);
      for (DateTime? at = e['start'] as DateTime; at != null && at.isBefore(until); at = _next(at, e['recurrence'])) {
        if (at.add(length).isAfter(from) || !at.isBefore(from)) found.add((at, _eventOut(e, at)));
      }
    }
    for (final b in data.birthdays) {
      for (var year = from.year; year <= until.year; year++) {
        final day = DateTime(year, b['month'] as int, b['day'] as int);
        if (day.isBefore(from) || !day.isBefore(until)) continue;
        found.add((day, {
          'id': 'birthday-${b['id']}-${_date(day)}',
          'title': b['name'],
          'start': _date(day),
          'end': _date(demoDay(day, 1)),
          'all_day': true,
          'recurrence': 'yearly',
          'calendar': _calendarNames[DemoData.birthdayCalendar],
          'calendar_id': DemoData.birthdayCalendar,
          'source': _sourceOf(DemoData.birthdayCalendar),
        }));
      }
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final (_, e) in found) e];
  }

  static Json _reminderOut(Json r) => {...r, 'due_at': _utc(r['due_at'])};

  Json _createReminder(Json b) {
    final due = b['due_at'] == null ? null : DateTime.parse(b['due_at'] as String).toLocal();
    return _reminderOut(_added(data.reminders,
        data.reminder(b['title'] as Object, due, shared: b['for_family'] == true, recurrence: b['recurrence'] as String? ?? 'none')));
  }

  Json _snooze(Json r, int minutes) => _reminderOut(r..['due_at'] = _now().add(Duration(minutes: minutes)));

  Json _completeReminder(Json r) {
    final due = r['due_at'] as DateTime?;
    final next = due == null ? null : _next(due, r['recurrence']);
    return _reminderOut(r..addAll(next == null ? {'completed': true} : {'due_at': next}));
  }

  List<Json> _birthdays() =>
      [for (final b in data.birthdays) _birthdayOut(b)]..sort((a, b) => (a['days_until'] as int).compareTo(b['days_until'] as int));

  Json _birthdayOut(Json b) {
    final today = _today;
    var next = DateTime(today.year, b['month'] as int, b['day'] as int);
    if (next.isBefore(today)) next = DateTime(today.year + 1, next.month, next.day);
    final year = b['year'] as int?;
    return {
      ...b,
      'is_you': b['user_id'] == alex,
      'gift_count': data.gifts.where((g) => g['birthday_id'] == b['id'] && g['done'] != true).length,
      'next_date': _date(next),
      'days_until': (next.difference(today).inHours / 24).round(), // summer time: a day can have 23 hours
      'turns': year == null ? null : next.year - year,
    };
  }

  // ── Kids mode ──────────────────────────────────────────────────────────────

  Json _starAccount(int user) {
    final balance = data.stars[user] ?? 0;
    final reserved = [
      for (final r in data.starRequests)
        if (r['user_id'] == user && r['status'] == 'pending') r['price'] as int,
    ].fold(0, (a, b) => a + b);
    return {'balance': balance, 'reserved': reserved, 'available': balance - reserved};
  }

  Json _starsPendingCount() {
    final requests = data.starRequests.where((r) => r['status'] == 'pending').length;
    final awards = data.starEntries.where((e) => e['status'] == 'pending').length;
    return {'requests': requests, 'awards': awards, 'total': requests + awards};
  }

  List<Json> _named(Iterable<Json> rows) => [
        for (final r in rows) {...r, 'user_name': _find(data.people, '${r['user_id']}')['display_name']},
      ];

  void _book(int user, int delta) => data.stars[user] = (data.stars[user] ?? 0) + delta;

  Json _adjustStars(Json b) {
    final user = b['user_id'] as int, delta = b['delta'] as int;
    if ((_starAccount(user)['available'] as int) + delta < 0) {
      throw const _DemoError(409, DemoText('Nicht genug Sterne', 'Not enough stars'));
    }
    _book(user, delta);
    data.starEntries.insert(0, data.starEntry(user, delta, 'adjust', b['title'] as Object));
    return _starAccount(user);
  }

  Json _decideRequest(Json request, String decision) {
    request['status'] = switch (decision) { 'approve' => 'approved', 'decline' => 'declined', _ => 'cancelled' };
    if (decision == 'approve') {
      final user = request['user_id'] as int, price = request['price'] as int;
      _book(user, -price);
      data.starEntries.insert(0, data.starEntry(user, -price, 'reward', request['title'] as Object));
    }
    return request;
  }

  Json _decideEntry(Json entry, String decision) {
    entry['status'] = decision == 'confirm' ? 'confirmed' : 'rejected';
    if (decision == 'confirm') _book(entry['user_id'] as int, entry['delta'] as int);
    return entry;
  }

  // ── Timetable ──────────────────────────────────────────────────────────────

  static DateTime _monday(DateTime d) => demoDay(d, 1 - d.weekday);

  /// `a`, `b` or null without A/B weeks.
  String? _abWeek(DateTime day) {
    final reference = data.abReference;
    if (reference == null) return null;
    final weeks = (_monday(day).difference(_monday(reference)).inHours / (24 * 7)).round();
    return weeks.isEven ? 'a' : 'b';
  }

  List<Json> _lessonsOn(DateTime day) => [
        for (final l in data.lessons)
          if (l['weekday'] == day.weekday - 1 && (l['week'] == 'all' || l['week'] == _abWeek(day)))
            {...l, 'date': _date(day), 'status': 'normal', 'note': null, 'teacher': null, 'period': null, 'source': 'manual'},
      ]..sort((a, b) => '${a['start']}'.compareTo('${b['start']}'));

  Json _timetableWeek(DateTime start) {
    final monday = _monday(start);
    return {
      'child': const {'id': mia, 'name': 'Mia'},
      'start': _date(monday),
      'week': _abWeek(monday),
      'plugin': null,
      'days': [
        for (var i = 0; i < 7; i++)
          {
            'date': _date(demoDay(monday, i)),
            'weekday': i,
            'source': 'manual',
            'holiday': null,
            'entries': _lessonsOn(demoDay(monday, i)),
          },
      ],
    };
  }

  Json _copyLessons(bool Function(Json) wanted, List<Json> changes) {
    final copies = [
      for (final change in changes)
        for (final l in data.lessons.where(wanted)) {...l, 'id': data.nextId(), ...change},
    ];
    data.lessons.addAll(copies);
    return {'copied': copies.length};
  }
}

class _DemoError implements Exception {
  final int status;
  final Object detail;
  const _DemoError(this.status, this.detail);
}

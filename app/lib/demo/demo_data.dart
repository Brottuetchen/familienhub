/// Made-up family of the browser demo. Nothing here is real household data.
/// No emojis: Flutter would load a font for them from Google.
library;

import '../l10n/l10n.dart';

typedef Json = Map<String, dynamic>;

/// A text of the demo family in German and English. `jsonEncode` calls [toJson], so the data follows the
/// app language, even when the visitor switches it later.
class DemoText {
  final String de;
  final String en;
  const DemoText(this.de, this.en);

  String toJson() => toString();

  @override
  String toString() => appLanguage == 'de' ? de : en;
}

const _t = DemoText.new;

const alex = 1, sam = 2, mia = 3; // the visitor is Alex

/// Calendar day [offset] days from [now], without a time.
DateTime demoDay(DateTime now, int offset, [int hour = 0, int minute = 0]) =>
    DateTime(now.year, now.month, now.day + offset, hour, minute);

/// Everything the demo hub knows. Dates are relative to the start, so the demo never looks abandoned.
class DemoData {
  final DateTime start;
  int _lastId = 1000;

  DemoData(this.start);

  int nextId() => ++_lastId;

  final List<Json> people = [
    {'id': alex, 'username': 'alex', 'display_name': 'Alex', 'avatar_color': '#E07A5F', 'avatar_url': null},
    {'id': sam, 'username': 'sam', 'display_name': 'Sam', 'avatar_color': '#3D85C6', 'avatar_url': null},
    {'id': mia, 'username': 'mia', 'display_name': 'Mia', 'avatar_color': '#81B29A', 'avatar_url': null},
  ];

  static const family = {'name': DemoText('Familie', 'Family'), 'kind': 'family'};
  static const personal = {'name': DemoText('Persönlich', 'Personal'), 'kind': 'personal'};

  Json task(Object title, {int by = alex, int? to, bool shared = false, int? due, int stars = 0, Object notes = '',
          String recurrence = 'none', List<int> rotation = const []}) =>
      {
        'uid': 'task-${nextId()}',
        'title': title,
        'notes': notes,
        'due': due == null ? null : demoDay(start, due),
        'priority': null,
        'done': false,
        'list': shared ? family : personal,
        'created_by': by,
        'assignee': to,
        'recurrence': recurrence,
        'rotation': rotation,
        'habitica': false,
        'etag': null,
        'provider': 'hub_tasks',
        'account': '$alex:hub',
        if (stars > 0) 'stars': stars,
      };

  late final List<Json> tasks = [
    task(_t('Müll rausbringen', 'Take out the bins'),
        shared: true, to: alex, due: 0, recurrence: 'weekly', rotation: [alex, sam]),
    task(_t('Geschenk für Oma besorgen', 'Buy a present for Grandma'),
        by: sam, to: alex, due: 1, notes: _t('Sie wünscht sich ein Kochbuch.', 'She would like a cookbook.')),
    task(_t('Zahnarzttermin ausmachen', 'Book a dentist appointment'), due: 0),
    task(_t('Fahrrad zur Werkstatt', 'Bike to the repair shop'), due: 3),
    task(_t('Hausaufgaben Mathe', 'Maths homework'), to: mia, due: 1, stars: 2),
    task(_t('Zimmer aufräumen', 'Tidy your room'), to: mia, due: 2, stars: 5),
    task(_t('Steuerunterlagen sortieren', 'Sort the tax papers'), to: sam, due: 6),
    task(_t('Pflanzen gießen', 'Water the plants'), shared: true, by: sam),
    task(_t('Altpapier entsorgen', 'Recycle old paper'), shared: true, due: 5),
  ];

  late final List<Json> shopping = [
    for (final name in const [
      DemoText('Milch', 'Milk'),
      DemoText('Brot', 'Bread'),
      DemoText('Äpfel', 'Apples'),
      DemoText('Kaffee', 'Coffee'),
      DemoText('Spülmittel', 'Washing-up liquid'),
    ])
      item(name),
    item(const DemoText('1 Packung Lasagneplatten', '1 pack of lasagne sheets'), recipes: [recipes.first['title'] as Object]),
    item(const DemoText('2 Zucchini', '2 courgettes'), recipes: [recipes.first['title'] as Object]),
    item(const DemoText('Butter', 'Butter'), done: true),
    item(const DemoText('Joghurt', 'Yoghurt'), done: true),
  ];

  Json item(Object summary, {bool done = false, List<Object> recipes = const []}) =>
      {'uid': '${nextId()}', 'summary': summary, 'status': done ? 'completed' : 'needs_action', 'recipes': recipes};

  Json recipe(int id, Object title, int minutes, List<Object> ingredients, Object instructions, Object tags) => {
        'id': id,
        'title': title,
        'description': null,
        'ingredients': ingredients,
        'instructions': instructions,
        'servings': 4,
        'prep_minutes': minutes,
        'tags': tags,
        'source_url': null,
        'image_url': null,
      };

  late final List<Json> recipes = [
    recipe(1, _t('Gemüselasagne', 'Vegetable lasagne'), 60, [
      _t('1 Packung Lasagneplatten', '1 pack of lasagne sheets'),
      _t('2 Zucchini', '2 courgettes'),
      _t('800 g passierte Tomaten', '800 g passata'),
      _t('200 g geriebener Käse', '200 g grated cheese'),
    ], _t('Zucchini würfeln und mit den Tomaten köcheln.\nAbwechselnd mit den Platten schichten.\nMit Käse 35 Minuten bei 190 °C backen.',
        'Dice the courgettes and simmer them with the passata.\nLayer with the sheets.\nTop with cheese and bake at 190 °C for 35 minutes.'), _t('vegetarisch', 'vegetarian')),
    recipe(2, _t('Linsensuppe', 'Lentil soup'), 35, [
      _t('250 g rote Linsen', '250 g red lentils'),
      _t('2 Karotten', '2 carrots'),
      _t('1 Zwiebel', '1 onion'),
      _t('1 l Gemüsebrühe', '1 l vegetable stock'),
    ], _t('Gemüse klein schneiden und anbraten.\nLinsen und Brühe dazugeben, 20 Minuten kochen.',
        'Chop and fry the vegetables.\nAdd lentils and stock, cook for 20 minutes.'), _t('Suppe, schnell', 'soup, quick')),
    recipe(3, _t('Pfannkuchen', 'Pancakes'), 25, [
      _t('250 g Mehl', '250 g flour'),
      _t('3 Eier', '3 eggs'),
      _t('500 ml Milch', '500 ml milk'),
    ], _t('Alles verrühren und 10 Minuten ruhen lassen.\nIn wenig Butter ausbacken.',
        'Whisk everything and rest for 10 minutes.\nFry in a little butter.'), _t('Kinder', 'kids')),
  ];

  /// Hub meal plan: recipe entries for some days, plain titles for others.
  late final List<Json> meals = [
    for (final (offset, recipeId, title) in <(int, int?, Object?)>[
      (-2, null, _t('Reste-Essen', 'Leftovers')),
      (-1, null, _t('Ofengemüse mit Feta', 'Roast vegetables with feta')),
      (0, 1, null),
      (1, 2, null),
      (2, 3, null),
      (3, null, _t('Pizza-Abend', 'Pizza night')),
      (5, null, _t('Kartoffelsuppe', 'Potato soup')),
    ])
      {'id': nextId(), 'date': demoDay(start, offset), 'meal_type': 'dinner', 'recipe_id': recipeId, 'custom_title': title},
  ];

  static const hubCalendar = 'hub', binCalendar = 'ics:bins', birthdayCalendar = 'birthdays';

  Json event(Object title, DateTime from, DateTime to,
          {bool allDay = false, String calendar = hubCalendar, String recurrence = 'none', Object? location, int? alarm}) =>
      {
        'id': nextId(),
        'title': title,
        'start': from,
        'end': to,
        'all_day': allDay,
        'location': location,
        'notes': null,
        'recurrence': recurrence,
        'alarm_minutes': alarm,
        'calendar_id': calendar,
      };

  late final List<Json> events = [
    event(_t('Schwimmkurs Mia', 'Swimming lesson Mia'), demoDay(start, 0, 16), demoDay(start, 0, 17),
        recurrence: 'weekly', location: _t('Hallenbad', 'Indoor pool')),
    event(_t('Kaffee mit den Nachbarn', 'Coffee with the neighbours'), demoDay(start, 0, 18, 30), demoDay(start, 0, 20)),
    event(_t('Elternabend', 'Parents\' evening'), demoDay(start, 1, 19, 30), demoDay(start, 1, 21), alarm: 60),
    event(_t('Zahnarzt', 'Dentist'), demoDay(start, 3, 8, 30), demoDay(start, 3, 9, 30), alarm: 30),
    event(_t('Ausflug zu den Großeltern', 'Trip to the grandparents'), demoDay(start, 9), demoDay(start, 12), allDay: true),
    event(_t('Restmüll', 'General waste'), demoDay(start, 1), demoDay(start, 2),
        allDay: true, calendar: binCalendar, recurrence: 'weekly'),
    event(_t('Papiertonne', 'Paper bin'), demoDay(start, 5), demoDay(start, 6),
        allDay: true, calendar: binCalendar, recurrence: 'monthly'),
  ];

  late final List<Json> reminders = [
    reminder(_t('Turnbeutel einpacken', 'Pack the gym bag'), demoDay(start, start.hour < 20 ? 0 : 1, 20),
        shared: true, recurrence: 'weekly'),
    reminder(_t('Paket einwerfen', 'Post the parcel'), null),
  ];

  Json reminder(Object title, DateTime? due, {bool shared = false, String recurrence = 'none'}) => {
        'id': nextId(),
        'title': title,
        'notes': null,
        'due_at': due,
        'priority': 'info',
        'recurrence': recurrence,
        'completed': false,
        'source': 'user',
        'for_family': shared,
        'fire_on': due == null ? 'arrival' : 'time',
        'created_by': alex,
      };

  late final List<Json> birthdays = [
    birthday(_t('Oma', 'Grandma'), 4, 1955),
    birthday('Mia', 47, start.year - 9, user: mia),
    birthday(_t('Hochzeitstag', 'Wedding anniversary'), 120, start.year - 12, kind: 'anniversary'),
  ];

  Json birthday(Object name, int offset, int year, {int? user, String kind = 'birthday'}) {
    final day = demoDay(start, offset);
    return {
      'id': nextId(),
      'name': name,
      'kind': kind,
      'month': day.month,
      'day': day.day,
      'year': year,
      'user_id': user,
      'remind_days_before': 7,
    };
  }

  late final List<Json> gifts = [
    {'id': nextId(), 'birthday_id': birthdays[0]['id'], 'text': _t('Kochbuch', 'Cookbook'), 'link': null, 'done': false, 'created_by': alex},
    {'id': nextId(), 'birthday_id': birthdays[1]['id'], 'text': _t('Taucherbrille', 'Diving goggles'), 'link': null, 'done': false, 'created_by': sam},
  ];

  // Kids mode: Mia saves stars and has asked for a reward
  final Map<int, int> stars = {mia: 34};
  bool confirmTasks = true;
  late final List<Json> rewards = [
    {'id': nextId(), 'title': _t('Kinoabend', 'Cinema evening'), 'price': 30, 'active': true, 'action': null},
    {'id': nextId(), 'title': _t('Länger aufbleiben', 'Stay up late'), 'price': 10, 'active': true, 'action': null},
    {'id': nextId(), 'title': _t('Freizeitpark', 'Theme park'), 'price': 150, 'active': true, 'action': null},
  ];
  late final List<Json> starRequests = [
    {'id': nextId(), 'user_id': mia, 'reward_id': rewards[1]['id'], 'title': rewards[1]['title'], 'price': 10, 'status': 'pending'},
  ];
  late final List<Json> starEntries = [
    starEntry(mia, 3, 'task', _t('Tisch gedeckt', 'Set the table'), status: 'pending'),
    starEntry(mia, 5, 'task', _t('Spülmaschine ausgeräumt', 'Emptied the dishwasher')),
    starEntry(mia, 4, 'adjust', _t('Extra-Lob von Sam', 'Extra praise from Sam')),
  ];

  Json starEntry(int user, int delta, String kind, Object title, {String status = 'confirmed'}) =>
      {'id': nextId(), 'user_id': user, 'delta': delta, 'kind': kind, 'status': status, 'title': title};

  // Weekday 0 = Monday
  late final List<Json> lessons = [
    for (var day = 0; day < 5; day++)
      for (final (slot, subject) in _subjects[day].indexed)
        lesson(day, _slots[slot].$1, _slots[slot].$2, subject, 'school', location: slot == 3 ? null : 'R 1${day + 1}'),
    lesson(1, '16:00', '17:00', _t('Flöte', 'Recorder'), 'music'),
    lesson(3, '15:30', '17:00', _t('Fußball', 'Football'), 'sport', location: _t('Sportplatz', 'Sports ground')),
  ];

  static const _slots = [('08:00', '08:45'), ('08:50', '09:35'), ('09:55', '10:40'), ('10:45', '11:30')];
  static const _subjects = [
    [DemoText('Deutsch', 'English'), DemoText('Mathe', 'Maths'), DemoText('Sachkunde', 'Science'), DemoText('Sport', 'PE')],
    [DemoText('Mathe', 'Maths'), DemoText('Deutsch', 'English'), DemoText('Kunst', 'Art')],
    [DemoText('Deutsch', 'English'), DemoText('Musik', 'Music'), DemoText('Mathe', 'Maths'), DemoText('Religion', 'RE')],
    [DemoText('Sachkunde', 'Science'), DemoText('Mathe', 'Maths'), DemoText('Deutsch', 'English')],
    [DemoText('Mathe', 'Maths'), DemoText('Deutsch', 'English'), DemoText('Kunst', 'Art'), DemoText('Sport', 'PE')],
  ];

  Json lesson(int weekday, String from, String to, Object title, String kind, {String week = 'all', Object? location}) => {
        'id': nextId(),
        'child_id': mia,
        'weekday': weekday,
        'week': week,
        'start': from,
        'end': to,
        'title': title,
        'kind': kind,
        'location': location,
      };

  DateTime? abReference;

  late final List<Json> templates = [
    template(_t('Packliste Urlaub', 'Holiday packing list'), const [
      DemoText('Badesachen', 'Swimwear'),
      DemoText('Sonnencreme', 'Sun cream'),
      DemoText('Ladekabel', 'Charging cables'),
      DemoText('Reiseapotheke', 'First-aid kit'),
    ]),
    template(_t('Wocheneinkauf', 'Weekly shopping'), const [
      DemoText('Milch', 'Milk'),
      DemoText('Eier', 'Eggs'),
      DemoText('Nudeln', 'Pasta'),
    ]),
  ];

  Json template(Object name, List<Object> items) => {
        'id': nextId(),
        'name': name,
        'items': [for (final i in items) {'id': nextId(), 'name': i, 'note': ''}],
      };

  late final List<Json> lists = [
    list('shopping', _t('Baumarkt', 'DIY store'), const [
      DemoText('Dübel', 'Wall plugs'),
      DemoText('Wandfarbe', 'Wall paint'),
    ]),
    list('tasks', _t('Kindergeburtstag', 'Birthday party'), const [
      DemoText('Einladungen verschicken', 'Send invitations'),
      DemoText('Kuchen backen', 'Bake a cake'),
      DemoText('Schatzsuche vorbereiten', 'Prepare a treasure hunt'),
    ]),
  ];

  Json list(String kind, Object name, List<Object> items, {int? assignee}) => {
        'id': nextId(),
        'kind': kind,
        'name': name,
        'assignee_id': assignee,
        'items': [for (final i in items) listItem(i)],
      };

  Json listItem(Object summary, {int? assignee}) =>
      {'id': '${nextId()}', 'summary': summary, 'note': '', 'done': false, 'assignee_id': assignee};

  late final List<Json> notifications = [
    notification('stars', '/stars', _t('Belohnung gewünscht', 'Reward requested'),
        _t('Mia: Länger aufbleiben (10 Sterne)', 'Mia: Stay up late (10 stars)'), const Duration(minutes: 25)),
    notification('task_assigned', '/tasks?view=for_me', _t('Neue Aufgabe für dich', 'New task for you'),
        _t('Sam: Geschenk für Oma besorgen', 'Sam: Buy a present for Grandma'), const Duration(hours: 3)),
    notification('house', '/today', _t('Waschmaschine', 'Washing machine'), _t('Das Programm ist fertig.', 'The programme has finished.'),
        const Duration(hours: 5), read: true),
  ];

  Json notification(String category, String route, Object title, Object body, Duration age, {bool read = false}) => {
        'id': nextId(),
        'title': title,
        'body': body,
        'category': category,
        'route': route,
        'source': 'hub',
        'created_at': start.subtract(age),
        'read': read,
        'pushed': true,
      };

  final List<Json> houseStates = [
    {'entity_id': 'sensor.washer', 'name': _t('Waschmaschine', 'Washing machine'), 'state': _t('fertig', 'done'), 'unit': null},
    {'entity_id': 'sensor.living_temp', 'name': _t('Wohnzimmer', 'Living room'), 'state': '21.5', 'unit': '°C'},
  ];
  final List<Json> houseControls = [
    {'entity_id': 'light.kitchen', 'name': _t('Küche', 'Kitchen'), 'state': 'on', 'actions': ['turn_on', 'turn_off', 'brightness'], 'brightness': 180},
    {'entity_id': 'light.garden', 'name': _t('Garten', 'Garden'), 'state': 'off', 'actions': ['turn_on', 'turn_off'], 'brightness': null},
    {'entity_id': 'switch.coffee', 'name': _t('Kaffeemaschine', 'Coffee machine'), 'state': 'off', 'actions': ['turn_on', 'turn_off'], 'brightness': null},
  ];

  List<dynamic>? todayCards; // own arrangement of Today, null = built-in
  List<dynamic> notificationPrefs = const [];
  bool calendarOnPhone = false;
}

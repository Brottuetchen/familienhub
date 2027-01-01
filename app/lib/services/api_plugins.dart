part of 'api_client.dart';

/// What plugins offer every person: their own settings and the pages they serve (docs/plugins.md).
mixin PluginUserApi on ApiClientBase {
  Future<List<PersonalPlugin>> personalPlugins() async =>
      PersonalPlugin.listFromJson(await _send('GET', '/api/plugins/personal-settings'));

  /// Saves the sent values. A secret that stays empty keeps the stored one. Returns the form as it is now.
  Future<PersonalPlugin> savePersonalSettings(String pluginId, Map<String, String> values) async =>
      PersonalPlugin.fromJson(await _send('PUT', '/api/plugins/${Uri.encodeComponent(pluginId)}/personal-settings',
          body: {'values': values}) as Map<String, dynamic>);

  Future<ConnectionResult> testPersonalSettings(String pluginId, Map<String, String> values) async =>
      ConnectionResult.fromJson(await _send(
          'POST', '/api/plugins/${Uri.encodeComponent(pluginId)}/personal-settings/test',
          body: {'values': values}) as Map<String, dynamic>);

  Future<List<PluginPageInfo>> pluginPages() async => PluginPageInfo.listFromJson(await _send('GET', '/api/plugin-pages'));

  /// A fresh short-lived address of the page, ready to open in a browser (with the hub's address in front).
  Future<Uri> pluginPageLink(String pluginId, String pageId, {String path = ''}) async {
    final json = await _send(
        'POST', '/api/plugin-pages/${Uri.encodeComponent(pluginId)}/${Uri.encodeComponent(pageId)}/link',
        body: {'path': path}) as Map<String, dynamic>;
    final base = await store.baseUrl() ?? '';
    return Uri.parse('$base${json['url']}');
  }

  static String _cardPath(String plugin, [String? card]) =>
      '/api/plugin-cards/${Uri.encodeComponent(plugin)}${card == null ? '' : '/${Uri.encodeComponent(card)}'}';

  /// The Today cards of one plugin as they are now.
  Future<List<PluginCardData>> pluginCards(String plugin) async =>
      PluginCardData.listFromJson((await _send('GET', _cardPath(plugin)) as Map<String, dynamic>)['items']);

  /// Moves the switch of a card. Returns the plugin's cards afterwards.
  Future<List<PluginCardData>> switchPluginCard(String plugin, String card, bool on) async =>
      PluginCardData.listFromJson((await _send('POST', '${_cardPath(plugin, card)}/switch', body: {'on': on})
          as Map<String, dynamic>)['items']);

  /// The pictures of a card's camera, one JPEG after the other, until the listener leaves. It ends or fails when the
  /// connection does; connecting again is up to the listener.
  Stream<Uint8List> pluginCardLive(String plugin, String card) {
    final left = Completer<void>();
    StreamSubscription<Uint8List>? frames;
    late final StreamController<Uint8List> out;
    Future<void> connect() async {
      try {
        final res = await _open('${_cardPath(plugin, card)}/live', left.future);
        if (res.statusCode == 401) await _send('GET', _cardPath(plugin)); // renews the session for the next attempt
        if (res.statusCode != 200) throw ApiException(res.statusCode, '');
        if (left.isCompleted) return;
        frames = jpegFrames(res.stream).listen(out.add, onError: out.addError, onDone: out.close);
      } catch (e, s) {
        if (left.isCompleted) return;
        out.addError(e, s);
        await out.close();
      }
    }

    out = StreamController(
      onListen: connect,
      onCancel: () {
        left.complete(); // closes the connection even if no picture comes any more
        frames?.cancel().ignore();
      },
    );
    return out.stream;
  }
}

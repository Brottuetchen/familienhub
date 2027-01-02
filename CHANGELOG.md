# Changelog

All notable changes per release. Versions follow the Git tags (`v1.2.0` → image `ghcr.io/brottuetchen/familienhub:1.2.0`).

## [Unreleased]

### Added
- **Mealie keeps the recipe book.** With Mealie connected as a recipe source, the recipe book lists its recipes next to the hub's own, to open, plan and put on the shopping list. See [recipe import](docs/recipe-import.md#with-mealie).

### Changed
- With Mealie connected, new recipes and recipes imported from a link are stored in Mealie instead of the hub, with picture and amounts that can be scaled. Recipes already in the hub stay there.

### Fixed
- Meals planned in Mealie were missing on "Today".
- The number of servings of Mealie recipes was missing in the app.
- Headings inside Mealie's preparation steps ran into the first sentence.
- Mealie's ingredients were worded in English grammar ("400 g Möhre"); they follow the language of the app now.
- Recipes imported from some pages, such as chefkoch.de, had no picture. Notes in double brackets have one pair again.

## [1.2.0]

Plugin cards with a switch and a moving picture, photos that open large inside the app, and a menu at the bottom on upright tablets.

### Added
- **Plugin cards that do something.** A card on "Today" can have a switch and show a camera as a moving picture. See [Plugins](docs/plugins.md#cards-that-do-something).
- On a tablet that hangs or stands upright the menu is at the bottom, like on a phone.
- "Today" refreshes itself every five minutes while it stays open.
- `AI-DECLARATION.md`: how AI was used to build the project.

### Changed
- Tapping a photo on a card (such as "On this day" from Immich) shows it large in the app instead of sending you to the photo server, where you would have to sign in. The way there is a small button.
- "Today" has no task filter (*Today, Mine, For me, Family*) any more. All tasks with these views are under *Tasks*, as before.

### Fixed
- Photos on a card (such as "On this day" from Immich) were cut to a flat strip, often without the faces. The whole photo is shown now.
- On a PC the pictures of a swipeable card (such as "On this day" from Immich) could not be pulled with the mouse, so only the first one was visible.
- The weather was fetched but never shown. It now stands below the greeting on "Today" (*Administration → Plugins & access → Weather* sets the place).
- On the day the clocks go forward, "tomorrow" was called "today".
- Some dates in the English app were written the German way ("3. Jan").

### Under the hood
- Ready for more languages: English is the template for translations, missing texts appear in English instead of German, dates follow the language, and the server answers in English if it does not know a language. See [translations](docs/translations.md).

### Upgrading
1. Download a backup in Administration first.
2. `docker compose pull && docker compose up -d` (that follows `:latest`), or pin this release: `FAMILIENHUB_VERSION=1.2.0 docker compose pull && FAMILIENHUB_VERSION=1.2.0 docker compose up -d`
3. No database changes since 1.1.1 and no new settings.
4. The web app updates with the server image. Install the Android APK or iOS IPA of this release as well if you want the new cards and the photo view on your phone; 1.1.1 keeps working without them.

## [1.1.1]

The web app no longer loads fonts from Google. Three more corrections, and a demo to try the app before installing it.

### Added
- **Demo in the browser.** <https://brottuetchen.github.io/familienhub/demo/> shows the app with a made-up family: tick off tasks, plan meals, approve stars. It runs entirely in the visitor's browser, needs no server and starts fresh on every visit.

### Fixed
- Web app: showing an emoji (or Chinese, Arabic and other scripts) loaded a font from Google. The hub now brings these fonts along (about 21 MB more in the image).
- Creating a named list for someone else, or handing one over, worked but showed an error.
- The profile said "managed by Authentik" even on hubs without an identity provider.
- Web app: after opening it from a notification or an OIDC sign-in, the browser's back button did nothing. It goes back one screen again.

### Upgrading
1. Download a backup in Administration first.
2. `docker compose pull && docker compose up -d` (that follows `:latest`), or pin this release: `FAMILIENHUB_VERSION=1.1.1 docker compose pull && FAMILIENHUB_VERSION=1.1.1 docker compose up -d`
3. No database changes since 1.1.0 and no new settings.
4. The web app updates with the server image. The Android APK and iOS IPA of this release are optional: 1.1.0 keeps working.

## [1.1.0]

Faster opening, a tidier settings screen, access keys with limited rights, and plugins that can bring their own pages.

### Added
- **Access keys with limited rights.** When you create a key you choose voice assistant, read only, full access, or single areas with read or write (`api:<area>:read|write`). See [access keys](docs/voice-assistant.md#scopes-for-the-normal-api).
- **Plugin pages.** A plugin can serve its own pages (`pages` in the manifest and the `page()` hook): HTML, scripts, images, audio and video. They are listed under *More* and open inside the app, on the web as well, through a signed link that is valid for 15 minutes. A notification can open such a page with the route `/plugin-page/<plugin>/<page>`.
- **Personal plugin settings.** Plugins can ask every person for settings of their own (`personal_settings` in the manifest), under *More → Settings → My connections*. Secrets are stored encrypted. Plugins read them with `get_personal_setting(user_id, key)` and can test them with `test_personal_settings`.
- **Cards open their plugin's page.** Tapping a plugin card on "Today" opens the plugin's page inside the app (`page`, or automatically if the plugin has exactly one page).
- **Picture cards.** A plugin card on "Today" can carry up to ten pictures that you swipe through (`slides`).
- **Forgotten passwords.** An admin creates a one-time code for a person (*Administration → Family & roles → Reset password*); with it they choose a new password, and their other devices are signed out. If the only admin is locked out: `docker compose exec familienhub python -m scripts.reset_password <username>`.
- **Hide unused areas.** Under *Administration → Areas* an admin hides the meal plan, reminders, birthdays, timetable or stars for the whole family. They disappear from the tab bar, *More* and "Today"; nothing is deleted.
- Named lists show up in the shopping and task overview, with the person filter on that screen.

### Changed
- **Settings have their own screen.** *More → Settings* holds profile, notifications and devices, appearance, accounts and connections. *Administration* is grouped under headings, and themes are managed there. Where your tasks are stored has its own entry.
- A named list is one line: name, person, and a menu to add, assign, rename or delete. Items are not numbered.
- A list assigned to a person stays private. Others see only the items assigned to them.
- Habitica tasks show up under *Mine* without ticking each one in the account screen.
- The home greeting shrinks so the name stays on one line. The task filter stays on its own row.

### Faster
- Opening the app after a break shows the saved content at once. The access token lives for 30 minutes, and an expired one locked the saved content until everything was loaded again; the app now renews it first.
- "Today", tasks and calendar need far fewer requests to the CalDAV server: one for the list of all calendars (before: three per calendar) and none for calendars that have not changed (`getctag`). Calendars that did change are read side by side.
- Cookidoo's daily new login no longer holds up "Today": after one second the last known plan is shown.
- Weather is kept for ten minutes and survives a short outage of the weather service.
- The house card costs a third of the CPU time per refresh (shared TLS context for all connectors).
- Requests to a CalDAV server end after 30 seconds. Plugin cards that take longer than 1.5 seconds are logged.

### Fixed
- The invite text linked to `/downloads/` for the Android app even if the hub serves no APK. It now links to the GitHub release in that case.
- An installed plugin with a yes/no or number setting failed to load after a restart, and updating it was refused.
- A plugin page with many pictures could use up all database connections and freeze the server.
- A server built from `main` (`:edge`) is no longer told to update to the version it already has.
- Closing a plugin page stops its audio and video: the page gets a `familienhub:close` event and is unloaded.

### Under the hood
- Current versions of the server libraries; test tools are no longer part of the image. Unused code from the project's beginnings is gone.
- Log names start with `familienhub.` everywhere.

### Upgrading
1. Download a backup in Administration first.
2. `docker compose pull && docker compose up -d` (that follows `:latest`), or pin this release: `FAMILIENHUB_VERSION=1.1.0 docker compose pull && FAMILIENHUB_VERSION=1.1.0 docker compose up -d`
3. Startup adds the table `plugin_user_settings`; coming from 1.0.0 also the tables for named lists. No new settings.
4. Install the new Android APK or iOS IPA from this release. The web app updates with the server image.

## [1.0.1]

Patch release, published as server image only. The apps for it are part of 1.1.0.

### Added
- Move a calendar event into another writable calendar.
- Named lists for shopping and tasks. A template can become its own list. Assign the list or a single item to a person.

### Fixed
- Meal plan and calendar: next and previous week step by calendar days. A step of seven times 24 hours crossed the autumn clock change and landed on the previous evening, so the view stayed in the same ISO week.

### Upgrading from 1.0.0
1. Download a backup in Administration first.
2. `docker compose pull && docker compose up -d` (that follows `:latest`), or pin this release: `FAMILIENHUB_VERSION=1.0.1 docker compose pull && FAMILIENHUB_VERSION=1.0.1 docker compose up -d`
3. Startup applies the `named_lists` migration. No new settings.
4. Install the new Android APK or iOS IPA from this release. The web app updates with the server image.

## [1.0.0]

First stable release. Functionally this is [1.0.0-beta.4](#100-beta4) plus one fix.

### Fixed
- Today layout: half-width tiles work with every theme. The half/full toggle is always shown; themes without `layout: bento` no longer drop the half flag.

### Upgrading from 1.0.0-beta.4
1. Download a backup in Administration first.
2. `docker compose pull && docker compose up -d` (that follows `:latest`), or pin this release: `FAMILIENHUB_VERSION=1.0.0 docker compose pull && FAMILIENHUB_VERSION=1.0.0 docker compose up -d`
3. No database migrations and no new settings.

## [1.0.0-beta.4]

Home Assistant sidebar support, a documentation website, a wiki and the groundwork for more languages.

### New
- **Run under a sub-path / Home Assistant ingress:** the hub works behind a path prefix, from the `X-Ingress-Path` header of Home Assistant or a fixed `ROOT_PATH`. Direct access on the port works as before. With this release the [Home Assistant add-on](https://github.com/Brottuetchen/familienhub-ha-addon) can show Familienhub in the HA sidebar. See [Home Assistant](docs/home-assistant.md). (#28)
- **Documentation website:** https://brottuetchen.github.io/familienhub/ (#26)
- **Wiki** with German how-tos, FAQ and troubleshooting: https://github.com/Brottuetchen/familienhub/wiki
- **Translations:** the language picker is built from the available languages, so a new language only needs an `app_<code>.arb` file. A CI check guards the translation files. Translating through Weblate is being set up. See [translations](docs/translations.md). (#25)

### Fixed
- Bottom navigation: labels no longer wrap mid-word with wide theme fonts or large text. (#29)

### Upgrading from 1.0.0-beta.3
1. Download a backup in Administration first.
2. `FAMILIENHUB_VERSION=1.0.0-beta.4 docker compose pull && FAMILIENHUB_VERSION=1.0.0-beta.4 docker compose up -d`
3. No database migrations. New optional settings, all off by default: `ROOT_PATH`, `TRUST_INGRESS_HEADER`, `INGRESS_PROXY_IPS`. See [`.env.example`](.env.example).

## [1.0.0-beta.3]

Plugins can now do much more, and the store lists the first seven official plugins.

### New
- **Seven official plugins** in *Administration → Store*. Each asks for its addresses and credentials during installation and has a connection test. See the [store](https://github.com/Brottuetchen/familienhub-store#currently-listed).
  - **Immich:** "On this day" photos on the Today screen.
  - **WebUntis:** the children's timetable, with a push for cancellations and substitutions.
  - **Screen time:** internet time as a reward. Unlocks a device on a Fritz!Box, AdGuard Home or Pi-hole and locks it again.
  - **DWD:** official weather warnings and the pollen forecast, with a push for warnings.
  - **Departures:** the next departures at your stop, with delays and walking time.
  - **Grocy:** Grocy as the shopping list, expiring stock on Today.
  - **Tandoor:** Tandoor as a recipe source next to Cookidoo.
- **Plugin extension points:** plugins can add Today cards, calendars, scheduled jobs, push notifications, reward actions ("unlock internet for 30 minutes"), a shopping list, a recipe source and a timetable. See [plugins](docs/plugins.md).
- **Connection test while installing:** a plugin can check the entered values before they are saved.

### Fixed
- The server could freeze under load because signing in blocked the event loop. (#36)
- Create person: usernames with capital letters are accepted (stored in lower case), an invalid username is explained, and the fields no longer overlap.
- `min_hub_version` compares pre-releases correctly. Hubs still on 1.0.0-beta.2 list the new plugins anyway; installed there, the plugins stay inactive and say that they need 1.0.0-beta.3.

### Upgrading from 1.0.0-beta.2
1. Download a backup in Administration first.
2. `FAMILIENHUB_VERSION=1.0.0-beta.3 docker compose pull && FAMILIENHUB_VERSION=1.0.0-beta.3 docker compose up -d`
3. Three new database migrations run on start. No new settings.

## [1.0.0-beta.2]

The second public beta: eleven new features. The first public installs also brought a few fixes.

### New
- **Plugin and theme store** under *Administration → Store*: browse reviewed themes and plugins with screenshots and install or update them with one click. Admins can add their own GitHub sources, marked "Not reviewed". The [store](https://github.com/Brottuetchen/familienhub-store) launches with the eleven gallery themes. See [store](docs/store.md). (#7)
- **Customisable Today screen:** everyone arranges their own cards (order, show or hide, half or full width), and the admin sets a family default. (#6)
- **Backup and restore** in Administration: download, stored backups, optional nightly backups. A restore checks the backup and saves the current state first. See [getting started](docs/getting-started.md). (#14)
- **Update notice:** Administration shows when a newer release is available, with the update command. It can be switched off. (#15)
- **Recipe import from a link:** paste a recipe page and check the recipe before it is saved to the recipe book. The web app can also be a share target. See [recipe import](docs/recipe-import.md). (#16)
- **Kids mode:** stars for tasks, rewards that parents approve, optional confirmation of completed tasks. See [kids mode](docs/kids-mode.md). (#17)
- **Birthdays and anniversaries** with age, a calendar of their own, a Today card, reminders and gift ideas the birthday person cannot see. See [birthdays](docs/birthdays.md). (#18)
- **Timetable for children** with A/B weeks and school holidays from a calendar subscription. See [timetable](docs/timetable.md). (#19)
- **Template lists** such as packing lists and weekly shopping, for the shopping list or as tasks. See [templates](docs/templates.md). (#20)
- **Voice assistant:** voice endpoints and a ready-made Home Assistant Assist configuration ("Put milk on the shopping list"). See [voice assistant](docs/voice-assistant.md). (#21)
- **Home Assistant add-on** (experimental) in its own repository: [familienhub-ha-addon](https://github.com/Brottuetchen/familienhub-ha-addon).

### Fixed
- Setup wizard: weather and CalDAV were always ticked and listed as connected. Every service can now be unticked, and only ticked services stay on.
- The meal week strip on Today no longer overflows with large text. (#8)

### Changed
- README, German README and roadmap rewritten. Screenshots are current, in light and dark. (#10)
- API keys created in the app for assistants are limited to the voice endpoints. Existing keys keep working as before.

### Upgrading from 1.0.0-beta.1
1. Download a backup or copy your database first. Backup and restore arrive with this release, so beta.1 has no backup button yet.
2. `FAMILIENHUB_VERSION=1.0.0-beta.2 docker compose pull && FAMILIENHUB_VERSION=1.0.0-beta.2 docker compose up -d`
3. The database migrations run on start. Nine new migrations ran without errors from a beta.1 database in testing.
4. New optional settings, all off or with defaults: `BACKUP_AUTO`, `BACKUP_KEEP`, `UPDATE_CHECK`, `UPDATE_CHECK_REPO`, `STORE_INDEX_URL`, `STORE_CACHE_SECONDS`. See [`.env.example`](.env.example).
5. The setup wizard is not re-run. Services that were on before stay on.

## [1.0.0-beta.1]

First public beta.

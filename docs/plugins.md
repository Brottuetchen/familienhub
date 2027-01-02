# Plugins

Familienhub is organised in **areas** (tasks, shopping, calendar, meal planning, documents …). Every area takes its data from **sources**, and every source is a plugin:

- **The hub's own sources** (`hub_tasks`, `hub_shopping`, `hub_calendar`) store data in the hub database. They work without any external service and serve an area whenever nothing else does.
- **Connected services** replace or add to them: several task sources run side by side, calendar sources are merged, and the shopping list has one source.
- **Admins choose** under *Administration → Sources per area* (or in the setup wizard). This is stored as `TASKS_SOURCES`, `CALENDAR_SOURCES` and `SHOPPING_SOURCE`. Without a choice, all active sources are used, or the first active one for single-source areas.
- **Recipe ingredients** (same screen, shopping area; `SHOPPING_RECIPE_INGREDIENTS`): `merge` (default) puts the ingredients of Cookidoo, Mealie and recipe-book recipes onto our shopping list and merges equal ingredients; `source` leaves Cookidoo/Mealie ingredients in the source's own list (Cookidoo's shopping list, where ticking off also counts in Cookidoo; Mealie's recipe import). Recipe-book recipes always go onto our list.

The shipped plugins live in `backend/app/plugins/builtin/`:

| Plugin | Capability | Per-person access |
|---|---|---|
| Tasks / shopping list / family calendar in the hub | tasks, shopping, calendar | – (stored in the hub) |
| CalDAV (Nextcloud, iCloud, Radicale …) | tasks, calendar | own CalDAV account and app password |
| Mealie | meal_planning, meal_source, shopping: search and plan recipes, keeps new and [imported](recipe-import.md#with-mealie) recipes, household meal plan in the week, shopping list | – (household API token) |
| Calendar subscriptions (ICS) | calendar (read-only): school holidays, waste collection, clubs | – (admin adds calendars as a list, each link checked before saving) |
| Habitica | tasks (dailies, habits, rewards) | own Habitica user ID and API key |
| Home Assistant | shopping list, house tiles, Cookidoo meal plan (read) | – (shared, admin chooses entities) |
| Cookidoo | search recipes, plan them, ingredients to the list | – |
| Paperless-ngx | documents, deadlines as reminders | own API token |
| Shelfarr | request e-books and audiobooks | mapped by username |
| Seerr | request movies and shows | own Seerr user (via Jellyfin login) |
| ntfy | push channel, see [ntfy](ntfy.md) | own secret topic |
| Weather (Open-Meteo) | weather on Today | – |

Admins switch plugins on and off and enter credentials under **More → Administration → Plugins & access**. The change applies without a restart, secrets are stored encrypted, and *Test connection* checks reachability. Alternatively, set the same keys as environment variables in `.env`.

More plugins come from GitHub: admins install reviewed ones with one click from the [plugin and theme store](store.md), or any plugin with a link, see [Install a plugin from GitHub](#install-a-plugin-from-github). To write one, see [Write a plugin](#write-a-plugin) and the ready-to-copy [plugin template](https://github.com/Brottuetchen/familienhub/tree/main/examples/plugin-template).

## Install a plugin from GitHub

Admins install, update and remove plugins in the app, no Docker image and no restart needed. It works like installing a theme: you paste a link.

1. **More → Administration → Plugins & access → Install plugin.**
2. **Paste the link** of the plugin's repository, e.g. `https://github.com/<owner>/<repo>`. Links to a branch, tag or folder work too: `https://github.com/<owner>/<repo>/tree/<branch>/<folder>`. Only `github.com` is accepted.
3. **Review.** The hub resolves the link to one exact commit and shows the plugin's name, author, version, repository and commit, description, **the external hosts it contacts** and what it provides. Nothing has been installed yet. Plugins run inside the hub with full access, so only install plugins from sources you know and trust; you confirm that before you can continue.
4. **Fill in the settings.** The form is generated from the plugin's manifest: password fields for secrets, and checks for required values, addresses and numbers. Values you enter are stored encrypted where they are secret and are never shown again.
5. **Install.** It takes a little while (the plugin's dependencies are installed). Then the plugin is active at once, without a restart. If something goes wrong (unreachable GitHub, invalid manifest, a plugin that does not load), nothing is left behind and the app tells you why.

**Update.** *Plugins & access →* the plugin's menu *→ Check for update* checks the same link again. The app shows the old and the new version and prefills the form with the current values; only settings that are new and required need input. Existing values are kept (secrets too: leave the field empty). If the new version does not load, the old one keeps running.

**Remove.** The plugin's menu *→ Remove* switches the plugin off and removes its routes at once, deletes its files and its stored settings (including secrets). Only if a plugin shipped native extension modules (compiled code), Python keeps them in memory until the next restart, and the app says so: `docker compose restart familienhub`.

**What the installer does**, step by step:

1. `POST /api/plugins/inspect`: resolves the link to a commit SHA (GitHub API), reads `familienhub-plugin.json` at exactly that commit and validates it strictly.
2. `POST /api/plugins/install`: reads the manifest at that commit again, validates your settings, downloads the source tarball of **that commit** (max. 10 MB), unpacks it safely into `<DATA_DIR>/plugins/src/<id>-<commit>` (no links, devices, absolute or `..` paths; max. 2000 files, 50 MB unpacked), runs `pip install --target <DATA_DIR>/plugins/site/<id>` for the package, stores the settings (secrets encrypted), records the installation (repository, commit, version, manifest, who and when) and loads the plugin into the running hub.
3. At start-up the hub loads every recorded plugin again. A plugin that fails (files missing, import error) is logged and skipped; the hub keeps running and the plugin list shows the error. Installing the same commit again repairs it.

The installer only talks to `api.github.com`, `raw.githubusercontent.com` and `codeload.github.com` (https, no redirects, timeouts, size limits). The dependency step (`pip`) contacts the Python package index (`pypi.org`, `files.pythonhosted.org`) if the plugin has dependencies or a build backend that is not installed yet.

### For operators

| | |
|---|---|
| `PLUGIN_INSTALL_ENABLED` | `true` by default. `false` hides the install button and refuses inspect and install (HTTP 403). Plugins that are already installed keep loading and can still be removed. |
| `PLUGIN_PIP_ARGS` | Extra arguments for `pip`, e.g. `--index-url https://pypi.example.org/simple` for a mirror, or `--no-index --find-links /wheels` for a hub without internet access. |
| `DATA_DIR` (`/app/data`) | **Must be a persistent volume.** Installed plugins live in `<DATA_DIR>/plugins`, next to the generated `SECRET_KEY`. The default `docker-compose.yml` has it (`familienhub_data`). A compose file without that volume loses the plugin files each time the container is re-created; the database record stays, the plugin shows an error, and installing the same commit again repairs it. The container user (UID 10001) must be able to write there. The install screen warns if the data folder does not look like a volume of its own. |
| Network | The hub needs outbound https to the three GitHub hosts (and to the package index for the dependency step). |
| Reverse proxy | Installing can take a minute or more. Allow long requests for `/api/` (e.g. nginx `proxy_read_timeout 300s`; Nginx Proxy Manager: *Advanced* tab). If the connection is cut, the install may still finish: check the plugin list. |
| GitHub rate limit | Anonymous GitHub API access is limited to 60 requests per hour and IP. Inspect and install use one or two requests each. |
| Backup | Back up the data volume. It holds the plugin code and the key that decrypts stored secrets. |
| Log | Every install, update and removal is written to the log (*Administration → Log*, and the container log) with plugin, version, short commit and person. |

### Security notes

- A plugin is Python code that runs **inside the hub process**: it can read the database, all stored credentials and everything the hub can reach. The installer is **not a sandbox**. Its checks (admin only, one pinned commit, allow-listed hosts, safe unpacking, namespaced and authenticated routes, a settings namespace) prevent accidents and sloppy plugins; they cannot make untrusted code safe.
- Only admins can install, update or remove. Nothing updates by itself: an update is always an explicit action on a commit you have seen.
- The commit is pinned: what you reviewed is what is installed, even if the author pushes new code a minute later. The author's later commits never run unless an admin updates.
- Build scripts of a plugin (`setup.py`, a build backend) run during installation. They get a minimal environment without the hub's `SECRET_KEY`, database URL or other settings.
- The manifest's `hosts` list is information for the review; the hub does not enforce it.

## Write a plugin

A plugin is a small Python project in a GitHub repository. It has a manifest (`familienhub-plugin.json`) that tells the hub what the plugin is and which settings it needs, and a Python package with a `Plugin` class. Admins install it with a link, see above.

**Quick start:** copy [`examples/plugin-template/`](https://github.com/Brottuetchen/familienhub/tree/main/examples/plugin-template) into a new repository and follow its README. The template is a working plugin with one setting, one secret, one endpoint and tests.

### Repository layout

```
my-plugin/                        the repository (or the folder you link to)
├── familienhub-plugin.json       the manifest, in the repository root or in the linked folder
├── pyproject.toml                the Python project: name, version, dependencies, entry point
├── fh_plugin_myservice/          the package (unique name, see below)
│   ├── __init__.py
│   └── plugin.py                 the Plugin class and its router
├── tests/test_plugin.py          tests with respx
└── README.md
```

The `package` field of the manifest points to the folder with `pyproject.toml` (default: the folder of the manifest). One repository can hold several plugins in several folders, each with its own manifest.

**Package name.** Choose a unique top-level package such as `fh_plugin_<id>`. The installer refuses names that are already used by the hub, the standard library or another installed plugin.

### The manifest

`familienhub-plugin.json`, at most 64 KB. It is validated strictly: wrong types, too long values and **unknown fields are rejected**, so a typo shows up at once.

```json
{
  "id": "grocy",
  "name": {"de": "Grocy", "en": "Grocy"},
  "version": "0.1.0",
  "description": {"de": "Vorräte und Einkauf aus Grocy", "en": "Stock and shopping from Grocy"},
  "author": "Your name",
  "homepage": "https://github.com/you/familienhub-plugin-grocy",
  "license": "MIT",
  "min_hub_version": "1.0.0",
  "package": ".",
  "entry_point": "fh_plugin_grocy.plugin:GrocyPlugin",
  "settings": [
    {"key": "GROCY_URL", "label": {"de": "Adresse", "en": "Address"}, "type": "url", "required": true,
     "example": "http://grocy.lan:9283"},
    {"key": "GROCY_API_KEY", "label": "API key", "type": "password", "required": true}
  ],
  "personal_settings": [
    {"key": "GROCY_USER", "label": {"de": "Dein Benutzername", "en": "Your user name"}}
  ],
  "pages": [
    {"id": "stock", "title": {"de": "Vorrat", "en": "Stock"}, "icon": "shopping_cart"}
  ],
  "hosts": ["grocy.lan"],
  "capabilities": ["shopping"]
}
```

| Field | | Meaning |
|---|---|---|
| `id` | required | Unique id: `^[a-z][a-z0-9_]{1,30}$`. It is also the prefix of all settings keys and of the plugin's routes. It must not be the id (or start with the id and `_`) of a built-in plugin, a capability name, or the first word of a core setting (`app`, `database`, `oidc`, `vapid`, `secret`, `hub`, `tasks`, `weather` …). Pick something distinctive. |
| `name` | required | Text, or `{"de": …, "en": …}`; at most 60 characters. |
| `version` | required | `1.2.0`, `0.3.1-beta`: starts with a digit, at most 32 characters. Raise it with every release. |
| `description` | required | Text or `{"de": …, "en": …}`; at most 500 characters. Shown in the review and the plugin list. |
| `author` | required | At most 100 characters. |
| `homepage` | optional | An `https://` address. |
| `license` | optional | e.g. an [SPDX](https://spdx.org/licenses/) id such as `MIT`. |
| `min_hub_version` | optional | The oldest hub version that works, e.g. `1.0.0`. Compared by its numbers, pre-releases included (`1.0.0-beta.2` is older than `1.0.0-beta.3`, which is older than `1.0.0`); edge builds count as newer than the pre-releases of their number. If the hub's own version is not a number (e.g. `dev`), the check is skipped. Installing on an older hub is refused. |
| `package` | optional | Folder with the `pyproject.toml` (or `setup.py`), relative to the manifest, default `.`. No `..`, no absolute path. |
| `entry_point` | required | `module:Class`, e.g. `fh_plugin_grocy.plugin:GrocyPlugin`. The class, or a function that returns a `Plugin`. |
| `settings` | optional | The settings the admin fills in, at most 20, see below. |
| `personal_settings` | optional | Settings every person fills in for themselves (their own account or token), at most 20, same format as `settings`, see [Personal settings](#personal-settings). |
| `pages` | optional | Pages the plugin serves itself, at most 10: `{"id", "title", "icon"}`, see [Plugin pages](#plugin-pages). |
| `hosts` | optional | Host names the plugin contacts (`grocy.lan`, `api.example.org:8443`), without `https://`. Shown to the admin before installing. **Information only, the hub does not enforce it**, so keep it honest. |
| `capabilities` | optional | What the plugin provides, from the list in [Rules](#rules). The class may declare no capability that is not listed here. |

**Settings** are the form the admin sees. Each entry:

| Field | | Meaning |
|---|---|---|
| `key` | required | `^[A-Z][A-Z0-9_]{2,60}$` and **must start with the id in capitals plus `_`** (`GROCY_URL` for id `grocy`). That is how a plugin can never touch a core setting or another plugin's. |
| `label` | required | Text or `{"de": …, "en": …}`; at most 60 characters. |
| `help` | optional | Short hint under the field; text or `{"de": …, "en": …}`; at most 300 characters. |
| `type` | optional | `text` (default), `url` (must start with `http://` or `https://`), `password` (hidden input, always a secret), `number`, `bool` (a switch). |
| `secret` | optional | `true` stores the value encrypted and never shows it again. `type: password` implies it. A secret cannot have a `default`. |
| `required` | optional | Default `true`. A plugin is only *active* when all required settings have a value. A `bool` is never required. |
| `default` | optional | Prefilled and used when the admin leaves the field empty. A string, number or boolean that fits the `type`. |
| `example` | optional | Shown as "e.g. …" below the field. |

Values reach your code as strings through `get_setting("GROCY_URL")`: a `bool` is `"true"` or `"false"`, a `number` is text such as `"5"` or `"2.5"`, convert it yourself.

### The plugin class

```python
# fh_plugin_grocy/plugin.py
import httpx
from fastapi import APIRouter, Depends, Request

from app.core.i18n import request_language
from app.core.logging_config import get_logger
from app.core.security import get_current_user
from app.plugins import Plugin, Setting, get_setting

logger = get_logger("plugin.grocy")
router = APIRouter(prefix="/api/plugins/grocy", tags=["grocy"])   # always /api/plugins/<id>


@router.get("/stock")
async def stock(request: Request, user=Depends(get_current_user)):
    base = str(get_setting("GROCY_URL") or "").rstrip("/")
    if not base:
        return {"status": "not_configured", "error": None, "items": []}
    try:
        async with httpx.AsyncClient(timeout=6) as client:
            r = await client.get(f"{base}/api/stock", headers={"GROCY-API-KEY": get_setting("GROCY_API_KEY") or ""})
        r.raise_for_status()
        items = [{"name": row["product"]["name"]} for row in r.json()]
    except (httpx.HTTPError, ValueError, KeyError, TypeError):
        logger.warning("Grocy not reachable")                      # never log tokens or addresses
        return {"status": "unavailable", "error": {"de": "Grocy ist nicht erreichbar", "en": "Grocy is not reachable"}[request_language(request)], "items": []}
    return {"status": "ok", "error": None, "items": items}


class GrocyPlugin(Plugin):
    def __init__(self):
        super().__init__(
            id="grocy",                                   # same as the manifest
            name="Grocy", version="0.1.0", description="Stock and shopping from Grocy",
            capabilities=frozenset({"shopping"}),         # subset of the manifest's capabilities
            settings=(Setting("GROCY_URL", "Address"),    # subset of the manifest's settings
                      Setting("GROCY_API_KEY", "API key", secret=True)),
        )

    def routers(self):
        return [router]
```

```toml
# pyproject.toml
[build-system]
requires = ["setuptools>=68"]
build-backend = "setuptools.build_meta"

[project]
name = "familienhub-plugin-grocy"
version = "0.1.0"
dependencies = []        # only what the hub does not ship

[project.entry-points."familienhub.plugins"]     # also makes the plugin installable in a custom image
grocy = "fh_plugin_grocy.plugin:GrocyPlugin"

[tool.setuptools.packages.find]
include = ["fh_plugin_grocy*"]
```

**What the hub checks when it loads your plugin.** Anything that does not fit is refused at install time with a message, and nothing stays behind:

- `Plugin.id` equals the manifest's `id`.
- Every `Setting` key the class declares is listed in the manifest; every capability the class declares is listed in the manifest. The manifest wins: name, version, description and settings (with `secret` and `required`) shown in the app come from it, not from the class.
- **Every route lives below `/api/plugins/<id>/`.** Core routes can never be shadowed.
- **Every route requires a logged-in user**, whether or not you add `Depends(get_current_user)` (do add it, you need the user). Unauthenticated webhooks are not possible in installed plugins. Check roles yourself (below).
- The module must come from your package, with a name nobody else uses.

**Dependencies.** The hub ships `fastapi`, `starlette`, `httpx`, `pydantic`, `sqlalchemy`, `cryptography` and others (`backend/requirements.txt`). Do **not** list these: the hub's versions are always used, a second copy would only be ignored. List everything else in `dependencies`; it is installed from the Python package index into the plugin's own folder. The build backend (`setuptools` in the template) is fetched from the index too. Prefer pure-Python packages; compiled ones work, but removing or updating such a plugin then needs a restart.

### Rules

- **Capabilities** decide which areas the app shows: `tasks`, `calendar`, `shopping`, `meal_source`, `meal_planning`, `documents`, `books`, `media_requests`, `weather`, `timetable`, `push_ntfy`. Plugins provide data for `shopping`, `meal_planning` and `timetable` by overriding methods of `Plugin`, see [Data sources](#data-sources); recipe sources appear in the app as "Recipe from <name>" through `/api/recipe-sources` without any change to the hub. Several task providers can be active side by side. For the other areas, the first active plugin wins. A plugin without capabilities only offers its own endpoints. A `calendar` plugin overrides two methods, `calendars(user, db)` and `async calendar_events(start, end, user, db)`, see [Calendar plugins](#calendar-plugins); all active calendar plugins are merged.
- **Settings** are read only through `get_setting(KEY)`: admin entry > core setting > environment. Fields with `secret` are stored encrypted (Fernet, key derived from the hub's `SECRET_KEY`) and never sent back to the app: the app only learns *set* or *not set*.
- **Active** means all required settings are set and the id is not in `PLUGINS_DISABLED`. Override `is_configured()` if your plugin works with per-person accounts instead.
- **Fail softly.** Lists from external systems use `{status: ok | unavailable | not_configured, error, items}`. An external system that is down must never break the app: catch `httpx.HTTPError` and parse errors, set a timeout (6 s is a good default), return `unavailable` plus a short message. An exception in your code becomes an error page for the user, so catch what you can foresee.
- **Never log secrets, tokens, passwords or full addresses with credentials.** The admin log shows what you log at warning level or above.
- **Personal data only with personal access.** If data belongs to a person (documents, tasks, requests), each person connects their own account (see [Personal settings](#personal-settings)). There is no shared admin login that reads everyone's data.
- **Roles:** protect write endpoints with `require_min_role(ROLE_PARTNER)` (`ROLE_CHILD`, `ROLE_PARTNER`, `ROLE_ADMIN` from `app.models.user`; `require_min_role` from `app.core.security`) as a dependency: `Depends(require_min_role(ROLE_PARTNER))`. Guests mostly read: see the role table in [security](security.md).
- **Notifications:** use `app.plugins.api.notify` (category `plugins`, switchable per person, rate limited, see [Extension points](#push-notifications-from-plugins)). Calling `await notify(user_id, title, body, category=…, data={"route": "/…"})` from `app.services.notify` directly still works for plugins in a custom image. Quiet hours and channels are handled for you, and the text is translated for the recipient when it is a known hub text; texts from your plugin stay as you write them, so write them in the language you want or pick one per recipient yourself.
- **Texts in two languages.** In the manifest, `name`, `description`, `label` and `help` can be `{"de": …, "en": …}`; the app shows the text in its language (the admin's choice, else the phone's), and falls back to German, then English. For texts your endpoints return (`error` and the like), use `request_language(request)` from `app.core.i18n` (it returns `"de"` or `"en"` from `X-App-Language` / `Accept-Language`) and pick the text yourself, as in the example above. Texts that are only a single string are shown as they are in every language.
- **Database tables:** installed plugins cannot ship migrations and must not create tables in the hub's database themselves. Keep state in the service you connect to, or in settings. If you need tables, open an issue; built-in plugins use Alembic migrations in the main repository.
- **App screens:** a plugin can only extend the server. It can add [Today cards](#today-cards), a form for [personal settings](#personal-settings) and full [pages](#plugin-pages) (HTML in the browser). If it needs native screens in the app, open an issue first: app screens are part of the main repository.

### Test it

Mock the external system with `respx`, never call real services in tests. The template's tests show the pattern: the plugin's router is mounted on a small FastAPI app, the login is replaced (`app.dependency_overrides[get_current_user]`), and the service is simulated:

```python
@pytest.fixture
def client(monkeypatch):
    monkeypatch.setenv("GROCY_URL", "https://grocy.example.org")     # get_setting also reads the environment
    app = FastAPI()
    for router in GrocyPlugin().routers():
        app.include_router(router)
    app.dependency_overrides[get_current_user] = lambda: object()
    return TestClient(app)


def test_stock_down(client):
    with respx.mock(using="httpx", assert_all_called=False) as http:
        http.route(host="testserver").pass_through()                  # the test client itself
        http.get("https://grocy.example.org/api/stock").mock(return_value=httpx.Response(500))
        body = client.get("/api/plugins/grocy/stock").json()
    assert body["status"] == "unavailable" and body["items"] == []
```

Run them with the hub's backend on the path (a checkout of this repository): `DATA_DIR=$(mktemp -d) PYTHONPATH=/path/to/familienhub/backend pytest`. Also test that the manifest is valid: `from app.plugins.manifest import validate_manifest` accepts it (the template has that test).

Try it for real before you publish: push to a branch of your repository and install `https://github.com/<you>/<repo>/tree/<branch>` on a test hub. *Check for update* picks up further commits of that branch.

### Checklist before you publish

- The manifest validates and every field is filled in honestly (`hosts`, `capabilities`, `license`).
- Setting keys start with `<ID>_`, secrets use `type: password`.
- Every endpoint answers `{status, error, items}` (or a documented shape) and survives the service being down, slow or answering nonsense.
- Write endpoints check the role.
- No token, password or private address in the repository, the tests or the logs.
- The README says what the plugin reads and writes, whose credentials it uses and which hosts it contacts.
- Tests pass; the version is raised.

## Extension points

Besides endpoints and capabilities, a plugin can hook into the hub. Every hook is a method on `Plugin` with a safe default (it does nothing), so a plugin overrides only what it needs. The hub calls hooks **only while the plugin is active** (all required settings set, not switched off: a plugin that still *needs setup* runs none of them), **with a timeout**, and **catches every exception** (logged by type only, never with the message, which might contain a token). A broken plugin never breaks a screen.

| Hook | What it does | Called | Timeout | Details |
|---|---|---|---|---|
| `async today_cards(user, db) -> list[dict]` | Cards on the person's "Today" screen | on every `GET /api/today` | 4 s | [Today cards](#today-cards) |
| `app.plugins.api.notify(...)` (a function, not a hook) | Push notification to family members | by the plugin, any time | – | [Notifications](#push-notifications-from-plugins) |
| `schedule_minutes` + `async scheduled(db)` | Periodic job | by the scheduler, every `schedule_minutes` | 120 s | [Scheduled jobs](#scheduled-jobs) |
| `reward_actions()` + `async run_reward_action(...)` | Action when a parent approves a reward (kids mode) | on approval | 20 s | [Reward actions](#reward-actions-kids-mode) |
| `async test_settings(values) -> dict` | "Test connection" with values that are not saved yet | install and settings screens | 15 s | [Credentials and test](#credentials-and-connection-test) |
| `personal_settings` + `async test_personal_settings(user, values) -> dict` | Settings per person, with an optional test | *More → Settings → My connections* | 15 s | [Personal settings](#personal-settings) |
| `pages` + `async page(user, page_id, path) -> (content_type, bytes) \| None` | A page (HTML, JS, images, media) the app opens in the browser | when a person opens the page or one of its files | 20 s | [Plugin pages](#plugin-pages) |
| `async card_switch(user, card_id, on, db) -> dict` | The switch in a Today card | when a person moves it | 15 s | [Cards that do something](#cards-that-do-something) |
| `async card_live(user, card_id) -> Live \| None` | The moving picture of a Today card | when the card is shown | 20 s | [Cards that do something](#cards-that-do-something) |
| Calendar events from plugins | Plugin events in the family calendar | – | – | see [Calendar plugins](#calendar-plugins) |
| Data sources: `shopping_connector`, `recipe_search` / `recipe`, `timetable`, `proxy_image` | Plugin data for shopping, recipes and timetable; images from internal servers | – | – | see [Data sources](#data-sources) |

General rules for all hooks:

- **Everything a plugin returns is validated and shortened by the hub** before a person sees it. Invalid fields are dropped, too long texts are cut with an ellipsis, control characters and line breaks are removed. Do not rely on formatting.
- **Hooks get the hub's database session** (`db`) for the request or job. Do not keep it, do not commit changes you did not make, and keep your own state in the service you connect to or in settings (see *Database tables* above).
- **Fail softly:** return `[]` / `None` when there is nothing to show or the service is down. Raising is allowed (it is caught), but returning is cheaper and clearer.
- **Be quick.** `today_cards` runs on every start of the app, so use short timeouts for your service calls (3 s) and cache what you can in memory.

### Today cards

```python
class GrocyPlugin(Plugin):
    async def today_cards(self, user, db):
        # `user` is the person who opens Today: show only what they may see
        low = await self._low_stock()           # your own code, with its own timeout
        if not low:
            return []                           # nothing to show: no card
        return [{
            "id": "stock",                      # unique within your plugin
            "title": "Stock",
            "icon": "shopping_cart",            # one of the icon names below
            "badge": str(len(low)),             # optional, short
            "lines": [{"text": p["name"], "secondary": f"{p['amount']} left"} for p in low[:6]],
            "image": "/api/plugins/grocy/chart.png",   # optional, served by your own router
            "link": "https://grocy.example.org/stockoverview",   # optional, https only
        }]
```

| Field | Rules |
|---|---|
| `id` | required, `A–Z a–z 0–9 _ -`, at most 40 characters, unique within the plugin (duplicates are dropped) |
| `title` | required, at most 60 characters |
| `icon` | a Material icon name from the allow-list below; anything else becomes `extension` |
| `lines` | at most 6 lines; each `{"text": str, "secondary": str \| None}` (a plain string works as `text`), at most 160 characters each |
| `image` | optional. A hub-relative path that **must start with `/api/plugins/<your plugin id>/`**, no `..`, no `//`, no encoded dots or slashes, at most 300 characters. It is served by your own router, which already requires a login, and the app loads it with the person's login. Anything else is dropped (the card stays). The app shows the whole picture in a square frame (at most 360 high), never cropped; a tap shows it large |
| `link` | optional, an `https://` address (opens outside the app), at most 500 characters; other schemes are dropped |
| `page` | optional: the page of your plugin ([plugin pages](#plugin-pages)) that a tap opens inside the app, `"<page id>"` or `{"id": "<page id>", "path": "open/22"}`. Without `page` and `link` the card opens your page if you have exactly one; `False` switches that off. Hubs before 1.1.0 ignore it |
| `badge` | optional, at most 16 characters |
| `slides` | optional, for several pictures in **one** card (e.g. photos of the day): a list of at most 10 `{"image": str, "caption": str, "secondary": str, "link": str}`. `image` follows the rules of `image` above (slides without a valid one are dropped), `caption`/`secondary` at most 160 characters, `link` like `link`. With two or more slides the app shows one swipeable card with dots instead of `image`; tapping a picture shows it large in the app, where a button leads to its own link. Also set `image` to the first picture so older hubs still show one |
| `switch` | optional: `{"on": bool, "confirm_off": str \| None}`, a switch in the card's title. `confirm_off` is asked before it goes off. Needs `card_switch`, see [below](#cards-that-do-something) |
| `live` | optional, `True` shows a moving picture instead of `image`. Needs `card_live` |
| `wide` | optional, `True` puts the card across both columns on a wide screen |
| `refresh` | optional, seconds (5 to 3600): while "Today" is open the app reads this plugin's cards again this often. Everything else on "Today" is read again every 5 minutes |

At most 5 cards per plugin. Allowed icons: `extension info event schedule check_circle shopping_cart restaurant home school sports_soccer local_shipping cloud wb_sunny notifications favorite star book movie music_note directions_car directions_bus pets build eco water_drop bolt lock payments medication cake child_care fitness_center local_laundry_service delete_outline wifi thermostat photo celebration sync warning` (list in `backend/app/plugins/hooks.py`, `CARD_ICONS`).

The hub puts the validated cards into `GET /api/today` as `plugin_cards` (each with `key`, `plugin`, `plugin_name` and the fields above). In the customisable Today layout every card has the id `plugin:<plugin id>:<card id>`. The layout accepts these ids only for active plugins; a card of a plugin that is switched off disappears from the stored layout. New cards appear at the end, visible, until the person hides, moves or resizes them like any other card. The card is shown with its title (and *From the plugin …*) in the layout editor.

### Cards that do something

A card can carry a switch and show a camera. The app knows nothing about your server: it asks the hub, the hub asks the plugin.

```python
from app.plugins import Live, Plugin


class DoorPlugin(Plugin):
    async def today_cards(self, user, db):
        on = await self._is_on()
        card = {"id": "door", "title": "Door camera", "live": on, "wide": on, "refresh": 10,
                "lines": [] if on else ["Off"]}
        if user.is_admin or user.role == "partner":     # who may not switch gets no switch
            card["switch"] = {"on": on, "confirm_off": "Switch the camera off?"}
        return [card]

    async def card_switch(self, user, card_id, on, db):
        return {"ok": await self._turn(on), "message": "The camera does not answer"}   # message: only shown if not ok

    async def card_live(self, user, card_id):
        return Live("http://camera.internal/mjpeg", {"Authorization": "Basic …"})
```

- **Rights:** before the hub calls `card_switch` or `card_live` it asks `today_cards` again. A person whose card shows no switch (or no picture) right now gets a 404. So decide there who may do what.
- **After switching** the hub answers with the plugin's new cards, so return the new state from `today_cards` right away.
- **Picture:** the address must answer with motion JPEG (`multipart/x-mixed-replace`), which many cameras, [go2rtc](https://github.com/AlexxIT/go2rtc) (`/api/stream.mjpeg`) and Home Assistant (`/api/camera_proxy_stream/<entity>`) offer. Redirects are not followed. The hub passes the pictures on; address and headers never reach the app.
- **While it runs:** the app connects only while the card can be seen, and again after a break. It writes *LIVE* on the picture only while new pictures arrive. The hub ends each connection after 30 minutes and allows 20 at once.

### Push notifications from plugins

```python
from app.plugins.api import notify

result = await notify("grocy",
                      user_ids=[user.id],            # and/or roles=["partner", "admin"]; "all" = everyone active
                      title="Milk is almost gone",
                      body="Only 1 left",
                      url="https://grocy.example.org/stockoverview",   # optional, https only
                      data={"route": "/shopping"})                      # optional, up to 10 short text values
# {"recipients": 1, "delivered": 1, "sent": True, "reason": None}
```

`notify(plugin_id, *, user_ids=None, roles=None, title, body="", url=None, data=None)` is a thin wrapper around the hub's notification service. Quiet hours, the person's devices (FCM, Web Push, ntfy) and their notification settings apply, and the message is also kept in the person's history.

- **Category:** all plugin notifications use the one category **`plugins`**. Each person can switch it off (or set quiet hours for it) under *More → Settings → Notifications & devices → Plugins*. The history shows the plugin as the source (`plugin:<id>`).
- **Recipients:** people by `user_ids`, and/or everyone with one of the `roles` (`admin`, `partner`, `child`, `guest`, or `all`). Without recipients nothing is sent. At most 50 people per call.
- **Limits:** title 100 characters, body 500, at most 10 `data` values of 200 characters. `data["route"]` may be an in-app path such as `/shopping`; keys the hub uses itself (`actions`, `action_token`, `notification_id` …) are ignored.
- **Rate limit:** each plugin may send **20 notifications per hour** (one call counts once, whatever the number of recipients). Further calls are dropped and logged until the hour has passed, so a buggy plugin cannot flood a family.
- **Fails softly:** never raises. The result says whether anything was sent and, if not, why (`reason`: `inactive`, `no_recipients`, `invalid`, `rate_limited`, `error`). A plugin that is switched off or needs setup sends nothing.
- Write the text in the language you want; the hub only translates its own texts.

### Scheduled jobs

```python
class GrocyPlugin(Plugin):
    def __init__(self):
        super().__init__(id="grocy", ...)
        self.schedule_minutes = 30              # at least 5; None (default) = no job

    async def scheduled(self, db):
        for product in await self._low_stock():
            await notify("grocy", roles=["partner"], title="Low stock", body=product["name"])
```

`schedule_minutes` can also be a class attribute. The hub's scheduler checks once a minute and runs `scheduled(db)` for every **active** plugin whose interval has passed (a value below 5 counts as 5). Each job runs in its own task with a **120 second timeout**, **never twice at the same time** for one plugin (a run that is still going is skipped), and an exception is logged by type and never stops the scheduler or other plugins. The time of the last run is kept in memory only: after a restart every plugin runs once soon. Keep the job idempotent, and remember what you already did (for example a notification already sent) in the service you connect to.

### Reward actions (kids mode)

A plugin can offer actions that a reward triggers when a parent approves it, for example "unlock the tablet for N minutes":

```python
class KidSyncPlugin(Plugin):
    def reward_actions(self):
        return [{
            "id": "unlock",
            "label": "Unlock the tablet",
            "params": [                          # setting-like fields the parent fills in
                {"key": "minutes", "label": "Minutes", "type": "number", "required": True},
                {"key": "device", "label": "Device", "type": "select", "default": "tab",
                 "options": [{"value": "tab", "label": "Tablet"}, {"value": "tv", "label": "TV"}]},
            ],
        }]

    async def run_reward_action(self, action_id, params, child, reward, db):
        # params: {"minutes": "30", "device": "tab"} (strings, already validated against the fields above)
        try:
            await self._unlock(child.username, int(params["minutes"]))
        except MyServiceError:
            return {"ok": False, "message": "Tablet not reachable"}
        return {"ok": True, "message": f"Tablet unlocked for {params['minutes']} minutes"}
```

- **Fields** (`params`): `key` (`a–z`, digits, `_`), `label`, `type` (`text`, `number`, `bool`, `select` with `options`), `required` (default true; never for `bool`), `default`, `help`. At most 20 actions and 8 fields per action.
- **Parents choose it** when creating or editing a reward in the app (*Stars and rewards*): a drop-down of the actions of all active plugins, plus the fields of the chosen one. `GET /api/stars/reward-actions` (parents only) lists them. A reward is saved with `action: {"plugin", "action", "params"}`; `action: null` removes it. The values are checked against your field specs, and an action of a plugin that is not active is refused. Children never see the action or its values.
- **On approval:** the approval and the star booking are committed first. Then the action runs (20 s timeout). Its result is shown to the approving parent (response field `action_result`, and a notification), and on success the child gets a notification, too. **A failure never reverts the approval**: an exception, a timeout, `{"ok": false}`, a plugin that has been switched off or removed since all lead to a failure message for the parent and a log line, and the stars stay paid.
- The action runs once per approval (a second approval of the same request is refused by the stars rules). It uses the reward's *current* action and values.
- Return `{"ok": bool, "message": str}`; the message is shortened to 300 characters. Never put secrets in it.

### Credentials and connection test

Settings in the manifest drive the install screen. When an admin installs a plugin from a link or from the store, the app asks for them **before** the plugin is activated:

- `required` settings must be filled in (a missing one is refused before anything is downloaded), `url` and `number` values are checked, and values of `secret` / `password` settings are stored **encrypted** and never sent back (the form shows *saved, leave empty to keep*).
- A plugin whose required settings are missing (or that an admin cleared later) shows as **not set up** (`needs_setup` in the plugin list) and runs none of its hooks.
- **Test connection:** implement `async test_settings(self, values) -> {"ok": bool, "level": "ok" | "info" | "warn" | "error", "message": str}`. `values` maps each of your setting keys to the value as typed, **not yet saved**; a secret the admin left empty arrives as the stored value. The same hook serves both screens: right after installing, the result is shown in the install screen (the plugin's code is only loaded once it is installed, so a new plugin is tested as its last install step, with the values just entered; a failing test does not undo the installation, the admin sees the message and can correct the settings), and the *Test connection* button of the plugin's settings screen and of an update calls it before saving. Plugins without this hook get the generic reachability check, or none. Return short messages without addresses or tokens; an exception or a hang (15 s) is reported as a failed test without details.

```python
    async def test_settings(self, values):
        base = values["GROCY_URL"].rstrip("/")
        try:
            async with httpx.AsyncClient(timeout=6) as client:
                r = await client.get(f"{base}/api/system/info", headers={"GROCY-API-KEY": values["GROCY_API_KEY"]})
        except httpx.HTTPError:
            return {"ok": False, "level": "error", "message": "Grocy is not reachable"}
        if r.status_code in (401, 403):
            return {"ok": False, "level": "error", "message": "Grocy rejected the API key"}
        return {"ok": r.status_code == 200, "level": "ok" if r.status_code == 200 else "error",
                "message": "Connected to Grocy" if r.status_code == 200 else f"Grocy answers with error {r.status_code}"}
```

The [plugin template](https://github.com/Brottuetchen/familienhub/tree/main/examples/plugin-template) shows `today_cards` and `test_settings` working with tests.

## Personal settings

Some plugins show **personal** data (a person's own media history, photos, listening statistics). The rule "personal data only with personal access" means each person connects their own account, not the admin's. A plugin declares the settings a person fills in under `personal_settings`: the same format as `settings`, with the same checks (key prefix `<ID>_`, at most 20, `type`, `secret`, `required`, `default`, `example`). A key must not appear in both lists.

```json
"personal_settings": [
  {"key": "RECAP_USER", "label": {"de": "Dein Benutzername", "en": "Your user name"}},
  {"key": "RECAP_TOKEN", "label": "Your access token", "type": "password"}
]
```

A built-in plugin or a plugin in a custom image declares them as `Plugin(personal_settings=(Setting("RECAP_USER", "Benutzername"), …))`; `Setting` also takes `type=`, `default=` and `example=`. For a plugin installed from GitHub the manifest is the source of truth, as with `settings`.

- **In the app:** *More → Settings → My connections* lists the *active* plugins that have personal settings (from child up, like the Nextcloud and Habitica accounts) and renders the form from the manifest with the same widgets as the install form. A secret is stored **encrypted** (like the admin's secrets) and is never sent back: the app only learns *saved, leave empty to keep it*.
- **API:** `GET /api/plugins/personal-settings` lists the forms with the person's values, `GET|PUT /api/plugins/<id>/personal-settings` reads and saves one form. `PUT` takes `{"values": {KEY: value}}`: keys that are not sent stay as they are, a secret left empty keeps the stored value, any other empty value is cleared (the default applies again). Unknown keys and missing required values are refused (422).
- **Test connection:** override `async test_personal_settings(self, user, values) -> {"ok", "level", "message"}` (same result as `test_settings`, 15 s timeout, exceptions caught). `values` maps each of your personal keys to the value as typed, **not yet saved**; a secret left empty arrives as the stored one. The app offers the button when the hook exists (`POST /api/plugins/<id>/personal-settings/test`).
- **Reading a value in your plugin:** `from app.plugins.api import get_personal_setting`, then `get_personal_setting(user.id, "RECAP_TOKEN")`. It is **synchronous**, like `get_setting`, returns the decrypted value or the default, and `None` when nothing is set, the key is not declared or the plugin is not active. Pass `db=db` to reuse a hook's session. If two plugins declare the same key (a plugin `foo` may declare `FOO_BAR_X` while `foo_bar` exists), pass `plugin_id="foo"`.
- **Cleanup:** removing the plugin deletes everyone's personal settings of it; deleting a person deletes theirs; an update that no longer declares a key drops its stored values.
- **Data you must treat as secret:** never log a personal value, and do not return one from your own endpoints.

## Plugin pages

A plugin can serve whole pages (HTML, JavaScript, images, audio, video) that the app opens full screen: a monthly recap, a photo story, a statistics page. The page cannot use the app's login, so the hub hands out a **signed, short-lived link**.

```json
"pages": [{"id": "monthly", "title": {"de": "Monatsrückblick", "en": "Monthly recap"}, "icon": "star"}]
```

`id` is `^[a-z][a-z0-9_-]{0,30}$`, `title` text or `{"de", "en"}` (60 characters), `icon` one of the Material icons of the [Today cards](#today-cards) (default `extension`). Built-in plugins use `pages=(Page("monthly", {"de": …, "en": …}, "star"),)` (`from app.plugins import Page`). Pages of active plugins are listed under *More* in the app.

You serve the page with one hook:

```python
async def page(self, user, page_id, path):
    # path is "" for the page itself, else a relative file such as "app.js" or "2026-10/cover.jpg"
    if page_id != "monthly":
        return None
    if path == "":
        return "text/html; charset=utf-8", render_recap(user).encode()
    if path == "recap.js":
        return "application/javascript", RECAP_JS
    return None   # not found -> 404
```

- **In the app:** on Android and iOS the page opens in an **in-app WebView** (full screen, immersive, close button top-left, Android back goes back in the page history first). JavaScript is on and **audio/video may autoplay with sound** (no user gesture needed), so a story page can start its soundtrack. Keep the top-left corner free for the close button. Only the hub's own `/plugin-pages/<token>/` address is shown in the WebView; links to anything else open in the system browser. When the 15-minute link has expired (401/403/404/410), the app fetches a fresh link once and reloads the same sub-path. The web app opens the page in a new tab, where the browser's autoplay rules apply.
- **Closing:** when the person closes the page (close button, back, or the screen is replaced or removed), the app first pauses every `<audio>`/`<video>` element in the DOM and dispatches `window.dispatchEvent(new CustomEvent('familienhub:close'))`, then unloads the page (`about:blank`). That stops audio created with `new Audio()` too. Listen for the event if the page needs to save state; there is no time to do more. While the page is open (also in the background) nothing is paused.
- **Result:** `(content_type, bytes)` or `None` (404). The content type must look like `type/subtype` (an optional `; charset=…`); anything else, a non-`bytes` body, more than **20 MB**, an exception, or no answer within **20 s** is a 404 for the person (logged by type only). `Range` requests are answered by the hub, so audio and video can seek.
- **Relative assets:** the page lives at `/plugin-pages/<token>/`, so a page can load `app.js` or `cover/1.jpg` with relative URLs (no leading slash); they come to `page()` with that `path`. Use `fetch("data.json")` for data, not `/api/...`: the page has no bearer token.
- **Link:** the app calls `POST /api/plugin-pages/<plugin>/<page>/link` (logged in; optional body `{"path": "2026-10/index.html"}`), which returns `{"url": "/plugin-pages/<token>/<path>", "expires_in": 900}`. Only active plugins and declared pages get a link. The token is an HMAC-SHA256 (key derived from the hub secret, separate from the login tokens) over person, plugin, page and expiry, valid for **15 minutes**, checked in constant time. A link is **bound to the person** it was made for: `page()` receives that person, and a link stops working when the plugin is switched off or removed or the person is deactivated. After expiry the response is 410; the app opens a fresh link on every tap.
- **Path rules:** `..`, `.`, empty segments, backslashes, control characters and percent-encoded separators or dots (`%2f`, `%5c`, `%2e`, `%25`, `%00`) are refused with 400 before your hook is called.
- **Headers (fixed by the hub):** `Content-Security-Policy: default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; media-src 'self'; object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'`, `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`, `Cache-Control: private, no-store`. A page cannot load scripts, styles or pictures from other servers by default; bring everything through `page()`. A plugin can only tighten this by what its content does, not relax it.
- **Security notes:** the token is part of the URL, so it appears in the hub's access log and the browser history for its 15 minutes; do not put secrets into page content that the person may not see, and remember that the page is served from the hub's origin. Installed plugins run with full access anyway (see [Security notes](#security-notes)); the checks above keep an honest plugin's pages contained, they do not sandbox hostile code.
- **Web app and reverse proxy:** `/plugin-pages/` is served by the hub itself, before the web app's static files, so nothing needs to change in the usual setups. A reverse proxy that forwards only `/api/...` and `/` to the hub must forward `/plugin-pages/` as well.

### Opening a page from a notification

A plugin notification can open its page: `notify(..., data={"route": "/plugin-page/monthly-plugin-id/monthly?path=2026-10"})` (route form: `/plugin-page/<plugin>/<page>` with an optional `path` query). Tapping the notification (Firebase push, Web Push and, when the hub has a public URL, the ntfy click, which opens the web app) asks the hub for a fresh link and opens it in the browser. The route has to stay within 100 characters.

## Calendar plugins

A plugin with the capability `calendar` can show events in the family calendar. It is read-only: the hub never writes to a plugin's calendars. Two methods of `Plugin` are the whole interface:

```python
from datetime import date, datetime, timedelta

from app.plugins import Plugin, Setting


class SchoolTripsPlugin(Plugin):
    def __init__(self):
        super().__init__(id="schooltrips", name="School trips", capabilities=frozenset({"calendar"}),
                         settings=(Setting("SCHOOLTRIPS_CLASS", "Class"),))

    def calendars(self, user, db):
        # The chips and filters in the app. Ids start with "<plugin id>:", the colour is None or "#RRGGBB".
        return [{"id": "schooltrips:trips", "name": "School trips", "color": "#E07A5F"}]

    async def calendar_events(self, start: datetime, end: datetime, user, db):
        # Events in [start, end), local wall time. Fetch with httpx, catch errors, return [] when in doubt.
        day = date(2026, 11, 12)
        if not (start.date() <= day < end.date()):
            return []
        return [{
            "title": "Museum visit",
            "start": day.isoformat(),                         # all-day: a date ...
            "end": (day + timedelta(days=1)).isoformat(),     # ... and an exclusive end date, like ICS
            "all_day": True,
            "calendar": "School trips",                       # display name
            "calendar_id": "schooltrips:trips",               # must start with "schooltrips:"
            "location": "Old town",                           # optional, as are "description" and "color"
        }]
```

- **Event shape** is the one of calendar subscriptions (ICS): `title`, `start`, `end`, `all_day`, `calendar`, `calendar_id`, optionally `location`, `description`, `color` (`#RRGGBB`). Timed events use ISO date-times in the hub's local time (`2026-11-12T09:30:00`); all-day events use ISO dates with an **exclusive** end.
- **The hub sets `source` to your plugin id and `writable` to false**, whatever you return. Events whose `calendar_id` does not start with `<plugin id>:` are dropped, so a plugin cannot show up in another calendar. The same prefix rule applies to `calendars()`.
- **Fail softly.** All calendar plugins are asked at once, each with a limit of about 5 seconds. A plugin that raises, times out or returns something that is not a list is skipped (and logged); the calendar and Today still work. Cache what you fetch: the hub asks on every refresh of the calendar and of Today.
- Only active plugins that the admin did not exclude under *Sources per area* are asked. The built-in sources (family calendar, CalDAV, calendar subscriptions, birthdays) are read by the hub itself, plugins with these ids are never called.
- Today shows plugin events like any other. The `/api/calendar/holidays` endpoint (German public holidays, computed in the hub) is not affected.
- The hook exists since hub **1.0.0-beta.3**. Set `"min_hub_version": "1.0.0-beta.3"` in your store entry and manifest so older hubs refuse the install with a reason.

## Data sources

A plugin can be the **data source** of an existing area of the app: the shopping list, recipes, or a child's timetable. The app, the voice assistant and the Today screen keep working as before; they just read from your plugin. You provide a source by overriding a method of `Plugin` and declaring the capability in the manifest and the class.

For events in the calendar see [Calendar plugins](#calendar-plugins); for Today cards, notifications, scheduled jobs and the other hooks see [Extension points](#extension-points).

Rules that apply to every hook below:

- **Every hook has a safe default** (nothing, empty, "not supported"). Override only what you provide.
- **The hub calls hooks with a timeout** (15 s; the timetable 3 s, because Today waits for it) and **catches every exception**. The user sees "not reachable", never your error text and never a stack trace; details go to the admin log (warning level, so never put secrets in an exception message).
- **Return plain data** (dicts, lists, strings, numbers). Unknown or malformed rows are dropped; texts are shortened to their field's length.
- Hooks are `async`, except `shopping_connector`. Do not block the event loop: use `httpx.AsyncClient`.
- **Setup:** the plugin must be *active* (all required settings set). Admins choose a single source for shopping under *Administration → Sources per area*; recipe sources and timetable plugins are offered as soon as they are active.

### 1. Shopping list: capability `shopping`

```python
from app.plugins import Plugin, ShoppingConnector          # ShoppingConnector lives in app.plugins.sources


class GrocyList(ShoppingConnector):
    async def list_items(self):                            # all items, open and checked
        return [{"uid": "17", "summary": "Milk", "status": "needs_action", "description": "2 l"}]

    async def add(self, summary, user_id=None, description=None) -> bool: ...
    async def set_done(self, uid, done) -> bool: ...        # check / uncheck
    async def delete(self, uid) -> bool: ...                # False = not found (HTTP 404)
    async def rename(self, uid, summary) -> bool:           # optional
        return False


class GrocyPlugin(Plugin):
    def shopping_connector(self, db):                       # not async; db is a short-lived session
        return GrocyList()                                  # None = not supported
```

Items are dicts `{uid, summary, status, description?, amount?}`. `status` is `needs_action` (open) or `completed` (checked); `uid` is any string that is stable for the item; `amount` is shown as the description when there is none. Only `list_items`, `add`, `set_done` and `delete` are required; `rename` is optional (without it, equal recipe ingredients are listed one by one instead of merged into one entry).

When an admin chooses your plugin under *Sources per area → Shopping*, **everything** uses it: the shopping screen (list, add, check, delete, suggestions from recently checked items), template lists ("apply to shopping list"), recipe ingredients (also the week's shopping list), voice ("add milk") and the open-items counter on Today. Open entries are merged with new recipe ingredients as on the hub list. Do not keep `db` after `shopping_connector` returns; it is meant for reading hub-side data and is closed afterwards.

Failures: reading fails softly (`{"status": "unavailable", "groups": []}`, the app shows its offline banner); a failing write answers HTTP 502 with a short generic text.

### 2. Recipes: capability `meal_planning`

```python
class GrocyPlugin(Plugin):
    async def recipe_search(self, query: str, limit: int) -> list[dict]:
        return [{"id": "42", "name": "Potato gratin", "thumbnail": "/api/plugins/grocy/img/42",
                 "url": "https://grocy.example.org/recipe/42", "minutes": 45}]

    async def recipe(self, recipe_id: str) -> dict:
        return {"id": "42", "name": "Potato gratin", "image": "/api/plugins/grocy/img/42",
                "url": "https://grocy.example.org/recipe/42", "servings": 4, "minutes": 45,
                "ingredients": ["500 g potatoes", "200 ml cream"], "steps": ["Slice", "Bake 40 minutes"]}

    async def recipe_to_shopping(self, recipe_ids: list[str], user_id: int | None = None) -> int | None:
        ...  # optional: put the ingredients on the plugin's own list, return how many recipes went in
```

The plugin appears next to Mealie and Cookidoo as **Recipe from \<name\>** (`GET /api/recipe-sources` lists every active plugin that overrides `recipe_search`): search (at least 3 characters), recipe quick view, **plan on a day**, and **ingredients to the shopping list**. `recipe_search` returns at most `limit` rows (30); `id` can be any string, it is passed back to `recipe`. `thumbnail`, `image` and `url` may be absolute `https://` addresses or **hub-relative** routes of your plugin (see [images](#4-images-from-an-internal-server)). `servings` and `minutes` are optional numbers; `ingredients` and `steps` are plain text lines.

- **Planning** is stored by the hub (`meal_plan` rows with the plugin id and your recipe id), so your plugin needs no calendar. A planned recipe shows in the week and on Today like a Mealie recipe, can be removed, and its ingredients are included when the week's shopping list is generated. If the plugin is removed or switched off, its entries are hidden (and stay stored).
- **Ingredients:** without `recipe_to_shopping` (or when it returns `None`) the hub puts the ingredient lines of `recipe()` on *its* shopping list, merged like other recipes. With `recipe_to_shopping` the plugin's own list is used instead. Return the number of recipes handled, or `None` to let the hub do it.
- Mealie and Cookidoo are unchanged; built-in sources are not plugins of this kind.

### 3. Timetable: capability `timetable`

```python
class SchoolPlugin(Plugin):
    async def timetable(self, child, start: date, end: date, db) -> list[dict]:
        # child.id (hub user), child.name, child.person_id (the identifier a parent mapped)
        return [{"date": "2026-10-20", "start": "08:00", "end": "08:45", "title": "Maths",
                 "kind": "school", "location": "R204", "status": "cancelled",
                 "note": "Teacher ill", "teacher": "Ms Smith", "period": 1}]

    async def timetable_people(self) -> list[dict]:      # optional: enables a dropdown in the app
        return [{"id": "1234", "name": "Mia Muster"}]
```

`timetable` is called with the hub child (`ChildRef`: `id`, `name`, `person_id`), a date range of one calendar week at most (inclusive) and a database session. Fields of a lesson: `date` (`YYYY-MM-DD`, inside the range), `start` and `end` (`HH:MM`, 24 h, `end` not before `start`), `title` (80 characters), `kind` (`school` default, `sport`, `music`, `club`, `other`), `location`, `teacher`, `note` (what changed, shown under the lesson), `period` (number of the lesson, used for "1st-2nd period cancelled") and `status`:

| `status` | Shown as |
|---|---|
| `normal` | a lesson |
| `cancelled` | struck through and marked; on Today as "1st-2nd period cancelled" (or "School cancelled") |
| `substitution`, `changed` | highlighted with the note; on Today counted as "N substitutions" |

**Mapping children to people.** *Timetable → menu → Timetable sources* (parents only) lets a parent choose per child which plugin provides the timetable and who the child is there. With `timetable_people` the person is a dropdown; the chosen id is validated against the list (HTTP 422 otherwise). Without it, the parent types the identifier as text. The mapping is stored in `timetable_sources`. `GET/PUT /api/timetable/sources` is the API behind it, see [timetable](timetable.md#plugin-timetables).

**Merge rules.** For a day the plugin returns lessons for, those **replace the child's manual `school` entries**; manual sports, music and clubs stay. A day the plugin returns **nothing** for (holidays, weekends, the plugin is down) shows the manual entries as before, so return nothing, not a placeholder, for days without lessons. Results are cached for 60 seconds.

### 4. Images from an internal server

A plugin that shows pictures from a server inside the home network (a photo library, a camera) must not hand its address or API key to the app. `proxy_image` fetches the image inside the hub and answers from the plugin's own, authenticated route:

```python
from fastapi import APIRouter, Depends, HTTPException, Request

from app.core.security import get_current_user
from app.plugins import get_setting
from app.plugins.api import proxy_image

router = APIRouter(prefix="/api/plugins/photos")


@router.get("/thumb/{asset_id}")
async def thumb(asset_id: str, request: Request, _=Depends(get_current_user)):
    if not asset_id.isalnum():                       # you build the URL: validate every part you put in it
        raise HTTPException(404)
    base = str(get_setting("PHOTOS_URL")).rstrip("/")
    return await proxy_image(f"{base}/api/assets/{asset_id}/thumbnail",
                             {"x-api-key": get_setting("PHOTOS_API_KEY")}, request=request)
```

`proxy_image(url, headers=None, max_bytes=5_000_000, allowed_types=("image/jpeg", "image/png", "image/webp"), *, request=None, timeout=10.0, max_age=86400, verify=True) -> Response`

- The type is checked by **magic bytes**, not by the server's `Content-Type`; anything else is refused (415). More than `max_bytes` is refused while streaming (413). Redirects are not followed. Other failures give 404 (not found there) or 502; the text never contains the address or the headers.
- The answer has `Cache-Control: private, max-age=<max_age>` and an `ETag`; pass `request` to answer a matching `If-None-Match` with 304.
- Use it only for the plugin's own addresses. Never build the URL from unchecked user input (the hub can reach your whole network).

**Showing the image in the app.** Return the route in your data as a hub-relative path (`/api/plugins/photos/thumb/abc`) in `thumbnail`, `image` or `url` fields that the app displays as pictures (recipe thumbnails and images, plan entries). The app loads paths that start with `/` **with the login** and keeps them in memory; absolute addresses load directly, as before. In the app, the widget is `HubImage` (`app/lib/widgets/hub_image.dart`).

## Tasks: where a task lands

`POST /api/tasks?provider=auto` (what the app sends) routes by recipient; an explicit `provider=` keeps the old behaviour for older clients.

- **Preferred task place** per person: their explicit choice (profile, `PUT /api/tasks/me/place`), else derived from the connected accounts in this order: CalDAV (Nextcloud) account, Habitica account (native writes released), the hub itself. `GET /api/tasks/me/place` returns `place`, `explicit`, `auto` and the options. A stale choice (account removed) is ignored.
- **Task for another person** is written with the **recipient's own connector and stored credentials**, never the creator's account. If she has no usable account for her place, or the provider errors, the task is stored in the hub (`placed.fallback: true`). A Habitica error leaves that account's write lock in place (see the Habitica contract), the task is then kept in the hub; a duplicate is possible if Habitica did create it.
- **Family tasks and household rotation** go to the family list of the first source of the area that can hold one (`family_tasks=True` on the plugin; sources per area apply), else the hub.
- **Own tasks** go to the creator's preferred place. Native Habitica types (habit, daily, reward) are still created in the Habitica account screen.
- **"Von mir"** reads the `task_assignments` records (creator, recipient, provider, remote id, title, status). Open/done is read on each request through the recipient's connector and fails soft (`stale: true`, last known status). Tasks deleted by the recipient drop out. The creator never sees anything else from the recipient's lists. Hub tasks are listed natively, other providers appear as read-only items (`provider: "assigned"`, `via`).
- Providers without a creator field (Habitica) get a "Von <name>" line in the notes.

## Install in a custom Docker image

The older route still works, for plugins that are not on GitHub or hubs without internet access: build a small image on top of the Familienhub image: `ghcr.io/brottuetchen/familienhub:latest`, or `familienhub:local` if you build from source (`docker compose -f docker-compose.yml -f docker-compose.dev.yml build` tags it that way):

```dockerfile
FROM ghcr.io/brottuetchen/familienhub:latest
RUN pip install --no-cache-dir familienhub-plugin-grocy==0.1.0
```

Then point `docker-compose.yml` at that image and restart. The package must register itself in the entry-point group `familienhub.plugins` (see the `pyproject.toml` above); the hub loads every entry point at start-up. Plugins loaded this way are trusted as part of the image: the manifest and the route rules of the installer do not apply, and their routes may live anywhere. They appear under *Plugins & access* like any other plugin and are managed in the image, not in the app.

## Share a plugin

To get a plugin into the official store, open a pull request to the store repository that pins the commit to ship, see [store.md](store.md#submitting-an-entry).

- Publish the repository on GitHub with the topic `familienhub-plugin`. Users install it with the repository link. Name the repository `familienhub-plugin-<name>`.
- Tag releases and say in the README which commit or branch to install; the app installs exactly the commit behind the link (the default branch if the link has no `/tree/…`).
- In the README, state the capabilities, the settings, the hosts it contacts and what data the plugin reads or writes.
- If it reads personal data, say whose credentials it uses.
- Keep `hosts` and `capabilities` in the manifest complete: admins decide on them.
- A plugin can only extend the server. If it needs its own screens in the app, open an issue first: app screens are part of the main repository.

To offer your plugin for one-click installation, propose it for the [store](store.md#submitting-an-entry).

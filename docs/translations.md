# Translations (maintainer setup)

The app's UI texts are ARB files in `app/lib/l10n/`. English (`app_en.arb`) is the template and the fallback for missing texts; other languages are `app_<code>.arb`. Community members translate on Hosted Weblate; Weblate sends pull requests. Contributor instructions are in [CONTRIBUTING](https://github.com/Brottuetchen/familienhub/blob/main/CONTRIBUTING.md#translations).

This page is the checklist for the repository owner. The Weblate project needs the owner's account, so it cannot be created from the repository. The steps follow the Weblate documentation as of January 2027 ([GitHub access](https://docs.weblate.org/en/latest/admin/code-hosting.html#code-hosting-github-repositories), [component settings](https://docs.weblate.org/en/latest/admin/projects.html), [ARB files](https://docs.weblate.org/en/latest/formats/arb.html)).

## 1. Create the project
On <https://hosted.weblate.org>: *Add → Add new translation project*.

| Setting | Value |
|---|---|
| Project name | `Familienhub` (URL slug `familienhub`) |
| Project website | `https://github.com/Brottuetchen/familienhub` |
| Translation instructions | `https://github.com/Brottuetchen/familienhub/blob/main/CONTRIBUTING.md#translations` |

A new project starts as a trial. Public projects under a free licence get the [Libre plan](https://weblate.org/en/try/) for free; request it once the component below works.

## 2. Connect GitHub
Use *Connect GitHub account* in Weblate and install the **Hosted Weblate** app for the repository `familienhub` only. The app reads the repository, pushes its own branch, opens pull requests and reports merged changes back. No webhook, no collaborator and no token are needed.

`main` is protected, so Weblate can never push to it.

## 3. Create the component
*Add new translation component*, imported from the connected GitHub account.

| Setting | Value |
|---|---|
| Component name | `App` (slug `app`) |
| Repository / branch | `Brottuetchen/familienhub`, `main` |
| Repository push branch | `weblate` |
| File format | **ARB file** |
| File mask | `app/lib/l10n/app_*.arb` |
| Monolingual base language file | `app/lib/l10n/app_en.arb` |
| Template for new translations | empty |
| Edit base file | off (English changes in code reviews only) |
| Source language | English |
| Translation license | AGPL-3.0-only |
| Translation flags | `icu-message-format` |

**Check the source language before you save.** Changing it later means starting over.

## 4. Add-ons
*Component → Operations → Add-ons*:

- **Customize JSON output:** indentation 2, so that pull requests show only changed texts.
- **Cleanup translation files:** removes texts that are gone from the template.
- **Squash Git commits:** one commit per language.

## 5. After creating the project
- Replace the placeholder in [CONTRIBUTING](https://github.com/Brottuetchen/familienhub/blob/main/CONTRIBUTING.md#translations) and in the READMEs' "Help translate" line with `https://hosted.weblate.org/engage/familienhub/`, optionally with the status badge.
- Request the Libre plan in the project's billing page.
- Close [#25](https://github.com/Brottuetchen/familienhub/issues/25) and announce it in Discussions.
- Do not store a Weblate token or any other secret in the repository.

## Rules for texts
- New or changed UI texts: edit `app_en.arb` (with the `@key` metadata for placeholders) and `app_de.arb` in the same pull request. Other languages follow through Weblate.
- Missing translations are fine: `flutter gen-l10n` falls back to the English text for every key a language lacks.
- `tools/check_arb.py` (CI job "Translation files") fails on duplicate keys, invalid JSON, keys that are not in the template, a missing `languageName`, placeholder mismatches and missing German texts. `--self-test` runs its self-test.
- The language picker is generated from the available locales and the `languageName` key. Dates use day before month; patterns are written in German in the code and converted in `app/lib/l10n/l10n.dart`. Only iOS needs the code in `CFBundleLocalizations` (`app/ios/Runner/Info.plist`).
- The Android widgets have their own texts in `app/android/app/src/main/res/values*/strings.xml` (English by default, German in `values-de`). They are not in Weblate yet.

## Server texts
The backend translates German source texts through the dictionary `EN` in `backend/app/core/i18n.py` (plus plugin manifest texts and `backend/app/routers/voice.py` phrases). It is a single Python dictionary per language, keyed by the German text, with `{name}` placeholders. Weblate cannot read a Python dictionary, so these texts are **not connected yet**.

Proposed follow-up (not done here to avoid a large refactor):
1. Export the catalogue to gettext PO files (`backend/locale/<code>.po`, German text as `msgid`) with a small script, and load them at startup instead of the Python dictionary (or generate the dictionary from them).
2. Add a second Weblate component: file format *gettext PO file*, file mask `backend/locale/*.po`, template `backend/locale/de.pot` (the German texts as `msgid`), same push settings as above.
3. Keep `tests/test_i18n.py` as the guard that every German message has a catalogue entry; extend `SUPPORTED` beyond `de`/`en`.
4. The push notification and voice phrases need the same treatment.

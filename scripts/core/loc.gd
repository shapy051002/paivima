class_name Loc
extends RefCounted
## Localization helper. Every player-facing string goes through translation keys stored in
## `localization/translations.csv` (one column per locale). Add a column there to add a language.
## Missing keys fail loudly as `[MISSING:KEY]` instead of silently showing the key.

const CSV_PATH := "res://localization/translations.csv"
const DEFAULT_LOCALE := "en"


## Translated text for `key`, with optional `%s`/`%d` arguments applied in order.
static func t(key: String, args: Array = []) -> String:
	var s := String(TranslationServer.translate(key))
	if s == key:
		push_warning("Missing translation key: " + key)
		return "[MISSING:%s]" % key
	if args.is_empty():
		return s
	return s % args


## Locale codes that have a column in the translation CSV, in CSV column order.
static func locales() -> PackedStringArray:
	var out := PackedStringArray()
	if not FileAccess.file_exists(CSV_PATH):
		out.append(DEFAULT_LOCALE)
		return out
	var f := FileAccess.open(CSV_PATH, FileAccess.READ)
	if f == null:
		out.append(DEFAULT_LOCALE)
		return out
	var header := f.get_csv_line()
	for i in range(1, header.size()):
		var code := header[i].strip_edges()
		if code != "" and not out.has(code):
			out.append(code)
	if out.is_empty():
		out.append(DEFAULT_LOCALE)
	return out


## Human-readable name of a locale, e.g. "English (en)".
static func locale_label(code: String) -> String:
	return "%s (%s)" % [TranslationServer.get_locale_name(code), code]


## Apply a locale immediately. Screens that call `tr()` statically should be reloaded by the caller.
static func set_locale(code: String) -> void:
	if code == "":
		code = DEFAULT_LOCALE
	TranslationServer.set_locale(code)


static func current() -> String:
	return TranslationServer.get_locale()


## Every key defined in the CSV (used by the smoke test).
static func all_keys() -> PackedStringArray:
	var out := PackedStringArray()
	if not FileAccess.file_exists(CSV_PATH):
		return out
	var f := FileAccess.open(CSV_PATH, FileAccess.READ)
	if f == null:
		return out
	f.get_csv_line()   # header
	while not f.eof_reached():
		var row := f.get_csv_line()
		if row.size() > 0 and row[0].strip_edges() != "":
			out.append(row[0].strip_edges())
	return out

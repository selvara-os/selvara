# Selvara Guide: content

This folder holds the content of the Selvara Guide, the offline manual built
into SelvaraOS. One Markdown file is one guide. The same guides are also the
source for the website later, so nothing here may depend on the app.

The current inventory is 34 English guides and 34 matching Italian guides
(README excluded). The Markdown corpus is the canonical source: future website
and PDF outputs must be generated from it, rather than maintained as separate
copies. At this checkpoint the in-app reader and walkthrough harness exist;
this checkout has no website content build pipeline, PDF generator or generated
manual PDF. Those outputs remain documentation work, not completed features.

- `docs/guide/*.md`: the English guides.
- `docs/guide/it/*.md`: the Italian guides, same file names, same content.

Every guide is replayable: the walkthrough harness in `tests/vm/walk/` opens
the pages it names, follows its steps and fills its screenshots on every
Nightly, in light and dark, English and Italian.

## Front matter

Each file starts with YAML front matter, closed by a line of three dashes.

| Field | What it holds |
|---|---|
| `title` | The name of the guide as the user reads it, in the language of the file. |
| `category` | One of `getting-started`, `apps`, `system`, `connections`, `personalisation`, `migration`, `privacy`, `gaming`, `troubleshooting`, `whats-new`. The same id in both languages: it groups the sidebar. |
| `keywords` | A list of words for the search field, in the language of the file. They are what a person would type, not the words of the guide. |
| `settings_page` | The page or app the guide is about: a Settings page id such as `kcm_{id}_updates`, or an app id such as `{id}-store`. The "?" of that page opens this guide; the guide's own buttons open that page. `{id}` is replaced by the system id (`selvara`), as in the rest of the tree. |
| `related` | A list of guide file names to offer at the end, such as `[rings.md, backups.md]`. They must exist in the same language folder. |

The body follows: a short introduction of two or three sentences, then
sections with `##`, and inside them numbered steps. A step is one action and
what the user sees after it. Write in the second person, in plain words, for
someone who has never used Linux: no emoji, no jokes, no jargon. Words that
must not appear are listed in `tests/lint/banned-words.txt`; that list applies
to these guides as it applies to every string on screen. English and Italian
must say the same thing, section by section.

Every guide ends with a section called `## If something goes wrong` (Italian:
`## Se qualcosa non funziona`) that links to the troubleshooting guide.

## Screenshots

A screenshot is a placeholder on its own line, where the picture belongs:

```
{{screenshot: settings-updates-three-kinds}}
```

Rules:

- The slug is lowercase, made of letters, digits and dashes, and unique across
  the whole guide set: prefix it with the subject, as in `dock-settings`.
- One placeholder per picture, and the same placeholder never appears twice.
- Do not add image files to this folder. The pictures are made, never stored
  here, so they cannot go stale.

## The steps block

Every guide ends with a fenced `steps` block. It is machine-readable and is
not shown in the app; the app skips it. The harness in `tests/vm/walk/walk.py`
reads it, follows it and saves one picture for each `screenshot` step.

````
```steps
wait 3
screenshot dock-on-screen
open kcm_{id}_dock
expect "Dock look"
screenshot dock-settings
```
````

The verbs are those of `tests/vm/walk/walk.py`; each takes one argument:
`open`, `expect`, `expect-not`, `expect-checked`, `click`, `click-shell`,
`press`, `key`, `wait`, `screenshot`. A line starting with `#` is a comment.

Two rules keep the pipeline green:

1. Every `screenshot` step has a `{{screenshot: …}}` placeholder with the same
   slug, and the other way round. Slugs must match, or the picture lands where
   nothing looks for it.
2. Names stay in English in both languages: the harness looks an English name
   up in the Italian translations of the packages before it matches a widget.
   Only the prose is translated.

Where the harness cannot yet reach a surface (the Control Center panel, the
Island expanded, Panorama open, Spotlight), the block says so in a comment and
captures the page that governs it instead. When a bar step is added to the
harness, the comment is replaced by the real step and its placeholder goes into
the guide.

## How the pictures are filled

On every Nightly the walkthrough harness runs each guide in the virtual
machine, four times: dark English, light English, dark Italian, light Italian.
It sets the theme through our own Appearance page, starts the page or the app
each guide names with the language of the variant, and takes each picture at
the moment the guide asks for it. The pictures of a guide therefore always show
the system as it is in that build, in both themes and both languages.

A step that no longer matches the interface, or a picture that cannot be taken,
fails the run: the harness names the guide, the variant, the step and the line.
A failed picture blocks publishing, so an outdated guide is never shipped.

## Adding a guide

1. Write the English file here and the Italian file in `it/` with the same name.
2. Fill the front matter, and point `related` at guides that exist.
3. Add the placeholders where the pictures belong and the `steps` block that
   produces them.
4. Add the file to the guide list the app reads, if a list is kept outside this
   folder.
5. Run `python3 tests/vm/walk/walk.py --check` with the other guides to be sure
   every file parses.

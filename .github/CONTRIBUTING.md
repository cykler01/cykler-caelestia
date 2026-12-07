# Contributing

There are only a few rules:

- Follow the commit convention as follows:
    - The name of the commit should be `module: change`
    - Try to be consistent with the module names; you can look at existing commits for the module names I use
    - If there is more than one change, the change in the commit name should be the most impactful change
    - Put other changes in the description
- Format your code
    - I use the vscode qml extension with default arguments to format the code, however you do not have to use it
    - Just try to follow the code style of the rest of the code and ensure that there is:
        - no trailing whitespace on any lines
        - a single space between operators
- No AI slop allowed
    - AI readme/docs slop = instant block
- PLEASE TEST YOUR PRS
    - I can't believe I have to put this here, but please test your PRs before submitting them
    - Your PR must not break anything currently existing, or specify in the description if it does
- PR descriptions should be descriptive
    - Please explain what the PR does and how to use it in your PR description
    - Also include any breaking changes and/or side effects of the PR

## Translations

The shell translates with gettext catalogs in `plugin/src/Caelestia/I18n/trs`.

- Wrap user-facing strings in `Tr.tr()`, `Tr.trCtx()`, `Tr.trN()` or `Tr.trCtxN()`, and add
  `import Caelestia.I18n`. C++ uses `util::i18n::mark`. `scripts/trs-check.py` reports missing imports
  and unwrapped strings
- `fish scripts/trs.fish raw` regenerates `raw.pot` from the sources; it is gitignored, so a fresh clone
  generates it on first use
- `fish scripts/trs.fish <lang>` starts a catalog from the template, and `scripts/trs.fish compile` builds
  one the way the build does. Both need `fish` and `gettext`
- Name the catalog after the language, not the region (`id.po`, not `id_ID.po`). The shell matches the
  system locale against `QLocale::uiLanguages()`, so `id` also matches `id_ID` and `id_Latn_ID`, while
  `id_ID` only matches an exact tag
- List the file in `po_files` in `plugin/src/Caelestia/I18n/CMakeLists.txt`. The build compiles it with
  `msgfmt --check-format`, so a broken format specifier fails the build
- The picker offers `Auto` (follow the system locale), `Default` (the built-in English strings, no catalog)
  and every catalog found in the module's resources

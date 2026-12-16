# Releasing

The installer pins to a tagged release and verifies the script against a published
checksum, so a few identifiers must move together on every release. Do them in one
commit, then tag.

## Steps

1. **Bump the version** in the provider serverInfo and the `statusline.sh` header (the `vX.Y.Z` on line 3).
2. **Update `CHANGELOG.md`** — rename `## [Unreleased]` to `## [X.Y.Z] — YYYY-MM-DD`, and
   change its link line to
   `[X.Y.Z]: https://github.com/ClearMountainDigital/mountainlabs-statusline/releases/tag/vX.Y.Z`.
   With no `[Unreleased]` section, write a new `## [X.Y.Z]` section for the changes.
3. **Regenerate `checksums.txt`** so it matches the script you're about to tag:

   ```sh
   shasum -a 256 statusline.sh codex_statusline.py > checksums.txt   # macOS/BSD
   # or: sha256sum statusline.sh codex_statusline.py > checksums.txt  # GNU/Linux
   ```

4. **Bump the installer default** — set `REF` in `install.sh` to the new tag
   (`REF="${MOUNTAINLABS_STATUSLINE_REF:-vX.Y.Z}"`).
5. **Check the price table:** `tests/check-models.sh` must print no `NO ROW` line. A
   `NO ROW` model is new: add its row to `rates()` in `statusline.sh` from the
   [pricing page](https://platform.claude.com/docs/en/about-claude/pricing), move the
   `pricing` date, and add a fixture for it.
6. Review the README install commands and version references. Follow the Codex capture
   instructions in CONTRIBUTING.md if the preset or provider changed. Verify with
   `tests/run.sh && tests/lint.sh && bash tests/codex.sh && bash tests/claude.sh && python3 -B -m unittest discover -s tests`.
7. **Commit, then tag** the same commit:

   ```sh
   git commit -am "release: vX.Y.Z"
   git tag vX.Y.Z
   git push && git push --tags
   ```

Because the tag, CHANGELOG entry, script header, and checksum all land in that one
commit, a user who installs `vX.Y.Z` fetches `statusline.sh@vX.Y.Z` and verifies it
against `checksums.txt@vX.Y.Z` — no drift between them.

## Why the checksum matters

`install.sh` fetches `statusline.sh` and `checksums.txt` from the same pinned ref and
aborts if the script's SHA-256 doesn't match. A stale or hand-edited `checksums.txt`
would falsely abort a good install, so always regenerate it with the command above
rather than editing it by hand.

## Not automated (yet)

Signing (GPG/sigstore) and GitHub Actions release publishing are possible follow-ups
(#0008 non-goals). Today the release is manual but the integrity check is real.

# Releasing MountainLabs Statusline

Work on a candidate branch. Publish only after local tests and the GitHub Actions
Linux and macOS jobs pass on the same commit. The stable branch is `main`.

## Prepare the candidate

1. Set the release number in the `statusline.sh` header, `serverInfo.version`
   in `codex_statusline.py`, the default `REF` in `install.sh` and the README
   quick start. The Python version omits the leading `v`.
2. Date the changelog entry and link its version to the matching GitHub tag.
   Document upgrades, dependencies, defaults and removal for both CLIs.
3. Run `tests/check-models.sh` on a machine with recent Claude subagent transcripts.
   Investigate every `NO ROW` against the [pricing page](https://platform.claude.com/docs/en/about-claude/pricing).
   Update `rates()`, its pricing date and fixtures when pricing changes.
4. Follow [Refresh checksums and previews](CONTRIBUTING.md#refresh-checksums-and-previews).
   A version change alters the provider hash, so capture all four modes again.
   Review the resulting SVGs and README examples before committing.
5. Run the [test suites](tests/README.md) and `git diff --check`. Check the staged
   file list for backups, caches and local data. Include the synthetic fixtures,
   goldens, Codex terminal JSON and generated SVGs used by the image check.

## Verify and publish

Set the version to the proposed release. Check that the tag is unused and that
the candidate includes the current remote main branch.

```sh
version=vX.Y.Z
candidate=$(git rev-parse HEAD)
git fetch origin main
git merge-base --is-ancestor origin/main "$candidate"
git ls-remote origin "refs/tags/$version"
git push origin HEAD
gh run list --commit "$candidate"
```

Watch the candidate run with `gh run watch RUN_ID --exit-status`. If either job
fails, fix it on the candidate branch and rerun all checks. When both pass,
publish the tested commit without rewriting history.

```sh
git tag "$version" "$candidate"
git push --atomic origin "$candidate:refs/heads/main" "refs/tags/$version"
```

Use a fresh clone of the public tag with temporary `HOME`, `CLAUDE_CONFIG_DIR`
and `CODEX_HOME` directories. Verify both checksums, test both installers and
removal, and confirm the tag and main CI results. Then publish with
`gh release create "$version" --verify-tag --title "$version" --notes-file "$notes"`,
where `notes` points to the reviewed release notes outside the repository.
Verify the latest release, public README images and commit IDs.

## Distribution

GitHub supplies the source archives. Custom Codex modes require the complete
checkout or extracted archive. Essential can print its TOML without Python.
The Claude installer can fetch a pinned script and checksum when run without
a clone. Both renderers are checked against `checksums.txt` before installation.
Checksums detect mismatched files. They do not authenticate the publisher.

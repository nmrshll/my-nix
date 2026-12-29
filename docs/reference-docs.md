# Reference documentation

Import `inputs.my-nix.flakeModules.referenceDocs` and configure the origins
for each reference. The module imports the development shell automatically.

```nix
referenceRepos.example.tags = [ "desktop" "rust" ];
referenceRepos.example.origins = {
  home.url = "https://example.org/";
  repo.url = "https://github.com/example/project";
  docs = {
    url = "https://example.org/docs/";
    discovery = {
      type = "sitemap";
      url = "https://example.org/sitemap.xml";
    };
  };
};
```

Run `refs list` to print the configured references in name order without
fetching anything. Each line contains the name, repository URL and comma-separated
tags, separated by tabs. Tags are optional. Use `refs list --tag desktop --tag rust`
to select references with both tags. Matching is exact and case-sensitive.
No matches produce no output and a successful exit.

An origin with a URL caches its landing page. The `repo` origin reads
`README.md` from `.cache/checkout/<name>/` at the checked-out commit. Set
`path` on an origin to use a different tracked Markdown entry page. A Git
checkout at that location is required for repository sources.

Adding a `discovery` block enables candidate discovery. For a
`sitemap` or `llms-txt` index, set `discovery.url`. Reported candidates are
scoped to the origin's host and URL path. To discover tracked Markdown files
in the checkout, use `discovery = { type = "checkout"; path = "docs"; };`.

- `refs discover [name]` opens a keyboard review of new, approved, rejected,
  and missing pages. It lists those states when piped or run with `--plain`.
- `refs sync [name]` refreshes the configured entry pages and approved docs.
- Omitting the reference name selects all configured references.

Use up and down to navigate, left and right to collapse or expand groups, and
`/` to filter by path or status. Press `a` to approve, `r` to reject, or `u`
to reset a page to new. These keys also work on a group and apply to its current
pages, including pages hidden by the filter. Press Enter to review the changes,
then `y` to save and sync the changed references. Press `q` to discard edits.

By default, decisions live in `reference-docs/<name>.json` at the consuming
repository root. Set `referenceDocs.decisionsDirectory = "docs/reference-docs";`
to store them elsewhere in that repository.
Each origin can record both decisions, for example
`{"docs":{"approved":["docs/quickstart.md"],"rejected":["docs/legacy.md"]}}`.
Existing arrays such as `{"docs":["docs/quickstart.md"]}` still load as approvals.
Commit the decision files and ignore the generated `.cache/reference-docs/`
directory.

Each reference gets an `index.md` and Markdown pages with their sources and
fetch times or Git commits. A failed page refresh keeps the previous copy
when available, marks it stale in the index, and returns a failing exit code.

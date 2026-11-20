# Reference documentation

Import `inputs.my-nix.flakeModules.referenceDocs` alongside the my-nix dev shell
module and configure the origins for each reference.

```nix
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

An origin with a URL caches its landing page. The `repo` origin reads
`README.md` from `.cache/checkout/<name>/` at the checked-out commit. Set
`path` on an origin to use a different tracked Markdown entry page. A Git
checkout at that location is required for repository sources.

Adding a `discovery` block enables candidate discovery. For a
`sitemap` or `llms-txt` index, set `discovery.url`. Reported candidates are
scoped to the origin's host and URL path. To discover tracked Markdown files
in the checkout, use `discovery = { type = "checkout"; path = "docs"; };`.

- `refs discover [name]` lists new, approved, and missing candidates.
- `refs sync [name]` refreshes the configured entry pages and approved docs.
- Omitting the reference name selects all configured references.

Approve individual pages in `reference-docs/<name>.json` at the consuming
repository root. The file maps origin names to arrays of URLs or checkout
paths. For example, `{"docs":["https://example.org/docs/quickstart"]}`. Commit
the approval files and ignore the generated `.cache/reference-docs/` directory.

Each reference gets an `index.md` and Markdown pages with their sources and
fetch times or Git commits. A failed page refresh keeps the previous copy
when available, marks it stale in the index, and returns a failing exit code.

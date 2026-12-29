import argparse
from contextlib import contextmanager
from copy import deepcopy
import curses
from dataclasses import dataclass, field
import fcntl
import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path, PurePosixPath
import re
import subprocess
import sys
from tempfile import NamedTemporaryFile
from urllib.parse import quote, unquote, urldefrag, urljoin, urlsplit
from urllib.request import Request, urlopen
import xml.etree.ElementTree as xml

from bs4 import BeautifulSoup
from markdownify import markdownify


MARKDOWN_SUFFIXES = {".md", ".mdx", ".markdown"}
MAX_DOWNLOAD = 5 * 1024 * 1024


def git(directory, *arguments):
    result = subprocess.run(
        ["git", "-C", str(directory), *arguments],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, encoding="utf-8",
        check=False,
    )
    if result.returncode:
        raise ValueError(result.stderr.strip() or f"git {arguments[0]} failed")
    return result.stdout


def reference_git(checkout, *arguments):
    if not (checkout / ".git").exists():
        raise ValueError(f"missing reference checkout: {checkout}")
    return git(checkout, *arguments)


def fetch(url):
    if urlsplit(url).scheme != "https":
        raise ValueError(f"expected an HTTPS URL: {url}")
    request = Request(url, headers={"User-Agent": "refs (reference documentation cache)"})
    with urlopen(request, timeout=20) as response:
        data = response.read(MAX_DOWNLOAD + 1)
        if len(data) > MAX_DOWNLOAD:
            raise ValueError(f"response exceeds {MAX_DOWNLOAD} bytes")
        resolved = response.geturl()
        if urlsplit(resolved).scheme != "https":
            raise ValueError(f"redirected to a non-HTTPS URL: {resolved}")
        return data.decode(response.headers.get_content_charset() or "utf-8"), (
            resolved, response.headers.get_content_type()
        )


def web_markdown(url):
    content, (resolved, media_type) = fetch(url)
    if media_type in {"text/plain", "text/markdown"}:
        return content
    if media_type not in {"text/html", "application/xhtml+xml"}:
        raise ValueError(f"unsupported page type: {media_type}")
    document = BeautifulSoup(content, "html.parser")
    content = document.select_one("main, [role=main]") or document.article or document.body
    if content is None:
        raise ValueError("page has no document body")
    for element in content.select("script, style, nav, footer, aside, noscript"):
        element.decompose()
    for element in content.select("a[href], img[src]"):
        attribute = "href" if element.name == "a" else "src"
        element[attribute] = urljoin(resolved, element[attribute])
    return markdownify(str(content), heading_style="ATX")


def sitemap_pages(url, pending_limit=20):
    pending = [url]
    visited = set()
    for index in pending:
        if index in visited:
            continue
        if len(visited) >= pending_limit:
            raise ValueError(f"sitemap uses more than {pending_limit} index files")
        visited.add(index)
        content, _ = fetch(index)
        document = xml.fromstring(content)
        locations = [node.text.strip() for node in document.findall("./*/{*}loc") if node.text]
        if document.tag.split("}")[-1] == "sitemapindex":
            pending.extend(location for location in locations
                           if urlsplit(location).netloc == urlsplit(url).netloc)
        else:
            yield from locations


def in_scope(url, origin_url):
    page, origin = urlsplit(url), urlsplit(origin_url)
    prefix = unquote(origin.path).rstrip("/")
    path = unquote(page.path).rstrip("/")
    return (page.scheme == "https" and page.netloc == origin.netloc
            and (path == prefix or path.startswith(prefix + "/")))


def candidates(origin, checkout):
    discovery = origin["discovery"]
    if discovery is None:
        return set()
    if discovery["type"] == "checkout":
        directory = discovery["path"]
        local_path(directory)
        files = reference_git(checkout, "ls-tree", "-r", "-z", "--name-only", "HEAD", "--", directory)
        return {file for file in files.split("\0") if Path(file).suffix.lower() in MARKDOWN_SUFFIXES}
    index_url, origin_url = discovery["url"], origin["url"]
    if not index_url or not origin_url:
        raise ValueError("web discovery requires both an origin URL and an index URL")
    if discovery["type"] == "llms-txt":
        content, (resolved, _) = fetch(index_url)
        links = (urljoin(resolved, match) for match in re.findall(r"\]\(([^\s)]+)\)", content))
    else:
        links = sitemap_pages(index_url)
    return {urldefrag(link).url for link in links if in_scope(link, origin_url)}


def local_path(value):
    if not value:
        raise ValueError("missing checkout path")
    path = PurePosixPath(value)
    if path.is_absolute() or ".." in path.parts or ":" in value or str(path) == ".":
        raise ValueError(f"invalid checkout path: {value}")
    return path


def atomic_write(path, content):
    path.parent.mkdir(parents=True, exist_ok=True)
    with NamedTemporaryFile("w", encoding="utf-8", dir=path.parent, delete=False) as temporary:
        name = Path(temporary.name)
        try:
            temporary.write(content)
            temporary.close()
            name.replace(path)
        finally:
            name.unlink(missing_ok=True)


def page_filename(source):
    path = urlsplit(source).path
    stem = Path(path.rstrip("/")).stem or "index"
    slug = re.sub(r"[^a-zA-Z0-9-]+", "-", stem).strip("-")[:64] or "page"
    digest = hashlib.sha256(source.encode()).hexdigest()[:12]
    return f"{slug}-{digest}.md"


def decisions_path(directory, name):
    return directory / f"{name}.json"


def load_decisions(directory, name, origins):
    path = decisions_path(directory, name)
    if not path.exists():
        return {}
    result = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(result, dict):
        raise ValueError(f"{path}: expected an object keyed by origin")
    decisions = {}
    for origin, choices in result.items():
        if isinstance(choices, list):
            choices = {"approved": choices}
        if origin not in origins or not isinstance(choices, dict):
            raise ValueError(f"{path}: invalid decisions for origin {origin}")
        pages = {}
        for decision, sources in choices.items():
            if decision not in {"approved", "rejected"} or not isinstance(sources, list):
                raise ValueError(f"{path}: expected approved or rejected page lists for {origin}")
            for source in sources:
                if not isinstance(source, str) or not source or source in pages:
                    raise ValueError(f"{path}: invalid or duplicate page in {origin}")
                pages[source] = decision
        if pages:
            decisions[origin] = pages
    return decisions


@contextmanager
def lock_decisions(root):
    lock_path = root / ".cache" / "reference-docs" / ".decisions.lock"
    lock_path.parent.mkdir(parents=True, exist_ok=True)
    with lock_path.open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


def save_decisions(root, directory, originals, updated, references):
    changed = [name for name in originals if originals[name] != updated[name]]
    if not changed:
        return []
    with lock_decisions(root):
        for name in changed:
            if load_decisions(directory, name, references[name]["origins"]) != originals[name]:
                raise ValueError(f"{decisions_path(directory, name)} changed during review. Run discovery again.")
        for name in changed:
            serialized = {
                origin: {
                    decision: sorted(source for source, selected in pages.items() if selected == decision)
                    for decision in ("approved", "rejected")
                }
                for origin, pages in updated[name].items()
            }
            atomic_write(decisions_path(directory, name), json.dumps(serialized, indent=2, sort_keys=True) + "\n")
    return changed


def entry(origin_name, origin):
    return origin["path"] or ("README.md" if origin_name == "repo" else origin["url"])


def cache_page(checkout, repo_url, source, output):
    if urlsplit(source).scheme:
        citation = source
        provenance = f"Fetched {datetime.now(timezone.utc).isoformat(timespec='seconds')}"
        content = web_markdown(source)
    else:
        path = local_path(source)
        if not repo_url:
            raise ValueError("checkout pages require a repo origin")
        checked_out_url = reference_git(checkout, "remote", "get-url", "origin").strip()
        if checked_out_url != repo_url:
            raise ValueError(f"checkout origin is {checked_out_url}, expected {repo_url}")
        commit = reference_git(checkout, "rev-parse", "HEAD").strip()
        content = reference_git(checkout, "show", f"{commit}:{path}")
        citation = f"{repo_url.removesuffix('.git').rstrip('/')}/blob/{commit}/{quote(str(path))}"
        provenance = f"Git commit `{commit}`"
    if not content.strip():
        raise ValueError("page is empty")
    atomic_write(output, f"Source: <{citation}>\n{provenance}\n\n{content.strip()}\n")


def sync_origin(origin_name, origin, approved, checkout, repo_url, destination, index):
    failed = False
    sources = dict.fromkeys(source for source in [entry(origin_name, origin), *approved] if source)
    for source in sources:
        output = Path(origin_name) / page_filename(source)
        cache_path = destination / output
        try:
            cache_page(checkout, repo_url, source, cache_path)
            state = ""
        except (OSError, ValueError) as error:
            failed = True
            state = " (stale)" if cache_path.is_file() else " (unavailable)"
            print(f"{origin_name}: {source}: {error}", file=sys.stderr)
        if cache_path.is_file():
            index.append(f"- [`{source}`]({output.as_posix()}){state}")
        else:
            index.append(f"- `{source}`{state}")
    origin_directory = destination / origin_name
    if origin_directory.is_dir():
        filenames = {page_filename(source) for source in sources}
        for cached_page in origin_directory.iterdir():
            if re.fullmatch(r"[a-zA-Z0-9-]+-[a-f0-9]{12}\.md", cached_page.name) and cached_page.name not in filenames:
                cached_page.unlink()
    return failed


def sync_reference(root, name, origins, decisions):
    checkout = root / ".cache" / "checkout" / name
    destination = root / ".cache" / "reference-docs" / name
    repo_url = origins.get("repo", {}).get("url")
    index = [f"# {name} reference docs", ""]
    failed = False
    for origin_name, origin in origins.items():
        approved = [source for source, status in decisions.get(origin_name, {}).items()
                    if status == "approved"]
        index.extend([f"## {origin_name}", ""])
        try:
            failed |= sync_origin(origin_name, origin, approved, checkout, repo_url, destination, index)
        except (OSError, ValueError) as error:
            print(f"{name}/{origin_name}: {error}", file=sys.stderr)
            failed = True
        index.append("")
    atomic_write(destination / "index.md", "\n".join(index))
    print(f"  {destination / 'index.md'}")
    return failed


@dataclass
class ReviewPage:
    reference: str
    origin: str
    source: str
    found: bool

    def status(self, decisions):
        return decisions[self.reference].get(self.origin, {}).get(self.source, "new")

    def decide(self, decisions, status):
        if self.status(decisions) == status:
            return
        origins = decisions[self.reference]
        pages = origins.setdefault(self.origin, {})
        if status == "new":
            pages.pop(self.source, None)
            if not pages:
                origins.pop(self.origin)
        else:
            pages[self.source] = status

    def label(self, decisions):
        state = self.status(decisions)
        return f"{state} (missing)" if not self.found else state


@dataclass
class ReviewNode:
    title: str
    page: ReviewPage | None = None
    children: dict = field(default_factory=dict)
    expanded: bool = False

    def pages(self):
        if self.page is not None:
            yield self.page
        for child in self.children.values():
            yield from child.pages()

    def add_page(self, parts, page):
        branches, label = parts[:-1], parts[-1]
        current = self
        for branch in branches:
            current = current.children.setdefault((branch, True), ReviewNode(branch))
        current.children[(page.source, False)] = ReviewNode(label, page=page)

    def visible_rows(self, depth, query, decisions):
        if self.page:
            text = f"{self.title} {self.page.source} {self.page.label(decisions)}".casefold()
            return [(depth, self)] if query in text else []
        children = sorted(self.children.values(), key=lambda child: (child.page is not None, child.title))
        rows = []
        if self.expanded or query:
            for child in children:
                rows.extend(child.visible_rows(depth + 1, query, decisions))
        return [(depth, self), *rows] if rows or not query else []

    def label(self, decisions):
        if self.page:
            return f"{self.title}  [{self.page.label(decisions)}]"
        pages = [page for page in self.pages() if page.found]
        approved = sum(page.status(decisions) == "approved" for page in pages)
        rejected = sum(page.status(decisions) == "rejected" for page in pages)
        return f"{self.title}/  {approved} approved  {rejected} rejected  {len(pages) - approved - rejected} new"

    def decide(self, decisions, status):
        for page in self.pages():
            if self.page or page.found:
                page.decide(decisions, status)


def page_parts(source, origin):
    parsed = urlsplit(source)
    path = unquote(parsed.path).strip("/")
    if parsed.scheme:
        base = unquote(urlsplit(origin["url"] or "").path).strip("/")
    else:
        base = (origin["discovery"] or {}).get("path") or ""
    if base:
        path = path.removeprefix(base.rstrip("/") + "/")
    parts = [part for part in path.split("/") if part] or [source]
    if parsed.query:
        parts[-1] += "?" + parsed.query
    return parts


def discover_reference(root, name, origins, decisions, plain):
    tree = ReviewNode(name, expanded=True)
    checkout = root / ".cache" / "checkout" / name
    failed = False
    for origin_name, origin in origins.items():
        selected = decisions.get(origin_name, {})
        if not origin["discovery"] and not selected:
            continue
        try:
            found = candidates(origin, checkout) if origin["discovery"] else set(selected)
        except (OSError, ValueError, xml.ParseError) as error:
            print(f"{name}/{origin_name}: {error}", file=sys.stderr)
            failed = True
            continue
        found.discard(entry(origin_name, origin))
        node = ReviewNode(origin_name, expanded=True)
        tree.children[(origin_name, True)] = node
        if plain:
            print(f"  {origin_name}")
        for source in sorted(found | selected.keys()):
            page = ReviewPage(name, origin_name, source, source in found)
            node.add_page(page_parts(source, origin), page)
            if plain:
                print(f"    {page.label({name: decisions}):18} {source}")
    return tree, failed


def draw_line(screen, row, text, style=0):
    height, width = screen.getmaxyx()
    if 0 <= row < height and width > 1:
        screen.addnstr(row, 0, text, width - 1, style)


def review_changes(trees, originals, updated):
    counts = dict.fromkeys(("approved", "rejected", "new"), 0)
    revised = 0
    for tree in trees:
        for page in tree.pages():
            before, after = page.status(originals), page.status(updated)
            if before != after:
                counts[after] += 1
                revised += before != "new"
    return counts, revised


def review(screen, trees, originals):
    decisions = deepcopy(originals)
    cursor = 0
    offset = 0
    query = ""
    editing_query = False
    confirming = False
    while True:
        rows = [row for tree in trees for row in tree.visible_rows(0, query.casefold(), decisions)]
        cursor = min(cursor, max(0, len(rows) - 1))
        height, _ = screen.getmaxyx()
        body_height = max(1, height - 4)
        offset = max(0, min(offset, cursor), cursor - body_height + 1)
        screen.erase()
        draw_line(screen, 0, "Reference docs review", curses.A_BOLD)
        draw_line(screen, 1, f"Filter: {query}" if editing_query or query else "↑/↓ Navigate  ←/→ Collapse/expand  / Filter")
        if not rows:
            draw_line(screen, 2, "No matching pages")
        for index, (depth, node) in enumerate(rows[offset:offset + body_height], offset):
            marker = " " if node.page else "-" if node.expanded or query else "+"
            draw_line(screen, 2 + index - offset, f"{'  ' * depth}{marker} {node.label(decisions)}",
                      curses.A_REVERSE if index == cursor else 0)
        counts, revised = review_changes(trees, originals, decisions)
        if confirming:
            draw_line(screen, height - 2, f"Approve {counts['approved']}  Reject {counts['rejected']}  "
                      f"Reset {counts['new']}  ({revised} previous decisions changed)", curses.A_BOLD)
            draw_line(screen, height - 1, "y Save and sync   n Keep reviewing")
        else:
            draw_line(screen, height - 2, rows[cursor][1].page.source if rows and rows[cursor][1].page else "")
            draw_line(screen, height - 1, "a Approve  r Reject  u Reset  Enter Save & sync  q Discard")
        screen.refresh()
        key = screen.get_wch()
        if confirming:
            if key in ("y", "Y"):
                return decisions
            confirming = False
        elif editing_query:
            if key in ("\n", "\r", curses.KEY_ENTER, "\x1b"):
                editing_query = False
            elif key in (curses.KEY_BACKSPACE, "\x7f", "\b"):
                query = query[:-1]
            elif isinstance(key, str) and key.isprintable():
                query += key
            cursor = 0
        elif key in ("q", "Q"):
            return None
        elif key == "/":
            editing_query = True
        elif key == "\x1b":
            query = ""
        elif key in ("\n", "\r", curses.KEY_ENTER):
            if any(counts.values()):
                confirming = True
            else:
                return None
        elif rows:
            depth, node = rows[cursor]
            if key in (curses.KEY_DOWN, "j"):
                cursor = min(cursor + 1, len(rows) - 1)
            elif key in (curses.KEY_UP, "k"):
                cursor = max(0, cursor - 1)
            elif key == curses.KEY_RIGHT and not node.page:
                node.expanded = True
            elif key == curses.KEY_LEFT:
                if node.expanded:
                    node.expanded = False
                elif depth:
                    cursor = next(index for index in range(cursor - 1, -1, -1) if rows[index][0] < depth)
            elif key in ("a", "r", "u", " "):
                status = {"a": "approved", "r": "rejected", "u": "new"}.get(key)
                if status is None:
                    pages = [page for page in node.pages() if node.page or page.found]
                    status = "rejected" if all(page.status(decisions) == "approved" for page in pages) else "approved"
                node.decide(decisions, status)


def sync_selected(root, directory, references, names):
    failed = False
    for name in names:
        print(name, flush=True)
        try:
            origins = references[name]["origins"]
            with lock_decisions(root):
                failed |= sync_reference(root, name, origins, load_decisions(directory, name, origins))
        except (OSError, ValueError) as error:
            print(f"{name}: {error}", file=sys.stderr)
            failed = True
    return failed


def main():
    references = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    parser = argparse.ArgumentParser(prog="refs")
    parser.add_argument("action", choices=["list", "discover", "sync"])
    parser.add_argument("reference", nargs="?", choices=sorted(references), metavar="reference")
    parser.add_argument("--decisions-directory", type=Path, default=Path("reference-docs"),
                        help="directory for saved decisions, relative to the repository")
    parser.add_argument("--plain", action="store_true", help="print discovery results without keyboard review")
    parser.add_argument("--tag", action="append", default=[], metavar="TAG",
                        help="list only references matching every supplied tag")
    args = parser.parse_args(sys.argv[2:])
    if args.action == "list":
        if args.reference or args.plain:
            parser.error("usage: refs list [--tag TAG ...]")
        for name, reference in sorted(references.items()):
            tags = reference.get("tags", [])
            if all(tag in tags for tag in args.tag):
                url = reference["origins"].get("repo", {}).get("url") or ""
                print(name, url, ",".join(tags), sep="\t")
        return 0
    if args.tag:
        parser.error("--tag is only supported by refs list")
    try:
        root = Path(git(Path.cwd(), "rev-parse", "--show-toplevel").strip())
    except ValueError as error:
        parser.error(str(error))
    directory = root / args.decisions_directory
    plain = args.plain or not (sys.stdin.isatty() and sys.stdout.isatty())
    failed = False
    decisions = {}
    trees = []
    names = [args.reference] if args.reference else sorted(references)
    for name in names:
        try:
            origins = references[name]["origins"]
            for identifier in (name, *origins):
                if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_-]*", identifier):
                    raise ValueError(f"invalid reference or origin name: {identifier}")
            decisions[name] = load_decisions(directory, name, origins)
            if args.action == "discover":
                print(name, flush=True)
                tree, discovery_failed = discover_reference(root, name, origins, decisions[name], plain)
                trees.append(tree)
                failed |= discovery_failed
        except (OSError, ValueError) as error:
            print(f"{name}: {error}", file=sys.stderr)
            failed = True
    if args.action == "sync":
        failed |= sync_selected(root, directory, references, decisions)
    elif not plain and any(tree.children for tree in trees):
        try:
            updated = curses.wrapper(review, trees, decisions)
            if updated is not None:
                changed = save_decisions(root, directory, decisions, updated, references)
                failed |= sync_selected(root, directory, references, changed)
        except KeyboardInterrupt:
            return 130
        except (OSError, ValueError, curses.error) as error:
            print(f"refs: {error}", file=sys.stderr)
            failed = True
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())

import argparse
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


def load_approvals(root, name, origins):
    path = root / "reference-docs" / f"{name}.json"
    if not path.exists():
        return {}
    result = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(result, dict):
        raise ValueError(f"{path}: expected an object keyed by origin")
    for origin, sources in result.items():
        if origin not in origins or not isinstance(sources, list) or any(
            not isinstance(source, str) or not source for source in sources
        ):
            raise ValueError(f"{path}: expected a list of page URLs or checkout paths for {origin}")
    return result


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


def run_reference(action, root, name, origins):
    checkout = root / ".cache" / "checkout" / name
    destination = root / ".cache" / "reference-docs" / name
    repo_url = origins.get("repo", {}).get("url")
    approved = load_approvals(root, name, origins)
    index = [f"# {name} reference docs", ""]
    failed = False
    for origin_name, origin in origins.items():
        if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_-]*", origin_name):
            raise ValueError(f"invalid origin name: {origin_name}")
        selected = approved.get(origin_name, [])
        try:
            if action == "sync":
                index.extend([f"## {origin_name}", ""])
                failed |= sync_origin(origin_name, origin, selected, checkout, repo_url, destination, index)
                index.append("")
            elif origin["discovery"]:
                print(f"  {origin_name}")
                found = candidates(origin, checkout)
                found.discard(entry(origin_name, origin))
                for source in sorted(found | set(selected)):
                    state = "new" if source not in selected else "approved" if source in found else "missing"
                    print(f"    {state:8} {source}")
        except (OSError, ValueError, xml.ParseError) as error:
            print(f"{name}/{origin_name}: {error}", file=sys.stderr)
            failed = True
    if action == "sync":
        atomic_write(destination / "index.md", "\n".join(index))
        print(f"  {destination / 'index.md'}")
    return failed


def main():
    references = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    parser = argparse.ArgumentParser(prog="refs")
    parser.add_argument("action", choices=["discover", "sync"])
    parser.add_argument("reference", nargs="?", choices=sorted(references), metavar="reference")
    args = parser.parse_args(sys.argv[2:])
    try:
        root = Path(git(Path.cwd(), "rev-parse", "--show-toplevel").strip())
    except ValueError as error:
        parser.error(str(error))
    failed = False
    for name in [args.reference] if args.reference else sorted(references):
        print(name, flush=True)
        try:
            if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_-]*", name):
                raise ValueError(f"invalid reference name: {name}")
            failed |= run_reference(args.action, root, name, references[name]["origins"])
        except (OSError, ValueError) as error:
            print(f"{name}: {error}", file=sys.stderr)
            failed = True
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())

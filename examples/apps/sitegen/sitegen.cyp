# sitegen: builds a web site from a folder of Markdown files.
#
#   sitegen demo out [--drafts] [--force] [--page-size N] [-v]
#
#   SOURCE/site.json      name, url, language ...
#   SOURCE/content/**.md  pages; "---" key: value lines "---" at the top
#   SOURCE/templates/     post.html, index.html, tag.html
#   SOURCE/static/        copied as it is
import argparse
import hashlib
import json
import logging
import os
import re
import shutil
import sys
import time
from collections import defaultdict
from datetime import date
from json import Value
from markdown import Document
from template import Environment, TemplateError, folder_loader, html_escape

log = logging.getLogger("sitegen")

NOT_WORD = re.compile(r"[^\w]+")
TAG = re.compile(r"<[^>]+>")

class SiteError(Exception):
    pass

class Post:
    path: str
    title: str
    day: date
    tags: list[str]
    draft: bool
    slug: str
    html: str
    words: int
    extra: dict[str, str]
    toc: list[(int, str, str)]

    @property
    def url(self):
        return f"/{self.day.year}/{self.slug}.html"

    @property
    def minutes(self):
        return max(1, round(self.words / 200))

    def summary(self, limit=160):
        text = TAG.sub("", self.html)
        text = " ".join(text.split())
        if len(text) <= limit:
            return text
        return text[:limit].rsplit(" ", 1)[0] + "…"

    def to_json(self):
        return json.of({
            "title": json.of(self.title), "url": json.of(self.url), "date": json.of(self.day.isoformat()),
            "tags": json.of(sorted(self.tags)), "body": json.of(self.html), "summary": json.of(self.summary()),
            "minutes": json.of(self.minutes), "extra": json.of(self.extra),
            "toc": json.of([{"level": json.of(n), "text": json.of(text), "id": json.of(id)} for n, text, id in self.toc]),
        })

def front_matter(text, path):
    if not text.startswith("---\n"):
        return {}, text
    end = text.find("\n---\n", 3)
    if end < 0:
        raise SiteError(f"{path}: the header is not closed with ---")
    fields = {}
    for n, line in enumerate(text[4:end].split("\n"), 2):
        if not line.strip() or line.startswith("#"):
            continue
        key, colon, value = line.partition(":")
        if not colon:
            raise SiteError(f"{path}:{n}: expected 'key: value', found {line!r}")
        fields[key.strip().lower()] = value.strip().strip('"')
    return fields, text[end + 5:]

def slugify(title):
    slug = NOT_WORD.sub("-", title.lower()).strip("-")
    return slug or "page"

def read_post(path):
    with open(path, encoding="utf-8") as f:
        fields, body = front_matter(f.read(), path)
    doc = Document(body)
    fallback = doc.toc[0][1] if doc.toc else os.path.basename(path)
    title = fields.pop("title", None) or fallback
    try:
        day = date.fromisoformat(fields.pop("date", "1970-01-01"))
    except ValueError as e:
        raise SiteError(f"{path}: {e}")
    tags = [t.strip() for t in fields.pop("tags", "").split(",") if t.strip()]
    draft = fields.pop("draft", "no").lower() in ("yes", "true", "1")
    slug = fields.pop("slug", None) or slugify(title)
    return Post(path, title, day, tags, draft, slug, doc.to_html(), len(body.split()), fields, doc.toc)

def find_files(root, extension):
    for folder, dirs, files in os.walk(root):
        dirs.sort()
        for name in sorted(files):
            if name.endswith(extension):
                yield os.path.join(folder, name)

class Site:
    def __init__(self, source: str, output: str, force: bool = False):
        self.source = source
        self.output = output
        self.force = force
        self.written = 0
        self.same = 0
        self.kept: set[str] = set()
        with open(os.path.join(source, "site.json")) as f:
            self.config = json.load(f)
        self.env = Environment(folder_loader(os.path.join(source, "templates")))
        self.posts: list[Post] = []

    # Files are only touched when their content changes
    def write(self, url, text):
        path = os.path.join(self.output, *url.strip("/").split("/"))
        if url in self.kept:
            raise SiteError(f"two pages want the address {url}")
        self.kept.add(url)
        data = text.encode()
        if not self.force and os.path.exists(path):
            with open(path, "rb") as f:
                if hashlib.sha256(f.read_bytes()).digest() == hashlib.sha256(data).digest():
                    self.same += 1
                    return
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write_bytes(data)
        self.written += 1
        log.debug(f"wrote {url} ({len(data)} bytes)")

    def load(self, drafts):
        problems = []
        for path in find_files(os.path.join(self.source, "content"), ".md"):
            try:
                post = read_post(path)
            except SiteError as e:
                problems.append(str(e))
                continue
            if post.draft and not drafts:
                log.info(f"draft skipped: {post.title}")
                continue
            self.posts.append(post)
        if problems:
            raise SiteError("\n".join(problems))
        self.posts.sort(key=lambda p: (p.day, p.title), reverse=True)

    def page(self, template, url, data):
        self.write(url, self.env.render(template, json.of(data)))

    def build(self, page_size):
        site = self.config
        for i, post in enumerate(self.posts):
            newer = self.posts[i - 1] if i > 0 else None
            older = self.posts[i + 1] if i + 1 < len(self.posts) else None
            self.page("post.html", post.url, {"site": site, "post": json.of(post), "newer": json.of(newer), "older": json.of(older)})
        chunks = [self.posts[i:i + page_size] for i in range(0, len(self.posts), page_size)] or [[]]
        for n, chunk in enumerate(chunks, 1):
            self.page("index.html", index_url(n), {
                "site": site, "posts": json.of(chunk), "number": json.of(n), "total": json.of(len(chunks)),
                "previous": json.of(index_url(n - 1) if n > 1 else None), "next": json.of(index_url(n + 1) if n < len(chunks) else None)})
        by_tag = defaultdict(list)
        for post in self.posts:
            for tag in post.tags:
                by_tag[tag].append(post)
        for tag, posts in sorted(by_tag.items(), key=lambda kv: kv[0]):
            self.page("tag.html", f"/tags/{slugify(tag)}.html", {"site": site, "tag": json.of(tag), "posts": json.of(posts)})
        self.write("/feed.xml", self.feed())
        self.write("/search.json", json.dumps([{"t": p.title, "u": p.url} for p in self.posts], ensure_ascii=False))
        static = os.path.join(self.source, "static")
        if os.path.isdir(static):
            shutil.copytree(static, os.path.join(self.output, "static"), dirs_exist_ok=True)
        return {tag: len(posts) for tag, posts in by_tag.items()}

    def feed(self):
        base = self.config["url"].as_str().rstrip("/")
        items = "".join(
            f"<item><title>{html_escape(p.title)}</title><link>{base}{p.url}</link>"
            f"<pubDate>{p.day.strftime('%a, %d %b %Y')} 00:00:00 +0000</pubDate>"
            f"<description>{html_escape(p.summary())}</description></item>\n"
            for p in self.posts[:20])
        return (f'<?xml version="1.0" encoding="utf-8"?>\n<rss version="2.0"><channel>'
                f"<title>{html_escape(self.config['name'].as_str())}</title><link>{base}/</link>\n{items}</channel></rss>\n")

    # Pages of an earlier run whose source is gone
    def clean(self):
        removed = 0
        for path in list(find_files(self.output, ".html")):
            url = "/" + os.path.relpath(path, self.output).replace(os.sep, "/")
            if url not in self.kept:
                os.remove(path)
                removed += 1
        return removed

def index_url(n):
    return "/index.html" if n == 1 else f"/page{n}.html"

def main():
    p = argparse.ArgumentParser("sitegen", description="Builds a web site from Markdown files.")
    source = p.add_argument("source")
    output = p.add_argument("output")
    drafts = p.add_flag("--drafts", help="include drafts")
    force = p.add_flag("--force", help="write every file again")
    page_size = p.add_argument("--page-size", type=int, default=5, help="posts per index page")
    verbose = p.add_count("--verbose", "-v")
    p.parse_args()
    logging.basicConfig(level=[logging.WARNING, logging.INFO, logging.DEBUG][min(verbose.value, 2)], format="%(levelname)s %(message)s")
    start = time.perf_counter()
    try:
        site = Site(source.value, output.value, force.value)
        site.load(drafts.value)
        tags = site.build(page_size.value)
        removed = site.clean()
    except (SiteError, TemplateError, json.JSONDecodeError, OSError) as e:
        sys.exit(f"sitegen: {e}")
    print(f"{len(site.posts)} posts, {site.written} files written, {site.same} unchanged, {removed} removed")
    for tag, n in sorted(tags.items(), key=lambda kv: (-kv[1], kv[0])):
        print(f"  {tag}: {n}")
    log.info(f"took {time.perf_counter() - start:.2f}s")

main()

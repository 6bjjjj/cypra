from web.core import Tone, Size, Look, Side
from web.ui import *

test "every component renders":
    links = [Nav("Home", "/", icon="home"), Nav("Docs", "/docs")]
    page = (navbar("Acme", links, actions=button("Sign up", "/signup")), hero("Title", "Lead", button("Go", "/go", icon="arrow-right"), eyebrow="New", art=card("x")),
            grid(feature("bolt", "Fast", "Very"), price("Team", "$12", "month", ["One", "Two"], button("Choose", "/c"), best=True), quote("Good", "Ann Lee", "CTO"), cols=3),
            stack(stat("Revenue", "$4k", change="+3%", trend=[1.0, 2.0, 3.0]), badge("new", Tone.BRAND), avatar("Ali Hassan"), alert("Careful", tone=Tone.WARN, title="Note")),
            row(toast("Saved"), progress(40.0, "Upload"), spinner("Loading"), skeleton(3), empty_state("Nothing", "Yet", button("Add", "/add"))),
            dialog("ask", "Ask", "Sure?"), drawer("side", "Menu", "links"), popover("pop", "More", "x"), tooltip("?", "help"), menu("m", "Menu", links),
            accordion(fold("Q", "A", open=True, group="faq"), fold("Q2", "A2", group="faq")), carousel("a", "b", label="Slides"), command("find", links),
            button("Open", opens="ask"), copy_button("abc"), kbd("Ctrl"), code("x = 1"), link("here", "/x", current=True), pagination(3, 9, "/p"),
            breadcrumbs(links), tabs(links, here="/"), sidebar("Acme", links, here="/docs"), logos("A", "B"), cta("Start", button("Now", "/n"), lead="Free"),
            split(box("side", pad=2), section("main", title="Main", id="intro")), content("c"), footer("2026"), heading("H", level=1), text("t", tone=Tone.SOFT, size=Size.S))
    html = stack(page).markup
    assert html.count("<") > 100 and "style=" not in html and "<script" not in html and " onclick" not in html

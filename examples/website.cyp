# A tour of the web kit: a landing page, a dashboard, a form and the movements, written in Cypra only.
#
#     cypra run examples/website.cyp            then open http://localhost:8770
#
# All names, numbers, prices and quotes in it are made up.
import secrets, sys
from web.app import App, Ctx
from web.theme import theme
from web.core import Tone, Size, Look, Side, Html
from web.ui import navbar, hero, button, Nav, content, grid, row, stack, section, card, feature, price, quote, logos, cta, stat, badge, avatar, alert, toast, progress, accordion, fold, carousel, dialog, drawer, menu, popover, tooltip, command, footer, sidebar, split, heading, text, kbd, code, link, copy_button, tabs, breadcrumbs, skeleton, spinner, empty_state, box
from web.forms import Form, Field, Kind, State, form, theme_toggle, post_button
from web.data import cell, num, mark, data_table
from web.charts import lines, bars, donut
from web.motion import enter, reveal, stagger, parallax, scroll_progress, lift, shine, border_beam, shared, marquee, gradient_text, blur_words, typewriter, ticker, spotlight, tilt, magnetic

MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
VISITS = [12.0, 19.0, 17.0, 24.0, 31.0, 28.0, 36.0, 44.0, 41.0, 52.0, 58.0, 67.0]
SIGNUPS = [3.0, 6.0, 5.0, 9.0, 12.0, 10.0, 14.0, 18.0, 17.0, 23.0, 27.0, 33.0]

def pages() -> list[Nav]: return [Nav("Home", "/", "home"), Nav("Dashboard", "/dashboard", "chart"), Nav("Motion", "/motion", "bolt"), Nav("Sign up", "/signup", "user")]

def top(ctx: Ctx): return navbar("Cypra kit", pages(), actions=(theme_toggle(ctx), button("Start", "/signup", size=Size.S)), here=ctx.req.path)

def home(ctx: Ctx):
    preview = border_beam(card(row(badge("Live", Tone.GOOD), text("Visits this year", tone=Tone.SOFT), spread=True), lines(MONTHS, {"visits": VISITS}, area=True, unit="k")))
    hero_part = hero("Pages that feel alive, without the weight", "Components, motion and charts written in Cypra. Rendered on the server, safe by construction, and almost no JavaScript reaches the browser.",
                     button("See the dashboard", "/dashboard", size=Size.L, icon="arrow-right"), button("Watch the motion", "/motion", look=Look.GHOST, tone=Tone.PLAIN, size=Size.L),
                     eyebrow="Server rendered in one language", art=preview)
    cards = stagger(
        spotlight(feature("bolt", "Fast by design", "The server writes the finished page. The browser only draws it: no framework to download, no hydration to wait for.")),
        spotlight(feature("shield", "Safe by construction", "Text stays text. Links, styles and forms are checked, and a strict security policy is sent with every page.")),
        spotlight(feature("layers", "Motion without scripts", "Springs are computed once on the server and played by CSS. It respects visitors who ask for less movement.")),
        spotlight(feature("moon", "Light and dark", "Both themes come from one brand colour, and every text is checked to be readable.")),
        spotlight(feature("globe", "Right to left", "Layouts mirror themselves for Arabic and Hebrew without a second style sheet.")),
        spotlight(feature("code", "One language", "No JSX, no CSS files, no build step: Python-like code that compiles to a native server.")), cols=3)
    plans = grid(
        reveal(price("Starter", "$0", "month", ["3 pages", "Charts", "Community help"], button("Start free", "/signup", look=Look.SOFT))),
        reveal(price("Team", "$19", "month", ["Unlimited pages", "Data tables", "Priority help"], button("Choose Team", "/signup"), best=True), delay=1),
        reveal(price("Company", "$79", "month", ["Everything in Team", "Audit log", "Single sign-on"], button("Talk to us", "/signup", look=Look.GHOST, tone=Tone.PLAIN)), delay=2), cols=3)
    voices = carousel(     # made up, to show the component
        quote("A sample quote: the pages were written in one language, front to back.", "Sample person", "Demo content"),
        quote("A sample quote: the charts came with the theme already on them.", "Another person", "Demo content"),
        quote("A sample quote: security headers and form protection were on from the start.", "A third person", "Demo content"),
        quote("A sample quote: dark mode was one click away.", "A fourth person", "Demo content"), label="Sample quotes")
    questions = accordion(
        fold("Is there really no JavaScript?", "Most pages send none at all. Pages with a copy button, a search box or a pointer effect get one small script of about 1 KB, allowed by its hash.", group="faq", open=True),
        fold("Can I change the colours?", "Give one brand colour. The kit works out the rest and refuses a theme that would be hard to read.", group="faq"),
        fold("What about forms?", "One description makes the page and the checks on the server, and every post must carry a token only this site can make.", group="faq"),
        fold("Does it work in Arabic?", "Yes: set the language and the layout mirrors itself.", group="faq"))
    return ctx.page("Cypra web kit",
        scroll_progress(), top(ctx), hero_part,
        section(marquee("Atlas", "Orbit", "Cedar", "Nimbus", "Quartz", "Harbor", "Juniper"), width=Size.XL),
        section(cards, title="Everything a product page needs", id="features"),
        section(grid(
            card(text("Customers (sample)", tone=Tone.SOFT), heading(ticker(1284), level=2)),
            card(text("Countries (sample)", tone=Tone.SOFT), heading(ticker(36), level=2)),
            card(text("Pages this month (sample)", tone=Tone.SOFT), heading(ticker(184500, suffix="+"), level=2)), cols=3), title="Numbers that roll"),
        section(plans, title="Simple plans", id="pricing"),
        section(voices, title="Quotes in a carousel", id="quotes"),
        section(questions, title="Questions", width=Size.M),
        cta("Build the next page in Cypra", (button("Create your account", "/signup", size=Size.L), button("Read the code", "/motion", look=Look.GHOST, size=Size.L)), lead="No bundles, no hydration, no surprises."),
        footer(text("Cypra web kit"), row(link("Home", "/"), link("Dashboard", "/dashboard"), link("Motion", "/motion"), gap=5)),
        about="Components, motion and charts, written in Cypra")

_ORDERS = [("1042", "Lina Kareem", 240.0, "paid"), ("1041", "Omar <Aziz>", 95.0, "open"), ("1040", "Sara Nasser", 1210.0, "paid"), ("1039", "Yousef Ali", 18.0, "refunded"),
           ("1038", "Huda Salem", 430.0, "paid"), ("1037", "Ali Hassan", 66.0, "open"), ("1036", "Noor Saad", 780.0, "paid"), ("1035", "Rami Fadel", 125.0, "paid")]

def status(s: str) -> Html: return badge(s, Tone.GOOD if s == "paid" else Tone.WARN if s == "open" else Tone.BAD)

def dashboard(ctx: Ctx):
    rows = [[cell(i), cell(name), num(total, f"${total:,.0f}"), mark(status(state))] for i, name, total, state in _ORDERS]
    cards = grid(
        lift(stat("Revenue", "$48,200", change="+12%", trend=VISITS)), lift(stat("Orders", "1,042", change="+4%", trend=SIGNUPS)),
        lift(stat("Refunds", "$310", change="-2%", trend=[9.0, 8.0, 7.0, 7.0, 5.0, 6.0, 4.0, 3.0], good=Side.DOWN)), lift(stat("Active now", "318", trend=[5.0, 8.0, 6.0, 9.0, 12.0, 11.0, 14.0, 15.0])), cols=4)
    charts_part = grid(
        card(lines(MONTHS, {"visits": VISITS, "signups": SIGNUPS}, unit="k"), title="Growth", note="Visits and sign-ups, in thousands", level=2),
        card(donut(["Phone", "Desktop", "Tablet"], [612.0, 340.0, 48.0]), title="Devices", note="Last 30 days", level=2), cols=2)
    return ctx.page("Dashboard", split(sidebar("Cypra kit", pages(), here="/dashboard"), (
        row(heading("Overview", level=1), row(button("Search", look=Look.GHOST, tone=Tone.PLAIN, opens="find", icon="search", size=Size.S), theme_toggle(ctx), button("Export", opens="export", size=Size.S, icon="download"), avatar("Ali Hassan"), gap=2), spread=True),
        cards, charts_part,
        card(bars(MONTHS, SIGNUPS, unit="k", colour=3), title="Sign-ups by month", level=2),
        card(data_table(ctx, ["Order", "Customer", "Total", "Status"], rows, size=5, key="o"), title="Recent orders", note="Press a header to sort: the server does it", level=2),
        row(tooltip("Why numbers?", "A chart also tells its numbers to screen readers"), menu("more", "More", pages()), popover("help", "Help", text("Press Ctrl and the page keeps working without script.")), copy_button("cypra run demo.cyp", "Copy command"), gap=4),
        command("find", pages()),
        dialog("export", "Export orders", text("The file holds the orders you may see."), row(button("Download CSV", "/dashboard", icon="download"), button("Cancel", "/dashboard", look=Look.GHOST, tone=Tone.PLAIN))))))

def motion_page(ctx: Ctx):
    demos = grid(
        card(lift(card("Lift on hover")), title="lift"),
        card(shine(card("Shine on hover")), title="shine"),
        card(border_beam(card("A light runs around")), title="border beam"),
        card(tilt(card("Move the pointer over me")), title="tilt"),
        card(spotlight(card("A light follows the pointer")), title="spotlight"),
        card(row(magnetic(button("Magnetic", "/motion")), gap=2), title="magnetic"),
        cols=3)
    return ctx.page("Motion",
        scroll_progress(), top(ctx),
        section(heading(blur_words("Words come into focus one after the other"), level=1), text(typewriter("This line types itself, one letter at a time."), size=Size.L)),
        section(demos, title="Hover and pointer"),
        section(grid(enter(card("Rises"), side=Side.UP), enter(card("Falls"), side=Side.DOWN, delay=2), enter(card("Slides"), side=Side.START, delay=4), cols=3), title="On arrival"),
        section(stack(*[reveal(card(heading(f"Section {i}"), text("Comes into view as you scroll. Without scroll timelines it is simply there."))) for i in range(1, 6)], gap=4), title="On scroll"),
        section(stack(skeleton(3), row(spinner("Loading"), progress(68.0, "Upload"), gap=4), alert("Saved as a draft.", tone=Tone.GOOD, title="Done"), alert("Your plan ends soon.", tone=Tone.WARN, title="Heads up"),
                      empty_state("No messages yet", "When someone writes, it appears here.", button("Invite people", "/signup", look=Look.SOFT)), gap=4), title="Feedback"),
        footer(text("Cypra web kit"), link("Back to the top", "#kit-main")))

def signup_form() -> Form:
    return Form("/signup", [Field("name", "Your name", low=2, high=60), Field("email", "Email", Kind.EMAIL), Field("password", "Password", Kind.PASSWORD, low=12, hint="At least 12 characters"),
                            Field("plan", "Plan", Kind.SELECT, options=["Starter", "Team", "Company"]), Field("news", "Send me news", Kind.SWITCH, required=False)], submit="Create account")

def signup_view(ctx: Ctx, st: State):
    notes = [alert("Please correct the marked fields.", tone=Tone.BAD)] if not st.ok() else []
    return ctx.page("Sign up", top(ctx), section(card(heading("Create your account", level=1), text("Type something wrong to see the server's checks.", tone=Tone.SOFT), notes, form(signup_form(), st)), width=Size.S))

def signup_submit(ctx: Ctx, st: State) -> str: return "/welcome"

def welcome(ctx: Ctx):
    return ctx.page("Welcome", top(ctx), section(empty_state("You are in", "The form was checked on the server and protected against forgery.", button("Open the dashboard", "/dashboard"), level=1), width=Size.M),
                    toast("Account created"))

def main():
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8770
    app = App(theme(), secrets.token_bytes(32))
    app.get("/", home)
    app.get("/dashboard", dashboard)
    app.get("/motion", motion_page)
    app.get("/welcome", welcome)
    app.form(signup_form(), signup_view, signup_submit)
    app.serve(port)

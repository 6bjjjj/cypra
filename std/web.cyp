# Web sites: components, forms, tables, charts and movement, and a server that protects them. Pages are made on the server; most need no script.
#
#     import secrets
#     from web.app import App
#     from web.theme import theme
#     from web.ui import navbar, Nav, hero, button
#
#     def home(ctx): return ctx.page("Home", navbar("Acme", [Nav("Home", "/")]), hero("Hello", "A page", button("Sign up", "/signup")))
#
#     def main():
#         app = App(theme(brand="#1f6f5c"), secrets.token_bytes(32))
#         app.get("/", home)
#         app.serve(port=8000)
#
# web.app the server, web.ui components, web.forms, web.data tables, web.charts, web.motion, web.theme, web.icons, web.core what parts are made of,
# web.secure escaping, addresses, cookies and headers, web.spring springs as CSS. Names that begin with "_" are the library's own.

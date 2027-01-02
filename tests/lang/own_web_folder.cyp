# A folder `web` of the program comes before the library of that name, file by file; the library itself keeps its own parts.
from web import routes
from web.icons import icon
from web.ui import button
from web.core import render
import web.routes
print(routes.paths(), web.routes.paths()[0], icon("x"))
print(render(("<a>", button("Go", "/go", icon="check"))))

# Cypra for Visual Studio Code

Support for the Cypra programming language (`.cyp` files). Plain JavaScript, no dependencies and no build step.

* Highlighting, including expressions inside f-strings and names in any script (`größe = 5`).
* Errors while you type, types and signatures on hover, go to definition, references, outline, completion, signature
  help and formatting, all from `cypra lsp`.
* **Cypra: Run File** and **Cypra: Test File** in the command palette and next to the editor's title.
* Snippets such as `def`, `class`, `struct`, `enum`, `match`, `test`.

## Install

The [installer of Cypra](https://github.com/6bjjjj/cypra#install) puts the extension into VS Code, too. By hand: download `cypra-vscode.vsix` from the
[releases](https://github.com/6bjjjj/cypra/releases), then `code --install-extension cypra-vscode.vsix`.

The extension needs the `cypra` program. It looks at the setting `cypra.path`, in `PATH`, and in the folder that the installer uses. After installing Cypra while VS Code is
open, run **Cypra: Restart Language Server**; if GCC was installed as well, restart VS Code.

To try a change of the extension without installing it: `code --extensionDevelopmentPath=<this folder>`.

| Setting | Meaning |
|---|---|
| `cypra.path` | the cypra program |
| `cypra.inlayHints` | show inferred types after names without annotation (off by default) |
| `cypra.runArguments` | arguments for **Run File** |

Imported modules are read from disk: save them to see their changes in other files.

[![unit-tests](https://github.com/pusewicz/lsp/workflows/unit-tests/badge.svg?branch=main)](https://github.com/pusewicz/lsp/actions/workflows/unitests.yml?query=branch%3Amain)

Language Server Protocol (LSP) plugin for Vim. You need Vim version 9.2 or above to use this plugin.  This plugin is written using only the Vim9 script.

## Installation

You can install this plugin directly from github using the following steps:

```bash
git clone https://github.com/yegappan/lsp $HOME/.vim/pack/downloads/opt/lsp
vim -u NONE -c "helptags $HOME/.vim/pack/downloads/opt/lsp/doc" -c q
```

After installing the plugin using the above steps, add the following line to
your $HOME/.vimrc file:

```viml
packadd lsp
```

You can also install and manage this plugin using any one of the Vim plugin managers (dein.vim, pathogen, vam, vim-plug, volt, Vundle, etc.).

You will also need to download and install one or more language servers corresponding to the programming languages that you are using. Refer to the https://langserver.org/ page for the list of available language servers.  This plugin doesn't install the language servers.

## Features

The following language server protocol (LSP) features are supported:

* Code completion, with the expansion of snippets
* Completion of Vim command arguments (option values, file names, user-command arguments) from this Vim, for a Vim script language server that asks for it (the `cmdlineCompletion` extension of [vim9ls](https://github.com/h-east/vim9ls))
* Jump to definition, declaration, implementation, type definition
* Peek definition, declaration, implementation, type definition and references
* Display warning and error diagnostics, with their related information and
  unnecessary/deprecated code tags
* Workspace diagnostics: the diagnostics of all the files of a project in a quickfix list
* Find all symbol references
* Document and Workspace symbol search; the position of a workspace symbol that the server sends without one is resolved when you jump to it
* Display code outline
* Rename symbol
* Rename a file with the language servers updating the references to it (e.g. imports and includes), and tell them about the new files that Vim writes (file operations)
* Display type and documentation on hover
* Signature help
* Code action
* Code lens
* Run the commands that a language server offers (`workspace/executeCommand`)
* Display Call hierarchy
* Display Type hierarchy
* Highlight current symbol references
* Formatting code
* Folding code
* Inlay hints, with their tooltips and text edits (e.g. insert an inferred type into the file)
* Document colors, and writing a color another way (e.g. `#ff0000` as `rgb(255 0 0)`)
* Inline completion (ghost text)
* Linked editing (e.g. renaming an HTML tag also renames its closing tag)
* Visually select symbol block/region
* Semantic Highlight (whole buffer with delta updates, or only the lines in view for servers that provide range requests)
* Workspace configuration, which can be changed and sent again without a restart of the language server
* Notify the language servers of changes to the files that they watch, also the changes made outside Vim (with [fswatch](https://github.com/emcrisostomo/fswatch)); a server can be left to watch its own files

## Configuration

To use the plugin features with a particular file type(s), you need to first register a LSP server for that file type(s).

The LSP servers are registered using the `LspAddServer()` function. This function accepts a list of LSP servers.

To register a LSP server, add the following lines to your .vimrc file (use only the LSP servers that you need from the below list).  If you used [vim-plug](https://github.com/junegunn/vim-plug) to install the LSP plugin, the steps are described later in this section.
```viml

" Clangd language server
call LspAddServer([#{
	\    name: 'clangd',
	\    filetype: ['c', 'cpp'],
	\    path: '/usr/local/bin/clangd',
	\    args: ['--background-index']
	\  }])

" Javascript/Typescript language server
call LspAddServer([#{
	\    name: 'typescriptlang',
	\    filetype: ['javascript', 'typescript'],
	\    path: '/usr/local/bin/typescript-language-server',
	\    args: ['--stdio'],
	\  }])

" Go language server
call LspAddServer([#{
	\    name: 'golang',
	\    filetype: ['go', 'gomod'],
	\    path: '/usr/local/bin/gopls',
	\    args: ['serve'],
	\    syncInit: v:true
	\  }])

" Rust language server
call LspAddServer([#{
	\    name: 'rustlang',
	\    filetype: ['rust'],
	\    path: '/usr/local/bin/rust-analyzer',
	\    args: [],
	\    syncInit: v:true
	\  }])
```

The above lines register the language servers for C/C++, Javascript/Typescript, Go and Rust file types. 
Refer to [Configs.md](https://github.com/yegappan/lsp/blob/main/doc/configs.md) for various language server specific configuration.

To register a LSP server, the following information is needed:

Field|Description
-----|-----------
`filetype`|One or more file types supported by the LSP server.  This can be a String or a List. To specify multiple multiple file types, use a List.
`path`|complete path to the LSP server executable (without any arguments).
`args`|a list of command-line arguments passed to the LSP server. Each argument is a separate List item.
`initializationOptions`|User provided initialization options, in a Dict. For example the *intelephense* PHP language server accept several options here with the License Key among others. 
`clientCapabilities`|A dictionary of additional client capabilities sent to the LSP server. See `:help lsp-cfg-clientCapabilities`.
`customNotificationHandlers`|A dictionary of notifications and functions that can be specified to add support for custom language server notifications.
`customRequestHandlers`|A dictionary of request handlers and functions that can be specified to add support for custom language server requests replies.
`features`|A dictionary of booleans that can be specified to toggle what things a given LSP is providing (folding, goto definition, etc) This is useful when running multiple servers in one buffer.

The `LspAddServer()` function accepts a list of LSP servers with the above information.

Some of the LSP plugin features can be enabled or disabled by using the `LspOptionsSet()` function, detailed in `:help lsp-options`.
Here is an example of configuration with default values:
```viml
call LspOptionsSet(#{
        \   aleSupport: v:false,
        \   autoComplete: v:true,
        \   autoHighlight: v:false,
        \   autoHighlightDiags: v:true,
        \   autoInlineCompletion: v:false,
        \   autoPopulateDiags: v:false,
        \   completionMatcher: 'case',
        \   completionMatcherValue: 1,
        \   diagSignErrorText: 'E>',
        \   diagSignHintText: 'H>',
        \   diagSignInfoText: 'I>',
        \   diagSignWarningText: 'W>',
        \   echoSignature: v:false,
        \   formatOnSave: v:false,
        \   hideDisabledCodeActions: v:false,
        \   highlightDiagInline: v:true,
        \   hoverInPreview: v:false,
        \   completionInPreview: v:false,
        \   closePreviewOnComplete: v:true,
        \   ignoreMissingServer: v:false,
        \   incrementalSync: v:true,
        \   inlineCompletionDelay: 100,
        \   keepFocusInDiags: v:true,
        \   keepFocusInReferences: v:true,
        \   linkedEditing: v:false,
        \   completionTextEdit: v:true,
        \   diagVirtualTextAlign: 'above',
        \   diagVirtualTextWrap: 'default',
        \   diagVirtualTextMostSevere: v:false,
        \   noNewlineInCompletion: v:false,
        \   maxDiagnostics: 200,
        \   omniComplete: v:null,
        \   omniCompleteAllowBare: v:false,
        \   onTypeFormatting: v:false,
        \   outlineOnRight: v:false,
        \   outlineWinSize: 20,
        \   popupBorder: v:true,
        \   popupBorderHighlight: 'Title',
        \   popupBorderHighlightPeek: 'Special',
        \   popupBorderSignatureHelp: v:false,
        \   popupHighlightSignatureHelp: 'Pmenu',
        \   popupHighlight: 'Normal',
        \   popupOpacity: 100,
        \   semanticHighlight: v:true,
        \   showCodeLens: v:false,
        \   showDiagInBalloon: v:true,
        \   showDiagInPopup: v:true,
        \   showDiagOnStatusLine: v:false,
        \   showDiagWithSign: v:true,
        \   showDiagWithVirtualText: v:false,
        \   showDocumentColors: v:false,
        \   showInlayHints: v:false,
        \   showSignature: v:true,
        \   showSignatureDocs: v:false,
        \   snippetSupport: v:false,
        \   ultisnipsSupport: v:false,
        \   useBufferCompletion: v:false,
        \   usePopupInCodeAction: v:false,
        \   useQuickfixForLocations: v:false,
        \   vsnipSupport: v:false,
        \   bufferCompletionTimeout: 100,
        \   customCompletionKinds: v:false,
        \   completionKinds: {},
        \   filterCompletionDuplicates: v:false,
        \   condensedCompletionMenu: v:false,
        \   completionLabelMaxWidth: 0,
        \   documentationFormat: ['markdown', 'plaintext'],
        \   watchFiles: v:true,
        \   workspaceDiagnostics: v:false,
	\ })
```

If you used [vim-plug](https://github.com/junegunn/vim-plug) to install the LSP plugin, then you need to use the LspSetup User autocmd to initialize the LSP server and to set the LSP server options.  For example:
```viml
let lspOpts = #{autoHighlightDiags: v:true}
autocmd User LspSetup call LspOptionsSet(lspOpts)

let lspServers = [#{
	\	  name: 'clang',
	\	  filetype: ['c', 'cpp'],
	\	  path: '/usr/local/bin/clangd',
	\	  args: ['--background-index']
	\ }]
autocmd User LspSetup call LspAddServer(lspServers)
```

## Supported Commands

The following commands are provided to use the LSP features.

Command|Description
-------|-----------
`:LspCodeAction`|Request code actions from all eligible language servers attached to the current buffer, then apply the selected action for the current line.
`:LspFixAll`|Request source.fixAll code actions for the current file from all eligible language servers, then apply the selected action.
`:LspOrganizeImports`|Request source.organizeImports code actions for the current file from all eligible language servers, then apply the selected action.
`:LspCodeLens`|Display a list of code lens commands and apply a selected code lens command to the current file.
`:LspCodeLensRun`|Run the code lens command for the current line, or a selected one when the line has several.
`:LspColorPresentation`|Write the color under the cursor another way (e.g. `#ff0000` as `rgb(255 0 0)`), chosen from the ones the language server offers.
`:LspConfigCheck`|Report the problems in the plugin options and in the language server entries: unknown or misspelled names, values of the wrong type, language servers that are not executable.
`:LspDiag current`|Display the diagnostic message for the current line.
`:LspDiag first`|Jump to the first diagnostic message for the current buffer.
`:LspDiag here`|Jump to the next diagnostic message in the current line.
`:LspDiag highlight disable`|Disable diagnostic message highlights.
`:LspDiag highlight enable`|Enable diagnostic message highlights.
`:LspDiag next`|Jump to the next diagnostic message after the current position.
`:LspDiag nextWrap`|Jump to the next diagnostic message after the current position, wrapping to the first message when the last message is reached.
`:LspDiag prev`|Jump to the previous diagnostic message before the current position.
`:LspDiag prevWrap`|Jump to the previous diagnostic message before the current position, wrapping to the last message when the first message is reached.
`:LspDiag show`|Display the diagnostics messages from the language server for the current buffer in the location list of the current window.
`:LspDiag workspace`|Display the diagnostics messages from the language servers for the whole workspace, also for the files that are not open, in a quickfix list.
`:LspDocumentLink`|Display the links (e.g. include files and URLs) in the current file in a new location list.
`:LspDocumentLinkOpen`|Open the target of the link under cursor: a file in Vim, any other URI with the system handler.
`:LspDocumentSymbol`|Display the symbols in the current file in a popup menu and jump to the selected symbol.
`:LspExecuteCommand`|Have a language server of the current file run one of the commands that it offers (`workspace/executeCommand`), with optional JSON arguments.
`:LspFold`|Fold the current file.
`:LspFormat`|Format a range of lines in the current file using the language server. The **shiftwidth** and **expandtab** values set for the current buffer are used when format is applied.  The default range is the entire file.
`:LspGotoDeclaration`|Go to the declaration of the keyword under cursor.
`:LspGotoDefinition`|Go to the definition of the keyword under cursor.
`:LspGotoImpl`|Go to the implementation of the keyword under cursor.
`:LspGotoTypeDef`|Go to the type definition of the keyword under cursor.
`:LspHighlight`|Highlight all the matches for the keyword under cursor.
`:LspHighlightClear`|Clear all the matches highlighted by :LspHighlight.
`:LspHover`|Show the documentation for the symbol under the cursor in a popup window.
`:LspIncomingCalls`|Display the list of symbols calling the current symbol.
`:LspOutgoingCalls`|Display the list of symbols called by the current symbol.
`:LspOutline`|Show the list of symbols defined in the current file in a separate window.
`:LspPeekDeclaration`|Open the declaration of the symbol under cursor in the preview window.
`:LspPeekDefinition`|Open the definition of the symbol under cursor in the preview window.
`:LspPeekImpl`|Open the implementation of the symbol under cursor in the preview window.
`:LspPeekReferences`|Display the list of references to the keyword under cursor in a location list associated with the preview window.
`:LspPeekTypeDef`|Open the type definition of the symbol under cursor in the preview window.
`:LspRename`|Rename the current symbol.
`:LspRenameFile`|Rename the file of the current buffer; the language servers update the imports and includes that name it.
`:LspSelectionExpand`|Expand the current symbol range visual selection.
`:LspSelectionShrink`|Shrink the current symbol range visual selection.
`:LspShowAllServers`|Display information about all the registered language servers.
`:LspServer`|Display the capabilities or messages or status of the language server for the current buffer, restart the server or send it the workspace configuration again (`:LspServer reconfigure`). `g:LspServerConfigSet()` changes the workspace configuration of a running server.
`:LspShowReferences`|Display the list of references to the keyword under cursor in a new location list.
`:LspShowSignature`|Display the signature of the keyword under cursor.
`:LspSubTypeHierarchy`|Display the sub type hierarchy in a popup window.
`:LspSuperTypeHierarchy`|Display the super type hierarchy in a popup window.
`:LspSwitchSourceHeader`|Switch between a source and a header file.
`:LspSymbolSearch`|Perform a workspace wide search for a symbol.
`:LspWorkspaceAddFolder {folder}`| Add a folder to the workspace.
`:LspWorkspaceListFolders`|Show the list of folders in the workspace.
`:LspWorkspaceRemoveFolder {folder}`|Remove a folder from the workspace.

For code actions, when multiple servers return actions, the menu shows one merged list. If duplicate action titles exist, the source server label is shown only for those duplicate-title entries. The selected action is resolved/executed by the server that provided it.

## Running the Tests

The tests run with the Vim of MacVim against real language servers, as the GitHub Actions workflow does:

```sh
brew install coreutils llvm go gopls rustup node fswatch
rustup default stable && rustup component add rust-src
(cd test && npm ci)
```

Install the MacVim in `/Applications` from its [releases](https://github.com/macvim-dev/macvim/releases), not Homebrew's cask, which has an older Vim: the tests stop at once unless it has the patches the plugin needs (`test/check_vim_version.sh` has the oldest one). CI uses the release named in the workflow.

The clangd tests need clangd 22 or later, which they take from Homebrew's `llvm`. The Rust tests use the `rust-analyzer` on `PATH`; CI pins it to the [2024-06-24 release](https://github.com/rust-lang/rust-analyzer/releases/tag/2024-06-24). Then run the whole suite, only some test files, or a group of them: `clangd` for the files that need clangd, `others` for the rest. CI runs each group in the terminal and in the MacVim GUI, in parallel jobs.

```sh
cd test && ./run_tests.sh
cd test && ./run_tests.sh clangd_tests.vim markdown_tests.vim
cd test && ./run_tests.sh others
```

Set `VIMPRG` to run the tests with another Vim, and `LSP_TEST_GUI` to run them in the GUI (`vim -g`), which opens a MacVim window for each test file. Set `LSP_DEBUG` to have the language servers log their messages to `lsp-<server>.log` and `lsp-<server>.err` in the temporary directory, as `:LspServer debug on` does; CI does that and keeps these logs of a failed run as an artifact. Vim is killed when the tests in one file take longer than `LSP_TEST_TIMEOUT` seconds (default 600), e.g. when it waits for a key at a prompt.

`cd test && ./runner_selftest.sh` checks the test runner itself with test files whose setup and teardown hooks fail, that fail when Vim quits, or that wait for a key; CI runs it before the suite.

## Similar Vim LSP Plugins

1. [vim-lsp: Async Language Server Protocol](https://github.com/prabirshrestha/vim-lsp)
1. [Coc: Conquer of Completion](https://github.com/neoclide/coc.nvim)
1. [vim-lsc: Vim Language Server Client](https://github.com/natebosch/vim-lsc)
1. [LanguageClient-neovim](https://github.com/autozimu/LanguageClient-neovim)
1. [ALE: Asynchronous Lint Engine](https://github.com/dense-analysis/ale)
1. [Neovim built-in LSP client](https://neovim.io/doc/user/lsp.html)
2. [Omnisharp LSP client](https://github.com/OmniSharp/omnisharp-vim)

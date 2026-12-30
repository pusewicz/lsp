vim9script
# Unit tests for Vim Language Server Protocol (LSP) clangd client

import '../autoload/lsp/hover.vim' as hover
import '../autoload/lsp/buffer.vim' as buf
import '../autoload/lsp/signature.vim' as signature
import '../autoload/lsp/codeaction.vim' as codeaction
import '../autoload/lsp/lsp.vim' as lsp
import '../autoload/lsp/util.vim' as util
import '../autoload/lsp/options.vim' as opt
import '../autoload/lsp/textedit.vim' as textedit

source common.vim

var lspOpts = {autoComplete: false, incrementalSync: false}
g:LspOptionsSet(lspOpts)
g:LSPTest_passes = opt.incrementalSyncSupported ? [false, true] : [false]

def g:LSPTest_setupPass(optVal: bool, results: list<string>): bool
  g:LspOptionsSet({incrementalSync: optVal})
  var curOptVal: bool = g:LspOptionsGet().incrementalSync
  results->add('')
  results->add($'[incrementalSync = {curOptVal}]')
  return curOptVal == optVal
enddef

def g:StopLangServer(): void
  # Ensure we're in a C/C++ buffer so lsp.Server() can find clangd.
  :silent! edit! Xtest.c
  var srv = lsp.Server()
  if !srv->empty() && srv.running
    srv.stopServer()
  endif
  :bw!
enddef

g:LSPTest_modifyDiags = false
g:LSPTest_fileStatusDelay = 0
g:LSPTest_slowFileStatusCount = 0

var clangdPath: string = g:ClangdPath()

const MIN_CLANGD = 22
var clangdVerDetail = systemlist($'{shellescape(clangdPath)} --version')
var clangdVerMajor = clangdVerDetail->matchstr('.*version \d\+\..*')->substitute('.* \(\d\+\)\..*', '\1', 'g')->str2nr()
if clangdVerMajor < MIN_CLANGD
  echoerr $'Clangd version {MIN_CLANGD} or later required. Please `brew install llvm` or `brew upgrade llvm`'
endif
echomsg clangdVerDetail

var lspServers = [{
      filetype: ['c', 'cpp'],
      path: clangdPath,
      args: ['--background-index', '--clang-tidy'],
      debug: g:LspServerDebug(),
      initializationOptions: { clangdFileStatus: true },
      customNotificationHandlers: {
        'textDocument/clangd.fileStatus': (lspserver: dict<any>, reply: dict<any>) => {
          g:LSPTest_customNotificationHandlerReplied = true
          if g:LSPTest_fileStatusDelay > 0
            # Handle the notification slowly.  Vim reads the messages that
            # arrive meanwhile and invokes the channel callbacks for them.
            exe $'sleep {g:LSPTest_fileStatusDelay}m'
            g:LSPTest_slowFileStatusCount += 1
          endif
        }
      },
      processDiagHandler: (diags: list<dict<any>>) => {
        if g:LSPTest_modifyDiags != true
          return diags
        endif

        return diags->map((ix, diag) => {
          diag.message = $'this is overridden'
          return diag
        })
      }
  }]
call LspAddServer(lspServers)


# Test for disabling and then re-enabling LSP
def g:Test_LspEnableDisable()
  :silent! edit XLspEnableDisable.c
  var lines: list<string> =<< trim END
    int i:
    int j;
  END
  setline(1, lines)
  g:WaitForServerFileLoad(1)

  g:WaitForAssert(() => assert_false(empty(lsp#diag#GetDiagsForBuf())))

  g:LspDisable()
  g:WaitForAssert(() => assert_true(empty(lsp#diag#GetDiagsForBuf())))

  g:LspEnable()
  g:WaitForAssert(() => assert_false(empty(lsp#diag#GetDiagsForBuf())))

  :%bw!
enddef

# Test for formatting a file using LspFormat
def g:Test_LspFormat()
  :silent! edit XLspFormat.c
  var lines: list<string> =<< trim END
    int i;
    int j;
  END
  setline(1, lines)
  g:WaitForServerFileLoad(0)
  :redraw!
  :LspFormat
  var expected: list<string> =<< trim DATA
  int i;
  int j;
  DATA
  g:WaitForAssert(() => assert_equal(expected, getline(1, '$')))

  deletebufline('', 1, '$')
  lines =<< trim END
  int f1(int i)
  {
  int j = 10; return j;
  }
  END
  setline(1, lines)
  :redraw!
  :LspFormat
  expected =<< trim DATA
  int f1(int i) {
    int j = 10;
    return j;
  }
  DATA
  g:WaitForAssert(() => assert_equal(expected, getline(1, '$')))

  deletebufline('', 1, '$')
  lines =<< trim END

  int     i;
  END
  setline(1, lines)
  :redraw!
  :LspFormat
  expected =<< trim DATA

  int i;
  DATA
  g:WaitForAssert(() => assert_equal(expected, getline(1, '$')))

  deletebufline('', 1, '$')
  lines =<< trim END
   int i;
  END
  setline(1, lines)
  :redraw!
  :LspFormat
  expected =<< trim DATA
  int i;
  DATA
  g:WaitForAssert(() => assert_equal(expected, getline(1, '$')))

  deletebufline('', 1, '$')
  lines =<< trim END
    int  i; 
  END
  setline(1, lines)
  :redraw!
  :LspFormat
  expected =<< trim DATA
  int i;
  DATA
  g:WaitForAssert(() => assert_equal(expected, getline(1, '$')))

  deletebufline('', 1, '$')
  lines =<< trim END
  int  i;



  END
  setline(1, lines)
  :redraw!
  :LspFormat
  expected =<< trim DATA
  int i;
  DATA
  g:WaitForAssert(() => assert_equal(expected, getline(1, '$')))

  deletebufline('', 1, '$')
  lines =<< trim END
  int f1(){int x;int y;x=1;y=2;return x+y;}
  END
  setline(1, lines)
  :redraw!
  :LspFormat
  expected =<< trim END
    int f1() {
      int x;
      int y;
      x = 1;
      y = 2;
      return x + y;
    }
  END
  g:WaitForAssert(() => assert_equal(expected, getline(1, '$')))

  deletebufline('', 1, '$')
  setline(1, ['', '', '', ''])
  :redraw!
  :LspFormat
  g:WaitForAssert(() => assert_equal([''], getline(1, '$')))

  deletebufline('', 1, '$')
  lines =<< trim END
    int f1() {
      int i, j;
        for (i = 1; i < 10; i++) { j++; }
        for (j = 1; j < 10; j++) { i++; }
    }
  END
  setline(1, lines)
  :redraw!
  :4LspFormat
  expected =<< trim END
    int f1() {
      int i, j;
        for (i = 1; i < 10; i++) { j++; }
        for (j = 1; j < 10; j++) {
          i++;
        }
    }
  END
  g:WaitForAssert(() => assert_equal(expected, getline(1, '$')))

  deletebufline('', 1, '$')
  # shrinking multiple lines into a single one works
  setline(1, ['int \', 'i \', '= \', '42;'])
  :redraw!
  :4LspFormat
  g:WaitForAssert(() => assert_equal(['int i = 42;'], getline(1, '$')))
  bw!

  # empty file
  g:WaitForAssert(() => assert_equal('', execute('LspFormat')))

  # file without an LSP server
  edit a.raku
  assert_equal('Error: Language server for "raku" file type supporting "documentFormatting" feature is not found',
	       execute('LspFormat')->split("\n")[0])

  :%bw!
enddef

# With 'fixendofline' set, a buffer without 'endofline' is still written with
# a trailing newline, so the formatter must see it to remove the blank line
# that precedes it.
def g:Test_LspFormat_NoEolTrailingBlankLine()
  :silent! edit XLspFormatNoEol.c
  setlocal noeol fixeol
  setline(1, ['int x;', ''])
  g:WaitForServerFileLoad(0)
  :LspFormat
  g:WaitForAssert(() => assert_equal(['int x;'], getline(1, '$')))
  :%bw!
enddef

# Formatting right after a change, before Vim redraws (e.g. in a mapping or a
# BufWritePre autocmd), formats the changed text.
def g:Test_LspFormat_RightAfterChange()
  :silent! edit XLspFormatAfterChange.c
  setline(1, ['int i;'])
  g:WaitForServerFileLoad(0)
  setline(1, ['int f1(int i)', '{', 'int j = 10; return j;', '}'])
  :LspFormat
  g:WaitForReplies()
  assert_equal(['int f1(int i) {', '  int j = 10;', '  return j;', '}'],
	       getline(1, '$'))
  :%bw!
enddef

# Test for formatting a file using 'formatexpr'
def g:Test_LspFormatExpr()
  :silent! edit XLspFormat.c
  setlocal formatexpr=lsp#lsp#FormatExpr()
  setline(1, ['  int i;', '  int j;'])
  :redraw!
  normal! ggVGgq
  assert_equal(['int i;', 'int j;'], getline(1, '$'))

  # empty line/file
  deletebufline('', 1, '$')
  setline(1, [''])
  redraw!
  normal! ggVGgq
  assert_equal([''], getline(1, '$'))

  setlocal formatexpr&
  :%bw!
enddef

# Tests for formatting using plug mappings
def g:Test_LspFormat_PlugMappings()
  # Note: clangd range formatting sometimes appies beyond the specified range,
  # which is why there is a dummy function between the indented sets of ints
  edit! XLspFormat.c
  nmap gq <plug>(LspFormat)
  setline(1, ['  int i;', '  int j;'])
  setline(3, ['', 'void foo() {}', ''])
  setline(6, ['  int x;', '  int y;'])
  redraw!
  feedkeys('gqap', 'x')
  g:WaitForReplies()
  assert_equal(['int i;', 'int j;'], getline(1, 2))
  assert_equal(['  int x;', '  int y;'], getline(6, 7))
  nunmap gq

  deletebufline('', 1, '$')
  xmap gq <plug>(LspFormat)
  setline(1, ['  int i;', '  int j;'])
  setline(3, ['', 'void foo() {}', ''])
  setline(6, ['  int x;', '  int y;'])
  redraw!
  feedkeys('vapgq', 'x')
  g:WaitForReplies()
  assert_equal(['int i;', 'int j;'], getline(1, 2))
  assert_equal(['  int x;', '  int y;'], getline(6, 7))
  xunmap gq

  :%bw!
enddef

# Test for formatting a file using 'formatprg'
def g:Test_LspFormat_Fallback()
  # Enable fallback to Vim built-in formatting.
  g:LspOptionsSet({formatFallback: true})

  # Case 1: No range provided, expect whole-buffer fallback via "1GgqG".
  silent! edit XformatFallback.raku
  setlocal formatexpr=
  setlocal formatprg=
  setlocal textwidth=20
  setlocal formatoptions=t

  setline(1, ['one two three four five six seven eight nine ten'])
  redraw!

  var out = execute('LspFormat')->split("\n")
  assert_equal('Warn: Formatting unsupported; falling back to built-in.', out[0])
  assert_equal([
        'one two three four',
        'five six seven eight',
        'nine ten',
      ], getline(1, '$'))

  # Case 2: Range provided, expect range fallback via "{line1}Ggq{line2}G".
  setlocal textwidth=12
  deletebufline('', 1, '$')
  setline(1, [
        'KEEP1',
        'one two three four five',
        'six seven eight nine ten',
        '',
        'KEEP5',
      ])
  redraw!

  out = execute(':2,3LspFormat')->split("\n")
  assert_equal('Warn: Formatting unsupported; falling back to built-in.', out[0])
  assert_equal([
        'KEEP1',
        'one two',
        'three four',
        'five six',
        'seven eight',
        'nine ten',
        '',
        'KEEP5',
      ], getline(1, '$'))

  # Restore default to avoid impacting other tests.
  g:LspOptionsSet({formatFallback: false})
  :%bw!
enddef

# Test for on-type formatting (opt-in), triggered by typing a newline.
def g:Test_LspOnTypeFormatting()
  g:LspOptionsSet({onTypeFormatting: true})

  :silent! edit XLspOnTypeFormat.c
  var lines = ['int f1() {', 'int i;', '}']
  setline(1, lines)
  g:WaitForServerFileLoad(0)
  :redraw!

  var bnr = bufnr()

  # The on-type-formatting autocmds should be registered for this buffer,
  # since clangd advertises documentOnTypeFormattingProvider.
  var events = autocmd_get({group: 'LspOnTypeFormatting', bufnr: bnr})
    ->mapnew((_, acmd) => acmd.event)
  assert_true(events->index('TextChangedI') != -1)
  assert_true(events->index('InsertCharPre') != -1)

  # Without this, Vim doesn't trigger the Insert mode autocmds for keys
  # typed by feedkeys().
  test_override('char_avail', 1)
  try
    # Press Enter at the end of the under-indented "int i;" line, then type a
    # character once the reply arrived, as it is dropped after a change.
    # clangd's on-type formatting (triggered on "\n") should reindent the
    # "int i;" line and the new line to match the surrounding braces, and the
    # character should land after the inserted indent.
    feedkeys("2GA\<CR>\<Cmd>call g:WaitForReplies()\<CR>x\<Esc>", 'xt')
    assert_equal(['int f1() {', '  int i;', '  x', '}'], getline(1, '$'))
  finally
    # Restore defaults to avoid impacting other tests.
    test_override('ALL', 0)
    g:LspOptionsSet({onTypeFormatting: false})
    :%bw!
  endtry
enddef

# Regression test: Insert mode text changes that don't insert a newline must
# not request on-type formatting for "\n".  clangd replaces the text between
# the previous line and the cursor with the new line's indent, which deleted
# the text before the cursor.
def g:Test_LspOnTypeFormatting_NoNewline()
  g:LspOptionsSet({onTypeFormatting: true})

  :silent! edit XLspOnTypeFormatNoNewline.c
  var lines = ['int f1(int a, int b) {', '  return f1(a, b);', '}']
  setline(1, lines)
  g:WaitForServerFileLoad(0)
  :redraw!

  test_override('char_avail', 1)
  try
    # Change a word on a line below the line last edited in Insert mode.
    feedkeys("1GAx\<BS>\<Esc>", 'xt')
    feedkeys("2G$Fbcwa\<Esc>", 'xt')
    g:WaitForReplies()
    assert_equal(['int f1(int a, int b) {', '  return f1(a, a);', '}'],
		 getline(1, '$'))

    # Move to the next line in Insert mode, then type.
    feedkeys("1GAx\<BS>\<Down>c\<Esc>", 'xt')
    g:WaitForReplies()
    assert_equal(['int f1(int a, int b) {', '  return f1(a, a);c', '}'],
		 getline(1, '$'))
  finally
    test_override('ALL', 0)
    g:LspOptionsSet({onTypeFormatting: false})
    :%bw!
  endtry
enddef

# Test that on-type formatting is requested only for a trigger character that
# was just typed in Insert mode.
def g:Test_LspOnTypeFormatting_TypedTrigger()
  g:LspOptionsSet({onTypeFormatting: true})

  :silent! edit XLspOnTypeFormatTrigger.c
  setline(1, ['int f1(int a) {', '  a = 1;a = 2', '  return a;', '}'])
  g:WaitForServerFileLoad(1)
  :redraw!

  # Record the requests instead of sending them, and add a trigger character
  # clangd doesn't use.
  var lspserver = buf.CurbufGetServerChecked('documentOnTypeFormatting')
  var savedTriggers = lspserver.onTypeFormattingTriggers
  var SavedOnTypeFormat = lspserver.textDocOnTypeFormat
  var requests: list<list<any>> = []
  lspserver.onTypeFormattingTriggers = ["\n", ';', '}']
  lspserver.textDocOnTypeFormat = (ch: string) => {
    requests->add([ch, line('.'), col('.')])
  }

  test_override('char_avail', 1)
  try
    # Typed trigger characters.
    feedkeys("2GA;\<Esc>", 'xt')
    assert_equal([[';', 2, 15]], requests)
    requests = []
    feedkeys("3GA\<CR>\<Esc>", 'xt')
    :4delete
    feedkeys("3GA\<C-J>\<Esc>", 'xt')
    :4delete
    assert_equal([["\n", 4, 3], ["\n", 4, 3]], requests)

    # A typed trigger character for which Vim reindents the line.
    requests = []
    setlocal cindent
    feedkeys("3Go}\<Esc>", 'xt')
    setlocal cindent<
    :4delete
    assert_equal([['}', 4, 2]], requests)

    # A trigger character before the cursor that wasn't just typed.
    requests = []
    feedkeys("2G0f;lcwb\<Esc>", 'xt')
    feedkeys("2G0f;lix\<BS>\<Esc>", 'xt')
    assert_equal([], requests)

    # A newline that wasn't typed in Insert mode.
    feedkeys("3Gofoo\<Esc>", 'xt')
    :4delete
    assert_equal([], requests)

    # A typed trigger character that an InsertCharPre autocmd replaced.
    autocmd_add([{group: 'LspTestOnType', event: 'InsertCharPre',
		  bufnr: bufnr(), cmd: 'v:char = v:char == ";" ? "," : v:char'}])
    feedkeys("2GA;\<Esc>", 'xt')
    assert_equal([], requests)
    assert_equal('  a = 1;b = 2;,', getline(2))
  finally
    autocmd_delete([{group: 'LspTestOnType'}])
    test_override('ALL', 0)
    lspserver.onTypeFormattingTriggers = savedTriggers
    lspserver.textDocOnTypeFormat = SavedOnTypeFormat
    g:LspOptionsSet({onTypeFormatting: false})
    :%bw!
  endtry
enddef

# Test for :LspShowReferences - showing all the references to a symbol in a
# file using LSP
def g:Test_LspShowReferences()
  :silent! edit XshowRefs.c
  var lines: list<string> =<< trim END
    int count;
    void redFunc()
    {
	int count, i;
	count = 10;
	i = count;
    }
    void blueFunc()
    {
	int count, j;
	count = 20;
	j = count;
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(0)
  cursor(5, 2)
  var bnr: number = bufnr()
  :LspShowReferences
  g:WaitForReplies()
  assert_equal('quickfix', getwinvar(winnr('$'), '&buftype'))
  var loclist: list<dict<any>> = getloclist(0)
  assert_equal(bnr, loclist[0].bufnr)
  assert_equal(3, loclist->len())
  assert_equal([[4, 6, 4, 11], [5, 2, 5, 7], [6, 6, 6, 11]],
	       loclist->mapnew((_, v) => [v.lnum, v.col, v.end_lnum, v.end_col]))
  :lclose
  cursor(1, 5)
  :LspShowReferences
  g:WaitForReplies()
  assert_equal(1, getloclist(0)->len())
  loclist = getloclist(0)
  assert_equal([[1, 5, 1, 10]],
	       loclist->mapnew((_, v) => [v.lnum, v.col, v.end_lnum, v.end_col]))
  :lclose

  # Test for opening in qf list
  g:LspOptionsSet({useQuickfixForLocations: true})
  cursor(5, 2)
  :LspShowReferences
  g:WaitForReplies()
  assert_equal('quickfix', getwinvar(winnr('$'), '&buftype'))
  :cclose
  var qfl: list<dict<any>> = getqflist()
  assert_equal(3, qfl->len())
  assert_equal(bufnr(), qfl[0].bufnr)
  assert_equal([[4, 6, 4, 11], [5, 2, 5, 7], [6, 6, 6, 11]],
	       qfl->mapnew((_, v) => [v.lnum, v.col, v.end_lnum, v.end_col]))
  cursor(1, 5)
  :LspShowReferences
  g:WaitForReplies()
  assert_equal(1, getqflist()->len())
  qfl = getqflist()
  assert_equal([[1, 5, 1, 10]],
	       qfl->mapnew((_, v) => [v.lnum, v.col, v.end_lnum, v.end_col]))
  :cclose
  g:LspOptionsSet({useQuickfixForLocations: false})

  # Test for maintaining buffer focus
  g:LspOptionsSet({keepFocusInReferences: false})
  :LspShowReferences
  g:WaitForReplies()
  assert_equal('', getwinvar(0, '&buftype'))
  :lclose
  g:LspOptionsSet({keepFocusInReferences: true})

  # Test for LspPeekReferences

  # Opening the preview window with an unsaved buffer displays the "E37: No
  # write since last change" error message.  To disable this message, mark the
  # buffer as not modified.
  setlocal nomodified
  cursor(10, 6)
  :LspPeekReferences
  g:WaitForReplies()
  var ids = popup_list()
  assert_equal(2, ids->len())
  var filePopupAttrs = ids[0]->popup_getoptions()
  var refPopupAttrs = ids[1]->popup_getoptions()
  assert_match('XshowRefs', filePopupAttrs.title)
  assert_equal('Symbol References', refPopupAttrs.title)
  assert_equal(10, line('.', ids[0]))
  assert_equal(1, line('.', ids[1]))
  assert_equal(3, line('$', ids[1]))
  feedkeys("jj\<CR>", 'xt')
  assert_equal(12, line('.'))
  assert_equal([], popup_list())
  popup_clear()

  # LspShowReferences should start with the current symbol
  cursor(12, 6)
  :LspPeekReferences
  g:WaitForReplies()
  ids = popup_list()
  assert_equal(2, ids->len())
  assert_equal(12, line('.', ids[0]))
  assert_equal(3, line('.', ids[1]))
  feedkeys("\<CR>", 'xt')
  popup_clear()

  bw!

  # empty file
  assert_equal('', execute('LspShowReferences'))

  # file without an LSP server
  edit a.raku
  assert_equal('Error: Language server for "raku" file type supporting "references" feature is not found',
	       execute('LspShowReferences')->split("\n")[0])

  :%bw!
enddef

# Test for LSP diagnostics
def g:Test_LspDiag()
  :silent! edit XLspDiag.c
  var lines: list<string> =<< trim END
    void blueFunc()
    {
	int count, j:
	count = 20;
	j <= count;
	j = 10;
	MyFunc();
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(2)
  var bnr: number = bufnr()
  :redraw!
  :LspDiag show
  var qfl: list<dict<any>> = getloclist(0)
  assert_equal('quickfix', getwinvar(winnr('$'), '&buftype'))
  assert_equal(bnr, qfl[0].bufnr)
  assert_equal(3, qfl->len())
  assert_equal([3, 14, 'E'], [qfl[0].lnum, qfl[0].col, qfl[0].type])
  assert_equal([5, 2, 'W'], [qfl[1].lnum, qfl[1].col, qfl[1].type])
  assert_equal([7, 2, 'E'], [qfl[2].lnum, qfl[2].col, qfl[2].type])
  close
  g:LspOptionsSet({showDiagInPopup: false})
  normal gg
  var output = execute('LspDiag current')->split("\n")
  assert_equal('Warn: No diagnostic messages found for current line', output[0])
  :LspDiag first
  assert_equal([3, 14], [line('.'), col('.')])
  output = execute('LspDiag current')->split("\n")
  assert_equal("Expected ';' at end of declaration (fix available)", output[0])
  :normal! 0
  :LspDiag here
  assert_equal([3, 14], [line('.'), col('.')])
  :LspDiag next
  assert_equal([5, 2], [line('.'), col('.')])
  :LspDiag next
  assert_equal([7, 2], [line('.'), col('.')])
  output = execute('LspDiag next')->split("\n")
  assert_equal('Warn: No more diagnostics found', output[0])
  :LspDiag prev
  :LspDiag prev
  :LspDiag prev
  output = execute('LspDiag prev')->split("\n")
  assert_equal('Warn: No more diagnostics found', output[0])

  # Test for maintaining buffer focus
  g:LspOptionsSet({keepFocusInDiags: false})
  :LspDiag show
  assert_equal('', getwinvar(0, '&buftype'))
  :lclose
  g:LspOptionsSet({keepFocusInDiags: true})

  # :[count]LspDiag next
  cursor(3, 1)
  :2LspDiag next
  assert_equal([5, 2], [line('.'), col('.')])
  :2LspDiag next
  assert_equal([7, 2], [line('.'), col('.')])
  output = execute(':2LspDiag next')->split("\n")
  assert_equal('Warn: No more diagnostics found', output[0])

  # :[count]LspDiag prev
  cursor(7, 2)
  :4LspDiag prev
  assert_equal([3, 14], [line('.'), col('.')])
  output = execute(':4LspDiag prev')->split("\n")
  assert_equal('Warn: No more diagnostics found', output[0])

  :%d
  setline(1, ['void blueFunc()', '{', '}'])
  g:WaitForDiags(0)
  output = execute('LspDiag show')->split("\n")
  assert_match('Warn: No diagnostic messages found for', output[0])
  g:LspOptionsSet({showDiagInPopup: true})

  popup_clear()
  :%bw!
enddef

# Test for LSP diagnostics handler
def g:Test_LspProcessDiagHandler()
  g:LSPTest_modifyDiags = true
  g:LspOptionsSet({showDiagInPopup: false})

  :silent! edit XLspProcessDiag.c
  var lines: list<string> =<< trim END
    void blueFunc()
    {
	int count, j:
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(1)
  :redraw!
  normal gg

  :LspDiag first
  assert_equal([3, 14], [line('.'), col('.')])

  var output = execute('LspDiag current')->split("\n")
  assert_equal("this is overridden", output[0])

  g:LspOptionsSet({showDiagInPopup: true})
  g:LSPTest_modifyDiags = false
  :%bw!
enddef

# Diag location list should be automatically updated when the list of diags
# changes.
def g:Test_DiagLocListAutoUpdate()
  :silent! edit XdiagLocListAutoUpdate.c
  setloclist(0, [], 'f')
  var lines: list<string> =<< trim END
    int i:
    int j;
  END
  setline(1, lines)
  var bnr = bufnr()
  g:WaitForServerFileLoad(1)
  :redraw!
  var d = lsp#diag#GetDiagsForBuf()[0]
  assert_equal({start: {line: 0, character: 5}, end: {line: 0, character: 6}},
	       d.range)

  :LspDiag show
  assert_equal(1, line('$'))
  wincmd w
  setline(2, 'int j:')
  redraw!
  g:WaitForDiags(2)
  var l = lsp#diag#GetDiagsForBuf()
  assert_equal({start: {line: 0, character: 5}, end: {line: 0, character: 6}},
	       l[0].range)
  assert_equal({start: {line: 1, character: 5}, end: {line: 1, character: 6}},
	       l[1].range)
  wincmd w
  assert_equal(2, line('$'))
  wincmd w
  deletebufline('', 1, '$')
  redraw!
  g:WaitForDiags(0)
  assert_equal([], lsp#diag#GetDiagsForBuf())
  wincmd w
  assert_equal([''], getline(1, '$'))
  :lclose

  setloclist(0, [], 'f')
  :%bw!
enddef

# Test that the client have been able to configure the server to speak utf-32
def g:Test_UnicodeColumnCalc()
  :silent! edit XUnicodeColumn.c
  var lines: list<string> =<< trim END
    int count;
    int fn(int a)
    {
      int 😊😊😊😊;
      😊😊😊😊 = a;

      int b;
      b = a;
      return    count + 1;
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(0)

  cursor(5, 1) # 😊😊😊😊 = a;
  search('a')
  assert_equal([],
              execute(['LspGotoDefinition', 'g:WaitForReplies()'])->split("\n"))
  assert_equal([2, 12], [line('.'), col('.')])

  cursor(8, 1) # b = a;
  search('a')
  assert_equal([],
              execute(['LspGotoDefinition', 'g:WaitForReplies()'])->split("\n"))
  assert_equal([2, 12], [line('.'), col('.')])

  :%bw!
enddef

# Test for multiple LSP diagnostics on the same line
def g:Test_LspDiag_Multi()
  :silent! edit XLspDiagMulti.c

  var bnr: number = bufnr()

  var lines =<< trim END
    int i = "a";
    int j = i;
    int y = 0;
  END
  setline(1, lines)
  :redraw!
  # TODO: Waiting count doesn't include Warning, Info, and Hint diags
  g:WaitForServerFileLoad(3)
  :LspDiag show
  var qfl: list<dict<any>> = getloclist(0)
  assert_equal('quickfix', getwinvar(winnr('$'), '&buftype'))
  assert_equal(bnr, qfl[0].bufnr)
  assert_equal(3, qfl->len())
  assert_equal([1, 5, 'E'], [qfl[0].lnum, qfl[0].col, qfl[0].type])
  assert_equal([1, 9, 'E'], [qfl[1].lnum, qfl[1].col, qfl[1].type])
  assert_equal([2, 9, 'E'], [qfl[2].lnum, qfl[2].col, qfl[2].type])
  close

  :sleep 100m
  cursor(2, 1)
  assert_equal('', execute('LspDiag prev'))
  assert_equal([1, 9], [line('.'), col('.')])

  assert_equal('', execute('LspDiag prev'))
  assert_equal([1, 5], [line('.'), col('.')])

  var output = execute('LspDiag prev')->split("\n")
  assert_equal('Warn: No more diagnostics found', output[0])

  assert_equal('', execute('LspDiag prevWrap'))
  assert_equal([2, 9], [line('.'), col('.')])

  cursor(2, 1)
  assert_equal('', execute('LspDiag first'))
  assert_equal([1, 5], [line('.'), col('.')])
  assert_equal('', execute('LspDiag next'))
  assert_equal([1, 9], [line('.'), col('.')])
  cursor(1, 1)
  assert_equal('', execute('LspDiag last'))
  assert_equal([2, 9], [line('.'), col('.')])
  assert_equal('', execute('LspDiag nextWrap'))
  assert_equal([1, 5], [line('.'), col('.')])
  assert_equal('', execute('LspDiag nextWrap'))
  assert_equal([1, 9], [line('.'), col('.')])
  popup_clear()

  # Test for :LspDiag here on a line with multiple diagnostics
  cursor(1, 1)
  :LspDiag here
  assert_equal([1, 5], [line('.'), col('.')])
  var ids = popup_list()
  assert_equal(1, ids->len())
  assert_match('Incompatible pointer to integer', getbufline(ids[0]->winbufnr(), 1, '$')[0])
  popup_clear()
  cursor(1, 6)
  :LspDiag here
  assert_equal([1, 9], [line('.'), col('.')])
  ids = popup_list()
  assert_equal(1, ids->len())
  assert_match('Initializer element is not', getbufline(ids[0]->winbufnr(), 1, '$')[0])
  popup_clear()

  # Line without diagnostics
  cursor(3, 1)
  output = execute('LspDiag here')->split("\n")
  assert_equal('Warn: No more diagnostics found on this line', output[0])

  g:LspOptionsSet({showDiagInPopup: false})
  for i in range(1, 5)
    cursor(1, i)
    output = execute('LspDiag current')->split('\n')
    assert_match('Incompatible pointer to integer', output[0])
  endfor
  for i in range(6, 12)
    cursor(1, i)
    output = execute('LspDiag current')->split('\n')
    assert_match('Initializer element is not ', output[0])
  endfor
  g:LspOptionsSet({showDiagInPopup: true})

  # Check for exact diag ":LspDiag current!"
  g:LspOptionsSet({showDiagInPopup: false})
  for i in range(1, 4)
    cursor(1, i)
    output = execute('LspDiag! current')->split('\n')
    assert_equal('Warn: No diagnostic messages found for current position', output[0])
  endfor

  cursor(1, 5)
  output = execute('LspDiag! current')->split('\n')
  assert_match('Incompatible pointer to integer', output[0])

  for i in range(6, 8)
    cursor(1, i)
    output = execute('LspDiag! current')->split('\n')
    assert_equal('Warn: No diagnostic messages found for current position', output[0])
  endfor

  for i in range(9, 11)
    cursor(1, i)
    output = execute('LspDiag! current')->split('\n')
    assert_match('Initializer element is not ', output[0])
  endfor
  for i in range(12, 12)
    cursor(1, i)
    output = execute('LspDiag! current')->split('\n')
    assert_equal('Warn: No diagnostic messages found for current position', output[0])
  endfor

  g:LspOptionsSet({showDiagInPopup: true})

  # :[count]LspDiag next
  g:LspOptionsSet({showDiagInPopup: false})
  cursor(1, 1)
  :2LspDiag next
  assert_equal([1, 9], [line('.'), col('.')])
  :2LspDiag next
  assert_equal([2, 9], [line('.'), col('.')])
  output = execute(':2LspDiag next')->split("\n")
  assert_equal('Warn: No more diagnostics found', output[0])

  cursor(1, 1)
  :99LspDiag next
  assert_equal([2, 9], [line('.'), col('.')])
  g:LspOptionsSet({showDiagInPopup: true})

  # :[count]LspDiag prev
  g:LspOptionsSet({showDiagInPopup: false})
  cursor(1, 1)
  :2LspDiag prev
  assert_equal('Warn: No more diagnostics found', output[0])
  cursor(3, 3)
  :2LspDiag prev
  assert_equal([1, 9], [line('.'), col('.')])
  :2LspDiag prev
  assert_equal([1, 5], [line('.'), col('.')])
  output = execute(':2LspDiag prev')->split("\n")
  assert_equal('Warn: No more diagnostics found', output[0])

  cursor(3, 3)
  :99LspDiag prev
  assert_equal([1, 5], [line('.'), col('.')])
  g:LspOptionsSet({showDiagInPopup: true})

  :%bw!
enddef

# Test for highlight diag inline
def g:Test_LspHighlightDiagInline()
  :silent! edit XLspHighlightDiag.c
  setline(1, [
    'int main()',
    '{',
      '    struct obj obj',
      '',
      '    return 1;',
    '}',
  ])

  # TODO: Waiting count doesn't include Warning, Info, and Hint diags
  g:WaitForDiags(2)

  g:LspOptionsSet({highlightDiagInline: true})

  var props = prop_list(1)
  assert_equal(0, props->len())
  props = prop_list(2)
  assert_equal(0, props->len())
  props = prop_list(3)
  assert_equal(1, props->len())
  assert_equal([
    {'id': 0, 'col': 16, 'type_bufnr': 0, 'end': 1, 'type': 'LspDiagInlineError', 'length': 3, 'start': 1}
  ], props)
  # The note on the forward declaration is related information of the error,
  # not a diagnostic of its own
  var related: list<dict<any>> = lsp#diag#GetDiagsForBuf()
    ->filter((_, d) => d.range.start.line == 2)[0].relatedInformation
  assert_equal([{start: {line: 2, character: 11},
		 end: {line: 2, character: 14}}],
	       related->mapnew((_, r) => r.location.range))
  assert_equal("Forward declaration of 'struct obj'", related[0].message)
  props = prop_list(4)
  assert_equal(0, props->len())
  props = prop_list(5)
  assert_equal(1, props->len())
  assert_equal([{'id': 0, 'col': 5, 'type_bufnr': 0, 'end': 1, 'type': 'LspDiagInlineError', 'length': 6, 'start': 1}], props)
  props = prop_list(6)
  assert_equal(0, props->len())

  g:LspOptionsSet({highlightDiagInline: false})
  props = prop_list(1, {end_lnum: line('$')})
  assert_equal(0, props->len())

  :%bw!
enddef

# Test for :LspCodeAction
def g:Test_LspCodeAction()
  silent! edit XLspCodeAction.c
  var lines: list<string> =<< trim END
    void testFunc()
    {
	int count;
	count == 20;
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(0)
  cursor(4, 1)
  redraw!
  :LspCodeAction 1
  g:WaitForReplies()
  assert_equal("\tcount = 20;", getline(4))

  setline(4, "\tcount = 20:")
  cursor(4, 1)
  :redraw!
  g:WaitForDiags(1)
  :LspCodeAction 0
  g:WaitForReplies()
  assert_equal("\tcount = 20:", getline(4))

  cursor(4, 1)
  :LspCodeAction 2
  g:WaitForReplies()
  assert_equal("\tcount = 20:", getline(4))

  cursor(4, 1)
  :LspCodeAction 1
  g:WaitForReplies()
  assert_equal("\tcount = 20;", getline(4))
  bw!

  # pattern and string prefix
  silent! edit XLspCodeActionPattern.c
  var lines2: list<string> =<< trim END
    void testFunc()
    {
	int count;
	if (count = 1) {
	}
    }
  END
  setline(1, lines2)
  g:WaitForServerFileLoad(0)
  cursor(4, 1)
  redraw!
  :LspCodeAction use
  g:WaitForReplies()
  assert_equal("\tif (count == 1) {", getline(4))

  g:WaitForDiags(0, 'Warn')
  setline(4, "\tif (count = 1) {")
  cursor(4, 1)
  :redraw!
  g:WaitForDiags(1, 'Warn')
  :LspCodeAction /paren
  g:WaitForReplies()
  assert_equal("\tif ((count = 1)) {", getline(4))

  g:WaitForDiags(0, 'Warn')
  setline(4, "\tif (count = 1) {")
  cursor(4, 1)
  :redraw!
  g:WaitForDiags(1, 'Warn')
  :LspCodeAction NON_EXISTING_PREFIX
  g:WaitForReplies()
  assert_equal("\tif (count = 1) {", getline(4))

  cursor(4, 1)
  :LspCodeAction /NON_EXISTING_REGEX
  g:WaitForReplies()
  assert_equal("\tif (count = 1) {", getline(4))

  cursor(4, 1)
  :LspCodeAction only:quickfix#2
  g:WaitForReplies()
  assert_equal("\tif (count == 1) {", getline(4))
  bw!

  # empty file
  assert_equal('', execute('LspCodeAction'))
  assert_equal('', execute('LspAutoFix'))

  # file without an LSP server
  edit a.raku
  assert_equal('Error: Language server for "raku" file type supporting "codeAction" feature is not found',
	       execute('LspAutoFix')->split("\n")[0])
  assert_equal('Error: Language server for "raku" file type supporting "codeAction" feature is not found',
	       execute('LspCodeAction')->split("\n")[0])
  assert_equal('Error: Language server for "raku" file type supporting "codeAction" feature is not found',
	       execute('LspFixAll')->split("\n")[0])
  assert_equal('Error: Language server for "raku" file type supporting "codeAction" feature is not found',
	       execute('LspOrganizeImports')->split("\n")[0])

  :%bw!
enddef

# Test that code action menus display metadata badges and rank preferred
# actions first.
def g:Test_CodeActionMenuMetadata()
  g:LspOptionsSet({usePopupInCodeAction: true})

  var lspserver = {}
  var actions = [
    {
      title: 'Apply fallback fix',
      kind: 'quickfix',
      __lsp_server_name: 'ExampleServer',
    },
    {
      title: 'Apply preferred fix',
      kind: 'source.fixAll',
      isPreferred: true,
      __lsp_server_name: 'ExampleServer',
    }
  ]

  g:LspOptionsSet({codeActionPopupDetails: 'short'})
  codeaction.ApplyCodeAction(lspserver, actions, '')

  var popups = popup_list()
  assert_equal(1, popups->len())
  var bnr = winbufnr(popups[0])
  assert_equal([
    ' 1. *Apply preferred fix ',
    ' 2. Apply fallback fix '
  ], getbufline(bnr, 1, '$'))
  popup_close(popups[0])

  g:LspOptionsSet({codeActionPopupDetails: 'kind'})
  codeaction.ApplyCodeAction(lspserver, actions, '')

  popups = popup_list()
  assert_equal(1, popups->len())
  bnr = winbufnr(popups[0])
  assert_equal([
    ' 1. *Apply preferred fix      [source] ',
    ' 2. Apply fallback fix      [quickfix] '
  ], getbufline(bnr, 1, '$'))
  popup_close(popups[0])

  g:LspOptionsSet({codeActionPopupDetails: 'full-kind'})
  codeaction.ApplyCodeAction(lspserver, actions, '')

  popups = popup_list()
  assert_equal(1, popups->len())
  bnr = winbufnr(popups[0])
  assert_equal([
    ' 1. *Apply preferred fix    [source.fixAll] ',
    ' 2. Apply fallback fix           [quickfix] '
  ], getbufline(bnr, 1, '$'))
  popup_close(popups[0])

  g:LspOptionsSet({codeActionPopupDetails: 'server'})
  codeaction.ApplyCodeAction(lspserver, actions, '')

  popups = popup_list()
  assert_equal(1, popups->len())
  bnr = winbufnr(popups[0])
  assert_equal([
    ' 1. *Apply preferred fix    [ExampleServer] ',
    ' 2. Apply fallback fix      [ExampleServer] '
  ], getbufline(bnr, 1, '$'))
  popup_close(popups[0])

  g:LspOptionsSet({codeActionPopupDetails: 'kind-and-server'})
  codeaction.ApplyCodeAction(lspserver, actions, '')

  popups = popup_list()
  assert_equal(1, popups->len())
  bnr = winbufnr(popups[0])
  assert_equal([
    ' 1. *Apply preferred fix      [source] [ExampleServer] ',
    ' 2. Apply fallback fix      [quickfix] [ExampleServer] '
  ], getbufline(bnr, 1, '$'))
  popup_close(popups[0])

  g:LspOptionsSet({codeActionPopupDetails: 'full-kind-and-server'})
  codeaction.ApplyCodeAction(lspserver, actions, '')

  popups = popup_list()
  assert_equal(1, popups->len())
  bnr = winbufnr(popups[0])
  assert_equal([
    ' 1. *Apply preferred fix    [source.fixAll] [ExampleServer] ',
    ' 2. Apply fallback fix           [quickfix] [ExampleServer] '
  ], getbufline(bnr, 1, '$'))
  popup_close(popups[0])

  g:LspOptionsSet({usePopupInCodeAction: false})
enddef

# Test for :LspRename
def g:Test_LspRename()
  silent! edit XLspRename.c
  var lines: list<string> =<< trim END
    void F1(int count)
    {
	count = 20;

	++count;
    }

    void F2(int count)
    {
	count = 5;
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(0)
  cursor(1, 1)
  search('count')
  redraw!
  # The prompt for the new name, which opens when the reply to the
  # textDocument/prepareRename request arrives, reads the typed keys
  feedkeys("er\<CR>", 't')
  :LspRename
  g:WaitForReplies()
  redraw!
  var expected: list<string> =<< trim END
    void F1(int counter)
    {
	counter = 20;

	++counter;
    }

    void F2(int count)
    {
	count = 5;
    }
  END
  assert_equal(expected, getline(1, '$'))
  g:WaitForServerFileLoad(0)

  cursor(1, 1)
  search('counter')
  LspRename countvar
  g:WaitForReplies()
  var expected2: list<string> =<< trim END
    void F1(int countvar)
    {
	countvar = 20;

	++countvar;
    }

    void F2(int count)
    {
	count = 5;
    }
  END
  assert_equal(expected2, getline(1, '$'))

  # clangd refuses to rename a keyword, so there is no prompt, which would
  # read the <Esc>
  cursor(1, 1)
  feedkeys("\<Esc>", 't')
  :LspRename
  g:WaitForAssert(() => assert_match('^Error: Cannot rename symbol: ',
				     execute('messages')->split("\n")[-1]))
  assert_equal("\<Esc>", getcharstr(0))
  assert_equal(expected2, getline(1, '$'))
  sleep 100m
  bw!

  # empty file
  assert_equal('', execute('LspRename'))

  # file without an LSP server
  edit a.raku
  assert_equal('Error: Language server for "raku" file type supporting "rename" feature is not found',
	       execute('LspRename')->split("\n")[0])

  :%bw!
enddef

# Test for :LspSelectionExpand and :LspSelectionShrink
def g:Test_LspSelection()
  silent! edit XLspSelection.c
  var lines: list<string> =<< trim END
    void fnSel(int count)
    {
        int i;
        for (i = 0; i < 10; i++) {
           count++;
        }
        count = 20;
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(0)
  # start a block-wise visual mode, LspSelectionExpand should change this to
  # a characterwise visual mode.
  exe "normal! 1G\<C-V>G\"_y"
  cursor(2, 1)
  redraw!
  :LspSelectionExpand
  g:WaitForReplies()
  redraw!
  normal! y
  assert_equal('v', visualmode())
  assert_equal([2, 8], [line("'<"), line("'>")])
  # start a linewise visual mode, LspSelectionExpand should change this to
  # a characterwise visual mode.
  exe "normal! 3GViB\"_y"
  cursor(4, 29)
  redraw!
  :LspSelectionExpand
  g:WaitForReplies()
  redraw!
  normal! y
  assert_equal('v', visualmode())
  assert_equal([4, 5, 6, 5], [line("'<"), col("'<"), line("'>"), col("'>")])

  # Expand the visual selection.  The keys after the mappings wait for the
  # selection range reply.
  xnoremap <silent> le <Cmd>LspSelectionExpand<CR>
  xnoremap <silent> ls <Cmd>LspSelectionShrink<CR>
  cursor(5, 8)
  normal vley
  assert_equal([5, 8, 5, 12], [line("'<"), col("'<"), line("'>"), col("'>")])
  cursor(5, 8)
  normal vleley
  assert_equal([5, 8, 5, 14], [line("'<"), col("'<"), line("'>"), col("'>")])
  cursor(5, 8)
  normal vleleley
  assert_equal([4, 30, 6, 5], [line("'<"), col("'<"), line("'>"), col("'>")])
  cursor(5, 8)
  normal vleleleley
  assert_equal([4, 5, 6, 5], [line("'<"), col("'<"), line("'>"), col("'>")])
  cursor(5, 8)
  normal vleleleleley
  assert_equal([2, 1, 8, 1], [line("'<"), col("'<"), line("'>"), col("'>")])
  cursor(5, 8)
  normal vleleleleleley
  assert_equal([1, 1, 8, 1], [line("'<"), col("'<"), line("'>"), col("'>")])
  cursor(5, 8)
  normal vleleleleleleley
  assert_equal([1, 1, 8, 1], [line("'<"), col("'<"), line("'>"), col("'>")])

  # Shrink the visual selection
  cursor(5, 8)
  normal vlsy
  assert_equal([5, 8, 5, 12], [line("'<"), col("'<"), line("'>"), col("'>")])
  cursor(5, 8)
  normal vlelsy
  assert_equal([5, 8, 5, 12], [line("'<"), col("'<"), line("'>"), col("'>")])
  cursor(5, 8)
  normal vlelelsy
  assert_equal([5, 8, 5, 12], [line("'<"), col("'<"), line("'>"), col("'>")])
  cursor(5, 8)
  normal vlelelelsy
  assert_equal([5, 8, 5, 14], [line("'<"), col("'<"), line("'>"), col("'>")])
  cursor(5, 8)
  normal vlelelelelsy
  assert_equal([4, 30, 6, 5], [line("'<"), col("'<"), line("'>"), col("'>")])
  cursor(5, 8)
  normal vlelelelelelsy
  assert_equal([4, 5, 6, 5], [line("'<"), col("'<"), line("'>"), col("'>")])
  cursor(5, 8)
  normal vlelelelelelelsy
  assert_equal([2, 1, 8, 1], [line("'<"), col("'<"), line("'>"), col("'>")])

  # The selection covers exactly the text in the range.  A range that ends at
  # the end of a line doesn't include the line break.
  var expected: list<string> = ['count', 'count++', "{\n       count++;\n    }"]
  for i in range(3)
    cursor(5, 8)
    exe $'normal v{repeat("le", i + 1)}y'
    assert_equal(expected[i], @")
  endfor
  cursor(3, 9)
  normal vleley
  assert_equal('int i;', @")
  assert_equal([3, 5, 3, 10], [line("'<"), col("'<"), line("'>"), col("'>")])
  # Expand the selection with the cursor at its start
  cursor(5, 8)
  normal vleoley
  assert_equal('count++', @")

  # When 'selection' is "exclusive", the selection ends past the range
  set selection=exclusive
  for i in range(3)
    cursor(5, 8)
    exe $'normal v{repeat("le", i + 1)}y'
    assert_equal(expected[i], @")
  endfor
  cursor(5, 8)
  normal vlelelelsy
  assert_equal('count++', @")
  cursor(3, 9)
  normal vleley
  assert_equal('int i;', @")
  set selection&

  xunmap le
  xunmap ls
  bw!

  # empty file
  assert_equal('', execute('LspSelectionExpand'))

  # file without an LSP server
  edit a.raku
  assert_equal('Error: Language server for "raku" file type supporting "selectionRange" feature is not found',
	       execute('LspSelectionExpand')->split("\n")[0])

  :%bw!
enddef

# Test for :LspGotoDefinition, :LspGotoDeclaration and :LspGotoImpl
def g:Test_LspGotoSymbol()
  settagstack(0, {items: []})
  silent! edit XLspGotoSymbol.cpp
  var lines: list<string> =<< trim END
    class base {
	public:
	    virtual void print();
    };

    void base::print()
    {
    }

    class derived : public base {
	public:
	    void print() {}
    };

    void f1(void)
    {
	base *bp;
	derived d;
	bp = &d;

	bp->print();
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(0)

  cursor(21, 6)
  :LspGotoDeclaration
  g:WaitForReplies()
  assert_equal([3, 19], [line('.'), col('.')])
  exe "normal! \<C-t>"
  assert_equal([21, 6], [line('.'), col('.')])
  assert_equal(1, winnr('$'))

  :LspGotoDefinition
  g:WaitForReplies()
  assert_equal([6, 12], [line('.'), col('.')])
  exe "normal! \<C-t>"
  assert_equal([21, 6], [line('.'), col('.')])
  assert_equal(1, winnr('$'))

  # Command modifiers
  :topleft LspGotoDefinition
  g:WaitForReplies()
  assert_equal([6, 12], [line('.'), col('.')])
  assert_equal([1, 2], [winnr(), winnr('$')])
  close
  exe "normal! \<C-t>"
  assert_equal([21, 6], [line('.'), col('.')])

  :tab LspGotoDefinition
  g:WaitForReplies()
  assert_equal([6, 12], [line('.'), col('.')])
  assert_equal([2, 2, 1], [tabpagenr(), tabpagenr('$'), winnr('$')])
  tabclose
  exe "normal! \<C-t>"
  assert_equal([21, 6], [line('.'), col('.')])

  # :LspGotoTypeDef
  cursor(21, 2)
  :LspGotoTypeDef
  g:WaitForReplies()
  assert_equal([1, 7], [line('.'), col('.')])
  exe "normal! \<C-t>"
  assert_equal([21, 2], [line('.'), col('.')])

  # :LspGotoImpl
  cursor(21, 6)
  :LspGotoImpl
  g:WaitForReplies()
  assert_equal([12, 11], [line('.'), col('.')])
  exe "normal! \<C-t>"
  assert_equal([21, 6], [line('.'), col('.')])

  # FIXME: The following tests are failing in Github CI. Comment out for now.
  if 0
  # Error cases
  :messages clear
  cursor(11, 5)
  :LspGotoDeclaration
  var m = execute('messages')->split("\n")
  assert_equal('symbol declaration is not found', m[1])
  :messages clear
  :LspGotoDefinition
  m = execute('messages')->split("\n")
  assert_equal('symbol definition is not found', m[1])
  :messages clear
  :LspGotoImpl
  m = execute('messages')->split("\n")
  assert_equal('symbol implementation is not found', m[1])
  :messages clear
  endif

  # Test for LspPeekDeclaration
  cursor(21, 6)
  var bnum = bufnr()
  :LspPeekDeclaration
  g:WaitForReplies()
  var plist = popup_list()
  assert_true(1, plist->len())
  assert_equal(bnum, plist[0]->winbufnr())
  assert_equal(3, line('.', plist[0]))
  popup_clear()
  # tag stack should not be changed
  assert_fails("normal! \<C-t>", 'E555:')

  # Test for LspPeekDefinition
  :LspPeekDefinition
  g:WaitForReplies()
  plist = popup_list()
  assert_true(1, plist->len())
  assert_equal(bnum, plist[0]->winbufnr())
  assert_equal(6, line('.', plist[0]))
  popup_clear()
  # tag stack should not be changed
  assert_fails("normal! \<C-t>", 'E555:')

  # FIXME: :LspPeekTypeDef and :LspPeekImpl are supported only with clang-14.
  # This clangd version is not available in Github CI.

  :%bw!

  # empty file
  assert_equal('', execute('LspGotoDefinition'))
  assert_equal('', execute('LspGotoDeclaration'))
  assert_equal('', execute('LspGotoImpl'))

  # file without an LSP server
  edit a.raku
  assert_equal('Error: Language server for "raku" file type supporting "definition" feature is not found',
	       execute('LspGotoDefinition')->split("\n")[0])
  assert_equal('Error: Language server for "raku" file type supporting "declaration" feature is not found',
	       execute('LspGotoDeclaration')->split("\n")[0])
  assert_equal('Error: Language server for "raku" file type supporting "implementation" feature is not found',
	       execute('LspGotoImpl')->split("\n")[0])

  :%bw!
enddef

# Test for :LspGotoDefinition jumping to a file whose name has characters that
# are special in the file name argument of an Ex command
def g:Test_LspGotoDefinition_SpecialFileName()
  var hdr: string = 'Xgoto [1]%#.h'
  writefile(['int xgoto_special;'], hdr)
  writefile([$'#include "{hdr}"',
	     'int xgoto_use(void) { return xgoto_special; }'], 'Xgoto.c')

  try
    :silent! edit Xgoto.c
    g:WaitForServerFileLoad(0)
    :setlocal nomodified

    cursor(2, 30)
    :LspGotoDefinition
    g:WaitForReplies()
    assert_equal([hdr, 1, 5, 1],
		 [expand('%:t'), line('.'), col('.'), winnr('$')])
    var hdrBnr: number = bufnr()
    exe "normal! \<C-t>"
    assert_equal(['Xgoto.c', 2, 30], [expand('%:t'), line('.'), col('.')])

    exe $'bwipe {hdrBnr}'
    :topleft LspGotoDefinition
    g:WaitForReplies()
    assert_equal([hdr, 1, 5, 1, 2],
		 [expand('%:t'), line('.'), col('.'), winnr(), winnr('$')])
  finally
    delete('Xgoto.c')
    delete(hdr)
    :%bw!
  endtry
enddef

# Test for the diagnostics of, and :LspGotoDefinition jumping to, files whose
# names used as a file pattern match the names of other loaded files
def g:Test_LspDiagAndGotoDefinition_FileNameIsNotAPattern()
  var src: string = 'Xexact[1].c'
  var hdr: string = 'Xexact[1].h'
  writefile(['int xexact_target;'], hdr)
  writefile([$'#include "{hdr}"',
	     'int xexact_use(void) { return xexact_target; }',
	     'int xexact_err(void) { return xexact_undeclared; }'], src)
  writefile(['int xexact_decoy;'], 'Xexact1.c')
  writefile(['int xexact_decoy;'], 'Xexact1.h')

  try
    :silent! edit Xexact1.h
    :silent! edit Xexact1.c
    exe $'silent! edit {src->fnameescape()}'
    g:WaitForDiags(1)

    cursor(2, 31)
    :LspGotoDefinition
    g:WaitForReplies()
    assert_equal([hdr, 1, 5], [expand('%:t'), line('.'), col('.')])
  finally
    delete(src)
    delete(hdr)
    delete('Xexact1.c')
    delete('Xexact1.h')
    :%bw!
  endtry
enddef

# Test for :LspSwitchSourceHeader with file names that have characters that
# are special in the file name argument of an Ex command
def g:Test_LspSwitchSourceHeader_SpecialFileName()
  var src: string = 'Xswitch [1]%#.c'
  var hdr: string = 'Xswitch [1]%#.h'
  writefile(['int xswitch_special;'], hdr)
  writefile([$'#include "{hdr}"', 'int xswitch_special = 1;'], src)

  try
    exe $'silent! edit {src->fnameescape()}'
    g:WaitForServerFileLoad(0)
    :setlocal nomodified

    :LspSwitchSourceHeader
    g:WaitForReplies()
    assert_equal(hdr, expand('%:t'))
  finally
    delete(src)
    delete(hdr)
    :%bw!
  endtry
enddef

# Test for :LspHighlight
def g:Test_LspHighlight()
  silent! edit XLspHighlight.c
  var lines: list<string> =<< trim END
    void f1(int arg)
    {
      int i = arg;
      arg = 2;
      if (arg == 2) {
        arg = 3;
      }
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(0)
  cursor(1, 13)
  :LspHighlight
  g:WaitForReplies()
  var expected: dict<any>
  expected = {id: 0, col: 13, end: 1, type: 'LspTextRef', length: 3, start: 1}
  expected.type_bufnr = 0
  assert_equal([expected], prop_list(1))
  expected = {id: 0, col: 11, end: 1, type: 'LspReadRef', length: 3, start: 1}
  expected.type_bufnr = 0
  assert_equal([expected], prop_list(3))
  expected = {id: 0, col: 3, end: 1, type: 'LspWriteRef', length: 3, start: 1}
  expected.type_bufnr = 0
  assert_equal([expected], prop_list(4))
  :LspHighlightClear
  assert_equal([], prop_list(1))
  assert_equal([], prop_list(3))
  assert_equal([], prop_list(4))

  cursor(5, 3) # if (arg == 2) {
  var output = execute(['LspHighlight', 'g:WaitForReplies()'])->split("\n")
  assert_equal('Warn: No highlight for the current position', output[0])
  :%bw!
enddef

# Test for :LspHover
def g:Test_LspHover()
  silent! edit XLspHover.c
  var lines: list<string> =<< trim END
    int f1(int a)
    {
      return 0;
    }

    void f2(void)
    {
      f1(5);
      char *z = "z";
      f1(z);
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(1)
  cursor(8, 4)
  var output = execute([':LspHover', 'g:WaitForReplies()'])->split("\n")
  assert_equal([], output)
  var p: list<number> = popup_list()
  assert_equal(1, p->len())
  # clangd 22 and later separate the paragraphs with empty lines, the earlier
  # versions use hard line breaks (two spaces at the end of a line).
  var expected = clangdVerMajor > 21
    ? ['### function `f1`', '', '---', '→ `int`', '', 'Parameters:', '', '- `int a`', '', '---', '```cpp', 'int f1(int a)', '```']
    : ['### function `f1`  ', '', '---', '→ `int`  ', 'Parameters:  ', '- `int a`', '', '---', '```cpp', 'int f1(int a)', '```']
  assert_equal(expected, getbufline(winbufnr(p[0]), 1, '$'))

  # Re-running :LspHover at the same position should replace the existing
  # hover popup, not create additional hover popups.
  :LspHover
  g:WaitForReplies()
  assert_equal(1, popup_list()->len())
  var activeHoverPopups = popup_list()
  popup_close(activeHoverPopups[0])
  cursor(7, 1)
  output = execute([':LspHover', 'g:WaitForReplies()'])->split("\n")
  assert_equal('Warn: No documentation found for current keyword', output[0])
  output = execute([':silent LspHover', 'g:WaitForReplies()'])->split("\n")
  assert_equal([], output)
  assert_equal([], popup_list())

  # Open a diagnostics popup first, then request hover.
  # Expect both popups to coexist: :LspHover should manage only its own popup
  # and must not close unrelated popups.
  cursor(10, 6)
  :LspDiag current
  assert_equal(1, popup_list()->len())
  :LspHover
  g:WaitForReplies()
  assert_equal(2, popup_list()->len())
  popup_clear()

  # When hoverInPreview is enabled, :LspHover should render into the preview
  # window named "LspHover" and reuse that preview window across calls.
  g:LspOptionsSet({hoverInPreview: true})
  cursor(8, 4)
  :LspHover
  g:WaitForReplies()
  assert_equal([2, 2, 'preview'], [winnr('$'), winnr(), win_gettype(1)])
  assert_equal('LspHover', winbufnr(1)->bufname())
  cursor(9, 9)
  :LspHover
  g:WaitForReplies()
  assert_equal([2, 2, 'preview'], [winnr('$'), winnr(), win_gettype(1)])
  g:LspOptionsSet({hoverInPreview: false})
  :pclose

  var hoverServer = buf.CurbufGetServerChecked('hover')

  # Directly feed a synthetic plaintext hover reply and verify
  #   1) lines are preserved as-is, and
  #   2) the hover buffer filetype is set to "text".
  hover.HoverReply(hoverServer,
    {contents: {kind: 'plaintext', value: "line one\nline two"}},
    {}, 'silent')
  p = popup_list()
  assert_equal(1, p->len())
  assert_equal(['line one', 'line two'], getbufline(winbufnr(p[0]), 1, '$'))
  assert_equal('text', getbufvar(winbufnr(p[0]), '&filetype'))
  popup_clear()

  # Hover cache behavior:
  #   - first lookup at a position is a miss,
  #   - after one successful hover reply, same-position lookup is a hit,
  #   - moving the cursor invalidates the cache,
  #   - changing buffer text (changedtick) invalidates the cache.
  cursor(8, 4)
  var reqctx = hover.HoverRequestContextGet(hoverServer)
  assert_equal(false, hover.HoverShowCached(reqctx, hoverServer, 'silent'))

  :LspHover
  g:WaitForAssert(() => assert_equal(1, popup_list()->len()))
  popup_clear()

  assert_equal(true, hover.HoverShowCached(reqctx, hoverServer, 'silent'))
  assert_equal(1, popup_list()->len())
  popup_clear()

  cursor(9, 9)
  var movedReqctx = hover.HoverRequestContextGet(hoverServer)
  assert_equal(false, hover.HoverShowCached(movedReqctx, hoverServer, 'silent'))

  cursor(8, 4)
  setline(1, getline(1, 1)[0] .. ' ')
  setline(1, 'int f1(int a)')
  var changedReqctx = hover.HoverRequestContextGet(hoverServer)
  assert_equal(false, hover.HoverShowCached(changedReqctx, hoverServer, 'silent'))

  # Simulate an async race: capture request context at position A, move to
  # position B, then deliver a reply for A. The stale reply must be ignored,
  # and must not be shown or cached.
  cursor(8, 4)
  reqctx = hover.HoverRequestContextGet(hoverServer)
  cursor(9, 9)
  hover.HoverReply(hoverServer, {contents: 'stale hover result'}, {}, 'silent', reqctx)
  assert_equal([], popup_list())
  cursor(8, 4)
  assert_equal(false, hover.HoverShowCached(reqctx, hoverServer, 'silent'))

  # Auto-hover scheduling is gated by the option. With hoverOnCursorHold
  # disabled, scheduling should be a no-op.
  g:LspOptionsSet({hoverOnCursorHold: false})
  cursor(8, 4)
  hover.HoverAutoSchedule(bufnr())
  :sleep 20m
  assert_equal([], popup_list())

  # With hoverOnCursorHold enabled, scheduling should trigger a debounced
  # hover request and eventually display a hover popup.
  g:LspOptionsSet({hoverOnCursorHold: true, hoverDelay: 1})
  cursor(8, 4)
  hover.HoverAutoSchedule(bufnr())
  g:WaitForAssert(() => assert_equal(1, popup_list()->len()))
  popup_clear()

  # HoverAutoStop should cancel a pending timer and clear the buffer-local
  # timer handle. Temporarily disable the LSPTest shortcut of the hover timer
  # to ensure a real timer is created.
  var saveLspTest = get(g:, 'LSPTest', false)
  g:LSPTest = false
  g:LspOptionsSet({hoverOnCursorHold: true, hoverDelay: 1000})
  hover.HoverAutoSchedule(bufnr())
  var hoverTimer = getbufvar(bufnr(), 'LspHoverTimer', -1)
  assert_true(hoverTimer != -1)
  hover.HoverAutoStop(bufnr())
  assert_equal(-1, getbufvar(bufnr(), 'LspHoverTimer', -1))
  g:LSPTest = saveLspTest

  g:LspOptionsSet({hoverOnCursorHold: false})

  :%bw!
enddef

# Test for :LspShowSignature
def g:Test_LspShowSignature()
  g:LspOptionsSet({echoSignature: false, showSignatureDocs: false})

  silent! edit XLspShowSignature.c
  var lines: list<string> =<< trim END
    int MyFunc(int a, int b)
    {
      return 0;
    }

    void f2(void)
    {
      MyFunc( 
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(3)

  # Default output should be compact (label only) with highlighted active
  # parameter for the first argument.
  cursor(8, 10)
  :LspShowSignature
  g:WaitForAssert(() => assert_equal(1, popup_list()->len()))
  var p: list<number> = popup_list()
  var bnr: number = winbufnr(p[0])
  assert_equal(['MyFunc(int a, int b) -> int'], getbufline(bnr, 1, '$'))
  var expected: dict<any>
  expected = {id: 0, col: 8, end: 1, type: 'signature', length: 5, start: 1}
  expected.type_bufnr = bnr
  assert_equal([expected], prop_list(1, {bufnr: bnr}))

  # Simulate a stale async reply: capture context at this position, move the
  # cursor, then deliver an empty reply for the old context. The visible
  # popup must remain unchanged.
  var sigserver = buf.CurbufGetServerChecked('signatureHelp')
  var reqctx = signature.SignatureRequestContextGet()
  cursor(1, 1)
  signature.SignatureHelp(sigserver, {}, {}, reqctx)
  assert_equal([p[0]], popup_list())

  # Editing after the first argument should highlight the second parameter in
  # the same popup, which stays where it is while the cursor is on its line.
  var pos: dict<any> = popup_getpos(p[0])
  setline(8, '  MyFunc(10, ')
  cursor(8, 13)
  :LspShowSignature
  expected = {id: 0, col: 15, end: 1, type: 'signature', length: 5, start: 1}
  expected.type_bufnr = bnr
  g:WaitForAssert(() => assert_equal([expected], prop_list(1, {bufnr: bnr})))
  assert_equal([p[0]], popup_list())
  assert_equal(['MyFunc(int a, int b) -> int'], getbufline(bnr, 1, '$'))
  assert_equal(pos, popup_getpos(p[0]))

  # On another line of the arguments, the popup is shown above that line.
  append(8, '         20')
  cursor(9, 11)
  :LspShowSignature
  g:WaitForAssert(() => assert_notequal(p, popup_list()))
  p = popup_list()
  assert_equal(1, p->len())
  bnr = winbufnr(p[0])
  assert_equal(pos.line + 1, popup_getpos(p[0]).line)
  expected.type_bufnr = bnr
  g:WaitForAssert(() => assert_equal([expected], prop_list(1, {bufnr: bnr})))

  popup_close(p[0])

  # Echo mode should avoid popup creation while still requesting signature help.
  g:LspOptionsSet({echoSignature: true, showSignatureDocs: false})
  :LspShowSignature
  g:WaitForReplies()
  g:WaitForAssert(() => assert_equal([], popup_list()))

  # Enabling docs should remain compatible with clangd replies.
  g:LspOptionsSet({echoSignature: false, showSignatureDocs: true})
  cursor(8, 13)
  :LspShowSignature
  g:WaitForAssert(() => assert_equal(1, popup_list()->len()))
  p = popup_list()
  bnr = winbufnr(p[0])
  assert_match('^MyFunc(int a, int b) -> int', getbufline(bnr, 1, 1)[0])
  popup_close(p[0])

  # Disable auto show signature and display the signature using a command
  g:LspOptionsSet({showSignature: false, echoSignature: false})
  cursor(8, 10)
  :LspShowSignature
  g:WaitForAssert(() => assert_equal(1, popup_list()->len()))
  p = popup_list()
  bnr = winbufnr(p[0])
  assert_equal(['MyFunc(int a, int b) -> int'], getbufline(bnr, 1, '$'))
  popup_close(p[0])

  # Invoking show signature where there is no signature should not cause an
  # error
  cursor(1, 1)
  :LspShowSignature
  g:WaitForReplies()

  g:LspOptionsSet({showSignature: true, echoSignature: false, showSignatureDocs: false})
  :%bw!
enddef

# Test for showing the signature automatically when Insert mode is entered
# right after a trigger character, as in the arguments of a call, also after
# leaving Insert mode closed it, but not elsewhere.
def g:Test_LspShowSignature_InsertEnter()
  g:LspOptionsSet({echoSignature: false, showSignatureDocs: false})

  silent! edit XLspShowSignatureInsertEnter.c
  var lines: list<string> =<< trim END
    int MyFunc(int a, int b)
    {
      return 0;
    }

    void f2(void)
    {
      MyFunc(

      );
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(1)

  # Enter Insert mode with "cmd" and return the lines of the signature popup
  # shown then, or [] when none is shown in "maxTries" times 10 ms.
  # feedkeys() stays in Insert mode with the "!" flag, so a timer leaves it.
  var SigPopupOnInsert = (cmd: string, maxTries: number): list<string> => {
    var popupLines: list<string> = []
    var tries = 0
    timer_start(10, (timer) => {
      var popups = popup_list()
      if !popups->empty()
	popupLines = getbufline(popups[0]->winbufnr(), 1, '$')
      endif
      tries += 1
      if !popups->empty() || tries >= maxTries
	timer_stop(timer)
	feedkeys("\<Esc>", 't')
      endif
    }, {repeat: -1})
    feedkeys(cmd, 'xt!')
    return popupLines
  }
  var sig: list<string> = ['MyFunc(int a, int b) -> int']

  cursor(8, 1)
  assert_equal(sig, SigPopupOnInsert('A', 500))
  assert_equal([], popup_list())
  assert_equal(sig, SigPopupOnInsert('A', 500))
  assert_equal([], popup_list())

  # On a line of the arguments of a call that spans several lines, below the
  # trigger character
  cursor(9, 1)
  assert_equal(sig, SigPopupOnInsert('I', 500))
  assert_equal([], popup_list())
  cursor(8, 1)
  assert_equal(sig, SigPopupOnInsert('o', 500))
  assert_equal([], popup_list())

  # After a comma, skipping the white space after it
  setline(8, '  MyFunc(10, ')
  assert_equal(sig, SigPopupOnInsert('A', 500))
  assert_equal([], popup_list())

  # Not after an argument, nor on a line below one
  setline(8, '  MyFunc(10')
  assert_equal([], SigPopupOnInsert('A', 20))
  cursor(9, 1)
  assert_equal([], SigPopupOnInsert('I', 20))

  :%bw!
enddef

# Additional signature-help coverage for behavior that is difficult to trigger
# from clangd responses alone.
def g:Test_LspShowSignature_SyntheticSession()
  g:LspOptionsSet({echoSignature: false, showSignatureDocs: true})

  silent! edit XLspShowSignatureSynthetic.c
  setline(1, ['void f2(void) {', '  MyFunc(', '}'])
  cursor(2, 9)

  var lspserver = {
    id: 4242,
    signaturePopup: -1
  }
  var sighelp = {
    signatures: [
      {
        label: 'MyFunc(int a, int b) -> int',
        documentation: {
          kind: 'markdown',
          value: "Signature details\n\n```c\nMyFunc(1, 2)\n```"
        },
        parameters: [
          {label: 'int a', documentation: 'first argument'},
          {label: 'int b', documentation: 'second argument'}
        ],
        # Explicit null means suppress active-parameter highlight for this
        # signature even when top-level activeParameter is present.
        activeParameter: v:null
      },
      {
        label: 'MyFunc(float a, float b) -> int',
        parameters: [
          {label: 'float a'},
          {label: 'float b'}
        ],
        activeParameter: 1
      }
    ],
    activeSignature: 0,
    activeParameter: 1
  }

  signature.SignatureHelp(lspserver, sighelp, {})
  g:WaitForAssert(() => assert_equal(1, popup_list()->len()))

  var popups = popup_list()
  var bnr = winbufnr(popups[0])
  assert_equal('lspgfm', getbufvar(bnr, '&filetype'))
  assert_equal('MyFunc(int a, int b) -> int  (1/2)', getbufline(bnr, 1, 1)[0])

  # activeParameter is null on the first signature: no highlight should be set.
  assert_equal([], prop_list(1, {bufnr: bnr}))

  # Empty signature-help result should close the popup and reset the session.
  signature.SignatureHelp(lspserver, {}, {})
  assert_equal([], popup_list())

  g:LspOptionsSet({echoSignature: false, showSignatureDocs: false})
  :%bw!
enddef

# Test parameter documentation in signature help (string format)
def g:Test_LspShowSignature_ParameterDocStringFormat()
  g:LspOptionsSet({echoSignature: false, showSignatureDocs: true})

  silent! edit XLspShowSignature_ParamDocString.c
  setline(1, ['void f() {', '  Func(', '}'])
  cursor(2, 8)

  var lspserver = {
    id: 5000,
    signaturePopup: -1
  }
  var sighelp = {
    signatures: [
      {
        label: 'Func(int x, int y)',
        documentation: 'Main function',
        parameters: [
          {label: 'int x', documentation: 'first parameter (string doc)'},
          {label: 'int y', documentation: 'second parameter (string doc)'}
        ],
        activeParameter: 0
      }
    ],
    activeSignature: 0,
    activeParameter: 0
  }

  signature.SignatureHelp(lspserver, sighelp, {})
  g:WaitForAssert(() => assert_equal(1, popup_list()->len()))
  var popups = popup_list()
  var bnr = winbufnr(popups[0])

  # Verify signature label and parameter highlighting
  var lines = getbufline(bnr, 1, '$')
  assert_equal('Func(int x, int y)', lines[0])

  # Verify text property for first parameter 'int x'
  var props = prop_list(1, {bufnr: bnr})
  assert_equal(1, props->len())
  assert_equal('signature', props[0].type)
  assert_equal(6, props[0].col)
  assert_equal(5, props[0].length) # 'int x'

  # Verify parameter doc is present
  assert_match('first parameter', lines->join('\n'))

  popup_close(popups[0])
  g:LspOptionsSet({echoSignature: false, showSignatureDocs: false})
  :%bw!
enddef

# Test parameter documentation in signature help (markdown format)
def g:Test_LspShowSignature_ParameterDocMarkdown()
  g:LspOptionsSet({echoSignature: false, showSignatureDocs: true})

  silent! edit XLspShowSignature_ParamDocMarkdown.c
  setline(1, ['void f() {', '  Process(', '}'])
  cursor(2, 11)

  var lspserver = {
    id: 5001,
    signaturePopup: -1
  }
  var sighelp = {
    signatures: [
      {
        label: 'Process(const char* data, int count)',
        documentation: {
          kind: 'markdown',
          value: '# Process Function\nProcesses the data buffer.'
        },
        parameters: [
          {
            label: 'const char* data',
            documentation: {
              kind: 'markdown',
              value: '**Data buffer** - pointer to input data\n'
            }
          },
          {
            label: 'int count',
            documentation: {kind: 'plaintext', value: 'Element count'}
          }
        ],
        activeParameter: 0
      }
    ],
    activeSignature: 0,
    activeParameter: 0
  }

  signature.SignatureHelp(lspserver, sighelp, {})
  g:WaitForAssert(() => assert_equal(1, popup_list()->len()))
  var popups = popup_list()
  var bnr = winbufnr(popups[0])

  # Markdown filetype should be set
  assert_equal('lspgfm', getbufvar(bnr, '&filetype'))

  var lines = getbufline(bnr, 1, '$')
  assert_equal('Process(const char* data, int count)', lines[0])

  # Verify markdown content is included
  assert_match('Process Function', lines->join('\n'))

  popup_close(popups[0])
  g:LspOptionsSet({echoSignature: false, showSignatureDocs: false})
  :%bw!
enddef

# Test out-of-range active parameter falls back to last parameter (variadic)
def g:Test_LspShowSignature_OutOfRangeActiveParam()
  g:LspOptionsSet({echoSignature: false, showSignatureDocs: false})

  silent! edit XLspShowSignature_OutOfRange.c
  setline(1, ['void f() {', '  Printf(', '}'])
  cursor(2, 10)

  var lspserver = {
    id: 5002,
    signaturePopup: -1
  }
  # Signature has 3 parameters but activeParameter is 10 (out of range)
  # Should fall back to the last parameter (index 2)
  var sighelp = {
    signatures: [
      {
        label: 'Printf(const char* fmt, ...)',
        parameters: [
          {label: 'const char* fmt'},
          {label: '...'}
        ]
      }
    ],
    activeSignature: 0,
    activeParameter: 10  # Out of range - should clamp to last param
  }

  signature.SignatureHelp(lspserver, sighelp, {})
  g:WaitForAssert(() => assert_equal(1, popup_list()->len()))
  var popups = popup_list()
  var bnr = winbufnr(popups[0])

  # Highlight should be on the second parameter '...'
  var props = prop_list(1, {bufnr: bnr})
  assert_equal(1, props->len())
  assert_equal('signature', props[0].type)
  # The '...' should be highlighted
  assert_equal(25, props[0].col) # Position of '...'

  popup_close(popups[0])
  :%bw!
enddef

# Test echo mode signature display
def g:Test_LspShowSignature_EchoMode()
  g:LspOptionsSet({echoSignature: true, showSignatureDocs: false})

  silent! edit XLspShowSignature_Echo.c
  setline(1, ['void f() {', '  Add(', '}'])
  cursor(2, 7)

  var lspserver = {
    id: 5003,
    signaturePopup: -1
  }
  var sighelp = {
    signatures: [
      {
        label: 'Add(int a, int b) -> int',
        documentation: 'Adds two integers',
        parameters: [
          {label: 'int a'},
          {label: 'int b'}
        ],
        activeParameter: 0
      }
    ],
    activeSignature: 0,
    activeParameter: 0
  }

  signature.SignatureHelp(lspserver, sighelp, {})

  # Echo mode should NOT create any popups
  assert_equal([], popup_list())

  g:LspOptionsSet({echoSignature: false, showSignatureDocs: false})
  :%bw!
enddef

# Test empty signature response closes popup
def g:Test_LspShowSignature_EmptyResponse()
  g:LspOptionsSet({echoSignature: false, showSignatureDocs: false})

  silent! edit XLspShowSignature_Empty.c
  setline(1, ['void f() {', '  Func(', '}'])
  cursor(2, 9)

  var lspserver = {
    id: 5004,
    signaturePopup: -1
  }

  # First, create a valid signature popup
  var sighelp = {
    signatures: [
      {
        label: 'Func(int x)',
        parameters: [{label: 'int x'}],
        activeParameter: 0
      }
    ],
    activeSignature: 0,
    activeParameter: 0
  }

  signature.SignatureHelp(lspserver, sighelp, {})
  g:WaitForAssert(() => assert_equal(1, popup_list()->len()))

  # Now send an empty response
  signature.SignatureHelp(lspserver, {}, {})
  assert_equal([], popup_list())

  :%bw!
enddef

# Test offset-based parameter label highlighting (UTF-16 encoding)
def g:Test_LspShowSignature_OffsetLabelHighlight()
  g:LspOptionsSet({echoSignature: false, showSignatureDocs: false})

  silent! edit XLspShowSignature_OffsetLabel.c
  setline(1, ['void f() {', '  Fn(', '}'])
  cursor(2, 7)

  var lspserver = {
    id: 5005,
    signaturePopup: -1,
    posEncoding: 16
  }
  # Use array-format label for offset-based highlighting
  var sighelp = {
    signatures: [
      {
        label: 'Fn(int x, double y)',
        parameters: [
          {label: [3, 8]},  # 'int x'
          {label: [10, 18]}  # 'double y'
        ],
        activeParameter: 1
      }
    ],
    activeSignature: 0,
    activeParameter: 1
  }

  signature.SignatureHelp(lspserver, sighelp, {})
  g:WaitForAssert(() => assert_equal(1, popup_list()->len()))
  var popups = popup_list()
  var bnr = winbufnr(popups[0])

  # Verify the text property of the second parameter
  var props = prop_list(1, {bufnr: bnr})
  assert_equal(1, props->len())
  assert_equal('signature', props[0].type)
  assert_equal([11, 8], [props[0].col, props[0].length])

  popup_close(popups[0])
  :%bw!
enddef

# Test multi-signature with only one parameter each
def g:Test_LspShowSignature_SimpleOverloads()
  g:LspOptionsSet({echoSignature: false, showSignatureDocs: false})

  silent! edit XLspShowSignature_SimpleOverloads.c
  setline(1, ['void f() {', '  Get(', '}'])
  cursor(2, 7)

  var lspserver = {
    id: 5006,
    signaturePopup: -1
  }
  var sighelp = {
    signatures: [
      {
        label: 'Get(int)',
        parameters: [{label: 'int'}],
        activeParameter: 0
      },
      {
        label: 'Get(double)',
        parameters: [{label: 'double'}],
        activeParameter: 0
      },
      {
        label: 'Get(void*)  -> void*',
        parameters: [{label: 'void*'}],
        activeParameter: 0
      }
    ],
    activeSignature: 1,  # Start at second overload
    activeParameter: 0
  }

  signature.SignatureHelp(lspserver, sighelp, {})
  g:WaitForAssert(() => assert_equal(1, popup_list()->len()))
  var popups = popup_list()
  var bnr = winbufnr(popups[0])

  # Should display second overload with indicator
  assert_equal('Get(double)  (2/3)', getbufline(bnr, 1, 1)[0])

  popup_close(popup_list()[0])
  :%bw!
enddef

# Test signature with no parameters
def g:Test_LspShowSignature_NoParameters()
  g:LspOptionsSet({echoSignature: false, showSignatureDocs: false})

  silent! edit XLspShowSignature_NoParams.c
  setline(1, ['void f() {', '  Init(', '}'])
  cursor(2, 9)

  var lspserver = {
    id: 5007,
    signaturePopup: -1
  }
  var sighelp = {
    signatures: [
      {
        label: 'Init()',
      }
    ],
    activeSignature: 0,
    activeParameter: null
  }

  signature.SignatureHelp(lspserver, sighelp, {})
  g:WaitForAssert(() => assert_equal(1, popup_list()->len()))
  var popups = popup_list()
  var bnr = winbufnr(popups[0])

  # No parameters, so no highlighting
  var props = prop_list(1, {bufnr: bnr})
  assert_equal([], props)

  popup_close(popups[0])
  :%bw!
enddef

# Test context mismatch rejects stale replies
def g:Test_LspShowSignature_ContextMatch()
  g:LspOptionsSet({echoSignature: false, showSignatureDocs: false})

  silent! edit XLspShowSignature_Context.c
  setline(1, ['int x = 0;', 'void f() {', '  Call(', '}'])
  cursor(3, 8)

  var lspserver = {
    id: 5008,
    signaturePopup: -1
  }
  var sighelp = {
    signatures: [
      {
        label: 'Call(int arg)',
        parameters: [{label: 'int arg'}],
        activeParameter: 0
      }
    ],
    activeSignature: 0,
    activeParameter: 0
  }

  # Capture context at current position
  var reqctx = signature.SignatureRequestContextGet()

  # Display signature
  signature.SignatureHelp(lspserver, sighelp, {}, reqctx)
  g:WaitForAssert(() => assert_equal(1, popup_list()->len()))
  var popups = popup_list()
  var oldPopupId = popups[0]

  # Move to a different position
  cursor(1, 1)

  # Send an old reply for the old context - should be rejected
  var oldSighelp = {
    signatures: [
      {
        label: 'OldCall(float)',
        parameters: [{label: 'float'}],
        activeParameter: 0
      }
    ],
    activeSignature: 0,
    activeParameter: 0
  }
  signature.SignatureHelp(lspserver, oldSighelp, {}, reqctx)

  # Popup should still show the original signature (stale reply was rejected)
  popups = popup_list()
  assert_equal([oldPopupId], popups)

  popup_close(popups[0])
  :%bw!
enddef

# Test for :LspSymbolSearch
def g:Test_LspSymbolSearch()
  silent! edit XLspSymbolSearch.c
  var lines: list<string> =<< trim END
    void lsptest_funcA()
    {
    }

    void lsptest_funcB()
    {
    }

    void lsptest_funcC()
    {
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(0)

  cursor(1, 1)
  feedkeys(":LspSymbolSearch lsptest_funcB\<CR>", "xt")
  g:WaitForReplies()
  assert_equal([5, 6], [line('.'), col('.')])

  # The keys typed in the symbol menu wait for the symbols of the replies
  cursor(1, 1)
  feedkeys(":LspSymbolSearch lsptest_func\<CR>\<Down>\<Down>\<CR>", "xt")
  assert_equal([9, 6], [line('.'), col('.')])

  cursor(1, 1)
  feedkeys(":LspSymbolSearch lsptest_func\<CR>A\<BS>B\<CR>", "xt")
  assert_equal([5, 6], [line('.'), col('.')])

  var output = execute([':LspSymbolSearch lsptest_nonexist',
			'g:WaitForReplies()'])->split("\n")
  assert_equal('Warn: Symbol "lsptest_nonexist" is not found', output[0])

  :%bw!
enddef

# Test for selecting a :LspSymbolSearch match in a file whose name has
# characters that are special in the file name argument of an Ex command
def g:Test_LspSymbolSearch_SpecialFileName()
  var fname: string = 'Xsymsearch [1]%#.c'
  writefile(['void xsymsearch_funcA(void)', '{', '}',
	     'void xsymsearch_funcB(void)', '{', '}'], fname)
  writefile(['int xsymsearch_other;'], 'Xsymsearch.c')

  try
    exe $'silent! edit {fname->fnameescape()}'
    g:WaitForServerFileLoad(0)
    :setlocal nomodified
    # Keep the file loaded but not displayed in a window
    :silent! split Xsymsearch.c
    :wincmd p
    :hide
    g:WaitForServerFileLoad(0)
    :setlocal nomodified

    feedkeys(":LspSymbolSearch xsymsearch_func\<CR>", "xt")
    g:WaitForReplies()
    feedkeys("A\<BS>B", "xt")
    g:WaitForReplies()
    feedkeys("\<CR>", "xt")
    assert_equal([fname, 4, 6, 1],
		 [expand('%:t'), line('.'), col('.'), winnr('$')])
  finally
    delete(fname)
    delete('Xsymsearch.c')
    :%bw!
  endtry
enddef

# Test for :LspIncomingCalls
def g:Test_LspIncomingCalls()
  silent! edit XLspIncomingCalls.c
  var lines: list<string> =<< trim END
    void xFuncIncoming(void)
    {
    }

    void aFuncIncoming(void)
    {
      xFuncIncoming();
    }

    void bFuncIncoming(void)
    {
      xFuncIncoming();
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(0)
  cursor(1, 6)
  :LspIncomingCalls
  g:WaitForReplies()
  assert_equal([1, 2], [winnr(), winnr('$')])
  var l = getline(1, '$')
  var [open, closed] = has('gui_running') ? ['▼', '▶'] : ['-', '+']
  assert_equal('# Incoming calls to "xFuncIncoming"', l[0])
  assert_match($'{open} xFuncIncoming (XLspIncomingCalls.c \[.*\])', l[1])
  assert_match($'  {closed} aFuncIncoming (XLspIncomingCalls.c \[.*\])', l[2])
  assert_match($'  {closed} bFuncIncoming (XLspIncomingCalls.c \[.*\])', l[3])
  :%bw!
enddef

# Test for :LspOutline
def g:Test_LspOutline()
  silent! edit XLspOutline.c
  var lines: list<string> =<< trim END
    void aFuncOutline(void)
    {
    }

    void bFuncOutline(void)
    {
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(0)
  var winid = win_getid()
  :LspOutline
  g:WaitForReplies()
  assert_equal(2, winnr('$'))
  var bnum = winbufnr(winid + 1)
  assert_equal('LSP-Outline', bufname(bnum))
  assert_equal(['Function@', '  aFuncOutline', '  bFuncOutline'], getbufline(bnum, 4, '$'))

  # Validate position vert topleft
  assert_equal(['row', [['leaf', winid + 1], ['leaf', winid]]], winlayout())

  # Validate default width is 20
  assert_equal(20, winwidth(winid + 1))

  execute $':{bnum}bw'

  # Validate position vert botright
  g:LspOptionsSet({outlineOnRight: true})
  :LspOutline
  g:WaitForReplies()
  assert_equal(2, winnr('$'))
  bnum = winbufnr(winid + 2)
  assert_equal('LSP-Outline', bufname(bnum))
  assert_equal(['Function@', '  aFuncOutline', '  bFuncOutline'], getbufline(bnum, 4, '$'))
  assert_equal(['row', [['leaf', winid], ['leaf', winid + 2]]], winlayout())
  g:LspOptionsSet({outlineOnRight: false})
  execute $':{bnum}bw'

  # Validate <mods> position botright (below)
  :botright LspOutline
  g:WaitForReplies()
  assert_equal(2, winnr('$'))
  bnum = winbufnr(winid + 3)
  assert_equal('LSP-Outline', bufname(bnum))
  assert_equal(['Function@', '  aFuncOutline', '  bFuncOutline'], getbufline(bnum, 4, '$'))
  assert_equal(['col', [['leaf', winid], ['leaf', winid + 3]]], winlayout())
  execute $':{bnum}bw'

  # Validate that outlineWinSize works for LspOutline
  g:LspOptionsSet({outlineWinSize: 40})
  :LspOutline
  g:WaitForReplies()
  assert_equal(2, winnr('$'))
  bnum = winbufnr(winid + 4)
  assert_equal('LSP-Outline', bufname(bnum))
  assert_equal(['Function@', '  aFuncOutline', '  bFuncOutline'], getbufline(bnum, 4, '$'))
  assert_equal(40, winwidth(winid + 4))
  execute $':{bnum}bw'
  g:LspOptionsSet({outlineWinSize: 20})

  # Validate that <count> works for LspOutline
  :37LspOutline
  g:WaitForReplies()
  assert_equal(2, winnr('$'))
  bnum = winbufnr(winid + 5)
  assert_equal('LSP-Outline', bufname(bnum))
  assert_equal(['Function@', '  aFuncOutline', '  bFuncOutline'], getbufline(bnum, 4, '$'))
  assert_equal(37, winwidth(winid + 5))
  execute $':{bnum}bw'

  :%bw!
enddef

# Test for jumping from the :LspOutline window to a symbol in a file whose
# name has characters that are special in the file name argument of an Ex
# command
def g:Test_LspOutline_SpecialFileName()
  var fname: string = '+Xoutline [1]%#.c'
  writefile(['void xFuncOutlineSpecial(void)', '{', '}'], fname)

  try
    exe $'silent! edit {fname->fnameescape()}'
    g:WaitForServerFileLoad(0)
    :setlocal nomodified
    :LspOutline
    g:WaitForReplies()
    assert_equal(['Function@', '  xFuncOutlineSpecial'],
		 getbufline('LSP-Outline', 4, '$'))
    # Close the file window so that the jump opens the file again
    :close
    assert_equal('LSP-Outline', bufname())

    cursor(5, 1)
    exe "normal \<CR>"
    assert_equal([fname, 1, 6, 2],
		 [bufname(), line('.'), col('.'), winnr('$')])
  finally
    delete(fname)
    :%bw!
  endtry
enddef

# Test for setting the 'tagfunc'
def g:Test_LspTagFunc()
  var lines: list<string> =<< trim END
    void xFuncTag(void)
    {
    }

    void yFuncTag(void)
    {
    }

    void aFuncTag(void)
    {
      xFuncTag();
    }

    void bFuncTag(void)
    {
      yFuncTag();
    }
  END
  writefile(lines, 'Xtagfunc.c')
  :silent! edit Xtagfunc.c
  g:WaitForServerFileLoad(0)
  :setlocal tagfunc=lsp#lsp#TagFunc
  cursor(11, 4)
  :exe "normal \<C-]>"
  assert_equal([1, 6], [line('.'), col('.')])
  cursor(1, 1)
  assert_fails('exe "normal \<C-]>"', 'E433:')

  # Keep the cursor on a different symbol and do an explicit :tag lookup.
  cursor(11, 4)
  :tag yFuncTag
  assert_equal([5, 6], [line('.'), col('.')])

  # Completing a tag name and a pattern based lookup use the symbol names.
  assert_equal(['aFuncTag'], getcompletion('aFuncT', 'tag'))
  assert_equal(['xFuncTag'], getcompletion('xFuncT', 'tag'))
  cursor(11, 4)
  :tag /^bFuncT
  assert_equal([14, 6], [line('.'), col('.')])

  :set tagfunc&
  :%bw!
  delete('Xtagfunc.c')
enddef

# Test for the LspDiagsUpdated autocmd
def g:Test_LspDiagsUpdated_Autocmd()
  g:LspAutoCmd = 0
  autocmd_add([{event: 'User', pattern: 'LspDiagsUpdated', cmd: 'g:LspAutoCmd = g:LspAutoCmd + 1'}])
  silent! edit XLspDiagsAutocmd.c
  var lines: list<string> =<< trim END
    void aFuncDiag(void)
    {
	return;
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(0)
  # The server may publish more than one notification per document version,
  # so check that every diag update fires the autocmd, not an exact count.
  var count: number = g:LspAutoCmd
  assert_true(count > 0)
  setline(3, '    return:')
  redraw!
  g:WaitForDiags(1)
  assert_true(g:LspAutoCmd > count)
  count = g:LspAutoCmd
  setline(3, '    return;')
  redraw!
  g:WaitForDiags(0)
  assert_true(g:LspAutoCmd > count)
  :%bw!
  autocmd_delete([{event: 'User', pattern: 'LspDiagsUpdated'}])
enddef

# Test custom notification handlers
def g:Test_LspCustomNotificationHandlers()

  g:LSPTest_customNotificationHandlerReplied = false

  silent! edit XcustomNotification.c
  var lines: list<string> =<< trim END
    int a = 1;
    int main(void) {
      return a;
    }
  END
  setline(1, lines)
  g:WaitForAssert(() => assert_equal(true, g:LSPTest_customNotificationHandlerReplied))
  :%bw!
enddef

def g:Test_ScanFindIdent()
  :silent! edit XscanFindIdent.c
  var lines: list<string> =<< trim END
    int countFI;
    int fnFI(int a)
    {
      int hello;
      hello =    a;
      return    countFI + 1;
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(0)
  :redraw!

  # LspGotoDefinition et al
  cursor(5, 10)
  assert_equal([], execute(['LspGotoDefinition', 'g:WaitForReplies()'])->split("\n"))
  assert_equal([2, 14], [line('.'), col('.')])

  cursor(6, 10)
  assert_equal([], execute(['LspGotoDefinition', 'g:WaitForReplies()'])->split("\n"))
  assert_equal([1, 5], [line('.'), col('.')])

  # LspShowReferences
  cursor(6, 10)
  assert_equal([], execute(['LspShowReferences', 'g:WaitForReplies()'])->split("\n"))
  :lclose

  # LspRename
  cursor(6, 10)
  assert_equal([], execute(['LspRename counterFI', 'g:WaitForReplies()'])->split("\n"))
  assert_equal('int counterFI;', getline(1))
  assert_equal('  return    counterFI + 1;', getline(6))

  :%bw!
enddef

# Test for doing omni completion from the first column
def g:Test_OmniComplete_FirstColumn()
  :silent! edit XOmniCompleteFirstColumn.c
  var lines: list<string> =<< trim END
    typedef struct Foo_ {
    } Foo_t;

    #define FOO 1
  END
  setline(1, lines)
  g:WaitForServerFileLoad(0)
  redraw!

  g:FeedOmniCompleteKeys("G0i\<C-X>\<C-O>")
  assert_equal('Foo_t#define FOO 1', getline('.'))
  :%bw!
enddef

# Test for doing omni completion with a multibyte character
def g:Test_OmniComplete_Multibyte()
  :silent! edit XOmniCompleteMultibyte.c
  var lines: list<string> =<< trim END
    #include <string.h>
    void Fn(void)
    {
      int thisVar = 1;
      int len = strlen("©©©©©") + thisVar;
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(0)
  redraw!

  cursor(5, 36)
  g:FeedOmniCompleteKeys("cwthis\<C-X>\<C-O>")
  assert_equal('  int len = strlen("©©©©©") + thisVar;', getline('.'))
  :%bw!
enddef

# Test for doing omni completion for a struct field
def g:Test_OmniComplete_Struct()
  :silent! edit XOmniCompleteStruct.c
  var lines: list<string> =<< trim END
    struct test_ {
        int foo;
        int bar;
        int baz;
    };
    void Fn(void)
    {
        struct test_ myTest;
        struct test_ *pTest;
        myTest.bar = 10;
        pTest->bar = 20;
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(0)
  redraw!

  # Vim handles a CTRL-N typed while 'omnifunc' waits for the reply before
  # there are matches, and Vim 9.2.321 loses it.  Behind a <Cmd>, CTRL-N
  # waits for the matches.
  cursor(10, 12)
  g:FeedOmniCompleteKeys("cwb\<C-X>\<C-O>\<Cmd>\<CR>\<C-N>\<C-Y>")
  assert_equal('    myTest.baz = 10;', getline('.'))
  cursor(11, 12)
  g:FeedOmniCompleteKeys("cw\<C-X>\<C-O>\<Cmd>\<CR>\<C-N>\<C-Y>")
  assert_equal('    pTest->baz = 20;', getline('.'))
  :%bw!
enddef

# Test for doing omni completion after an opening parenthesis.
# This used to result in an error message.
def g:Test_OmniComplete_AfterParen()
  :silent! edit XOmniCompleteAfterParen.c
  var lines: list<string> =<< trim END
    #include <stdio.h>
    void Fn(void)
    {
      printf(
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(3)
  redraw!

  cursor(4, 1)
  var save_completeopt = &completeopt
  set completeopt+=noselect,noinsert
  g:FeedOmniCompleteKeys("A\<C-X>\<C-O>\<C-Y>")
  assert_equal('  printf(', getline('.'))
  &completeopt = save_completeopt
  :%bw!
enddef

# Test for inlay hints
def g:Test_InlayHints()
  :silent! edit XinlayHints.c
  var lines: list<string> =<< trim END
    void func1(int a, int b)
    {
    }

    void func2()
    {
      func1(10, 20);
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(0)
  redraw!

  assert_equal([], prop_list(7))

  :LspInlayHints enable
  g:WaitForReplies()
  var p = prop_list(7)
  assert_equal([9, 'LspInlayHintsParam'], [p[0].col, p[0].type])
  assert_equal([13, 'LspInlayHintsParam'], [p[1].col, p[1].type])

  :LspInlayHints disable
  assert_equal([], prop_list(7))

  g:LspOptionsSet({showInlayHints: true})
  g:WaitForReplies()
  p = prop_list(7)
  assert_equal([9, 'LspInlayHintsParam'], [p[0].col, p[0].type])
  assert_equal([13, 'LspInlayHintsParam'], [p[1].col, p[1].type])

  g:LspOptionsSet({showInlayHints: false})
  assert_equal([], prop_list(7))

  :hide enew
  :LspInlayHints enable
  :bprev
  g:WaitForReplies()
  p = prop_list(7)
  assert_equal([9, 'LspInlayHintsParam'], [p[0].col, p[0].type])
  assert_equal([13, 'LspInlayHintsParam'], [p[1].col, p[1].type])

  :hide enew
  :LspInlayHints disable
  :bprev
  assert_equal([], prop_list(7))

  :%bw!
enddef

# Test for reloading a modified buffer with diags
def g:Test_ReloadBufferWithDiags()
  var lines: list<string> =<< trim END
    void ReloadBufferFunc1(void)
    {
      int a:
    }
  END
  writefile(lines, 'Xreloadbuffer.c')
  :silent! edit Xreloadbuffer.c
  g:WaitForServerFileLoad(1)
  var signs = sign_getplaced('%', {group: '*'})[0].signs
  assert_equal(3, signs[0].lnum)
  append(0, ['', ''])
  signs = sign_getplaced('%', {group: '*'})[0].signs
  assert_equal(5, signs[0].lnum)
  :edit!
  # The diagnostics come back with the server's reply to the reload.
  var SignLnums = () => sign_getplaced('%', {group: '*'})[0].signs
    ->mapnew((_, sign) => sign.lnum)
  g:WaitForAssert(() => assert_equal([3], SignLnums()))

  :%bw!
  delete('Xreloadbuffer.c')
enddef

# A buffer renamed with its file by a workspace edit is opened again in the
# language server with its new name, so that the server gets its changes.
def g:Test_ApplyWorkspaceEdit_RenameReopensDocument()
  var from = 'XRenameDocFrom.c'
  var to = 'XRenameDocTo.c'
  var rename = {documentChanges: [{kind: 'rename',
    oldUri: util.LspFileToUri(from), newUri: util.LspFileToUri(to)}]}
  writefile(['int a;'], from)
  try
    exe $'silent! edit {from}'
    g:WaitForServerFileLoad(0)
    textedit.ApplyWorkspaceEdit(rename)
    assert_equal(fnamemodify(to, ':p'), expand('%:p'))
    setline(1, 'int a')
    redraw!
    g:WaitForDiags(1)
    setline(1, 'int a;')
    redraw!
    g:WaitForDiags(0)
  finally
    delete(from)
    delete(to)
    :%bw!
  endtry
enddef

# Test for ":LspDiag" sub commands
def g:Test_LspDiagsSubcmd()
  new XLspDiagsSubCmd.raku

  feedkeys(":LspDiag \<C-A>\<CR>", 'xt')
  assert_equal('LspDiag first current here highlight last next nextWrap prev prevWrap show workspace', @:)
  feedkeys(":LspDiag highlight \<C-A>\<CR>", 'xt')
  assert_equal('LspDiag highlight enable disable toggle', @:)
  assert_equal(['Error: :LspDiag - Unsupported argument "xyz"'],
	       execute('LspDiag xyz')->split("\n"))
  assert_equal(['Error: :LspDiag - Unsupported argument "first xyz"'],
	       execute('LspDiag first xyz')->split("\n"))
  assert_equal(['Error: :LspDiag - Unsupported argument "current xyz"'],
	       execute('LspDiag current xyz')->split("\n"))
  assert_equal(['Error: :LspDiag - Unsupported argument "here xyz"'],
	       execute('LspDiag here xyz')->split("\n"))
  assert_equal(['Error: Argument required for ":LspDiag highlight"'],
	       execute('LspDiag highlight')->split("\n"))
  assert_equal(['Error: :LspDiag highlight - Unsupported argument "xyz"'],
	       execute('LspDiag highlight xyz')->split("\n"))
  assert_equal(['Error: :LspDiag highlight - Unsupported argument "enable xyz"'],
	       execute('LspDiag highlight enable xyz')->split("\n"))
  assert_equal(['Error: :LspDiag - Unsupported argument "last xyz"'],
	       execute('LspDiag last xyz')->split("\n"))
  assert_equal(['Error: :LspDiag - Unsupported argument "next xyz"'],
	       execute('LspDiag next xyz')->split("\n"))
  assert_equal(['Error: :LspDiag - Unsupported argument "prev xyz"'],
	       execute('LspDiag prev xyz')->split("\n"))
  assert_equal(['Error: :LspDiag - Unsupported argument "show xyz"'],
	       execute('LspDiag show xyz')->split("\n"))

  :%bw!
enddef

# Test for the :LspServer command.
def g:Test_LspServer()
  new a.raku
  assert_equal(['Warn: No Lsp servers found for "a.raku"'],
	       execute('LspServer debug on')->split("\n"))
  assert_equal(['Warn: No Lsp servers found for "a.raku"'],
	       execute('LspServer restart')->split("\n"))
  assert_equal(['Warn: No Lsp servers found for "a.raku"'],
	       execute('LspServer show status')->split("\n"))
  assert_equal(['Warn: No Lsp servers found for "a.raku"'],
	       execute('LspServer trace verbose')->split("\n"))
  assert_equal(['Error: LspServer - Unsupported argument "xyz"'],
	       execute('LspServer xyz')->split("\n"))
  assert_equal(['Error: Argument required for ":LspServer debug"'],
	       execute('LspServer debug')->split("\n"))
  assert_equal(['Error: Unsupported argument "xyz"'],
	       execute('LspServer debug xyz')->split("\n"))
  assert_equal(['Error: Unsupported argument "on xyz"'],
	       execute('LspServer debug on xyz')->split("\n"))
  assert_equal(['Error: Argument required for ":LspServer show"'],
	       execute('LspServer show')->split("\n"))
  assert_equal(['Error: Unsupported argument "xyz"'],
	       execute('LspServer show xyz')->split("\n"))
  assert_equal(['Error: Unsupported argument "status xyz"'],
	       execute('LspServer show status xyz')->split("\n"))
  assert_equal(['Error: Argument required for ":LspServer trace"'],
	       execute('LspServer trace')->split("\n"))
  assert_equal(['Error: Unsupported argument "xyz"'],
	       execute('LspServer trace xyz')->split("\n"))
  assert_equal(['Error: Unsupported argument "verbose xyz"'],
	       execute('LspServer trace verbose xyz')->split("\n"))
  :%bw!
enddef

# Test for the diagnostics virtual text text property
def g:Test_DiagVirtualText()
  g:LspOptionsSet({highlightDiagInline: false})
  :silent! edit XdiagVirtualText.c
  var lines: list<string> =<< trim END
    void DiagVirtualTextFunc1()
    {
      int i:
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(1)
  redraw!

  var p = prop_list(1, {end_lnum: line('$')})
  assert_equal(0, p->len())

  g:LspOptionsSet({showDiagWithVirtualText: true})
  p = prop_list(1, {end_lnum: line('$')})
  assert_equal(1, p->len())
  assert_equal([3, 'LspDiagVirtualTextError'], [p[0].lnum, p[0].type])

  g:LspOptionsSet({showDiagWithVirtualText: false})
  p = prop_list(1, {end_lnum: line('$')})
  assert_equal(0, p->len())

  g:LspOptionsSet({highlightDiagInline: true})
  :%bw!
enddef

# Test for enabling and disabling the "showDiagWithSign" option.
def g:Test_DiagSigns()
  :silent! edit Xdiagsigns.c
  var lines: list<string> =<< trim END
    void DiagSignsFunc1(void)
    {
      int a:
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(1)
  redraw!

  var signs = sign_getplaced('%', {group: '*'})[0].signs
  assert_equal([1, 3], [signs->len(), signs[0].lnum])

  g:LspOptionsSet({showDiagWithSign: false})
  signs = sign_getplaced('%', {group: '*'})[0].signs
  assert_equal([], signs)
  g:LspOptionsSet({showDiagWithSign: true})
  signs = sign_getplaced('%', {group: '*'})[0].signs
  assert_equal([1, 3], [signs->len(), signs[0].lnum])

  # Test for enabling/disabling "autoHighlightDiags"
  g:LspOptionsSet({autoHighlightDiags: false})
  signs = sign_getplaced('%', {group: '*'})[0].signs
  assert_equal([], signs)
  g:LspOptionsSet({autoHighlightDiags: true})
  signs = sign_getplaced('%', {group: '*'})[0].signs
  assert_equal([1, 3], [signs->len(), signs[0].lnum])

  :%bw!
enddef

def g:Test_DocumentSymbol()
  :silent! edit Xdocsymbol.c
  var lines: list<string> =<< trim END
    void DocSymFunc1(void)
    {
    }
  END
  setline(1, lines)
  g:WaitForServerFileLoad(0)
  redraw!

  v:errmsg = ''
  :LspDocumentSymbol
  g:WaitForReplies()
  feedkeys("x\<CR>", 'xt')
  popup_clear()
  assert_equal('', v:errmsg)

  :%bw!
enddef

# Test for :LspDocumentLink and :LspDocumentLinkOpen
def g:Test_LspDocumentLink()
  writefile(['int xdoclink_one;', 'int xdoclink_two;'], 'Xdoclink.h')
  writefile(['#include "Xdoclink.h"', 'int xdoclink_three;'], 'Xdoclink.c')
  :silent! edit Xdoclink.c
  g:WaitForServerFileLoad(0)
  setlocal nomodified
  var bnr: number = bufnr()

  # Links are shown in a location list by default
  :LspDocumentLink
  g:WaitForReplies()
  assert_equal('quickfix', getwinvar(winnr('$'), '&buftype'))
  assert_equal('Document Links', getloclist(0, {title: 0}).title)
  var loclist: list<dict<any>> = getloclist(0)
  assert_equal(1, loclist->len())
  assert_equal([bnr, 1, 10, 1, 22, 'Xdoclink.h'],
	       [loclist[0].bufnr, loclist[0].lnum, loclist[0].col,
		loclist[0].end_lnum, loclist[0].end_col, loclist[0].text])
  :lclose

  g:LspOptionsSet({useQuickfixForLocations: true})
  :LspDocumentLink
  g:WaitForReplies()
  assert_equal('quickfix', getwinvar(winnr('$'), '&buftype'))
  var qfl: list<dict<any>> = getqflist()
  assert_equal(1, qfl->len())
  assert_equal([bnr, 1, 10], [qfl[0].bufnr, qfl[0].lnum, qfl[0].col])
  :cclose
  g:LspOptionsSet({useQuickfixForLocations: false})

  g:LspOptionsSet({keepFocusInReferences: false})
  :LspDocumentLink
  g:WaitForReplies()
  assert_equal('', &buftype)
  :lclose
  g:LspOptionsSet({keepFocusInReferences: true})

  # No link on the cursor line
  cursor(2, 1)
  assert_equal('Warn: No document link found at the cursor position',
	       execute(['LspDocumentLinkOpen', 'g:WaitForReplies()'])
		 ->split("\n")[0])
  assert_equal(bnr, bufnr())

  # Open the link under the cursor and go back with the tag stack
  cursor(1, 15)
  var tagStackLen: number = gettagstack().length
  :LspDocumentLinkOpen
  g:WaitForReplies()
  assert_equal('Xdoclink.h', expand('%:t'))
  assert_equal([1, 1], [line('.'), col('.')])
  assert_equal(tagStackLen + 1, gettagstack().length)
  exe "normal! \<C-T>"
  assert_equal(bnr, bufnr())
  assert_equal([1, 15], [line('.'), col('.')])

  # With the cursor elsewhere on the line, open the link on the line
  cursor(1, 1)
  :vert LspDocumentLinkOpen
  g:WaitForReplies()
  assert_equal(2, winnr('$'))
  assert_equal('row', winlayout()[0])
  assert_equal('Xdoclink.h', expand('%:t'))
  :only

  :%bw!
  delete('Xdoclink.c')
  delete('Xdoclink.h')

  # file without an LSP server
  edit a.raku
  assert_equal('Error: Language server for "raku" file type supporting "documentLink" feature is not found',
	       execute('LspDocumentLink')->split("\n")[0])
  assert_equal('Error: Language server for "raku" file type supporting "documentLink" feature is not found',
	       execute('LspDocumentLinkOpen')->split("\n")[0])

  :%bw!
enddef

# Test that a synchronous request gets its reply when the reply arrives while
# the channel callback handles other messages from the server.  A lost reply
# leaves the request waiting until it times out, and it then returns nothing.
# The request gets a timeout much longer than a slow server needs, so that
# only a lost reply makes it time out.
def g:Test_RpcReplyDuringNotifications()
  :silent! edit XRpcReplyDuringNotifications.c
  setline(1, ['int f1(int a) {', '  return a;', '}'])
  g:WaitForServerFileLoad(0)
  var lspserver = buf.CurbufGetServerChecked()
  var params = {textDocument: {uri: util.LspBufnrToUri(bufnr())}}

  g:LSPTest_fileStatusDelay = 50
  g:LSPTest_slowFileStatusCount = 0
  try
    for i in range(5)
      # The change makes clangd send file status notifications.
      setline(2, $'  return a + {i};')
      listener_flush()
      var reply = lspserver.rpc('textDocument/documentSymbol', params,
				{timeout: 30000})
      if assert_equal('f1', reply->get('result', [{}])[0]->get('name', '')) != 0
	break
      endif
    endfor
    # The notifications were handled while the requests waited for a reply
    assert_true(g:LSPTest_slowFileStatusCount > 0)
  finally
    g:LSPTest_fileStatusDelay = 0
    :%bw!
  endtry
enddef

# Test for LspAttached autocmd
def g:Test_LspAttached_Autocmd()
  g:save_lspctx = {}
  augroup TestLspAttached
    autocmd User LspAttached g:save_lspctx = g:LspAttachedContext
  augroup END

  :silent! edit XlspAttached.c
  g:WaitForServerFileLoad(0)

  assert_equal('XlspAttached.c', g:save_lspctx.file->fnamemodify(':t'))

  :unlet! g:save_lspctx
  :%bw!
  augroup TestLspAttached
    au!
  augroup END
enddef

# Test for LspDetached autocmd
def g:Test_LspDetached_Autocmd()
  g:save_lspctx = {}
  augroup TestLspDetached
    autocmd User LspDetached g:save_lspctx = g:LspDetachedContext
  augroup END

  :silent! edit XlspDetached.c
  g:WaitForServerFileLoad(0)
  :bw!

  assert_equal('XlspDetached.c', g:save_lspctx.file->fnamemodify(':t'))

  :unlet! g:save_lspctx
  :%bw!
  augroup TestLspDetached
    au!
  augroup END
enddef

# Test that unloading a buffer (":bdelete", ":edit!") detaches it from the
# language server and loading it again attaches it afresh, so that the server
# keeps receiving the changes made in the buffer.  Hiding a buffer must keep it
# attached.
def g:Test_BufUnloadReattach()
  var fname = 'XbufUnloadReattach.c'
  var lines: list<string> =<< trim END
    int main(void)
    {
      return 0;
    }
  END
  writefile(lines, fname)
  g:attachCount = 0
  g:detachCount = 0
  augroup TestBufUnloadReattach
    autocmd!
    autocmd User LspAttached g:attachCount += 1
    autocmd User LspDetached g:detachCount += 1
  augroup END

  try
    exe $'silent! edit {fname}'
    var bnr = bufnr()
    g:WaitForServerFileLoad(0)
    assert_equal(1, g:attachCount)

    :setlocal bufhidden=hide
    :enew
    assert_true(bufloaded(bnr))
    assert_equal(1, buf.BufLspServersGet(bnr)->len())
    assert_equal(0, g:detachCount)

    exe $'bdelete! {bnr}'
    assert_equal(0, buf.BufLspServersGet(bnr)->len())
    assert_equal(1, g:detachCount)

    exe $'silent! edit {fname}'
    assert_equal(bnr, bufnr())
    assert_equal(2, g:attachCount)
    setline(3, '  return undeclared;')
    :redraw!
    g:WaitForDiags(1)
    setline(3, '  return 0;')
    :redraw!
    g:WaitForDiags(0)
    assert_equal(1, getbufvar(bnr, 'LspListenerIds', [])->len())

    :edit!
    assert_equal(2, g:detachCount)
    assert_equal(3, g:attachCount)
    setline(3, '  return undeclared;')
    :redraw!
    g:WaitForDiags(1)
    assert_equal(1, getbufvar(bnr, 'LspListenerIds', [])->len())
  finally
    :%bw!
    delete(fname)
    augroup TestBufUnloadReattach
      autocmd!
    augroup END
    unlet! g:attachCount g:detachCount
  endtry
enddef

# Test that unloading a buffer attached while it was not the current buffer
# drops its deferred LspAttached autocmd, so that the autocmd fires only once
# when the buffer is loaded again.
def g:Test_BufUnloadDropsDeferredLspAttached()
  var fname = 'XbufUnloadDeferredAttach.c'
  writefile(['int main(void) { return 0; }'], fname)
  exe $'silent! edit {fname}'
  var bnr = bufnr()
  g:WaitForServerFileLoad(0)
  :setlocal bufhidden=hide
  :enew

  g:attachCount = 0
  augroup TestBufUnloadDeferredAttach
    autocmd!
    autocmd User LspAttached g:attachCount += 1
  augroup END

  try
    # Re-enabling LSP attaches the hidden buffer; LspAttached is deferred
    # until the buffer is entered.
    g:LspDisable()
    g:LspEnable()
    assert_equal(1, buf.BufLspServersGet(bnr)->len())
    assert_equal(0, g:attachCount)

    exe $'bdelete! {bnr}'
    exe $'silent! edit {fname}'
    assert_equal(bnr, bufnr())
    assert_equal(1, g:attachCount)
  finally
    :%bw!
    delete(fname)
    augroup TestBufUnloadDeferredAttach
      autocmd!
    augroup END
    unlet! g:attachCount
  endtry
enddef

# TODO:
# 1. Add a test for autocompletion with a single match while ignoring case.
#    After the full matched name is typed, the completion popup should still
#    be displayed. e.g.
#
#      int MyVar = 1;
#      int abc = myvar<C-N><C-Y>
# 2. Add a test for jumping to a non-existing symbol definition, declaration.

# Start the C language server.  Returns true on success and false on failure.
def g:StartLangServer(): bool
  return g:StartLangServerWithFile('Xtest.c')
enddef

# vim: tabstop=8 shiftwidth=2 softtabstop=2 noexpandtab

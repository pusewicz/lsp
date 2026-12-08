vim9script

# LSP completion related functions

import './util.vim'
import './buffer.vim' as buf
import './options.vim' as opt
import './protocol.vim'
import './offset.vim'
import './textedit.vim'
import './snippet.vim'
import './codeaction.vim'

# per-filetype omni-completion enabled/disabled table
var ftypeOmniCtrlMap: dict<bool> = {}

var defaultKinds: dict<string> = {
  'Text':           't',
  'Method':         'm',
  'Function':       'f',
  'Constructor':    'C',
  'Field':          'F',
  'Variable':       'v',
  'Class':          'c',
  'Interface':      'i',
  'Module':         'M',
  'Property':       'p',
  'Unit':           'u',
  'Value':          'V',
  'Enum':           'e',
  'Keyword':        'k',
  'Snippet':        'S',
  'Color':          'C',
  'File':           'f',
  'Reference':      'r',
  'Folder':         'F',
  'EnumMember':     'E',
  'Constant':       'd',
  'Struct':         's',
  'Event':          'E',
  'Operator':       'o',
  'TypeParameter':  'T',
  'Buffer':         'B',
}

# Returns true if omni-completion is enabled for filetype "ftype".
# Otherwise, returns false.
def LspOmniComplEnabled(ftype: string): bool
  return ftypeOmniCtrlMap->get(ftype, false)
enddef

# Enables or disables omni-completion for filetype "fype"
export def OmniComplSet(ftype: string, enabled: bool)
  ftypeOmniCtrlMap->extend({[ftype]: enabled})
enddef

# Names of the LSP CompletionItemKind values, indexed by kind.  "Buffer" (26)
# is not an LSP kind; it marks the words added by buffer completion.
const kindNames: list<string> = [
  '',
  'Text',
  'Method',
  'Function',
  'Constructor',
  'Field',
  'Variable',
  'Class',
  'Interface',
  'Module',
  'Property',
  'Unit',
  'Value',
  'Enum',
  'Keyword',
  'Snippet',
  'Color',
  'File',
  'Reference',
  'Folder',
  'EnumMember',
  'Constant',
  'Struct',
  'Event',
  'Operator',
  'TypeParameter',
  'Buffer'
]

# Default links of the "LspCompletionKind{Name}" highlight groups.  "Text" and
# "Buffer" have none, so that their kind uses the plain PmenuKind highlight.
const kindHighlightLinks: dict<string> = {
  Method:         'Function',
  Function:       'Function',
  Constructor:    'Function',
  Field:          'Identifier',
  Variable:       'Identifier',
  Property:       'Identifier',
  Reference:      'Identifier',
  Class:          'Type',
  Interface:      'Type',
  Struct:         'Type',
  Enum:           'Type',
  TypeParameter:  'Type',
  Module:         'Include',
  Unit:           'Number',
  Value:          'Constant',
  Constant:       'Constant',
  EnumMember:     'Constant',
  Keyword:        'Keyword',
  Operator:       'Operator',
  Snippet:        'Special',
  Color:          'Special',
  Event:          'Special',
  File:           'Directory',
  Folder:         'Directory',
}

# Define the default highlight groups for the completion item kinds.
export def InitOnce()
  hlset(kindHighlightLinks->items()->mapnew((_, kv) => ({
    name: $'LspCompletionKind{kv[0]}',
    default: true,
    linksto: kv[1],
  })))
enddef

# Return the name of the LSP CompletionItemKind "kind" (e.g. "Function"), or
# an empty string for an unknown kind.
def CompletionItemKindName(kind: number): string
  if kind < 1 || kind >= kindNames->len()
    return ''
  endif
  return kindNames[kind]
enddef

# Map LSP complete item kind to a character
export def LspCompleteItemKindChar(kind: number): string
  var kindName = CompletionItemKindName(kind)
  if kindName->empty()
    return ''
  endif

  var lspOpts = opt.lspOptions
  if lspOpts.customCompletionKinds &&
      lspOpts.completionKinds->has_key(kindName)
    return lspOpts.completionKinds[kindName]
  endif

  return defaultKinds[kindName]
enddef

# Remove all the snippet placeholders from "str" and return the value.
# Based on a similar function in the vim-lsp plugin.
def MakeValidWord(str_arg: string): string
  var str = str_arg->substitute('\$[0-9]\+\|\${\%(\\.\|[^}]\)\+}', '', 'g')
  str = str->substitute('\\\(.\)', '\1', 'g')
  var valid = str->matchstr('^[^"'' (<{\[\t\r\n]\+')
  if valid->empty()
    return str
  endif
  if valid =~ ':$'
    return valid[: -2]
  endif
  return valid
enddef

# Apply InsertTextMode.adjustIndentation (2) for plain-text completion text.
def AdjustCompletionTextIndent(text: string): string
  if text->stridx("\n") < 0
    return text
  endif

  var lines = text->split("\n", true)
  var lastIdx = lines->len() - 1
  if lastIdx <= 0
    return text
  endif

  var baseIndent = getline('.')->matchstr('^\s*')
  var commonIndentLen = -1

  # Compute common indentation for all non-empty lines after the first line.
  for idx in range(1, lastIdx)
    var lineText = lines[idx]
    if lineText->empty()
      continue
    endif

    var indentLen = lineText->matchstr('^\s*')->len()
    if commonIndentLen < 0 || indentLen < commonIndentLen
      commonIndentLen = indentLen
    endif
  endfor

  if commonIndentLen < 0
    commonIndentLen = 0
  endif

  for idx in range(1, lastIdx)
    var lineText = lines[idx]
    if lineText->empty()
      continue
    endif
    lines[idx] = baseIndent .. lineText[commonIndentLen : ]
  endfor

  return lines->join("\n")
enddef

# Return the text shown for completion item "item" in the label column of the
# completion menu: the label followed by the first line of
# labelDetails.detail.
def CompletionItemLabel(item: dict<any>): string
  var label: string = item->get('label', '')
  var labelDetails = item->get('labelDetails', {})
  if labelDetails->type() != v:t_dict
    return label
  endif

  var detailText = labelDetails->get('detail', v:none)
  if detailText->type() == v:t_string
    label ..= detailText->split("\n")->get(0, '')
  endif
  return label
enddef

# Return true when the completion menu cuts "label" to fit the
# "completionLabelMaxWidth" option.
def CompletionLabelIsCut(label: string): bool
  var maxWidth: number = opt.lspOptions.completionLabelMaxWidth
  return maxWidth > 0 && label->strdisplaywidth() > maxWidth
enddef

# Return "label", which is wider than the "completionLabelMaxWidth" option,
# cut to that many screen cells with an ellipsis marking the cut.
def CutCompletionLabel(label: string): string
  var maxWidth: number = opt.lspOptions.completionLabelMaxWidth
  var ellipsis = &encoding == 'utf-8' ? '…' : '...'
  if ellipsis->strdisplaywidth() >= maxWidth
    ellipsis = ''
  endif

  var room = maxWidth - ellipsis->strdisplaywidth()
  var width = 0
  var nchars = 0
  for ch in label
    width += ch->strdisplaywidth()
    if width > room
      break
    endif
    nchars += 1
  endfor
  return label->strcharpart(0, nchars) .. ellipsis
enddef

# Put "lines" in front of the info text of completion menu item "d".  Each
# line is indented, so that markdown documentation shows it as code, and is
# followed by a horizontal rule.
def PrependCompletionInfo(d: dict<any>, lines: list<string>)
  var sections = lines->mapnew((_, line) => $'    {line}')
  if !d->get('info', '')->empty()
    sections->add(d.info)
  endif
  d.info = sections->join("\n- - -\n")
enddef

# Cut the label of completion menu item "d" to the "completionLabelMaxWidth"
# option.  The info popup then shows the full label: added here, or by
# ShowCompletionDocumentation() when the documentation is resolved lazily.
def CutCompletionMenuLabel(d: dict<any>, lazyDoc: bool)
  if !CompletionLabelIsCut(d.abbr)
    return
  endif

  if !lazyDoc
    PrependCompletionInfo(d, [d.abbr])
  endif
  d.abbr = CutCompletionLabel(d.abbr)
enddef

# Apply CompletionItem.labelDetails.description to the menu column.
def ApplyCompletionItemLabelDescription(item: dict<any>, d: dict<any>)
  var labelDetails = item->get('labelDetails', {})
  if labelDetails->type() != v:t_dict || labelDetails->empty()
    return
  endif

  var descText = labelDetails->get('description', v:none)
  if descText->type() != v:t_string
    return
  endif

  var descLine = descText->split("\n")->get(0, '')
  if descLine->empty()
    return
  endif

  var existingMenu = d->get('menu', v:none)
  if existingMenu->type() == v:t_string && !existingMenu->empty()
    d.menu = $'{descLine} | {existingMenu}'
  else
    d.menu = descLine
  endif
enddef

# Apply CompletionList.itemDefaults to a completion item.
def ApplyCompletionItemDefaults(cItem: dict<any>, itemDefaults: dict<any>): dict<any>
  if itemDefaults->empty()
    return cItem
  endif

  var item = cItem->copy()
  for [key, val] in itemDefaults->items()
    if key == 'editRange'
      # Skip if item already has textEdit or editRange is invalid
      if item->has_key('textEdit') || val->type() != v:t_dict
        continue
      endif

      # Extract insertion text from item (prefer insertText, fallback to
      # label)
      var newText = item->get('insertText', item->get('label', ''))
      if newText->type() != v:t_string
        continue
      endif

      # Materialize textEdit from editRange (supports Range or
      # InsertReplaceEdit)
      if val->has_key('start') && val->has_key('end')
        item.textEdit = {newText: newText, range: val}
      elseif val->has_key('insert') && val->has_key('replace')
        item.textEdit = {
          newText: newText,
          insert: val.insert,
          replace: val.replace,
        }
      endif
      continue
    endif

    # Apply default field if item doesn't already define it
    if !item->has_key(key)
      item[key] = val
    endif
  endfor

  return item
enddef

# Apply the itemDefaults of the CompletionList "cItems" to its completion items
# "items", in place.
def ApplyCompletionListItemDefaults(cItems: dict<any>, items: list<dict<any>>)
  var itemDefaults = cItems->get('itemDefaults', v:none)

  # Skip if itemDefaults is invalid or empty
  if itemDefaults->type() != v:t_dict || itemDefaults->empty()
    return
  endif

  # A loop and not map(), which would pass each item to a lambda too: Vim
  # checks the type of every value of a dict passed to a function.
  for i in range(items->len())
    items[i] = ApplyCompletionItemDefaults(items[i], itemDefaults)
  endfor
enddef

# For the InsertReplaceEdit of the completion item "cItem" from "lspserver",
# return the number of characters after the cursor that only its replace
# range covers, to delete after accepting the item.  The insert range ends at
# the cursor, and as the text before the cursor was completed since the
# request, only the text after it still matches the positions of the edit.
def GetInsertReplaceTailDeleteChars(lspserver: dict<any>,
				    cItem: dict<any>): number
  if !cItem->has_key('textEdit') || cItem.textEdit->type() != v:t_dict
    return 0
  endif

  var textEdit = cItem.textEdit
  var insert = textEdit->get('insert', {})
  var replace = textEdit->get('replace', {})

  # Validate structure of insert and replace edit objects
  if insert->type() != v:t_dict || replace->type() != v:t_dict
    return 0
  endif

  var insertEnd = insert->get('end', {})
  var replaceEnd = replace->get('end', {})

  if insertEnd->type() != v:t_dict || replaceEnd->type() != v:t_dict
    return 0
  endif

  # Validate that both edits are on the same line as the cursor
  var curLine = line('.') - 1
  if insertEnd->get('line', -1) != curLine || replaceEnd->get('line', -1) != curLine
    return 0
  endif

  var tailLen = replaceEnd.character - insertEnd.character
  if tailLen <= 0
    return 0
  endif
  return offset.DecodeCharacter(lspserver,
				getline('.')->strpart(col('.') - 1), tailLen)
enddef

# Return the number of bytes after the cursor to delete for the first
# "tailDeleteChars" characters after it, counting composing characters
# separately, that an InsertReplaceEdit completion replaces.
def InsertReplaceTailDeleteLen(tailDeleteChars: number): number
  if tailDeleteChars <= 0
    return 0
  endif

  var tail = getline('.')->strpart(col('.') - 1)
  var tailLen = tail->byteidxcomp(tailDeleteChars)
  if tailLen < 0
    tailLen = tail->len()
  endif

  # Only delete identifier tail chars. Do not remove punctuation or
  # following text (for example: ': 0,').
  return min([tailLen, max([0, tail->matchend('^\k\+')])])
enddef

# Delete the first "tailDeleteChars" characters after the cursor, counting
# composing characters separately, that an InsertReplaceEdit completion
# replaces.
def ApplyInsertReplaceTailDelete(tailDeleteChars: number)
  var deleteLen = InsertReplaceTailDeleteLen(tailDeleteChars)
  if deleteLen <= 0
    return
  endif

  textedit.ReplaceText(line('.'), col('.'), line('.'), col('.') + deleteLen,
		       '')
enddef

# Apply the text edit of the completion item "cItem" from "lspserver" after
# Vim inserted "word" for it before the cursor, when the edit also replaces
# text before "word" that its new text doesn't start with (e.g. "?.state"
# replacing the "." in "foo.").  Vim can only insert such an item's text after
# that text, see GetCompletionWordAndFilterText().
def ApplyCompletionTextEdit(lspserver: dict<any>, cItem: dict<any>,
			    word: string)
  var textEdit = cItem->get('textEdit', v:none)
  if textEdit->type() != v:t_dict
      || textEdit->get('newText', v:none)->type() != v:t_string
    return
  endif

  var ltext = getline('.')
  var curByte = col('.') - 1
  var wordStart = curByte - word->len()
  if word->empty() || wordStart < 0
      || ltext->strpart(wordStart, word->len()) !=# word
    return
  endif

  var rangeStart = TextEditStartByteIdx(textEdit,
					CursorLineByteIdxFunc(lspserver, ltext))
  if rangeStart < 0 || rangeStart >= wordStart
    return
  endif

  var newText: string = textEdit.newText
  if newText->stridx(ltext->strpart(rangeStart, wordStart - rangeStart)) == 0
    return
  endif
  if cItem->get('insertTextFormat', 1) == 2
    newText = MakeValidWord(newText)
  endif
  if newText->stridx("\n") >= 0
    return
  endif

  textedit.ReplaceText(line('.'), rangeStart + 1, line('.'), curByte + 1,
		       newText)
  cursor(0, rangeStart + newText->len() + 1)
enddef

# Return true when accepting the completion item "cItem" expands its snippet
# with the built-in snippet support.  With vsnipSupport, vim-vsnip-integ
# expands it, and with completionTextEdit off another plugin does.
def ExpandsSnippet(cItem: dict<any>): bool
  return cItem->get('insertTextFormat', 1) == 2
    && opt.lspOptions.completionTextEdit && !opt.lspOptions.vsnipSupport
enddef

# Return the snippet of the completion item "cItem": its text edit's new text,
# its insert text or its label.
def CompletionSnippet(cItem: dict<any>): string
  var textEdit = cItem->get('textEdit', v:none)
  if textEdit->type() == v:t_dict
      && textEdit->get('newText', v:none)->type() == v:t_string
    return textEdit.newText
  endif
  var insertText = cItem->get('insertText', v:none)
  return insertText->type() == v:t_string ? insertText : cItem->get('label', '')
enddef

# Expand the snippet of the completion item "cItem" from "lspserver" in place
# of "word", which Vim inserted for it before the cursor, and of the text
# that its text edit replaces before it and after the cursor.  Returns false
# when "word" is not before the cursor and nothing is expanded.
def ExpandCompletionSnippet(lspserver: dict<any>, cItem: dict<any>,
			    word: string): bool
  var ltext = getline('.')
  var curByte = col('.') - 1
  var wordStart = curByte - word->len()
  if wordStart < 0 || ltext->strpart(wordStart, word->len()) !=# word
    return false
  endif

  # The text before "word" is as it was for the completion request, and so is
  # the start of "word" up to the start of the text edit when it starts in
  # "word", see GetCompletionWordAndFilterText().
  var start = wordStart
  var textEdit = cItem->get('textEdit', v:none)
  if textEdit->type() == v:t_dict
    var rangeStart = TextEditStartByteIdx(textEdit,
					  CursorLineByteIdxFunc(lspserver, ltext))
    if rangeStart >= 0 && rangeStart <= curByte
      start = rangeStart
    endif
  endif
  var tailLen = InsertReplaceTailDeleteLen(
    GetInsertReplaceTailDeleteChars(lspserver, cItem))

  snippet.Expand(CompletionSnippet(cItem), line('.'), start + 1,
		 curByte + 1 + tailLen, cItem->get('insertTextMode', 2) == 2,
		 lspserver->get('workspaceFolders', [])->get(0, ''))
  return true
enddef

# add completion from current buf
def CompletionFromBuffer(items: list<dict<any>>)
  var words = {}
  var start = reltime()
  var timeout = opt.lspOptions.bufferCompletionTimeout
  var linenr = 1
  for line in getline(1, '$')
    for word in line->split('\W\+')
      if !words->has_key(word) && word->len() > 1
	words[word] = 1
	items->add({
	  label: word,
	  data: {
	    entryNames: [word],
	  },
	  kind: 26,
	  documentation: "",
	})
      endif
    endfor
    # Check every 200 lines if timeout is exceeded
    if timeout > 0 && linenr % 200 == 0 &&
	start->reltime()->reltimefloat() * 1000 > timeout
      break
    endif
    linenr += 1
  endfor
enddef

# Honor CompletionItem.preselect by promoting the first matching item to the
# front while preserving relative order for the rest.
def PromotePreselectedCompletionItem(completeItems: list<dict<any>>)
  if completeItems->len() <= 1
    return
  endif

  var preselIdx = -1
  for idx in range(completeItems->len())
    var citem = completeItems[idx]
    if !citem->has_key('user_data')
      continue
    endif

    var userData = citem.user_data
    if userData->type() == v:t_dict && userData->get('preselect', false)
      preselIdx = idx
      break
    endif
  endfor

  if preselIdx > 0
    completeItems->insert(completeItems->remove(preselIdx), 0)
  endif
enddef

# Return a function that returns the byte index in "ltext", the cursor line or
# the start of it, of a character offset on the cursor line in the position
# encoding of "lspserver", or -1 when it is not within "ltext".  It decodes
# each offset once, and the functions that build the completion menu items
# take it instead of "lspserver": Vim checks the type of every value of a dict
# passed to a function, and the server dict has many.
def CursorLineByteIdxFunc(lspserver: dict<any>,
			  ltext: string): func(number): number
  var byteIdx: dict<number> = {}
  return (character: number): number => {
    if !byteIdx->has_key(character)
      var pos: dict<number> = {line: line('.') - 1, character: character}
      offset.DecodePosition(lspserver, bufnr(), pos)
      byteIdx[character] = ltext->byteidxcomp(pos.character)
    endif
    return byteIdx[character]
  }
enddef

# Return the byte index where the range of the completion item text edit
# "textEdit" (the insert range of an InsertReplaceEdit) starts, in the text
# that "ByteIdx", a function returned by CursorLineByteIdxFunc(), is for.
# Returns -1 when it doesn't start on the cursor line within that text.
def TextEditStartByteIdx(textEdit: dict<any>,
			 ByteIdx: func(number): number): number
  var range = textEdit->get('range', textEdit->get('insert', v:none))
  var start = range->type() == v:t_dict ? range->get('start', v:none) : v:none
  if start->type() != v:t_dict || start->get('line', -1) != line('.') - 1
      || start->get('character', v:none)->type() != v:t_number
    return -1
  endif

  return ByteIdx(start.character)
enddef

# Make "text", which is relative to the start of a completion edit range that
# begins "gap" before the keyword being completed, relative to the keyword:
# drop "gap" and then any non-keyword characters from its start.  E.g.
# ".state" and "?.state" both become "state" for the gap ".".
def KeywordRelativeText(text: string, gap: string): string
  var relText = text->stridx(gap) == 0 ? text->strpart(gap->len()) : text
  return relText->matchstr('\k\_.*')
enddef

# Return the word to complete "item" with and the text to match the keyword
# before the cursor against.  "starttext" is the text before the cursor and
# "kwStart" the byte index of the keyword in it, where the word is inserted.
# "StartByteIdx" is the CursorLineByteIdxFunc() for "starttext".
# The word for an item whose text edit replaces text before the keyword (e.g.
# "?.state" replacing the "." in "foo.") can only complete the keyword;
# LspCompleteDone() then applies the text edit.
def GetCompletionWordAndFilterText(item: dict<any>, starttext: string,
				   kwStart: number,
				   StartByteIdx: func(number): number): list<any>
  var word = item->get('insertText', item->get('label', ''))
  var filterText = item->get('filterText', v:none)
  var textEdit = item->get('textEdit', v:none)
  if textEdit->type() != v:t_dict
      || textEdit->get('newText', v:none)->type() != v:t_string
    return [word, filterText->type() == v:t_string ? filterText : word]
  endif

  var newText: string = textEdit.newText
  var editFilterText: string =
    filterText->type() == v:t_string ? filterText : newText

  var rangeStart = TextEditStartByteIdx(textEdit, StartByteIdx)
  if rangeStart < 0
    return [newText, editFilterText]
  endif

  if rangeStart >= kwStart
    var head = starttext->strpart(kwStart, rangeStart - kwStart)
    return [head .. newText, head .. editFilterText]
  endif

  var gap = starttext->strpart(rangeStart, kwStart - rangeStart)
  var relFilterText = KeywordRelativeText(editFilterText, gap)
  if newText->stridx(gap) == 0
    word = newText->strpart(gap->len())
  elseif !relFilterText->empty()
    word = relFilterText
  else
    word = newText
  endif

  return [word, relFilterText->empty() ? word : relFilterText]
enddef

# Return true when "filterText" passes prefix filtering for the configured
# matcher.
def CompletionItemPrefixMatched(filterText: string, prefix: string,
				matcher: number): bool
  if prefix->empty()
    return true
  endif

  if matcher == opt.COMPLETIONMATCHER_ICASE
    return filterText->tolower()->stridx(prefix) == 0
  elseif matcher == opt.COMPLETIONMATCHER_FUZZY
    return !matchfuzzy([filterText], prefix)->empty()
  endif

  return filterText->stridx(prefix) == 0
enddef

# Build the completion menu item for the completion item "item".  Returns {}
# when the item should be skipped.  "starttext", "kwStart" and "StartByteIdx"
# are as for GetCompletionWordAndFilterText().  An item is skipped when its
# filter text doesn't match "filterPrefix" with "matcher".  "lazyDoc" is true when the documentation is resolved when the
# item is selected, and "condensed" is the "condensedCompletionMenu" option.
def BuildCompletionMenuItem(item: dict<any>, starttext: string,
			    kwStart: number,
			    StartByteIdx: func(number): number,
			    filterPrefix: string, matcher: number,
			    lazyDoc: bool, condensed: bool): dict<any>
  var d: dict<any> = {}

  var [word, filterText] =
    GetCompletionWordAndFilterText(item, starttext, kwStart, StartByteIdx)
  d.word = word

  var insertTextFormat = item->get('insertTextFormat', protocol.InsertTextFormatPlainText)
  # Without insertTextMode, the item gets the client's default, which is
  # adjustIndentation as for snippets (see "insertTextMode" in GetClientCaps()).
  var insertTextMode = item->get('insertTextMode',
				 protocol.InsertTextModeAdjustIndentation)

  if insertTextMode == protocol.InsertTextModeAdjustIndentation
	&& insertTextFormat != protocol.InsertTextFormatSnippet
    d.word = AdjustCompletionTextIndent(d.word)
  endif

  if insertTextFormat == protocol.InsertTextFormatSnippet
    # A snippet: Vim inserts its leading word, accepting the item expands it.
    d.word = MakeValidWord(d.word)
    # Without a filter text, filter on the word Vim inserts, not on the raw
    # snippet text with its placeholders.
    if item->get('filterText', v:none)->type() != v:t_string
      filterText = MakeValidWord(filterText)
    endif
  endif

  if !CompletionItemPrefixMatched(filterText, filterPrefix, matcher)
    return {}
  endif

  d.abbr = CompletionItemLabel(item)
  d.dup = 1

  if matcher == opt.COMPLETIONMATCHER_ICASE
    d.icase = 1
  endif

  if item->has_key('kind') && item.kind != null
    # namespace CompletionItemKind
    # map LSP kind to complete-item-kind
    d.kind = LspCompleteItemKindChar(item.kind)
    var kindName = CompletionItemKindName(item.kind)
    if !kindName->empty()
      d.kind_hlgroup = $'LspCompletionKind{kindName}'
    endif
  endif

  if item->has_key('detail') && !item.detail->empty()
    # Solve a issue where if a server send a detail field with a "\n", on
    # the menu will be everything joined with a "^@" separating it.
    d.menu = item.detail->split("\n")->get(0, '')
  endif

  if lazyDoc
    d.info = 'Resolving completion...'
  elseif item->has_key('documentation')
    var itemDoc = item.documentation
    if itemDoc->type() == v:t_string && !itemDoc->empty()
      d.info = itemDoc
    elseif itemDoc->type() == v:t_dict
        && itemDoc.value->type() == v:t_string
      d.info = itemDoc.value
    endif
  endif

  ApplyCompletionItemLabelDescription(item, d)

  # Score is used for sorting.
  d.score = item->get('sortText')
  if d.score->empty()
    d.score = item->get('label', '')
  endif

  d.user_data = item

  # Condense completion menu items to single words (plus kind)
  # Move all additional details to the info popup
  # Caveat: LazyDoc will override moved details!
  if condensed
    var moved: list<string> = []
    if len(d.abbr) > len(d.word)
      moved->add(d.abbr)
      d.abbr = d.word
    endif
    if d->has_key('menu') && !empty(d.menu)
      moved->add(d.menu)
      d.menu = ''
    endif
    if !lazyDoc && !moved->empty()
      PrependCompletionInfo(d, moved)
    endif
  endif

  return d
enddef

# Return the list of completion items of the completion reply "cItems", with
# the CompletionList.itemDefaults applied, and update the server
# incomplete-list state.  The List in the reply gets its type here, once, so
# that Vim no longer checks the type of every value of every item each time
# the List or the reply is passed to a function.
def GetCompletionSourceItems(lspserver: dict<any>, cItems: any): list<dict<any>>
  lspserver.completeItemsIsIncomplete = false
  lspserver.completionResolved = []

  var items: list<dict<any>> = []
  if cItems->type() == v:t_list
    items = cItems
  elseif cItems->type() == v:t_dict && cItems->get('items')->type() == v:t_list
    items = cItems.items
    ApplyCompletionListItemDefaults(cItems, items)
    if opt.lspOptions.ignoreCompleteItemsIsIncomplete->index(lspserver.name) < 0
      lspserver.completeItemsIsIncomplete = cItems->get('isIncomplete', false)
    endif
  endif

  return items
enddef

# Return the completion menu items "completeItems" sorted by their score,
# ignoring case, with the items of the same score kept in order.
def SortCompletionItems(completeItems: list<dict<any>>): list<dict<any>>
  # Sort strings natively, as a compare function costs far more per comparison
  # than the rest of the reply costs per item.  A key is the score, a "\x01"
  # that sorts before any other character, and the zero-padded index of the
  # item, which orders the items of the same score and gives the item back.
  var keys: list<string> = []
  var i = 0
  for d in completeItems
    keys->add(printf("%s\x01%08d", d.score, i))
    i += 1
  endfor
  var items = completeItems->list2tuple()
  return keys->sort('i')
    ->mapnew((_, k: string): dict<any> => items[str2nr(k[-8 : ])])
enddef

# Return the completion menu items "completeItems" sorted, unless "matcher"
# is fuzzy, and with the item the server preselects first.
def FinalizeCompletionItems(completeItems: list<dict<any>>,
			    matcher: number): list<dict<any>>
  var finalItems = matcher == opt.COMPLETIONMATCHER_FUZZY
    ? completeItems : SortCompletionItems(completeItems)
  PromotePreselectedCompletionItem(finalItems)
  return finalItems
enddef

# Return true in Insert or Replace mode, where a completion menu can be shown.
def InInsertOrReplaceMode(): bool
  var m = mode()
  return m == 'i' || m == 'R' || m == 'Rv'
enddef

# Return the position of the cursor that a completion request is about: the
# window, the buffer, the line and the character column.
export def CompletionRequestPos(): list<number>
  return [win_getid(), bufnr(), line('.'), charcol('.')]
enddef

# Return true when the cursor is where it was when the pending completion
# request of "lspserver" was sent, or when that isn't known.  The text may have
# changed, e.g. a linked editing range or an on-type formatting edit elsewhere,
# as long as the cursor stayed: a key typed in Insert mode moves the cursor.
def CursorAtCompletionRequest(lspserver: dict<any>): bool
  var pos: list<number> = lspserver->get('completionRequestPos', [])
  return pos->empty() || pos == CompletionRequestPos()
enddef

# Send completion items either directly to popup (autoComplete) or to omnifunc
# state cache.
def DispatchCompletionItems(lspserver: dict<any>,
                            completeItems: list<dict<any>>,
                            start_col: number, autoComplete: bool)
  if autoComplete && !lspserver.omniCompletePending
    if completeItems->empty()
      # no matches
      return
    endif

    if !InInsertOrReplaceMode()
      # If not in insert or replace mode, then don't start the completion
      return
    endif

    if completeItems->len() == 1
	&& getline('.')->strpart(start_col - 1, col('.') - start_col)
	  ==# completeItems[0].word
      # The only match is already typed, so completing it changes nothing
      return
    endif

    completeItems->complete(start_col)
    return
  endif

  lspserver.completeItems = completeItems
  lspserver.omniCompletePending = false
enddef

const CMDLINE_FILE_COMPLETION_TYPES: list<string> =
  ['file', 'dir', 'file_in_path', 'dir_in_path']

def IsCmdlineCompletionReply(cItems: any): bool
  if cItems->type() != v:t_dict
    return false
  endif
  var flag = cItems->get('cmdlineCompletion', false)
  return flag->type() == v:t_bool && flag
enddef

def CmdlineCompletionMatches(text: string): list<string>
  var cmplType = getcompletiontype(text)
  if cmplType == 'shellcmd' && text =~ '[[:space:]!]$'
    return []
  endif

  var matches: list<string> = []
  var savedWildOptions = &wildoptions
  var wildOptions = savedWildOptions->split(',')
  var fuzzy = wildOptions->index('fuzzy') >= 0
  if fuzzy
    &wildoptions = wildOptions
      ->filter((_, v: string): bool => v != 'fuzzy')->join(',')
  endif
  try
    sandbox matches = getcompletion(text, 'cmdline')
  catch
    matches = []
  finally
    if fuzzy
      &wildoptions = savedWildOptions
    endif
  endtry

  if CMDLINE_FILE_COMPLETION_TYPES->index(cmplType) >= 0
    matches->map((_, m: string): string => m->fnameescape())
  endif
  return matches
enddef

def CmdlineMatchOverlap(candidate: string, text: string, minLen: number,
			ignoreCase: bool): number
  var textLen = text->len()
  var overlap = min([candidate->len(), textLen])
  while overlap >= minLen
    var head = candidate->strpart(0, overlap)
    var tail = text->strpart(textLen - overlap)
    if ignoreCase ? head ==? tail : head ==# tail
      return overlap
    endif
    overlap -= 1
  endwhile
  return -1
enddef

def CmdlineCompletionMenuItems(starttext: string, kwStart: number,
			       matcher: number,
			       condensed: bool): list<dict<any>>
  var kind = kindNames->index('Value')
  var kindChar = LspCompleteItemKindChar(kind)
  var kwLen = starttext->len() - kwStart
  var ignoreCase = matcher == opt.COMPLETIONMATCHER_ICASE

  var completeItems: list<dict<any>> = []
  for candidate in CmdlineCompletionMatches(starttext)
    var overlap = CmdlineMatchOverlap(candidate, starttext, kwLen, ignoreCase)
    if overlap < 0
      continue
    endif

    var d: dict<any> = {
      word: candidate->strpart(overlap - kwLen),
      abbr: candidate,
      kind: kindChar,
      kind_hlgroup: $'LspCompletionKind{kindNames[kind]}',
      dup: 1,
    }
    if ignoreCase
      d.icase = 1
    endif
    if condensed && d.abbr->len() > d.word->len()
      PrependCompletionInfo(d, [d.abbr])
      d.abbr = d.word
    endif
    CutCompletionMenuLabel(d, false)
    completeItems->add(d)
  endfor
  return completeItems
enddef

# process the 'textDocument/completion' reply from the LSP server
# Result: CompletionItem[] | CompletionList | null
export def CompletionReply(lspserver: dict<any>, cItems: any,
                           completionError: dict<any> = {})
  # AsyncRpcCb() reported the error
  if !completionError->empty()
    if lspserver.omniCompletePending
      lspserver.completeItems = []
      lspserver.omniCompletePending = false
    endif
    return
  endif

  if cItems->empty()
    if lspserver.omniCompletePending
      lspserver.completeItems = []
      lspserver.omniCompletePending = false
    endif
    return
  endif

  var lspOpts = opt.lspOptions
  if lspOpts.autoComplete && !lspserver.omniCompletePending
      && (!InInsertOrReplaceMode() || !CursorAtCompletionRequest(lspserver))
    # The user left Insert mode or moved the cursor while the server was
    # computing the items, so the menu would be dropped or shown in the wrong
    # place: don't build it.
    return
  endif

  var items = GetCompletionSourceItems(lspserver, cItems)

  # Get the keyword prefix before the current cursor column.
  var chcol = charcol('.')
  var starttext = chcol == 1 ? '' : getline('.')[ : chcol - 2]
  var [prefix, start_idx, end_idx] = starttext->matchstrpos('\k*$')
  if lspOpts.completionMatcherValue == opt.COMPLETIONMATCHER_ICASE
    prefix = prefix->tolower()
  endif

  var start_col = start_idx + 1

  if IsCmdlineCompletionReply(cItems)
    lspserver.completeItemsIsIncomplete = false
    DispatchCompletionItems(
      lspserver,
      CmdlineCompletionMenuItems(starttext, start_idx,
				 lspOpts.completionMatcherValue,
				 lspOpts.condensedCompletionMenu),
      start_col, lspOpts.autoComplete)
    return
  endif

  if lspOpts.ultisnipsSupport
    snippet.CompletionUltiSnips(prefix, items)
  elseif lspOpts.vsnipSupport
    snippet.CompletionVsnip(items)
  endif

  if lspOpts.useBufferCompletion
    CompletionFromBuffer(items)
  endif

  var matcher = lspOpts.completionMatcherValue
  # Filter only for complete lists or when buffer completion is enabled.
  var filterPrefix =
    !lspserver.completeItemsIsIncomplete || lspOpts.useBufferCompletion
    ? prefix : ''
  var lazyDoc: bool = lspserver.completionLazyDoc
  var condensed: bool = lspOpts.condensedCompletionMenu
  var StartByteIdx = CursorLineByteIdxFunc(lspserver, starttext)

  var completeItems: list<dict<any>> = []
  var seenItemKeys: dict<bool> = {}
  for item in items
    var d = BuildCompletionMenuItem(item, starttext, start_idx, StartByteIdx,
				    filterPrefix, matcher, lazyDoc, condensed)
    if d->empty()
      continue
    endif

    # Dont include duplicate items
    if lspOpts.filterCompletionDuplicates
      var key = d->get('word', '') ..
                d->get('info', '') ..
                d->get('kind', '') ..
                d->get('score', '') ..
                d->get('abbr', '') ..
                d->get('dup', '')
      if seenItemKeys->has_key(key)
        continue
      endif
      seenItemKeys[key] = true
    endif

    # Cut the label only now, so that overloads that differ only in the part
    # that is cut off are not taken for duplicates.
    CutCompletionMenuLabel(d, lazyDoc)
    completeItems->add(d)
  endfor

  completeItems = FinalizeCompletionItems(completeItems, matcher)
  DispatchCompletionItems(lspserver, completeItems, start_col,
                          lspOpts.autoComplete)
enddef

# Check if completion item is selected
def CheckCompletionItemSel(label: string): bool
  # Only the selected item: for "items", complete_info() makes a dict for
  # every item in the menu.
  var cInfo = complete_info(['pum_visible', 'selected', 'completed'])
  if !cInfo.pum_visible || cInfo.selected == -1
    return false
  endif

  var userData = cInfo->get('completed', {})->get('user_data', v:none)
  if userData->type() != v:t_dict
    return false
  endif

  return userData->get('label', '') ==# label
enddef

# Return true when Vim shows the documentation of the selected completion item
# in the info popup.  The "popup" and "popuphidden" values of 'completeopt'
# override "preview".  The info popup is kept (hidden) when the completion menu
# closes, so popup_findinfo() alone doesn't tell where the documentation goes.
def CompletionInfoInPopup(): bool
  return &completeopt =~ '\<popup\%(hidden\)\=\>'
enddef

# Timer callback that shows the completion documentation "lines" with
# 'filetype' "ft" in the preview window, or clears it when "lines" is empty.
def UpdateCompletionPreview(lines: list<string>, ft: string, timer_id: number)
  if !empty(&previewpopup)
    return
  endif

  try
    :wincmd P
    :setlocal modifiable
    bufnr()->deletebufline(1, '$')
    if lines->empty()
      :setlocal nomodifiable
    else
      lines->append(0)
      [1, 1]->cursor()
      exe $'setlocal ft={ft}'
      exe $'resize {min([line('$') + 1, &previewheight])}'
    endif
    :wincmd p
  catch /E441/ # No preview window
  endtry
enddef

# Show the completion documentation "lines" with 'filetype' "ft" in the
# preview window, or clear it when "lines" is empty.  Changing windows is not
# allowed while handling CompleteChanged, so this is done from a timer.
def SetCompletionPreviewContents(lines: list<string>, ft: string = '')
  timer_start(0, function(UpdateCompletionPreview, [lines, ft]))
enddef

# Clear the preview window contents.  This is needed only when 'completeopt'
# contains 'preview'.
def ClearCompletionPreviewContents()
  if &completeopt !~ '\<preview\>'
    return
  endif

  SetCompletionPreviewContents([])
enddef

# Process the completion documentation
def ShowCompletionDocumentation(cItem: any)
  if cItem->empty() || cItem->type() != v:t_dict
    ClearCompletionPreviewContents()
    return
  endif

  # check if completion item is still selected
  if !CheckCompletionItemSel(cItem.label)
    ClearCompletionPreviewContents()
    return
  endif

  var infoText: list<string>
  var infoKind: string

  if cItem->has_key('detail') && !cItem.detail->empty()
    # Solve a issue where if a server send the detail field with "\n",
    # on the completion popup, everything will be joined with "^@"
    # (example: typescript-language-server)
    infoText->extend(cItem.detail->split("\n"))
  endif

  if cItem->has_key('documentation')
    if !infoText->empty()
      infoText->extend(['- - -'])
    endif
    var cItemDoc = cItem.documentation
    if cItemDoc->type() == v:t_dict
      # MarkupContent
      if cItemDoc.kind == 'plaintext'
	infoText->extend(cItemDoc.value->split("\n"))
	infoKind = 'text'
      elseif cItemDoc.kind == 'markdown'
	infoText->extend(cItemDoc.value->split("\n"))
	infoKind = 'lspgfm'
      else
	util.ErrMsg($'Unsupported documentation type ({cItemDoc.kind})')
	ClearCompletionPreviewContents()
	return
      endif
    elseif cItemDoc->type() == v:t_string
      infoText->extend(cItemDoc->split("\n"))
    else
      util.ErrMsg($'Unsupported documentation ({cItemDoc->string()})')
      ClearCompletionPreviewContents()
      return
    endif
  endif

  # The completion menu shows a cut label, so show the full one here.
  var label = CompletionItemLabel(cItem)
  if CompletionLabelIsCut(label)
    var rest = infoText->empty() ? [] : ['- - -'] + infoText
    infoText = [$'    {label}'] + rest
  endif

  if infoText->empty()
    ClearCompletionPreviewContents()
    return
  endif

  # check if completion item is changed in meantime
  if !CheckCompletionItemSel(cItem.label)
    return
  endif

  # autoComplete or &omnifunc with &completeopt =~ 'popup'
  var id = CompletionInfoInPopup() ? popup_findinfo() : 0
  if id > 0
    var bufnr = id->winbufnr()
    id->popup_settext(infoText)
    infoKind->setbufvar(bufnr, '&ft')
    id->popup_setoptions(opt.PopupConfigure('Completion', {}))
    id->popup_show()
  else
    # &omnifunc with &completeopt =~ 'preview'
    SetCompletionPreviewContents(infoText, infoKind)
  endif
enddef

# process the 'completionItem/resolve' reply from the LSP server
# Result: CompletionItem
export def CompletionResolveReply(lspserver: dict<any>, cItem: any,
                                  resolveError: dict<any> = {},
                                  requested: dict<any> = {})
  # Handle completion resolve error
  if !resolveError->empty()
    lspserver.traceLog($'Completion resolve failed: {resolveError.message}')
    return
  endif

  if cItem->type() == v:t_dict && !cItem->empty() && !requested->empty()
    lspserver.completionResolved->add([requested, cItem])
  endif

  ShowCompletionDocumentation(cItem)
enddef

# Return the completion item that the language server resolved "item" to, when
# "item" was selected in the completion menu, or an empty Dict.  The resolved
# items are dropped when a new completion list arrives.
def ResolvedCompletionItem(lspserver: dict<any>,
			   item: dict<any>): dict<any>
  for [requested, resolved] in lspserver->get('completionResolved', [])
    if requested ==# item
      return resolved
    endif
  endfor
  return {}
enddef

# Return trigger kind and trigger char. If completion trigger is not a keyword
# and not one of the triggerCharacters, return -1 for triggerKind.
def GetTriggerAttributes(lspserver: dict<any>): list<any>
  var triggerKind: number = protocol.CompletionTriggerKindInvoked
  var triggerChar: string = ''

  # Keyword-initiated completion keeps CompletionTriggerKind.Invoked; a
  # trigger character bumps it to CompletionTriggerKind.TriggerCharacter.
  var line: string = getline('.')
  var cur_col = charcol('.')
  if line[cur_col - 2] !~ '\k'
    var trigChars = lspserver.completionTriggerChars
    var trigidx = trigChars->index(line[cur_col - 2])
    if trigidx == -1
      triggerKind = -1
    else
      triggerKind = protocol.CompletionTriggerKindTriggerCharacter
      triggerChar = trigChars[trigidx]
    endif
  endif
  return [triggerKind, triggerChar]
enddef

# Retrigger completion for incomplete lists.
def AdjustCompletionTriggerAttributes(lspserver: dict<any>, triggerKind: number,
                                     triggerChar: string): list<any>
  if triggerKind == protocol.CompletionTriggerKindInvoked
	&& lspserver->get('completeItemsIsIncomplete', false)
    return [protocol.CompletionTriggerKindTriggerForIncompleteCompletions, '']
  endif

  return [triggerKind, triggerChar]
enddef

# First invocation of the omni complete handlers: send a completion request to
# the LSP server and return the start column of the keyword before the cursor,
# or -2 to cancel the completion.
def OmniCompleteStart(lspserver: dict<any>): number
  var [triggerKind, triggerChar] = GetTriggerAttributes(lspserver)
  if triggerKind < 0
    # previous character is not a keyword character or a trigger character,
    # so cancel omni completion.
    if !opt.lspOptions.omniCompleteAllowBare
      return -2
    endif
    # Override triggerKind if we want to complete anyway.
    triggerKind = protocol.CompletionTriggerKindInvoked
  endif

  [triggerKind, triggerChar] =
    AdjustCompletionTriggerAttributes(lspserver, triggerKind, triggerChar)

  lspserver.omniCompletePending = true
  lspserver.completeItems = []

  # initiate a request to LSP server to get list of completions
  lspserver.getCompletion(triggerKind, triggerChar)

  # locate the start of the word
  var line = getline('.')->strpart(0, col('.') - 1)
  var keyword = line->matchstr('\k\+$')
  lspserver.omniCompleteKeyword = keyword
  return line->len() - keyword->len()
enddef

# Stop waiting for the reply to the omni completion request of "lspserver",
# which the language server is then asked to cancel.
def OmniCompleteAbandon(lspserver: dict<any>)
  lspserver.cancelCompletion()
  lspserver.omniCompletePending = false
  lspserver.completeItems = []
enddef

# How long omni completion waits for the reply to its request, in milliseconds
const OMNI_COMPLETE_TIMEOUT = 2000

def OmniCompleteWait(lspserver: dict<any>): bool
  var start = reltime()
  while lspserver.omniCompletePending
    if complete_check()
	|| start->reltime()->reltimefloat() * 1000 >= OMNI_COMPLETE_TIMEOUT
      OmniCompleteAbandon(lspserver)
      return false
    endif
    var id: number = lspserver.supersedableRequests
      ->get('textDocument/completion', {})->get('id', -1)
    if lspserver.awaitedReplies->has_key(id)
      lspserver.waitForReply(id, 10)
    else
      # Nothing to wait for on the channel, e.g. while the request is sent
      # again or after the server exited
      :sleep 1m
    endif
  endwhile
  return true
enddef

# Second invocation of the omni complete handlers: wait for the reply to the
# request sent by OmniCompleteStart() and return the list of matches.  Returns
# v:none when interrupted by a typed key or when the server doesn't reply in
# time; the request is then cancelled.  The reply is read from the channel as
# soon as it arrives, and typed keys are checked for every 10 ms meanwhile.
def OmniCompleteMatches(lspserver: dict<any>): any
  if lspserver.omniCompletePending
    var bnr = bufnr()
    lspserver.holdDocChanges(bnr)
    try
      if !OmniCompleteWait(lspserver)
	return v:none
      endif
    finally
      lspserver.releaseDocChanges(bnr)
    endtry
  endif

  var res: list<dict<any>> = lspserver.completeItems
  var prefix = lspserver.omniCompleteKeyword

  # Don't attempt to filter on the items, when "isIncomplete" is set
  if prefix->empty() || lspserver.completeItemsIsIncomplete
    return res
  endif

  var lspOpts = opt.lspOptions
  if lspOpts.completionMatcherValue == opt.COMPLETIONMATCHER_FUZZY
    return res->matchfuzzy(prefix, { key: 'word' })
  endif

  if lspOpts.completionMatcherValue == opt.COMPLETIONMATCHER_ICASE
    return res->filter((_, v: dict<any>): bool =>
      v.word->tolower()->stridx(prefix->tolower()) == 0)
  endif

  return res->filter((_, v: dict<any>): bool => v.word->stridx(prefix) == 0)
enddef

# omni complete handler.  Set as 'omnifunc' and called directly by external
# completion engines, so the second invocation returns a list of matches (or
# v:none), never a dict.
def g:LspOmniFunc(findstart: number, base: string): any
  var lspserver: dict<any> = buf.CurbufGetServerChecked('completion')
  if lspserver->empty()
    return -2
  endif

  if findstart
    return OmniCompleteStart(lspserver)
  endif
  return OmniCompleteMatches(lspserver)
enddef

# Source for the 'complete' option ("F" flag), e.g. for Vim's 'autocomplete'.
# Like g:LspOmniFunc(), but when the LSP server returned an incomplete list,
# asks Vim to call it again whenever the typed text changes, so that the
# server can supply the matches it left out.
def g:LspCompleteSource(findstart: number, base: string): any
  # 'complete' is used in every buffer, so skip a buffer without a usable
  # language server instead of reporting an error.
  var lspserver: dict<any> = buf.CurbufGetServer('completion')
  if lspserver->empty() || !lspserver.running || !lspserver.ready
    return findstart ? -2 : []
  endif

  if findstart
    return OmniCompleteStart(lspserver)
  endif
  var matches = OmniCompleteMatches(lspserver)
  if matches->type() == v:t_list && lspserver.completeItemsIsIncomplete
    return {words: matches, refresh: 'always'}
  endif
  return matches
enddef

# For plugins that implement async completion this function indicates if
# omnifunc is waiting for LSP response.
def g:LspOmniCompletePending(): bool
  var lspserver: dict<any> = buf.CurbufGetServerChecked('completion')
  return !lspserver->empty() && lspserver.omniCompletePending
enddef

# Insert mode completion handler. Used when 24x7 completion is enabled
# (default).
export def LspComplete(force: bool = false)
  var lspserver: dict<any> = buf.CurbufGetServer('completion')
  if lspserver->empty() || !lspserver.running || !lspserver.ready
    return
  endif

  var [triggerKind, triggerChar] = GetTriggerAttributes(lspserver)
  if triggerKind < 0 && !force
    return
  endif

  [triggerKind, triggerChar] =
    AdjustCompletionTriggerAttributes(lspserver, triggerKind, triggerChar)

  # initiate a request to LSP server to get list of completions
  lspserver.getCompletion(triggerKind, triggerChar)
enddef

# How long the selection in the completion menu has to stay on an item before
# the item is resolved, in milliseconds.  Moving through the menu then sends no
# request for the items passed over.
const COMPLETION_RESOLVE_DELAY = 50

# The completion item selected last that waits for COMPLETION_RESOLVE_DELAY
# to pass before it is resolved: {timer, server, item}.  Empty when none
# waits.
var delayedResolve: dict<any> = {}

# Forget the completion item that waits to be resolved, if any.
def CancelDelayedResolve()
  if !delayedResolve->empty()
    delayedResolve.timer->timer_stop()
    delayedResolve = {}
  endif
enddef

# Resolve "item" of "lspserver", selected in the completion menu, once
# COMPLETION_RESOLVE_DELAY passed and it is still selected.
def ResolveCompletionLater(lspserver: dict<any>, item: dict<any>)
  CancelDelayedResolve()
  delayedResolve = {server: lspserver, item: item}
  delayedResolve.timer = timer_start(COMPLETION_RESOLVE_DELAY, (_) => {
    var d = delayedResolve
    delayedResolve = {}
    if !d->empty() && CheckCompletionItemSel(d.item->get('label', ''))
      d.server.resolveCompletion(d.item)
    endif
  })
enddef

# Return the completion item that waits to be resolved, as
# {timer, server, item}, and forget it.  Returns an empty Dict when none waits.
def TakeDelayedResolve(): dict<any>
  var d = delayedResolve
  CancelDelayedResolve()
  return d
enddef

# Lazy complete documentation handler
def LspResolve()
  var lspserver: dict<any> = buf.CurbufGetServerChecked('completion')
  if lspserver->empty()
    return
  endif

  # The selection moved on from the item that waits to be resolved
  CancelDelayedResolve()

  var item = v:event.completed_item
  if item->has_key('user_data') && !item.user_data->empty()
      if item.user_data->type() == v:t_dict && !item.user_data->has_key('documentation')
	var resolved = ResolvedCompletionItem(lspserver, item.user_data)
	if resolved->empty()
	  ResolveCompletionLater(lspserver, item.user_data)
	else
	  ShowCompletionDocumentation(resolved)
	endif
      else
	ShowCompletionDocumentation(item.user_data)
      endif
  endif
enddef

# Configure the non-lazy documentation popup
def LspCompleteConfigurePopup()
  var id = popup_findinfo()
  if id > 0
    id->popup_setoptions(opt.PopupConfigure('Completion', {}))
  endif

  LspSetPopupFileType()
enddef

def LspSetPreviewFileType(timer_id: number)
  if !empty(&previewpopup)
    return
  endif

  try
    :wincmd P
    setlocal modifiable
    setlocal ft=lspgfm
    :wincmd p
  catch /E441/
  endtry
enddef

# If the documentation of the selected completion item is "markdown" content,
# then set the 'filetype' of the info popup or preview window displaying it to
# "lspgfm".
def LspSetPopupFileType()
  var item = v:event.completed_item
  var cItem = item->get('user_data', {})
  if cItem->empty()
    return
  endif

  if cItem->type() != v:t_dict || !cItem->has_key('documentation')
	\ || cItem.documentation->type() != v:t_dict
	\ || cItem.documentation.kind != 'markdown'
    return
  endif

  if CompletionInfoInPopup()
    var id = popup_findinfo()
    if id > 0
      setbufvar(id->winbufnr(), '&ft', 'lspgfm')
    endif
  elseif &completeopt =~ '\<preview\>'
    # Changing windows is not allowed while handling CompleteChanged
    timer_start(0, 'LspSetPreviewFileType')
  endif
enddef

def ClosePreviewWindow()
  if empty(&previewpopup)
    :pclose
  endif
enddef

# complete done handler (LSP server-initiated actions after completion)
def LspCompleteDone(bnr: number)
  # The menu is closed, so the item selected last is not resolved later
  var delayed = TakeDelayedResolve()

  var lspserver: dict<any> = buf.BufLspServerGet(bnr, 'completion')
  if lspserver->empty()
    if opt.lspOptions.completionInPreview && opt.lspOptions.closePreviewOnComplete
      ClosePreviewWindow()
    endif
    return
  endif

  if v:completed_item->type() != v:t_dict
    if opt.lspOptions.completionInPreview && opt.lspOptions.closePreviewOnComplete
      ClosePreviewWindow()
    endif
    return
  endif

  var completionData: any = v:completed_item->get('user_data', '')
  if completionData->type() != v:t_dict
      || !opt.lspOptions.completionTextEdit
    if opt.lspOptions.completionInPreview && opt.lspOptions.closePreviewOnComplete
      ClosePreviewWindow()
    endif
    return
  endif

  # A snippet is expanded only when its item is accepted, not when typing
  # goes on after selecting it.
  var word: string = v:completed_item->get('word', '')
  var expanded = ExpandsSnippet(completionData)
    && !v:event->get('complete_word', '')->empty()
    && ExpandCompletionSnippet(lspserver, completionData, word)
  if !expanded
    ApplyCompletionTextEdit(lspserver, completionData, word)
  endif

  if !completionData->has_key('additionalTextEdits')
    # Some language servers (e.g. typescript) delay the computation of the
    # additional text edits.  So use the item resolved when it was selected in
    # the menu, or else wait for that or try to resolve it now to get the text
    # edits.
    var resolvedData = ResolvedCompletionItem(lspserver, completionData)
    if resolvedData->empty()
      # The item may still wait to be resolved after it was selected.  Then
      # the synchronous resolve waits for the reply to that request.
      if !delayed->empty() && delayed.server is lspserver
	  && delayed.item ==# completionData
	lspserver.resolveCompletion(completionData)
	resolvedData = ResolvedCompletionItem(lspserver, completionData)
      endif
    endif
    if resolvedData->empty()
      resolvedData = lspserver.resolveCompletion(completionData, true)
    endif
    if resolvedData->type() == v:t_dict && !resolvedData->empty()
      completionData = resolvedData
    endif
  endif

  if !expanded
    ApplyInsertReplaceTailDelete(
      GetInsertReplaceTailDeleteChars(lspserver, completionData))
  endif

  if !completionData->get('additionalTextEdits', {})->empty()
    var additionalTextEdits = completionData.additionalTextEdits->deepcopy()
    for textEdit in additionalTextEdits
      offset.DecodeRange(lspserver, bnr, textEdit.range)
    endfor
    textedit.ApplyTextEdits(bnr, additionalTextEdits)
  endif

  if completionData->has_key('command')
    # Some language servers (e.g. haskell-language-server) want to apply
    # additional commands after completion.
    codeaction.DoCommand(lspserver, completionData.command)
  endif

  if expanded
    # After the other edits, which can move the snippet
    snippet.Jump(1)
  endif

  # Close the preview window automatically after completion
  if opt.lspOptions.completionInPreview && opt.lspOptions.closePreviewOnComplete
    ClosePreviewWindow()
  endif
enddef

# Return the keys for <Enter> in Insert mode with auto-completion: with the
# completion menu, accept the selected item and start a new line, except for
# a snippet, whose expansion selects its first tabstop.
def CompletionEnterKeys(): string
  if !pumvisible()
    return "\<CR>"
  endif
  var cInfo = complete_info(['selected', 'completed'])
  var cItem = cInfo->get('completed', {})->get('user_data', v:none)
  if cInfo.selected != -1 && cItem->type() == v:t_dict && ExpandsSnippet(cItem)
    return "\<C-Y>"
  endif
  return "\<C-Y>\<CR>"
enddef

# Initialize buffer-local completion options and autocmds
export def BufferInit(lspserver: dict<any>, bnr: number, ftype: string)
  if !lspserver.isCompletionProvider
    # no support for completion
    return
  endif

  if !opt.lspOptions.autoComplete && !LspOmniComplEnabled(ftype) && !opt.lspOptions.omniComplete
    # LSP auto/omni completion support is not enabled for this buffer
    return
  endif

  # buffer-local autocmds for completion
  var acmds: list<dict<any>> = []

  # set options for insert mode completion
  if opt.lspOptions.autoComplete
    if opt.lspOptions.completionInPreview
      setbufvar(bnr, '&completeopt', 'menuone,preview,noinsert,noselect')
    elseif lspserver.completionLazyDoc
      setbufvar(bnr, '&completeopt', 'menuone,popuphidden,noinsert,noselect')
    else
      setbufvar(bnr, '&completeopt', 'menuone,popup,noinsert,noselect')
    endif
    setbufvar(bnr, '&completepopup',
	      'width:80,highlight:Pmenu,align:item,border:off')
    # <Enter> in insert mode stops completion and inserts a <Enter>
    if !opt.lspOptions.noNewlineInCompletion
      :inoremap <expr> <buffer> <CR> CompletionEnterKeys()
    endif

    # Trigger 24x7 insert mode completion when text is changed
    acmds->add({bufnr: bnr,
		replace: true,
		event: 'TextChangedI',
		group: 'LSPBufferAutocmds',
		cmd: 'LspComplete()'})
  endif

  if LspOmniComplEnabled(ftype)
    setbufvar(bnr, '&omnifunc', 'g:LspOmniFunc')
  endif

  if lspserver.completionLazyDoc
    # resolve additional documentation for a selected item
    acmds->add({bufnr: bnr,
                replace: true,
                event: 'CompleteChanged',
                group: 'LSPBufferAutocmds',
                cmd: 'LspResolve()'})
  else
    # The documentation popup content is provided already but we still need to
    # style the popup
    acmds->add({bufnr: bnr,
                replace: true,
                event: 'CompleteChanged',
                group: 'LSPBufferAutocmds',
                cmd: 'LspCompleteConfigurePopup()'})
  endif

  # Execute LSP server initiated text edits after completion
  acmds->add({bufnr: bnr,
	      replace: true,
	      event: 'CompleteDone',
	      group: 'LSPBufferAutocmds',
	      cmd: $'LspCompleteDone({bnr})'})

  autocmd_add(acmds)
enddef

# Buffer "bnr" is loaded in a window.  If omni-completion is enabled for this
# buffer, then set the 'omnifunc' option.
export def BufferLoadedInWin(bnr: number)
  if !opt.lspOptions.autoComplete
      && LspOmniComplEnabled(bnr->getbufvar('&filetype'))
    setbufvar(bnr, '&omnifunc', 'g:LspOmniFunc')
  endif
enddef

# vim: tabstop=8 shiftwidth=2 softtabstop=2 noexpandtab
